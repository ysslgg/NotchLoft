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
            SwitchRow(tr("Follow activity"), isOn: $settings.agentActivity)
            SwitchRow(tr("Show activity in the notch"), isOn: $settings.agentsInNotch).disabled(!settings.agentActivity)
            RowDivider()
            AgentQuotaSettings(center: .shared)
        }
        .onAppear { connector.refresh() }
    }
}

/// Quotas des abonnements : indépendants de l'activité, et éteints tant que l'utilisateur n'a rien choisi.
struct AgentQuotaSettings: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject var center: AgentQuotaCenter
    @State private var refused = false
    @State private var hasData = false
    @Environment(\.theme) private var theme

    /// Ce que cette version sait lire.
    var supported = AgentQuotaSupport.providers

    private var on: Bool { !settings.quotaOptions(supporting: supported).providers.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if supported.contains(.claudeCode) { SwitchRow(tr("Claude quota"), isOn: $settings.quotaClaude) }
            SwitchRow(tr("ChatGPT quota (Codex)"), isOn: $settings.quotaCodex)
            note(!supported.contains(.claudeCode)
                ? tr("To read it, NotchLoft briefly opens Codex, which uses its own sign-in and the Internet. It never sees your account, your messages or your passwords, and keeps only percentages and times.")
                : tr("To read them, NotchLoft briefly opens Claude Code or Codex, which use their own sign-in and the Internet. It never sees your account, your messages or your passwords, and keeps only percentages and times."))
            if on {
                Group {
                    RowDivider()
                    SwitchRow(tr("Refresh automatically"), isOn: $settings.quotaAuto)
                    PickerRow(tr("Every"), selection: $settings.quotaInterval) {
                        ForEach(Settings.quotaIntervals, id: \.self) { Text($0 == 60 ? tr("1 hour") : tr("%d min", $0)).tag($0) }
                    }
                    .disabled(!settings.quotaAuto)
                    LinkRow(tr("Refresh now"), symbol: "arrow.clockwise") { center.refreshAll() }
                        .disabled(!center.options.providers.contains { !center.reading.contains($0) && !center.resting.contains($0) })
                    RowDivider()
                    SwitchRow(tr("Alerts in the notch"), isOn: Binding(get: { settings.announces(.quota) }, set: { settings.setAnnounces(.quota, $0) }))
                        .disabled(!settings.announcements)
                    SwitchRow(tr("macOS notifications"), isOn: Binding(get: { settings.quotaNotifications }, set: { setNotifications($0) }))
                    if refused {
                        HStack(spacing: Space.s) {
                            note(tr("macOS doesn't allow NotchLoft to send notifications."))
                            ActionButton(title: tr("Allow…")) {
                                if let u = Permission.notifications.settingsURL { NSWorkspace.shared.open(u) }
                            }
                        }
                    }
                    thresholds.disabled(!settings.quotaNotifications && !(settings.announcements && settings.announces(.quota)))
                    if hasData {
                        RowDivider()
                        LinkRow(tr("Erase saved quota data"), symbol: "trash", destructive: true) { center.erase(); hasData = false }
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(theme.motion.resize, value: on)
        .animation(theme.motion.resize, value: refused)
        .onAppear { hasData = center.hasData }
        .onReceive(center.$reading) { _ in hasData = center.hasData }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.nlMeta).foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
    }

    private var thresholds: some View {
        HStack(spacing: 6) {
            Text(tr("Alert at")).font(.nlBody)
            Spacer(minLength: 4)
            ForEach(AgentQuotaThresholds.all, id: \.self) { t in
                let chosen = settings.quotaThresholds.contains(t)
                Button { if chosen { settings.quotaThresholds.remove(t) } else { settings.quotaThresholds.insert(t) } } label: {
                    Text(tr("%d%%", t)).font(.nlBody.monospacedDigit()).foregroundStyle(chosen ? theme.accent : theme.textSecondary)
                        .frame(width: 42, height: 24)
                        .background(ControlSurface(shape: Capsule(), level: chosen ? .active : .rest))
                        .contentShape(Capsule())
                }
                .buttonStyle(ThemedPressStyle())
                .accessibilityLabel(t == 0 ? tr("Used up") : tr("%d%% left", t))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .frame(minHeight: 32)
    }

    /// L'autorisation de macOS n'est demandée qu'ici, au moment où l'utilisateur l'active.
    private func setNotifications(_ on: Bool) {
        refused = false
        guard on else { settings.quotaNotifications = false; return }
        Task {
            let allowed = await AgentQuotaAlerts.askPermission()
            settings.quotaNotifications = allowed
            refused = !allowed
        }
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
