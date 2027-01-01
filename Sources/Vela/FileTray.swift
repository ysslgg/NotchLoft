import AgentBridge
import AppKit

struct TrayItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var path: String
    var added = Date()
    var url: URL { URL(fileURLWithPath: path) }
    var name: String { FileManager.default.displayName(atPath: path) }
}

/// Fichiers et dossiers « accrochés » à l'encoche : de simples références, rien n'est copié ni déplacé.
@MainActor
final class FileTray: ObservableObject {
    @Published private(set) var items: [TrayItem] = []

    static let capacity = 30
    private let fileURL: URL
    private var timer: Timer?
    /// Sur un disque débranché : hors de vue, mais pas oubliés.
    private var away: [TrayItem] = []

    /// `base` : dossier de l'app, sauf dans les tests.
    init(base: URL = AppData.directory) {
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("tray.json")
        if var saved: [TrayItem] = SavedList.read(fileURL) {
            for i in saved.indices { saved[i].path = AppData.current(saved[i].path) }
            (items, away) = Self.sort(saved)
        }
    }

    /// Présents, puis ceux dont le disque manque. Un fichier disparu d'un disque présent n'est plus retenu.
    private static func sort(_ all: [TrayItem]) -> ([TrayItem], [TrayItem]) {
        let fm = FileManager.default
        return (all.filter { fm.fileExists(atPath: $0.path) }, all.filter {
            let parts = $0.path.split(separator: "/", maxSplits: 2)
            return !fm.fileExists(atPath: $0.path) && parts.count > 2 && parts[0] == "Volumes" && !fm.fileExists(atPath: "/Volumes/\(parts[1])")
        })
    }

    /// Retire les éléments dont le fichier a disparu, tant que la page est ouverte.
    func startWatching() {
        stopWatching()
        prune()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.prune() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    private func prune() {
        let (here, gone) = Self.sort(items + away)
        guard here.map(\.id) != items.map(\.id) || gone.count != away.count else { return }
        (items, away) = (here, gone)
        save()
    }

    func add(_ urls: [URL]) {
        var list = items
        for url in urls where url.isFileURL {
            list.removeAll { $0.path == url.path }
            list.insert(TrayItem(path: url.path), at: 0)
        }
        items = Array(list.prefix(Self.capacity))
        save()
    }

    func remove(_ item: TrayItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items.removeAll()
        away.removeAll()
        try? FileManager.default.removeItem(at: SavedList.aside(fileURL))
        save()
    }

    private func save() {
        let all = items + away
        if all.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
        } else if let data = try? JSONEncoder().encode(all) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
