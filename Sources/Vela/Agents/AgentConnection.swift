import AgentBridge
import AppKit

// Relie un agent à Vela, et défait tout. Trois règles :
// - rien n'est modifié sans une demande explicite de l'utilisateur ;
// - aucun fichier de réglages existant n'est lu ni réécrit par Vela : on n'ajoute et on ne retire que nos propres fichiers ;
// - ce qui n'est pas à nous, ou a été ajouté depuis, reste en place.
//
// Claude Code : un plugin posé dans son dossier de plugins personnels. Rien d'autre à changer.
// Codex : un plugin aussi, mais déclaré dans config.toml. C'est la commande officielle `codex plugin` qui s'en charge.

enum AgentLinkState: Equatable, Sendable {
    case agentMissing
    case disconnected
    case connected
    /// Nos fichiers sont incomplets, modifiés, ou d'une autre version.
    case damaged
    /// L'emplacement est pris par autre chose : on n'y touche pas.
    case occupied
}

enum AgentLinkError: Error, Equatable {
    case agentMissing, occupied
    /// Le programme intermédiaire manque dans l'app.
    case helperMissing
    /// Codex a refusé la commande : version trop ancienne, ou réglages qu'il n'arrive pas à lire.
    case refused
    case system
}

/// Où se trouve chaque chose. Valeur pure : les tests lui donnent un dossier personnel jetable.
struct AgentConnection: Sendable {
    static let version = "1.0.0"

    /// Les noms de nos fichiers. « vela » tout court est déjà pris par d'autres outils pour agents.
    struct Naming: Sendable {
        let plugin: String, author: String, helper: String
        static let current = Naming(plugin: "vela-notch", author: "Vela", helper: "vela-hook")
        /// Jusqu'à la 4.0.0. Un agent connecté alors le reste, sans rien changer chez lui ; le déconnecter ou le reconnecter retire ces fichiers.
        static let old = Naming(plugin: "notchloft", author: "NotchLoft", helper: "notchloft-hook")
    }

    let home: URL
    let support: URL
    /// Programme intermédiaire livré avec l'app.
    let bundledHelper: URL?
    let claudePrograms: [URL]
    let codexPrograms: [URL]
    var naming = Naming.current
    /// Le dossier des agents, à son adresse du temps de NotchLoft : elle est écrite dans les plugins d'alors.
    var oldSupport: URL?

    private var previous: AgentConnection? {
        oldSupport.map {
            AgentConnection(home: home, support: $0, bundledHelper: bundledHelper, claudePrograms: claudePrograms, codexPrograms: codexPrograms, naming: .old)
        }
    }

    /// Copie stable, hors de l'app : déplacer ou mettre à jour Vela ne change rien pour les agents.
    var helper: URL { support.appendingPathComponent(naming.helper) }
    private var claude: URL { home.appendingPathComponent(".claude/skills/\(naming.plugin)", isDirectory: true) }
    private var market: URL { support.appendingPathComponent("codex", isDirectory: true) }
    private var codexHome: URL { home.appendingPathComponent(".codex", isDirectory: true) }
    private var codexCache: URL { codexHome.appendingPathComponent("plugins/cache/\(naming.plugin)", isDirectory: true) }
    var backup: URL { support.appendingPathComponent("Backups/codex-config.toml") }

    /// Codex laisse parfois ses dossiers vides derrière lui : seule une version présente compte.
    private var codexHasPlugin: Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: codexCache.appendingPathComponent(naming.plugin).path)) ?? []).isEmpty
    }

    private var codexProgram: URL? { codexPrograms.first { FileManager.default.isExecutableFile(atPath: $0.path) } }

    // MARK: État

    func state(of p: AgentProviderID) -> AgentLinkState {
        let now = ownState(of: p)
        return now == .disconnected ? previous?.linkedState(of: p) ?? now : now
    }

    /// L'état, seulement si nos fichiers sont là.
    private func linkedState(of p: AgentProviderID) -> AgentLinkState? {
        let s = ownState(of: p)
        return s == .connected || s == .damaged ? s : nil
    }

    private func ownState(of p: AgentProviderID) -> AgentLinkState {
        let folder: PluginFolder
        switch p {
        case .claudeCode:
            folder = claudeFolder
            if folder.isAbsent {
                let present = exists(home.appendingPathComponent(".claude")) || claudePrograms.contains { exists($0) }
                return present ? .disconnected : .agentMissing
            }
        case .codex:
            guard codexProgram != nil else { return .agentMissing }
            folder = codexInstalled
            if !codexHasPlugin { return .disconnected }
        }
        guard folder.isOurs else { return .occupied }
        return folder.isIntact && exists(helper) ? .connected : .damaged
    }

    // MARK: Relier

    /// Relier et réparer sont la même chose : le résultat ne dépend pas de l'état de départ.
    func connect(_ p: AgentProviderID) async throws {
        switch state(of: p) {
        case .agentMissing: throw AgentLinkError.agentMissing
        case .occupied: throw AgentLinkError.occupied
        default: break
        }
        if let previous, previous.linkedState(of: p) != nil { try await previous.disconnect(p) }
        try installHelper()
        do {
            switch p {
            case .claudeCode: try claudeFolder.write()
            case .codex: try await connectCodex()
            }
        } catch {
            removeUnused()
            throw error as? AgentLinkError ?? .system
        }
    }

    private func connectCodex() async throws {
        try backUpCodexSettings()
        try marketFolder.write()
        let m = market.appendingPathComponent(".agents/plugins/marketplace.json")
        do {
            try FileManager.default.createDirectory(at: m.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Self.data(codexMarket).write(to: m, options: .atomic)
        } catch { throw AgentLinkError.system }
        // Une version précédente garderait ses fichiers : on repart d'une copie neuve.
        if codexHasPlugin { _ = await codex("remove", pluginID) }
        guard await codex("marketplace", "add", market.path), await codex("add", pluginID), codexInstalled.isIntact else {
            _ = await codex("remove", pluginID)
            _ = await codex("marketplace", "remove", naming.plugin)
            throw AgentLinkError.refused
        }
    }

    /// Copie privée, au cas où. Son contenu n'est ni lu ni affiché, et elle disparaît avec la connexion.
    private func backUpCodexSettings() throws {
        let source = codexHome.appendingPathComponent("config.toml"), folder = backup.deletingLastPathComponent()
        guard exists(source), !exists(backup) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try Data(contentsOf: source)
            guard FileManager.default.createFile(atPath: backup.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw AgentLinkError.system }
        } catch { throw AgentLinkError.system }
    }

    // MARK: Délier

    func disconnect(_ p: AgentProviderID) async throws {
        if let previous, previous.linkedState(of: p) != nil {
            try await previous.disconnect(p)
            if ownState(of: p) == .disconnected { return }
        }
        switch p {
        case .claudeCode:
            guard !claudeFolder.isAbsent else { break }
            guard claudeFolder.isOurs else { throw AgentLinkError.occupied }
            try claudeFolder.remove()
        case .codex:
            if codexHasPlugin || exists(market) {
                guard codexProgram != nil else { throw AgentLinkError.agentMissing }
                let removed = await codex("remove", pluginID)
                let forgotten = await codex("marketplace", "remove", naming.plugin)
                guard removed, forgotten, !codexHasPlugin else { throw AgentLinkError.refused }
                try? FileManager.default.removeItem(at: market)
                // Codex laisse deux dossiers vides à notre nom. rmdir ne retire rien d'autre.
                rmdir(codexCache.appendingPathComponent(naming.plugin).path)
                rmdir(codexCache.path)
            }
            try? FileManager.default.removeItem(at: backup.deletingLastPathComponent())
        }
        removeUnused()
    }

    /// Plus aucun agent relié : le programme intermédiaire n'a plus de raison d'être.
    private func removeUnused() {
        guard claudeFolder.isAbsent || !claudeFolder.isOurs, !codexHasPlugin else { return }
        try? FileManager.default.removeItem(at: helper)
    }

    // MARK: Programme intermédiaire

    private func installHelper() throws {
        guard let source = bundledHelper, let data = try? Data(contentsOf: source) else { throw AgentLinkError.helperMissing }
        if (try? Data(contentsOf: helper)) == data, FileManager.default.isExecutableFile(atPath: helper.path) { return }
        do {
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // Écrit à côté puis échangé d'un coup : un agent ne peut pas lancer un programme à moitié copié.
            // Recopier les octets laisse aussi de côté la mise en quarantaine éventuelle de l'app téléchargée.
            let fresh = support.appendingPathComponent(".\(naming.helper)-\(UUID().uuidString)")
            guard FileManager.default.createFile(atPath: fresh.path, contents: data, attributes: [.posixPermissions: 0o700]) else { throw AgentLinkError.system }
            guard rename(fresh.path, helper.path) == 0 else {
                try? FileManager.default.removeItem(at: fresh)
                throw AgentLinkError.system
            }
        } catch { throw AgentLinkError.system }
    }

    /// Après une mise à jour de Vela : la copie suit la version livrée. Sans agent relié, ne fait rien.
    func refreshHelper() {
        previous?.refreshHelper()
        guard exists(helper) else { return }
        try? installHelper()
    }

    enum Check: Equatable, Sendable { case ok, helperFails, notListening }

    /// Le programme démarre-t-il, et Vela l'entend-il ?
    func check() async -> Check {
        guard exists(helper) else { return await previous?.check() ?? .helperFails }
        switch await Self.run(helper, ["--check"], environment: ["HOME": home.path, "CFFIXED_USER_HOME": home.path], timeout: 5) {
        case 0: return .ok
        case 1: return .notListening
        default: return .helperFails
        }
    }

    // MARK: Contenu des plugins

    private var pluginID: String { "\(naming.plugin)@\(naming.plugin)" }
    private static let about = "Tells Vela, on this Mac only, when the agent works, waits for you or finishes. Remove it from Vela's settings."

    /// Quoi qu'il arrive au programme (absent, bloqué, en panne), la commande réussit et n'affiche rien : l'agent n'en sait rien.
    private func command(_ p: AgentProviderID) -> String {
        "'\(helper.path.replacingOccurrences(of: "'", with: "'\\''"))' \(p.rawValue) 2>/dev/null; exit 0"
    }

    /// Les seuls événements utiles, pour lancer le programme le moins souvent possible.
    /// Ne jamais nommer ExitPlanMode ici : Claude Code change alors le comportement de `/plan`.
    private static let claudeEvents: [(String, String?)] = [
        ("SessionStart", "startup|resume|clear|fork"), ("UserPromptSubmit", nil), ("PermissionRequest", nil), ("PostToolUse", nil), ("PostToolUseFailure", nil),
        ("Elicitation", nil), ("ElicitationResult", nil),
        ("Notification", "permission_prompt|idle_prompt|elicitation_dialog|elicitation_url_dialog|elicitation_response|elicitation_complete|quota_auto_resume_fired"),
        ("Stop", nil), ("StopFailure", nil), ("Interrupt", nil), ("SessionEnd", nil),
    ]
    private static let codexEvents: [(String, String?)] = [
        ("SessionStart", nil), ("UserPromptSubmit", nil), ("PreToolUse", "^\(CodexAgent.question)$"), ("PermissionRequest", nil), ("PostToolUse", nil),
        ("PreModelRequest", nil), ("PostModelRequest", nil), ("Stop", nil), ("Interrupt", nil), ("SessionEnd", nil),
    ]

    private func hooks(_ p: AgentProviderID) -> [String: Any] {
        let events = p == .codex ? Self.codexEvents : Self.claudeEvents
        return ["hooks": Dictionary(uniqueKeysWithValues: events.map { name, matcher in
            var group: [String: Any] = ["hooks": [["type": "command", "command": command(p), "timeout": 3] as [String: Any]]]
            group["matcher"] = matcher
            return (name, [group])
        })]
    }

    // C'est à son nom et à son auteur que l'app reconnaît un plugin à elle.
    private var claudeFolder: PluginFolder {
        PluginFolder(root: claude, naming: naming, manifest: ".claude-plugin/plugin.json", files: [
            "hooks/hooks.json": hooks(.claudeCode),
            ".claude-plugin/plugin.json": ["name": naming.plugin, "version": Self.version, "description": Self.about, "author": ["name": naming.author]],
        ])
    }

    private func codexFolder(_ root: URL) -> PluginFolder {
        PluginFolder(root: root, naming: naming, manifest: ".codex-plugin/plugin.json", files: [
            "hooks/hooks.json": hooks(.codex),
            ".codex-plugin/plugin.json": ["name": naming.plugin, "version": Self.version, "description": Self.about, "author": ["name": naming.author], "hooks": "./hooks/hooks.json"],
        ])
    }

    private var marketFolder: PluginFolder { codexFolder(market.appendingPathComponent("plugins/\(naming.plugin)", isDirectory: true)) }
    /// La copie que Codex utilise vraiment.
    private var codexInstalled: PluginFolder { codexFolder(codexCache.appendingPathComponent("\(naming.plugin)/\(Self.version)", isDirectory: true)) }

    private var codexMarket: [String: Any] { ["name": naming.plugin, "plugins": [[
        "name": naming.plugin, "category": "Productivity", "source": ["source": "local", "path": "./plugins/\(naming.plugin)"],
        "policy": ["installation": "AVAILABLE", "authentication": "ON_INSTALL"],
    ] as [String: Any]]] }

    fileprivate static func data(_ o: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: Outils

    private func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

    /// `codex plugin …`, sans terminal ni saisie. Sa sortie n'est pas lue.
    private func codex(_ arguments: String...) async -> Bool {
        guard let program = codexProgram else { return false }
        let env = ["HOME": home.path, "CODEX_HOME": codexHome.path, "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": NSTemporaryDirectory()]
        return await Self.run(program, ["plugin"] + arguments, environment: env, timeout: 20) == 0
    }

    /// Code de sortie, ou nil si le programme n'a pas démarré ou n'a pas fini à temps.
    private static func run(_ program: URL, _ arguments: [String], environment: [String: String], timeout: TimeInterval) async -> Int32? {
        let p = Process()
        (p.executableURL, p.arguments, p.environment) = (program, arguments, environment)
        p.currentDirectoryURL = URL(fileURLWithPath: "/")
        (p.standardInput, p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        return await withCheckedContinuation { done in
            p.terminationHandler = { done.resume(returning: $0.terminationReason == .exit ? $0.terminationStatus : nil) }
            do { try p.run() } catch {
                p.terminationHandler = nil
                return done.resume(returning: nil)
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        }
    }
}

extension AgentConnection {
    private static var userHome: URL {
        #if DEBUG
        // Aide aux essais : VELA_AGENT_HOME relie les agents d'un autre dossier personnel que celui, isolé, de l'app essayée.
        if let h = ProcessInfo.processInfo.environment["VELA_AGENT_HOME"] { return URL(fileURLWithPath: h, isDirectory: true) }
        #endif
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    static var liveSupport: URL {
        #if DEBUG
        if ProcessInfo.processInfo.environment["VELA_AGENT_HOME"] != nil {
            return userHome.appendingPathComponent("Library/Application Support/\(AppData.folder)/Agents", isDirectory: true)
        }
        #endif
        return AgentSocketPath.defaultDirectory
    }

    /// Les emplacements de cette app, sur ce Mac.
    static var live: AgentConnection {
        let home = userHome, local = home.appendingPathComponent(".local/bin")
        let folders = [local, URL(fileURLWithPath: "/opt/homebrew/bin"), URL(fileURLWithPath: "/usr/local/bin")]
        let apps = [NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")].compactMap { $0 }
        let codexApps = [NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex")].compactMap { $0 }
        return AgentConnection(
            home: home, support: liveSupport,
            bundledHelper: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/vela-hook"),
            claudePrograms: folders.map { $0.appendingPathComponent("claude") } + apps,
            codexPrograms: codexApps.flatMap { a in
                ["codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"].map { a.appendingPathComponent("Contents/Resources/\($0)") }
            } + folders.map { $0.appendingPathComponent("codex") },
            oldSupport: liveSupport.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("\(AppData.oldFolder)/Agents", isDirectory: true))
    }
}

/// Un dossier de plugin écrit par Vela : quelques fichiers JSON connus d'avance.
private struct PluginFolder {
    let root: URL
    let naming: AgentConnection.Naming
    let manifest: String
    let files: [String: [String: Any]]

    private var fm: FileManager { .default }
    private func url(_ f: String) -> URL { root.appendingPathComponent(f) }
    private func json(_ f: String) -> [String: Any]? {
        (try? Data(contentsOf: url(f))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    /// Sans suivre les liens : un lien cassé occupe aussi la place.
    private var type: FileAttributeType? { (try? fm.attributesOfItem(atPath: root.path))?[.type] as? FileAttributeType }

    var isAbsent: Bool { type == nil }

    /// Un vrai dossier dont le manifeste porte notre nom, ou qui ne contient rien d'autre que nos fichiers.
    var isOurs: Bool {
        guard type == .typeDirectory else { return isAbsent }
        if fm.fileExists(atPath: url(manifest).path) {
            return json(manifest).map { $0["name"] as? String == naming.plugin && ($0["author"] as? [String: Any])?["name"] as? String == naming.author } ?? false
        }
        let folders = Set(files.keys.map { ($0 as NSString).deletingLastPathComponent })
        return fm.enumerator(atPath: root.path)?.allSatisfy { f in (f as? String).map { files[$0] != nil || folders.contains($0) } ?? false } ?? false
    }

    /// La description n'est qu'un texte : celle écrite par une version précédente ne demande aucune réparation.
    var isIntact: Bool {
        files.allSatisfy { f, want in
            guard var found = json(f) else { return false }
            var want = want
            found["description"] = nil
            want["description"] = nil
            return NSDictionary(dictionary: found).isEqual(to: want)
        }
    }

    /// Le manifeste en dernier : tant qu'il manque, l'agent ignore le dossier.
    func write() throws {
        do {
            for f in files.keys.filter({ $0 != manifest }) + [manifest] {
                try fm.createDirectory(at: url(f).deletingLastPathComponent(), withIntermediateDirectories: true)
                try AgentConnection.data(files[f]!).write(to: url(f), options: .atomic)
            }
        } catch { throw AgentLinkError.system }
    }

    /// Nos fichiers, puis nos dossiers s'ils sont vides : ce que l'utilisateur y a ajouté reste.
    func remove() throws {
        do {
            for f in [manifest] + files.keys.filter({ $0 != manifest }) where fm.fileExists(atPath: url(f).path) { try fm.removeItem(at: url(f)) }
        } catch { throw AgentLinkError.system }
        for f in files.keys { rmdir(url(f).deletingLastPathComponent().path) }
        rmdir(root.path)
    }
}
