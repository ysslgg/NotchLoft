import CoreGraphics
import Foundation
import Testing
@testable import NotchLoft

/// Fichiers fictifs, chaque test dans son dossier temporaire.
@Suite("Conversion : rien d'incomplet, rien d'écrasé")
struct ConversionTests {
    private let dir: URL
    private let fm = FileManager.default

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func names(_ d: URL? = nil) -> [String] { ((try? fm.contentsOfDirectory(atPath: (d ?? dir).path)) ?? []).sorted() }

    @discardableResult
    private func file(_ name: String, _ content: String = "fictif") throws -> URL {
        let u = dir.appendingPathComponent(name)
        try content.write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    /// Dossier au contenu incompressible, assez gros pour que l'archivage dure plusieurs secondes.
    private func bigFolder(megabytes: Int = 60) throws -> URL {
        let d = dir.appendingPathComponent("Gros")
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        let bytes = Data((0..<(1 << 20)).map { _ in UInt8.random(in: 0...255) })
        fm.createFile(atPath: d.appendingPathComponent("a.bin").path, contents: nil)
        let h = try FileHandle(forWritingTo: d.appendingPathComponent("a.bin"))
        for _ in 0..<megabytes { try h.write(contentsOf: bytes) }
        try h.close()
        return d
    }

    private func target(_ id: String, for url: URL) throws -> ConvTarget {
        try #require(ConvEngine.targets(for: url).first { $0.id == id })
    }

    /// Cible factice : écrit un début de fichier, puis fait ce qu'on lui demande.
    private func fake(ext: String = "out", isFolder: Bool = false, then: @escaping @Sendable (ConvContext) async throws -> Void = { _ in }) -> ConvTarget {
        ConvTarget(id: "test", label: "Test", detail: "", group: "Data", ext: ext, isFolder: isFolder) { ctx in
            if isFolder {
                try FileManager.default.createDirectory(at: ctx.output, withIntermediateDirectories: true)
                try Data("début".utf8).write(to: ctx.output.appendingPathComponent("a.txt"))
            } else {
                try Data("début".utf8).write(to: ctx.output)
            }
            try await then(ctx)
            return [ctx.output]
        }
    }

    // MARK: Annulation

    @Test("Changer le séparateur d'un tableau garde l'ordre des colonnes et les valeurs telles quelles")
    func reseparated() throws {
        let csv = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: csv) }
        try "nom,prix,code,prix\nThé,2.50,007,1\nCafé,\"3,10\"\n".write(to: csv, atomically: true, encoding: .utf8)
        #expect(try DataConv.table(DataConv.readCells(csv, sep: ","), sep: "\t") == "nom\tprix\tcode\tprix\nThé\t2.50\t007\t1\nCafé\t3,10\t\t\n")
        #expect(try DataConv.markdownTable(DataConv.readCells(csv, sep: ",")).hasPrefix("| nom | prix | code | prix |\n"))
    }

    @Test("Annuler une archive ne laisse rien à côté de l'original", .timeLimit(.minutes(1)),
          arguments: ["archive.tarbz2", "archive.targz", "archive.zip"])
    func cancelArchive(id: String) async throws {
        let src = try bigFolder(), t = try target(id, for: src)
        let task = Task { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        try await Task.sleep(for: .milliseconds(250))
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(names() == ["Gros"])
        #expect(names(src) == ["a.bin"])
    }

    @Test("Annuler ne laisse voir aucun fichier, même pendant l'écriture", arguments: [false, true])
    func cancelNeverVisible(isFolder: Bool) async throws {
        let src = try file("source.txt"), started = AsyncStream<Void>.makeStream()
        let t = fake(ext: isFolder ? "" : "out", isFolder: isFolder) { _ in
            started.continuation.yield()
            try await Task.sleep(for: .seconds(30))
        }
        let task = Task { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        for await _ in started.stream { break }
        #expect(names() == ["source.txt"])
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(names() == ["source.txt"])
    }

    @Test("Un convertisseur qui ignore l'annulation ne finalise rien non plus")
    func cancelIgnored() async throws {
        let src = try file("source.txt"), started = AsyncStream<Void>.makeStream()
        let t = fake { _ in
            started.continuation.yield()
            while !Task.isCancelled { await Task.yield() }
        }
        let task = Task { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        for await _ in started.stream { break }
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(names() == ["source.txt"])
    }

    @Test("Une tâche déjà annulée ne lance pas l'outil")
    func cancelBeforeLaunch() async throws {
        let witness = dir.appendingPathComponent("temoin")
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await Shell.check("/usr/bin/touch", [witness.path])
        }
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(!fm.fileExists(atPath: witness.path))
    }

    // MARK: Erreur

    @Test("Un échec en cours d'écriture ne laisse rien", arguments: [false, true])
    func failure(isFolder: Bool) async throws {
        let src = try file("source.txt")
        let t = fake(ext: isFolder ? "" : "out", isFolder: isFolder) { _ in throw ConvError.failed("fictif") }
        await #expect(throws: ConvError.self) { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        #expect(names() == ["source.txt"])
    }

    @Test("Une archive abîmée échoue sans rien laisser", arguments: ["archive.extract", "archive.zip"])
    func corrupted(id: String) async throws {
        let src = try file("abime.tar.gz", "pas une archive"), t = try target(id, for: src)
        await #expect(throws: ConvError.self) { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        #expect(names() == ["abime.tar.gz"])
        #expect(try String(contentsOf: src, encoding: .utf8) == "pas une archive")
    }

    @Test("Un outil qui réussit sans produire son fichier est une erreur")
    func missingOutput() async throws {
        let src = try file("source.txt")
        let t = ConvTarget(id: "test", label: "", detail: "", group: "", ext: "out") { [$0.output] }
        await #expect(throws: (any Error).self) { try await ConvEngine.convert([src], with: t, progress: { _ in }) }
        #expect(names() == ["source.txt"])
    }

    // MARK: Collisions

    @Test("Un fichier existant garde son nom et son contenu")
    func collisionBefore() async throws {
        let src = try file("source.txt")
        try file("source.out", "précieux")
        let made = try await ConvEngine.convert([src], with: fake(), progress: { _ in })
        #expect(made.map(\.lastPathComponent) == ["source 2.out"])
        #expect(try String(contentsOf: dir.appendingPathComponent("source.out"), encoding: .utf8) == "précieux")
        #expect(names() == ["source 2.out", "source.out", "source.txt"])
    }

    @Test("Un fichier apparu pendant la conversion n'est pas écrasé", arguments: [false, true])
    func collisionDuring(isFolder: Bool) async throws {
        let src = try file("source.txt"), name = isFolder ? "source" : "source.out", taken = dir.appendingPathComponent(name)
        let t = fake(ext: isFolder ? "" : "out", isFolder: isFolder) { _ in try Data("précieux".utf8).write(to: taken) }
        let made = try await ConvEngine.convert([src], with: t, progress: { _ in })
        #expect(made.map(\.lastPathComponent) == [isFolder ? "source 2" : "source 2.out"])
        #expect(try String(contentsOf: taken, encoding: .utf8) == "précieux")
    }

    @Test("Un lien symbolique cassé occupe son nom : ni suivi, ni remplacé")
    func danglingLink() async throws {
        let src = try file("source.txt"), elsewhere = dir.appendingPathComponent("ailleurs")
        try fm.createSymbolicLink(at: dir.appendingPathComponent("source.out"), withDestinationURL: elsewhere)
        let made = try await ConvEngine.convert([src], with: fake(), progress: { _ in })
        #expect(made.map(\.lastPathComponent) == ["source 2.out"])
        #expect(!fm.fileExists(atPath: elsewhere.path))
    }

    @Test("HTML d'un document illustré : l'image d'un autre fichier n'est pas écrasée")
    func htmlSidecar() async throws {
        let doc = dir.appendingPathComponent("note.rtfd")
        try fm.createDirectory(at: doc, withIntermediateDirectories: true)
        try Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
            .write(to: doc.appendingPathComponent("photo.png"))
        try Data("{\\rtf1\\ansi Avant {{\\NeXTGraphic photo.png \\width100 \\height100}\n} apres}".utf8).write(to: doc.appendingPathComponent("TXT.rtf"))
        try file("photo.png", "précieux")
        let t = try #require(DocConv.targets(for: doc).first { $0.ext == "html" })
        let made = try await ConvEngine.convert([doc], with: t, progress: { _ in })
        #expect(try String(contentsOf: dir.appendingPathComponent("photo.png"), encoding: .utf8) == "précieux")
        #expect(made.map(\.lastPathComponent) == ["note.rtfd.html"])
        #expect(names() == ["note.rtfd", "note.rtfd.html", "photo 2.png", "photo.png"])
    }

    // MARK: Réussite

    @Test("Une archive réussie est complète, relisible, et l'original intact",
          arguments: ["archive.tarbz2", "archive.targz", "archive.tar", "archive.zip"])
    func roundTrip(id: String) async throws {
        let src = dir.appendingPathComponent("Projet")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try Data("contenu fictif".utf8).write(to: src.appendingPathComponent("a.txt"))
        let made = try await ConvEngine.convert([src], with: try target(id, for: src), progress: { _ in })
        let archive = try #require(made.first)
        #expect(archive.deletingLastPathComponent().path == dir.path)
        #expect(names() == ["Projet", archive.lastPathComponent].sorted())
        try fm.moveItem(at: src, to: dir.appendingPathComponent("Original"))
        let out = try await ConvEngine.convert([archive], with: try target("archive.extract", for: archive), progress: { _ in })
        let back = try #require(out.first).appendingPathComponent("Projet/a.txt")
        #expect(try String(contentsOf: back, encoding: .utf8) == "contenu fictif")
        #expect(try String(contentsOf: dir.appendingPathComponent("Original/a.txt"), encoding: .utf8) == "contenu fictif")
    }

    @Test("Un dossier en lecture seule est livré avec ses droits")
    func readOnlyFolder() async throws {
        let src = try file("source.txt")
        let t = fake(ext: "", isFolder: true) { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: $0.output.path) }
        let made = try #require(try await ConvEngine.convert([src], with: t, progress: { _ in }).first)
        #expect(try fm.attributesOfItem(atPath: made.path)[.posixPermissions] as? Int == 0o555)
        #expect(names(made) == ["a.txt"])
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: made.path)
    }

    @Test("Un PDF de plusieurs pages donne un dossier, numéroté si le nom est pris")
    func pdfPages() async throws {
        let src = dir.appendingPathComponent("rapport.pdf")
        var box = CGRect(x: 0, y: 0, width: 60, height: 80)
        let pdf = try #require(CGContext(src as CFURL, mediaBox: &box, nil))
        for _ in 0..<2 { pdf.beginPDFPage(nil); pdf.endPDFPage() }
        pdf.closePDF()
        let t = try target("pdf.png", for: src)
        for name in ["rapport pages", "rapport pages 2"] {
            let made = try await ConvEngine.convert([src], with: t, progress: { _ in })
            #expect(made.map(\.lastPathComponent) == [name])
            #expect(names(made.first) == ["page 001.png", "page 002.png"])
        }
        #expect(names() == ["rapport pages", "rapport pages 2", "rapport.pdf"])
    }

    @Test("Lot annulé : les fichiers déjà finis restent, complets ; aucun autre")
    func batch() async throws {
        let a = try file("a.txt"), b = try file("b.txt"), second = AsyncStream<Void>.makeStream()
        let t = fake { ctx in
            guard ctx.input.lastPathComponent == "b.txt" else { return }
            second.continuation.yield()
            try await Task.sleep(for: .seconds(30))
        }
        let task = Task { try await ConvEngine.convert([a, b], with: t, progress: { _ in }) }
        for await _ in second.stream { break }
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(names() == ["a.out", "a.txt", "b.txt"])
    }
}

/// L'ancienne tâche finit après l'annulation : elle ne doit plus toucher à l'état.
@MainActor
@Suite("Convertisseur : état après annulation")
struct ConverterModelTests {
    private func source() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString).txt")
        try "fictif".write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    private func until(_ what: () -> Bool) async throws {
        for _ in 0..<500 where !what() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(what())
    }

    /// Conversion qui dure jusqu'à son annulation, puis encore un peu.
    private let slow = ConvTarget(id: "lent", label: "Lent", detail: "", group: "", ext: "out") { _ in
        while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        await Task.detached { try? await Task.sleep(for: .milliseconds(150)) }.value
        throw ConvError.cancelled
    }

    @Test("« Recommencer » pendant une conversion revient à la page vide et y reste")
    func resetWhileRunning() async throws {
        let m = ConverterModel()
        m.load([try source()])
        try await until { m.phase == .ready }
        m.start(slow)
        try await Task.sleep(for: .milliseconds(50))
        m.reset()
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.phase == .idle)
        #expect(m.files.isEmpty)
    }

    @Test("Annuler puis relancer : la première tâche n'interrompt pas l'affichage de la seconde")
    func restart() async throws {
        let m = ConverterModel()
        m.load([try source()])
        try await until { m.phase == .ready }
        m.start(slow)
        try await Task.sleep(for: .milliseconds(50))
        m.cancel()
        #expect(m.phase == .ready)
        m.start(slow)
        try await Task.sleep(for: .milliseconds(400))
        #expect(m.phase == .running)
        m.cancel()
        try await Task.sleep(for: .milliseconds(300))   // la tâche annulée finit son ménage avant la fin du test
    }

    @Test("Quitter pendant une conversion : le programme lancé s'arrête avec l'app", .timeLimit(.minutes(1)))
    func quit() async throws {
        let m = ConverterModel(), note = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: note) }
        let long = ConvTarget(id: "long", label: "Long", detail: "", group: "", ext: "out") { _ in
            _ = try await Shell.check("/bin/sh", ["-c", "echo $$ > '\(note.path)'; exec /bin/sleep 60"])
            return []
        }
        m.load([try source()])
        try await until { m.phase == .ready }
        m.start(long)
        var pid: pid_t = 0
        try await until { pid = (try? String(contentsOf: note, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0; return pid > 0 }
        // Comme à la fermeture : rien d'autre ne tourne ensuite sur le fil principal.
        m.cancel()
        var gone = false
        for _ in 0..<200 where !gone { usleep(10_000); gone = kill(pid, 0) != 0 }
        #expect(gone)
        if !gone { kill(pid, SIGKILL) }
    }
}
