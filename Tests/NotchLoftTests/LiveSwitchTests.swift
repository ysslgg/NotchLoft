import AppKit
import Combine
import SwiftUI
import Testing
@testable import NotchLoft

/// Bascule entre les deux styles sur la vraie vue du presse-papiers, dans une fenêtre jamais affichée à l'écran.
@MainActor
@Suite("Changement de style à chaud", .serialized)
struct LiveSwitchTests {
    private func all<T: NSView>(_ type: T.Type, in v: NSView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all(type, in: $0) } }
    /// Un quart de seconde d'affichage, en rendant le fil principal entre deux passes : d'un seul bloc, les autres suites
    /// attendaient près de 3 s et manquaient leurs délais.
    private func settle() async {
        let end = Date().addingTimeInterval(0.25)
        while Date() < end {
            Self.pump()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
    private static func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }

    @Test("Saisie, curseur, focus, sélection et défilement survivent à six bascules")
    func keepsEverything() async throws {
        _ = NSApplication.shared
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        let dir = base.appendingPathComponent("Clips")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let items = (1...20).map { ClipItem(kind: .text, text: "Clip fictif \($0)") }
        try JSONEncoder().encode(items).write(to: dir.appendingPathComponent("index.json"))
        let clips = ClipboardStore(base: base)

        let suite = testDefaultsName()
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let themes = ThemeStore(defaults: defaults, accent: Just(.lavender).eraseToAnyPublisher(), accessibility: { .init() })
        let browse = ClipBrowse.shared
        browse.query = ""
        let g = NotchGeometry(notchWidth: 185, notchHeight: 32, hasHardwareNotch: true)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 260), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ThemeRoot(store: themes) {
            ClipPanelContent(store: clips, geometry: g, width: 612, accent: .white, quick: true)
        })
        window.layoutIfNeeded()
        await settle()

        let field = try #require(all(NSTextField.self, in: window.contentView!).first { $0.isEditable })
        #expect(window.makeFirstResponder(field))
        let editor = try #require(window.fieldEditor(false, for: field) as? NSTextView)
        editor.insertText("fictif", replacementRange: NSRange(location: NSNotFound, length: 0))
        await settle()
        #expect(browse.query == "fictif")
        editor.setSelectedRange(NSRange(location: 2, length: 3))
        browse.selected = clips.items[7].id
        await settle()
        let scrolls = all(NSScrollView.self, in: window.contentView!)
        let strip = try #require(scrolls.max { $0.documentView?.frame.width ?? 0 < $1.documentView?.frame.width ?? 0 })
        // La position de départ se relève une fois le défilement animé terminé : sur un Mac chargé, il dépasse l'attente d'avant.
        var offset = strip.contentView.bounds.origin
        for _ in 0..<20 {
            await settle()
            if strip.contentView.bounds.origin == offset { break }
            offset = strip.contentView.bounds.origin
        }
        #expect(offset.x > 100)

        for i in 0..<6 {
            themes.select(i % 2 == 0 ? .glass : .minimal)
            await settle()
            #expect(window.firstResponder === editor)
            #expect(all(NSTextField.self, in: window.contentView!).first { $0.isEditable } === field)
            #expect(editor.string == "fictif")
            #expect(editor.selectedRange() == NSRange(location: 2, length: 3))
            #expect(browse.query == "fictif" && browse.selected == clips.items[7].id)
            #expect(all(NSScrollView.self, in: window.contentView!).contains { $0 === strip })
            #expect(strip.contentView.bounds.origin == offset)
        }
        browse.query = ""
        browse.selected = nil
        window.close()
    }
}
