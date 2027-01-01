import AppKit
import Combine
import SwiftUI

/// Icône de la barre des menus et son panneau. Fait main plutôt qu'avec `MenuBarExtra` : le panneau de macOS
/// ne se laisse pas refermer par l'app (il fallait ensuite cliquer deux fois sur l'icône), et son apparition
/// comme le redimensionnement des sections ne se règlent pas.
@MainActor
final class MenuPanelController: NSObject {
    static let shared = MenuPanelController()

    static let width: CGFloat = 340
    /// Marge transparente autour du panneau, pour son ombre.
    fileprivate static let margin: CGFloat = 24
    fileprivate static let topMargin: CGFloat = 6

    private var item: NSStatusItem?
    private var panel: MenuPanelWindow?
    private let model = MenuPanelModel()
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    /// Hauteur du panneau, marges comprises.
    private var height: CGFloat = 0
    /// Haut de la fenêtre, fixe tant que le panneau est ouvert.
    private var top: CGFloat = 0
    private var generation = 0

    private(set) var isOpen = false

    func install() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.setAccessibilityTitle(AppIdentity.name)
        self.item = item
        refreshIcon()
        // `state` prévient avant de changer : on relit au tour suivant.
        UpdateChecker.shared.$state
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshIcon() } }
            .store(in: &cancellables)
    }

    private func refreshIcon() {
        item?.button?.image = MenuBarIcon.make(badge: UpdateChecker.shared.hasUpdate)
    }

    @objc private func toggle() {
        isOpen ? close() : show()
    }

    // MARK: Ouverture

    /// `section` : réglages à déplier d'emblée.
    func show(section: MenuSection? = nil) {
        guard !isOpen, let button = item?.button, let buttonWindow = button.window else { return }
        let panel = self.panel ?? makePanel()
        Settings.shared.refreshSystemSettings()   // modifiable aussi depuis ⌘⇧5
        isOpen = true
        generation += 1

        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? buttonRect
        let m = Self.margin
        var x = buttonRect.minX - 10
        x = min(x, visible.maxX - Self.width - 8)
        x = max(x, visible.minX + 8)
        top = buttonRect.minY - 4 + Self.topMargin
        let h = height > 1 ? height : 600
        panel.setFrame(NSRect(x: x - m, y: top - h, width: Self.width + 2 * m, height: h), display: false)

        model.shown = false
        model.section = section
        model.maxHeight = top - Self.topMargin - visible.minY - 8
        #if DEBUG
        // Aide aux essais : NOTCHLOFT_MENU_HEIGHT=780 imite un écran plus petit.
        if let h = ProcessInfo.processInfo.environment["NOTCHLOFT_MENU_HEIGHT"].flatMap(Double.init) { model.maxHeight = h }
        #endif
        model.mounted = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)   // l'anneau de focus n'apparaît qu'à la première tabulation
        keepHighlighted()
        // Un tour de boucle pour que la hauteur soit connue, puis le panneau se déploie depuis l'icône.
        DispatchQueue.main.async { [self] in
            withAnimation(ThemeStore.shared.theme.motion.menuIn) { model.shown = true }
        }
        installMonitors()
    }

    /// L'icône reste en surbrillance tant que le panneau est ouvert. Le bouton l'éteint lui-même au relâchement
    /// du clic : on la rallume une fois le bouton relâché.
    private func keepHighlighted() {
        guard isOpen, let button = item?.button else { return }
        if NSEvent.pressedMouseButtons != 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.keepHighlighted() }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isOpen else { return }
                button.highlight(true)
                button.isHighlighted = true
            }
        }
    }

    // MARK: Fermeture

    func close() {
        guard isOpen else { return }
        isOpen = false
        generation += 1
        let gen = generation
        removeMonitors()
        item?.button?.highlight(false)
        item?.button?.isHighlighted = false
        withAnimation(ThemeStore.shared.theme.motion.menuOut) { model.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            guard gen == generation else { return }
            panel?.orderOut(nil)
            model.mounted = false
        }
    }

    // MARK: Hauteur

    /// Suit la hauteur du contenu, le haut restant collé sous la barre des menus. La fenêtre s'agrandit tout de
    /// suite (le panneau s'y déplie ensuite en douceur) et ne rétrécit qu'une fois le repli terminé, pour ne
    /// jamais rogner le panneau en cours d'animation.
    fileprivate func contentHeightChanged(_ h: CGFloat) {
        guard h > 1, abs(h - height) > 0.5 else { return }
        height = h
        guard let panel, panel.isVisible else { return }
        // Comparé à la fenêtre et non à la valeur précédente : SwiftUI annonce parfois deux hauteurs de suite
        // (906 puis 904 au dépli), et la seconde passait pour un repli, ce qui retardait l'agrandissement.
        if h > panel.frame.height - 0.5 || !model.shown {
            resize(panel, to: h)
        } else {
            let gen = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [self] in
                guard gen == generation, abs(height - h) < 0.5 else { return }
                resize(panel, to: h)
            }
        }
    }

    private func resize(_ panel: NSPanel, to h: CGFloat) {
        let f = panel.frame
        guard abs(f.height - h) > 0.5 || abs(f.maxY - top) > 0.5 else { return }
        panel.setFrame(NSRect(x: f.minX, y: top - h, width: f.width, height: h), display: true)
    }

    // MARK: Fenêtre

    private func makePanel() -> MenuPanelWindow {
        let panel = MenuPanelWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width + 2 * Self.margin, height: 600),
                                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.appearance = NSAppearance(named: .darkAqua) // sombre dans les deux styles, comme l'encoche ; les alertes suivent le Mac
        panel.backgroundColor = .clear
        panel.hasShadow = false // ombre dessinée par SwiftUI, qui suit l'animation
        panel.isFloatingPanel = true
        panel.level = .popUpMenu // après isFloatingPanel, qui le remet au niveau « flottant »
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = NSHostingView(rootView: ThemeRoot { MenuPanelRoot(model: model) { [weak self] h in
            self?.contentHeightChanged(h)
        } })
        host.sizingOptions = []
        // La vue SwiftUI garde une hauteur fixe, collée en haut ; seule la fenêtre change de taille et rogne le
        // vide en dessous. Si SwiftUI voyait sa taille changer pendant le dépli, il animerait ce changement aussi
        // et le panneau descendait puis remontait.
        let container = NSView(frame: panel.contentLayoutRect)
        let tall = max(NSScreen.screens.map(\.frame.height).max() ?? 1200, 1200)
        host.frame = NSRect(x: 0, y: container.bounds.height - tall, width: container.bounds.width, height: tall)
        host.autoresizingMask = [.width, .minYMargin]
        container.addSubview(host)
        panel.contentView = container
        self.panel = panel
        return panel
    }

    // MARK: Clics à côté, Échap

    private func installMonitors() {
        removeMonitors()
        let outside: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: outside, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                // Sur macOS 26, l'icône vit hors de l'app : son clic arrive ici, et c'est `toggle` qui s'en charge.
                guard let self, !self.buttonContains(NSEvent.mouseLocation) else { return }
                self.close()
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: outside, handler: { [weak self] event in
            let w = event.window
            MainActor.assumeIsolated {
                guard let self, let w else { return }
                // Le panneau lui-même, l'icône (qui gère son propre clic) et les listes de choix ouvertes depuis le panneau.
                if w === self.panel || w === self.item?.button?.window || w.level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
                    return
                }
                self.close()
            }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let closed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isOpen else { return false }
                self.close()
                return true
            }
            return closed ? nil : event
        }) { monitors.append(m) }
        // ⌘⇥ vers une autre app.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.close() }
        })
    }

    private func buttonContains(_ point: NSPoint) -> Bool {
        guard let button = item?.button, let w = button.window else { return false }
        return w.convertToScreen(button.convert(button.bounds, to: nil)).contains(point)
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
    }
}

private final class MenuPanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class MenuPanelModel: ObservableObject {
    @Published var shown = false
    /// Contenu présent seulement panneau affiché : caché, il suivait encore le Pomodoro à chaque seconde.
    @Published var mounted = false
    var section: MenuSection?
    /// Du bas de la barre des menus au bas de l'écran (ou au Dock).
    var maxHeight = CGFloat.infinity
}

/// Le panneau sur son fond (mat ou vitré), avec son ombre et son apparition : il se déplie depuis l'icône.
private struct MenuPanelRoot: View {
    @ObservedObject var model: MenuPanelModel
    let onHeight: (CGFloat) -> Void
    @Environment(\.theme) private var theme

    private let shape = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)

    var body: some View {
        ZStack(alignment: .top) {
            if model.mounted { panel }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var panel: some View {
        MenuPanel(section: model.section, maxHeight: model.maxHeight)
            .background(PanelSurface(shape: shape))
            .clipShape(shape)
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
            .scaleEffect(model.shown || theme.motion.reduced ? 1 : 0.97, anchor: .top)
            .offset(y: model.shown || theme.motion.reduced ? 0 : -6)
            .opacity(model.shown ? 1 : 0)
            .padding(.horizontal, MenuPanelController.margin)
            .padding(.top, MenuPanelController.topMargin)
            .padding(.bottom, MenuPanelController.margin)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { onHeight(g.size.height) }
                    .onChange(of: g.size.height) { _, h in onHeight(h) }
            })
    }
}


