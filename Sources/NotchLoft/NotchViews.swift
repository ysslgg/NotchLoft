import SwiftUI

@MainActor
final class NotchUIState: ObservableObject {
    @Published var expanded = false
    /// Un fichier est en train d'être glissé vers l'encoche : propose « Dépôt » ou « Convertir ».
    @Published var fileDragActive = false
    @Published var geometry = NotchGeometry(notchWidth: 185, notchHeight: 32, hasHardwareNotch: false)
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
    /// Taille de la page affichée : jamais plus étroite que l'encoche physique + la place des onglets
    /// de chaque côté, quelle que soit la taille de l'encoche (modèle de Mac, mode d'affichage).
    var pageSize: CGSize {
        let base = effectivePage.size
        let tabsPerWing = (NotchPage.enabled.count + 1) / 2
        let wing = CGFloat(tabsPerWing) * 22 + 34
        return CGSize(width: max(base.width, ceil(geometry.notchWidth + 2 * wing)), height: base.height)
    }
}

private enum Anim {
    static let shape = Animation.spring(response: 0.36, dampingFraction: 0.84)
    // Contenu étendu : léger délai à l'ouverture, disparaît vite à la fermeture.
    static let expandedIn = Animation.easeOut(duration: 0.2).delay(0.1)
    static let expandedOut = Animation.easeOut(duration: 0.08)
}

struct NotchRootView: View {
    @ObservedObject var ui: NotchUIState
    let tools: ToolsHub
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var browse = ClipBrowse.shared

    var body: some View {
        let g = ui.geometry
        let open = ui.expanded
        let accent = settings.accentColor
        let size: CGSize = open ? ui.pageSize : CGSize(width: g.notchWidth, height: g.notchHeight)
        let shape = NotchShape(topRadius: open ? 14 : 6, bottomRadius: open ? 24 : 10)

        ZStack(alignment: .top) {
            Color.clear
            ZStack(alignment: .top) {
                Color.black
                LinearGradient(stops: [.init(color: accent.opacity(0), location: 0),
                                       .init(color: accent.opacity(0), location: 0.3),
                                       .init(color: accent.opacity(0.3), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    // Presse-papiers : noir pur, comme les cartes l'attendent.
                    .opacity(open && ui.effectivePage != .clipboard ? 1 : 0)

                ZStack(alignment: .top) {
                    if ui.fileDragActive && settings.enableFiles && settings.enableConverter {
                        DropChooser(tray: tools.tray, converter: tools.converter, ui: ui, accent: accent).transition(.opacity)
                    } else {
                        switch ui.effectivePage {
                        case .clipboard:
                            ClipboardPage(store: tools.clipboard, ui: ui, accent: accent).transition(.opacity)
                        case .files:
                            FilesPage(tray: tools.tray, ui: ui, accent: accent).transition(.opacity)
                        case .convert:
                            ConverterPage(model: tools.converter, ui: ui, accent: accent).transition(.opacity)
                        case .system:
                            SystemPage(monitor: tools.system, ui: ui, accent: accent).transition(.opacity)
                        case .shelf:
                            ShelfPage(shelf: tools.shelf, ui: ui, accent: accent).transition(.opacity)
                        }
                    }
                }
                .frame(width: ui.pageSize.width, height: ui.pageSize.height, alignment: .top)
                .animation(.easeOut(duration: 0.18), value: ui.effectivePage)
                .opacity(open ? 1 : 0)
                .animation(open ? Anim.expandedIn : Anim.expandedOut, value: open)
                .allowsHitTesting(open)

                // Le presse-papiers a ses propres boutons d'outils (dans la rangée des filtres).
                PageTabs(ui: ui, accent: accent)
                    .frame(width: ui.pageSize.width)
                    .opacity(open && (ui.effectivePage != .clipboard || ui.fileDragActive) ? 1 : 0)
                    .animation(open ? Anim.expandedIn : Anim.expandedOut, value: open)
                    .allowsHitTesting(open && (ui.effectivePage != .clipboard || ui.fileDragActive))
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)
            // Sur un Mac sans encoche, la forme simulée n'apparaît qu'une fois ouverte.
            .opacity(open || g.hasHardwareNotch ? 1 : 0)
            .animation(Anim.shape, value: open)
            .animation(Anim.shape, value: ui.effectivePage)
            .animation(Anim.shape, value: settings.clipCardSize)
            .animation(.easeOut(duration: 0.25), value: g)

            // Aperçu d'un clip : second bloc noir sous l'encoche.
            if open, ui.effectivePage == .clipboard, let pid = browse.previewID, let it = tools.clipboard.item(pid) {
                ClipPreviewBox(item: it, store: tools.clipboard, accent: accent) { browse.previewID = nil }
                    .frame(width: ui.pageSize.width - 28, height: ClipStyle.previewHeight)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .offset(y: ui.pageSize.height + ClipStyle.previewGap)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: browse.previewID)
        .frame(width: NotchGeometry.panelSize.width, height: NotchGeometry.panelSize.height, alignment: .top)
        // Changer de langue reconstruit l'interface avec les nouveaux textes.
        .id(settings.language.rawValue)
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
