import AppKit
import Testing
@testable import NotchLoft

/// Historiques fictifs, chacun dans son dossier temporaire.
@MainActor
@Suite("Effacement de l'historique")
struct ClearHistoryTests {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")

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
}
