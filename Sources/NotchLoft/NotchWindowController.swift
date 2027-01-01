import AppKit
import Combine
import SwiftUI

/// Panneau sans bordure, transparent et non activant, posé sur l'encoche.
final class NotchPanel: NSPanel {
    /// Vrai seulement quand l'utilisateur a ouvert l'encoche depuis le menu.
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
    // Empêche macOS de repousser la fenêtre sous la barre des menus.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class NotchWindowController {
    let ui = NotchUIState()
    /// Le collage rapide (clavier) est affiché par-dessus : l'encoche ne s'ouvre pas au survol.
    var suspended = false {
        didSet { if suspended { cancelPending(); setExpanded(false) } }
    }
    private let panel: NotchPanel
    private var screen: NSScreen?

    private var monitors: [Any] = []
    private var pending: DispatchWorkItem?
    private var pendingTarget: Bool?
    private var settingsObserver: AnyCancellable?
    private var copyObserver: AnyCancellable?
    private var copyFlashEnd: DispatchWorkItem?

    private let tools: ToolsHub
    private let animator = ArrivalAnimator()
    private var peekUntil = Date.distantPast
    /// Ouverte au clavier : elle ne se referme pas tant que la souris n'y est pas entrée.
    private var held = false
    private var previewTarget: Bool?
    private var previewWork: DispatchWorkItem?

    init(tools: ToolsHub) {
        self.tools = tools
        panel = NotchPanel(
            contentRect: NSRect(origin: .zero, size: NotchGeometry.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true

        let host = NSHostingView(rootView: NotchRootView(ui: ui, tools: tools))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: NotchGeometry.panelSize)
        panel.contentView = host
    }

    func start() {
        reposition()
        MenuBarRoom.shared.notchFrame = { [weak self] in
            guard let self, let screen = self.screen else { return nil }
            let g = self.ui.geometry
            return NSRect(x: screen.frame.midX - g.notchWidth / 2, y: screen.frame.maxY - g.notchHeight,
                          width: g.notchWidth, height: g.notchHeight)
        }
        // Première mesure (la plus longue) en arrière-plan, pour que le minuteur la connaisse dès son affichage.
        MenuBarRoom.shared.refresh()
        // Aide aux tests : NOTCHLOFT_OPEN_PAGE=<page> ouvre l'encoche sur cette page quelques secondes.
        if let name = TestSwitch.value("OPEN_PAGE"), let page = NotchPage(rawValue: name) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.open(page: page, for: 8) }
        }
        // Clic sur l'indicateur ou son aperçu : la souris est déjà dessus, l'encoche se refermera dès qu'elle en sort.
        ui.openAgents = { [weak self] in
            MainActor.assumeIsolated {
                HoverLabelHub.shared.waitForMove()
                self?.open(page: .agents, for: 0.6)
            }
        }
        dragBaseline = NSPasteboard(name: .drag).changeCount
        tools.shelf.arrivalHandler = { [weak self] shot in
            MainActor.assumeIsolated { self?.celebrate(shot) }
        }
        // Les annonces attendent que l'encoche soit fermée et libre.
        Announcer.shared.canShow = { [weak self] in
            MainActor.assumeIsolated { self.map { !$0.ui.expanded && !$0.suspended } ?? false }
        }
        // Chaque nouvelle copie : l'encoche fermée s'élargit un instant (aperçu + coche), puis se rétracte.
        copyObserver = tools.clipboard.$captured.dropFirst().compactMap { $0 }.sink { [weak self] item in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.flashCopy(item) } }
        }
        settingsObserver = Settings.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reposition() } }
        }
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.ui.keyboard == true { self?.setExpanded(false) } }
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            let closes = MainActor.assumeIsolated { e.keyCode == 53 && self?.ui.keyboard == true }
            if closes { MainActor.assumeIsolated { self?.setExpanded(false) } }
            return closes ? nil : e
        }) { monitors.append(m) }
        // Pendant un vrai glisser-déposer, macOS ne livre plus d'événements de souris aux autres apps :
        // on surveille donc la position du curseur par sondage tant que le bouton reste enfoncé.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.startDragPolling() }
        }) { monitors.append(m) }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseChanged() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.mouseChanged() }
            return e
        }) { monitors.append(m) }
    }

    // MARK: Placement

    private func reposition() {
        guard let (screen, geometry) = NotchGeometry.resolve() else { return }
        self.screen = screen
        ui.geometry = geometry
        let size = NotchGeometry.panelSize
        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func flashCopy(_ item: ClipItem) {
        guard Settings.shared.animateCopies, !ui.expanded, !suspended, Settings.shared.enableClipboard else { return }
        copyFlashEnd?.cancel()
        ui.copyFlash = item
        if Settings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.ui.copyFlash = nil }
        }
        copyFlashEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    // MARK: Survol

    /// L'encoche s'ouvre au survol dès qu'au moins un outil est actif.
    private var canExpand: Bool { Settings.shared.hasTools && !suspended }

    /// Un fichier est en cours de glissement (bouton enfoncé + fichiers sur le presse-papiers de glisser).
    /// macOS garde le contenu du dernier glisser-déposer après la fin du geste : un simple clic ne doit
    /// donc pas passer pour un glissement. Un vrai glissement de fichier modifie le presse-papiers de
    /// glisser (`changeCount`) après que le bouton a été enfoncé ; on compare à la valeur notée avant.
    private var dragBaseline = NSPasteboard(name: .drag).changeCount

    private var isFileDrag: Bool {
        let pb = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            dragBaseline = pb.changeCount
            return false
        }
        guard Settings.shared.enableFiles || Settings.shared.enableConverter, pb.changeCount != dragBaseline else { return false }
        return pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    private func hitRect(expanded: Bool) -> NSRect? {
        guard let screen else { return nil }
        let g = ui.geometry
        var size = expanded ? ui.pageSize : CGSize(width: g.notchWidth, height: g.notchHeight)
        if expanded, ui.effectivePage == .clipboard, ClipBrowse.shared.previewID != nil {
            size.height += ClipStyle.previewGap + ClipStyle.previewHeight
        }
        // Marges : tolérance au bord haut de l'écran, et hystérésis une fois ouvert.
        let pad: CGFloat = expanded ? 10 : 0
        size.width += 2 * pad
        size.height += pad + 4
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height + 4,
                      width: size.width, height: size.height)
    }

    /// Toute la forme visible de l'encoche fermée, ailes comprises : un fichier lâché dessus ne doit pas passer au travers.
    private var closedDropRect: NSRect? {
        guard let screen else { return nil }
        let g = ui.geometry, announcement = Announcer.shared.current, free = announcement == nil && ui.copyFlash == nil
        return ClosedNotch.make(g, announcement: announcement.map { AnnouncementView.size(for: $0, notchWidth: g.notchWidth, notchHeight: g.notchHeight) },
                                flash: ui.copyFlash != nil, preview: free && ui.agentPreview ? AgentPreview.size(AgentActivity.shared, g) : nil,
                                compact: free && NotchCompact.isWanted ? NotchCompact.current : nil).rect(in: screen.frame)
    }

    // MARK: Arrivée d'une capture

    /// La miniature vole vers l'encoche, qui s'ouvre sur l'étendoir un instant pour l'accrocher.
    private func celebrate(_ shot: Shot) {
        guard let screen, NotchPage.shelf.isEnabled else {
            tools.shelf.release(shot.url)
            return
        }
        // Animations réduites : rien ne traverse l'écran, l'étendoir s'ouvre directement sur la capture.
        guard !ThemeStore.shared.theme.motion.reduced else {
            peekShelf()
            tools.shelf.release(shot.url)
            return
        }
        let target = CGPoint(x: screen.frame.midX, y: screen.frame.maxY - ui.geometry.notchHeight / 2)
        // Sans vignette macOS (captures instantanées), l'animation garde son départ habituel, dans le coin.
        let from = NativeThumbWatcher.shared.recentFrame()
            ?? (ScreenCapturePrefs.showsThumbnail
                ? NativeThumbWatcher.expectedFrame(for: shot.image.size, on: screen) : nil)
        animator.fly(image: shot.image, screen: screen, target: target, from: from) { [weak self] in
            guard let self else { return }
            self.peekShelf()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.tools.shelf.release(shot.url) }
        }
    }

    /// Ouvre l'encoche sur un onglet (palette de commandes) ; elle reste ouverte quelques secondes,
    /// ou tant que la souris la survole.
    func open(page: NotchPage, for seconds: TimeInterval = 5) {
        cancelPending()
        peekUntil = Date().addingTimeInterval(seconds)
        setExpanded(true)
        ui.select(page)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.1) { [weak self] in
            MainActor.assumeIsolated { self?.mouseChanged() }
        }
    }

    /// Ouvre une page et lui donne le clavier : appelé depuis le menu, jamais au survol. Échap la referme.
    func openForKeyboard(page: NotchPage) {
        cancelPending()
        setExpanded(true)
        ui.select(page)
        held = true
        ui.keyboard = true
        panel.takesKeyboard = true
        panel.makeKey()
    }

    private func endKeyboard() {
        guard ui.keyboard else { return }
        ui.keyboard = false
        held = false
        panel.takesKeyboard = false
        // Une fenêtre ne rend le clavier à l'app précédente qu'en quittant l'écran, le temps d'un aller-retour.
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: Aperçu des agents

    /// Souris sur l'indicateur des agents, ou sur leur aperçu une fois ouvert. La caméra garde son rôle : ouvrir l'encoche.
    private func isOverAgents(_ m: NSPoint) -> Bool {
        guard !ui.expanded, !suspended, Announcer.shared.current == nil, ui.copyFlash == nil, NSEvent.pressedMouseButtons == 0 || ui.agentPreview,
              let screen, let compact = NotchCompact.current, compact.hasAgents else { return false }
        let g = ui.geometry
        let notch = NSRect(x: screen.frame.midX - g.notchWidth / 2, y: screen.frame.maxY - g.notchHeight, width: g.notchWidth, height: g.notchHeight)
        guard !NSRect(x: notch.minX, y: notch.minY, width: notch.width, height: notch.height + 4).contains(m) else { return false }
        if ui.agentPreview {
            let s = AgentPreview.size(AgentActivity.shared, g)
            return NSRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height, width: s.width, height: s.height + 4).contains(m)
        }
        return compact.agentZones(around: notch).contains { $0.contains(m) }
    }

    /// L'aperçu attend un instant : traverser l'indicateur pour aller à la barre des menus ne l'ouvre pas.
    private func setPreview(_ on: Bool, after delay: TimeInterval) {
        guard on != ui.agentPreview else {
            previewWork?.cancel()
            (previewWork, previewTarget) = (nil, nil)
            return
        }
        guard previewTarget != on else { return }
        previewWork?.cancel()
        previewTarget = on
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                (self.previewWork, self.previewTarget) = (nil, nil)
                // La situation a pu changer pendant l'attente : une annonce, une ouverture.
                self.ui.agentPreview = on && self.isOverAgents(NSEvent.mouseLocation)
            }
        }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func peekShelf() {
        ui.showTemporarily(.shelf)
        peekUntil = Date().addingTimeInterval(3.2)
        cancelPending()
        setExpanded(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) { [weak self] in
            MainActor.assumeIsolated { self?.mouseChanged() }
        }
    }

    /// Page affichée quand un fichier est glissé : le choix « étendoir / convertir » si les deux outils sont actifs.
    private var dragPage: NotchPage? {
        let s = Settings.shared
        if s.enableFiles { return .files }
        if s.enableConverter { return .convert }
        return nil
    }

    private var clearDragWork: DispatchWorkItem?
    private var dragPoll: Timer?

    private func startDragPolling() {
        guard dragPoll == nil, Settings.shared.enableFiles || Settings.shared.enableConverter else { return }
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    self.dragPoll?.invalidate(); self.dragPoll = nil
                }
                self.mouseChanged()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        dragPoll = t
    }

    private func trackFileDrag(_ active: Bool) {
        if active {
            clearDragWork?.cancel(); clearDragWork = nil
            if !ui.fileDragActive { ui.fileDragActive = true }
        } else if ui.fileDragActive, clearDragWork == nil, NSEvent.pressedMouseButtons & 1 == 0 {
            // Délai : laisse le temps au dépôt d'être traité avant de retirer les zones de dépôt.
            let w = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.ui.fileDragActive = false; self?.clearDragWork = nil }
            }
            clearDragWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
        }
    }

    private func mouseChanged() {
        if let f = QuickPaste.shared.frame {
            let m = NSEvent.mouseLocation
            MouseHub.shared.location = CGPoint(x: m.x - f.minX, y: f.maxY - m.y)
            return
        }
        guard Date() >= peekUntil else { return catchClicks() }
        let mouse = NSEvent.mouseLocation
        // Un fichier en main passe avant tout : l'indicateur, son aperçu et les annonces s'effacent devant le dépôt.
        let fileDrag = isFileDrag
        trackFileDrag(fileDrag)
        let overAgents = !fileDrag && isOverAgents(mouse)
        setPreview(overAgents, after: overAgents ? 0.15 : 0.2)
        if overAgents {
            // L'indicateur reçoit le clic, et lui seul.
            cancelPending()
            panel.ignoresMouseEvents = false
            return
        }
        // Annonce affichée sur l'encoche fermée : ses boutons doivent recevoir les clics, et elle reste
        // tant que la souris est dessus (hors de l'encoche elle-même, qui s'ouvre au survol comme d'habitude).
        // Pastille « Prête » d'une session Pomodoro : la survoler fait revenir la carte et ses boutons.
        if !fileDrag, !ui.expanded, Announcer.shared.current == nil, PomodoroTimer.shared.waiting, Settings.shared.enablePomodoro,
           let screen, let compact = NotchCompact.current {
            let g = ui.geometry
            let notch = CGRect(x: screen.frame.midX - g.notchWidth / 2, y: screen.frame.maxY - g.notchHeight, width: g.notchWidth, height: g.notchHeight)
            if compact.timerZones(around: notch).contains(where: { $0.contains(mouse) }) { PomodoroTimer.shared.reannounce() }
        }
        if !ui.expanded, let current = Announcer.shared.current, let screen {
            let g = ui.geometry
            let sz = AnnouncementView.size(for: current, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
            let w = sz.width, h = sz.height
            let area = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
            let notchArea = NSRect(x: screen.frame.midX - g.notchWidth / 2, y: screen.frame.maxY - g.notchHeight,
                                   width: g.notchWidth, height: g.notchHeight)
            let m = NSEvent.mouseLocation
            let over = !fileDrag && area.contains(m) && !notchArea.contains(m)
            if Announcer.shared.hovering != over { Announcer.shared.hovering = over }
            if over { panel.ignoresMouseEvents = false; return }
        } else if Announcer.shared.hovering {
            Announcer.shared.hovering = false
        }
        if ui.expanded {
            let m = NSEvent.mouseLocation
            MouseHub.shared.location = CGPoint(x: m.x - panel.frame.minX, y: panel.frame.maxY - m.y)
        }
        guard (canExpand || fileDrag) && !suspended else {
            if ui.expanded { schedule(open: false, delay: 0.24) } else { cancelPending() }
            return
        }
        guard let rect = fileDrag && !ui.expanded ? closedDropRect : hitRect(expanded: ui.expanded) else { return }
        var inside = rect.contains(mouse)
        if inside { held = false }
        if held { return catchClicks() }
        // Pendant un glisser (curseur, vignette), on reste ouvert.
        if !inside && ui.expanded && NSEvent.pressedMouseButtons != 0 { inside = true }
        catchClicks()
        // Un fichier qu'on traîne jusqu'à l'encoche ouvre le dépôt.
        if fileDrag, inside, ui.expanded, let p = dragPage, ui.effectivePage != p { ui.showTemporarily(p) }
        if inside == ui.expanded {
            cancelPending()
        } else {
            schedule(open: inside, delay: inside ? 0.06 : 0.24)
        }
    }

    /// La fenêtre ne capte la souris que sur l'encoche ouverte, jamais autour : ouverte toute seule ou au clavier, elle est
    /// plus grande que ce qu'on en voit, et avalerait les clics destinés à l'app du dessous.
    private func catchClicks() {
        let over = hitRect(expanded: true)?.contains(NSEvent.mouseLocation) == true || NSEvent.pressedMouseButtons != 0
        panel.ignoresMouseEvents = !(ui.expanded && over)
    }

    private func schedule(open: Bool, delay: TimeInterval) {
        if pendingTarget == open { return }
        cancelPending()
        pendingTarget = open
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.setExpanded(open) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func cancelPending() {
        pending?.cancel()
        pending = nil
        pendingTarget = nil
    }

    func setExpanded(_ value: Bool) {
        pending = nil
        pendingTarget = nil
        guard ui.expanded != value else { return }
        if !value { endKeyboard() }
        ui.agentPreview = false
        // Page des agents affichée ou refermée : ce qu'elle montrait est vu, l'encoche n'a plus à le signaler.
        if !value, ui.effectivePage == .agents { AgentActivity.shared.pageSeen() }
        if value, isFileDrag, let p = dragPage {
            ui.showTemporarily(p)
        } else if value, ui.restoreAfterClose == nil,
                  let fixed = NotchPage(rawValue: Settings.shared.openPage), fixed.isEnabled {
            // Page par défaut choisie dans les réglages.
            ui.page = fixed
        }
        ui.expanded = value
        if value { ui.copyFlash = nil; Announcer.shared.suspend() }
        if !value { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Announcer.shared.resume() } }
        if !value { ClipBrowse.shared.previewID = nil; HoverLabelHub.shared.hideAll() }
        if !value, let back = ui.restoreAfterClose {
            ui.restoreAfterClose = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.ui.expanded else { return }
                self.ui.page = back
            }
        }
        MouseHub.shared.location = CGPoint(x: -10_000, y: -10_000)
        catchClicks()
        if value && Settings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }
}
