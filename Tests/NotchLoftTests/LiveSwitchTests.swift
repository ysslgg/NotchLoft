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
    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.25)) }

    @Test("Saisie, curseur, focus, sélection et défilement survivent à six bascules")
    func keepsEverything() throws {
        _ = NSApplication.shared
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        let dir = base.appendingPathComponent("Clips")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let items = (1...20).map { ClipItem(kind: .text, text: "Clip fictif \($0)") }
        try JSONEncoder().encode(items).write(to: dir.appendingPathComponent("index.json"))
        let clips = ClipboardStore(base: base)

        let suite = "notchloft.tests.\(UUID().uuidString)"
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
        settle()

        let field = try #require(all(NSTextField.self, in: window.contentView!).first { $0.isEditable })
        #expect(window.makeFirstResponder(field))
        let editor = try #require(window.fieldEditor(false, for: field) as? NSTextView)
        editor.insertText("fictif", replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
        #expect(browse.query == "fictif")
        editor.setSelectedRange(NSRange(location: 2, length: 3))
        browse.selected = clips.items[7].id
        settle()
        let scrolls = all(NSScrollView.self, in: window.contentView!)
        let strip = try #require(scrolls.max { $0.documentView?.frame.width ?? 0 < $1.documentView?.frame.width ?? 0 })
        let offset = strip.contentView.bounds.origin
        #expect(offset.x > 100)

        for i in 0..<6 {
            themes.select(i % 2 == 0 ? .glass : .minimal)
            settle()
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
