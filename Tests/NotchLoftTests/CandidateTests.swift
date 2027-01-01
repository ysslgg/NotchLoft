#if NOTCHLOFT_CANDIDATE
import AgentBridge
import Foundation
import Testing
@testable import NotchLoft

@Suite("V4 Candidate : données à part")
final class CandidateTests {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-essai-\(UUID().uuidString)", isDirectory: true)
    let names = (0..<2).map { _ in testDefaultsName() }
    deinit {
        try? FileManager.default.removeItem(at: base)
        names.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
    }

    private func contents(_ u: URL) throws -> [String: Data] {
        var all: [String: Data] = [:]
        for p in try FileManager.default.subpathsOfDirectory(atPath: u.path) { all[p] = FileManager.default.contents(atPath: u.appendingPathComponent(p).path) ?? Data() }
        return all
    }

    @Test("La copie reprend données et réglages sans toucher aux originaux, et ne remplace jamais rien")
    func copy() throws {
        let fm = FileManager.default, source = base.appendingPathComponent("NotchLoft"), target = base.appendingPathComponent("NotchLoft Candidate")
        for d in ["Clips/blobs", "Agents", "Quotas"] { try fm.createDirectory(at: source.appendingPathComponent(d), withIntermediateDirectories: true) }
        try Data("fictif".utf8).write(to: source.appendingPathComponent("Clips/clips.json"))
        try Data("image".utf8).write(to: source.appendingPathComponent("Clips/blobs/a.png"))
        try Data("x".utf8).write(to: source.appendingPathComponent("Quotas/quotas.json"))
        let old = try #require(UserDefaults(suiteName: names[0])), new = try #require(UserDefaults(suiteName: names[1]))
        old.set("fr", forKey: "language"); old.set(7, forKey: "clipMaxMB")
        let before = try contents(source), settings = old.persistentDomain(forName: names[0]) as NSDictionary?

        try CandidateCopy.run(from: source, to: target, domain: names[0], into: new)
        let after = try contents(target)
        #expect(after["Clips/clips.json"] == Data("fictif".utf8) && after["Clips/blobs/a.png"] == Data("image".utf8))
        #expect(after["Quotas/quotas.json"] == nil)
        #expect(new.string(forKey: "language") == "fr" && new.integer(forKey: "clipMaxMB") == 7)

        // Modifier l'essai ne change pas l'original.
        try Data("autre".utf8).write(to: target.appendingPathComponent("Clips/clips.json"))
        new.set("en", forKey: "language")
        #expect(try contents(source) == before)
        #expect(old.persistentDomain(forName: names[0]) as NSDictionary? == settings)

        #expect(throws: (any Error).self) { try CandidateCopy.run(from: source, to: target, domain: names[0], into: new) }
        #expect(try Data(contentsOf: target.appendingPathComponent("Clips/clips.json")) == Data("autre".utf8))
        #expect(try fm.contentsOfDirectory(atPath: base.path).sorted() == ["NotchLoft", "NotchLoft Candidate"])
    }

    @Test("Dossier à part, et aucune recherche de mise à jour")
    @MainActor
    func separate() {
        #expect(AppData.directory.lastPathComponent == "NotchLoft Candidate")
        #expect(AgentSocketPath.defaultDirectory.path.contains("NotchLoft Candidate/Agents"))
        #expect(!UpdateChecker.isAvailable)
        UpdateChecker.shared.check(manual: false)
        #expect(UpdateChecker.shared.state == .idle)
    }
}
#endif
