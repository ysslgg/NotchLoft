import AgentBridge
import AppKit
import Combine
import Network

/// Ce que l'utilisateur a choisi. Rien n'est lu sans un fournisseur coché.
struct AgentQuotaOptions: Equatable {
    var providers: Set<AgentProviderID> = []
    var automatic = true
    var interval: TimeInterval = 15 * 60
    /// Parts restantes, en %, qui déclenchent une alerte.
    var thresholds: Set<Int> = []
}

/// Ce qui est gardé entre deux lancements : des pourcentages, des heures et les seuils déjà signalés. Ni compte, ni réponse.
struct AgentQuotaMemory: Equatable, Codable, Sendable {
    /// La fenêtre dont le seuil a été signalé, et le plus bas signalé.
    struct Alerted: Equatable, Codable, Sendable { var resetsAt: Date?; var percentUsed: Double; var level: Int }

    var report: AgentQuotaReport?
    var alerted: [String: Alerted] = [:]
}

/// Un seuil franchi, prêt à être annoncé.
struct AgentQuotaAlert: Equatable, Sendable {
    let provider: AgentProviderID
    let window: AgentQuotaWindow
    let level: Int
    var percentLeft: Int { window.percentLeft }
}

// MARK: - Quand lire

/// Le rythme des lectures, sans horloge ni état caché : une date est due, ou ne l'est pas.
enum AgentQuotaPace {
    /// Entre deux lectures d'un même fournisseur, quelle que soit leur origine.
    static let minimumGap: TimeInterval = 60
    /// À l'ouverture de la page, un chiffre plus récent suffit.
    static let fresh: TimeInterval = 5 * 60
    /// Après l'heure annoncée, le fournisseur a le temps de remettre son compteur à zéro.
    static let afterReset: TimeInterval = 45

    /// Attente après des échecs répétés.
    static func delay(after problem: AgentQuotaState.Unavailable, failures: Int, interval: TimeInterval) -> TimeInterval? {
        let n = max(0, failures - 1)
        func step(_ d: [Double]) -> TimeInterval { d[min(n, d.count - 1)] * 60 }
        switch problem {
        // Chercher le programme ne lance rien ; il sera relu quand la page s'ouvrira ou à la main.
        case .notInstalled, .notTrusted: return nil
        // Le retour du réseau, lui, est signalé tout de suite.
        case .offline: return interval
        case .limited: return step([15, 30, 60, 120])
        case .signedOut, .unknownFormat: return step([60, 120, 240])
        // Claude Code répond ainsi juste avant de se déclarer déconnecté : la vraie raison se lit au passage suivant.
        case .notProvided: return step([5, 60, 120, 240])
        case .failed, .timedOut: return step([2, 5, 15, 30, 60])
        case .neverRead, .cancelled: return 0
        }
    }

    /// Prochaine lecture automatique. nil : rien à prévoir.
    static func next(_ state: AgentQuotaState, lastStart: Date?, failures: Int, interval: TimeInterval) -> Date? {
        let floor = lastStart.map { $0 + minimumGap } ?? .distantPast
        if let problem = state.problem {
            guard let wait = delay(after: problem, failures: failures, interval: interval) else { return nil }
            return max(floor, (lastStart ?? .distantPast) + wait)
        }
        guard let r = state.report else { return floor }
        // Seule une réinitialisation postérieure à la lecture compte : sinon une heure déjà passée relancerait sans fin.
        let reset = r.windows.compactMap(\.resetsAt).filter { $0 > r.readAt }.min().map { $0 + afterReset }
        return max(floor, min(r.readAt + interval, reset ?? .distantFuture))
    }
}

// MARK: - Seuils

enum AgentQuotaThresholds {
    static let all = [20, 10, 5, 0]

    /// Compare une lecture fraîche à ce qui a déjà été signalé. Une seule alerte par fenêtre : le seuil le plus bas franchi.
    static func check(_ r: AgentQuotaReport, memory: [String: AgentQuotaMemory.Alerted], thresholds: Set<Int>, now: Date)
        -> (alerts: [AgentQuotaAlert], memory: [String: AgentQuotaMemory.Alerted]) {
        var next: [String: AgentQuotaMemory.Alerted] = [:], alerts: [AgentQuotaAlert] = []
        for w in r.windows {
            // Une fenêtre absente d'une réponse puis revenue n'oublie pas ses alertes : voir plus bas.
            let old = memory[w.id].flatMap { isNewWindow(w, after: $0, now: now) ? nil : $0 }
            next[w.id] = old.map { .init(resetsAt: w.resetsAt ?? $0.resetsAt, percentUsed: w.percentUsed, level: $0.level) }
            guard w.isCurrent(at: now), let level = thresholds.filter({ w.percentLeft <= $0 }).min(), level < old?.level ?? .max else { continue }
            next[w.id] = .init(resetsAt: w.resetsAt, percentUsed: w.percentUsed, level: level)
            alerts.append(AgentQuotaAlert(provider: r.provider, window: w, level: level))
        }
        for (id, m) in memory where next[id] == nil && !r.windows.contains(where: { $0.id == id }) { next[id] = m }
        return (alerts, next)
    }

    /// Une nouvelle fenêtre est confirmée par le fournisseur : l'heure de fin a avancé, et l'ancienne est passée ou la part
    /// utilisée a baissé. Une heure de fin qui bouge de quelques secondes ne suffit pas.
    static func isNewWindow(_ w: AgentQuotaWindow, after old: AgentQuotaMemory.Alerted, now: Date) -> Bool {
        let dropped = w.percentUsed < old.percentUsed
        guard let before = old.resetsAt, let after = w.resetsAt else { return dropped }
        return after > before + 60 && (now >= before || dropped)
    }
}

// MARK: - Mémoire

/// Un petit fichier, lisible par l'utilisateur seul.
struct AgentQuotaStore: Sendable {
    let file: URL

    static var live: AgentQuotaStore {
        AgentQuotaStore(file: AppData.directory.appendingPathComponent("Quotas/quotas.json"))
    }

    func load() -> [AgentProviderID: AgentQuotaMemory] {
        guard let d = try? Data(contentsOf: file), d.count < 1 << 20,
              let all = try? JSONDecoder().decode([String: AgentQuotaMemory].self, from: d) else { return [:] }
        return all.reduce(into: [:]) { r, e in
            // Un fichier modifié à la main ne fait pas passer le quota d'un fournisseur pour celui de l'autre.
            guard let p = AgentProviderID(rawValue: e.key), e.value.report.map({ $0.provider == p && $0.windows.allSatisfy { (0...100).contains($0.percentUsed) } }) ?? true else { return }
            r[p] = e.value
        }
    }

    func save(_ all: [AgentProviderID: AgentQuotaMemory]) {
        guard !all.isEmpty else { return erase() }
        let fm = FileManager.default, folder = file.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            let d = try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: all.map { ($0.key.rawValue, $0.value) }))
            try d.write(to: file, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            NSLog("NotchLoft: could not save quotas")
        }
    }

    func erase() {
        try? FileManager.default.removeItem(at: file)
        rmdir(file.deletingLastPathComponent().path)
    }
}

// MARK: - Centre

/// Décide quand lire, garde la dernière valeur fiable et signale les seuils. Aucun programme ne reste ouvert entre deux lectures.
@MainActor
final class AgentQuotaCenter: ObservableObject {
    static let shared = {
        let c = AgentQuotaCenter(readers: liveReaders, store: .live, activity: .shared)
        c.deliver = AgentQuotaAlerts.deliver
        c.withdraw = AgentQuotaAlerts.withdraw
        return c
    }()

    /// Lectures en cours.
    @Published private(set) var reading: Set<AgentProviderID> = []
    /// Lus il y a moins d'une minute : le bouton attend.
    @Published private(set) var resting: Set<AgentProviderID> = []

    /// Rend faux si l'alerte n'a pas pu être montrée : elle sera proposée à la lecture suivante.
    var deliver: @MainActor (AgentQuotaAlert) -> Bool = { _ in true }

    var withdraw: @MainActor (AgentProviderID) -> Void = { _ in }

    private let readers: [AgentProviderID: AgentQuotaReader]
    private let store: AgentQuotaStore
    private weak var activity: AgentActivity?
    private let now: () -> Date
    private let usesTimers: Bool

    private(set) var options = AgentQuotaOptions()
    private var states: [AgentProviderID: AgentQuotaState] = [:]
    private var memory: [AgentProviderID: AgentQuotaMemory] = [:]
    private var lastStart: [AgentProviderID: Date] = [:]
    private var failures: [AgentProviderID: Int] = [:]
    private var tasks: [AgentProviderID: Task<Void, Never>] = [:]
    private var alarm: Task<Void, Never>?
    private(set) var alarmDate: Date?
    private var loaded = false, asleep = false
    private(set) var online = true
    private var path: NWPathMonitor?
    private var pathIsUp = true
    private var observers: [NSObjectProtocol] = []

    init(readers: [AgentQuotaReader], store: AgentQuotaStore, activity: AgentActivity?, usesTimers: Bool = true, now: @escaping () -> Date = { Date() }) {
        self.readers = Dictionary(uniqueKeysWithValues: readers.map { ($0.provider, $0) })
        (self.store, self.activity, self.usesTimers, self.now) = (store, activity, usesTimers, now)
    }

    func state(_ p: AgentProviderID) -> AgentQuotaState? { options.providers.contains(p) ? states[p] ?? .unavailable(.neverRead) : nil }

    // MARK: Réglages

    /// Sans effet si rien ne change. Un fournisseur retiré emporte ses données.
    func apply(_ o: AgentQuotaOptions) {
        guard o != options || !loaded else { return }
        let before = loaded ? options.providers : []
        options = o
        if !loaded {
            loaded = true
            // Rien à suivre : un fichier d'avant est effacé sans être lu.
            memory = o.providers.isEmpty ? [:] : store.load()
            for (p, m) in memory { states[p] = m.report.map { .known($0) } }
        }
        let gone = Set(memory.keys).union(states.keys).union(before).subtracting(o.providers)
        for p in gone { forget(p) }
        if !gone.isEmpty || o.providers.isEmpty { save() }
        for p in o.providers { publish(p) }
        watch(!o.providers.isEmpty)
        schedule()
    }

    private func forget(_ p: AgentProviderID) {
        tasks[p]?.cancel()
        (states[p], memory[p], failures[p]) = (nil, nil, nil)
        withdraw(p)
        activity?.setQuota(nil, of: p)
    }

    /// « Effacer les données de quotas » : tout repart de zéro, sans changer les choix de l'utilisateur.
    func erase() {
        for p in AgentProviderID.allCases { forget(p) }
        store.erase()
        for p in options.providers { publish(p) }
        schedule()
    }

    var hasData: Bool { memory.values.contains { $0.report != nil || !$0.alerted.isEmpty } }

    // MARK: Lire

    func canRead(_ p: AgentProviderID) -> Bool {
        // `now() < $0` : l'horloge du Mac a été reculée, l'attente n'a plus de sens.
        options.providers.contains(p) && tasks[p] == nil && (lastStart[p].map { now() >= $0 + AgentQuotaPace.minimumGap || now() < $0 } ?? true)
    }

    /// À la demande de l'utilisateur.
    @discardableResult
    func refresh(_ p: AgentProviderID) -> Bool { canRead(p) && start(p) }

    func refreshAll() { AgentProviderID.allCases.forEach { refresh($0) } }

    /// La page s'ouvre : les chiffres de plus de cinq minutes sont relus, si l'utilisateur laisse l'app le faire.
    func pageOpened() {
        guard options.automatic else { return }
        for p in options.providers where canRead(p) {
            switch states[p]?.problem {
            case nil:
                // `isCurrent` : un chiffre d'avant la réinitialisation n'est pas récent, quel que soit son âge.
                if let r = states[p]?.report, (r.readAt..<r.readAt + AgentQuotaPace.fresh).contains(now()), r.windows.allSatisfy({ $0.isCurrent(at: now()) }) { continue }
            case .limited, .failed, .timedOut, .signedOut, .notProvided, .unknownFormat:
                // L'attente en cours vaut aussi pour la page : ouvrir l'encoche dix fois ne fait pas dix tentatives.
                if let d = AgentQuotaPace.next(states[p]!, lastStart: lastStart[p], failures: failures[p] ?? 0, interval: options.interval), d > now() { continue }
            case .offline, .notInstalled, .notTrusted, .neverRead, .cancelled: break
            }
            start(p)
        }
    }

    /// Lit ce qui est dû. Appelé par l'alarme, le réveil et le retour du réseau : trois signaux, une seule règle.
    func tick() {
        guard options.automatic, !asleep else { return }
        for p in options.providers where canRead(p) { if let d = due(p), d <= now() { start(p) } }
        schedule()
    }

    func due(_ p: AgentProviderID) -> Date? {
        guard options.automatic, options.providers.contains(p), tasks[p] == nil else { return nil }
        // Lu « dans le futur » : l'horloge a changé depuis, le chiffre est à relire.
        if let r = states[p]?.report, r.readAt > now() + AgentQuotaPace.minimumGap { return now() }
        return AgentQuotaPace.next(states[p] ?? .unavailable(.neverRead), lastStart: lastStart[p], failures: failures[p] ?? 0, interval: options.interval)
    }

    @discardableResult
    private func start(_ p: AgentProviderID) -> Bool {
        guard let reader = readers[p], !asleep else { return false }
        // Sans réseau, lancer le programme ne servirait à rien : il attendrait pour rien, ou rendrait d'anciens chiffres.
        guard online else { apply(.unavailable(.offline), to: p); return false }
        lastStart[p] = now()
        reading.insert(p)
        rest(p)
        activity?.setReading(true, of: p)
        tasks[p] = Task { [weak self] in
            let s = await reader.read()
            self?.finish(p, s, cancelled: Task.isCancelled)
        }
        return true
    }

    private func finish(_ p: AgentProviderID, _ s: AgentQuotaState, cancelled: Bool) {
        tasks[p] = nil
        reading.remove(p)
        activity?.setReading(false, of: p)
        // Fournisseur décoché, ou données effacées, pendant la lecture : sa réponse ne revient pas par la fenêtre.
        if !cancelled, options.providers.contains(p) { apply(s, to: p) }
        schedule()
    }

    private func apply(_ s: AgentQuotaState, to p: AgentProviderID) {
        switch s {
        case .known(let r):
            failures[p] = 0
            states[p] = s
            var m = memory[p] ?? AgentQuotaMemory()
            m.report = r
            let (alerts, next) = AgentQuotaThresholds.check(r, memory: m.alerted, thresholds: options.thresholds, now: now())
            let old = m.alerted
            m.alerted = next
            // Une alerte non montrée n'est pas comptée.
            for a in alerts where !deliver(a) { m.alerted[a.window.id] = old[a.window.id].flatMap { AgentQuotaThresholds.isNewWindow(a.window, after: $0, now: now()) ? nil : $0 } }
            memory[p] = m
            save()
        case .unavailable(let u), .outdated(_, let u):
            if u != .offline { failures[p, default: 0] += 1 }
            // Déconnecté ou programme disparu : le compte a pu changer, l'ancien chiffre n'est peut-être plus le sien.
            let keeps = ![.signedOut, .notInstalled, .notTrusted].contains(u)
            if let r = states[p]?.report, keeps {
                states[p] = .outdated(r, u)
            } else {
                states[p] = .unavailable(u)
                if memory[p]?.report != nil { memory[p] = nil; save() }
            }
        }
        publish(p)
    }

    private func publish(_ p: AgentProviderID) { activity?.setQuota(state(p), of: p) }
    private func save() { store.save(memory.filter { $0.value.report != nil || !$0.value.alerted.isEmpty }) }

    /// Le bouton se réactive de lui-même au bout d'une minute.
    private func rest(_ p: AgentProviderID) {
        resting.insert(p)
        guard usesTimers else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(AgentQuotaPace.minimumGap + 0.1))
            self?.resting.remove(p)
        }
    }

    // MARK: Signaux du Mac

    /// Une seule alarme, pour la prochaine lecture due. Aucune quand rien n'est à lire, ou quand le Mac dort.
    private func schedule() {
        let d = asleep || !online ? nil : options.providers.compactMap(due).min()
        guard d != alarmDate || (d != nil && alarm == nil) else { return }
        alarm?.cancel()
        (alarm, alarmDate) = (nil, d)
        guard let d, usesTimers else { return }
        alarm = Task { [weak self, now] in
            // Tolérance large : macOS regroupe ce réveil avec d'autres.
            try? await Task.sleep(for: .seconds(max(1, d.timeIntervalSince(now()))), tolerance: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            (self.alarm, self.alarmDate) = (nil, nil)
            self.tick()
        }
    }

    func sleepChanged(_ on: Bool) {
        asleep = on
        if on { schedule() } else { tick() }
    }

    /// Une coupure compte tout de suite ; un retour, s'il tient : le réseau est souvent annoncé un instant avant de fonctionner.
    func pathChanged(_ on: Bool, settle: TimeInterval = 3) {
        pathIsUp = on
        guard on else { return networkChanged(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
            MainActor.assumeIsolated { if let self, self.pathIsUp { self.networkChanged(true) } }
        }
    }

    func networkChanged(_ on: Bool) {
        guard on != online else { return }
        online = on
        guard on else { return schedule() }
        // Ce que la coupure a fait échouer est repris tout de suite, à une minute près.
        for p in options.providers { if [.offline, .failed, .timedOut].contains(states[p]?.problem) { failures[p] = 0; if let r = states[p]?.report { states[p] = .outdated(r, .cancelled) } else { states[p] = .unavailable(.cancelled) } } }
        tick()
        for p in options.providers { publish(p) }
    }

    private func watch(_ on: Bool) {
        guard usesTimers, on == (path == nil) else { return }
        let center = NSWorkspace.shared.notificationCenter
        guard on else {
            path?.cancel()
            path = nil
            observers.forEach(center.removeObserver)
            observers = []
            return
        }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] p in
            let ok = p.status == .satisfied
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.pathChanged(ok) } }
        }
        m.start(queue: .global(qos: .utility))
        path = m
        observers = [(NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false)].map { name, sleeping in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if sleeping { return MainActor.assumeIsolated { self?.sleepChanged(true) } }
                // Au réveil, le réseau met quelques secondes à revenir.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in MainActor.assumeIsolated { self?.sleepChanged(false) } }
            }
        }
    }

    // MARK: Programmes de ce Mac

    private static var liveReaders: [AgentQuotaReader] {
        let c = AgentConnection.live
        #if DEBUG
        // Aide aux essais : NOTCHLOFT_QUOTA_HOME lit les quotas d'un autre dossier personnel que celui, isolé, de l'app essayée.
        let home = ProcessInfo.processInfo.environment["NOTCHLOFT_QUOTA_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? c.home
        #else
        let home = c.home
        #endif
        let all: [AgentQuotaReader] = [ClaudeQuotaReader(program: AgentQuotaProgram(candidates: c.claudePrograms, team: "Q6L2SF6YDW"), home: home),
                CodexQuotaReader(program: AgentQuotaProgram(candidates: c.codexPrograms, team: "2DC432GLL2"), home: home)]
        return all.filter { AgentQuotaSupport.providers.contains($0.provider) }
    }
}
