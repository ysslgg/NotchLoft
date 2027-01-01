import AppKit
import Foundation
import Testing
@testable import NotchLoft

/// Défauts trouvés à l'audit du lot 8. Dossiers et presse-papiers jetables : jamais ceux de l'utilisateur.
@MainActor
@Suite("Audit : historique, multi-clips et confidentialité")
final class AuditClipTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-audit-\(UUID().uuidString)", isDirectory: true)
    let pb = NSPasteboard.withUniqueName()
    var index: URL { base.appendingPathComponent("Clips/index.json") }

    deinit {
        try? FileManager.default.removeItem(at: base)
        pb.releaseGlobally()
    }

    func store() -> ClipboardStore { ClipboardStore(base: base, pasteboard: pb) }

    func copy(_ text: String, rich: Bool = false, into s: ClipboardStore) {
        let it = NSPasteboardItem()
        it.setString(text, forType: .string)
        if rich { it.setData(Data("{\\rtf1 \(text)}".utf8), forType: .rtf) }
        pb.clearContents()
        pb.writeObjects([it])
        s.poll()
    }

    func image(_ s: ClipboardStore) -> ClipItem {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        pb.clearContents()
        pb.setData(rep.representation(using: .png, properties: [:])!, forType: .png)
        s.poll()
        return s.items[0]
    }

    @Test("Un historique illisible est mis de côté, pas écrasé")
    func unreadableIndex() async throws {
        try FileManager.default.createDirectory(at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
        let damaged = Data(#"[{"id":"trop court"#.utf8)
        try damaged.write(to: index)
        let s = store()
        copy("nouveau", into: s)
        s.flush()
        #expect(try JSONDecoder().decode([ClipItem].self, from: Data(contentsOf: index)).map(\.text) == ["nouveau"])
        let kept = try FileManager.default.contentsOfDirectory(at: index.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("index-unreadable") }
        #expect(try kept.map { try Data(contentsOf: $0) } == [damaged])
    }

    @Test("Un seul clip inconnu ne fait pas perdre les autres")
    func partlyUnreadable() throws {
        let good = ClipItem(kind: .text, text: "gardé")
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode([good, good])) as? [[String: Any]])
        json[1]["kind"] = "hologramme"
        try FileManager.default.createDirectory(at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: json).write(to: index)
        #expect(store().items.map(\.text) == ["gardé"])
    }

    @Test("Quitter juste après un effacement : il est bien enregistré")
    func quitRightAfterClearing() throws {
        let s = store()
        copy("à oublier", into: s)
        // Déjà enregistré par une séance précédente.
        try FileManager.default.createDirectory(at: index.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(s.items).write(to: index)
        #expect(store().items.count == 1)
        s.clear(ClearPlan(items: s.items, keepFavorites: false))
        s.flush()
        #expect(store().items.isEmpty)
    }

    @Test("Recopier un texte mis en forme ne le retire pas de ses multi-clips")
    func richCopyKeepsItsPlace() throws {
        let s = store()
        copy("alpha", rich: true, into: s)
        copy("beta", into: s)
        let combo = try #require(s.makeCombo(s.items.reversed().map(\.id)))
        copy("alpha", rich: true, into: s)
        #expect(s.items[0].hasRich && FileManager.default.fileExists(atPath: s.blobURL(s.items[0].id, "rtf").path))
        s.write(combo)
        #expect(pb.string(forType: .string) == "alpha\n\nbeta")
    }

    @Test("Un multi-clip dont un texte a été effacé colle toujours tout son texte")
    func comboOutlivesItsParts() throws {
        let s = store()
        copy("alpha", into: s)
        copy("beta", into: s)
        let combo = try #require(s.makeCombo(s.items.reversed().map(\.id)))
        s.clear(ClearPlan(items: s.items.filter { $0.text == "alpha" }, keepFavorites: false))
        s.write(combo)
        #expect(pb.string(forType: .string) == "alpha\n\nbeta")
    }

    @Test("Un secret lu à l'écran est masqué et jamais écrit, comme un secret copié")
    func capturedSecret() throws {
        let s = store()
        let secret = "ghp_" + String(repeating: "Ab1", count: 12)
        s.addCaptured(text: secret, kind: .text)
        #expect(s.items[0].sensitive)
        s.flush()
        #expect(try !String(contentsOf: index, encoding: .utf8).contains(secret))
    }

    @Test("Le texte reconnu dans une image n'est pas gardé s'il contient un secret")
    func secretInsideImage() throws {
        let s = store()
        let it = image(s)
        let secret = "ghp_" + String(repeating: "Ab1", count: 12)
        s.recognized(secret, in: it.id)
        #expect(s.items[0].ocr == nil)
        s.recognized("-----BEGIN PRIVATE KEY-----\nabcdef", in: it.id)
        #expect(s.items[0].ocr == nil)
        s.recognized("Facture 2027\n" + secret + "\nTotal 42 €", in: it.id)
        #expect(s.items[0].ocr == "Facture 2027\nTotal 42 €", "le reste sert toujours à la recherche")
    }

    @Test("Une image recollée depuis l'historique n'est pas prise pour une nouvelle capture")
    func ownImageIsNotACapture() {
        let s = store()
        let it = image(s)
        #expect(ScreenshotShelf.looksLikeCapture(pb), "une vraie capture copiée, elle, est reconnue")
        let snapshot = PasteboardSnapshot(pb)
        s.write(it)
        #expect(pb.data(forType: .png) != nil && !ScreenshotShelf.looksLikeCapture(pb))
        snapshot.restore(pb)
        #expect(pb.data(forType: .png) != nil && !ScreenshotShelf.looksLikeCapture(pb), "contenu remis après un raccourci de texte")
    }
}
