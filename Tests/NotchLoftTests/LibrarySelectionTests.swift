import AppKit
import SwiftUI
import Testing
@testable import NotchLoft

/// Lot 5 bis. Chaque scénario tourne dans la vraie vue de la Bibliothèque, en Premium Minimal puis en Liquid Glass.
/// Clips fictifs, dossier temporaire, fenêtre jamais affichée.
@MainActor
@Suite("Bibliothèque : sélection et contenus masqués", .serialized)
struct LibrarySelectionTests {
    static let secret = "Fictif#Secret42"

    @MainActor
    final class Bench {
        let store: ClipboardStore
        let state = LibraryState()
        private let window: NSWindow

        init(_ items: [ClipItem], _ style: VisualStyle) throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
            let dir = base.appendingPathComponent("Clips")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: dir.appendingPathComponent("index.json"))
            store = ClipboardStore(base: base)
            _ = NSApplication.shared
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680), styleMask: .titled, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let theme = Theme(style: style, accent: .purple, accessibility: .init(), hasNativeGlass: true)
            window.contentView = NSHostingView(rootView: LibraryView(store: store, state: state)
                .environment(\.theme, theme).environment(\.inWindow, true))
            pump()
        }

        /// Laisse SwiftUI se mettre à jour jusqu'à la condition voulue, 3 s au plus. Rend la main entre deux passages : d'autres
        /// tests, chronométrés, tournent en même temps sur le fil principal.
        func until(_ done: () -> Bool) async -> Bool {
            let end = Date().addingTimeInterval(3)
            while Date() < end {
                pump()
                if done() { return true }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }

        /// Après un état attendu, laisse passer le temps d'un fondu : rien ne doit revenir.
        func rest() async {
            for _ in 0..<12 { pump(); try? await Task.sleep(for: .milliseconds(15)) }
        }

        func pump() {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.004))
        }

        /// Contenu des éditeurs de la fiche (le champ de recherche n'est pas un éditeur).
        var editors: [String] {
            func all(_ v: NSView) -> [String] { ((v as? NSTextView).map { $0.isFieldEditor ? [] : [$0.string] } ?? []) + v.subviews.flatMap(all) }
            return all(window.contentView!)
        }

        func close() { window.close() }
    }

    private func clip(_ text: String, _ change: (inout ClipItem) -> Void = { _ in }) -> ClipItem {
        var it = ClipItem(kind: .text, text: text)
        it.appBundle = "test.notes"
        it.appName = "Notes"
        change(&it)
        return it
    }

    private func locked(pinned: Bool = false) -> ClipItem {
        var it = ClipItem(kind: .combo, text: "Note\n\n" + Self.secret)
        it.toReview = true
        it.pinned = pinned
        return it
    }

    // MARK: Clip exclu

    @Test("Une recherche qui exclut le clip choisi vide sa fiche et le rend inaccessible", arguments: VisualStyle.allCases, ["pomme", "introuvable"])
    func searchDeselects(style: VisualStyle, query: String) async throws {
        let b = try Bench([clip("Cabane fictive"), clip("Pomme fictive")], style)
        defer { b.close() }
        let cabane = try #require(b.store.items.first(where: { $0.text == "Cabane fictive" }))
        b.state.pick(cabane.id)
        #expect(await b.until { b.editors == ["Cabane fictive"] })

        b.state.query = query
        #expect(await b.until { b.state.selection.isEmpty && b.editors.isEmpty })
        // Les flèches ne partent plus du clip exclu et n'y ramènent pas.
        b.state.move(dx: 0, dy: 0)
        #expect(!b.state.selection.contains(cabane.id))
        #expect(b.state.selection.count == (query == "pomme" ? 1 : 0))

        // Effacer la recherche ne le choisit pas de nouveau.
        b.state.clearSelection()
        b.state.query = ""
        await b.rest()
        #expect(b.state.selection.isEmpty && b.editors.isEmpty)
    }

    @Test("Une recherche qui garde le clip choisi garde sa fiche", arguments: VisualStyle.allCases)
    func searchKeeps(style: VisualStyle) async throws {
        let b = try Bench([clip("Cabane fictive"), clip("Pomme fictive")], style)
        defer { b.close() }
        let cabane = try #require(b.store.items.first(where: { $0.text == "Cabane fictive" }))
        b.state.pick(cabane.id)
        b.state.query = "cabane"
        await b.rest()
        #expect(b.state.selection == [cabane.id])
        #expect(b.editors == ["Cabane fictive"])
    }

    @Test("Un clip qui quitte la rubrique ouverte quitte aussi la fiche", arguments: VisualStyle.allCases)
    func filterDeselects(style: VisualStyle) async throws {
        let b = try Bench([clip("Favori fictif") { $0.pinned = true }, clip("Autre")], style)
        defer { b.close() }
        let fav = try #require(b.store.items.first(where: { $0.pinned }))
        b.state.open(.favorites)
        b.state.pick(fav.id)
        #expect(await b.until { b.editors == ["Favori fictif"] })
        b.store.togglePin(fav)
        #expect(await b.until { b.state.selection.isEmpty && b.editors.isEmpty })
        // Changement direct de rubrique, sans passer par la barre latérale.
        b.state.section = .all
        await b.rest()
        b.state.pick(fav.id)
        b.state.section = .kind(.link)
        #expect(await b.until { b.state.selection.isEmpty && b.editors.isEmpty })
    }

    @Test("Sélection multiple : seuls les clips exclus en sortent", arguments: VisualStyle.allCases)
    func multiSelection(style: VisualStyle) async throws {
        let b = try Bench([clip("Cabane un"), clip("Cabane deux"), clip("Pomme")], style)
        defer { b.close() }
        b.store.items.forEach { b.state.toggle($0.id) }
        b.state.query = "cabane"
        #expect(await b.until { b.state.selection == Set(b.store.items.filter { $0.text.hasPrefix("Cabane") }.map(\.id)) })
    }

    @Test("Un clip effacé ou oublié quitte la sélection", arguments: VisualStyle.allCases)
    func removedClip(style: VisualStyle) async throws {
        let b = try Bench([clip("Cabane"), clip("Pomme")], style)
        defer { b.close() }
        let it = b.store.items[0]
        b.state.pick(it.id)
        await b.rest()
        b.store.remove(it)
        #expect(await b.until { b.state.selection.isEmpty && b.editors.isEmpty })
    }

    @Test("Encoche : l'aperçu et le choix d'un clip exclu disparaissent")
    func notchPreview() {
        let browse = ClipBrowse(), a = UUID(), b = UUID()
        browse.selected = a
        browse.previewID = a
        browse.keep([a, b])
        #expect(browse.previewID == a && browse.selected == a)
        browse.keep([b])
        #expect(browse.previewID == nil && browse.selected == b)
        browse.previewID = b
        browse.keep([])
        #expect(browse.previewID == nil && browse.selected == nil)
    }

    // MARK: Remasquage

    enum Leave: CaseIterable { case otherClip, search, searchAndBack, section, deselect }

    @Test("Un contenu sensible affiché se masque dès qu'on quitte sa fiche", arguments: VisualStyle.allCases, Leave.allCases)
    func remasks(style: VisualStyle, leave: Leave) async throws {
        let b = try Bench([clip(Self.secret) { $0.sensitive = true }, clip("Pomme")], style)
        defer { b.close() }
        let it = try #require(b.store.items.first(where: { $0.sensitive }))
        let other = try #require(b.store.items.first(where: { !$0.sensitive }))
        b.state.pick(it.id)
        await b.rest()
        #expect(b.editors.isEmpty)
        b.state.unmasked = it.id
        #expect(await b.until { b.editors == [Self.secret] })   // sans quoi la suite ne prouverait rien

        switch leave {
        case .otherClip: b.state.pick(other.id)
        case .search:
            b.state.query = "pomme"
            #expect(await b.until { b.state.selection.isEmpty })
            b.state.query = ""
        case .searchAndBack:
            // Aller-retour plus court que le fondu de la fiche.
            b.state.query = "pomme"
            b.pump(); b.pump()
            b.state.query = ""
        case .section: b.state.open(.favorites); b.state.open(.all)
        case .deselect: b.state.clearSelection()
        }
        await b.rest()
        b.state.pick(it.id)
        await b.rest()
        #expect(b.state.unmasked == nil)
        #expect(!b.editors.contains(Self.secret))
    }

    @Test("Autre fenêtre, autre app, fermeture : le contenu affiché se masque")
    func remasksWithWindow() {
        let library = ClipLibrary.shared, center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        func masks(_ leave: () -> Void) -> Bool {
            library.state.unmasked = UUID()
            leave()
            return library.state.unmasked == nil
        }
        let other = NSWindow()
        other.isReleasedWhenClosed = false
        #expect(masks { center.post(name: NSWindow.didResignKeyNotification, object: other) })
        #expect(masks { center.post(name: NSWindow.didBecomeKeyNotification, object: other) })
        #expect(masks { workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil) })
        #expect(masks { library.windowWillClose(Notification(name: NSWindow.willCloseNotification)) })
        // Revenir à NotchLoft n'est pas en partir.
        #expect(!masks {
            workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                           userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current])
        })
        library.state.unmasked = nil
    }

    // MARK: À vérifier

    @Test("À vérifier : ni l'étoile ni aucun autre rangement ne modifie le clip", arguments: [true, false])
    func lockedIsReadOnly(pinned: Bool) throws {
        let b = try Bench([locked(pinned: pinned), clip("Pomme")], .minimal)
        defer { b.close() }
        let it = try #require(b.store.items.first(where: { $0.isLocked }))
        let c = try #require(b.store.addCollection("Fictive"))
        b.store.togglePin(it)
        b.store.toggle(it, in: c)
        b.store.setText(it, "autre")
        #expect(!b.store.setTrigger(it, ";x"))
        b.store.update(it.id) { $0.title = "autre"; $0.toReview = false }
        b.store.toggleCombo(it)
        #expect(b.store.item(it.id) == it)
        #expect(b.store.comboDraft.isEmpty)

        // Un rappel posé avant la 3.3.3 s'éteint bien : sinon il se répéterait sans fin.
        b.store.apply(it.id) { $0.reminder = Date() }
        b.store.apply(it.id) { $0.reminder = nil }
        #expect(b.store.item(it.id)?.reminder == nil)

        // La décision, elle, passe, et le clip redevient un clip ordinaire.
        b.store.markSafe(it)
        b.store.togglePin(it)
        #expect(b.store.item(it.id)?.isLocked == false && b.store.item(it.id)?.pinned == !pinned)
    }

    @Test("À vérifier : déclaré non sensible, il quitte la rubrique et la fiche", arguments: VisualStyle.allCases)
    func reviewedLeaves(style: VisualStyle) async throws {
        let b = try Bench([locked(), clip("Pomme")], style)
        defer { b.close() }
        let it = try #require(b.store.toReview.first)
        b.state.reveal(it.id, in: .review)
        #expect(await b.until { b.state.selection == [it.id] })
        b.store.markSafe(it)
        #expect(await b.until { b.state.selection.isEmpty })
    }
}
