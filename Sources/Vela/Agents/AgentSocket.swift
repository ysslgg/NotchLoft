import AgentBridge
import Darwin
import Foundation

enum AgentSocketError: Error, Equatable {
    /// Une autre copie de Vela écoute déjà.
    case alreadyRunning
    /// Le dossier ou l'emplacement du socket n'est pas à nous, ou n'est pas ce qu'on attend : on n'y touche pas.
    case unsafeLocation
    case pathTooLong
    case system(Int32)
}

/// Reçoit les messages des agents. Un message par connexion, jamais de réponse, rien d'écrit dans un journal.
///
/// `@unchecked Sendable` : tout l'état modifiable n'est lu et écrit que sur `queue`. Une file, et non un acteur, parce que
/// les sources Dispatch y livrent leurs événements et que `assumeIsolated` n'y est pas utilisable sous macOS 14.
final class AgentSocketServer: @unchecked Sendable {
    static let maxClients = 64
    static let clientTimeout: TimeInterval = 2

    private struct Client {
        let source: DispatchSourceRead
        let timeout: DispatchSourceTimer
        var data = Data()
    }

    private let directory: URL
    private let now: @Sendable () -> Date
    private let receive: @Sendable (AgentMessage) -> Void
    private let queue = DispatchQueue(label: "io.github.ysslgg.vela.agents.socket", qos: .utility)
    private var listener: DispatchSourceRead?
    private var listenerPaused = false
    private var lock: Int32 = -1
    private var clients: [Int32: Client] = [:]
    private var rejected = 0

    init(directory: URL = AgentSocketPath.defaultDirectory, now: @escaping @Sendable () -> Date = { Date() },
         receive: @escaping @Sendable (AgentMessage) -> Void) {
        (self.directory, self.now, self.receive) = (directory, now, receive)
    }

    deinit { close() }

    private var path: String { directory.appendingPathComponent(AgentSocketPath.socket).path }

    /// Messages refusés depuis le démarrage : un nombre, jamais leur contenu.
    var rejectedCount: Int { queue.sync { rejected } }
    var clientCount: Int { queue.sync { clients.count } }

    func start() throws { try queue.sync { try open() } }
    func stop() { queue.sync { close() } }

    // MARK: Ouverture

    private func open() throws {
        guard listener == nil else { return }
        try prepareDirectory()
        try takeLock()
        do { try listen() } catch {
            releaseLock()
            throw error
        }
    }

    /// Dossier réservé à l'utilisateur : c'est lui qui ferme l'accès, avant même les droits du socket.
    private func prepareDirectory() throws {
        try? FileManager.default.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        if mkdir(directory.path, 0o700) != 0, errno != EEXIST { throw AgentSocketError.system(errno) }
        var st = stat()
        guard lstat(directory.path, &st) == 0 else { throw AgentSocketError.system(errno) }
        guard st.st_mode & S_IFMT == S_IFDIR, st.st_uid == geteuid() else { throw AgentSocketError.unsafeLocation }
        if st.st_mode & 0o777 != 0o700, chmod(directory.path, 0o700) != 0 { throw AgentSocketError.system(errno) }
    }

    /// Le système rend ce verrou même après un plantage : le tenir prouve qu'un socket déjà présent est abandonné.
    private func takeLock() throws {
        let fd = Darwin.open(directory.appendingPathComponent(AgentSocketPath.lock).path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw errno == ELOOP ? AgentSocketError.unsafeLocation : .system(errno) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let e = errno
            Darwin.close(fd)
            throw e == EWOULDBLOCK ? AgentSocketError.alreadyRunning : .system(e)
        }
        lock = fd
    }

    private func releaseLock() {
        if lock >= 0 {
            // Fermer ne suffit pas : un programme lancé au même instant garde un moment une copie du descripteur, donc le verrou.
            flock(lock, LOCK_UN)
            Darwin.close(lock)
        }
        lock = -1
    }

    private func listen() throws {
        var st = stat()
        if lstat(path, &st) == 0 {
            guard st.st_mode & S_IFMT == S_IFSOCK, st.st_uid == geteuid() else { throw AgentSocketError.unsafeLocation }
            unlink(path)
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw AgentSocketError.system(errno) }
        prepare(fd)
        guard let bound = AgentSocketPath.withAddress(path, { bind(fd, $0, $1) }) else {
            Darwin.close(fd)
            throw AgentSocketError.pathTooLong
        }
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 128) == 0 else {
            let e = errno
            Darwin.close(fd)
            if bound == 0 { unlink(path) }
            throw AgentSocketError.system(e)
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(from: fd) }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        listener = source
    }

    private func prepare(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    }

    // MARK: Réception

    private func accept(from fd: Int32) {
        while true {
            // Complet : les suivants patientent dans la file du système, et reprennent dès qu'une place se libère.
            guard clients.count < Self.maxClients else { return pauseListener() }
            let client = Darwin.accept(fd, nil, nil)
            guard client >= 0 else {
                // Plus de descripteurs : macOS rappellerait aussitôt en boucle. On souffle une seconde.
                if errno == EMFILE || errno == ENFILE {
                    pauseListener()
                    queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.resumeListener() }
                }
                return
            }
            var uid = uid_t.max, gid = gid_t.max
            guard getpeereid(client, &uid, &gid) == 0, uid == geteuid() else {
                Darwin.close(client)
                rejected += 1
                continue
            }
            prepare(client)
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: queue)
            source.setEventHandler { [weak self] in self?.read(client) }
            source.setCancelHandler { Darwin.close(client) }
            let timeout = DispatchSource.makeTimerSource(queue: queue)
            timeout.schedule(deadline: .now() + Self.clientTimeout, leeway: .milliseconds(250))
            timeout.setEventHandler { [weak self] in self?.finish(client, accepted: false) }
            clients[client] = Client(source: source, timeout: timeout)
            source.resume()
            timeout.resume()
            read(client)   // le message est presque toujours déjà là
        }
    }

    private func pauseListener() {
        guard !listenerPaused, let listener else { return }
        listenerPaused = true
        listener.suspend()
    }

    private func resumeListener() {
        guard listenerPaused else { return }
        listenerPaused = false
        listener?.resume()
    }

    private func read(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: AgentMessage.maxBytes + 1)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n > 0 {
                clients[fd]?.data.append(contentsOf: buffer[0..<n])
                if clients[fd]?.data.count ?? 0 > AgentMessage.maxBytes { return finish(fd, accepted: false) }
            } else if n == 0 {
                // Une connexion sans message : le programme intermédiaire vérifie seulement que nous écoutons.
                if clients[fd]?.data.isEmpty ?? true { return finish(fd, accepted: true) }
                guard let data = clients[fd]?.data, let m = try? AgentMessage.decode(data, now: now()) else { return finish(fd, accepted: false) }
                finish(fd, accepted: true)
                return receive(m)
            } else {
                if errno == EINTR { continue }
                if errno != EAGAIN { finish(fd, accepted: false) }
                return
            }
        }
    }

    private func finish(_ fd: Int32, accepted: Bool) {
        guard let c = clients.removeValue(forKey: fd) else { return }
        c.timeout.cancel()
        c.source.cancel()
        if !accepted { rejected += 1 }
        resumeListener()
    }

    // MARK: Fermeture

    private func close() {
        resumeListener()
        for fd in Array(clients.keys) { finish(fd, accepted: true) }
        guard let l = listener else { return }
        unlink(path)
        l.cancel()
        listener = nil
        releaseLock()
    }
}
