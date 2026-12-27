import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Filtres et sélection, partagés entre l'encoche (survol) et le collage rapide (clavier).
@MainActor
final class ClipBrowse: ObservableObject {
    static let shared = ClipBrowse()
    @Published var kind: ClipKind?
    @Published var app: String?
    @Published var collection: UUID?
    @Published var favorites = false
    @Published var query = ""
    @Published var selected: UUID?
    @Published var previewID: UUID?

    var isFiltered: Bool { kind != nil || app != nil || collection != nil || favorites }

    /// Change dès que la recherche ou un filtre change : la rangée est alors remplacée d'un coup.
    var scope: String {
        [kind?.rawValue ?? "", app ?? "", collection?.uuidString ?? "", favorites ? "1" : "", query].joined(separator: "\u{1}")
    }

    func clearFilters() { kind = nil; app = nil; collection = nil; favorites = false }

    /// Clips désormais affichés : un clip exclu n'est plus ni choisi ni en aperçu.
    func keep(_ ids: [UUID]) {
        if let previewID, !ids.contains(previewID) { self.previewID = nil }
        if let selected, !ids.contains(selected) { self.selected = ids.first }
    }

    func list(_ store: ClipboardStore) -> [ClipItem] {
        store.filtered(kind: kind, app: app, collection: collection, favorites: favorites, query: query)
    }
}

@MainActor
enum ClipFormat {
    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: Settings.shared.language.rawValue)
        f.unitsStyle = .short
        if Date().timeIntervalSince(date) < 30 { return tr("now") }
        return f.localizedString(for: date, relativeTo: Date())
    }

    /// Heure de la copie, dans la langue de l'app : « 19:52 » ou « 7:52 PM ».
    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Settings.shared.language.rawValue)
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// Taille lisible, dans la langue de l'app (et non celle du Mac) : « 213 KB » ou « 213 Ko ».
    static func bytes(_ n: Int) -> String {
        let fr = Settings.shared.language == .fr
        let units = fr ? ["octets", "Ko", "Mo", "Go", "To"] : ["bytes", "KB", "MB", "GB", "TB"]
        var v = Double(n), i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        let num = i == 0 || v >= 100 ? String(format: "%.0f", v) : String(format: "%.1f", v)
        return (fr ? num.replacingOccurrences(of: ".", with: ",") : num) + " " + units[i]
    }

    /// Rien pour un contenu masqué : la longueur d'un mot de passe en dit déjà trop.
    static func detail(_ it: ClipItem) -> String {
        if it.isMasked { return "" }
        switch it.kind {
        case .image: return [it.pixelWidth.map { "\($0)×\(it.pixelHeight ?? 0)" }, it.bytes.map(bytes)]
            .compactMap { $0 }.joined(separator: " · ")
        case .file: return it.bytes.map(bytes) ?? ""
        case .color: return it.text.uppercased()
        case .link: return URL(string: it.text)?.host ?? ""
        case .combo: return tr("%d items", it.parts?.count ?? 0)
        default: return tr("%d characters", it.text.count)
        }
    }

    static func appIcon(_ bundle: String?) -> NSImage? {
        guard let bundle else { return nil }
        if let cached = iconCache[bundle] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[bundle] = img
        return img
    }
    private static var iconCache: [String: NSImage] = [:]
}

// MARK: - Page de l'encoche

struct ClipboardPage: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var ui: NotchUIState
    let accent: Color

    var body: some View {
        ClipPanelContent(store: store, geometry: ui.geometry, width: ui.contentWidth, accent: accent)
    }
}

// MARK: - Menu contextuel et glisser

extension ClipItem {
    /// Un texte peut être copié autrement (brut, majuscules…) ; une image ou un fichier, non.
    var copiesAs: Bool { ![.image, .file, .combo].contains(kind) }
}

struct ClipMenu: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore

    var body: some View {
        // Ancien multi-clip à vérifier : rien n'en sort avant la décision, qui se prend dans la Bibliothèque.
        if !item.isLocked {
            Button(tr("Paste")) { store.paste(item, delay: 0.25) }
            Button(tr("Copy")) { store.copy(item) }
            if item.copiesAs {
                Menu(tr("Copy as")) {
                    ForEach(CopyStyle.allCases.dropFirst()) { st in Button(st.label) { store.copy(item, style: st) } }
                }
            }
            Divider()
        }
        if item.isLocked {
            Button(tr("Show in library")) { ClipLibrary.shared.show(select: item.id) }
        } else {
            organize
        }
        if item.kind == .link, let u = URL(string: item.text) { Button(tr("Open link")) { NSWorkspace.shared.open(u) } }
        if item.kind == .file, let u = item.fileURLs.first {
            Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(item.fileURLs.isEmpty ? [u] : item.fileURLs) }
        }
        Divider()
        Button(tr("Delete")) { store.remove(item) }
    }

    /// Favori, collections, rappel, multi-copie, raccourci : rien de tout cela tant qu'un clip est à vérifier.
    @ViewBuilder private var organize: some View {
        Button(item.pinned ? tr("Remove from favorites") : tr("Add to favorites")) { store.togglePin(item) }
        Menu(tr("Collections")) {
            ForEach(store.collections) { c in
                Button((item.collections.contains(c.id) ? "✓ " : "") + c.name) { store.toggle(item, in: c) }
            }
            Divider()
            Button(tr("Manage in the library…")) { ClipLibrary.shared.show(select: item.id) }
        }
        Menu(tr("Remind me")) {
            ForEach(ClipReminders.Preset.allCases) { p in Button(p.label) { ClipReminders.shared.set(item, at: p.date) } }
            if let app = item.appName, item.appBundle != Bundle.main.bundleIdentifier {
                Button(tr("When I return to %@", app)) { ClipReminders.shared.setOnReturn(item, true) }
            }
            if item.reminder != nil || item.remindOnReturn {
                Divider()
                Button(tr("Cancel reminder")) {
                    ClipReminders.shared.set(item, at: nil)
                    ClipReminders.shared.setOnReturn(item, false)
                }
            }
        }
        Button(store.comboDraft.contains(item.id) ? tr("Remove from multi-copy") : tr("Add to multi-copy")) {
            store.toggleCombo(item)
        }
        Button(tr("Text shortcut, edit…")) { ClipLibrary.shared.show(select: item.id) }
    }
}

enum ClipDrag {
    @MainActor
    static func provider(_ item: ClipItem, store: ClipboardStore) -> NSItemProvider {
        switch item.kind {
        case .image:
            return NSItemProvider(contentsOf: store.blobURL(item.id, "png")) ?? NSItemProvider()
        case .file:
            return item.fileURLs.first.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
        case .link:
            if let u = URL(string: item.text) { return NSItemProvider(object: u as NSURL) }
            return NSItemProvider(object: item.text as NSString)
        case .combo where item.isLocked:
            return NSItemProvider()
        default:
            return NSItemProvider(object: item.text as NSString)
        }
    }
}
