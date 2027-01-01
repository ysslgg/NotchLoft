import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Pages des outils (étendoir, dépôt, convertisseur, système) au même style que le presse-papiers :
// onglets et actions de part et d'autre de la caméra, titre dessous, puis des cartes ou des panneaux arrondis.

enum ToolStyle {
    /// Rangée des onglets et des actions, à hauteur de la caméra.
    static func wingHeight(_ g: NotchGeometry) -> CGFloat { max(g.notchHeight, 30) }
    static let wingTop: CGFloat = 4
    /// Rangée du dessous : recherche ou titre, sur toute la largeur.
    static let rowHeight: CGFloat = 34
    static let rowGap: CGFloat = 10
    /// En-tête d'une page, pour une caméra de 32 points (la page grandit d'autant si elle est plus haute).
    static let chromeHeight: CGFloat = wingTop + 32 + rowGap + rowHeight
    /// Page faite d'une rangée de cartes.
    static func cardPageHeight(_ card: CGFloat) -> CGFloat { chromeHeight + 8 + card + 8 + 38 }
    /// Marge du contenu par rapport aux bords de l'encoche.
    static let inset: CGFloat = 24
    /// Marge sous une zone qui occupe toute la page.
    static let bottom: CGFloat = 18
}

/// En-tête de toutes les pages : onglets à gauche de la caméra, actions à droite, puis une rangée pleine largeur.
struct PageHeader<Leading: View, Actions: View, Row: View>: View {
    let geometry: NotchGeometry
    let width: CGFloat
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var row: () -> Row

    /// Place à côté de la caméra, marge et respiration déduites.
    static func wing(width: CGFloat, notch: CGFloat) -> CGFloat { max(120, (width - notch) / 2 - ToolStyle.inset - Space.s) }

    var body: some View {
        let wing = Self.wing(width: width, notch: geometry.notchWidth)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading().frame(width: wing, alignment: .leading)
                Spacer(minLength: 0)
                // Les boutons n'ont pas de fond : ce sont leurs symboles qui s'alignent sur la marge.
                HStack(spacing: Space.xs) { actions() }.frame(width: wing, alignment: .trailing).offset(x: 6)
            }
            .frame(height: ToolStyle.wingHeight(geometry))
            .padding(.top, ToolStyle.wingTop)
            .notchAppear(0)
            row()
                .frame(maxWidth: .infinity)
                .frame(height: ToolStyle.rowHeight)
                .padding(.top, ToolStyle.rowGap)
                .notchAppear(1)
        }
        .padding(.horizontal, ToolStyle.inset)
    }
}

/// En-tête d'un outil : son titre et une précision occupent la place de la recherche.
struct ToolChrome<Actions: View, Extra: View>: View {
    @ObservedObject var ui: NotchUIState
    let page: NotchPage
    var subtitle: String?
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var extra: () -> Extra
    @Environment(\.theme) private var theme

    var body: some View {
        PageHeader(geometry: ui.geometry, width: ui.contentWidth) { EmptyView() } actions: { actions() } row: {
            HStack(spacing: 10) {
                // Aligné à part : le titre garde sa hauteur quelles que soient les commandes à sa droite.
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(page.title).font(.nlSection).foregroundStyle(theme.text)
                    if let subtitle { Text(subtitle).font(.nlBody).foregroundStyle(theme.textSecondary) }
                }
                Spacer(minLength: 0)
                extra()
            }
            .lineLimit(1)
        }
    }
}

extension ToolChrome where Extra == EmptyView {
    init(ui: NotchUIState, page: NotchPage, subtitle: String? = nil, @ViewBuilder actions: @escaping () -> Actions) {
        self.init(ui: ui, page: page, subtitle: subtitle, actions: actions, extra: { EmptyView() })
    }
}

/// Carte d'une image ou d'un fichier : le visuel, puis une ligne de légende. Même dessin que les cartes du presse-papiers.
struct MediaCard<Visual: View, Marks: View, Actions: View>: View {
    let size: CGSize
    let caption: String
    /// Lu par VoiceOver à la place de la légende.
    let spoken: String
    let open: () -> Void
    let onHover: (Bool) -> Void
    @ViewBuilder let visual: (CGSize) -> Visual
    @ViewBuilder let marks: () -> Marks
    @ViewBuilder let actions: () -> Actions
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        let area = CGSize(width: size.width, height: size.height - ClipCard.legend)
        VStack(spacing: 0) {
            visual(area).frame(width: area.width, height: area.height).clipped()
            HStack(spacing: 5) {
                Text(caption).foregroundStyle(theme.text).truncationMode(.middle)
                Spacer(minLength: 0)
                marks().foregroundStyle(theme.textSecondary)
            }
            .font(.nlBody).lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: ClipCard.legend)
        }
        .frame(width: size.width, height: size.height)
        .background(CardSurface(hover: hover.on))
        .overlay(alignment: .topTrailing) {
            if hover.on { HStack(spacing: 4) { actions() }.padding(6).transition(.opacity) }
        }
        .clipShape(shape)
        .overlay(CardEdge())
        .animation(theme.motion.hover, value: hover.on)
        .contentShape(shape)
        .hoverAlways { hover.on = $0; onHover($0) }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }
}

/// Bouton rond sombre posé sur une carte (œil, corbeille…) : lisible sur n'importe quelle image.
struct CardCircle: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(theme.text)
                .frame(width: 24, height: 24)
                .background(Circle().fill(hover.on ? Palette.hover : .black.opacity(0.66)))
                .contentShape(Circle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { hover.on = $0 }
        .hoverLabel(help)
        .animation(theme.motion.hover, value: hover.on)
        .accessibilityLabel(help)
    }
}

/// Rangée de cartes défilante, avec fondu sur les bords. Centrée tant qu'elle tient dans la largeur.
struct CardRow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { g in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) { content() }
                    .padding(.horizontal, ToolStyle.inset)
                    .padding(.vertical, 4)
                    .frame(minWidth: g.size.width, alignment: .center)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                     .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }
}

/// Précision sur la carte survolée. À part de la page : seul le pied de page se redessine au survol.
@MainActor
final class HoverNote: ObservableObject {
    @Published private(set) var text: String?
    private var owner: AnyHashable?

    func set(_ on: Bool, owner id: AnyHashable, _ make: () -> String) {
        if on {
            owner = id
            text = make()
        } else if owner == id {
            owner = nil
            text = nil
        }
    }
}

/// Ce qu'on peut faire de ces cartes, remplacé par le détail de la carte survolée.
private struct NoteFooter: View {
    @ObservedObject var note: HoverNote
    let hint: String
    /// Un fichier est prêt à être lâché ici : passe avant le reste.
    var urgent: String?
    @Environment(\.theme) private var theme

    var body: some View {
        PageFooter {
            Text(urgent ?? note.text ?? hint)
                .foregroundStyle(urgent == nil ? theme.textSecondary : theme.accent)
                .truncationMode(.middle)
        }
    }
}

/// Retour sous les doigts quand un dépôt est accepté, si l'utilisateur l'a gardé.
@MainActor func dropAccepted() {
    if Settings.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default) }
}

// MARK: - Étendoir à captures d'écran

struct ShelfPage: View {
    @ObservedObject var shelf: ScreenshotShelf
    @ObservedObject var ui: NotchUIState
    let accent: Color
    @ObservedObject private var settings = Settings.shared
    @State private var note = HoverNote()
    @Environment(\.theme) private var theme

    var body: some View {
        let card = settings.clipCardSize.card
        let shots = shelf.shots
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .shelf,
                       subtitle: shots.isEmpty ? nil : (shots.count == 1 ? tr("1 capture") : tr("%d captures", shots.count))) {
                RoundButton(symbol: "camera.viewfinder", help: tr("Take a screenshot")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
                }
                RoundButton(symbol: "folder", help: tr("Open the screenshots folder")) {
                    NSWorkspace.shared.open(ScreenshotShelf.directory())
                }
            }
            if shots.isEmpty {
                empty.padding(.bottom, ToolStyle.bottom).notchAppear(2)
            } else {
                CardRow {
                    ForEach(Array(shots.enumerated()), id: \.element.id) { i, shot in
                        if i > 0, !Calendar.current.isDate(shot.date, inSameDayAs: shots[i - 1].date) {
                            Rectangle().fill(theme.line).frame(width: 1, height: card.height - 32).accessibilityHidden(true)
                        }
                        ShotCard(shot: shot, shelf: shelf, note: note, size: card)
                            .geometryGroup()
                            .transition(.clip(theme.motion))
                            .notchAppear(2 + i)
                    }
                }
                .animation(theme.motion.reflow, value: shots.map(\.url))
                .frame(height: card.height + 8)
                .padding(.top, 8)
                NoteFooter(note: note, hint: tr("Click: open · Drag: drop elsewhere")).notchAppear(3)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if shelf.accessDenied {
            EmptyNote(symbol: "lock", title: tr("The screenshots folder is locked"),
                      detail: tr("System Settings → Privacy & Security → Files & Folders"),
                      actionTitle: tr("Try again")) { shelf.retryAccess() }
        } else {
            EmptyNote(symbol: "photo.on.rectangle.angled", title: tr("No screenshots yet"),
                      detail: tr("Your latest screenshots show up here."))
        }
    }
}

private struct ShotCard: View {
    let shot: Shot
    @ObservedObject var shelf: ScreenshotShelf
    let note: HoverNote
    let size: CGSize

    private static func clock(_ t: Double) -> String {
        let s = Int(t.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        MediaCard(size: size, caption: ClipFormat.relative(shot.date),
                  spoken: (shot.isVideo ? tr("Screen recording") : tr("Screenshot")) + ", " + ClipFormat.relative(shot.date),
                  open: { NSWorkspace.shared.open(shot.url) },
                  onHover: { on in
                      note.set(on, owner: shot.url) { shot.url.lastPathComponent + " · " + ClipStyle.dayLabel(shot.date) }
                  }) { _ in
            Image(nsImage: shot.image).resizable().aspectRatio(contentMode: .fill)
        } marks: {
            if shot.isVideo {
                HStack(spacing: 3) {
                    Image(systemName: "play.fill").font(.system(size: 8))
                    Text(Self.clock(shot.duration)).font(.nlMeta.monospacedDigit())
                }
            }
        } actions: {
            CardCircle(symbol: "doc.on.doc", help: tr("Copy image")) { copy() }
            CardCircle(symbol: "trash", help: tr("Move to Trash")) { shelf.trash(shot) }
        }
        .accessibilityAction(named: tr("Copy image")) { copy() }
        .accessibilityAction(named: tr("Move to Trash")) { shelf.trash(shot) }
        .onDrag { NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
        .contextMenu {
            Button(tr("Copy image")) { copy() }
            Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([shot.url]) }
            Button(tr("Move to Trash")) { shelf.trash(shot) }
            Button(tr("Remove from shelf only")) { shelf.dismiss(shot) }
        }
        .help(tr("Click: open · Drag: drop elsewhere"))
    }

    private func copy() {
        // Une vidéo se copie comme un fichier : elle n'a pas d'image à donner.
        if shot.isVideo {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([shot.url as NSURL])
        } else if let img = NSImage(contentsOf: shot.url) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([img])
            shelf.ignoreCurrentPasteboard()
        }
    }
}

// MARK: - Dépôt de fichiers

struct FilesPage: View {
    @ObservedObject var tray: FileTray
    @ObservedObject var ui: NotchUIState
    let accent: Color
    @StateObject private var target = HoverBox()
    @ObservedObject private var settings = Settings.shared
    @State private var note = HoverNote()
    @Environment(\.theme) private var theme

    var body: some View {
        let card = settings.clipCardSize.card
        let n = tray.items.count
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .files, subtitle: n == 0 ? nil : (n == 1 ? tr("1 item") : tr("%d items", n)), actions: {
                RoundButton(symbol: "plus", help: tr("Choose files…")) { browse() }
                if n > 0 {
                    RoundButton(symbol: "xmark", help: tr("Remove all")) { tray.clear() }
                }
            }, extra: {
                if n > 1 { DragAllHandle(urls: tray.items.map(\.url)) }
            })
            if n == 0 {
                DropZone(symbol: "tray.and.arrow.down", title: tr("Drop files here, or click to choose"),
                         detail: tr("They stay hanging until you take them back."), targeted: target.on) { browse() }
                    .padding(.horizontal, ToolStyle.inset).padding(.top, Space.m).padding(.bottom, ToolStyle.bottom)
                    .notchAppear(2)
            } else {
                CardRow {
                    ForEach(Array(tray.items.enumerated()), id: \.element.id) { i, item in
                        TrayCard(item: item, tray: tray, note: note, size: card)
                            .geometryGroup()
                            .transition(.clip(theme.motion))
                            .notchAppear(2 + i)
                    }
                    DropZone(symbol: "plus", title: tr("Add"), targeted: target.on) { browse() }
                        .frame(width: card.width, height: card.height)
                        .notchAppear(2 + n)
                }
                .animation(theme.motion.reflow, value: tray.items.map(\.id))
                .frame(height: card.height + 8)
                .padding(.top, 8)
                NoteFooter(note: note, hint: tr("Removing a file from the tray keeps the original."),
                           urgent: target.on ? tr("Release to add to the tray") : nil).notchAppear(3)
                Spacer(minLength: 0)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { target.on }, set: { target.on = $0 })) { providers in
            loadFileURLs(from: providers) { tray.add($0) }
            dropAccepted()
            return true
        }
        .onAppear { if ui.expanded { tray.startWatching() } }
        .onChange(of: ui.expanded) { _, open in open ? tray.startWatching() : tray.stopWatching() }
        .onDisappear { tray.stopWatching() }
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        if let urls = WindowActivation.runOpenPanel(panel) { tray.add(urls) }
    }
}

private struct TrayCard: View {
    let item: TrayItem
    @ObservedObject var tray: FileTray
    let note: HoverNote
    let size: CGSize

    /// Nom, taille et dossier d'origine. Lu sur le disque : seulement quand la carte est survolée.
    private var detail: String {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: item.path, isDirectory: &isDir)
        let bytes = (try? item.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let folder = (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return [item.name, isDir.boolValue ? tr("Folder") : ClipFormat.bytes(bytes), folder].joined(separator: " · ")
    }

    var body: some View {
        MediaCard(size: size, caption: item.name, spoken: item.name, open: { NSWorkspace.shared.open(item.url) },
                  onHover: { on in note.set(on, owner: item.id) { detail } }) { area in
            FileThumb(url: item.url, size: area, bare: true)
        } marks: {
        } actions: {
            CardCircle(symbol: "magnifyingglass", help: tr("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            CardCircle(symbol: "xmark", help: tr("Remove from tray")) { tray.remove(item) }
        }
        .accessibilityAction(named: tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        .accessibilityAction(named: tr("Remove from tray")) { tray.remove(item) }
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .contextMenu {
            Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button(tr("Copy path")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.path, forType: .string)
            }
            Button(tr("Remove from tray")) { tray.remove(item) }
        }
        .help(item.path)
    }
}

// MARK: - Glisser tout le dépôt

/// Poignée qui emporte tous les fichiers du dépôt d'un seul geste. Ils y restent ensuite, comme après le glissement d'une
/// seule carte : rien n'est perdu si le geste est annulé.
private struct DragAllHandle: View {
    let urls: [URL]
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "circle.grid.3x3.fill").font(.system(size: 9))
            Text(tr("Drag all")).font(.nlBody)
        }
        .foregroundStyle(theme.isGlass ? theme.text : theme.accent)
        .padding(.horizontal, 10).frame(height: 26)
        .background {
            let shape = RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous)
            if theme.isGlass { ControlSurface(shape: shape, level: hover.on ? .hover : .active) }
            else { ControlSurface(shape: shape, level: .hover).opacity(hover.on ? 1 : 0) }
        }
        .overlay(FilesDragSource(urls: urls))
        // Sans fond au repos, c'est le texte qui s'aligne sur la marge.
        .offset(x: theme.isGlass ? 0 : 10)
        .hoverAlways { hover.on = $0 }
        .hoverLabel(tr("Drag every file at once"))
        .animation(theme.motion.hover, value: hover.on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Drag every file at once"))
        .accessibilityAddTraits(.isStaticText)
    }
}

/// `onDrag` de SwiftUI n'emporte qu'un élément sur macOS 14 : le glissement groupé passe par AppKit.
struct FilesDragSource: NSViewRepresentable {
    let urls: [URL]

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) { view.urls = urls }

    /// Un élément par fichier, empilés sous le pointeur.
    static func items(for urls: [URL], at p: CGPoint) -> [NSDraggingItem] {
        urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(CGRect(x: p.x - 16, y: p.y - 16, width: 32, height: 32),
                                  contents: NSWorkspace.shared.icon(forFile: url.path))
            return item
        }
    }

    final class DragView: NSView {
        var urls: [URL] = []

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}   // garde pour cette vue le glissement qui suit
        override func mouseDragged(with event: NSEvent) {
            let present = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !present.isEmpty else { return }
            let session = beginDraggingSession(with: FilesDragSource.items(for: present, at: convert(event.locationInWindow, from: nil)),
                                               event: event, source: Source.shared)
            session.draggingFormation = .stack
            session.animatesToStartingPositionsOnCancelOrFail = true
        }
    }

    /// Indépendante de la vue : la page peut être remplacée par le choix de dépôt pendant le glissement.
    private final class Source: NSObject, NSDraggingSource {
        static let shared = Source()
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            // Jamais `.move` ni `.generic`, qui laisseraient le Finder déplacer l'original.
            [.copy, .link]
        }
    }
}
