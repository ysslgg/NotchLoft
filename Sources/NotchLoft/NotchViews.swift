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
        willSet { if newValue != page { PageSwitch.last = Date() } }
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
    /// Taille de la page affichée : jamais plus étroite que l'encoche physique + la place des onglets
    /// de chaque côté, quelle que soit la taille de l'encoche (modèle de Mac, mode d'affichage).
    /// Largeur réellement visible (fond noir) : les marges du contenu se mesurent depuis ce bord.
    var contentWidth: CGFloat { pageSize.width - 2 * NotchShape.openFlare }

    var pageSize: CGSize {
        let base = effectivePage.size
        let tabsPerWing = (NotchPage.enabled.count + 1) / 2
        let wing = CGFloat(tabsPerWing) * 22 + 34
        return CGSize(width: max(base.width, ceil(geometry.notchWidth + 2 * wing)), height: base.height)
    }
}

private enum Anim {
    static let shape = Animation.spring(response: 0.36, dampingFraction: 0.84)
    /// Retour à l'encoche fermée : amorti sans dépassement.
    static let close = Animation.spring(response: 0.34, dampingFraction: 1)
    // Contenu étendu : léger délai à l'ouverture, disparaît vite à la fermeture.
    static let expandedIn = Animation.easeOut(duration: 0.2).delay(0.1)
    static let expandedOut = Animation.easeOut(duration: 0.08)
}

struct NotchRootView: View {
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

    var body: some View {
        let g = ui.geometry
        let open = ui.expanded
        let accent = settings.accentColor
        let announcement = !open ? announcer.current : nil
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
                Color.black

                ZStack(alignment: .top) {
                    if (ui.fileDragActive || Self.dropTest) && settings.enableFiles && settings.enableConverter {
                        DropChooser(tray: tools.tray, converter: tools.converter, ui: ui, accent: accent).transition(.opacity)
                    } else {
                        switch ui.effectivePage {
                        case .clipboard:
                            ClipboardPage(store: tools.clipboard, ui: ui, accent: accent).transition(.notchPage)
                        case .files:
                            FilesPage(tray: tools.tray, ui: ui, accent: accent).transition(.notchPage)
                        case .convert:
                            ConverterPage(model: tools.converter, ui: ui, accent: accent).transition(.notchPage)
                        case .system:
                            SystemPage(monitor: tools.system, ui: ui, accent: accent).transition(.notchPage)
                        case .shelf:
                            ShelfPage(shelf: tools.shelf, ui: ui, accent: accent).transition(.notchPage)
                        case .pomodoro:
                            PomodoroPage(ui: ui).transition(.notchPage)
                        }
                    }
                }
                .frame(width: ui.contentWidth, height: ui.pageSize.height, alignment: .top)
                .frame(width: ui.pageSize.width, alignment: .top)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: ui.effectivePage)
                .environment(\.notchOpen, open)
                .opacity(open ? 1 : 0)
                .animation(open ? Anim.expandedIn : Anim.expandedOut, value: open)
                .allowsHitTesting(open)

                // Annonce d'une copie, sur l'encoche fermée : aperçu à gauche, coche à droite.
                if let announcement {
                    Group {
                        if let card = announcement.pomodoro {
                            PomodoroAnnouncementView(card: card, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                        } else {
                            AnnouncementView(item: announcement, notchWidth: g.notchWidth, notchHeight: g.notchHeight)
                        }
                    }
                    .transition(.opacity)
                    .id(announcement.id)
                }
                if timerCompact {
                    PomodoroCompact(notchWidth: g.notchWidth, height: g.notchHeight, wings: timerWings!)
                        .transition(.opacity)
                }
                if let flash {
                    CopyFlash(item: flash, store: tools.clipboard, notchWidth: g.notchWidth, height: g.notchHeight)
                        .transition(.opacity)
                        .id(flash.id)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            .offset(x: shift)
            // Sur un Mac sans encoche, la forme simulée n'apparaît qu'une fois ouverte.
            .opacity(open || flash != nil || announcement != nil || timerCompact || g.hasHardwareNotch ? 1 : 0)
            // L'ouverture et la fermeture gardent toujours leur propre animation, même quand le minuteur
            // s'affiche au même moment. En se refermant, la forme ne rebondit pas : un rebond la rendrait un
            // instant moins haute que l'encoche physique, qui dépasserait alors en dessous.
            .animation(open ? Anim.shape : Anim.close, value: open)
            .animation(.spring(response: 0.45, dampingFraction: 0.9), value: timerCompact)
            .animation(.spring(response: 0.45, dampingFraction: 0.9), value: pomodoro.waiting)
            .animation(.spring(response: 0.45, dampingFraction: 0.9), value: timerWings)
            .onChange(of: timerWanted, initial: true) { _, on in menuBar.setActive(on) }
            .animation(announcement == nil ? Anim.close : .spring(response: 0.42, dampingFraction: 0.74),
                       value: announcement?.id)
            .animation(.spring(response: 0.42, dampingFraction: 0.72), value: flash?.id)
            .animation(Anim.shape, value: ui.effectivePage)
            .animation(Anim.shape, value: settings.clipCardSize)
            .animation(Anim.shape, value: converter.phase == .idle)
            .animation(.easeOut(duration: 0.25), value: g)

            // Aperçu d'un clip : second bloc noir sous l'encoche.
            if open, ui.effectivePage == .clipboard, let pid = browse.previewID, let it = tools.clipboard.item(pid) {
                ClipPreviewBox(item: it, store: tools.clipboard, accent: accent) { browse.previewID = nil }
                    .frame(width: ui.contentWidth, height: ClipStyle.previewHeight)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .offset(y: ui.pageSize.height + ClipStyle.previewGap)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: browse.previewID)
        .overlay { HoverLabelOverlay(windowWidth: NotchGeometry.panelSize.width) }
        .frame(width: NotchGeometry.panelSize.width, height: NotchGeometry.panelSize.height, alignment: .top)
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
                symbol(item.sensitive ? "lock.fill" : item.kind.symbol)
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
