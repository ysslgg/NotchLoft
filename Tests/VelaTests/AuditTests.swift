import AppKit
import Foundation
import Testing
@testable import Vela

/// Presse-papiers jetable, rendu au système avec le test.
final class TestPasteboard {
    let pb = NSPasteboard.withUniqueName()
    deinit { pb.releaseGlobally() }
}

/// Défauts trouvés à l'audit du lot 8. Dossiers et presse-papiers jetables : jamais ceux de l'utilisateur.
@MainActor
@Suite("Audit : historique, multi-clips et confidentialité")
final class AuditClipTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("vela-audit-\(UUID().uuidString)", isDirectory: true)
    let board = TestPasteboard()
    var pb: NSPasteboard { board.pb }
    var index: URL { base.appendingPathComponent("Clips/index.json") }

    deinit { try? FileManager.default.removeItem(at: base) }

    /// L'app d'où vient la copie est fixée : sinon, le résultat dépendrait de la fenêtre ouverte sur le Mac pendant les tests.
    func store(from app: String = "com.apple.TextEdit") -> ClipboardStore {
        ClipboardStore(base: base, pasteboard: pb, source: { (app, nil) })
    }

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
        s.flush()   // l'image s'enregistre en arrière-plan
        return s.items[0]
    }

    @Test("Une image copiée s'enregistre sans bloquer l'app, et garde sa place dans l'ordre des copies")
    func imageInBackground() throws {
        let s = store()
        pb.clearContents()
        pb.setData(ShelfTests.png, forType: .png)
        s.poll()
        #expect(s.items.isEmpty, "l'encodage ne se fait pas sur le fil principal")
        copy("copié juste après", into: s)
        #expect(s.items.isEmpty, "la copie suivante attend son tour")
        s.flush()
        s.poll()
        #expect(s.items.map(\.kind) == [.text, .image])
        #expect(s.items.last?.pixelWidth == 300 && s.items.last.flatMap(s.image) != nil)
        // La même image : elle remonte, sans doublon.
        pb.clearContents()
        pb.setData(ShelfTests.png, forType: .png)
        s.poll()
        s.flush()
        #expect(s.items.map(\.kind) == [.image, .text])
    }

    @Test("Effacer juste après avoir copié une image : elle part avec le reste, et ne revient pas")
    func clearWhileSaving() {
        let s = store()
        pb.clearContents()
        pb.setData(ShelfTests.png, forType: .png)
        s.poll()
        ClearHistory.run(.history(keepFavorites: false), store: s, shelf: ScreenshotShelf(base: base, pasteboard: pb), tray: FileTray(base: base)) { _, _ in true }
        s.flush()
        #expect(s.items.isEmpty)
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

    @Test("Un texte copié depuis le Terminal est du code ; depuis une autre app, du texte")
    func sourceApp() {
        for (app, kind) in [("com.apple.Terminal", ClipKind.code), ("com.apple.TextEdit", .text)] {
            let s = store(from: app)
            copy("bonjour depuis \(app)", into: s)
            #expect(s.items.first?.kind == kind)
            s.flush()
        }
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

@Suite("Audit : mises à jour")
struct AuditUpdateTests {
    @Test("Seule une adresse GitHub peut être ouverte", arguments: [
        ("https://github.com/ysslgg/Vela/releases/tag/v4", true), ("http://github.com/x", false), ("https://github.com.exemple.test/x", false),
        ("file:///Applications/Utilities/Terminal.app", false), ("https://exemple.test/Vela.dmg", false)])
    func onlyGitHub(_ address: String, _ allowed: Bool) { #expect((UpdateChecker.safeURL(address) != nil) == allowed) }
}

@MainActor
@Suite("Audit : réglages et dates")
struct AuditSettingsTests {
    @Test("Des préférences abîmées retombent sur des valeurs utilisables")
    func damagedPreferences() throws {
        let name = testDefaultsName()
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        for k in ["pomodoroFocus", "pomodoroShortBreak", "pomodoroLongBreak", "pomodoroLongEvery"] { d.set(-3, forKey: k) }
        d.set(Int.max, forKey: "clipMaxMB")
        d.set(900, forKey: "fullChargeLevel")
        for k in ["accent", "language", "clipCardSize", "clipClick", "quickPasteShortcut"] { d.set("???", forKey: k) }
        d.set("oui", forKey: "enableClipboard")
        let s = Settings(d)
        #expect([s.pomodoroFocus, s.pomodoroShortBreak, s.pomodoroLongBreak, s.pomodoroLongEvery].allSatisfy { $0 >= 1 })
        #expect(s.clipMaxMB.multipliedReportingOverflow(by: 1_000_000).overflow == false)
        #expect((1...100).contains(s.fullChargeLevel))
        #expect(s.accent == .blue && s.language == .en && s.clipCardSize == .medium && s.enableClipboard)
    }

    @Test("Les préférences de la 3.3.3 sont reprises telles quelles")
    func oldPreferences() throws {
        let name = testDefaultsName()
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        d.set(50, forKey: "pomodoroFocus"); d.set(0, forKey: "clipMaxMB"); d.set("fr", forKey: "language"); d.set("pink", forKey: "accent")
        d.set("optCmdV", forKey: "quickPasteShortcut"); d.set(false, forKey: "enableShelf"); d.set(80, forKey: "fullChargeLevel")
        let s = Settings(d)
        #expect(s.pomodoroFocus == 50 && s.clipMaxMB == 0 && s.language == .fr && s.accent == .pink && s.fullChargeLevel == 80)
        #expect(s.quickPasteShortcut == .optCmdV && !s.enableShelf && s.enableClipboard)
        #expect(s.quotaOptions.providers.isEmpty && !s.quotaNotifications && !s.announces(.quota), "rien de nouveau ne s'active tout seul")
    }

    @Test("Les sept derniers jours restent sept jours différents au changement d'heure",
          arguments: ["2026-10-25T22:30:00Z", "2026-10-26T22:30:00Z", "2026-03-29T22:30:00Z", "2026-03-30T22:15:00Z"])
    func clockChange(_ iso: String) throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let now = try #require(ISO8601DateFormatter().date(from: iso))
        let days = (0..<7).map { paris.startOfDay(for: PomodoroTimer.day($0, before: now, calendar: paris)) }
        #expect(Set(days).count == 7)
        #expect(paris.dateComponents([.day], from: days[6], to: days[0]).day == 6)
    }

    @Test("Un changement de fuseau change le jour enregistré, sans dépendre du calendrier choisi")
    func timeZoneChange() throws {
        let t = try #require(ISO8601DateFormatter().date(from: "2026-07-14T22:30:00Z"))
        #expect(PomodoroTimer.dayKey(t, timeZone: try #require(TimeZone(identifier: "Europe/Paris"))) == "2026-07-15")
        #expect(PomodoroTimer.dayKey(t, timeZone: try #require(TimeZone(identifier: "America/New_York"))) == "2026-07-14")
    }

    @Test("L'ouverture à la connexion suit macOS, sans rien y écrire, et un refus remet l'interrupteur")
    func launchAtLogin() throws {
        let name = testDefaultsName()
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        final class System { var on = false, writes: [Bool] = [], refuses = false }
        let mac = System()
        let s = Settings(d, loginItem: LoginItem(isOn: { mac.on }, set: { on in
            mac.writes.append(on)
            if mac.refuses { throw CocoaError(.userCancelled) }
            mac.on = on
        }))
        mac.on = true
        s.refreshSystemSettings()
        #expect(s.launchAtLogin && mac.writes.isEmpty, "changé dans Réglages Système : relu, pas réécrit")
        s.launchAtLogin = false
        #expect(!mac.on && mac.writes == [false])
        mac.refuses = true
        s.launchAtLogin = true
        #expect(!s.launchAtLogin && mac.writes == [false, true])
    }
}

@MainActor
@Suite("Audit : rappels")
final class AuditReminderTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("vela-rappels-\(UUID().uuidString)", isDirectory: true)
    let board = TestPasteboard()
    deinit { try? FileManager.default.removeItem(at: base) }

    @Test("Ce soir et demain matin : bonnes heures, même tard le soir et aux changements d'heure",
          arguments: ["2026-07-14T10:00:00Z", "2026-07-14T20:00:00Z", "2026-10-24T20:30:00Z", "2026-03-28T22:30:00Z"])
    func presets(_ iso: String) throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let now = try #require(ISO8601DateFormatter().date(from: iso))
        let evening = ClipReminders.Preset.evening.date(from: now, calendar: paris), morning = ClipReminders.Preset.tomorrow.date(from: now, calendar: paris)
        #expect(evening > now && paris.component(.hour, from: evening) == 18 && paris.component(.minute, from: evening) == 0)
        #expect(paris.dateComponents([.day], from: paris.startOfDay(for: now), to: paris.startOfDay(for: evening)).day == (paris.component(.hour, from: now) < 18 ? 0 : 1))
        #expect(paris.component(.hour, from: morning) == 9)
        #expect(paris.dateComponents([.day], from: paris.startOfDay(for: now), to: paris.startOfDay(for: morning)).day == 1)
    }

    @Test("Annuler un rappel ne demande aucune autorisation ; en poser un, si")
    func permission() {
        let s = ClipboardStore(base: base, pasteboard: board.pb), r = ClipReminders()
        r.store = s
        var asked = 0
        r.askPermission = { asked += 1 }
        let it = s.addNote()
        r.set(s.items[0], at: nil)
        r.setOnReturn(s.items[0], false)
        #expect(asked == 0)
        r.set(s.items[0], at: Date() + 60)
        #expect(asked == 1 && s.item(it.id)?.reminder != nil)
    }

    @Test("Notification refusée : la copie temporaire de l'image est retirée")
    func temporaryImage() throws {
        let s = ClipboardStore(base: base, pasteboard: board.pb), r = ClipReminders()
        r.store = s
        board.pb.clearContents()
        board.pb.setData(ShelfTests.png, forType: .png)
        s.poll()
        // L'image est écrite en arrière-plan.
        s.flush()
        s.apply(s.items[0].id) { $0.reminder = Date() - 1 }
        func left() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path).filter { $0.hasPrefix("vela-") && $0.hasSuffix(".png") })
        }
        let before = try left()
        var copies: Set<String> = [], posted = 0
        r.post = { _, done in
            posted += 1
            copies = ((try? left()) ?? []).subtracting(before)
            done(CocoaError(.userCancelled))
        }
        r.checkDue()
        #expect(posted == 1 && s.items[0].reminder == nil)
        #expect(!copies.isEmpty, "sans copie, le test ne prouverait rien")
        #expect(try left().isDisjoint(with: copies))
    }
}
