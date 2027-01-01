import AppKit
import Testing
@testable import NotchLoft

/// Dossiers, presse-papiers et corbeille jetables : jamais ceux de l'utilisateur.
@MainActor
@Suite("Étendoir : vider, garder, oublier")
final class ShelfTests {
    let base = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("notchloft-etendoir-\(UUID().uuidString)", isDirectory: true)
    let board = TestPasteboard()
    var pb: NSPasteboard { board.pb }
    var desk: URL { base.appendingPathComponent("Bureau", isDirectory: true) }
    var own: URL { base.appendingPathComponent("App/Captures", isDirectory: true) }
    var app: URL { base.appendingPathComponent("App", isDirectory: true) }
    var bin: [String] = []

    init() throws {
        try FileManager.default.createDirectory(at: desk, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    static let png: Data = {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }()

    @discardableResult
    func file(_ name: String, in dir: URL, age: TimeInterval = 0) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try Self.png.write(to: u)
        try FileManager.default.setAttributes([.creationDate: Date() - age], ofItemAtPath: u.path)
        return u
    }

    /// L'étendoir tel qu'il serait au lancement suivant.
    func shelf() async -> ScreenshotShelf {
        let d = desk
        let s = ScreenshotShelf(base: app, pasteboard: pb, folder: { d })
        s.isPaused = { false }
        s.discard = { [unowned self] urls in
            for u in urls { self.bin.append(u.lastPathComponent); try? FileManager.default.removeItem(at: u) }
            return []
        }
        s.setEnabled(true)
        await s.refresh()
        return s
    }

    func names(_ s: ScreenshotShelf) -> Set<String> { Set(s.shots.map(\.url.lastPathComponent)) }
    func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

    func clips(_ s: ScreenshotShelf) -> (ClipboardStore, FileTray) {
        let c = ClipboardStore(base: app, pasteboard: pb), t = FileTray(base: app)
        s.inUse = { Set(t.items.map(\.path)).union(c.items.flatMap { $0.fileURLs.map(\.path) }) }
        return (c, t)
    }

    @Test("Effacer l'historique garde l'étendoir, et le dit")
    func historyOnly() async throws {
        try file("Screenshot A.png", in: desk); try file("Clipboard capture B.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        c.addNote()
        var said = ""
        ClearHistory.run(.history(keepFavorites: false), store: c, shelf: s, tray: t) { p, _ in said = ClearHistory.message(for: p); return true }
        await s.refresh()
        #expect(c.items.isEmpty && s.shots.count == 2 && bin.isEmpty)
        #expect(said.contains(tr("The screenshot shelf is kept.")))
    }

    @Test("Vider l'étendoir garde l'historique et tous les fichiers de l'utilisateur, même après redémarrage")
    func shelfOnly() async throws {
        let a = try file("Screenshot A.png", in: desk), other = try file("Vacances.png", in: desk)
        let b = try file("Clipboard capture B.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        #expect(names(s) == ["Screenshot A.png", "Clipboard capture B.png"])
        c.addNote()
        ClearHistory.run(.shelf, store: c, shelf: s, tray: t) { p, _ in
            #expect(p.clips == nil && p.shelf?.originals == [a] && p.shelf?.copies == [b])
            return true
        }
        await s.refresh()
        #expect(s.shots.isEmpty && c.items.count == 1)
        #expect(exists(a) && exists(other) && !exists(b) && bin == ["Clipboard capture B.png"])
        let again = await shelf()
        #expect(again.shots.isEmpty, "une capture retirée ne revient pas au lancement suivant")
        try file("Screenshot C.png", in: desk)
        await again.refresh()
        #expect(names(again) == ["Screenshot C.png"], "les suivantes arrivent normalement")
    }

    @Test("Effacer les deux : historique et étendoir, favoris et fichiers gardés")
    func both() async throws {
        let a = try file("Screenshot A.png", in: desk)
        try file("Clipboard capture B.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        c.addNote()
        c.togglePin(c.addNote())
        ClearHistory.run(.both, store: c, shelf: s, tray: t) { p, _ in p.clips?.count == 1 && p.shelf?.count == 2 }
        await s.refresh()
        #expect(c.items.count == 1 && c.items[0].pinned && s.shots.isEmpty && exists(a))
    }

    @Test("Annuler ne touche à rien", arguments: [ClearScope.history(keepFavorites: false), .shelf, .both])
    func cancel(_ scope: ClearScope) async throws {
        try file("Screenshot A.png", in: desk); try file("Clipboard capture B.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        c.addNote()
        var asked = 0
        ClearHistory.run(scope, store: c, shelf: s, tray: t) { _, _ in asked += 1; return false }
        await s.refresh()
        #expect(asked == 1 && c.items.count == 1 && s.shots.count == 2 && bin.isEmpty)
        #expect(await shelf().shots.count == 2)
    }

    @Test("Une copie qui sert au dépôt de fichiers reste, et la question le dit")
    func sharedReference() async throws {
        let b = try file("Clipboard capture B.png", in: own), c2 = try file("Clipboard capture C.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        t.add([b])
        ClearHistory.run(.both, store: c, shelf: s, tray: t) { p, _ in p.shelf?.copies == [c2] && p.shelf?.kept == 1 }
        await s.refresh()
        #expect(exists(b) && !exists(c2) && names(s) == ["Clipboard capture B.png"])
    }

    @Test("Une capture arrivée pendant la question oblige à reconfirmer")
    func changedMeanwhile() async throws {
        try file("Screenshot A.png", in: desk)
        let s = await shelf(), (c, t) = clips(s)
        c.addNote()
        var asked: [Bool] = []
        ClearHistory.run(.both, store: c, shelf: s, tray: t) { _, changed in
            asked.append(changed)
            if asked.count == 1 { c.addNote(); return true }
            return false
        }
        #expect(asked == [false, true] && c.items.count == 2 && s.shots.count == 1)
    }

    @Test("Corbeille impossible : la copie redevient visible au lieu d'être oubliée")
    func trashFails() async throws {
        let b = try file("Clipboard capture B.png", in: own)
        let s = await shelf(), (c, t) = clips(s)
        s.discard = { $0 }
        ClearHistory.run(.shelf, store: c, shelf: s, tray: t) { _, _ in true }
        #expect(s.shots.isEmpty)
        for _ in 0..<50 where s.shots.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(names(s) == ["Clipboard capture B.png"] && exists(b))
    }

    @Test("Au-delà de trente, les plus anciennes copies partent, sauf celles du dépôt, et vider n'en fait pas réapparaître")
    func pruning() async throws {
        let oldest = try file("Clipboard capture 0.png", in: own, age: 9000)
        let old = try file("Clipboard capture 1.png", in: own, age: 8000)
        for i in 2..<32 { try file("Clipboard capture \(i).png", in: own, age: Double(40 - i)) }
        for i in 0..<5 { try file("Screenshot \(i).png", in: desk, age: 10_000) }
        let d = desk, s = ScreenshotShelf(base: app, pasteboard: pb, folder: { d })
        let (c, t) = clips(s)
        t.add([oldest])
        s.discard = { $0.forEach { try? FileManager.default.removeItem(at: $0) }; return [] }
        s.setEnabled(true)
        await s.refresh()
        #expect(exists(oldest) && !exists(old) && s.shots.count == ScreenshotShelf.capacity)
        ClearHistory.run(.shelf, store: c, shelf: s, tray: t) { _, _ in true }
        await s.refresh()
        #expect(names(s) == ["Clipboard capture 0.png"])
    }

    @Test("« Mettre en pause » : une capture copiée n'est pas enregistrée")
    func paused() async throws {
        let s = await shelf()
        func capture() async throws {
            pb.clearContents()
            pb.setData(Self.png, forType: .png)
            s.pollPasteboard()
            try await Task.sleep(for: .milliseconds(150))
            await s.refresh()
        }
        s.isPaused = { true }
        try await capture()
        #expect(try s.shots.isEmpty && FileManager.default.contentsOfDirectory(atPath: own.path).isEmpty)
        s.isPaused = { false }
        try await capture()
        #expect(s.shots.count == 1)
    }

    @Test("Deux captures copiées dans la même seconde : deux fichiers")
    func sameSecond() async throws {
        let scanner = ShelfScanner()
        for _ in 0..<3 { #expect(await scanner.keep(Self.png, in: own)) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: own.path).count == 3)
    }

    @Test("Une vidéo se copie comme un fichier, une image comme une image")
    func copying() async throws {
        let a = try file("Screenshot A.png", in: desk)
        let s = await shelf()
        let clip = desk.appendingPathComponent("Screen Recording.mov")
        s.copy(Shot(url: clip, date: Date(), image: NSImage(), isVideo: true, duration: 3))
        #expect((pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.path) == [clip.path])
        s.copy(s.shots[0])
        #expect(pb.canReadObject(forClasses: [NSImage.self]) && pb.string(forType: .fileURL) == nil)
        s.pollPasteboard()
        try await Task.sleep(for: .milliseconds(100))
        await s.refresh()
        #expect(s.shots.map(\.url) == [a], "l'image recopiée n'est pas une nouvelle capture")
    }
}

@MainActor
@Suite("Dépôt de fichiers")
struct TrayTests {
    @Test("Un disque débranché n'efface pas ses fichiers du dépôt ; un fichier supprimé, si")
    func unplugged() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-depot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let here = base.appendingPathComponent("ici.txt"), gone = base.appendingPathComponent("supprimé.txt")
        try Data("a".utf8).write(to: here)
        let away = "/Volumes/notchloft-absent-\(UUID().uuidString)/photo.png"
        let saved = [here.path, gone.path, away].map { TrayItem(path: $0) }
        let index = base.appendingPathComponent("tray.json")
        try JSONEncoder().encode(saved).write(to: index)
        let t = FileTray(base: base)
        #expect(t.items.map(\.path) == [here.path])
        t.add([here])
        #expect(try JSONDecoder().decode([TrayItem].self, from: Data(contentsOf: index)).map(\.path) == [here.path, away])
        t.clear()
        #expect(!FileManager.default.fileExists(atPath: index.path))
        // Abîmé : mis de côté avant d'être remplacé.
        let damaged = Data("[{abîmé".utf8)
        try damaged.write(to: index)
        FileTray(base: base).add([here])
        #expect(try Data(contentsOf: SavedList.aside(index)) == damaged)
    }
}
