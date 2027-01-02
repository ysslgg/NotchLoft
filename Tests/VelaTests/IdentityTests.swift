import AgentBridge
import AppKit
import Testing
@testable import Vela

@MainActor
@Suite("Identité : de NotchLoft à Vela")
struct IdentityTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func plist(_ path: String) throws -> [String: Any] {
        try #require(NSDictionary(contentsOf: Self.root.appendingPathComponent(path)) as? [String: Any])
    }

    @Test("L'ancien nom n'apparaît que dans les textes de la reprise")
    func visibleTexts() throws {
        let old = Localization.fr.filter { $0.key.contains("NotchLoft") || $0.value.contains("NotchLoft") }
        #expect(old.count == 8 && old.allSatisfy { $0.key.contains("NotchLoft") && $0.value.contains("NotchLoft") }, "\(old.keys)")
        for file in ["Resources/Info.plist", "Resources/en.lproj/InfoPlist.strings", "Resources/fr.lproj/InfoPlist.strings"] {
            for (key, text) in try plist(file) where key.hasSuffix("UsageDescription") {
                #expect((text as? String)?.hasPrefix("Vela ") == true, "\(file) \(key)")
            }
        }
    }

    /// Un de ces noms qui change, et la version suivante ne retrouve plus les données, les réglages ou les agents.
    @Test("Les noms techniques, désormais fixés")
    func technicalNames() throws {
        #expect(AppData.publicFolder == "Vela Notch" && AppData.oldFolder == "NotchLoft")
        #expect(AgentConnection.Naming.current.plugin == "vela-notch" && AgentConnection.Naming.current.helper == "vela-hook")
        #expect(AgentConnection.Naming.old.plugin == "notchloft" && AgentConnection.Naming.old.helper == "notchloft-hook" && AgentConnection.Naming.old.author == "NotchLoft")
        #expect(AgentSocketPath.socket == "agents.sock" && Takeover.oldID == "com.notchloft.app")
        let info = try plist("Resources/Info.plist")
        #expect(info["CFBundleIdentifier"] as? String == "io.github.ysslgg.vela")
        for key in ["CFBundleExecutable", "CFBundleName", "CFBundleDisplayName"] { #expect(info[key] as? String == "Vela") }
        for language in ["en", "fr"] {
            let names = try plist("Resources/\(language).lproj/InfoPlist.strings")
            #expect(names["CFBundleDisplayName"] as? String == AppIdentity.name && names["CFBundleName"] as? String == AppIdentity.name)
        }
    }

    @Test("L'icône : Premium Minimal d'office, choix gardé, sans lien avec le style")
    func iconChoice() throws {
        let name = testDefaultsName(), d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        #expect(Settings(d).appIcon == .minimal)
        d.set(VisualStyle.glass.rawValue, forKey: VisualStyle.key)
        #expect(Settings(d).appIcon == .minimal, "le style ne choisit pas l'icône")
        Settings(d).appIcon = .glass
        #expect(Settings(d).appIcon == .glass && d.string(forKey: VisualStyle.key) == "glass")
        d.set(VisualStyle.minimal.rawValue, forKey: VisualStyle.key)
        #expect(Settings(d).appIcon == .glass)
        d.set("inconnue", forKey: "appIcon")
        #expect(Settings(d).appIcon == .minimal)
    }

    /// Points lus sur le V, en haut à gauche de l'image. L'ancien logo avait un cadre et une encoche pleine.
    @Test("La barre des menus montre le V de Vela, avec ou sans pastille", arguments: [false, true])
    func menuBarIcon(badge: Bool) throws {
        let image = MenuBarIcon.make(badge: badge), scale = 4
        #expect(image.isTemplate, "macOS la teinte selon la barre")
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 19 * scale, pixelsHigh: 18 * scale, bitsPerSample: 8,
                                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        func filled(_ x: Double, _ y: Double) -> Bool { (rep.colorAt(x: Int(x * Double(scale)), y: Int(y * Double(scale)))?.alphaComponent ?? 0) > 0.5 }
        #expect(filled(3.5, 3.6) && filled(15.5, 3.6), "les deux branches")
        #expect(filled(9.5, 14.5), "la pointe")
        #expect(!filled(9.5, 3.6), "l'encoche est creusée")
        #expect(!filled(9, 8.4), "le pli")
        #expect(!filled(2.5, 14) && !filled(1.8, 9), "aucun cadre autour du V")
        #expect(filled(16, 13.4) == badge, "la pastille")
    }

    @Test("Les deux icônes : toutes les tailles, coins transparents, aucun reste de la planche", arguments: ["AppIcon", "VelaGlass"])
    func iconFiles(name: String) throws {
        let image = try #require(NSImage(contentsOf: Self.root.appendingPathComponent("Resources/\(name).icns")))
        let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        #expect(Set(reps.map(\.pixelsWide)).isSuperset(of: [16, 32, 64, 128, 256, 512, 1024]))
        let big = try #require(reps.first { $0.pixelsWide == 1024 })
        for (x, y) in [(0, 0), (1023, 0), (0, 1023), (1023, 1023), (512, 40), (40, 512), (130, 130), (893, 130), (150, 150), (873, 150)] {
            #expect((big.colorAt(x: x, y: y)?.alphaComponent ?? 1) < 0.35, "\(x), \(y) : au plus l'ombre")
        }
        #expect(big.colorAt(x: 512, y: 512)?.alphaComponent == 1)
        // Le fond beige de la planche est le seul ton clair et chaud : il ne doit rester nulle part au bord.
        var beige = 0
        for i in 100..<924 {
            for (x, y) in [(i, 101), (i, 922), (101, i), (922, i)] {
                guard let c = big.colorAt(x: x, y: y), c.alphaComponent > 0.9, name == "AppIcon" else { continue }
                if c.redComponent > 0.7, c.redComponent - c.blueComponent > 0.03 { beige += 1 }
            }
        }
        #expect(beige == 0)
    }

    @Test("Un clip prélevé par NotchLoft porte le nouveau nom, ceux des autres apps le leur")
    func ownClips() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("nl-nom-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let dir = base.appendingPathComponent("Clips")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var mine = ClipItem(kind: .color, text: "#7C5CFF"), other = ClipItem(kind: .text, text: "NotchLoft")
        mine.appName = "NotchLoft"
        other.appName = "Notes"
        try JSONEncoder().encode([mine, other]).write(to: dir.appendingPathComponent("index.json"))
        let pasteboard = NSPasteboard(name: .init("nl-nom-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let store = ClipboardStore(base: base, pasteboard: pasteboard)
        #expect(store.items.map(\.appName) == ["Vela", "Notes"] && store.items[1].text == "NotchLoft")
    }

    @Test("Mise à jour : le DMG est trouvé sous l'ancien nom comme sous le nouveau", arguments: ["NotchLoft", "Vela"])
    func updateAsset(name: String) throws {
        let page = "https://github.com/ysslgg/\(name)/releases"
        let json: [String: Any] = ["tag_name": "v9.1.0", "html_url": "\(page)/tag/v9.1.0", "assets": ["SHA256SUMS.txt", "\(name).zip", "\(name).dmg"].map {
            ["name": $0, "browser_download_url": "\(page)/download/v9.1.0/\($0)"]
        }]
        let release = try #require(UpdateChecker.parse(JSONSerialization.data(withJSONObject: json)))
        #expect(release.version == "9.1.0" && release.dmg?.absoluteString == "\(page)/download/v9.1.0/\(name).dmg")
    }
}
