import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Retour à la ligne automatique pour les pastilles de format.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, f) in arrange(width: bounds.width, subviews: subviews).frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        var frames: [CGRect] = []
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0, x + sz.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowH), frames)
    }
}

final class HoverTarget: ObservableObject {
    @Published var target: ConvTarget?
}

struct ConverterPage: View {
    @ObservedObject var model: ConverterModel
    @ObservedObject var ui: NotchUIState
    let accent: Color
    @StateObject private var dropping = HoverBox()
    @StateObject private var hovered = HoverTarget()
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .convert, subtitle: model.files.isEmpty ? tr("Everything stays on your Mac") : nil) {
                RoundButton(symbol: "plus", help: tr("Choose files…")) { model.browse() }
                if !model.files.isEmpty {
                    RoundButton(symbol: "arrow.counterclockwise", help: tr("Start over")) { model.reset() }
                }
            }
            Group {
                switch model.phase {
                case .idle: idle
                case .loading: ProgressView().controlSize(.small)
                case .ready, .failed: chooser
                case .running: running
                case .done: done
                }
            }
            .transition(.notchPage(theme.motion))
            .animation(theme.motion.pageIn, value: model.phase)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { dropping.on }, set: { dropping.on = $0 })) { providers in
            loadFileURLs(from: providers) { model.load($0) }
            dropAccepted()
            return true
        }
    }

    // MARK: États

    private var idle: some View {
        DropZone(symbol: "arrow.triangle.2.circlepath", title: tr("Drop files here, or click to choose"),
                 detail: tr("Images, video, audio, documents, PDF, data, archives…"), targeted: dropping.on) { model.browse() }
            .help(FFmpegConv.available ? tr("Choose files…") : tr("More formats with ffmpeg: brew install ffmpeg"))
            .padding(.horizontal, ToolStyle.inset).padding(.top, Space.m).padding(.bottom, ToolStyle.bottom)
            .notchAppear(2)
    }

    /// Fichier à convertir, posé à même la page.
    private var header: some View {
        HStack(spacing: Space.m) {
            Group {
                if model.files.count == 1 {
                    FileThumb(url: model.files[0], size: CGSize(width: 40, height: 40), bare: true)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: model.files[0].path)).resizable()
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.files.count == 1 ? model.files[0].lastPathComponent : tr("%d files", model.files.count))
                    .font(.nlAction).foregroundStyle(theme.text).truncationMode(.middle)
                Text(subtitle).font(.nlMeta).foregroundStyle(theme.textSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ToolStyle.inset)
        .padding(.top, Space.m).padding(.bottom, Space.s)
    }

    private var subtitle: String {
        let total = model.files.reduce(Int64(0)) { sum, u in
            sum + Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        let isDir = model.files.count == 1 && ConvDetect.category(model.files[0]) == .folder
        let size = isDir ? "" : " · " + ClipFormat.bytes(Int(total))
        if model.files.count == 1 { return tr(ConvDetect.typeName(model.files[0])) + size }
        let kinds = Set(model.files.map { ConvDetect.typeName($0) })
        return (kinds.count == 1 ? kinds.first! : tr("Mixed files")) + size
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.phase == .failed {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).accessibilityHidden(true)
                    Text(model.errorText).font(.nlBody).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Palette.coral)
                .padding(.horizontal, ToolStyle.inset).padding(.bottom, Space.xs)
            }
            if model.targets.isEmpty {
                EmptyNote(symbol: "questionmark.folder", title: tr("No conversion available for this file."),
                          actionTitle: tr("Choose files…")) { model.browse() }
                    .padding(.bottom, ToolStyle.bottom)
            } else {
                formats
                PageFooter { FormatNote(hovered: hovered) }.padding(.bottom, Space.s)
            }
        }
    }

    /// Une ligne par famille : son nom à gauche, ses formats à droite.
    private var formats: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(model.groups, id: \.name) { g in
                    HStack(alignment: .top, spacing: Space.m) {
                        Text(tr(g.name)).font(.nlBody).foregroundStyle(theme.textSecondary)
                            .frame(width: 78, alignment: .leading).frame(height: FormatChip.height)
                        FlowLayout(spacing: 6) {
                            ForEach(g.items) { t in FormatChip(target: t, hovered: hovered) { model.start(t) } }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, ToolStyle.inset)
            .padding(.vertical, 10)
        }
        // Les lignes qui défilent s'effacent en haut et en bas au lieu d'être coupées net.
        .mask(
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                Rectangle().fill(.black)
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            }
        )
    }

    private var running: some View {
        VStack(spacing: Space.l) {
            Text(tr("Converting to %@…", tr(model.runningLabel))).font(.nlSection).foregroundStyle(theme.text)
            // Pas de barre tant que l'avancement réel est inconnu.
            if model.progress > 0.001 && model.progress < 0.999 {
                ProgressView(value: model.progress).progressViewStyle(.linear).tint(theme.accent).frame(width: 300)
            } else {
                ProgressView().controlSize(.small)
            }
            ActionButton(title: tr("Cancel")) { model.cancel() }
        }
        .padding(.bottom, ToolStyle.bottom)
        .notchAppear(2)
    }

    private var done: some View {
        VStack(spacing: Space.l) {
            HStack(spacing: Space.s) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.mint).accessibilityHidden(true)
                Text(model.outputs.count > 1 ? tr("%d files created", model.outputs.count) : tr("Converted")).foregroundStyle(theme.text)
            }
            .font(.nlSection)
            if let first = model.outputs.first { OutputCard(url: first) }
            HStack(spacing: Space.s) {
                ActionButton(title: tr("Show in Finder"), primary: true) {
                    NSWorkspace.shared.activateFileViewerSelecting(model.outputs)
                }
                if model.outputs.count == 1 { ActionButton(title: tr("Open")) { NSWorkspace.shared.open(model.outputs[0]) } }
                ActionButton(title: tr("Convert again")) { model.again() }
            }
        }
        .padding(.bottom, ToolStyle.bottom)
        .notchAppear(2)
    }
}

/// Fichier obtenu, à emporter où l'on veut.
private struct OutputCard: View {
    let url: URL

    var body: some View {
        MediaCard(size: CGSize(width: 190, height: 124), caption: url.lastPathComponent, spoken: url.lastPathComponent,
                  open: { NSWorkspace.shared.open(url) }, onHover: { _ in }) { area in
            FileThumb(url: url, size: area, bare: true)
        } marks: {
        } actions: {
        }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .hoverLabel(tr("Drag it anywhere"))
    }
}

/// Ce qu'est le format survolé. À part de la page : elle ne se redessine pas à chaque pastille.
private struct FormatNote: View {
    @ObservedObject var hovered: HoverTarget
    @Environment(\.theme) private var theme

    var body: some View {
        if let t = hovered.target {
            HStack(spacing: Space.s) {
                Text(tr(t.label) + (t.ext.isEmpty ? "" : " · .\(t.ext)")).foregroundStyle(theme.text).fixedSize()
                Text(tr(ConvBlurb.text(for: t))).foregroundStyle(theme.textSecondary)
            }
        } else {
            Text(tr("Hover a format to see what it is.")).foregroundStyle(theme.textSecondary)
        }
    }
}

private struct FormatChip: View {
    static let height: CGFloat = 28

    let target: ConvTarget
    let hovered: HoverTarget
    let action: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(tr(target.label))
                .font(.nlBody)
                .foregroundStyle(theme.text)
                .padding(.horizontal, Space.m).frame(height: Self.height)
                .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous),
                                           level: hover.on ? .hover : .rest))
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { on in
            hover.on = on
            if on { hovered.target = target } else if hovered.target == target { hovered.target = nil }
        }
        .animation(theme.motion.hover, value: hover.on)
        .accessibilityHint(tr(ConvBlurb.text(for: target)))
    }
}

// MARK: - Choix lors d'un glissement : étendoir de fichiers ou convertisseur

struct DropChooser: View {
    @ObservedObject var tray: FileTray
    @ObservedObject var converter: ConverterModel
    @ObservedObject var ui: NotchUIState
    let accent: Color
    @StateObject private var overTray = HoverBox()
    @StateObject private var overConvert = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        let wing = PageHeader<EmptyView, EmptyView, EmptyView>.wing(width: ui.contentWidth, notch: ui.geometry.notchWidth)
        VStack(spacing: 0) {
            // Même en-tête que les pages : le titre occupe l'aile gauche.
            Text(tr("Drop your file"))
                .font(.nlSection).foregroundStyle(theme.text).lineLimit(1)
                .frame(width: wing, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: ToolStyle.wingHeight(ui.geometry))
                .padding(.top, ToolStyle.wingTop)
            HStack(spacing: 10) {
                DropZone(symbol: "tray.and.arrow.down", title: tr("Hang in tray"), detail: tr("keep it for later"), targeted: overTray.on)
                    .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { overTray.on }, set: { overTray.on = $0 })) { providers in
                        loadFileURLs(from: providers) { tray.add($0) }
                        accept(.files)
                        return true
                    }
                DropZone(symbol: "arrow.triangle.2.circlepath", title: tr("Convert"), detail: tr("pick a new format"), targeted: overConvert.on)
                    .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { overConvert.on }, set: { overConvert.on = $0 })) { providers in
                        loadFileURLs(from: providers) { converter.load($0) }
                        accept(.convert)
                        return true
                    }
            }
            .padding(.top, Space.m).padding(.bottom, ToolStyle.bottom)
        }
        .padding(.horizontal, ToolStyle.inset)
        .frame(width: ui.contentWidth, height: ui.pageSize.height, alignment: .top)
        .background(Color.black.opacity(0.001))
    }

    private func accept(_ page: NotchPage) {
        dropAccepted()
        ui.fileDragActive = false
        ui.select(page)
    }
}
