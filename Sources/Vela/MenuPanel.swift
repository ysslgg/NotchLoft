import AppKit
import SwiftUI

// Menu de la barre des menus, sous forme de panneau : une seule liste, sans blocs. Les actions, le Pomodoro en direct,
// puis les réglages en sections dépliables (une seule ouverte à la fois), séparés par de simples filets. Aucun
// sous-menu en cascade : les listes de choix s'ouvrent sur place.

struct MenuPanel: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var section: MenuSection?
    @Environment(\.theme) private var theme

    private let maxHeight: CGFloat
    private static let padding: CGFloat = 8

    /// `section` : dépliée dès l'ouverture, quand le panneau est appelé depuis une page.
    /// `maxHeight` : place sous la barre des menus. Au-delà, la liste défile ; l'en-tête et « Quitter » restent à l'écran.
    init(section: MenuSection? = nil, maxHeight: CGFloat = .infinity) {
        _section = State(initialValue: section)
        self.maxHeight = maxHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            MenuSeparator()
            ScrollViewReader { proxy in
                ScrollView(.vertical) { list }
                    .scrollBounceBehavior(.basedOnSize)
                    // Sans hauteur proposée, la liste prend celle de son contenu : rien ne défile tant que tout tient.
                    .frame(maxHeight: max(200, maxHeight - 2 * Self.padding - 42 - MenuSeparator.height * 2 - FooterButton.height))
                    .onAppear { if let section { proxy.scrollTo(section, anchor: .top) } }
                    .onChange(of: section) { _, s in
                        // Ce qui vient de se déplier sous le bord devient visible. Sans effet quand tout tient.
                        if let s { withAnimation(theme.motion.resize) { proxy.scrollTo(s) } }
                    }
            }
            MenuSeparator()
            footer
        }
        .padding(Self.padding)
        .frame(width: MenuPanelController.width)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(theme.text)
        .id(settings.language.rawValue)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if settings.enableClipboard { quickActions }
            ReviewRow(store: ToolsHub.shared.clipboard) { run { ClipLibrary.shared.show(review: true) } }
            if settings.enablePomodoro {
                MenuSeparator()
                MenuPomodoroRow()
            }
            if settings.enableAgents {
                if !settings.enablePomodoro { MenuSeparator() }
                MenuRow(symbol: NotchPage.agents.symbol, title: NotchPage.agents.title,
                        detail: AgentText.summary(AgentActivity.shared.cards(at: Date()), now: Date())) {
                    run { QuickPaste.shared.notch?.openForKeyboard(page: .agents) }
                }
            }
            MenuSeparator()
            ForEach(MenuSection.allCases.filter { ($0 != .pomodoro || settings.enablePomodoro) && ($0 != .agents || settings.enableAgents) }) { s in
                MenuSectionView(section: s, open: $section) { content(for: s) }.id(s)
            }
        }
    }

    /// Referme le panneau puis ouvre une autre fenêtre (collage rapide, bibliothèque, accueil…), une fois le
    /// panneau parti pour qu'elle ne se referme pas aussitôt.
    private func run(_ action: @escaping @MainActor @Sendable () -> Void) {
        MenuPanelController.shared.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { action() } }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: settings.appIcon.image).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            Text(AppIdentity.name).font(.nlSection)
            Spacer(minLength: 0)
            if case .available(let version, let url) = updates.state {
                Button { run { NSWorkspace.shared.open(url) } } label: {
                    Label(version, systemImage: "arrow.down.circle.fill")
                        .font(.nlLabel).foregroundStyle(theme.accent)
                        .frame(height: 28).contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
                .help(tr("⬆︎ Download version %@", version))
            } else {
                Text(UpdateChecker.isAvailable ? tr("Version %@", updates.currentVersion) : "V4 Candidate").font(.nlMeta).foregroundStyle(theme.textSecondary)
            }
        }
        .padding(.horizontal, MenuRow.inset)
        .frame(height: 42)
    }

    // MARK: Actions rapides

    @ViewBuilder private var quickActions: some View {
        MenuRow(symbol: "keyboard", title: tr("Quick paste"), detail: settings.quickPasteShortcut.label) {
            run { QuickPaste.shared.show() }
        }
        MenuRow(symbol: "books.vertical", title: tr("Library")) { run { ClipLibrary.shared.show() } }
        MenuRow(symbol: settings.pauseCapture ? "play" : "pause", title: settings.pauseCapture ? tr("Resume capture") : tr("Pause capture"),
                tint: settings.pauseCapture ? Palette.amber : nil) {
            settings.pauseCapture.toggle()
        }
    }

    // MARK: Sections

    @ViewBuilder private func content(for s: MenuSection) -> some View {
        switch s {
        case .clipboard: ClipboardSettings { run($0) }
        case .tools: toolsSection
        case .appearance: appearanceSection
        case .pomodoro: pomodoroSection
        case .agents: AgentSettings()
        case .announcements: announcementsSection
        case .behavior: behaviorSection
        }
    }

    /// Ce que fait l'option, comment revenir en arrière, ou pourquoi elle est grisée.
    private var instantScreenshotsNote: String {
        if settings.instantScreenshots { return tr("Turn this option off to restore the macOS floating thumbnail.") }
        return settings.canChangeInstantScreenshots
            ? tr("Hides the floating screenshot thumbnail across macOS.")
            : tr("Enable the screenshot shelf to use instant screenshots.")
    }

    private var toolsSection: some View {
        VStack(spacing: 0) {
            SwitchRow(tr("Clipboard"), symbol: "doc.on.clipboard", isOn: $settings.enableClipboard)
            SwitchRow(tr("Screenshot shelf"), symbol: "photo.on.rectangle", isOn: $settings.enableShelf)
            SwitchRow(tr("File tray"), symbol: "tray.and.arrow.down", isOn: $settings.enableFiles)
            SwitchRow(tr("File converter"), symbol: "arrow.triangle.2.circlepath", isOn: $settings.enableConverter)
            SwitchRow(tr("Battery & system"), symbol: "battery.75percent", isOn: $settings.enableSystem)
            SwitchRow(tr("Pomodoro"), symbol: "timer", isOn: $settings.enablePomodoro)
            SwitchRow(tr("AI agents"), symbol: "sparkle", isOn: $settings.enableAgents)
            RowDivider()
            SwitchRow(tr("Instant screenshots (no macOS thumbnail)"), symbol: "bolt.fill",
                      note: instantScreenshotsNote,
                      isOn: Binding(get: { settings.instantScreenshots }, set: { settings.setInstantScreenshots($0) }))
                .disabled(!settings.canChangeInstantScreenshots)
            LinkRow(tr("Retry access to the screenshots folder"), symbol: "folder.badge.questionmark") {
                ToolsHub.shared.shelf.retryAccess()
            }
        }
    }

    private var appearanceSection: some View {
        VStack(spacing: 0) {
            Text(tr("Visual style")).font(.nlBody).frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            StylePicker().padding(.bottom, Space.s)
            Text(tr("Vela icon")).font(.nlBody).frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
            AppIconPicker()
            Text(tr("For the menu and the Dock. The Finder always shows Premium Minimal."))
                .font(.nlMeta).foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4).padding(.bottom, Space.s)
            accentPicker
            RowDivider()
            PickerRow(tr("Page on open"), selection: $settings.openPage) {
                Text(tr("Last used")).tag("last")
                ForEach(NotchPage.enabled) { Text($0.title).tag($0.rawValue) }
            }
            HStack {
                Text(tr("Language")).font(.nlBody)
                Spacer(minLength: 8)
                Picker(tr("Language"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            .frame(minHeight: 30)
        }
    }

    /// Le nom de la couleur choisie est écrit : la pastille cochée ne suffit pas à qui distingue mal les couleurs.
    private var accentPicker: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("Selection color")).font(.nlBody)
                Spacer(minLength: 8)
                Text(settings.accent.label).font(.nlBody).foregroundStyle(theme.textSecondary)
            }
            .frame(minHeight: 26)
            HStack(spacing: 0) {
                ForEach(AccentChoice.allCases) { c in
                    let on = settings.accent == c
                    Button { settings.accent = c } label: {
                        Circle().fill(c.color).frame(width: 18, height: 18)
                            .overlay {
                                if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.ink) }
                            }
                            .padding(3)
                            .overlay(Circle().strokeBorder(on ? theme.text.opacity(0.8) : .clear, lineWidth: 1.5))
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(ThemedPressStyle())
                    .help(c.label)
                    .accessibilityLabel(c.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, -5)   // la première pastille s'aligne sur le texte
        }
    }

    private var pomodoroSection: some View {
        VStack(spacing: 0) {
            PickerRow(tr("Focus"), selection: $settings.pomodoroFocus) {
                ForEach([15, 20, 25, 30, 45, 50, 60], id: \.self) { Text(tr("%d min", $0)).tag($0) }
            }
            PickerRow(tr("Short break"), selection: $settings.pomodoroShortBreak) {
                ForEach([3, 5, 10, 15], id: \.self) { Text(tr("%d min", $0)).tag($0) }
            }
            PickerRow(tr("Long break"), selection: $settings.pomodoroLongBreak) {
                ForEach([10, 15, 20, 30], id: \.self) { Text(tr("%d min", $0)).tag($0) }
            }
            PickerRow(tr("Long break every"), selection: $settings.pomodoroLongEvery) {
                ForEach([2, 3, 4, 5, 6], id: \.self) { Text(tr("%d sessions", $0)).tag($0) }
            }
            RowDivider()
            SwitchRow(tr("Start the next session automatically"), isOn: $settings.pomodoroAutoStart)
            SwitchRow(tr("Sound at the end of a session"), isOn: $settings.pomodoroSound)
        }
    }

    private var announcementsSection: some View {
        VStack(spacing: 0) {
            SwitchRow(tr("Show announcements"), isOn: $settings.announcements)
            RowDivider()
            // Celle des quotas se règle avec eux, dans « Agents IA ».
            ForEach(AnnouncementKind.allCases.filter { $0 != .quota }) { k in
                SwitchRow(k.title, isOn: Binding(get: { settings.announces(k) }, set: { settings.setAnnounces(k, $0) }))
                    .disabled(!settings.announcements)
            }
            PickerRow(tr("Announce “charged” at"), selection: $settings.fullChargeLevel) {
                ForEach([80, 85, 90, 95, 100], id: \.self) { Text(tr("%d%%", $0)).tag($0) }
            }
            .disabled(!settings.announcements || !settings.announces(.power))
        }
    }

    private var behaviorSection: some View {
        VStack(spacing: 0) {
            SwitchRow(tr("Haptic feedback"), isOn: $settings.haptics)
            SwitchRow(tr("Animate new screenshots"), isOn: $settings.animateArrivals)
            SwitchRow(tr("Animate the notch on each copy"), isOn: $settings.animateCopies)
            SwitchRow(tr("Launch at login"), isOn: $settings.launchAtLogin)
            if UpdateChecker.isAvailable {
                RowDivider()
                SwitchRow(tr("Check for updates automatically"), isOn: $settings.autoUpdateCheck)
                LinkRow(updates.state == .checking ? tr("Checking…") : tr("Check for updates…"),
                        symbol: "arrow.triangle.2.circlepath") {
                    updates.check(manual: true)
                }
                .disabled(updates.state == .checking)
            }
        }
    }

    // MARK: Pied

    private var footer: some View {
        HStack(spacing: Space.l) {
            FooterButton(title: tr("Permissions")) { run { Onboarding.shared.show(page: .permissions) } }
            FooterButton(title: tr("Tutorial")) { run { Onboarding.shared.show(page: .welcome) } }
            Spacer(minLength: 0)
            FooterButton(title: tr("Quit"), detail: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(.horizontal, MenuRow.inset)
    }
}

// MARK: - Presse-papiers

/// D'abord ce qu'on change souvent. Le reste, réglé une fois pour toutes, se déplie sur place.
private struct ClipboardSettings: View {
    /// Referme le menu avant d'agir.
    let run: (@escaping @MainActor @Sendable () -> Void) -> Void
    @ObservedObject private var settings = Settings.shared
    @State private var showsMore = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            PickerRow(tr("Clicking a clip"), selection: $settings.clipClick) {
                ForEach(ClipClickAction.allCases) { Text($0.label).tag($0) }
            }
            PickerRow(tr("Card size"), selection: $settings.clipCardSize) {
                ForEach(ClipCardSize.allCases) { Text($0.label).tag($0) }
            }
            PickerRow(tr("Keyboard shortcuts"), selection: $settings.quickPasteChoice) {
                ForEach(QuickPasteShortcut.allCases) { Text(tr("%@ and ⌃⌘1…9", $0.label)).tag(Optional($0)) }
                Text(tr("Off")).tag(QuickPasteShortcut?.none)
            }
            SwitchRow(tr("Text shortcuts (;trigger)"), isOn: $settings.textShortcuts)
            if !Paster.isTrusted {
                LinkRow(tr("Allow automatic paste…"), symbol: "lock.open") {
                    Paster.ensureTrusted()
                    Paster.openAccessibilitySettings()
                }
            }
            DisclosureRow(title: tr("More options"), isOpen: showsMore) {
                withAnimation(theme.motion.resize) { showsMore.toggle() }
            }
            if showsMore {
                saved.transition(.asymmetric(insertion: .opacity.animation(theme.motion.pageIn),
                                             removal: .opacity.animation(theme.motion.pageOut)))
            }
            RowDivider()
            LinkRow(tr("Clear history (keep favorites)") + "…", symbol: "trash") {
                run { ClearHistory.ask(.history(keepFavorites: true)) }
            }
            LinkRow(tr("Clear everything, favorites included") + "…", symbol: "trash.fill", destructive: true) {
                run { ClearHistory.ask(.history(keepFavorites: false)) }
            }
            LinkRow(tr("Clear the shelf") + "…", symbol: "photo.on.rectangle") { run { ClearHistory.ask(.shelf) } }
            LinkRow(tr("Clear history and shelf") + "…", symbol: "trash.square", destructive: true) { run { ClearHistory.ask(.both) } }
        }
    }

    private var saved: some View {
        VStack(spacing: 0) {
            SwitchRow(tr("Recognize text in images"), isOn: $settings.clipOCR)
            SwitchRow(tr("Skip images"), isOn: $settings.skipImages)
            SwitchRow(tr("Skip files"), isOn: $settings.skipFiles)
            PickerRow(tr("Maximum size"), selection: $settings.clipMaxMB) {
                ForEach(clipSizeLimits, id: \.self) { mb in Text(mb == 0 ? tr("No limit") : tr("%d MB", mb)).tag(mb) }
            }
            SwitchRow(tr("Show filters"), isOn: $settings.showClipFilters)
        }
        .padding(.leading, Space.m)
    }
}

// MARK: - Sections

enum MenuSection: String, CaseIterable, Identifiable {
    case clipboard, tools, appearance, pomodoro, agents, announcements, behavior
    var id: String { rawValue }

    var title: String {
        switch self {
        case .clipboard: tr("Clipboard")
        case .tools: tr("Tools")
        case .appearance: tr("Opening & appearance")
        case .pomodoro: tr("Pomodoro")
        case .agents: tr("AI agents")
        case .announcements: tr("Announcements")
        case .behavior: tr("Behavior")
        }
    }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .tools: "square.grid.2x2"
        case .appearance: "paintpalette"
        case .pomodoro: "timer"
        case .agents: "sparkle"
        case .announcements: "bell"
        case .behavior: "gearshape"
        }
    }
}

private struct MenuSectionView<Content: View>: View {
    let section: MenuSection
    @Binding var open: MenuSection?
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme

    private var isOpen: Bool { open == section }

    var body: some View {
        VStack(spacing: 0) {
            // Animation explicite : le fond et l'ombre du panneau, hors de cette vue, doivent suivre la hauteur.
            // Dépli sans rebond : la hauteur glisse, le contenu apparaît en fondu une fois la place faite.
            MenuRow(symbol: section.symbol, title: section.title, chevron: isOpen) {
                withAnimation(theme.motion.resize) { open = isOpen ? nil : section }
            }
            .accessibilityValue(isOpen ? tr("Expanded") : tr("Collapsed"))

            if isOpen {
                content()
                    .padding(.horizontal, MenuRow.inset).padding(.top, 2).padding(.bottom, Space.m)
                    .transition(.asymmetric(insertion: .opacity.animation(theme.motion.pageIn),
                                            removal: .opacity.animation(theme.motion.pageOut)))
            }
        }
        .clipped()
    }
}

// MARK: - Pomodoro

private struct MenuPomodoroRow: View {
    @ObservedObject private var timer = PomodoroTimer.shared
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(theme.line, lineWidth: 2.5)
                Circle().trim(from: 0, to: timer.active ? timer.fraction : 0)
                    .stroke(timer.phase.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(theme.motion.gauge, value: timer.active)
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
            if timer.autoStartAt != nil {
                PomodoroTitle(stage: timer.stage, phase: timer.phase).font(.nlAction).lineLimit(1).fixedSize()
            } else {
                Text(timer.clock)
                    .font(.system(size: 15).monospacedDigit()).fixedSize()
                Text(timer.phase.title).font(.nlBody).foregroundStyle(theme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                // Démarrage automatique : l'annuler reste possible d'ici, même si la carte n'a pas pu s'afficher.
                if timer.autoStartAt != nil {
                    ActionButton(title: tr("Not now")) { timer.postpone() }
                } else {
                    MenuIcon(symbol: "arrow.counterclockwise", help: tr("Reset")) { timer.reset() }
                    MenuIcon(symbol: "forward.end", help: tr("Skip to next")) { timer.skip() }
                }
                MenuIcon(symbol: timer.running ? "pause.fill" : "play.fill",
                         help: timer.running ? tr("Pause") : (timer.active ? tr("Resume") : tr("Start"))) { timer.toggle() }
            }
        }
        .padding(.leading, MenuRow.inset).padding(.trailing, 3)
        .frame(height: 36)
        .animation(theme.motion.cardIn, value: timer.phase)
    }
}

// MARK: - Éléments

private struct MenuSeparator: View {
    static let height: CGFloat = 13
    @Environment(\.theme) private var theme
    var body: some View {
        Rectangle().fill(theme.line).frame(height: 1).padding(.horizontal, MenuRow.inset).padding(.vertical, 6)
    }
}

/// Fond d'une ligne survolée, le même dans tout le menu.
private struct RowHighlight: View {
    let on: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        RoundedRectangle(cornerRadius: theme.isGlass ? 10 : 7, style: .continuous).fill(.white.opacity(on ? 0.09 : 0))
    }
}

private struct MenuRow: View {
    static let inset: CGFloat = 10

    let symbol: String
    let title: String
    var detail: String?
    var tint: Color?
    /// Couleur du seul symbole, le titre gardant la sienne.
    var iconTint: Color?
    /// nil : ligne simple. Sinon, section dépliable, ouverte ou non.
    var chevron: Bool?
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(iconTint ?? tint ?? theme.textSecondary).frame(width: 18)
                Text(title).font(.nlAction).foregroundStyle(tint ?? theme.text)
                Spacer(minLength: 0)
                if let detail { Text(detail).font(.nlBody).foregroundStyle(theme.textSecondary) }
                if let chevron {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                        .rotationEffect(.degrees(chevron ? 90 : 0))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, Self.inset)
            .frame(height: 32)
            .background(RowHighlight(on: hover))
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
        .animation(theme.motion.hover, value: hover)
    }
}

private struct MenuIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(hover ? theme.text : theme.textSecondary)
                .contentTransition(theme.motion.reduced ? .identity : .symbolEffect(.replace))
                .frame(width: 30, height: 28)
                .background(RowHighlight(on: hover))
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .help(help)
        .accessibilityLabel(help)
        .onHover { hover = $0 }
        .animation(theme.motion.hover, value: hover)
    }
}

struct SwitchRow: View {
    let title: String
    var symbol: String?
    /// Précision discrète sous le titre.
    var note: String?
    @Binding var isOn: Bool
    @Environment(\.theme) private var theme

    init(_ title: String, symbol: String? = nil, note: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.symbol = symbol
        self.note = note
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(theme.textSecondary).frame(width: 16)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                // L'interrupteur porte déjà ce nom : VoiceOver le lirait deux fois.
                Text(title).font(.nlBody).lineLimit(2).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
                if let note {
                    Text(note).font(.nlMeta).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, note == nil ? 0 : 4)
            .layoutPriority(note == nil ? 0 : 1)   // une précision prend toute la largeur, sur moins de lignes
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(theme.accent)
        }
        .frame(minHeight: 28)
        // L'interrupteur ne fait que 26 × 15 pt : toute la ligne répond au clic.
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }
}

/// Réglages moins courants, repliés dans une section déjà ouverte.
private struct DisclosureRow: View {
    let title: String
    let isOpen: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Text(title).font(.nlBody)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .foregroundStyle(hover ? theme.accent : theme.text)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
        .animation(theme.motion.hover, value: hover)
        .accessibilityValue(isOpen ? tr("Expanded") : tr("Collapsed"))
    }
}

struct PickerRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder let options: () -> Options

    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: @escaping () -> Options) {
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.nlBody).lineLimit(2).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            Spacer(minLength: 8)
            Picker(title, selection: $selection, content: options)
                .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
        }
        .frame(minHeight: 28)
    }
}

/// Anciens multi-clips peut-être sensibles : visible seulement s'il en reste à vérifier.
private struct ReviewRow: View {
    @ObservedObject var store: ClipboardStore
    let action: () -> Void

    var body: some View {
        let n = store.toReview.count
        if n > 0 {
            MenuRow(symbol: "exclamationmark.shield", title: tr("Sensitive multi-clips to review: %d", n),
                    iconTint: Palette.amber, chevron: false, action: action)
        }
    }
}

struct LinkRow: View {
    let title: String
    let symbol: String
    var destructive = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    init(_ title: String, symbol: String, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 11)).frame(width: 16)
                Text(title).font(.nlBody)
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? Palette.coral : (hover ? theme.accent : theme.text))
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
    }
}

/// Entre deux groupes de réglages d'une même section : un blanc suffit.
struct RowDivider: View {
    var body: some View { Color.clear.frame(height: 10) }
}

private struct FooterButton: View {
    static let height: CGFloat = 28
    let title: String
    var detail: String?
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).foregroundStyle(hover ? theme.text : theme.textSecondary)
                if let detail { Text(detail).foregroundStyle(theme.textSecondary) }
            }
            .font(.nlBody)
            .frame(height: Self.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
        .animation(theme.motion.hover, value: hover)
    }
}
