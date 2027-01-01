import Foundation

/// La conversation avec un programme : une ligne reçue, une décision.
protocol AgentQuotaDialogue: Sendable {
    /// Lignes envoyées au démarrage.
    var opening: [String] { get }
    mutating func receive(_ line: Data) -> AgentQuotaStep
}

enum AgentQuotaStep: Equatable, Sendable { case wait, send([String]), done(AgentQuotaState) }

/// Un programme lancé le temps d'une question. Le résultat n'est rendu qu'une fois le programme réellement terminé : deux
/// lectures ne se croisent jamais, et rien ne reste derrière.
/// `@unchecked` : tout l'état vit sur `queue`.
final class AgentQuotaProcess: @unchecked Sendable {
    /// Une réponse fait quelques Ko. Au-delà, ce n'en est pas une.
    static let maxOutput = 4 << 20
    /// Temps laissé au programme pour se fermer de lui-même, puis pour obéir, avant de l'arrêter de force.
    static let grace: TimeInterval = 2

    private let queue = DispatchQueue(label: "notchloft.quota", qos: .utility)
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var dialogue: AgentQuotaDialogue
    private var buffer = Data(), received = 0
    private var result: AgentQuotaState?
    private var exited = false, drained = false, stopping = false
    private var done: CheckedContinuation<AgentQuotaState, Never>?

    private init(_ dialogue: AgentQuotaDialogue) { self.dialogue = dialogue }

    static func run(_ program: URL, _ arguments: [String], environment: [String: String], timeout: TimeInterval, dialogue: AgentQuotaDialogue) async -> AgentQuotaState {
        let p = AgentQuotaProcess(dialogue)
        (p.process.executableURL, p.process.arguments, p.process.environment) = (program, arguments, environment)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in p.queue.async { p.start(c, timeout: timeout) } }
        } onCancel: {
            p.queue.async { p.stop(.cancelled) }
        }
    }

    // MARK: Fermeture de NotchLoft

    private static let lock = NSLock()
    private nonisolated(unsafe) static var live: [ObjectIdentifier: Process] = [:]

    /// À la fermeture de l'app : les programmes encore ouverts reçoivent l'ordre de finir, sans attendre.
    static func stopAll() {
        lock.withLock { live.values.filter(\.isRunning).forEach { $0.terminate() } }
    }

    private func track(_ on: Bool) { Self.lock.withLock { Self.live[ObjectIdentifier(self)] = on ? process : nil } }

    // MARK: Déroulement

    private func start(_ c: CheckedContinuation<AgentQuotaState, Never>, timeout: TimeInterval) {
        // Annulée avant même de commencer.
        if let result { return c.resume(returning: result) }
        done = c
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        // Les messages d'erreur du programme peuvent citer des chemins : ils ne sont pas lus.
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        // Écrire à un programme déjà fermé doit échouer, pas arrêter NotchLoft.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.terminationHandler = { [self] _ in
            queue.async { self.exited = true; self.finish() }
            // Un descendant oublié pourrait garder la sortie ouverte : on ne l'attend pas.
            queue.asyncAfter(deadline: .now() + 0.5) { self.drained = true; self.finish() }
        }
        output.fileHandleForReading.readabilityHandler = { [self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil }
            queue.async { self.receive(d) }
        }
        do { try process.run() } catch {
            output.fileHandleForReading.readabilityHandler = nil
            (result, exited, drained) = (.unavailable(.failed), true, true)
            return finish()
        }
        track(true)
        let lines = dialogue.opening
        if lines.isEmpty { closeInput() } else { send(lines) }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.stop(.timedOut) }
    }

    private func receive(_ d: Data) {
        if d.isEmpty {
            // Dernière ligne sans retour.
            if !buffer.isEmpty { take(buffer); buffer = Data() }
            drained = true
            return finish()
        }
        guard result == nil else { return }
        received += d.count
        guard received <= Self.maxOutput else { return stop(.unknownFormat) }
        buffer.append(d)
        while result == nil, let i = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<i])
            buffer.removeSubrange(buffer.startIndex...i)
            take(line)
        }
    }

    private func take(_ line: Data) {
        guard result == nil, !line.isEmpty else { return }
        switch dialogue.receive(line) {
        case .wait: break
        case .send(let lines): send(lines)
        case .done(let s):
            result = s
            buffer = Data()
            closeInput()
            queue.asyncAfter(deadline: .now() + Self.grace) { [weak self] in self?.terminate() }
        }
    }

    private func send(_ lines: [String]) {
        try? input.fileHandleForWriting.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
    }

    private func closeInput() { try? input.fileHandleForWriting.close() }

    private func stop(_ reason: AgentQuotaState.Unavailable) {
        guard result == nil else { return }
        result = .unavailable(reason)
        closeInput()
        terminate()
    }

    private func terminate() {
        guard !stopping, !exited, process.isRunning else { return }
        stopping = true
        process.terminate()
        queue.asyncAfter(deadline: .now() + Self.grace) { [weak self] in
            guard let self, !self.exited, self.process.isRunning else { return }
            kill(self.process.processIdentifier, SIGKILL)
        }
    }

    private func finish() {
        guard exited, drained, let c = done else { return }
        done = nil
        track(false)
        output.fileHandleForReading.readabilityHandler = nil
        closeInput()
        // Fini sans avoir répondu.
        c.resume(returning: result ?? .unavailable(.failed))
    }
}
