import AgentBridge
import AppKit

/// Vela prend la suite de NotchLoft, son nom jusqu'à la 4.0.0. Pour macOS, ce sont deux apps : au premier lancement, les
/// données et les réglages sont repris avant que quoi que ce soit ne les lise.
@MainActor
enum Takeover {
    nonisolated static let oldID = TestSwitch.value("TAKEOVER_SOURCE") ?? "com.notchloft.app"
    private static var observer: NSKeyValueObservation?
    private static var justDone = false

    /// Faux : mieux vaut ne pas démarrer que montrer un historique vide.
    static func prepare() -> Bool {
        guard quitOld() else {
            alert(tr("NotchLoft is still open"), tr("Quit it from its menu, then open Vela again."))
            return false
        }
        do { justDone = try TakeoverMove.run(support: AppData.support, domain: oldID, into: .standard) } catch {
            alert(tr("Vela couldn't take over from NotchLoft"), tr("Nothing was lost: your data is still in NotchLoft.") + "\n\n" + error.localizedDescription)
            return false
        }
        // Les deux écriraient dans le même historique. La liste est observée directement : macOS n'annonce pas le
        // lancement des apps sans icône dans le Dock.
        observer = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { _, _ in
            NSRunningApplication.runningApplications(withBundleIdentifier: oldID).forEach { $0.terminate() }
        }
        return true
    }

    /// Le temps d'enregistrer son historique ; jamais d'arrêt forcé.
    private static func quitOld() -> Bool {
        let running = { NSRunningApplication.runningApplications(withBundleIdentifier: oldID).filter { !$0.isTerminated } }
        running().forEach { $0.terminate() }
        let deadline = Date() + 8
        while !running().isEmpty, Date() < deadline { RunLoop.current.run(until: Date() + 0.05) }
        return running().isEmpty
    }

    /// Une seule fois, juste après la reprise.
    static func welcomeIfNeeded() {
        guard justDone else { return }
        justDone = false
        let old = oldApps()
        let a = NSAlert()
        a.messageText = tr("NotchLoft is now Vela")
        a.informativeText = tr("Your history, favorites, files and settings are all here. macOS sees Vela as a new app, so it will ask for its permissions again. If NotchLoft opened at login, turn that on again in Vela.")
        guard !old.isEmpty else {
            _ = WindowActivation.runAlert(a)
            return
        }
        a.informativeText += "\n\n" + tr("You no longer need the NotchLoft app. Your data stays if you move it to the Trash.")
        a.addButton(withTitle: tr("Move NotchLoft to the Trash"))
        a.addButton(withTitle: tr("Keep it"))
        guard WindowActivation.runAlert(a) == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.recycle(old) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async {
                // macOS peut réserver ce geste à l'utilisateur.
                alert(tr("macOS didn't let Vela move NotchLoft"), tr("Drag it to the Trash yourself: Finder is about to show it."))
                NSWorkspace.shared.activateFileViewerSelecting(old)
            }
        }
    }

    /// Seulement dans les dossiers Applications : une copie rangée ailleurs l'a été exprès.
    private static func oldApps() -> [URL] {
        FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .map { $0.appendingPathComponent("NotchLoft.app") }
            .filter { Bundle(url: $0)?.bundleIdentifier == oldID }
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = WindowActivation.runAlert(a)
    }
}

enum TakeoverMove {
    static let done = "tookOverNotchLoft"
    private static let renamed = ["NSWindow Frame NotchLoftLibrary": "NSWindow Frame VelaLibrary"]

    /// Vrai si des données ou des réglages ont été repris. Le dossier est renommé d'un coup : il n'est jamais à moitié
    /// déplacé, et l'historique n'existe pas en double. Un lien reste à l'ancienne place : les agents déjà connectés y
    /// trouvent leur programme, et NotchLoft 4.0.0 ses données si l'utilisateur y revient.
    static func run(support: URL, domain: String, into d: UserDefaults) throws -> Bool {
        guard !d.bool(forKey: done) else { return false }
        let fm = FileManager.default
        let old = support.appendingPathComponent(AppData.oldFolder), new = support.appendingPathComponent(AppData.folder)
        let settings = d.persistentDomain(forName: domain) ?? [:]
        // Sans suivre les liens. Un dossier Vela déjà là est gardé tel quel : rien n'est repris par-dessus.
        let exists = { (u: URL) in (try? fm.attributesOfItem(atPath: u.path)) != nil }
        guard !exists(new), exists(old) || !settings.isEmpty else {
            d.set(true, forKey: done)
            return false
        }
        // Les réglages d'abord : si la suite échoue, tout recommence au prochain lancement.
        for (k, v) in settings { d.set(v, forKey: renamed[k] ?? k) }
        if exists(old) {
            try fm.moveItem(at: old, to: new)
            try? fm.createSymbolicLink(atPath: old.path, withDestinationPath: AppData.folder)
        }
        d.set(true, forKey: done)
        return true
    }
}
