import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

/// État de la page « Convertisseur » : fichiers déposés, formats proposés, conversion en cours, résultat.
@MainActor
final class ConverterModel: ObservableObject {
    enum Phase { case idle, loading, ready, running, done, failed }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var files: [URL] = []
    @Published private(set) var targets: [ConvTarget] = []
    @Published private(set) var progress: Double = 0
    @Published private(set) var runningLabel = ""
    @Published private(set) var outputs: [URL] = []
    @Published private(set) var errorText = ""

    private var task: Task<Void, Never>?
    /// Change à chaque nouvelle demande : une tâche annulée qui se termine après coup ne touche plus à l'état.
    private var current = 0

    private func begin() -> Int {
        task?.cancel()
        task = nil
        current += 1
        return current
    }

    init() {
        // Aide aux tests : NOTCHLOFT_CONVERT_TEST=/chemin/a:/chemin/b charge ces fichiers au lancement.
        if let paths = TestSwitch.value("CONVERT_TEST") {
            let urls = paths.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
            DispatchQueue.main.async { [weak self] in self?.load(urls) }
        }
    }

    static let groupOrder = ["Images", "Video", "Audio", "Documents", "Text", "Data", "Archives"]

    var groups: [(name: String, items: [ConvTarget])] {
        var dict: [String: [ConvTarget]] = [:]
        for t in targets { dict[t.group, default: []].append(t) }
        let known = Self.groupOrder.filter { dict[$0] != nil }
        let extra = dict.keys.filter { !Self.groupOrder.contains($0) }.sorted()
        return (known + extra).map { ($0, dict[$0]!) }
    }

    func load(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }
        let mine = begin()
        files = existing
        targets = []
        phase = .loading
        Task {
            let found = await Task.detached(priority: .userInitiated) { ConvEngine.targets(for: existing) }.value
            guard self.current == mine else { return }
            self.targets = found
            self.phase = .ready
        }
    }

    func start(_ target: ConvTarget) {
        guard phase == .ready || phase == .failed else { return }
        let urls = files
        let mine = begin()
        runningLabel = target.label
        progress = 0
        phase = .running
        task = Task { [self] in
            do {
                let made = try await ConvEngine.convert(urls, with: target, progress: { [weak self] p in
                    Task { @MainActor in if let self, self.current == mine { self.progress = p } }
                })
                guard self.current == mine else { return }
                self.outputs = made
                self.phase = .done
            } catch {
                guard self.current == mine else { return }
                if error is CancellationError { self.phase = .ready; return }
                if case ConvError.cancelled = error { self.phase = .ready; return }
                self.errorText = Self.describe(error)
                self.phase = .failed
            }
        }
    }

    func cancel() {
        _ = begin()
        if phase == .running { phase = .ready }
    }

    /// Revient au choix du format (même fichiers).
    func again() {
        outputs = []
        phase = files.isEmpty ? .idle : .ready
    }

    func reset() {
        _ = begin()
        files = []; targets = []; outputs = []
        phase = .idle
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ConvError.unsupported: return tr("This conversion isn't supported")
        case ConvError.toolMissing(let t): return tr("Missing tool: %@", t)
        case ConvError.failed(let m): return tr(m)
        default: return error.localizedDescription
        }
    }

    // MARK: Ouverture de fichiers

    func browse() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        if let urls = WindowActivation.runOpenPanel(panel) { load(urls) }
    }
}

/// Lit les fichiers d'un glisser-déposer.
func loadFileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor @Sendable ([URL]) -> Void) {
    let group = DispatchGroup()
    let urls = OSAllocatedUnfairLock<[URL]>(initialState: [])
    for p in providers {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url, url.isFileURL { urls.withLock { $0.append(url) } }
            group.leave()
        }
    }
    group.notify(queue: .main) { MainActor.assumeIsolated { completion(urls.withLock { $0 }.sorted { $0.path < $1.path }) } }
}
