import AgentBridge
import SwiftUI

/// Réglages des agents, dans le menu : relier, vérifier, réparer, délier.
struct AgentSettings: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject var connector = AgentConnector.shared
    /// Un seul agent déplié à la fois, comme les sections du menu.
    @State private var open: AgentProviderID?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(AgentProviderID.allCases, id: \.self) { p in
                AgentLinkRow(provider: p, link: connector.link(p), isOpen: open == p) {
                    withAnimation(theme.motion.resize) { open = open == p ? nil : p }
                } perform: { action in
                    Task {
                        switch action {
                        case .connect: await connector.connect(p)
                        case .check: await connector.check(p)
                        case .disconnect: await connector.disconnect(p)
                        }
                    }
                }
            }
            RowDivider()
            SwitchRow(tr("Show activity in the notch"), isOn: $settings.agentsInNotch)
        }
        .onAppear { connector.refresh() }
    }
}

enum AgentLinkAction { case connect, check, disconnect }

struct AgentLinkRow: View {
    let provider: AgentProviderID
    let link: AgentLink
    let isOpen: Bool
    let toggle: () -> Void
    let perform: (AgentLinkAction) -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    private var status: AgentLink.Status { link.status }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: Space.s) {
                    Text(provider.name).font(.nlBody).foregroundStyle(hover ? theme.accent : theme.text)
                    Spacer(minLength: 0)
                    Text(title).font(.nlBody).foregroundStyle(theme.textSecondary)
                    Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(tint).frame(width: 14)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .lineLimit(1)
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(ThemedPressStyle())
            .onHover { hover = $0 }
            .animation(theme.motion.hover, value: hover)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("%@: %@", provider.name, title))
            .accessibilityValue(isOpen ? tr("Expanded") : tr("Collapsed"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }

            if isOpen {
                detail
                    .transition(.asymmetric(insertion: .opacity.animation(theme.motion.pageIn), removal: .opacity.animation(theme.motion.pageOut)))
            }
        }
        .clipped()
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(AgentLinkText.lines(provider, status), id: \.self) { line in
                Text(line).foregroundStyle(theme.textSecondary)
            }
            if let error = link.error {
                Label(AgentLinkText.error(error, provider), systemImage: "exclamationmark.triangle").foregroundStyle(Palette.amber)
            } else if let check = link.check {
                Label(AgentLinkText.check(check), systemImage: check == .ok ? "checkmark" : "exclamationmark.triangle")
                    .foregroundStyle(check == .ok ? Palette.mint : Palette.amber)
            }
            if !actions.isEmpty {
                HStack(spacing: Space.s) {
                    ForEach(actions, id: \.title) { a in ActionButton(title: a.title, primary: a.primary) { perform(a.action) } }
                    if link.busy { ProgressView().controlSize(.small).accessibilityLabel(tr("In progress")) }
                }
                .disabled(link.busy)
                .padding(.top, 2)
            }
        }
        .font(.nlMeta)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, Space.m)
        .animation(theme.motion.resize, value: link)
    }

    private var actions: [(title: String, primary: Bool, action: AgentLinkAction)] {
        switch status {
        case .missing, .occupied: []
        case .disconnected: [(tr("Connect"), true, .connect)]
        case .waiting, .connected: [(tr("Check"), false, .check), (tr("Disconnect"), false, .disconnect)]
        case .damaged: [(tr("Repair"), true, .connect), (tr("Disconnect"), false, .disconnect)]
        }
    }

    private var title: String {
        switch status {
        case .missing: tr("Not installed")
        case .disconnected: tr("Not connected")
        case .waiting: provider == .codex ? tr("To approve in Codex") : tr("Waiting for a session")
        case .connected: tr("Connected")
        case .damaged: tr("To repair")
        case .occupied: tr("Can't be connected")
        }
    }

    /// Une forme par état : la couleur ne porte jamais l'information seule.
    private var symbol: String {
        switch status {
        case .missing: "minus"
        case .disconnected: "circle"
        case .waiting: "clock"
        case .connected: "checkmark.circle.fill"
        case .damaged, .occupied: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch status {
        case .missing, .disconnected: theme.textSecondary
        case .connected: Palette.mint
        case .waiting, .damaged, .occupied: Palette.amber
        }
    }
}

enum AgentLinkText {
    static func lines(_ p: AgentProviderID, _ s: AgentLink.Status) -> [String] {
        switch s {
        case .missing: [tr("%@ was not found on this Mac.", p.name)]
        case .disconnected:
            [p == .codex ? tr("Adds a small plugin to Codex, with its own command. It will be listed in its settings, and Codex will ask you to approve it.")
                : tr("Adds a small plugin to Claude Code. None of your settings are changed."),
             tr("NotchLoft only learns when it works, waits for you or finishes. Never your messages, your code or your files."),
             tr("Everything stays on this Mac, and can be removed here at any time.")]
        case .waiting:
            [p == .codex ? tr("Restart Codex, then approve NotchLoft when it offers to review its hooks. Until then, it sends nothing.")
                : tr("Open a new Claude Code session: the ones already open may not send anything.")]
        case .connected: [tr("NotchLoft only learns when it works, waits for you or finishes. Never your messages, your code or your files.")]
        case .damaged: [tr("Some of NotchLoft's files are missing or have changed. Repairing puts them back, and nothing else.")]
        case .occupied: [tr("Something else named “notchloft” is already in the plugins of %@. NotchLoft leaves it alone.", p.name)]
        }
    }

    static func error(_ e: AgentLinkError, _ p: AgentProviderID) -> String {
        switch e {
        case .agentMissing: tr("%@ was not found on this Mac.", p.name)
        case .occupied: tr("Something else named “notchloft” is already in the plugins of %@. NotchLoft leaves it alone.", p.name)
        case .helperMissing: tr("This copy of NotchLoft is incomplete. Download it again.")
        case .refused: tr("Codex refused the plugin. Update Codex, then try again.")
        case .system: tr("NotchLoft couldn't write its files. Nothing else was changed.")
        }
    }

    static func check(_ c: AgentConnection.Check) -> String {
        switch c {
        case .ok: tr("Everything is in place, and NotchLoft is listening.")
        case .notListening: tr("NotchLoft isn't listening. Quit it and open it again.")
        case .helperFails: tr("NotchLoft's helper doesn't start. Disconnect, then connect again.")
        }
    }
}
