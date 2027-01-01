#if VELA_CANDIDATE
import AgentBridge
import AppKit

/// Version d'essai personnelle (`CANDIDATE=1 ./build.sh`), à côté de la version installée : identifiant, réglages et données
/// à part, aucune recherche de mise à jour. Ce fichier n'existe pas dans la version distribuée.
@MainActor
enum Candidate {
    /// La version habituelle : Vela, ou NotchLoft tant que Vela n'a pas pris sa suite.
    private static let source: (id: String, folder: URL) = {
        let vela = AppData.support.appendingPathComponent(AppData.publicFolder, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: vela.path) else { return ("io.github.ysslgg.vela", vela) }
        return (Takeover.oldID, AppData.support.appendingPathComponent(AppData.oldFolder, isDirectory: true))
    }()
    private static var publicID: String { TestSwitch.value("CANDIDATE_SOURCE") ?? source.id }
    private static let chosen = "candidateDataChosen"
    private static var observer: NSKeyValueObservation?

    /// Avant tout le reste, puisque le reste lit les données. Faux : l'utilisateur a renoncé.
    static func prepare() -> Bool {
        // Les deux questions qui suivent se posent dans la langue de la version installée.
        let d = UserDefaults.standard
        if d.object(forKey: "language") == nil, let language = d.persistentDomain(forName: publicID)?["language"] { d.set(language, forKey: "language") }
        guard leaveNotchFree(), chooseData() else { return false }
        // Rouvrir la version habituelle suffit pour y revenir : celle-ci lui laisse l'encoche. La liste est observée
        // directement : macOS n'annonce pas le lancement des apps sans icône dans le Dock.
        let publicID = publicID
        observer = NSWorkspace.shared.observe(\.runningApplications, options: [.new]) { _, _ in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: publicID).isEmpty else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }

    /// Deux Vela se disputeraient l'encoche, les captures et les raccourcis.
    private static func leaveNotchFree() -> Bool {
        let running = { NSRunningApplication.runningApplications(withBundleIdentifier: publicID).filter { !$0.isTerminated } }
        guard !running().isEmpty else { return true }
        let a = NSAlert()
        a.messageText = tr("Vela is already open")
        a.informativeText = tr("Only one of them can use the notch. Your usual version will quit; open it again at any time, and this one will quit in turn.")
        a.addButton(withTitle: tr("Quit it and continue"))
        a.addButton(withTitle: tr("Cancel"))
        guard WindowActivation.runAlert(a) == .alertFirstButtonReturn else { return false }
        running().forEach { $0.terminate() }
        // Le temps d'enregistrer son historique ; jamais d'arrêt forcé.
        let deadline = Date() + 8
        while !running().isEmpty, Date() < deadline { RunLoop.current.run(until: Date() + 0.05) }
        guard !running().isEmpty else { return true }
        fail(tr("Vela didn't quit"), tr("Quit it from its menu, then open this version again."))
        return false
    }

    private static func fail(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = WindowActivation.runAlert(a)
    }

    private static func chooseData() -> Bool {
        let d = UserDefaults.standard, source = source.folder
        guard !d.bool(forKey: chosen) else { return true }
        // Un dossier d'essai déjà là est gardé tel quel : rien à copier par-dessus.
        let fm = FileManager.default
        if fm.fileExists(atPath: source.path), !fm.fileExists(atPath: AppData.directory.path) {
            let a = NSAlert()
            a.messageText = tr("Start with a copy of your data?")
            a.informativeText = tr("Your history, favorites, shelf, files and settings will be copied here. The originals are only read. What you do in this trial version won't appear in your usual one.")
            a.addButton(withTitle: tr("Copy my data"))
            a.addButton(withTitle: tr("Start from scratch"))
            a.addButton(withTitle: tr("Cancel"))
            switch WindowActivation.runAlert(a) {
            case .alertFirstButtonReturn:
                do { try CandidateCopy.run(from: source, to: AppData.directory, domain: publicID, into: d) } catch {
                    fail(tr("The copy failed"), error.localizedDescription)
                    return false
                }
            case .alertSecondButtonReturn: break
            default: return false
            }
        }
        d.set(true, forKey: chosen)
        return true
    }
}

enum CandidateCopy {
    /// Propres à une app en marche : rien à reprendre.
    private static let skipped: Set<String> = ["Agents", "Quotas"]

    /// Copie à côté, puis met en place d'un coup : une copie interrompue ne laisse pas un demi-historique. Ne remplace rien.
    static func run(from source: URL, to target: URL, domain: String, into d: UserDefaults) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else { throw CocoaError(.fileWriteFileExists) }
        let fresh = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        do {
            for name in try fm.contentsOfDirectory(atPath: source.path) where !skipped.contains(name) {
                try fm.copyItem(at: source.appendingPathComponent(name), to: fresh.appendingPathComponent(name))
            }
            try fm.moveItem(at: fresh, to: target)
        } catch {
            try? fm.removeItem(at: fresh)
            throw error
        }
        for (k, v) in d.persistentDomain(forName: domain) ?? [:] { d.set(v, forKey: k) }
    }
}
#endif
