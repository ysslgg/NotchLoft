import AgentBridge
import SwiftUI

/// Une encoche miniature à manipuler : la survoler ou cliquer dessus l'ouvre, ses outils se choisissent comme les vrais.
/// Rien ne bouge tant qu'on n'y touche pas.
struct NotchDemo: View {
    @State private var hovering = false
    /// Ouverte par un clic ou au clavier : elle le reste sans pointeur.
    @State private var pinned = false
    @State private var tool = NotchPage.clipboard
    @Environment(\.theme) private var theme

    private static let scene = CGSize(width: 600, height: 246)
    private static let closed = CGSize(width: 128, height: 24)
    private static let opened = CGSize(width: 456, height: 190)
    private var open: Bool { hovering || pinned }

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
        VStack(spacing: Space.m) {
            ZStack(alignment: .top) {
                desktop
                invite.opacity(open ? 0 : 1)
                notch
            }
            .frame(width: Self.scene.width, height: Self.scene.height, alignment: .top)
            .clipShape(frame)
            .overlay(frame.strokeBorder(.white.opacity(0.12), lineWidth: 1))
            .onHover { if !$0 { hovering = false } }
            caption
        }
        .animation(theme.motion.resize ?? theme.motion.filter, value: open)
        .animation(theme.motion.filter, value: tool)
    }

    /// Écran de Mac : un dégradé et une barre des menus.
    private var desktop: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x4B3A78), Color(hex: 0x8A5A9E)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 10) {
                Image(systemName: "apple.logo").font(.system(size: 10))
                ForEach([26, 32, 22], id: \.self) { w in Capsule().frame(width: w, height: 4) }
                Spacer()
                Image(systemName: "wifi").font(.system(size: 10))
                Capsule().frame(width: 34, height: 4)
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 14).frame(height: Self.closed.height)
            .background(.black.opacity(0.2))
        }
        .accessibilityHidden(true)
    }

    private var invite: some View {
        VStack(spacing: Space.s) {
            Image(systemName: "arrow.up").font(.system(size: 18, weight: .medium))
            Text(tr("Hover the notch")).font(.nlSection)
        }
        .foregroundStyle(.white)
        .padding(.top, 62)
        .accessibilityHidden(true)
    }

    private var notch: some View {
        let shape = NotchShape(topRadius: open ? 9 : 4, bottomRadius: open ? 18 : 8)
        let size = open ? Self.opened : Self.closed
        return ZStack(alignment: .top) {
            NotchBackdrop(open: open)
            Button { pinned.toggle() } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .frame(height: open ? 24 : nil)
                .accessibilityLabel(open ? tr("Close the notch") : tr("Open the notch"))
            if open {
                content.transition(.asymmetric(insertion: .opacity.animation(theme.motion.contentIn), removal: .opacity.animation(theme.motion.contentOut)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .overlay(NotchRim(shape: shape, open: open))
        .contentShape(Rectangle())
        .onHover { if $0 { hovering = true } }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            NotchTabs(pages: NotchPage.allCases, current: tool, available: 190) { tool = $0; pinned = true }
            ToolSketch(page: tool)
                .id(tool)
                .transition(.notchPage(theme.motion))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 28).padding(.top, 26).padding(.bottom, 18)
        .frame(width: Self.opened.width, height: Self.opened.height)
    }

    /// Hauteur réservée : la scène ne bouge pas quand l'encoche s'ouvre.
    private var caption: some View {
        VStack(spacing: 3) {
            if open {
                Text(tool.title).font(.nlLabel).foregroundStyle(theme.text)
                Text(tool.pitch).font(.nlBody).foregroundStyle(theme.textSecondary)
            } else {
                ActionButton(title: tr("Open the notch")) { pinned = true }
            }
        }
        .frame(height: 36)
        .accessibilityElement(children: .contain)
    }
}

extension NotchPage {
    /// Ce que fait l'outil, en une ligne.
    var pitch: String {
        switch self {
        case .clipboard: tr("What you copy becomes a card. Click it to use it again.")
        case .shelf: tr("Your latest screenshots fly into the notch; drag them anywhere.")
        case .files: tr("Drop files on the notch to keep them at hand.")
        case .convert: tr("Drop a file and pick a format: images, video, audio, documents…")
        case .system: tr("Battery, CPU, memory and disk at a glance.")
        case .pomodoro: tr("Focus, take a break, start again.")
        case .agents: tr("See what your AI agents are doing, and when they need you.")
        }
    }
}

/// Dessin d'un outil, avec les vraies surfaces du style.
private struct ToolSketch: View {
    let page: NotchPage
    @Environment(\.theme) private var theme

    var body: some View {
        switch page {
        case .clipboard:
            HStack(spacing: Space.s) {
                card { lines([44, 58, 36]) }
                card { photo(0) }
                card { Circle().fill(Palette.lavender).frame(width: 26, height: 26) }
                card { Image(systemName: "link").font(.system(size: 16, weight: .light)).foregroundStyle(theme.textSecondary) }
            }
        case .shelf:
            HStack(spacing: Space.s) { ForEach(0..<3, id: \.self) { i in card { photo(i) } } }
        case .files:
            HStack(spacing: Space.s) {
                ForEach(["doc.text", "photo", "music.note"], id: \.self) { s in
                    card { Image(systemName: s).font(.system(size: 20, weight: .light)).foregroundStyle(theme.text) }
                }
            }
        case .convert:
            HStack(spacing: Space.l) {
                format("HEIC")
                Image(systemName: "arrow.right").font(.system(size: 15)).foregroundStyle(theme.accent)
                format("JPG")
            }
        case .system:
            HStack(spacing: 26) {
                ForEach([("battery.75percent", 0.76), ("cpu", 0.22), ("memorychip", 0.58), ("internaldrive", 0.41)], id: \.0) { symbol, v in
                    ring(v) { Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(theme.text) }.frame(width: 52, height: 52)
                }
            }
        case .pomodoro:
            ring(0.35) { Text("16:15").font(.system(size: 17, weight: .medium).monospacedDigit()).foregroundStyle(theme.text) }.frame(width: 82, height: 82)
        case .agents:
            HStack(spacing: Space.s) {
                agent(.claudeCode, .working)
                agent(.codex, .finished)
            }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity).background(CardSurface())
            .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)).overlay(CardEdge())
    }

    private func agent(_ p: AgentProviderID, _ sign: AgentSign) -> some View {
        card {
            VStack(spacing: Space.s) {
                AgentIcon(provider: p, size: 18).frame(height: 20)
                Text(p.name).font(.nlLabel).foregroundStyle(theme.text)
                AgentSignView(sign: sign).frame(height: 14)
            }
        }
    }

    private func lines(_ widths: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 6) { ForEach(widths, id: \.self) { Capsule().fill(theme.textSecondary).frame(width: $0, height: 4) } }
    }

    private func photo(_ i: Int) -> some View {
        let tints: [(UInt32, UInt32)] = [(0x7FB2F0, 0xE8D7F5), (0xF2A98B, 0xF8DDB0), (0x6FC7B2, 0xCDEFD9)]
        return LinearGradient(colors: [Color(hex: tints[i].0), Color(hex: tints[i].1)], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .bottom) { Ellipse().fill(.black.opacity(0.28)).frame(width: 130, height: 40).offset(y: 20) }
    }

    private func format(_ name: String) -> some View {
        Text(name).font(.nlAction).foregroundStyle(theme.text).frame(width: 84, height: 44)
            .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous)))
    }

    private func ring(_ v: Double, @ViewBuilder _ content: () -> some View) -> some View {
        ZStack {
            Circle().stroke(theme.line, lineWidth: 3)
            Circle().trim(from: 0, to: v).stroke(theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            content()
        }
    }
}

/// Trois gestes pour réutiliser un clip, chacun avec son dessin.
struct PasteGuide: View {
    let shortcut: String
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.l) {
            HStack(alignment: .top, spacing: Space.m) {
                tile(tr("Look it up"), tr("Type a word, even one inside an image, then ↩ to paste.")) { keys(shortcut) }
                tile(tr("Paste right away"), tr("⌃⌘1 pastes your latest copy, ⌃⌘2 the one before…")) { keys("⌃⌘1") }
                tile(tr("Drag"), tr("Take a card from the notch and drop it anywhere.")) { drag }
            }
            Text(tr("Favorites, collections, reminders and text shortcuts are in the Library."))
                .font(.nlBody).foregroundStyle(theme.textSecondary)
        }
    }

    private func tile(_ title: String, _ detail: String, @ViewBuilder _ drawing: () -> some View) -> some View {
        VStack(spacing: Space.l) {
            drawing().frame(height: 84).accessibilityHidden(true)
            VStack(spacing: Space.xs) {
                Text(title).font(.nlSection).foregroundStyle(theme.text)
                Text(detail).font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.l)
        .frame(maxWidth: .infinity).frame(height: 212)
        .background(CardSurface()).overlay(CardEdge())
        .accessibilityElement(children: .combine)
    }

    private func keys(_ s: String) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(s.enumerated()), id: \.offset) { _, k in
                Text(String(k)).font(.system(size: 17)).foregroundStyle(theme.text)
                    .frame(minWidth: 38, minHeight: 38)
                    .background(ControlSurface(shape: RoundedRectangle(cornerRadius: 9, style: .continuous), level: .hover))
            }
        }
    }

    private var drag: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(width: 58, height: 42).offset(x: -26, y: -12)
            VStack(alignment: .leading, spacing: 5) { ForEach([30, 22], id: \.self) { Capsule().fill(Palette.ink.opacity(0.7)).frame(width: $0, height: 4) } }
                .frame(width: 58, height: 42)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.accent))
                .offset(x: 14, y: 10)
            Image(systemName: "cursorarrow").font(.system(size: 18)).foregroundStyle(theme.text).shadow(color: .black, radius: 1).offset(x: 44, y: 30)
        }
    }
}
