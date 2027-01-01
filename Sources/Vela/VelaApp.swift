import AgentBridge
import AppKit
import SwiftUI

@main
struct VelaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // L'icône de la barre des menus et son panneau sont gérés par MenuPanelController. SwiftUI exige une
        // scène : celle-ci n'est jamais insérée. Une scène Settings vide s'ouvrait toute seule au lancement.
        MenuBarExtra(AppIdentity.name, isInserted: .constant(false)) { EmptyView() }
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
        #if VELA_CANDIDATE
        guard Candidate.prepare() else { exit(0) }
        #else
        guard Takeover.prepare() else { exit(0) }
        #endif
        Settings.shared.appIcon.apply()
        MenuPanelController.shared.install()
        controller = NotchWindowController(tools: ToolsHub.shared)
        controller?.start()
        QuickPaste.shared.notch = controller
        ToolsHub.shared.start()
        NativeThumbWatcher.shared.start()
        AnnouncementSources.shared.start()
        PomodoroTimer.shared.runDemoIfRequested()
        // Premier lancement : accueil, tutoriel et autorisations.
        // Une minuterie plutôt que la file principale : une alerte ouverte depuis cette file la bloquerait, et l'encoche avec.
        Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { _ in
            MainActor.assumeIsolated {
                Takeover.welcomeIfNeeded()
                Onboarding.shared.showIfNeeded()
            }
        }
        // Aide aux captures : VELA_LIBRARY_TEST=1 ouvre la bibliothèque sur le premier clip à raccourci.
        if TestSwitch.value("LIBRARY_TEST") == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let store = ToolsHub.shared.clipboard
                ClipLibrary.shared.show(select: store.items.first { $0.trigger != nil }?.id)
            }
        }
        UpdateChecker.shared.startAutomaticChecks()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Fermée avant d'avoir démarré : arrêter les outils les créerait, avec leurs dossiers.
        guard controller != nil else { return }
        // Ferme et efface le socket : aucun agent n'écrit à une app qui n'est plus là.
        AgentActivity.shared.setEnabled(false)
        AgentQuotaProcess.stopAll()
        // Une conversion en cours ne continue pas sans l'app ; un effacement juste avant de quitter est bien enregistré.
        ToolsHub.shared.converter.cancel()
        ToolsHub.shared.clipboard.flush()
    }

    /// Rouvrir l'app (Finder, Spotlight) ouvre la bibliothèque du presse-papiers.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Settings.shared.enableClipboard { ClipLibrary.shared.show() }
        return false
    }
}
