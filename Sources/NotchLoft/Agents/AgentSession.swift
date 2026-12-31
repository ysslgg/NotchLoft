import AgentBridge
import Foundation

struct AgentTimings: Sendable {
    /// Après un essai raté de Codex, temps laissé à une nouvelle tentative avant de parler d'erreur.
    var retryGrace: TimeInterval = 30
    /// Session en cours sans processus à surveiller : au-delà, on ne sait plus.
    var silence: TimeInterval = 30 * 60
    /// Même délai quand le processus vit encore : une app reste ouverte bien après une session dont la fin s'est perdue.
    /// Assez long pour une vraie compilation ou une longue réflexion.
    var stall: TimeInterval = 2 * 3600
    /// Une session finie mais toujours ouverte est oubliée après ce délai ; un nouvel événement la fait revenir.
    var settledLifetime: TimeInterval = 12 * 3600
    /// Une session fermée reste lisible le temps d'afficher son issue.
    var endedLifetime: TimeInterval = 5 * 60
    var maxSessions = 64
}

/// Un processus précis : macOS réutilise les numéros, l'heure de départ lève le doute.
struct AgentProcessIdentity: Hashable, Sendable {
    let pid: Int32
    let startedAt: Int64
}

/// Ce qui est arrivé à une session, tel qu'il est rangé dans son journal.
struct AgentSessionEntry: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case message(AgentMessage), processExited(AgentProcessIdentity) }
    let id: AgentToken
    let at: Date
    let kind: Kind
    /// Processus de l'agent au moment du message.
    var process: AgentProcessIdentity?

    init(_ m: AgentMessage, process: AgentProcessIdentity?) {
        (id, at, kind, self.process) = (m.id, m.at, .message(m), process)
    }

    init(exited p: AgentProcessIdentity, at date: Date) {
        (id, at, kind, process) = (.random(), date, .processExited(p), nil)
    }

    private var order: Int {
        switch kind {
        case .message(let m): m.event.order
        case .processExited: AgentEvent.allCases.count
        }
    }

    static func precedes(_ a: Self, _ b: Self) -> Bool { (a.at, a.order, a.id) < (b.at, b.order, b.id) }
}

/// L'état d'une session, calculé événement par événement. Aucune horloge, aucun effet : mêmes événements, même état.
struct AgentSessionState: Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case notObserved, idle, running, finished, interrupted, failed(AgentFailure), lost(AgentUnknownReason)
    }

    struct Wait: Equatable, Sendable {
        let forAnswer: Bool
        let agent: AgentToken?
        /// nil : signalée par une simple notification, sans l'outil concerné.
        let tool: AgentToken?
        let at: Date
    }

    private(set) var stage = Stage.notObserved
    private(set) var stageAt = Date.distantPast
    private(set) var turnStartedAt: Date?
    private(set) var waits: [Wait] = []
    private(set) var background: Int?
    /// Dernier essai raté, tant qu'aucun autre n'a suivi.
    private(set) var failedAttemptAt: Date?
    /// Attente observée entre un échec et l'essai suivant. L'agent la double à chaque fois.
    private var retryPause: TimeInterval = 0
    private(set) var endedAt: Date?
    private(set) var process: AgentProcessIdentity?
    private var turn: AgentToken?
    /// Tours déjà remplacés : ce qui arrive encore d'eux ne concerne plus l'état actuel.
    private var pastTurns: [AgentToken] = []

    mutating func apply(_ entry: AgentSessionEntry) {
        switch entry.kind {
        case .processExited(let p):
            if process == p, endedAt == nil { end(at: entry.at, reason: .processExited) }
        case .message(let m):
            // Une session fermée ne rouvre qu'avec un vrai début ; ses derniers événements gardent son ancien processus.
            if endedAt == nil { process = entry.process ?? process }
            else if m.event == .sessionStarted || (m.event == .turnStarted && m.agent == nil) { process = entry.process }
            apply(m)
        }
    }

    private mutating func apply(_ m: AgentMessage) {
        if let t = m.turn, pastTurns.contains(t) { return }
        let main = m.agent == nil
        let sameTurn = m.turn == turn

        switch m.event {
        case .sessionStarted:
            retireTurn()
            turnStartedAt = nil
            clearTurnDetails()
            endedAt = nil
            set(.idle, m.at)

        case .turnStarted:
            guard main else { return noteSubagent(m) }
            if stage == .running, sameTurn, turn != nil, background == nil { return }   // reçu deux fois
            if !sameTurn { retireTurn() }
            turn = m.turn
            turnStartedAt = m.at
            clearTurnDetails()
            endedAt = nil
            set(.running, m.at)

        case .activity:
            guard endedAt == nil else { return }
            // L'outil qui rend son résultat ne lève que sa propre attente : un autre peut encore attendre à côté.
            waits.removeAll { $0.agent == m.agent && ($0.tool == nil || m.tool == nil || $0.tool == m.tool) }
            guard main else { return noteSubagent(m) }
            // Un outil coupé par l'interruption peut encore rendre son résultat.
            if stage == .interrupted, sameTurn { return }
            if let f = failedAttemptAt { retryPause = max(0, m.at.timeIntervalSince(f)) }
            failedAttemptAt = nil
            resume(m)

        case .permissionRequested, .answerRequested:
            guard endedAt == nil, !(stage == .interrupted && sameTurn) else { return }
            let forAnswer = m.event == .answerRequested
            if m.tool == nil {
                // Rappel d'une demande déjà connue.
                if waits.isEmpty { waits = [Wait(forAnswer: forAnswer, agent: m.agent, tool: nil, at: m.at)] }
            } else if !waits.contains(where: { $0.agent == m.agent && $0.tool == m.tool && $0.forAnswer == forAnswer }) {
                waits.append(Wait(forAnswer: forAnswer, agent: m.agent, tool: m.tool, at: m.at))
            }
            if main { resume(m) } else { noteSubagent(m) }

        case .attemptFailed:
            guard main, stage != .finished || !sameTurn, stage != .interrupted || !sameTurn else { return }
            if endedAt != nil {
                if case .lost = stage { stage = .failed(.lastAttempt) }
                return
            }
            resume(m)
            failedAttemptAt = m.at

        case .idle:
            guard endedAt == nil, stage == .running, background == nil else { return }
            clearTurnDetails()
            set(.idle, m.at)

        case .turnFinished:
            guard main, acceptsOutcome, !(stage == .interrupted && sameTurn) else { return }
            adoptTurn(m)
            failedAttemptAt = nil
            background = m.background
            if m.background == 0 { waits = [] } else { waits.removeAll { $0.agent == nil } }
            if (m.background ?? 0) > 0 {
                // La réponse est finie, pas le travail. Session déjà fermée : le sort des tâches reste inconnu.
                if endedAt == nil, stage != .running { set(.running, m.at) }
            } else if stage != .finished {
                set(.finished, m.at)
            }

        case .turnFailed:
            guard main, acceptsOutcome, !(stage == .interrupted && sameTurn) else { return }
            adoptTurn(m)
            clearTurnDetails()
            let failed = Stage.failed(m.failure ?? .other)
            if stage != failed { set(failed, m.at) }

        case .interrupted:
            guard main, acceptsOutcome else { return }
            if sameTurn, turn != nil, stage == .finished { return }
            adoptTurn(m)
            clearTurnDetails()
            if stage != .interrupted { set(.interrupted, m.at) }

        case .sessionEnded:
            if endedAt == nil { end(at: m.at, reason: .endedWithoutOutcome) }
        }
    }

    // MARK: Étapes communes

    private mutating func set(_ s: Stage, _ at: Date) { (stage, stageAt) = (s, at) }

    private mutating func clearTurnDetails() { (waits, background, failedAttemptAt, retryPause) = ([], nil, nil, 0) }

    private mutating func retireTurn() {
        if let t = turn { pastTurns = Array((pastTurns + [t]).suffix(8)) }
        turn = nil
    }

    /// Le début du tour a pu être manqué : on adopte celui que l'événement nomme.
    private mutating func adoptTurn(_ m: AgentMessage) {
        guard let t = m.turn, t != turn else { return }
        retireTurn()
        turn = t
    }

    /// L'agent principal travaille, même si le début du tour a été manqué ou si une fin l'avait précédé.
    private mutating func resume(_ m: AgentMessage) {
        let continues = stage == .running && (m.turn == nil || m.turn == turn || turn == nil)
        if !continues && !(m.turn != nil && m.turn == turn && turnStartedAt != nil) { turnStartedAt = m.at }
        adoptTurn(m)
        background = nil
        if stage != .running { set(.running, m.at) }
    }

    /// Un sous-agent prouve que la session travaille seulement si on n'en savait rien.
    private mutating func noteSubagent(_ m: AgentMessage) {
        if stage == .notObserved, endedAt == nil { set(.running, m.at) }
    }

    /// Une fin de tour arrivée après la fermeture n'est utile que si l'issue manque encore.
    private var acceptsOutcome: Bool {
        guard endedAt != nil else { return true }
        if case .lost = stage { return true }
        return stage == .notObserved
    }

    private mutating func end(at date: Date, reason: AgentUnknownReason) {
        endedAt = date
        let wasActive = stage == .running || !waits.isEmpty
        let failedAttempt = failedAttemptAt != nil
        waits = []
        failedAttemptAt = nil
        guard wasActive else { return }
        // Fermée proprement juste après un essai raté : le tour n'a pas abouti. Un processus tué, lui, ne dit rien.
        set(failedAttempt && reason == .endedWithoutOutcome ? .failed(.lastAttempt) : .lost(reason), date)
    }

    // MARK: Lecture à un instant donné

    var isActive: Bool { endedAt == nil && (stage == .running || !waits.isEmpty) }

    /// Quand un échec resté sans suite devient une erreur : après le délai habituel, ou bien au-delà du prochain essai attendu.
    func givesUpAt(_ timings: AgentTimings) -> Date? { failedAttemptAt.map { $0 + max(timings.retryGrace, retryPause * 3) } }

    func phase(at now: Date, lastEventAt: Date, silenceLimit: TimeInterval?, timings: AgentTimings) -> (phase: AgentPhase, since: Date) {
        if waits.isEmpty, stage == .running, let f = failedAttemptAt, let end = givesUpAt(timings), now >= end { return (.failed(.lastAttempt), f) }
        if let quiet = silenceLimit, now >= lastEventAt + quiet { return (.unknown(.silent), lastEventAt + quiet) }
        if let w = waits.first(where: { !$0.forAnswer }) { return (.waitingForPermission, w.at) }
        if let w = waits.first { return (.waitingForAnswer, w.at) }
        switch stage {
        case .notObserved: return (.unknown(.notObserved), stageAt)
        case .idle: return (.inactive, stageAt)
        case .running: return (.working, turnStartedAt ?? stageAt)
        case .finished: return (.finished, stageAt)
        case .interrupted: return (.interrupted, stageAt)
        case .failed(let f): return (.failed(f), stageAt)
        case .lost(let r): return (.unknown(r), stageAt)
        }
    }
}

/// Une session et ses derniers événements. Un message en retard est remis à sa place, puis l'état est recalculé :
/// l'ordre d'arrivée ne change donc rien au résultat.
struct AgentSession: Sendable {
    static let journalLimit = 32

    let key: AgentSessionKey
    private(set) var state = AgentSessionState()
    private var base = AgentSessionState()
    /// Dernier événement sorti du journal : plus ancien que lui, un message arrive trop tard.
    private var baseEntry: AgentSessionEntry?
    private var journal: [AgentSessionEntry] = []

    init(key: AgentSessionKey) { self.key = key }

    var lastEventAt: Date { journal.last?.at ?? baseEntry?.at ?? .distantPast }

    /// false : déjà reçu, ou trop tard pour compter.
    @discardableResult
    mutating func insert(_ entry: AgentSessionEntry) -> Bool {
        if journal.contains(where: { $0.id == entry.id }) { return false }
        if let b = baseEntry, !AgentSessionEntry.precedes(b, entry) { return false }
        let index = journal.lastIndex { AgentSessionEntry.precedes($0, entry) }.map { $0 + 1 } ?? 0
        journal.insert(entry, at: index)
        if index == journal.count - 1 {
            state.apply(entry)
        } else {
            state = base
            for e in journal { state.apply(e) }
        }
        if journal.count > Self.journalLimit {
            let oldest = journal.removeFirst()
            base.apply(oldest)
            baseEntry = oldest
        }
        return true
    }

    /// Au-delà de ce silence, l'état n'est plus affirmé. nil : il peut durer.
    /// Une demande sans réponse attend tant que vit son processus, sauf chez Codex : un même service y tient toutes les
    /// sessions et survit à leur fenêtre, il ne prouve donc rien.
    private func silenceLimit(_ timings: AgentTimings) -> TimeInterval? {
        guard state.isActive else { return nil }
        if state.process == nil { return timings.silence }
        return state.waits.isEmpty || key.provider == .codex ? timings.stall : nil
    }

    func snapshot(at now: Date, timings: AgentTimings) -> AgentSessionSnapshot {
        let p = state.phase(at: now, lastEventAt: lastEventAt, silenceLimit: silenceLimit(timings), timings: timings)
        return AgentSessionSnapshot(id: key, phase: p.phase, since: p.since, turnStartedAt: state.turnStartedAt,
                                    backgroundTasks: state.background, isEnded: state.endedAt != nil)
    }

    /// nil : une demande en attente dans un processus surveillé ne s'oublie pas.
    func expiry(timings: AgentTimings) -> Date? {
        if let e = state.endedAt { return e + timings.endedLifetime }
        if state.isActive, silenceLimit(timings) == nil { return nil }
        return lastEventAt + timings.settledLifetime
    }

    /// Prochain instant où l'état change sans nouvel événement.
    func nextChange(after now: Date, timings: AgentTimings) -> Date? {
        var dates = [expiry(timings: timings)]
        if let quiet = silenceLimit(timings) { dates.append(lastEventAt + quiet) }
        if state.endedAt == nil, let end = state.givesUpAt(timings) { dates.append(end) }
        return dates.compactMap { $0 }.filter { $0 > now }.min()
    }
}

/// Toutes les sessions. Valeur pure : l'heure est toujours donnée par l'appelant.
struct AgentSessionBook: Sendable {
    let timings: AgentTimings
    private(set) var sessions: [AgentSessionKey: AgentSession] = [:]

    init(timings: AgentTimings = AgentTimings()) { self.timings = timings }

    @discardableResult
    mutating func receive(_ m: AgentMessage, process: AgentProcessIdentity?, now: Date) -> Bool {
        let key = AgentSessionKey(provider: m.provider, session: m.session)
        var session = sessions[key] ?? AgentSession(key: key)
        // L'horloge du Mac a reculé : les anciens repères bloqueraient tout ce qui suit.
        if session.lastEventAt > now + AgentMessage.maxFuture { session = AgentSession(key: key) }
        let accepted = session.insert(AgentSessionEntry(m, process: process))
        sessions[key] = session
        prune(now: now, keeping: key)
        return accepted
    }

    mutating func processExited(_ p: AgentProcessIdentity, now: Date) {
        for (key, s) in sessions where s.state.process == p && s.state.endedAt == nil {
            // Un message à peine en avance sur notre horloge ne doit pas passer pour postérieur à la fin.
            sessions[key]?.insert(AgentSessionEntry(exited: p, at: max(now, s.lastEventAt)))
        }
    }

    mutating func prune(now: Date, keeping kept: AgentSessionKey? = nil) {
        sessions = sessions.filter { $0.key == kept || ($0.value.expiry(timings: timings).map { now < $0 } ?? true) }
        guard sessions.count > timings.maxSessions else { return }
        // Trop de sessions : les fermées partent d'abord, puis les inactives, puis les plus anciennes.
        func weight(_ s: AgentSession) -> Int { s.state.endedAt != nil ? 0 : s.state.isActive ? 2 : 1 }
        let victims = sessions.values.filter { $0.key != kept }
            .sorted { (weight($0), $0.lastEventAt, $0.key.session) < (weight($1), $1.lastEventAt, $1.key.session) }
        for v in victims.prefix(sessions.count - timings.maxSessions) { sessions[v.key] = nil }
    }

    /// Processus dont la disparition apprendrait quelque chose.
    var watchedProcesses: Set<AgentProcessIdentity> {
        Set(sessions.values.compactMap { $0.state.endedAt == nil ? $0.state.process : nil })
    }

    func nextChange(after now: Date) -> Date? { sessions.values.compactMap { $0.nextChange(after: now, timings: timings) }.min() }

    func overview(at now: Date) -> AgentOverview {
        AgentOverview(sessions: sessions.values.map { $0.snapshot(at: now, timings: timings) }
            .filter { !($0.isEnded && ($0.phase == .inactive || $0.phase == .unknown(.notObserved))) }
            .sorted { ($0.provider.rawValue, $0.id.session) < ($1.provider.rawValue, $1.id.session) })
    }
}
