import AppKit
import Combine
import SwiftUI

/// Fenêtre « Bibliothèque » : parcourir, organiser et modifier tout l'historique.
@MainActor
final class ClipLibrary: NSObject, NSWindowDelegate {
    static let shared = ClipLibrary()
    weak var store: ClipboardStore?
    private var window: NSWindow?
    private var keys: Any?
    let state = LibraryState()
    private var leaving: Set<AnyCancellable> = []

    /// Un contenu sensible affiché se masque dès qu'une fenêtre perd la main ou qu'une autre fenêtre, ou une autre app, la
    /// prend. Guetter la seule Bibliothèque ne suffit pas : affichée derrière une autre app, elle n'a pas la main à perdre.
    override private init() {
        super.init()
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.didResignKeyNotification)
            .merge(with: center.publisher(for: NSWindow.didBecomeKeyNotification)
                .filter { [weak self] note in MainActor.assumeIsolated { (note.object as? NSWindow) !== self?.window } })
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
                .filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) != .current })
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.mask() } }
            .store(in: &leaving)
    }

    private func mask() { if state.unmasked != nil { state.unmasked = nil } }

    func show(select id: UUID? = nil, newCollection: Bool = false, review: Bool = false) {
        guard let store else { return }
        QuickPaste.shared.close()
        if let id { state.reveal(id) }
        if review, let first = store.toReview.first { state.reveal(first.id, in: .review) }
        state.addsCollection = newCollection
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 860, height: 500)
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = .black
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("NotchLoftLibrary")
            window = w
        }
        guard let window else { return }
        window.title = tr("Clipboard library")
        // Déjà ouverte : on garde la vue, donc la saisie en cours et la position dans la grille.
        if window.contentView is NSHostingView<LibraryRoot> == false {
            window.contentView = NSHostingView(rootView: LibraryRoot(store: store, state: state))
            if id == nil, !newCollection, !review { state.focusSearch() }
        }
        if keys == nil {
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                MainActor.assumeIsolated { self?.handle(e) == true } ? nil : e
            }
        }
        WindowActivation.bringForward(window)
        // Ouverte sur un clip : aucun bouton n'a le focus d'office, et les flèches partent de ce clip.
        if id != nil || review { DispatchQueue.main.async { window.makeFirstResponder(nil) } }
    }

    func windowWillClose(_ notification: Notification) {
        // Libère la vue (et ses images) ; la fenêtre sera reconstruite à la prochaine ouverture.
        window?.contentView = nil
        mask()
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        if let window { WindowActivation.closed(window) }
    }

    // MARK: Clavier

    /// Vrai si la touche a servi. Une frappe destinée à un champ n'est jamais détournée : seuls ⌘F et Échap y agissent, ainsi
    /// que les commandes d'édition, qui n'existent pas d'office dans une app sans barre de menus.
    private func handle(_ e: NSEvent) -> Bool {
        guard let window, let store, e.window === window, window.attachedSheet == nil else { return false }
        let editor = window.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = e.charactersIgnoringModifiers?.lowercased()

        if mods == .command, key == "f" {
            state.focusSearch()
            return true
        }
        if let editor {
            if let action = Self.editing(key, mods) { return NSApp.sendAction(action, to: nil, from: nil) }
            guard mods.isEmpty, state.searching, editor.isFieldEditor else { return false }
            switch e.keyCode {
            case 53 where !state.query.isEmpty: state.query = ""
            case 53: window.makeFirstResponder(nil)
            case 125:
                window.makeFirstResponder(nil)
                state.move(dx: 0, dy: 0)
            default: return false
            }
            return true
        }
        if mods == .command, key == "c", state.selection.count == 1, let it = state.selection.first.flatMap(store.item) {
            store.copy(it)
            return true
        }
        // Un sélecteur de date ou un menu local garde ses flèches.
        guard mods.isEmpty, !(window.firstResponder is NSControl) else { return false }
        switch e.keyCode {
        case 123: state.move(dx: -1, dy: 0)
        case 124: state.move(dx: 1, dy: 0)
        case 125: state.move(dx: 0, dy: 1)
        case 126: state.move(dx: 0, dy: -1)
        case 53 where !state.selection.isEmpty: state.clearSelection()
        default: return false
        }
        return true
    }

    private static func editing(_ key: String?, _ mods: NSEvent.ModifierFlags) -> Selector? {
        switch (key, mods) {
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("x", .command): #selector(NSText.cut(_:))
        case ("a", .command): #selector(NSText.selectAll(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
    }
}

enum LibrarySection: Hashable {
    case all, favorites, shortcuts, reminders, review, kind(ClipKind), app(String), collection(UUID)
}

@MainActor
final class LibraryState: ObservableObject {
    @Published var section: LibrarySection = .all
    @Published var query = ""
    @Published private(set) var selection: Set<UUID> = [] { didSet { if selection != oldValue { unmasked = nil } } }
    /// Contenu sensible affiché à la demande. Gardé ici et non dans la fiche : il se masque dès que la sélection change, même
    /// si la fiche n'a pas fini de s'effacer.
    @Published var unmasked: UUID?
    /// Saisie d'une nouvelle collection dans la barre latérale.
    @Published var addsCollection = false
    /// Clip à faire défiler jusqu'à l'écran.
    @Published private(set) var revealed: UUID?
    /// Change à chaque demande de focus dans la recherche.
    @Published private(set) var searchRequest = 0
    /// Le champ de recherche a le focus.
    var searching = false
    /// Cartes affichées, jour par jour, et leur nombre par ligne : ce que parcourent les flèches.
    private(set) var days: [[UUID]] = []
    var columns = 1
    /// Dernière carte choisie : ⇧-clic et flèches partent d'elle.
    private var anchor: UUID?

    func focusSearch() { searchRequest += 1 }

    /// La recherche reste : on peut chercher le même mot d'une rubrique à l'autre.
    func open(_ s: LibrarySection) {
        section = s
        addsCollection = false
        clearSelection()
    }

    /// Montre un clip précis : ni recherche ni rubrique ne doivent le cacher.
    func reveal(_ id: UUID, in s: LibrarySection = .all) {
        section = s
        query = ""
        pick(id)
        revealed = id
    }

    /// Cartes désormais affichées. Un clip que la recherche ou la rubrique exclut quitte la sélection : sa fiche se vide, et
    /// ni ⌘C ni les flèches ne peuvent plus l'atteindre.
    func show(_ ids: [[UUID]]) {
        days = ids
        let visible = Set(ids.joined())
        if !selection.isSubset(of: visible) { selection.formIntersection(visible) }
        if let anchor, !visible.contains(anchor) { self.anchor = nil }
        if let revealed, !visible.contains(revealed) { self.revealed = nil }
    }

    func pick(_ id: UUID) {
        selection = [id]
        anchor = id
    }

    func toggle(_ id: UUID) {
        selection.formSymmetricDifference([id])
        anchor = id
    }

    /// Du point de départ à cette carte, dans l'ordre affiché.
    func extend(to id: UUID) {
        let all = days.flatMap { $0 }
        guard let from = anchor.flatMap(all.firstIndex(of:)), let to = all.firstIndex(of: id) else { return pick(id) }
        selection = Set(all[min(from, to)...max(from, to)])
    }

    func clearSelection() {
        selection = []
        anchor = nil
    }

    func move(dx: Int, dy: Int) {
        guard let id = LibraryGrid.neighbor(of: anchor, days: days, columns: columns, dx: dx, dy: dy) else { return }
        pick(id)
        revealed = id
    }
}

struct LibraryRoot: View {
    let store: ClipboardStore
    let state: LibraryState

    var body: some View {
        ThemeRoot { LibraryView(store: store, state: state).environment(\.inWindow, true) }
    }
}

/// Trois colonnes fixes : rubriques, cartes, fiche. La fiche garde sa place même sans sélection, pour que les cartes ne se
/// déplacent pas sous le pointeur au moment où l'on en choisit une.
struct LibraryView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { g in
            let narrow = g.size.width < 1000
            HStack(spacing: 0) {
                LibrarySidebar(store: store, state: state)
                    .frame(width: narrow ? 216 : 220)
                    .background(LibraryPane(edge: .trailing))
                    .focusSection()   // la tabulation finit une colonne avant de passer à la suivante
                LibraryResults(store: store, state: state)
                    .frame(maxWidth: .infinity)
                    .focusSection()
                inspector
                    .frame(width: narrow ? 292 : 330)
                    .frame(maxHeight: .infinity)
                    .background(LibraryPane(edge: .leading))
                    .focusSection()
            }
        }
        .background(Palette.notch)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .id(settings.language.rawValue)
    }

    private var inspector: some View {
        ZStack {
            if state.selection.count > 1 {
                MultiInspector(store: store, state: state).transition(.opacity)
            } else if let it = state.selection.first.flatMap(store.item) {
                ClipInspector(item: it, store: store,
                              shown: Binding(get: { state.unmasked == it.id }, set: { state.unmasked = $0 ? it.id : nil })).id(it.id).transition(.opacity)
            } else {
                EmptyNote(symbol: "rectangle.on.rectangle", title: tr("Pick a clip"),
                          detail: tr("Its content, source app and time show up here."))
                    .transition(.opacity)
            }
        }
        .animation(theme.motion.selection, value: state.selection)
    }
}

/// Fond d'une colonne latérale : graphite en mat, fumé et teinté par la couleur d'accent en verre.
private struct LibraryPane: View {
    let edge: HorizontalAlignment
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: Alignment(horizontal: edge, vertical: .center)) {
            Palette.window
            if theme.isGlass, !theme.accessibility.reduceTransparency {
                LinearGradient(colors: [theme.accent.opacity(0.03), theme.accent.opacity(0.1)], startPoint: .top, endPoint: .bottom)
            }
            if theme.isGlass {
                Rectangle().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom)).frame(width: 1)
            } else {
                Rectangle().fill(theme.line).frame(width: 1)
            }
        }
    }
}
