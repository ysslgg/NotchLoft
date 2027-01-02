import AppKit
import Foundation
import Testing
@testable import Vela

/// Ce qu'un contenu masqué laisse sortir : au glissement, par son raccourci de texte, et après son délai.
/// Textes fictifs, dossiers et presse-papiers jetables. Aucune touche n'est envoyée au Mac.
@MainActor
@Suite("Contenus masqués : glissement, raccourci de texte et oubli")
final class MaskedClipTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("vela-masque-\(UUID().uuidString)", isDirectory: true)
    let board = TestPasteboard()
    var pb: NSPasteboard { board.pb }
    let secret = "ghp_" + String(repeating: "Ab1", count: 12)
    let other = "ghp_" + String(repeating: "Cd2", count: 12)

    deinit { try? FileManager.default.removeItem(at: base) }

    /// Délai raccourci, sauf mention contraire : deux minutes d'attente par test seraient trop longues.
    func store(life: Duration = .milliseconds(300)) -> ClipboardStore {
        ClipboardStore(base: base, pasteboard: pb, source: { ("com.apple.TextEdit", nil) }, sensitiveLife: life)
    }

    @discardableResult
    func copy(_ text: String, into s: ClipboardStore) -> ClipItem {
        pb.clearContents()
        pb.setString(text, forType: .string)
        s.poll()
        return s.items[0]
    }

    /// Multi-clip enregistré par une version ≤ 3.3.2 : relu, il est masqué en attendant une décision.
    func lockedStore() throws -> (ClipboardStore, ClipItem) {
        var old = ClipItem(kind: .combo, text: "Note\n\n" + secret)
        old.trigger = ";coffre"
        let dir = base.appendingPathComponent("Clips", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode([old]).write(to: dir.appendingPathComponent("index.json"))
        let s = store()
        let it = try #require(s.toReview.first)
        return (s, it)
    }

    func until(_ done: () -> Bool) async -> Bool {
        for _ in 0..<250 {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    func dragged(_ p: NSItemProvider) async -> String? {
        guard p.canLoadObject(ofClass: NSString.self) else { return nil }
        return await withCheckedContinuation { done in
            _ = p.loadObject(ofClass: NSString.self) { text, _ in done.resume(returning: text as? String) }
        }
    }

    // MARK: Glissement

    @Test("Glisser un multi-clip à vérifier n'emporte rien ; une fois déclaré sans risque, il emporte son texte")
    func dragLocked() async throws {
        let (s, it) = try lockedStore()
        let p = ClipDrag.provider(it, store: s)
        #expect(p.registeredTypeIdentifiers.isEmpty && p.suggestedName == nil)
        s.markSafe(it)
        #expect(await dragged(ClipDrag.provider(try #require(s.item(it.id)), store: s)) == "Note\n\n" + secret)
    }

    @Test("Glisser un contenu sensible donne son texte à l'app choisie, sans nom ni fichier")
    func dragSensitive() async {
        let s = store(life: .seconds(120))
        let it = copy(secret, into: s)
        #expect(it.sensitive)
        let p = ClipDrag.provider(it, store: s)
        #expect(await dragged(p) == secret)
        #expect(p.suggestedName == nil && !p.hasItemConformingToTypeIdentifier("public.file-url"))
    }

    // MARK: Raccourci de texte

    /// Raccourcis de texte branchés sur un faux clavier, qui note ce que l'app aurait fait.
    @MainActor final class Keyboard {
        let expander = TextExpander()
        var erased = 0
        var pasted: [String?] = []

        init(_ s: ClipboardStore, _ pb: NSPasteboard) {
            expander.store = s
            expander.pasteboard = pb
            expander.backspace = { [unowned self] in erased += $0 }
            expander.paste = { [unowned self] in pasted.append(pb.string(forType: .string)) }
            expander.load(s.items)
        }

        func type(_ text: String) {
            for c in text { expander.key(code: 0, flags: [], chars: String(c)) }
        }
    }

    @Test("Le raccourci d'un multi-clip à vérifier ne colle rien et ne touche pas au presse-papiers")
    func shortcutLocked() async throws {
        let (s, it) = try lockedStore()
        pb.clearContents()
        pb.setString("déjà copié", forType: .string)
        let before = pb.changeCount
        let k = Keyboard(s, pb)
        k.type("mon ;coffre")
        try await Task.sleep(for: .milliseconds(150))
        #expect(k.erased == 0 && k.pasted.isEmpty && pb.changeCount == before)

        // Le même, déclaré sans risque : sans quoi un faux clavier mal branché passerait aussi.
        s.markSafe(it)
        k.type(";coffre")
        #expect(await until { !k.pasted.isEmpty })
        #expect(k.erased == 7 && k.pasted == ["Note\n\n" + secret])
    }

    @Test("Le raccourci d'un contenu sensible le colle, puis rend le presse-papiers ; une fois oublié, il ne fait plus rien")
    func shortcutSensitive() async {
        let s = store(life: .seconds(2))
        let it = copy(secret, into: s)
        #expect(s.setTrigger(it, ";jeton"))
        pb.clearContents()
        pb.setString("déjà copié", forType: .string)
        let k = Keyboard(s, pb)
        k.type(";jeton")
        #expect(await until { !k.pasted.isEmpty })
        #expect(k.pasted == [secret])
        #expect(await until { self.pb.string(forType: .string) == "déjà copié" }, "le secret ne reste pas dans le presse-papiers")

        #expect(await until { s.item(it.id) == nil })
        k.type(";jeton")   // la liste des raccourcis n'a pas encore été relue
        try? await Task.sleep(for: .milliseconds(150))
        #expect(k.pasted.count == 1 && pb.string(forType: .string) == "déjà copié")
    }

    // MARK: Oubli

    @Test("Le délai annoncé dans le guide est de deux minutes")
    func life() { #expect(ClipboardStore.sensitiveLife == .seconds(120)) }

    @Test("Un contenu sensible est oublié après son délai, même rangé ou doté d'un raccourci ; le reste demeure")
    func forgets() async throws {
        let s = store()
        let plain = copy("liste de courses", into: s)
        let it = copy(secret, into: s)
        s.setTrigger(it, ";jeton")
        s.toggle(it, in: try #require(s.addCollection("Travail")))
        #expect(s.item(it.id)?.trigger == ";jeton" && s.item(it.id)?.collections.count == 1)
        #expect(await until { s.item(it.id) == nil })
        #expect(s.items.map(\.id) == [plain.id])
        s.flush()
        #expect(try !String(contentsOf: base.appendingPathComponent("Clips/index.json"), encoding: .utf8).contains(secret))
    }

    @Test("Un multi-clip sensible part avec l'élément sensible qu'il contient, sans attendre son propre délai")
    func forgetsCombo() async throws {
        let s = store(life: .seconds(2))
        let plain = copy("liste de courses", into: s)
        let it = copy(secret, into: s)
        try await Task.sleep(for: .seconds(1))   // le délai du multi-clip finit une seconde après celui de l'élément
        let combo = try #require(s.makeCombo([plain.id, it.id]))
        #expect(combo.sensitive && !combo.pinned)
        #expect(await until { s.item(it.id) == nil })
        #expect(s.items.map(\.id) == [plain.id])
    }

    @Test("En favori, un contenu sensible reste ; retiré des favoris, il est oublié après le même délai", arguments: [false, true])
    func favorite(isCombo: Bool) async throws {
        let s = store()
        var it = copy(secret, into: s)
        if isCombo {
            s.togglePin(it)   // l'élément reste : seul le sort du multi-clip est en jeu
            it = try #require(s.makeCombo([copy("liste de courses", into: s).id, it.id]))
        }
        s.togglePin(it)
        let witness = copy(other, into: s)   // copié après : quand il part, le délai du favori est passé
        #expect(await until { s.item(witness.id) == nil })
        #expect(s.item(it.id)?.pinned == true)
        s.togglePin(it)
        #expect(await until { s.item(it.id) == nil }, "retiré des favoris, il doit être oublié")
    }
}
