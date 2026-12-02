import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Retour à la ligne automatique pour les pastilles de format.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// Lignes centrées (sinon alignées à gauche).
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let s = arrange(width: proposal.width ?? .infinity, subviews: subviews).size
        return centered ? CGSize(width: proposal.width ?? s.width, height: s.height) : s
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = arrange(width: bounds.width, subviews: subviews)
        // Décalage de chaque ligne pour la centrer.
        var shift: [CGFloat: CGFloat] = [:]
        if centered {
            for f in r.frames { shift[f.minY] = max(shift[f.minY] ?? 0, f.maxX) }
            for (y, w) in shift { shift[y] = (bounds.width - w) / 2 }
        }
        for (i, f) in r.frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX + (shift[f.minY] ?? 0), y: bounds.minY + f.minY),
                              proposal: .unspecified)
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
                case .loading: centered { ProgressView().controlSize(.small).tint(.white) }
                case .ready, .failed: chooser
                case .running: running
                case .done: done
                }
            }
            .transition(.notchPage)
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: model.phase)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, model.phase == .idle ? 0 : 8)
            .padding(.bottom, model.phase == .idle ? 0 : 14)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { dropping.on }, set: { dropping.on = $0 })) { providers in
            loadFileURLs(from: providers) { model.load($0) }
            return true
        }
    }

    // MARK: États

    private func centered<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack { content() }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idle: some View {
        VStack(spacing: 0) {
            Text(tr("Images, video, audio, documents, PDF, data, archives…"))
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: 22)
                .notchAppear(2)
            HStack {
                Spacer()
                DashedCard(symbol: "arrow.triangle.2.circlepath",
                           text: tr("Drop files here to convert them") + "\n" + tr("or click to choose"),
                           size: CGSize(width: ToolStyle.emptyCardWidth, height: Settings.shared.clipCardSize.card.height),
                           targeted: dropping.on)
                    .onTapGesture { model.browse() }
                    .help(FFmpegConv.available ? tr("Choose files…") : tr("More formats with ffmpeg: brew install ffmpeg"))
                Spacer()
            }
            .padding(.vertical, 4)
            .notchAppear(3)
            Spacer(minLength: 0)
        }
        .animation(.easeOut(duration: 0.12), value: dropping.on)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Group {
                if model.files.count == 1 {
                    FileThumb(url: model.files[0], size: CGSize(width: 44, height: 44))
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: model.files[0].path)).resizable()
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.files.count == 1 ? model.files[0].lastPathComponent
                                            : tr("%d files", model.files.count))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ToolStyle.panel))
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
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
        VStack(spacing: 0) {
            header
            if model.phase == .failed {
                Text(model.errorText)
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                    .lineLimit(2).padding(.horizontal, 24).padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.targets.isEmpty {
                centered {
                    Text(tr("No conversion available for this file."))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .center, spacing: 10) {
                        ForEach(model.groups, id: \.name) { g in
                            VStack(alignment: .center, spacing: 5) {
                                Text(tr(g.name))
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                                FlowLayout(spacing: 6, centered: true) {
                                    ForEach(g.items) { t in
                                        FormatChip(target: t, accent: accent, hovered: hovered) { model.start(t) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 6)
                }
                // Les lignes qui défilent s'effacent en haut et en bas au lieu d'être coupées net.
                .clipped()
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                        Rectangle().fill(.black)
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                    }
                )
                // Description du format survolé (zone fixe pour que la page ne saute pas).
                VStack(alignment: .center, spacing: 1) {
                    if let t = hovered.target {
                        Text(tr(t.label) + (t.ext.isEmpty ? "" : "  ·  .\(t.ext)"))
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        Text(tr(ConvBlurb.text(for: t)))
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
                    } else {
                        Text(tr("Hover a format to see what it is."))
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.4))
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36, alignment: .top)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ToolStyle.panel))
                .padding(.horizontal, 20).padding(.top, 4)
            }
        }
    }

    private var running: some View {
        VStack(spacing: 12) {
            Text(tr("Converting to %@…", tr(model.runningLabel)))
                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            if model.progress > 0.001 && model.progress < 0.999 {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white).frame(width: 300 * model.progress)
                }
                .frame(width: 300, height: 6)
            } else {
                ProgressView().controlSize(.small).tint(.white)
            }
            pill(tr("Cancel"), filled: false) { model.cancel() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous).fill(ToolStyle.panel))
        .padding(.horizontal, 20)
        .notchAppear(2)
    }

    private var done: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                .frame(width: 36, height: 36).background(Circle().fill(.white))
            Text(model.outputs.count > 1 ? tr("%d files created", model.outputs.count) : tr("Converted"))
                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
            if let first = model.outputs.first {
                HStack(spacing: 6) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first.path)).resizable().frame(width: 18, height: 18)
                    Text(first.lastPathComponent).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background(Capsule().fill(ClipStyle.chipFill))
                .onDrag { NSItemProvider(contentsOf: first) ?? NSItemProvider() }
                .help(tr("Drag it anywhere"))
            }
            HStack(spacing: 8) {
                pill(tr("Show in Finder"), filled: true) {
                    NSWorkspace.shared.activateFileViewerSelecting(model.outputs)
                }
                if model.outputs.count == 1 { pill(tr("Open"), filled: false) { NSWorkspace.shared.open(model.outputs[0]) } }
                pill(tr("Convert again"), filled: false) { model.again() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous).fill(ToolStyle.panel))
        .padding(.horizontal, 20)
        .notchAppear(2)
    }

    private func pill(_ title: String, filled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(filled ? Color.black : .white.opacity(0.92))
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(filled ? Color.white : ClipStyle.chipFill))
        }
        .buttonStyle(PressStyle())
    }
}

private struct FormatChip: View {
    let target: ConvTarget
    let accent: Color
    @ObservedObject var hovered: HoverTarget
    let action: () -> Void
    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) {
            Text(tr(target.label))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(hover.on ? Color.black : .white.opacity(0.92))
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(hover.on ? Color.white : ClipStyle.chipFill))
        }
        .buttonStyle(PressStyle())
        .hoverAlways { on in
            hover.on = on
            if on { hovered.target = target } else if hovered.target == target { hovered.target = nil }
        }
        .animation(.easeOut(duration: 0.1), value: hover.on)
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

    var body: some View {
        let size = CGSize(width: ui.contentWidth, height: ui.pageSize.height)
        let wing = max(140, (size.width - ui.geometry.notchWidth) / 2)
        VStack(spacing: 0) {
            // Même en-tête que les onglets : titre dans l'aile gauche.
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.doc").font(.system(size: 13, weight: .semibold))
                Text(tr("Drop your file")).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(width: wing - ToolStyle.inset, alignment: .leading)
            .padding(.leading, ToolStyle.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: max(ui.geometry.notchHeight, 30))
            .padding(.top, 4)

            HStack(spacing: 10) {
                zone(symbol: "tray.and.arrow.down", title: tr("Hang in tray"), subtitle: tr("keep it for later"), targeted: overTray.on)
                    .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { overTray.on }, set: { overTray.on = $0 })) { providers in
                        loadFileURLs(from: providers) { tray.add($0) }
                        ui.fileDragActive = false
                        ui.select(.files)
                        return true
                    }
                zone(symbol: "arrow.triangle.2.circlepath", title: tr("Convert"), subtitle: tr("pick a new format"), targeted: overConvert.on)
                    .onDrop(of: [UTType.fileURL], isTargeted: Binding(get: { overConvert.on }, set: { overConvert.on = $0 })) { providers in
                        loadFileURLs(from: providers) { converter.load($0) }
                        ui.fileDragActive = false
                        ui.select(.convert)
                        return true
                    }
            }
            // Mêmes marges que les cartes et panneaux des onglets, et assez loin des coins arrondis du bas.
            .padding(.horizontal, ToolStyle.inset)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.black.opacity(0.001))
    }

    private func zone(symbol: String, title: String, subtitle: String, targeted: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light))
                .foregroundStyle(targeted ? Color.black : .white.opacity(0.7))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(targeted ? Color.black : .white.opacity(0.9))
            Text(subtitle).font(.system(size: 10.5)).foregroundStyle(targeted ? Color.black.opacity(0.6) : .white.opacity(0.45))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous)
            .fill(targeted ? Color.white : Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous)
            .strokeBorder(.white.opacity(targeted ? 0 : 0.22), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])))
        .animation(.easeOut(duration: 0.12), value: targeted)
    }
}
