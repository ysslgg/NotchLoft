import AppKit
import Combine
import SwiftUI

/// Panneau qui peut recevoir le clavier sans activer l'app : l'app en cours garde la main.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Collage rapide (⌃⌘V) : l'encoche s'ouvre avec la recherche, on choisit au clavier.
/// ← → choisir · Espace aperçu · ↩ coller · ⌘1…9 coller directement · Échap fermer.
@MainActor
final class QuickPaste {
    static let shared = QuickPaste()

    private var panel: KeyPanel?
    private var monitor: Any?
    private var resignObserver: Any?
    weak var store: ClipboardStore?
    weak var notch: NotchWindowController?
    private(set) var isShown = false
    /// Cadre du panneau affiché (pour le survol des cartes).
    var frame: NSRect? { isShown ? panel?.frame : nil }

    /// Hauteur du bloc principal (sans l'aperçu).
    static func mainHeight(_ g: NotchGeometry) -> CGFloat { NotchPage.clipboard.size.height + max(0, g.notchHeight - 32) }

    private var size: CGSize {
        let g = notch?.ui.geometry ?? NotchGeometry(notchWidth: 185, notchHeight: 32, hasHardwareNotch: false)
        let main = Self.mainHeight(g)
        let preview = ClipBrowse.shared.previewID == nil ? 0 : ClipStyle.previewGap + ClipStyle.previewHeight
        return CGSize(width: NotchPage.clipboard.size.width, height: main + preview)
    }

    /// L'aperçu agrandit la fenêtre vers le bas ; sinon elle ne couvre que le bloc principal.
    private func resize() {
        guard isShown, let p = panel, let screen = p.screen ?? NSScreen.main else { return }
        let sz = size
        p.setFrame(NSRect(x: screen.frame.midX - sz.width / 2, y: screen.frame.maxY - sz.height,
                          width: sz.width, height: sz.height), display: true)
    }

    func toggle() { isShown ? close() : show() }

    func show() {
        guard let store, Settings.shared.enableClipboard else { return }
        guard let (screen, geometry) = NotchGeometry.resolve() else { return }
        notch?.suspended = true
        let browse = ClipBrowse.shared
        browse.query = ""
        browse.previewID = nil
        browse.selected = browse.list(store).first?.id

        let p = panel ?? makePanel()
        panel = p
        let sz = size
        p.contentView = NSHostingView(rootView: ThemeRoot { QuickPasteView(store: store, geometry: geometry, size: sz) })
        p.setFrame(NSRect(x: screen.frame.midX - sz.width / 2, y: screen.frame.maxY - sz.height,
                          width: sz.width, height: sz.height), display: true)
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = ThemeStore.shared.theme.motion.seconds(0.14); p.animator().alphaValue = 1 }
        isShown = true
        installMonitor()
    }

    func close() {
        guard isShown, let p = panel else { return }
        isShown = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        previewObserver = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        ClipBrowse.shared.previewID = nil
        // La recherche ne concerne que le collage rapide : l'encoche au survol repart de tout l'historique.
        ClipBrowse.shared.query = ""
        MouseHub.shared.location = CGPoint(x: -10_000, y: -10_000)
        p.orderOut(nil)
        notch?.suspended = false
    }

    private func makePanel() -> KeyPanel {
        let p = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.becomesKeyOnlyIfNeeded = false
        p.acceptsMouseMovedEvents = true
        return p
    }

    private var previewObserver: AnyCancellable?

    private func installMonitor() {
        previewObserver = ClipBrowse.shared.$previewID.dropFirst().sink { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { QuickPaste.shared.resize() } }
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                object: panel, queue: .main) { _ in
            MainActor.assumeIsolated { QuickPaste.shared.close() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated { QuickPaste.shared.handle(e) } ? nil : e
        }
    }

    private func handle(_ e: NSEvent) -> Bool {
        guard let store else { return false }
        let browse = ClipBrowse.shared
        let list = browse.list(store)
        let idx = list.firstIndex { $0.id == browse.selected } ?? 0
        func select(_ i: Int) {
            guard !list.isEmpty else { return }
            browse.selected = list[min(max(0, i), list.count - 1)].id
            if browse.previewID != nil { browse.previewID = browse.selected }
        }
        if e.modifierFlags.contains(.command), let ch = e.charactersIgnoringModifiers, let d = Int(ch) {
            let i = d == 0 ? 9 : d - 1
            if i < list.count { pick(list[i]) }
            return true
        }
        // ⌘⌫ : supprime le clip choisi.
        if e.modifierFlags.contains(.command), e.keyCode == 51, idx < list.count {
            let it = list[idx]
            let next = list.indices.contains(idx + 1) ? list[idx + 1].id : (idx > 0 ? list[idx - 1].id : nil)
            if browse.previewID == it.id { browse.previewID = nil }
            store.remove(it)
            browse.selected = next
            return true
        }
        switch e.keyCode {
        case 53: // Échap
            if browse.previewID != nil { browse.previewID = nil } else { close() }
            return true
        case 123, 126: select(idx - 1); return true
        case 124, 125: select(idx + 1); return true
        case 36, 76:
            if idx < list.count { pick(list[idx], style: e.modifierFlags.contains(.shift) ? .plain : .original) }
            return true
        case 49 where browse.query.isEmpty || browse.previewID != nil:
            browse.previewID = browse.previewID == nil ? browse.selected : nil
            return true
        default:
            return false
        }
    }

    /// Ferme le panneau puis colle dans l'app qui était au premier plan.
    func pick(_ item: ClipItem, style: CopyStyle = .original) {
        close()
        store?.paste(item, style: style, delay: 0.12)
    }

    /// ⌃⌘1…9, 0 : colle la n-ième copie récente sans rien ouvrir.
    func pasteRecent(_ i: Int) {
        guard let store, i < store.items.count else { return }
        store.paste(store.items[i], delay: 0.05)
    }
}

private struct QuickPasteView: View {
    @ObservedObject var store: ClipboardStore
    let geometry: NotchGeometry
    let size: CGSize
    @Environment(\.theme) private var theme
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared
    /// Le panneau sort de l'encoche comme elle s'ouvrirait, puis son contenu apparaît en cascade.
    @State private var appeared = false

    private let shape = NotchShape(topRadius: NotchShape.openFlare, bottomRadius: 24)

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            ClipPanelContent(store: store, geometry: geometry, width: size.width - 2 * NotchShape.openFlare,
                             accent: theme.accent, quick: true)
                .environment(\.notchOpen, appeared)
                .frame(width: size.width - 2 * NotchShape.openFlare, height: QuickPaste.mainHeight(geometry))
                .frame(width: size.width)
                .background(NotchBackdrop())
                .clipShape(shape)
                .overlay(NotchRim(shape: shape))
                .scaleEffect(x: appeared ? 1 : 0.55, y: appeared ? 1 : 0.25, anchor: .top)
                .opacity(appeared ? 1 : 0)
            if let pid = browse.previewID, let it = store.item(pid) {
                ClipPreviewBox(item: it, store: store, accent: theme.accent) { browse.previewID = nil }
                    .frame(width: size.width - 2 * NotchShape.openFlare, height: ClipStyle.previewHeight)
                    .modifier(PreviewBlock())
                    .offset(y: QuickPaste.mainHeight(geometry) + ClipStyle.previewGap)
                    .transition(.opacity)
            }
        }
        // La hauteur suit la fenêtre : elle s'agrandit quand l'aperçu s'ouvre.
        .frame(width: size.width, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay { HoverLabelOverlay(windowWidth: size.width) }
        .animation(theme.motion.cardIn, value: browse.previewID)
        .onChange(of: browse.query) { _, _ in browse.selected = browse.list(store).first?.id }
        .onChange(of: browse.kind) { _, _ in browse.selected = browse.list(store).first?.id }
        .onChange(of: browse.app) { _, _ in browse.selected = browse.list(store).first?.id }
        .onChange(of: browse.favorites) { _, _ in browse.selected = browse.list(store).first?.id }
        .onChange(of: browse.collection) { _, _ in browse.selected = browse.list(store).first?.id }
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(theme.motion.unlessReduced(.spring(response: 0.38, dampingFraction: 0.78))) { appeared = true } }
        .id(settings.language.rawValue)
    }
}
