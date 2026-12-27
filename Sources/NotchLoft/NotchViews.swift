import SwiftUI

@MainActor
final class NotchUIState: ObservableObject {
    @Published var expanded = false
    /// Un fichier est en train d'être glissé vers l'encoche : propose « Dépôt » ou « Convertir ».
    @Published var fileDragActive = false
    @Published var geometry = NotchGeometry(notchWidth: 185, notchHeight: 32, hasHardwareNotch: false)
    /// Copie qui vient d'arriver : l'encoche fermée s'élargit un instant pour l'annoncer.
    @Published var copyFlash: ClipItem?
    @Published var page: NotchPage = NotchPage(rawValue: UserDefaults.standard.string(forKey: "lastPage") ?? "") ?? .clipboard {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: "lastPage") }
    }

    /// Page à remettre à la fermeture quand l'encoche s'est ouverte toute seule (nouvelle capture, fichier glissé).
    var restoreAfterClose: NotchPage?

    /// Choix de l'utilisateur (onglet) : devient la page mémorisée.
    func select(_ p: NotchPage) {
        restoreAfterClose = nil
        page = p
    }

    /// Ouverture automatique : n'écrase pas la page que l'utilisateur avait choisie.
    func showTemporarily(_ p: NotchPage) {
        if restoreAfterClose == nil { restoreAfterClose = page }
        page = p
    }

    /// Page réellement affichée (la première disponible si l'outil choisi a été désactivé).
    var effectivePage: NotchPage { page.isEnabled ? page : (NotchPage.enabled.first ?? .clipboard) }
    /// Taille de la page affichée : jamais plus étroite que l'encoche physique et la place des onglets à côté d'elle,
    /// quelle que soit la taille de l'encoche (modèle de Mac, mode d'affichage).
    /// Largeur réellement visible (fond noir) : les marges du contenu se mesurent depuis ce bord.
    var contentWidth: CGFloat { pageSize.width - 2 * NotchShape.openFlare }

    var pageSize: CGSize {
        let base = effectivePage.size
        let wing = CGFloat(NotchPage.enabled.count) * 22 + ToolStyle.inset + Space.s + NotchShape.openFlare
        return CGSize(width: max(base.width, ceil(geometry.notchWidth + 2 * wing)),
                      height: base.height + max(0, geometry.notchHeight - 32))
    }
}

private enum Anim {
    static let shape = Animation.spring(response: 0.36, dampingFraction: 0.84)
    /// Retour à l'encoche fermée : amorti sans dépassement.
    static let close = Animation.spring(response: 0.34, dampingFraction: 1)
}

/// Racine de la fenêtre de l'encoche.
struct NotchRootView: View {
    let ui: NotchUIState
    let tools: ToolsHub
    var body: some View { ThemeRoot { NotchContent(ui: ui, tools: tools) } }
}

private struct NotchContent: View {
    /// Aide aux tests : NOTCHLOFT_DROP_TEST=1 affiche le choix « Accrocher / Convertir » sans glisser de fichier.
    static let dropTest = ProcessInfo.processInfo.environment["NOTCHLOFT_DROP_TEST"] == "1"
    @ObservedObject var ui: NotchUIState
    let tools: ToolsHub
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var announcer = Announcer.shared
    @ObservedObject private var pomodoro = PomodoroTimer.shared
    @ObservedObject private var menuBar = MenuBarRoom.shared
    /// La taille de la page du convertisseur dépend de son état (vide ou fichier chargé).
    @ObservedObject private var converter = ToolsHub.shared.converter
    @Environment(\.theme) private var theme

    var body: some View {
        let g = ui.geometry
        let open = ui.expanded
        let accent = theme.accent
        let motion = theme.motion
        let choosingDrop = (ui.fileDragActive || Self.dropTest) && settings.enableFiles && settings.enableConverter
        let announcement = !open ? announcer.current : nil
        let lit = open || announcement.map { !$0.isProblem } ?? false
        let flash = !open && announcement == nil ? ui.copyFlash : nil
        // Pomodoro en cours : l'encoche fermée garde le temps restant visible.
        let timerWanted = !open && announcement == nil && flash == nil && (pomodoro.active || pomodoro.waiting)
            && settings.enablePomodoro
        // Trop d'icônes dans la barre des menus pour l'afficher sans en cacher : l'encoche reste comme au repos.
        // (menuBar est observé : la vue se recalcule quand la place change.)
        let timerWings = timerWanted && menuBar.right >= 0 ? PomodoroCompact.wings(waiting: pomodoro.waiting) : nil
        let timerCompact = timerWings != nil
        // Ailes inégales (minuteur d'un seul côté) : la forme se décale vers ce côté.
        let shift = timerCompact ? PomodoroCompact.shift(timerWings) : 0
        let size: CGSize = open ? ui.pageSize
            : announcement != nil
                ? AnnouncementView.size(for: announcement!, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                : timerCompact
                    ? PomodoroCompact.size(timerWings!, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                    : CGSize(width: g.notchWidth + (flash == nil ? 0 : 2 * CopyFlash.wing), height: g.notchHeight)
        let shape = NotchShape(topRadius: open ? 14 : (announcement != nil ? 10 : 6),
                               bottomRadius: open ? 24 : (announcement != nil ? 22 : 10))

        ZStack(alignment: .top) {
            Color.clear
            ZStack(alignment: .top) {
                // Un problème s'affiche sur le noir seul, sans reflet.
                Palette.notch
                NotchBackdrop(open: lit, start: announcement == nil ? 0.22 : g.notchHeight / size.height)
                    .frame(height: announcement == nil ? nil : size.height)

                ZStack(alignment: .top) {
                    if choosingDrop {
                        DropChooser(tray: tools.tray, converter: tools.converter, ui: ui, accent: accent).transition(.opacity)
                    } else {
                        switch ui.effectivePage {
                        case .clipboard:
                            ClipboardPage(store: tools.clipboard, ui: ui, accent: accent).transition(.notchPage(motion))
                        case .files:
                            FilesPage(tray: tools.tray, ui: ui, accent: accent).transition(.notchPage(motion))
                        case .convert:
                            ConverterPage(model: tools.converter, ui: ui, accent: accent).transition(.notchPage(motion))
                        case .system:
                            SystemPage(monitor: tools.system, ui: ui, accent: accent).transition(.notchPage(motion))
                        case .shelf:
                            ShelfPage(shelf: tools.shelf, ui: ui, accent: accent).transition(.notchPage(motion))
                        case .pomodoro:
                            PomodoroPage(ui: ui).transition(.notchPage(motion))
                        }
                    }
                    if !choosingDrop {
                        NotchTabs(pages: NotchPage.enabled, current: ui.effectivePage,
                                  available: PageHeader<EmptyView, EmptyView, EmptyView>.wing(width: ui.contentWidth, notch: g.notchWidth)) { ui.select($0) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, ToolStyle.inset)
                            .frame(height: ToolStyle.wingHeight(g))
                            .padding(.top, ToolStyle.wingTop)
                            .notchAppear(0)
                    }
                }
                .frame(width: ui.contentWidth, height: ui.pageSize.height, alignment: .top)
                .frame(width: ui.pageSize.width, alignment: .top)
                .animation(motion.pageIn, value: ui.effectivePage)
                .environment(\.notchOpen, open)
                .opacity(open ? 1 : 0)
                .animation(open ? motion.contentIn : motion.contentOut, value: open)
                .allowsHitTesting(open)
                .accessibilityHidden(!open)

                // Encoche fermée : une annonce, le minuteur ou l'aperçu d'une copie, jamais deux à la fois.
                if let announcement {
                    AnnouncementHost {
                        if let card = announcement.pomodoro {
                            PomodoroAnnouncementView(card: card, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                        } else {
                            AnnouncementView(item: announcement, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                        }
                    }
                    .id(announcement.id)
                    .transition(motion.noticeSwap)
                    // Sans cela, la vue qui sort passe sous le fond noir et disparaît d'un coup.
                    .zIndex(1)
                }
                if timerCompact {
                    PomodoroCompact(notchWidth: g.notchWidth, height: g.notchHeight, wings: timerWings!)
                        // Changement de côté : l'ancien s'efface avant que l'autre n'apparaisse.
                        .id(timerWings!.left == 0 ? 1 : timerWings!.right == 0 ? 2 : 0)
                        .transition(motion.noticeSwap)
                        .zIndex(1)
                }
                if let flash {
                    CopyFlash(item: flash, store: tools.clipboard, notchWidth: g.notchWidth, height: g.notchHeight)
                        .transition(.opacity)
                        .id(flash.id)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .overlay(NotchRim(shape: shape, open: lit))
            .offset(x: shift)
            // Sur un Mac sans encoche, la forme simulée n'apparaît qu'une fois ouverte.
            .opacity(open || flash != nil || announcement != nil || timerCompact || g.hasHardwareNotch ? 1 : 0)
            // L'ouverture et la fermeture gardent toujours leur propre animation, même quand le minuteur
            // s'affiche au même moment. En se refermant, la forme ne rebondit pas : un rebond la rendrait un
            // instant moins haute que l'encoche physique, qui dépasserait alors en dessous.
            .animation(motion.unlessReduced(open ? Anim.shape : Anim.close), value: open)
            .animation(motion.resize, value: timerCompact)
            .animation(motion.resize, value: timerWings)
            .onChange(of: timerWanted, initial: true) { _, on in menuBar.setActive(on) }
            .animation(announcement == nil ? motion.noticeOut : motion.noticeIn, value: announcement?.id)
            .animation(.spring(response: 0.42, dampingFraction: 0.72), value: flash?.id)
            .animation(motion.resize, value: ui.effectivePage)
            .animation(motion.resize, value: settings.clipCardSize)
            .animation(motion.resize, value: converter.phase == .idle)
            .animation(.easeOut(duration: 0.25), value: g)

            // Aperçu d'un clip : second bloc noir sous l'encoche.
            if open, ui.effectivePage == .clipboard, let pid = browse.previewID, let it = tools.clipboard.item(pid) {
                ClipPreviewBox(item: it, store: tools.clipboard, accent: accent) { browse.previewID = nil }
                    .frame(width: ui.contentWidth, height: ClipStyle.previewHeight)
                    .modifier(PreviewBlock())
                    .offset(y: ui.pageSize.height + ClipStyle.previewGap)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: browse.previewID)
        .overlay { HoverLabelOverlay(windowWidth: NotchGeometry.panelSize.width) }
        .frame(width: NotchGeometry.panelSize.width, height: NotchGeometry.panelSize.height, alignment: .top)
        // Au survol, l'encoche ne prend jamais le clavier : pas d'anneau de focus trompeur sur le premier onglet.
        .focusEffectDisabled()
        // Changer de langue reconstruit l'interface avec les nouveaux textes.
        .id(settings.language.rawValue)
    }
}

/// Contenu de l'annonce d'une copie : aperçu du clip (couleur, miniature, icône) et coche qui rebondit.
struct CopyFlash: View {
    static let wing: CGFloat = 40
    let item: ClipItem
    let store: ClipboardStore
    let notchWidth: CGFloat
    let height: CGFloat
    @State private var shown = false

    var body: some View {
        HStack(spacing: 0) {
            preview
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .frame(width: Self.wing)
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
            Spacer(minLength: notchWidth)
            Image(systemName: "checkmark")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.white))
                .frame(width: Self.wing)
                .scaleEffect(shown ? 1 : 0.3)
                .opacity(shown ? 1 : 0)
        }
        .frame(width: notchWidth + 2 * Self.wing, height: height)
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.55).delay(0.12)) { shown = true }
        }
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .color:
            Circle().fill(item.color ?? .gray).overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
        case .image:
            if let img = store.thumbnail(item) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else { symbol("photo") }
        case .file:
            if let u = item.fileURLs.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable()
            } else { symbol("doc") }
        default:
            if let icon = ClipFormat.appIcon(item.appBundle), item.kind != .link {
                Image(nsImage: icon).resizable()
            } else {
                symbol(item.isMasked ? "lock.fill" : item.kind.symbol)
            }
        }
    }

    private func symbol(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .frame(width: 20, height: 20).background(Color.white.opacity(0.15))
    }
}

final class HoverBox: ObservableObject {
    @Published var on = false
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: configuration.isPressed)
    }
}
