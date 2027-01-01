import AgentBridge
import Foundation

// Ce que l'interface montre des agents, calculé à partir de l'état publié par AgentMonitor : des valeurs pures, à une
// heure donnée. Aucun état n'est déduit ici : seulement ce qu'on montre, combien de temps, et avec quels mots.

/// Le signe d'un état, le même dans l'encoche, l'aperçu et la page. Dans l'ordre où ils se disputent une place unique.
enum AgentSign: Int, Comparable, CaseIterable, Sendable {
    case permission, answer, failure, working, finished, background, interrupted, unknown, idle

    init(_ s: AgentSessionSnapshot) {
        self = switch s.phase {
        case .waitingForPermission: .permission
        case .waitingForAnswer: .answer
        case .failed: .failure
        case .working: s.isBackgroundOnly ? .background : .working
        case .finished: .finished
        case .interrupted: .interrupted
        case .unknown: .unknown
        case .inactive: .idle
        }
    }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// Quelque chose à dire, au-delà de « ça travaille » : l'encoche ouvre sa seconde aile.
    var isNotice: Bool { ![.working, .background, .idle].contains(self) }
    var needsUser: Bool { self == .permission || self == .answer }
}

struct AgentBadge: Equatable, Identifiable, Sendable {
    let provider: AgentProviderID
    let sign: AgentSign
    var id: AgentProviderID { provider }
}

/// Ce que l'encoche fermée dit des agents : un repère par agent qui a quelque chose à montrer, toujours dans le même ordre.
struct AgentNotchState: Equatable, Sendable {
    var badges: [AgentBadge] = []

    var notices: [AgentBadge] { badges.filter(\.sign.isNotice) }
    var lead: AgentBadge? { badges.min { $0.sign < $1.sign } }

    /// Temps d'affichage d'une issue. Une attente ou un travail en cours restent tant qu'ils durent.
    static func lifetime(_ s: AgentSessionSnapshot) -> TimeInterval {
        switch s.phase {
        case .finished, .interrupted: 3
        case .failed: 5 * 60
        case .unknown(.notObserved): 0
        case .unknown: 10
        default: .infinity
        }
    }

    /// `seenAt` : dernière fois que la page des agents a été affichée. Une issue déjà vue n'a plus à être signalée.
    static func make(_ o: AgentOverview, at now: Date, seenAt: Date = .distantPast) -> AgentNotchState {
        AgentNotchState(badges: AgentProviderID.allCases.compactMap { p in
            o.headline(at: now, provider: p) { $0.since > seenAt ? lifetime($0) : 0 }.map { AgentBadge(provider: p, sign: AgentSign($0)) }
        })
    }

    /// Prochain instant où un repère s'efface tout seul.
    static func nextChange(_ o: AgentOverview, after now: Date) -> Date? {
        o.sessions.compactMap { s in
            let t = lifetime(s)
            return t.isFinite && s.since + t > now ? s.since + t : nil
        }.min()
    }
}

// MARK: - Quotas

/// Une fenêtre de quota prête à afficher.
struct AgentQuotaLine: Equatable, Identifiable, Sendable {
    enum Status: Equatable, Sendable {
        case known(used: Int, resetsAt: Date?)
        case exhausted(resetsAt: Date?)
        /// Le chiffre ne vaut plus rien : seule l'heure de sa lecture est montrée.
        case stale
    }

    let id: String
    let duration: TimeInterval?
    let period: AgentQuotaWindow.Period?
    let scope: AgentQuotaScope
    let status: Status

    /// Part utilisée, arrondie vers le bas : « 100 % » n'apparaît jamais avant l'épuisement réel.
    var used: Int? {
        switch status {
        case .known(let u, _): u
        case .exhausted: 100
        case .stale: nil
        }
    }

    /// Part restante : le chiffre principal. nil : inconnue, jamais 0 ni 100 par défaut.
    var left: Int? { used.map { 100 - $0 } }

    var resetsAt: Date? {
        switch status {
        case .known(_, let r), .exhausted(let r): r
        case .stale: nil
        }
    }

    /// À partir de quand le chiffre ne vaut plus rien.
    static func expiry(_ w: AgentQuotaWindow, readAt: Date) -> Date { w.resetsAt ?? readAt + (w.duration ?? 24 * 3600) }

    init(_ w: AgentQuotaWindow, readAt: Date, now: Date) {
        (id, duration, period, scope) = (w.id, w.duration, w.period, w.scope)
        // Sans heure de réinitialisation, un chiffre plus vieux que sa fenêtre a forcément changé.
        let stale = !w.isCurrent(at: now) || Self.expiry(w, readAt: readAt) <= now
        status = stale ? .stale : w.percentUsed >= 100 ? .exhausted(resetsAt: w.resetsAt)
            : .known(used: Int(w.percentUsed), resetsAt: w.resetsAt)
    }
}

/// Un agent, ses sessions et ses quotas, pour la page et l'aperçu.
struct AgentCard: Equatable, Identifiable, Sendable {
    let provider: AgentProviderID
    /// Celles qui attendent l'utilisateur d'abord.
    let sessions: [AgentSessionSnapshot]
    let lead: AgentSessionSnapshot?
    let quotas: [AgentQuotaLine]
    let readAt: Date?
    /// Ses quotas sont suivis, lus ou pas encore.
    let followsQuota: Bool
    /// Pourquoi la dernière lecture n'a rien donné.
    let quotaProblem: AgentQuotaState.Unavailable?
    var isReading = false
    /// Faux : l'agent n'est pas relié. « Inactif » serait une supposition.
    var isTracked = true
    /// Faux : cette version ne sait pas lire ses quotas. « Non suivis » laisserait croire à un réglage à activer.
    var offersQuota = true
    var id: AgentProviderID { provider }

    /// Une erreur ancienne ne cache pas une session qui travaille ; si rien d'autre ne se passe, elle reste lisible.
    static let outcomeLifetime: TimeInterval = 5 * 60

    init(_ provider: AgentProviderID, overview o: AgentOverview, quota: AgentQuotaState?, now: Date) {
        self.provider = provider
        sessions = o.sessions(of: provider).sorted { $0.precedes($1) }
        lead = o.headline(at: now, outcomeLifetime: Self.outcomeLifetime, provider: provider)
            ?? o.headline(at: now, outcomeLifetime: .infinity, provider: provider) ?? sessions.first
        (followsQuota, quotaProblem) = (quota != nil, quota?.problem)
        if let r = quota?.report {
            quotas = r.windows.map { AgentQuotaLine($0, readAt: r.readAt, now: now) }
            readAt = quotas.isEmpty ? nil : r.readAt
        } else {
            (quotas, readAt) = ([], nil)
        }
    }

    /// La ligne des quotas : les siens, ou leur absence quand l'autre agent en montre (`missing`).
    func showsQuotaLine(_ missing: Bool) -> Bool { followsQuota || (missing && offersQuota) }

    var sign: AgentSign { lead.map(AgentSign.init) ?? .idle }

    /// Les deux premières limites générales, en grand.
    var mainQuotas: [AgentQuotaLine] { Array(quotas.filter { $0.scope.name == nil }.prefix(2)) }
    /// Les autres (un modèle, un produit), sur une ligne chacune.
    var otherQuotas: [AgentQuotaLine] { let m = Set(mainQuotas.map(\.id)); return quotas.filter { !m.contains($0.id) } }

    /// Vide tant qu'aucun agent n'a donné signe de vie et qu'aucun quota n'est suivi : la page montre alors son état vide.
    static func all(_ o: AgentOverview, quotas: [AgentProviderID: AgentQuotaState], reading: Set<AgentProviderID> = [],
                    tracked: Set<AgentProviderID> = Set(AgentProviderID.allCases),
                    supporting: Set<AgentProviderID> = AgentQuotaSupport.providers, now: Date) -> [AgentCard] {
        let cards = AgentProviderID.allCases.map { p in
            var c = AgentCard(p, overview: o, quota: quotas[p], now: now)
            c.isReading = reading.contains(p)
            c.isTracked = tracked.contains(p) || !c.sessions.isEmpty
            c.offersQuota = supporting.contains(p)
            return c
        }
        return cards.allSatisfy { $0.sessions.isEmpty && !$0.followsQuota } ? [] : cards
    }
}

// MARK: - Textes

extension AgentProviderID {
    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        }
    }
}

enum AgentText {
    static func state(_ s: AgentSessionSnapshot) -> String {
        switch s.phase {
        case .waitingForPermission: tr("Needs your permission")
        case .waitingForAnswer: tr("Needs your answer")
        case .failed(let f): failure(f)
        case .working: s.isBackgroundOnly ? tr("In the background") : tr("Working")
        case .finished: tr("Reply finished")
        case .interrupted: tr("Interrupted")
        case .unknown: tr("Unknown state")
        case .inactive: tr("Idle")
        }
    }

    static func failure(_ f: AgentFailure) -> String {
        switch f {
        case .rateLimit: tr("Usage limit reached")
        case .authentication: tr("Sign-in needed")
        case .billing: tr("Billing problem")
        case .server: tr("Service unavailable")
        case .invalidRequest: tr("Request refused")
        case .modelUnavailable: tr("Model unavailable")
        case .outputLimit: tr("Reply too long")
        case .lastAttempt: tr("Last attempt failed")
        case .other: tr("Error")
        }
    }

    /// Une session dans la liste : ce que la carte repliée ne dit pas (tâches de fond, raison d'un état inconnu).
    static func detail(_ s: AgentSessionSnapshot) -> String {
        switch s.phase {
        case .working where s.isBackgroundOnly:
            s.backgroundTasks == 1 ? tr("1 background task") : tr("%d background tasks", s.backgroundTasks ?? 0)
        case .unknown(.processExited): tr("Closed without notice")
        case .unknown(.endedWithoutOutcome): tr("Closed before the end")
        case .unknown(.silent): tr("No news")
        default: state(s)
        }
    }

    /// « 4 min » pour ce qui dure, « il y a 4 min » pour ce qui est fini. nil : rien d'utile à dire.
    static func time(_ s: AgentSessionSnapshot, now: Date) -> String? {
        switch s.phase {
        case .inactive, .unknown(.notObserved): return nil
        case .working, .waitingForPermission, .waitingForAnswer: return span(now.timeIntervalSince(s.since))
        default:
            let t = now.timeIntervalSince(s.since)
            return t < 60 ? tr("just now") : tr("%@ ago", span(t))
        }
    }

    static func status(_ s: AgentSessionSnapshot, now: Date) -> String { [state(s), time(s, now: now)].compactMap { $0 }.joined(separator: " · ") }

    /// Durée courte, sans secondes : elle ne change qu'une fois par minute.
    static func span(_ t: TimeInterval) -> String {
        let m = Int(max(0, t) / 60)
        if m < 1 { return tr("< 1 min") }
        if m < 60 { return "\(m) min" }
        if m < 24 * 60 { return m % 60 == 0 ? tr("%d h", m / 60) : tr("%d h %02d", m / 60, m % 60) }
        return tr("%d d", m / (24 * 60))
    }

    static func sessions(_ n: Int) -> String { n == 0 ? tr("No session") : n == 1 ? tr("1 session") : tr("%d sessions", n) }

    static func window(_ duration: TimeInterval?) -> String {
        guard let duration else { return tr("Current window") }
        let h = Int((duration / 3600).rounded())
        // Une durée qui ne tombe pas juste est écrite telle quelle : 30 min, 1 h 30.
        if abs(duration - Double(h) * 3600) >= 60 { return span(duration) }
        if h == 7 * 24 { return tr("Week") }
        if h >= 24, h % 24 == 0 { return h == 24 ? tr("Day") : tr("%d days", h / 24) }
        return h == 1 ? tr("1 hour") : tr("%d hours", h)
    }

    static func shortWindow(_ q: AgentQuotaLine) -> String {
        switch q.period { case .session: tr("Session"); case .week: tr("Week"); case nil: window(q.duration) }
    }

    /// Le nom de la fenêtre et sa durée quand le fournisseur la donne : « Session », « Semaine », « 5 heures ».
    static func window(_ q: AgentQuotaLine) -> String {
        let name: String? = switch q.period { case .session: tr("Session"); case .week: tr("Week"); case nil: nil }
        guard let name else { return window(q.duration) }
        guard let d = q.duration, q.period != .week || abs(d - 7 * 24 * 3600) > 60 else { return name }
        return name + " · " + window(d)
    }

    /// Ce que mesurent les chiffres, sans jamais étendre une limite de Codex à tout ChatGPT.
    static func scope(_ c: AgentCard) -> String {
        let general = c.mainQuotas.first?.scope ?? c.quotas.first?.scope
        return switch general {
        case .shared?: tr("%@, all uses", c.provider.service)
        case .unconfirmed?: tr("Codex, sharing unclear")
        default: tr("Quotas")
        }
    }

    static func problem(_ u: AgentQuotaState.Unavailable, _ p: AgentProviderID) -> String {
        switch u {
        case .neverRead, .cancelled: tr("Quotas not read yet")
        case .notInstalled: tr("%@ not found", p.name)
        case .notTrusted: tr("%@ not recognized, not opened", p.name)
        case .signedOut: tr("Sign in to %@", p.name)
        case .notProvided: tr("No quota provided")
        case .offline: tr("Offline")
        case .limited: tr("%@ asks to wait", p.service)
        case .timedOut: tr("%@: no answer", p.service)
        case .unknownFormat: tr("Incompatible format")
        case .failed: tr("Couldn't be read")
        }
    }

    /// « aujourd'hui à 05:30 », « demain à 05:30 », « dim. 3 janv. à 13:00 ».
    static func resetDate(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Localization.language.rawValue)
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("Hmm")
        let hour = f.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return tr("today at %@", hour) }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: t) { return tr("tomorrow at %@", hour) }
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return tr("%@ at %@", f.string(from: date), hour)
    }

    static func reset(_ date: Date?, now: Date) -> String? { date.map { tr("resets in %@", span($0.timeIntervalSince(now))) } }

    /// « à 14:32 », « hier à 18:05 », « le 24 déc. ».
    static func readAt(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Localization.language.rawValue)
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("Hmm")
        let hour = f.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return tr("read at %@", hour) }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return tr("yesterday at %@", hour) }
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return tr("read on %@", f.string(from: date))
    }

    /// Résumé de la page, en quelques mots. nil : tout est calme.
    static func summary(_ cards: [AgentCard], now: Date) -> String? {
        let waiting = cards.filter(\.sign.needsUser)
        if waiting.count == 1 { return tr("%@ is waiting for you", waiting[0].provider.name) }
        if waiting.count > 1 { return tr("%d agents are waiting for you", waiting.count) }
        let recent = cards.filter { c in c.lead.map { now.timeIntervalSince($0.since) < AgentCard.outcomeLifetime } ?? false }
        if let c = recent.first(where: { $0.sign == .failure }) { return tr("%@ stopped", c.provider.name) }
        let working = cards.filter { $0.sign == .working }.count
        if working > 0 { return working == 1 ? tr("1 agent working") : tr("%d agents working", working) }
        return recent.first { $0.sign == .finished }.map { tr("%@ has replied", $0.provider.name) }
    }

    /// Une phrase par agent, pour VoiceOver : tout ce que l'encoche dit par une forme ou une couleur.
    static func spoken(_ sign: AgentSign) -> String {
        switch sign {
        case .permission: tr("Needs your permission")
        case .answer: tr("Needs your answer")
        case .failure: tr("Error")
        case .working: tr("Working")
        case .finished: tr("Reply finished")
        case .background: tr("In the background")
        case .interrupted: tr("Interrupted")
        case .unknown: tr("Unknown state")
        case .idle: tr("Idle")
        }
    }

    static func spoken(_ q: AgentQuotaLine, readAt: Date?, now: Date) -> String {
        let name = [q.scope.name, window(q)].compactMap { $0 }.joined(separator: " ")
        switch q.status {
        case .known(let used, let r):
            return [tr("%@: %d%% used, %d%% left", name, used, 100 - used), reset(r, now: now)].compactMap { $0 }.joined(separator: ", ")
        case .exhausted(let r): return [tr("%@: %@", name, tr("Used up")), reset(r, now: now)].compactMap { $0 }.joined(separator: ", ")
        case .stale: return [tr("%@: %@", name, tr("Outdated")), readAt.map { AgentText.readAt($0, now: now) }].compactMap { $0 }.joined(separator: ", ")
        }
    }
}
