import AppKit
import SwiftUI

/// L'annonce : l'encoche grandit vers le bas ; dessous, un symbole à place fixe, ce qui vient de se passer, et l'action
/// possible. Un seul mouvement par annonce, à l'arrivée ; rien ne bouge ensuite.
struct AnnouncementView: View {
    static let wing: CGFloat = 104
    static let extraHeight: CGFloat = 56

    /// Taille de l'île pour cette annonce (la carte Pomodoro est plus grande).
    static func size(for item: Announcement, notchWidth: CGFloat, notchHeight: CGFloat) -> CGSize {
        if item.pomodoro != nil {
            return CGSize(width: notchWidth + 2 * PomodoroAnnouncementView.wing,
                          height: notchHeight + PomodoroAnnouncementView.extraHeight)
        }
        return CGSize(width: notchWidth + 2 * wing, height: notchHeight + extraHeight)
    }

    let item: Announcement
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.m) {
            AnnouncementIcon(item: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(theme.text)
                if let sub = item.subtitle, !sub.isEmpty {
                    Text(sub).font(.nlBody).foregroundStyle(theme.textSecondary)
                }
            }
            .lineLimit(1).truncationMode(.middle)
            .contentTransition(.opacity)
            .animation(theme.motion.filter, value: item)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let label = item.actionLabel, let action = item.action {
                ActionButton(title: label, primary: true) {
                    action()
                    if !item.staysAfterAction { Announcer.shared.dismiss() }
                }
                .transition(.opacity.animation(theme.motion.filter))
            }
        }
        .padding(.leading, 26).padding(.trailing, 24)
        .frame(width: notchWidth + 2 * Self.wing, height: Self.extraHeight)
        .padding(.top, notchHeight)
    }
}

/// Ce que toutes les annonces partagent : survol, VoiceOver.
struct AnnouncementHost<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        content()
            .background(PointerFeed())
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tr("Announcement"))
            .accessibilityFocused($focused)
            .onChange(of: focused) { _, on in Announcer.shared.focused = on }
    }
}

extension Announcement.Tone {
    func color(_ theme: Theme) -> Color {
        switch self {
        case .neutral: theme.text
        case .good: Palette.mint
        case .warning: Palette.amber
        case .alert: Palette.coral
        }
    }
}

private struct AnnouncementIcon: View {
    let item: Announcement
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if let level = item.level, case .symbol(let name) = item.icon {
                LevelRing(symbol: name, level: level, color: item.tone.color(theme))
            } else if case .image(let image) = item.icon {
                DownloadIcon(image: image)
            } else if case .symbol(let name) = item.icon {
                Image(systemName: name)
                    .font(.system(size: 20))
                    .foregroundStyle(item.tone.color(theme))
                    .contentTransition(theme.motion.reduced ? .identity : .symbolEffect(.replace.offUp))
                    .animation(theme.motion.filter, value: name)
            }
        }
        .frame(width: 34, height: 34)
        .modifier(FileDrag(url: item.fileURL))
        .accessibilityHidden(true)
    }
}

private struct FileDrag: ViewModifier {
    let url: URL?

    func body(content: Content) -> some View {
        if let url {
            content.contentShape(Rectangle()).onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        } else {
            content
        }
    }
}

/// Le vrai fichier, et une flèche qui descend de 3 points puis se pose.
private struct DownloadIcon: View {
    let image: NSImage
    @State private var landed = false
    @Environment(\.theme) private var theme

    var body: some View {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(theme.accent))
                    .overlay(Circle().strokeBorder(.black, lineWidth: 1.5).padding(-1.5))
                    .offset(x: 3, y: landed || theme.motion.reduced ? 2 : -1)
            }
            .onAppear { withAnimation(theme.motion.arrive) { landed = true } }
    }
}

/// Niveau de batterie autour du symbole : l'arc rejoint une fois le niveau réel.
private struct LevelRing: View {
    let symbol: String
    let level: Double
    let color: Color
    @State private var shown: Double = 0
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Arc(fraction: shown, color: color, width: 3)
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color)
        }
        .padding(1.5)
        .onAppear { withAnimation(theme.motion.arrive) { shown = level } }
        .onChange(of: level) { _, l in withAnimation(theme.motion.gauge) { shown = l } }
    }
}

/// Arc de progression, partagé par le Pomodoro et les niveaux de batterie. Le reste du cercle se voit à peine.
struct Arc: View {
    let fraction: Double
    let color: Color
    var width: CGFloat = 4
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Circle().inset(by: width / 2).stroke(.white.opacity(theme.accessibility.increaseContrast ? 0.4 : 0.15), lineWidth: width)
            Circle().inset(by: width / 2)
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}

/// Transmet la position de la souris aux boutons d'une carte affichée sur l'encoche fermée, où SwiftUI ne la suit pas.
private struct PointerFeed: NSViewRepresentable {
    func makeNSView(context: Context) -> Feed { Feed() }
    func updateNSView(_ view: Feed, context: Context) {}
    static func dismantleNSView(_ view: Feed, coordinator: ()) { view.stop() }

    final class Feed: NSView {
        private var monitors: [Any] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.feed() }
            }) { monitors.append(m) }
            if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
                MainActor.assumeIsolated { self?.feed() }
                return e
            }) { monitors.append(m) }
        }

        func stop() {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
        }

        private func feed() {
            guard let frame = window?.frame else { return }
            let m = NSEvent.mouseLocation
            MouseHub.shared.location = CGPoint(x: m.x - frame.minX, y: frame.maxY - m.y)
        }
    }
}
