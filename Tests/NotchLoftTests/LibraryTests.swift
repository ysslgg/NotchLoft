import AppKit
import SwiftUI
import Testing
@testable import NotchLoft

/// Clips fictifs, chacun dans son dossier temporaire.
@MainActor
@Suite("Bibliothèque", .serialized)
struct LibraryTests {
    @Test("Titre d'un jour : seule la première lettre prend une majuscule, le mois reste en minuscules")
    func dayTitle() {
        #expect("vendredi 25 décembre".uppercasedFirst == "Vendredi 25 décembre")
        #expect("Friday, December 25".uppercasedFirst == "Friday, December 25")
        #expect("".uppercasedFirst == "")
    }

    private let secret = "Fictif#Secret42"

    private func store(_ items: [ClipItem]) throws -> ClipboardStore {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        let dir = base.appendingPathComponent("Clips")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(items).write(to: dir.appendingPathComponent("index.json"))
        return ClipboardStore(base: base)
    }

    private func clip(_ kind: ClipKind = .text, _ text: String = "", app: String? = nil, _ change: (inout ClipItem) -> Void = { _ in }) -> ClipItem {
        var it = ClipItem(kind: kind, text: text)
        it.appName = app
        change(&it)
        return it
    }

    private func sensitive() -> ClipItem {
        clip(.text, secret, app: "Trousseau") { $0.sensitive = true; $0.title = "Code du coffre"; $0.ocr = "lu dans une image"; $0.trigger = ";coffre" }
    }

    private func locked() -> ClipItem {
        clip(.combo, "Note\n\n" + secret, app: "Notes") { $0.toReview = true; $0.title = "Code du coffre"; $0.trigger = ";coffre" }
    }

    // MARK: Recherche

    @Test("La recherche ignore accents, majuscules, ordre et espaces", arguments: ["reserver", "RÉSERVER", "cabane  reserver", "  Réserver\u{a0}cabane ", "cab res"])
    func search(query: String) throws {
        let s = try store([clip(.text, "Réserver la cabane"), clip(.text, "Autre chose")])
        #expect(s.filtered(query: query).map(\.text) == ["Réserver la cabane"])
    }

    @Test("La recherche trouve par app, type, nom, texte d'image et raccourci", arguments: ["safari", "image", "lac", "refuge", ";lac"])
    func searchFields(query: String) throws {
        let image = clip(.image, app: "Safari") { $0.title = "Lac fictif"; $0.ocr = "Refuge ouvert"; $0.trigger = ";lac" }
        let s = try store([image, clip(.text, "Bonjour", app: "Mail")])
        #expect(s.filtered(query: query).map(\.id) == [image.id])
    }

    @Test("Une recherche vide garde tout ; un mot absent ne trouve rien")
    func searchEdges() throws {
        let s = try store([clip(.text, "Un"), clip(.text, "Deux")])
        #expect(s.filtered(query: " \n ").count == 2)
        #expect(s.filtered(query: "un deux").isEmpty)
    }

    @Test("La recherche porte sur la rubrique ouverte, et reste quand on en change")
    func searchInSection() throws {
        let s = try store([clip(.text, "Cabane") { $0.pinned = true }, clip(.link, "https://exemple.test/cabane")])
        #expect(s.filtered(in: .all, query: "cabane").count == 2)
        #expect(s.filtered(in: .favorites, query: "cabane").count == 1)
        #expect(s.filtered(in: .kind(.link), query: "cabane").count == 1)
        #expect(s.filtered(in: .kind(.code), query: "cabane").isEmpty)
        let state = LibraryState()
        state.query = "cabane"
        state.pick(s.items[0].id)
        state.open(.favorites)
        #expect(state.query == "cabane" && state.selection.isEmpty)
        // Un clip demandé précisément (menu, notification) n'est jamais caché par une recherche en cours.
        state.reveal(s.items[1].id)
        #expect(state.query.isEmpty && state.section == .all && state.selection == [s.items[1].id])
    }

    // MARK: Contenus masqués

    @Test("Ni le texte, ni le nom, ni le raccourci d'un contenu masqué ne se cherchent", arguments: [true, false],
          ["Fictif#Secret42", "secret", "fic", "coffre", ";coffre", "lu dans"])
    func maskedIsNotSearchable(isLocked: Bool, query: String) throws {
        let it = isLocked ? locked() : sensitive()
        #expect(!it.matches(ClipQuery.words(query)))
    }

    @Test("Un contenu masqué se retrouve par ce que sa carte montre déjà")
    func maskedIsFoundByItsCard() {
        #expect(sensitive().matches(ClipQuery.words("trousseau")))
        #expect(locked().matches(ClipQuery.words("notes")))
        #expect(sensitive().matches(ClipQuery.words(tr("Sensitive content"))))
    }

    @Test("Aucun libellé d'un contenu masqué ne contient son texte, son nom ni sa longueur", arguments: [true, false])
    func maskedLabels(isLocked: Bool) {
        let it = isLocked ? locked() : sensitive()
        for s in [it.headline, ClipSpeech.label(it), ClipSpeech.value(it), ClipFormat.detail(it)] {
            #expect(!s.contains("Secret42") && !s.contains("coffre") && !s.contains("\(it.text.count)"), "\(s)")
        }
        #expect(ClipFormat.detail(it).isEmpty)
    }

    /// Textes, champs et éditeurs réellement présents dans la fiche. Fenêtre jamais affichée.
    private func editors(_ item: ClipItem, _ store: ClipboardStore) -> [String] {
        _ = NSApplication.shared
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 330, height: 900), styleMask: .titled, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: ClipInspector(item: item, store: store, shown: .constant(false)).environment(\.inWindow, true))
        w.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func all(_ v: NSView) -> [String] {
            ((v as? NSTextView).map { [$0.string] } ?? (v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(all)
        }
        defer { w.close() }
        return all(w.contentView!)
    }

    @Test("La fiche d'un contenu masqué ne contient pas son texte ; celle d'un clip ordinaire, si")
    func inspectorHidesSecret() throws {
        let s = try store([])
        #expect(editors(clip(.text, "Texte ordinaire"), s).contains("Texte ordinaire"))
        for it in [sensitive(), locked()] {
            let found = editors(it, s)
            #expect(!found.contains { $0.contains("Secret42") || $0.contains("coffre du") || $0 == "Code du coffre" }, "\(found)")
        }
    }

    // MARK: App d'origine et heure

    @Test("VoiceOver annonce l'app d'origine et l'ancienneté")
    func spokenSource() {
        let value = ClipSpeech.value(clip(.text, "Bonjour", app: "Mail") { $0.date = Date().addingTimeInterval(-600); $0.pinned = true })
        #expect(value.contains("Mail") && value.contains("10") && value.contains(tr("Favorites")))
        // Sans app connue, rien d'inventé.
        #expect(!ClipSpeech.value(clip(.text, "Note")).contains(tr("Copied from %@", "")))
    }

    // MARK: Grille

    @Test("Les flèches passent d'une ligne et d'un jour à l'autre sans quitter la grille")
    func arrows() {
        let a = (0..<5).map { _ in UUID() }, b = (0..<2).map { _ in UUID() }
        func go(_ id: UUID?, _ dx: Int, _ dy: Int) -> UUID? { LibraryGrid.neighbor(of: id, days: [a, b], columns: 3, dx: dx, dy: dy) }
        #expect(go(nil, 0, 0) == a[0])
        #expect(go(a[0], 1, 0) == a[1])
        #expect(go(a[0], -1, 0) == a[0])
        #expect(go(a[0], 0, -1) == a[0])
        #expect(go(a[1], 0, 1) == a[4])
        #expect(go(a[2], 0, 1) == a[4])   // ligne plus courte : sa dernière carte
        #expect(go(a[4], 0, 1) == b[1])   // jour suivant, même colonne
        #expect(go(b[0], 0, -1) == a[3])
        #expect(go(a[4], 1, 0) == b[0])
        #expect(go(b[1], 1, 0) == b[1])
        #expect(LibraryGrid.neighbor(of: nil, days: [], columns: 3, dx: 1, dy: 0) == nil)
    }

    @Test("⇧-clic part de la dernière carte choisie, dans les deux sens")
    func extend() {
        let ids = (0..<6).map { _ in UUID() }
        let state = LibraryState()
        state.show([Array(ids[0..<4]), Array(ids[4...])])
        state.pick(ids[2])
        state.extend(to: ids[4])
        #expect(state.selection == Set(ids[2...4]))
        state.extend(to: ids[0])
        #expect(state.selection == Set(ids[0...2]))
        state.toggle(ids[1])
        #expect(state.selection == [ids[0], ids[2]])
    }

    @Test("Les cartes remplissent la largeur aux tailles minimale et par défaut", arguments: [(344.0, 2), (514.0, 3)])
    func columns(width: Double, expected: Int) { #expect(LibraryGrid.columns(width) == expected) }

    // MARK: Tutoriel

    @Test("Tutoriel : quatre pages, on ne sort ni avant la première ni après la dernière")
    func tutorial() {
        #expect(OnboardingPage.allCases.count == 4)
        let state = OnboardingState()
        state.go(-1)
        #expect(state.page == .welcome)
        for _ in 0..<9 { state.go(1) }
        #expect(state.page == .permissions)
    }

    @Test("Chaque texte de l'interface existe en français")
    func everyStringIsTranslated() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/NotchLoft")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Localization.swift" }
        var seen = 0
        for f in files {
            for m in try String(contentsOf: f, encoding: .utf8).matches(of: #/\btr\("((?:[^"\\]|\\.)*)"/#) {
                seen += 1
                #expect(Localization.fr[String(m.1)] != nil, "\(f.lastPathComponent) : \(m.1)")
            }
        }
        #expect(seen > 300)
    }
}
