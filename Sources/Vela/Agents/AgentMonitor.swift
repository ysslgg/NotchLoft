import AgentBridge
import Combine
import Foundation

/// Tient les sessions à jour : messages reçus, processus disparus, délais écoulés.
/// Rien ne tourne en boucle : un réveil n'est armé que si un état doit changer tout seul.
actor AgentTracker {
    private var book: AgentSessionBook
    private let now: @Sendable () -> Date
    private let publish: @Sendable (AgentOverview) -> Void
    private var watchers: [AgentProcessIdentity: DispatchSourceProcess] = [:]
    private var alarm: Task<Void, Never>?
    private var alarmDate: Date?
    private var published = AgentOverview.empty
    private var stopped = false

    init(timings: AgentTimings = AgentTimings(), now: @escaping @Sendable () -> Date = { Date() },
         publish: @escaping @Sendable (AgentOverview) -> Void) {
        book = AgentSessionBook(timings: timings)
        (self.now, self.publish) = (now, publish)
    }

    deinit {
        alarm?.cancel()
        watchers.values.forEach { $0.cancel() }
    }

    var watchedCount: Int { watchers.count }
    var hasAlarm: Bool { alarm != nil }

    func receive(_ m: AgentMessage) {
        guard !stopped else { return }
        // Déjà disparu à la réception : une identité qui ne correspond à rien, que la surveillance déclare aussitôt finie.
        let process = m.pid.map { AgentProcessIdentity.running($0) ?? AgentProcessIdentity(pid: $0, startedAt: 0) }
        book.receive(m, process: process, now: now())
        update()
    }

    /// Réévalue les délais. Sert à l'alarme, et à l'interface au réveil du Mac si elle le souhaite.
    func refresh() {
        guard !stopped else { return }
        book.prune(now: now())
        update()
    }

    func stop() {
        stopped = true
        alarm?.cancel()
        (alarm, alarmDate) = (nil, nil)
        watchers.values.forEach { $0.cancel() }
        watchers = [:]
        book = AgentSessionBook(timings: book.timings)
    }

    private func update() {
        watchProcesses()
        let date = now()
        let overview = book.overview(at: date)
        if overview != published {
            published = overview
            publish(overview)
        }
        schedule(book.nextChange(after: date), from: date)
    }

    // MARK: Processus

    private func watchProcesses() {
        let wanted = book.watchedProcesses
        for p in watchers.keys where !wanted.contains(p) { watchers.removeValue(forKey: p)?.cancel() }
        for p in wanted where watchers[p] == nil {
            let source = DispatchSource.makeProcessSource(identifier: p.pid, eventMask: .exit, queue: .global(qos: .utility))
            source.setEventHandler { [weak self] in Task { await self?.exited(p) } }
            source.resume()
            watchers[p] = source
            // Disparu entre la réception et la surveillance.
            if AgentProcessIdentity.running(p.pid) != p { Task { [weak self] in await self?.exited(p) } }
        }
    }

    private func exited(_ p: AgentProcessIdentity) {
        guard !stopped, watchers[p] != nil else { return }
        book.processExited(p, now: now())
        update()
    }

    // MARK: Alarme

    /// Compte à rebours en temps d'éveil : le Mac en veille n'est pas réveillé, et un agent retrouve
    /// au réveil le temps qu'il lui restait.
    private func schedule(_ date: Date?, from start: Date) {
        guard date != alarmDate else { return }
        alarm?.cancel()
        (alarm, alarmDate) = (nil, date)
        guard let date else { return }
        let delay = max(date.timeIntervalSince(start), 0) + 0.01
        alarm = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(min(delay / 10, 5)), clock: .suspending)
            guard !Task.isCancelled else { return }
            await self?.alarmFired()
        }
    }

    private func alarmFired() {
        (alarm, alarmDate) = (nil, nil)
        refresh()
    }
}

/// Point d'entrée de l'interface. Rien ne démarre tant que `start()` n'est pas appelé : c'est AgentActivity qui s'en charge.
@MainActor
final class AgentMonitor: ObservableObject {
    @Published private(set) var overview = AgentOverview.empty
    @Published private(set) var isRunning = false

    private let directory: URL
    private let timings: AgentTimings
    private var server: AgentSocketServer?
    private var tracker: AgentTracker?
    private var tasks: [Task<Void, Never>] = []

    init(directory: URL = AgentSocketPath.defaultDirectory, timings: AgentTimings = AgentTimings()) {
        (self.directory, self.timings) = (directory, timings)
    }

    func start() throws {
        guard !isRunning else { return }
        // Files bornées : un émetteur emballé ne peut pas remplir la mémoire.
        let (messages, message) = AsyncStream.makeStream(of: AgentMessage.self, bufferingPolicy: .bufferingNewest(512))
        let (overviews, publish) = AsyncStream.makeStream(of: AgentOverview.self, bufferingPolicy: .bufferingNewest(1))
        let server = AgentSocketServer(directory: directory) { message.yield($0) }
        try server.start()
        let tracker = AgentTracker(timings: timings) { publish.yield($0) }
        (self.server, self.tracker) = (server, tracker)
        tasks = [
            Task.detached(priority: .utility) { for await m in messages { await tracker.receive(m) } },
            Task { [weak self] in
                for await o in overviews where !Task.isCancelled { self?.overview = o }
            },
        ]
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        server?.stop()
        tasks.forEach { $0.cancel() }
        if let tracker { Task { await tracker.stop() } }
        (server, tracker, tasks) = (nil, nil, [])
        overview = .empty
        isRunning = false
    }
}
