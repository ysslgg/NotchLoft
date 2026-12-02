import AppKit
import SwiftUI

@main
struct NotchLoftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @ObservedObject private var pomodoro = PomodoroTimer.shared

    var body: some Scene {
        MenuBarExtra {
            if settings.enableClipboard {
                Button(tr("Quick paste") + "  " + settings.quickPasteShortcut.label) { QuickPaste.shared.show() }
                Button(tr("Open the library…")) { ClipLibrary.shared.show() }
                Toggle(tr("Pause clipboard capture"), isOn: $settings.pauseCapture)
                Divider()
            }

            Menu {
                Picker(tr("Clicking a clip"), selection: $settings.clipClick) {
                    ForEach(ClipClickAction.allCases) { Text($0.label).tag($0) }
                }
                Picker(tr("Card size"), selection: $settings.clipCardSize) {
                    ForEach(ClipCardSize.allCases) { Text($0.label).tag($0) }
                }
                Toggle(tr("Show filters"), isOn: $settings.showClipFilters)
                Divider()
                Toggle(tr("Keyboard shortcuts (quick paste, ⌃⌘1…9)"), isOn: $settings.clipShortcuts)
                Picker(tr("Quick paste shortcut"), selection: $settings.quickPasteShortcut) {
                    ForEach(QuickPasteShortcut.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.clipShortcuts)
                Toggle(tr("Text shortcuts (;trigger)"), isOn: $settings.textShortcuts)
                Toggle(tr("Recognize text in images (OCR)"), isOn: $settings.clipOCR)
                Divider()
                Text(tr("Rules"))
                Picker(tr("Max size for images and files"), selection: $settings.clipMaxMB) {
                    ForEach(clipSizeLimits, id: \.self) { mb in Text(mb == 0 ? tr("No limit") : "\(mb) MB").tag(mb) }
                }
                Toggle(tr("Skip images"), isOn: $settings.skipImages)
                Toggle(tr("Skip files"), isOn: $settings.skipFiles)
                Divider()
                if !Paster.isTrusted {
                    Button(tr("Allow automatic paste (Accessibility)…")) {
                        Paster.ensureTrusted()
                        Paster.openAccessibilitySettings()
                    }
                }
                Button(tr("Clear history (keep favorites)")) { ToolsHub.shared.clipboard.clearAll() }
                Button(tr("Clear everything, favorites included")) { ToolsHub.shared.clipboard.clearAll(keepFavorites: false) }
            } label: {
                Label(tr("Clipboard"), systemImage: "doc.on.clipboard")
            }

            Menu {
                Toggle(tr("Clipboard"), isOn: $settings.enableClipboard)
                Toggle(tr("Screenshot shelf"), isOn: $settings.enableShelf)
                Toggle(tr("File tray"), isOn: $settings.enableFiles)
                Toggle(tr("File converter"), isOn: $settings.enableConverter)
                Toggle(tr("Battery & system"), isOn: $settings.enableSystem)
                Toggle(tr("Pomodoro"), isOn: $settings.enablePomodoro)

                Button(tr("Retry access to the screenshots folder")) { ToolsHub.shared.shelf.retryAccess() }
            } label: {
                Label(tr("Tools"), systemImage: "square.grid.2x2")
            }

            Menu {
                Picker(tr("Page on open"), selection: $settings.openPage) {
                    Text(tr("Last used")).tag("last")
                    ForEach(NotchPage.enabled) { Text($0.title).tag($0.rawValue) }
                }
                Picker(tr("Selection color"), selection: $settings.accent) {
                    ForEach(AccentChoice.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Label(tr("Opening & appearance"), systemImage: "paintpalette")
            }

            if settings.enablePomodoro {
                Menu {
                    Button(pomodoro.running ? tr("Pause") : (pomodoro.active ? tr("Resume") : tr("Start"))) { pomodoro.toggle() }
                    Button(tr("Skip to next")) { pomodoro.skip() }
                    Button(tr("Reset")) { pomodoro.reset() }
                    Divider()
                    Picker(tr("Focus"), selection: $settings.pomodoroFocus) {
                        ForEach([15, 20, 25, 30, 45, 50, 60], id: \.self) { Text(tr("%d min", $0)).tag($0) }
                    }
                    Picker(tr("Short break"), selection: $settings.pomodoroShortBreak) {
                        ForEach([3, 5, 10, 15], id: \.self) { Text(tr("%d min", $0)).tag($0) }
                    }
                    Picker(tr("Long break"), selection: $settings.pomodoroLongBreak) {
                        ForEach([10, 15, 20, 30], id: \.self) { Text(tr("%d min", $0)).tag($0) }
                    }
                    Picker(tr("Long break every"), selection: $settings.pomodoroLongEvery) {
                        ForEach([2, 3, 4, 5, 6], id: \.self) { Text(tr("%d sessions", $0)).tag($0) }
                    }
                    Toggle(tr("Start the next session automatically"), isOn: $settings.pomodoroAutoStart)
                    Toggle(tr("Sound at the end of a session"), isOn: $settings.pomodoroSound)
                } label: {
                    Label(pomodoro.active ? tr("Pomodoro · %@", pomodoro.clock) : tr("Pomodoro"), systemImage: "timer")
                }
            }

            Menu {
                Toggle(tr("Show announcements"), isOn: $settings.announcements)
                Divider()
                ForEach(AnnouncementKind.allCases) { k in
                    Toggle(k.title, isOn: Binding(get: { settings.announces(k) }, set: { settings.setAnnounces(k, $0) }))
                        .disabled(!settings.announcements)
                }
                Picker(tr("Announce “charged” at"), selection: $settings.fullChargeLevel) {
                    ForEach([80, 85, 90, 95, 100], id: \.self) { Text("\($0) %").tag($0) }
                }
                .disabled(!settings.announcements || !settings.announces(.power))
            } label: {
                Label(tr("Announcements"), systemImage: "bell.badge")
            }

            Menu {
                Toggle(tr("Haptic feedback"), isOn: $settings.haptics)
                Toggle(tr("Animate new screenshots"), isOn: $settings.animateArrivals)
                Toggle(tr("Animate the notch on each copy"), isOn: $settings.animateCopies)
                Toggle(tr("Launch at login"), isOn: $settings.launchAtLogin)
            } label: {
                Label(tr("Behavior"), systemImage: "gearshape")
            }

            Divider()

            if case .available(let version, let url) = updates.state {
                Button(tr("⬆︎ Download version %@", version)) { NSWorkspace.shared.open(url) }
            }
            Menu {
                Button(updates.state == .checking ? tr("Checking…") : tr("Check for updates…")) {
                    updates.check(manual: true)
                }
                .disabled(updates.state == .checking)
                Toggle(tr("Check automatically"), isOn: $settings.autoUpdateCheck)
            } label: {
                Label(tr("Version %@", updates.currentVersion), systemImage: "arrow.triangle.2.circlepath")
            }

            Button(tr("Check permissions…")) { Onboarding.shared.show(page: .permissions) }
            Button(tr("Show the tutorial")) { Onboarding.shared.show(page: .welcome) }
            Divider()
            Picker(tr("Language"), selection: $settings.language) {
                ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
            }
            Divider()
            Button(tr("Quit NotchLoft")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(nsImage: MenuBarIcon.make(badge: updates.hasUpdate))
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: NotchWindowController?
    private var signalSources: [DispatchSourceSignal] = []

    /// Une seule instance à la fois : la plus récente remplace les autres (mise à jour, nouvelle copie).
    /// Deux copies qui se disputent les autorisations macOS (Bureau…) réclamaient la permission en boucle.
    private func replaceOtherInstances() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard !others.isEmpty else { return }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, others.contains(where: { !$0.isTerminated }) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        replaceOtherInstances()
        // Arrêt par `kill` ou fermeture du Moniteur d'activité : on quitte proprement.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }
        NSApp.setActivationPolicy(.accessory)
        controller = NotchWindowController(tools: ToolsHub.shared)
        controller?.start()
        QuickPaste.shared.notch = controller
        ToolsHub.shared.start()
        NativeThumbWatcher.shared.start()
        AnnouncementSources.shared.start()
        PomodoroTimer.shared.runDemoIfRequested()
        // Premier lancement : accueil, tutoriel et autorisations.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Onboarding.shared.showIfNeeded() }
        // Aide aux captures : NOTCHLOFT_LIBRARY_TEST=1 ouvre la bibliothèque sur le premier clip à raccourci.
        if ProcessInfo.processInfo.environment["NOTCHLOFT_LIBRARY_TEST"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let store = ToolsHub.shared.clipboard
                ClipLibrary.shared.show(select: store.items.first { $0.trigger != nil }?.id)
            }
        }
        UpdateChecker.shared.startAutomaticChecks()
    }

    /// Rouvrir l'app (Finder, Spotlight) ouvre la bibliothèque du presse-papiers.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Settings.shared.enableClipboard { ClipLibrary.shared.show() }
        return false
    }
}
