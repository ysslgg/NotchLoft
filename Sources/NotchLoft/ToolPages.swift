import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Pages des outils (étendoir, dépôt, convertisseur, système) au même style que le presse-papiers :
// titre et actions dans les ailes de l'encoche, rangée de boutons ronds pour changer d'outil,
// puis des cartes ou des panneaux arrondis.

enum ToolStyle {
    static let chromeHeight: CGFloat = 36 + 6 + 34
    static let panel = Color.white.opacity(0.075)
    static let panelRadius: CGFloat = 18
    /// Marge des cartes et panneaux par rapport aux bords de l'encoche.
    static let inset: CGFloat = 20
    /// Largeur des cartes « vides » (aucune capture, aucun fichier, rien à convertir).
    static let emptyCardWidth: CGFloat = 280
}

/// En-tête commun : titre (aile gauche), actions (aile droite), puis boutons des outils.
struct ToolChrome<Actions: View, Extra: View>: View {
    @ObservedObject var ui: NotchUIState
    let page: NotchPage
    var subtitle: String?
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        let width = ui.contentWidth
        let wing = max(140, (width - ui.geometry.notchWidth) / 2)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: page.symbol).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(page.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                            .lineLimit(1)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                        }
                    }
                }
                .frame(width: wing - ToolStyle.inset, alignment: .leading)
                .padding(.leading, ToolStyle.inset)
                Spacer(minLength: ui.geometry.notchWidth)
                HStack(spacing: 6) { actions() }
                    .frame(width: wing - ToolStyle.inset, alignment: .trailing)
                    .padding(.trailing, ToolStyle.inset)
            }
            .frame(height: max(ui.geometry.notchHeight, 30))
            .padding(.top, 4)
            .notchAppear(0)

            HStack(spacing: 6) {
                ForEach(NotchPage.enabled) { p in
                    RoundButton(symbol: p.symbol, help: p.title, on: p == page) { ui.select(p) }
                }
                extra()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .frame(height: 34)
            .padding(.top, 6)
            .notchAppear(1)
        }
    }
}

extension ToolChrome where Extra == EmptyView {
    init(ui: NotchUIState, page: NotchPage, subtitle: String? = nil, @ViewBuilder actions: @escaping () -> Actions) {
        self.init(ui: ui, page: page, subtitle: subtitle, actions: actions, extra: { EmptyView() })
    }
}

/// Carte vide en pointillés (emplacement libre, zone de dépôt).
struct DashedCard: View {
    let symbol: String
    let text: String
    let size: CGSize
    var targeted = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .light))
            Text(text).font(.system(size: 10.5, weight: .medium)).multilineTextAlignment(.center).lineLimit(2)
        }
        .foregroundStyle(targeted ? Color.black : .white.opacity(0.45))
        .padding(.horizontal, 10)
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: ClipStyle.cardRadius, style: .continuous)
            .fill(targeted ? Color.white : .white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: ClipStyle.cardRadius, style: .continuous)
            .strokeBorder(.white.opacity(targeted ? 0 : 0.22), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
    }
}

/// Carte à contenu plein et légende en bas (même dessin que les cartes du presse-papiers).
struct MediaCard<Fill: View, Badges: View>: View {
    let size: CGSize
    let title: String
    let subtitle: String
    var icon: NSImage?
    @ViewBuilder var fill: () -> Fill
    @ViewBuilder var badges: (Bool) -> Badges
    @StateObject private var hover = HoverBox()

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            fill().frame(width: size.width, height: size.height).clipped()
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.4),
                                   .init(color: .black.opacity(0.82), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 4) {
                    if let icon { Image(nsImage: icon).resizable().frame(width: 12, height: 12) }
                    Text(subtitle).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 7)
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) { badges(hover.on).padding(6) }
        .clipShape(RoundedRectangle(cornerRadius: ClipStyle.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: ClipStyle.cardRadius, style: .continuous)
            .strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
        .scaleEffect(hover.on ? 1.025 : 1)
        .animation(.easeOut(duration: 0.12), value: hover.on)
        .contentShape(RoundedRectangle(cornerRadius: ClipStyle.cardRadius, style: .continuous))
        .hoverAlways { hover.on = $0 }
    }
}

/// Bouton rond sombre posé sur une carte (œil, corbeille…).
struct CardCircle: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(0.62)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .hoverLabel(help)
    }
}

/// Rangée de cartes défilante, avec fondu sur les bords. Centrée tant qu'elle tient dans la largeur.
struct CardRow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        GeometryReader { g in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) { content() }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                    .frame(minWidth: g.size.width, alignment: .center)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                     .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }
}

@MainActor func relativeTime(_ date: Date) -> String { ClipFormat.relative(date) }

// MARK: - Étendoir à captures d'écran

struct ShelfPage: View {
    @ObservedObject var shelf: ScreenshotShelf
    @ObservedObject var ui: NotchUIState
    let accent: Color
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let card = settings.clipCardSize.card
        let n = shelf.shots.count
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .shelf,
                       subtitle: n == 0 ? nil : (n == 1 ? tr("1 capture") : tr("%d captures", n))) {
                RoundButton(symbol: "camera.viewfinder", help: tr("Take a screenshot")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
                }
                RoundButton(symbol: "folder", help: tr("Open the screenshots folder")) {
                    NSWorkspace.shared.open(ScreenshotShelf.directory())
                }
            }
            Text(n == 0 ? " " : ClipStyle.dayLabel(shelf.shots[0].date))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 24).frame(height: 22)
            if n == 0 {
                HStack {
                    Spacer()
                    DashedCard(symbol: "camera.viewfinder",
                               text: shelf.accessDenied
                                   ? tr("Allow access to the screenshots folder (System Settings → Privacy & Security).")
                                   : tr("Your latest screenshots show up here."),
                               size: CGSize(width: ToolStyle.emptyCardWidth, height: card.height))
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.vertical, 4)
            } else {
                CardRow {
                    ForEach(shelf.shots) { shot in
                        ShotCard(shot: shot, shelf: shelf, size: card)
                            .transition(.card)
                            .notchAppear(2 + (shelf.shots.firstIndex { $0.id == shot.id } ?? 0))
                    }
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.75), value: shelf.shots.map(\.url))
                .frame(height: card.height + 8)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ShotCard: View {
    let shot: Shot
    @ObservedObject var shelf: ScreenshotShelf
    let size: CGSize

    private static func clock(_ t: Double) -> String {
        let s = Int(t.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        MediaCard(size: size,
                  title: shot.isVideo ? tr("Screen recording") + " · " + Self.clock(shot.duration) : tr("Screenshot"),
                  subtitle: relativeTime(shot.date)) {
            Image(nsImage: shot.image).resizable().aspectRatio(contentMode: .fill)
                .background(Color(white: 0.12))
        } badges: { hovered in
            if hovered {
                HStack(spacing: 4) {
                    CardCircle(symbol: "doc.on.doc", help: tr("Copy image")) { copy() }
                    CardCircle(symbol: "trash", help: tr("Move to Trash")) {
                        shelf.trash(shot)
                    }
                }
                .transition(.opacity)
            } else if shot.isVideo {
                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(Circle().fill(.black.opacity(0.55)))
            }
        }
        .onTapGesture { NSWorkspace.shared.open(shot.url) }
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
        if let img = NSImage(contentsOf: shot.url) {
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

    var body: some View {
        let card = settings.clipCardSize.card
        let n = tray.items.count
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .files,
                       subtitle: n == 0 ? nil : (n == 1 ? tr("1 item · drag it anywhere") : tr("%d items · drag them anywhere", n))) {
                RoundButton(symbol: "plus", help: tr("Choose files…")) { browse() }
                if n > 0 {
                    RoundButton(symbol: "xmark", help: tr("Remove all")) { tray.clear() }
                }
            }
            Text(tr("Files stay here until you take them back"))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 24).frame(height: 22)
            CardRow {
                ForEach(tray.items) { item in
                    TrayCard(item: item, tray: tray, size: card)
                        .transition(.card)
                        .notchAppear(2 + (tray.items.firstIndex { $0.id == item.id } ?? 0))
                }
                DashedCard(symbol: "tray.and.arrow.down",
                           text: n == 0 ? tr("Drop files or folders here") : tr("Drop more"),
                           size: CGSize(width: n == 0 ? ToolStyle.emptyCardWidth : card.width, height: card.height),
                           targeted: target.on)
                    .onTapGesture { browse() }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: tray.items.map(\.id))
            .frame(height: card.height + 8)
            Spacer(minLength: 0)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { target.on }, set: { target.on = $0 })) { providers in
            loadFileURLs(from: providers) { tray.add($0) }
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
    let size: CGSize

    private var detail: String {
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: item.path, isDirectory: &isDir)
        if isDir.boolValue { return tr("Folder") }
        let bytes = (try? item.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ClipFormat.bytes(bytes)
    }

    var body: some View {
        MediaCard(size: size, title: item.name, subtitle: detail) {
            FileThumb(url: item.url, size: size)
        } badges: { hovered in
            if hovered {
                HStack(spacing: 4) {
                    CardCircle(symbol: "magnifyingglass", help: tr("Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    }
                    CardCircle(symbol: "xmark", help: tr("Remove from tray")) { tray.remove(item) }
                }
                .transition(.opacity)
            }
        }
        .onTapGesture { NSWorkspace.shared.open(item.url) }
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
