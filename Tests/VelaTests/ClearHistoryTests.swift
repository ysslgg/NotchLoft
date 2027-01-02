import AppKit
import Testing
@testable import Vela

/// Historiques fictifs, chacun dans son dossier temporaire.
@MainActor
@Suite("Effacement de l'historique")
struct ClearHistoryTests {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("vela-tests-\(UUID().uuidString)")

    /// 5 clips : 2 ordinaires, 1 dans une collection, 1 favori, 1 ancien multi-clip à vérifier.
    private func makeStore() throws -> ClipboardStore {
        let dir = base.appendingPathComponent("Clips")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var items = (1...5).map { ClipItem(kind: .text, text: "Clip fictif \($0)") }
        items[2].collections = [UUID()]
        items[3].pinned = true
        items[4].kind = .combo
        items[4].toReview = true
        try JSONEncoder().encode(items).write(to: dir.appendingPathComponent("index.json"))
        let s = ClipboardStore(base: base)
        #expect(s.items.count == 5)
        return s
    }

    /// Un étendoir et un dépôt vides, à part des vrais.
    private func run(_ scope: ClearScope, _ s: ClipboardStore, confirm: (ClearRequest, Bool) -> Bool) {
        let board = TestPasteboard()
        ClearHistory.run(scope, store: s, shelf: ScreenshotShelf(base: base, pasteboard: board.pb), tray: FileTray(base: base), confirm: confirm)
    }

    @Test("La portée annoncée est exacte dans les deux cas")
    func plans() throws {
        let s = try makeStore()
        let keep = ClearPlan(items: s.items, keepFavorites: true), all = ClearPlan(items: s.items, keepFavorites: false)
        #expect((keep.count, keep.favorites, keep.toReview) == (4, 1, 1))
        #expect((all.count, all.favorites, all.toReview) == (5, 1, 1))
    }

    @Test("Annuler ne touche à rien", arguments: [true, false])
    func cancel(keep: Bool) throws {
        let s = try makeStore()
        var asked = 0
        run(.history(keepFavorites: keep), s) { _, _ in asked += 1; return false }
        #expect(asked == 1)
        #expect(s.items.count == 5)
    }

    @Test("Confirmer garde les favoris, ou efface tout")
    func confirm() throws {
        let s = try makeStore()
        run(.history(keepFavorites: true), s) { _, _ in true }
        #expect(s.items.map(\.text) == ["Clip fictif 4"])
        let t = try makeStore()
        run(.history(keepFavorites: false), t) { _, _ in true }
        #expect(t.items.isEmpty)
    }

    @Test("Une copie arrivée pendant l'alerte oblige à reconfirmer ; refuser garde tout")
    func changedMeanwhile() throws {
        let s = try makeStore()
        var asked: [(Int, Bool)] = []
        run(.history(keepFavorites: true), s) { plan, changed in
            asked.append((plan.count, changed))
            if asked.count == 1 { s.togglePin(s.addNote()); return true }
            return false
        }
        #expect(asked.map(\.0) == [4, 5])
        #expect(asked.map(\.1) == [false, true])
        #expect(s.items.count == 6)
    }

    @Test("Un clip mis en favori pendant l'alerte oblige aussi à reconfirmer")
    func pinnedMeanwhile() throws {
        let s = try makeStore()
        var asked = 0
        run(.history(keepFavorites: false), s) { plan, _ in
            asked += 1
            if asked == 1 { s.togglePin(s.items[0]) } else { #expect(plan.clips?.favorites == 2) }
            return true
        }
        #expect(asked == 2)
        #expect(s.items.isEmpty)
    }

    @Test("Rien à effacer : aucune question")
    func empty() {
        var asked = 0
        run(.history(keepFavorites: false), ClipboardStore(base: base)) { _, _ in asked += 1; return true }
        #expect(asked == 0)
    }

    @Test("L'alerte : Annuler par défaut, effacer sans raccourci, et aucun contenu de clip")
    func alert() throws {
        let s = try makeStore()
        for keep in [true, false] {
            let a = ClearHistory.alert(for: ClearRequest(clips: ClearPlan(items: s.items, keepFavorites: keep)), changed: false)
            #expect(a.buttons.map(\.keyEquivalent) == ["\r", ""])
            #expect(a.buttons[1].hasDestructiveAction)
            #expect(!(a.messageText + a.informativeText).contains("fictif"))
            #expect(a.informativeText.contains(keep ? "4" : "5"))
        }
    }

    // MARK: Ce qui reste sur le disque

    private var clips: URL { base.appendingPathComponent("Clips") }
    private var blobs: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: clips.appendingPathComponent("blobs").path)) ?? []).sorted() }
    private var aside: Bool { FileManager.default.fileExists(atPath: clips.appendingPathComponent("index-unreadable.json").path) }

    /// Une image et un texte mis en forme ordinaires, et une image en favori.
    private func saveWithFiles() throws -> (index: Data, favorite: String) {
        var image = ClipItem(kind: .image), rich = ClipItem(kind: .text, text: "Clip fictif riche"), star = ClipItem(kind: .image)
        rich.hasRich = true
        star.pinned = true
        image.pixelWidth = 300
        try FileManager.default.createDirectory(at: clips.appendingPathComponent("blobs"), withIntermediateDirectories: true)
        for name in ["\(image.id).png", "\(rich.id).rtf", "\(star.id).png"] { try Data("fictif".utf8).write(to: clips.appendingPathComponent("blobs/" + name)) }
        let index = try JSONEncoder().encode([image, rich, star])
        try index.write(to: clips.appendingPathComponent("index.json"))
        return (index, "\(star.id).png")
    }

    @Test("Effacer retire aussi les images et les textes mis en forme du disque, et rien ne revient au lancement suivant", arguments: [true, false])
    func filesLeaveToo(keep: Bool) throws {
        let star = try saveWithFiles().favorite
        let s = ClipboardStore(base: base)
        run(.history(keepFavorites: keep), s) { _, _ in true }
        s.flush()
        #expect(blobs == (keep ? [star] : []))
        #expect(ClipboardStore(base: base).items.count == (keep ? 1 : 0))
    }

    @Test("Un historique illisible s'efface aussi, avec ses images, même quand aucun clip n'est affiché", arguments: [ClearScope.history(keepFavorites: true), .history(keepFavorites: false), .both])
    func unreadable(_ scope: ClearScope) throws {
        let index = try saveWithFiles().index
        try index.prefix(index.count / 2).write(to: clips.appendingPathComponent("index.json"))
        let s = ClipboardStore(base: base)
        #expect(s.items.isEmpty && aside && blobs.count == 3)
        var said: [String] = []
        run(scope, s) { p, _ in said.append(ClearHistory.message(for: p)); return false }
        #expect(said.count == 1 && aside && blobs.count == 3, "annuler ne touche à rien")
        run(scope, s) { p, _ in said.append(ClearHistory.message(for: p)); return true }
        s.flush()
        #expect(said.count == 2 && !aside && blobs.isEmpty)
        #expect(said.allSatisfy { $0.contains(tr("An old history that Vela can't read will be erased.")) && !$0.contains("0") })
        run(scope, s) { _, _ in said.append("encore"); return true }
        #expect(said.count == 2, "il ne reste rien à effacer")
    }

    @Test("Un contenu sensible oublié pendant la question oblige à reconfirmer")
    func forgottenMeanwhile() throws {
        let s = try makeStore()
        var asked: [(Int, Bool)] = []
        run(.history(keepFavorites: true), s) { plan, changed in
            asked.append((plan.count, changed))
            if asked.count == 1 { s.remove(s.items[0]); return true }
            return false
        }
        #expect(asked.map(\.0) == [4, 3] && asked.map(\.1) == [false, true])
        #expect(s.items.count == 4)
    }

    @Test("Un multi-clip à vérifier mis en favori reste si les favoris restent")
    func lockedFavorite() throws {
        var old = ClipItem(kind: .combo, text: "Clip fictif ancien"), plain = ClipItem(kind: .text, text: "Clip fictif")
        (old.toReview, old.pinned, plain.pinned) = (true, true, false)
        try FileManager.default.createDirectory(at: clips, withIntermediateDirectories: true)
        try JSONEncoder().encode([old, plain]).write(to: clips.appendingPathComponent("index.json"))
        let s = ClipboardStore(base: base)
        run(.history(keepFavorites: true), s) { p, _ in p.clips?.count == 1 && p.clips?.toReview == 0 && p.clips?.favorites == 1 }
        #expect(s.items.map(\.text) == ["Clip fictif ancien"] && s.toReview.count == 1)
    }
}
