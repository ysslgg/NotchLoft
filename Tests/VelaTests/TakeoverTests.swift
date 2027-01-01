import AgentBridge
import AppKit
import Testing
@testable import Vela

/// Tout se passe dans un dossier et des réglages jetables : jamais ceux de ce Mac.
@MainActor
@Suite("Reprise de NotchLoft")
final class TakeoverTests {
    let support = FileManager.default.temporaryDirectory.appendingPathComponent("vela-reprise-\(UUID().uuidString)", isDirectory: true)
    let names = (0..<2).map { _ in testDefaultsName() }
    let fm = FileManager.default
    var old: URL { support.appendingPathComponent("NotchLoft") }
    var new: URL { support.appendingPathComponent(AppData.folder) }
    var settings: UserDefaults { UserDefaults(suiteName: names[1])! }

    init() throws { try fm.createDirectory(at: support, withIntermediateDirectories: true) }
    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: support.path)
        try? FileManager.default.removeItem(at: support)
        names.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
    }

    private func contents(_ u: URL) throws -> [String: Data] {
        var all: [String: Data] = [:]
        for p in try fm.subpathsOfDirectory(atPath: u.path) { all[p] = fm.contents(atPath: u.appendingPathComponent(p).path) ?? Data() }
        return all
    }

    /// Un profil de NotchLoft 4.0.0, entièrement inventé.
    private func makeProfile() throws {
        for d in ["Clips/blobs", "Captures", "Agents"] { try fm.createDirectory(at: old.appendingPathComponent(d), withIntermediateDirectories: true) }
        let capture = old.appendingPathComponent("Captures/essai.png").path
        fm.createFile(atPath: capture, contents: Data("image".utf8))
        var color = ClipItem(kind: .color, text: "#7C5CFF"), file = ClipItem(kind: .file, text: capture + "\n/tmp/ailleurs.txt")
        (color.appName, color.appBundle, color.pinned) = ("NotchLoft", "com.notchloft.app", true)
        file.appName = "Finder"
        try JSONEncoder().encode([color, file, ClipItem(kind: .text, text: capture)]).write(to: old.appendingPathComponent("Clips/index.json"))
        try JSONEncoder().encode([TrayItem(path: capture)]).write(to: old.appendingPathComponent("tray.json"))
        try JSONEncoder().encode([capture, "/tmp/masquee.png"]).write(to: old.appendingPathComponent("shelf.json"))
        let d = UserDefaults(suiteName: names[0])!
        d.set("fr", forKey: "language"); d.set(7, forKey: "clipMaxMB"); d.set("10 20 300 400", forKey: "NSWindow Frame NotchLoftLibrary")
    }

    private func run() throws -> Bool { try TakeoverMove.run(support: support, domain: names[0], into: settings) }

    @Test("Données et réglages repris à l'identique, une seule fois, l'ancien chemin mène au nouveau")
    func complete() throws {
        try makeProfile()
        let before = try contents(old), domain = settings.persistentDomain(forName: names[0]) as NSDictionary?
        #expect(try run())
        #expect(try contents(new) == before)
        #expect(try fm.destinationOfSymbolicLink(atPath: old.path) == AppData.folder)
        #expect(try contents(old.resolvingSymlinksInPath()) == before, "NotchLoft 4.0.0 retrouve ses données si on y revient")
        #expect(settings.string(forKey: "language") == "fr" && settings.integer(forKey: "clipMaxMB") == 7)
        #expect(settings.string(forKey: "NSWindow Frame VelaLibrary") == "10 20 300 400")
        #expect(settings.persistentDomain(forName: names[0]) as NSDictionary? == domain, "les réglages de NotchLoft restent intacts")
        settings.set("en", forKey: "language")
        #expect(try !run() && settings.string(forKey: "language") == "en", "le lancement suivant ne reprend rien")
    }

    @Test("Ce que NotchLoft gardait dans son dossier s'ouvre à sa nouvelle place ; le texte copié n'est pas touché")
    func paths() throws {
        let inOld = support.appendingPathComponent("NotchLoft/Captures/a.png").path, inNew = new.appendingPathComponent("Captures/a.png").path
        #expect(AppData.current(inOld, support: support) == inNew)
        for p in [inNew, "/tmp/a.png", support.path + "/NotchLoftAutre/a.png", support.path + "/NotchLoft"] { #expect(AppData.current(p, support: support) == p) }
        try makeProfile()
        _ = try run()
        let board = NSPasteboard(name: .init("vela-reprise-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(base: new, pasteboard: board)
        #expect(store.items.count == 3 && store.items[0].pinned && store.items[0].appName == AppIdentity.name)
        #expect(store.items[0].appBundle != "com.notchloft.app")
        #expect(FileTray(base: new).items.count == 1, "le fichier accroché existe toujours")
        #expect(store.items[2].text.contains("/NotchLoft/"))
    }

    @Test("Un dossier Vela déjà là n'est jamais remplacé")
    func bothFolders() throws {
        try makeProfile()
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("à garder".utf8).write(to: new.appendingPathComponent("tray.json"))
        let before = try contents(old)
        #expect(try !run())
        #expect(try contents(old) == before && contents(new) == ["tray.json": Data("à garder".utf8)])
        #expect(settings.string(forKey: "language") == nil)
    }

    @Test("Un échec laisse tout en place, et le lancement suivant réussit")
    func failure() throws {
        try makeProfile()
        let before = try contents(old)
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: support.path)
        #expect(throws: (any Error).self) { try run() }
        #expect(try contents(old) == before && !fm.fileExists(atPath: new.path) && !settings.bool(forKey: TakeoverMove.done))
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: support.path)
        #expect(try run())
        #expect(try contents(new) == before)
    }

    @Test("Sans NotchLoft, rien n'est créé ; avec ses seuls réglages, ils sont repris")
    func partial() throws {
        #expect(try !run() && fm.contentsOfDirectory(atPath: support.path).isEmpty)
        settings.removePersistentDomain(forName: names[1])
        UserDefaults(suiteName: names[0])!.set("fr", forKey: "language")
        #expect(try run() && settings.string(forKey: "language") == "fr")
        #expect(try fm.contentsOfDirectory(atPath: support.path).isEmpty)
    }
}
