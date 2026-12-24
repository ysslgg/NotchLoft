import AppKit
import SwiftUI

// Menu de la barre des menus, sous forme de panneau : actions rapides en tuiles, Pomodoro en direct, puis les
// réglages rangés en sections dépliables (une seule ouverte à la fois). Aucun sous-menu en cascade : les
// listes de choix s'ouvrent sur place.

struct MenuPanel: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var section: MenuSection?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if settings.enableClipboard { quickActions }
            ReviewRow(store: ToolsHub.shared.clipboard) { run { ClipLibrary.shared.show(review: true) } }
            if settings.enablePomodoro { MenuPomodoroCard() }
            VStack(spacing: 4) {
                ForEach(MenuSection.allCases.filter { $0 != .pomodoro || settings.enablePomodoro }) { s in
                    MenuSectionView(section: s, open: $section) { content(for: s) }
                }
            }
            footer
        }
        .padding(14)
        .frame(width: MenuPanelController.width)
        .fixedSize(horizontal: false, vertical: true)
        .focusEffectDisabled()
        .id(settings.language.rawValue)
    }

    /// Referme le panneau puis ouvre une autre fenêtre (collage rapide, bibliothèque, accueil…), une fois le
    /// panneau parti pour qu'elle ne se referme pas aussitôt.
    private func run(_ action: @escaping () -> Void) {
        MenuPanelController.shared.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: action)
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("NotchLoft").font(.system(size: 14, weight: .semibold))
                Text(tr("Version %@", updates.currentVersion))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if case .available(let version, let url) = updates.state {
                Button { run { NSWorkspace.shared.open(url) } } label: {
                    Label(version, systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).frame(height: 24)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help(tr("⬆︎ Download version %@", version))
            }
        }
    }

    // MARK: Actions rapides

    private var quickActions: some View {
        HStack(spacing: 8) {
            ActionTile(symbol: "keyboard", title: tr("Quick paste"), detail: settings.quickPasteShortcut.label) {
                run { QuickPaste.shared.show() }
            }
            ActionTile(symbol: "books.vertical", title: tr("Library"), detail: nil) {
                run { ClipLibrary.shared.show() }
            }
            ActionTile(symbol: settings.pauseCapture ? "play.fill" : "pause.fill",
                       title: settings.pauseCapture ? tr("Resume") : tr("Pause"),
                       detail: settings.pauseCapture ? tr("Capture paused") : tr("Capture on"),
                       highlighted: settings.pauseCapture) {
                settings.pauseCapture.toggle()
            }
        }
    }

    // MARK: Sections

    @ViewBuilder private func content(for s: MenuSection) -> some View {
        switch s {
        case .clipboard: clipboardSection
        case .tools: toolsSection
        case .appearance: appearanceSection
        case .pomodoro: pomodoroSection
        case .announcements: announcementsSection
        case .behavior: behaviorSection
        }
    }

    private var clipboardSection: some View {
        VStack(spacing: 0) {
            PickerRow(tr("Clicking a clip"), selection: $settings.clipClick) {
                ForEach(ClipClickAction.allCases) { Text($0.label).tag($0) }
            }
            PickerRow(tr("Card size"), selection: $settings.clipCardSize) {
                ForEach(ClipCardSize.allCases) { Text($0.label).tag($0) }
            }
            SwitchRow(tr("Show filters"), isOn: $settings.showClipFilters)
            RowDivider()
            SwitchRow(tr("Keyboard shortcuts (quick paste, ⌃⌘1…9)"), isOn: $settings.clipShortcuts)
            PickerRow(tr("Quick paste shortcut"), selection: $settings.quickPasteShortcut) {
                ForEach(QuickPasteShortcut.allCases) { Text($0.label).tag($0) }
            }
            .disabled(!settings.clipShortcuts)
            SwitchRow(tr("Text shortcuts (;trigger)"), isOn: $settings.textShortcuts)
            SwitchRow(tr("Recognize text in images (OCR)"), isOn: $settings.clipOCR)
            RowDivider()
            PickerRow(tr("Max size for images and files"), selection: $settings.clipMaxMB) {
                ForEach(clipSizeLimits, id: \.self) { mb in Text(mb == 0 ? tr("No limit") : "\(mb) MB").tag(mb) }
            }
            SwitchRow(tr("Skip images"), isOn: $settings.skipImages)
            SwitchRow(tr("Skip files"), isOn: $settings.skipFiles)
            RowDivider()
            if !Paster.isTrusted {
                LinkRow(tr("Allow automatic paste (Accessibility)…"), symbol: "lock.open") {
                    Paster.ensureTrusted()
                    Paster.openAccessibilitySettings()
                }
            }
            LinkRow(tr("Clear history (keep favorites)"), symbol: "trash") {
                ToolsHub.shared.clipboard.clearAll()
            }
            LinkRow(tr("Clear everything, favorites included"), symbol: "trash.fill", destructive: true) {
                ToolsHub.shared.clipboard.clearAll(keepFavorites: false)
            }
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
            PickerRow(tr("Page on open"), selection: $settings.openPage) {
                Text(tr("Last used")).tag("last")
                ForEach(NotchPage.enabled) { Text($0.title).tag($0.rawValue) }
            }
            HStack {
                Text(tr("Selection color")).font(.system(size: 12))
                Spacer(minLength: 8)
                HStack(spacing: 7) {
                    ForEach(AccentChoice.allCases) { c in
                        Button { settings.accent = c } label: {
                            Circle().fill(c.color).frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
                                .padding(2.5)
                                .overlay(Circle().strokeBorder(settings.accent == c ? Color.primary.opacity(0.7) : .clear,
                                                               lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                        .help(c.label)
                    }
                }
            }
            .frame(minHeight: 30)
            HStack {
                Text(tr("Language")).font(.system(size: 12))
                Spacer(minLength: 8)
                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            .frame(minHeight: 30)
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
            ForEach(AnnouncementKind.allCases) { k in
                SwitchRow(k.title, isOn: Binding(get: { settings.announces(k) }, set: { settings.setAnnounces(k, $0) }))
                    .disabled(!settings.announcements)
            }
            PickerRow(tr("Announce “charged” at"), selection: $settings.fullChargeLevel) {
                ForEach([80, 85, 90, 95, 100], id: \.self) { Text("\($0) %").tag($0) }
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
            RowDivider()
            SwitchRow(tr("Check for updates automatically"), isOn: $settings.autoUpdateCheck)
            LinkRow(updates.state == .checking ? tr("Checking…") : tr("Check for updates…"),
                    symbol: "arrow.triangle.2.circlepath") {
                updates.check(manual: true)
            }
            .disabled(updates.state == .checking)
        }
    }

    // MARK: Pied

    private var footer: some View {
        HStack(spacing: 6) {
            FooterButton(symbol: "checkmark.shield", title: tr("Permissions")) {
                run { Onboarding.shared.show(page: .permissions) }
            }
            FooterButton(symbol: "sparkles", title: tr("Tutorial")) {
                run { Onboarding.shared.show(page: .welcome) }
            }
            Spacer(minLength: 0)
            Button { NSApp.terminate(nil) } label: {
                HStack(spacing: 4) {
                    Text(tr("Quit"))
                    Text("⌘Q").foregroundStyle(.secondary)
                }
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
    }
}

// MARK: - Sections

enum MenuSection: String, CaseIterable, Identifiable {
    case clipboard, tools, appearance, pomodoro, announcements, behavior
    var id: String { rawValue }

    var title: String {
        switch self {
        case .clipboard: tr("Clipboard")
        case .tools: tr("Tools")
        case .appearance: tr("Opening & appearance")
        case .pomodoro: tr("Pomodoro")
        case .announcements: tr("Announcements")
        case .behavior: tr("Behavior")
        }
    }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard.fill"
        case .tools: "square.grid.2x2.fill"
        case .appearance: "paintpalette.fill"
        case .pomodoro: "timer"
        case .announcements: "bell.badge.fill"
        case .behavior: "gearshape.fill"
        }
    }

    /// Couleur de la pastille, comme dans les Réglages Système.
    var tint: Color {
        switch self {
        case .clipboard: Color(red: 0.2, green: 0.5, blue: 1)
        case .tools: Color(red: 0.45, green: 0.45, blue: 0.5)
        case .appearance: Color(red: 0.95, green: 0.35, blue: 0.55)
        case .pomodoro: PomodoroPhase.focus.color
        case .announcements: Color(red: 1, green: 0.6, blue: 0.1)
        case .behavior: Color(red: 0.55, green: 0.55, blue: 0.6)
        }
    }
}

private struct MenuSectionView<Content: View>: View {
    let section: MenuSection
    @Binding var open: MenuSection?
    @ViewBuilder let content: () -> Content
    @State private var hover = false

    private var isOpen: Bool { open == section }

    var body: some View {
        VStack(spacing: 0) {
            // Animation explicite : le fond et l'ombre du panneau, hors de cette vue, doivent suivre la hauteur.
            // Dépli sans rebond : la hauteur glisse, le contenu apparaît en fondu une fois la place faite.
            Button { withAnimation(.smooth(duration: 0.3)) { open = isOpen ? nil : section } } label: {
                HStack(spacing: 10) {
                    Image(systemName: section.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(section.tint.gradient))
                    Text(section.title).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .padding(.horizontal, 8).frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                content()
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.08)),
                                            removal: .opacity.animation(.easeIn(duration: 0.1))))
            }
        }
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(.primary.opacity(isOpen ? 0.06 : (hover ? 0.045 : 0))))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

// MARK: - Pomodoro

private struct MenuPomodoroCard: View {
    @ObservedObject private var timer = PomodoroTimer.shared

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(.primary.opacity(0.1), lineWidth: 3.5)
                Circle().trim(from: 0, to: timer.active ? timer.fraction : 0)
                    .stroke(timer.phase.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.3), value: timer.fraction)
                Image(systemName: timer.phase.symbol)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(timer.phase.color)
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 0) {
                Text(timer.clock)
                    .font(.system(size: 20, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.smooth(duration: 0.3), value: timer.clock)
                Text(timer.phase.title + " · " + (timer.running ? tr("running") : (timer.active ? tr("paused") : tr("ready"))))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                RoundIcon(symbol: "arrow.counterclockwise", help: tr("Reset")) { timer.reset() }
                RoundIcon(symbol: "forward.end.fill", help: tr("Skip to next")) { timer.skip() }
                Button { timer.toggle() } label: {
                    Image(systemName: timer.running ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(timer.phase.color.gradient))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .help(timer.running ? tr("Pause") : (timer.active ? tr("Resume") : tr("Start")))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(timer.phase.color.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(timer.phase.color.opacity(0.25), lineWidth: 0.5))
        .animation(.easeInOut(duration: 0.3), value: timer.phase)
    }
}

// MARK: - Éléments

private struct ActionTile: View {
    let symbol: String
    let title: String
    let detail: String?
    var highlighted = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(highlighted ? Color.orange : Color.accentColor)
                    .frame(height: 18)
                    .contentTransition(.symbolEffect(.replace))
                Text(title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(detail ?? " ").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(hover ? 0.1 : 0.06)))
            .scaleEffect(hover ? 1.02 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hover)
    }
}

private struct RoundIcon: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.primary.opacity(hover ? 0.14 : 0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

private struct SwitchRow: View {
    let title: String
    var symbol: String?
    /// Précision discrète sous le titre.
    var note: String?
    @Binding var isOn: Bool

    init(_ title: String, symbol: String? = nil, note: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.symbol = symbol
        self.note = note
        _isOn = isOn
    }

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, note == nil ? 0 : 4)
            .layoutPriority(note == nil ? 0 : 1)   // une précision prend toute la largeur, sur moins de lignes
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .frame(minHeight: 28)
    }
}

private struct PickerRow<Value: Hashable, Options: View>: View {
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
            Text(title).font(.system(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Picker("", selection: $selection, content: options)
                .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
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
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                    Text(tr("Sensitive multi-clips to review: %d", n)).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.orange.opacity(0.14)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct LinkRow: View {
    let title: String
    let symbol: String
    var destructive = false
    let action: () -> Void
    @State private var hover = false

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
                Text(title).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive ? Color.red : (hover ? Color.accentColor : Color.primary))
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct RowDivider: View {
    var body: some View { Divider().padding(.vertical, 4) }
}

private struct FooterButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(.primary.opacity(hover ? 0.12 : 0.07)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

