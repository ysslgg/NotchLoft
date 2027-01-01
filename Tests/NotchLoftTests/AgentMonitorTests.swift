import AgentBridge
import Darwin
import Foundation
import Testing
@testable import NotchLoft

/// Vrais sockets et vrais processus, mais dans un dossier jetable et avec des événements inventés.
@MainActor
@Suite("Agents : réception", .serialized)
final class AgentMonitorTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nl-\(UUID().uuidString.prefix(8))")
    var path: String { directory.appendingPathComponent(AgentSocketPath.socket).path }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func message(_ e: AgentEvent, session: String = "s1", provider: AgentProviderID = .claudeCode, pid: Int32? = getpid(), ago: Double = 0, background: Int? = nil) -> AgentMessage {
        let s = AgentScript(provider: provider, session: session)
        var m = s.make(e, 0, background: background)
        m.at = Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 - ago) * 1000).rounded() / 1000)
        m.pid = pid
        return m
    }

    @discardableResult
    private func send(_ m: AgentMessage) -> Bool { AgentSocketClient.send(m.encoded(), to: directory) }

    private func until(_ seconds: Double = 5, _ condition: () async -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await condition()
    }

    private func mode(_ p: String) -> mode_t {
        var st = stat()
        return lstat(p, &st) == 0 ? st.st_mode & 0o777 : 0
    }

    private func descriptors() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }

    private func connection() -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        #expect(AgentSocketPath.withAddress(path) { connect(fd, $0, $1) } == 0)
        return fd
    }

    private func child() throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["60"]
        try p.run()
        return p
    }

    @Test("De bout en bout : deux agents, une session chacun, jusqu'à l'état publié")
    func endToEnd() async throws {
        let monitor = AgentMonitor(directory: directory)
        #expect(!send(message(.turnStarted)), "rien n'écoute encore")
        try monitor.start()
        #expect(send(message(.turnStarted, ago: 2)) && send(message(.turnStarted, provider: .codex, ago: 2)))
        #expect(await until { monitor.overview.sessions.map(\.phase) == [.working, .working] })
        send(message(.turnFinished, ago: 1, background: 0))
        #expect(await until { monitor.overview.sessions(of: .claudeCode).first?.phase == .finished })
        #expect(monitor.overview.sessions(of: .codex).first?.phase == .working)
        monitor.stop()
        #expect(monitor.overview == .empty && !FileManager.default.fileExists(atPath: path))
    }

    @Test("Accès réservé à l'utilisateur, un seul récepteur à la fois")
    func access() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        let a = AgentSocketServer(directory: directory) { _ in }, b = AgentSocketServer(directory: directory) { _ in }
        try a.start()
        #expect(mode(directory.path) == 0o700 && mode(path) == 0o600)
        #expect(throws: AgentSocketError.alreadyRunning) { try b.start() }
        #expect(send(message(.turnStarted)), "l'échec du second ne casse pas le premier")
        a.stop()
        try b.start()
        #expect(send(message(.turnStarted)))
        b.stop()
    }

    @Test("Emplacement suspect : refusé, et laissé intact")
    func unsafe() throws {
        let server = AgentSocketServer(directory: directory) { _ in }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try Data("à garder".utf8).write(to: URL(fileURLWithPath: path))
        #expect(throws: AgentSocketError.unsafeLocation) { try server.start() }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "à garder")
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("nl-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory)
        defer { try? FileManager.default.removeItem(at: link) }
        #expect(throws: AgentSocketError.unsafeLocation) { try AgentSocketServer(directory: link) { _ in }.start() }
        let long = directory.appendingPathComponent(String(repeating: "x", count: 100))
        #expect(throws: AgentSocketError.pathTooLong) { try AgentSocketServer(directory: long) { _ in }.start() }
    }

    @Test("Déconnexion et reconnexion, y compris après un plantage")
    func reconnect() async throws {
        let monitor = AgentMonitor(directory: directory)
        for _ in 0..<3 {
            try monitor.start()
            #expect(send(message(.turnStarted)))
            #expect(await until { monitor.overview.sessions.count == 1 })
            monitor.stop()
            #expect(!send(message(.turnStarted)))
        }
        // Un plantage laisse son socket derrière lui.
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #expect(AgentSocketPath.withAddress(path) { bind(fd, $0, $1) } == 0)
        close(fd)
        #expect(FileManager.default.fileExists(atPath: path))
        try monitor.start()
        #expect(send(message(.turnStarted)))
        #expect(await until { monitor.overview.sessions.count == 1 })
        monitor.stop()
    }

    @Test("Messages invalides, trop gros, tronqués ou muets : refusés sans gêner les autres")
    func hostile() async throws {
        let received = Counter()
        let server = AgentSocketServer(directory: directory) { _ in received.add() }
        try server.start()
        let before = descriptors()
        AgentSocketClient.send(Data("n'importe quoi".utf8), to: directory)
        AgentSocketClient.send(Data(repeating: 65, count: 200_000), to: directory)
        AgentSocketClient.send(message(.turnStarted).encoded().dropLast(5), to: directory)
        AgentSocketClient.send(Data(), to: directory)   // simple vérification de présence : ni message, ni refus
        let mute = connection()
        defer { close(mute) }
        #expect(send(message(.turnStarted)))
        #expect(await until { received.value == 1 && server.rejectedCount == 3 })
        #expect(server.clientCount == 1, "la connexion muette attend son délai")
        #expect(await until { server.clientCount == 0 })
        #expect(server.rejectedCount == 4)
        // Compte de tout le processus : les autres tests en ouvrent aussi un instant. Une fuite, elle, resterait.
        #expect(await until { self.descriptors() <= before + 1 })
        server.stop()
    }

    @Test("Afflux : tout ce qui est déposé arrive, rien ne fuit")
    func burst() async throws {
        let received = Counter()
        let before = descriptors()
        let server = AgentSocketServer(directory: directory) { _ in received.add() }
        try server.start()
        let dir = directory, payload = message(.activity).encoded()
        let sent = await withTaskGroup(of: Int.self) { g in
            for _ in 0..<8 { g.addTask { (0..<100).reduce(0) { n, _ in n + (AgentSocketClient.send(payload, to: dir) ? 1 : 0) } } }
            var total = 0
            for await n in g { total += n }
            return total
        }
        // Sans aucune pause entre 800 envois, la file du système (128 places) peut en refuser : l'expéditeur le sait alors.
        #expect(sent >= 128)
        #expect(await until { received.value == sent })
        #expect(server.rejectedCount == 0)
        #expect(server.clientCount == 0)
        server.stop()
        #expect(await until { self.descriptors() <= before })
    }

    @Test("Trop de connexions muettes : les suivantes patientent, puis passent")
    func crowd() async throws {
        let received = Counter()
        let server = AgentSocketServer(directory: directory) { _ in received.add() }
        try server.start()
        let fds = (0..<70).map { _ in connection() }
        #expect(await until { server.clientCount == AgentSocketServer.maxClients })
        #expect(send(message(.turnStarted)) && received.value == 0)
        fds.forEach { close($0) }
        #expect(await until { received.value == 1 && server.clientCount == 0 })
        // Arrêt alors que l'écoute est suspendue.
        let others = (0..<70).map { _ in connection() }
        #expect(await until { server.clientCount == AgentSocketServer.maxClients })
        server.stop()
        #expect(server.clientCount == 0)
        others.forEach { close($0) }
    }

    @Test("Vrai processus tué : inconnu, même s'il avait déjà disparu avant son dernier message")
    func killed() async throws {
        let monitor = AgentMonitor(directory: directory)
        try monitor.start()
        let a = try child()
        send(message(.turnStarted, pid: a.processIdentifier))
        #expect(await until { monitor.overview.sessions.first?.phase == .working })
        kill(a.processIdentifier, SIGKILL)
        #expect(await until { monitor.overview.sessions.first?.phase == .unknown(.processExited) })
        a.waitUntilExit()
        send(message(.turnStarted, session: "s2", pid: a.processIdentifier))
        #expect(await until { monitor.overview.sessions.count == 2 && monitor.overview.sessions.allSatisfy { $0.phase == .unknown(.processExited) } })
        monitor.stop()
    }

    @Test("Un processus d'un autre utilisateur n'est jamais suivi")
    func foreignProcess() {
        #expect(AgentProcessIdentity.running(1) == nil)
        #expect(AgentProcessIdentity.running(getpid()) == AgentProcessIdentity.running(getpid()))
        #expect(AgentProcessIdentity.running(getpid()) != nil)
    }

    @Test("Un essai raté devient une erreur par la seule alarme, puis plus rien n'est armé après l'arrêt")
    func alarm() async throws {
        var timings = AgentTimings()
        timings.retryGrace = 0.2
        timings.endedLifetime = 0.4
        let seen = Recorder()
        let tracker = AgentTracker(timings: timings) { seen.add($0) }
        await tracker.receive(message(.attemptFailed, provider: .codex))
        #expect(await until { seen.last?.sessions.first?.phase == .failed(.lastAttempt) })
        #expect(await tracker.watchedCount == 1)
        // Fermée : oubliée d'elle-même, processus relâché, plus aucune alarme.
        await tracker.receive(message(.sessionEnded, provider: .codex))
        #expect(await tracker.watchedCount == 0)
        #expect(await until { seen.last?.sessions.isEmpty == true })
        #expect(await tracker.hasAlarm == false)
        await tracker.receive(message(.turnStarted))
        await tracker.stop()
        #expect(await tracker.watchedCount == 0)
        #expect(await tracker.hasAlarm == false)
        let count = seen.count
        await tracker.receive(message(.turnStarted, session: "après"))
        #expect(seen.count == count)
    }

    @Test("Un état inchangé n'est pas republié")
    func quiet() async {
        let seen = Recorder()
        let tracker = AgentTracker { seen.add($0) }
        for i in 0..<50 { await tracker.receive(message(i == 0 ? .turnStarted : .activity, ago: 1 - Double(i) / 100)) }
        #expect(seen.count == 1)
        await tracker.stop()
    }

    @Test("Arrêt et abandon : tout est rendu à la mémoire")
    func released() async throws {
        weak var tracker: AgentTracker?
        weak var server: AgentSocketServer?
        weak var monitor: AgentMonitor?
        do {
            let t = AgentTracker { _ in }
            await t.receive(message(.turnStarted))
            let s = AgentSocketServer(directory: directory) { _ in }
            try s.start()
            (tracker, server) = (t, s)
        }
        #expect(await until { tracker == nil && server == nil })
        do {
            let m = AgentMonitor(directory: directory)
            try m.start()   // le récepteur abandonné a bien rendu la place
            monitor = m
        }
        #expect(await until { monitor == nil })
        #expect(await until { !FileManager.default.fileExists(atPath: self.path) })
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func add() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [AgentOverview] = []
    func add(_ o: AgentOverview) { lock.withLock { all.append(o) } }
    var last: AgentOverview? { lock.withLock { all.last } }
    var count: Int { lock.withLock { all.count } }
}
