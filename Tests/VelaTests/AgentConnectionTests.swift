import AgentBridge
import Foundation
import Testing
@testable import Vela

/// Un dossier personnel jetable, avec un faux Codex qui tient config.toml et son cache comme le vrai.
/// Rien ici ne touche ~/.claude ni ~/.codex.
@Suite("Agents : connecter et déconnecter")
final class AgentConnectionTests {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("nl d'essai \(UUID().uuidString.prefix(8))", isDirectory: true)
    let fm = FileManager.default
    var connection: AgentConnection { make() }

    static let config = """
    # réglages personnels
    model = "gpt-5"
    [mcp_servers.perso]
    env = { JETON = "secret-de-test" }

    """

    init() throws {
        try write("livre/vela-hook", "#!/bin/sh\necho v1\n", mode: 0o755)
        try write(".codex/config.toml", Self.config)
        try write("bin/codex", """
        #!/bin/sh
        # plugin marketplace add <dossier> | plugin add <nom@nom> | plugin remove <nom@nom> | plugin marketplace remove <nom>
        [ -e "$CODEX_HOME/refuse" ] && exit 1
        C="$CODEX_HOME/config.toml"; N="${3%@*}"; K="$CODEX_HOME/plugins/cache/$N/$N"
        case "$2 $3" in
        "marketplace add") N=$(ls "$4/plugins"); echo "$4" > "$CODEX_HOME/place-$N"; grep -q "^.marketplaces.$N\\]" "$C" || printf "[marketplaces.$N]\\nx = 1\\n" >> "$C" ;;
        "marketplace remove") N="$4"; rm -f "$CODEX_HOME/place-$N"; awk -v n="[marketplaces.$N]" '$0==n{s=2} s>0{s--;next} 1' "$C" > "$C.n"; mv "$C.n" "$C" ;;
        "add $N@$N") mkdir -p "$K"; rm -rf "$K/1.0.0"; cp -R "$(cat "$CODEX_HOME/place-$N")/plugins/$N" "$K/1.0.0" ;;
        "remove $N@$N") rm -rf "$K/1.0.0" ;;
        *) exit 2 ;;
        esac
        """, mode: 0o755)
        try fm.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: home) }

    private func make(codex: Bool = true, helper: Bool = true, old: Bool = false) -> AgentConnection {
        AgentConnection(home: home, support: home.appendingPathComponent(old ? Self.oldSupport : Self.support),
                        bundledHelper: helper ? home.appendingPathComponent("livre/vela-hook") : nil, claudePrograms: [],
                        codexPrograms: codex ? [home.appendingPathComponent("absent"), home.appendingPathComponent("bin/codex")] : [],
                        naming: old ? .old : .current, oldSupport: old ? nil : home.appendingPathComponent(Self.oldSupport))
    }

    private func write(_ path: String, _ text: String, mode: Int = 0o644) throws {
        let u = home.appendingPathComponent(path)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        #expect(fm.createFile(atPath: u.path, contents: Data(text.utf8), attributes: [.posixPermissions: mode]))
    }

    private func read(_ path: String) -> String? { try? String(contentsOf: home.appendingPathComponent(path), encoding: .utf8) }
    private func exists(_ path: String) -> Bool { fm.fileExists(atPath: home.appendingPathComponent(path).path) }
    private func mode(_ path: String) -> Int? { try? fm.attributesOfItem(atPath: home.appendingPathComponent(path).path)[.posixPermissions] as? Int }

    /// Chaque fichier et son contenu, hors du dossier de Vela.
    private func snapshot() -> [String: Data] {
        var all: [String: Data] = [:]
        for case let f as String in fm.enumerator(atPath: home.path)! where !f.hasPrefix("Support") {
            all[f] = (try? Data(contentsOf: home.appendingPathComponent(f))) ?? Data("dossier".utf8)
        }
        return all
    }

    private static let plugin = ".claude/skills/vela-notch"
    private static let support = "Support/Vela/Agents"
    private static let oldSupport = "Support/NotchLoft/Agents"

    @Test("Aller et retour : tout redevient identique, octet par octet", arguments: AgentProviderID.allCases)
    func roundTrip(p: AgentProviderID) async throws {
        try write(".claude/settings.json", #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"perso"}]}]}}"#)
        try write(".claude/skills/a-moi/SKILL.md", "x")
        try write(".codex/hooks.json", #"{"hooks":{"Stop":[]}}"#)
        let before = snapshot()
        #expect(connection.state(of: p) == .disconnected)
        try await connection.connect(p)
        #expect(connection.state(of: p) == .connected)
        #expect(connection.state(of: p == .codex ? .claudeCode : .codex) == .disconnected, "l'autre agent n'est pas concerné")
        #expect(mode("\(Self.support)/vela-hook") == 0o700)
        for (f, d) in before where f != ".codex/config.toml" { #expect(snapshot()[f] == d, "\(f)") }
        #expect(read(".codex/config.toml")?.hasPrefix(Self.config) == true)

        try await connection.disconnect(p)
        #expect(connection.state(of: p) == .disconnected)
        #expect(!exists(".codex/plugins/cache/vela-notch"))
        let after = snapshot().filter { !$0.key.hasPrefix(".codex/plugins") }
        #expect(after == before)
        #expect(!exists("\(Self.support)/vela-hook") && !exists("\(Self.support)/codex") && !exists("\(Self.support)/Backups"))
        try await connection.disconnect(p)
    }

    @Test("Connecter trois fois de suite : le même résultat, sans doublon", arguments: AgentProviderID.allCases)
    func idempotent(p: AgentProviderID) async throws {
        try await connection.connect(p)
        let once = snapshot()
        try await connection.connect(p)
        try await connection.connect(p)
        #expect(snapshot() == once)
    }

    @Test("Ce qui a été ajouté après la connexion reste")
    func laterChanges() async throws {
        for p in AgentProviderID.allCases { try await connection.connect(p) }
        try write(".claude/settings.json", #"{"model":"opus"}"#)
        try write("\(Self.plugin)/notes.txt", "à moi")
        try write(".codex/config.toml", read(".codex/config.toml")! + "[plugins.\"autre@x\"]\nenabled = true\n")
        for p in AgentProviderID.allCases { try await connection.disconnect(p) }
        #expect(read(".claude/settings.json") == #"{"model":"opus"}"#)
        #expect(read("\(Self.plugin)/notes.txt") == "à moi")
        #expect(!exists("\(Self.plugin)/.claude-plugin") && !exists("\(Self.plugin)/hooks"))
        #expect(read(".codex/config.toml") == Self.config + "[plugins.\"autre@x\"]\nenabled = true\n")
    }

    @Test("Un dossier du même nom qui n'est pas à nous : intact, et signalé")
    func occupied() async throws {
        try write("\(Self.plugin)/SKILL.md", "à moi")
        #expect(connection.state(of: .claudeCode) == .occupied)
        await #expect(throws: AgentLinkError.occupied) { try await connection.connect(.claudeCode) }
        await #expect(throws: AgentLinkError.occupied) { try await connection.disconnect(.claudeCode) }
        #expect(read("\(Self.plugin)/SKILL.md") == "à moi" && !exists(Self.support))

        try write("\(Self.plugin)/.claude-plugin/plugin.json", #"{"name":"vela-notch","author":{"name":"quelqu'un"}}"#)
        #expect(connection.state(of: .claudeCode) == .occupied)
        try fm.removeItem(at: home.appendingPathComponent(Self.plugin))
        try fm.createSymbolicLink(at: home.appendingPathComponent(Self.plugin), withDestinationURL: home.appendingPathComponent("nulle-part"))
        #expect(connection.state(of: .claudeCode) == .occupied, "un lien n'est jamais suivi")
    }

    @Test("Abîmée, puis réparée", arguments: ["\(plugin)/hooks/hooks.json", "\(plugin)/.claude-plugin/plugin.json", "\(support)/vela-hook",
                                             ".codex/plugins/cache/vela-notch/vela-notch/1.0.0/hooks/hooks.json"])
    func repair(file: String) async throws {
        let p = file.hasPrefix(".codex") ? AgentProviderID.codex : .claudeCode
        try await connection.connect(p)
        let good = snapshot(), helper = read("\(Self.support)/vela-hook")
        try fm.removeItem(at: home.appendingPathComponent(file))
        #expect(connection.state(of: p) == .damaged)
        try await connection.connect(p)
        #expect(connection.state(of: p) == .connected && snapshot() == good && read("\(Self.support)/vela-hook") == helper)
        if !file.hasSuffix("hook") {
            try write(file, "{\"name\":\"vela-notch\",\"author\":{\"name\":\"Vela\"}}")
            #expect(connection.state(of: p) == .damaged)
            try await connection.disconnect(p)
            #expect(connection.state(of: p) == .disconnected)
        }
    }

    /// Connecté avec NotchLoft, puis le dossier repris comme au premier lancement de Vela.
    private func takeOver(_ providers: [AgentProviderID]) async throws {
        for p in providers { try await make(old: true).connect(p) }
        try fm.moveItem(at: home.appendingPathComponent("Support/NotchLoft"), to: home.appendingPathComponent("Support/Vela"))
        try fm.createSymbolicLink(atPath: home.appendingPathComponent("Support/NotchLoft").path, withDestinationPath: "Vela")
    }

    @Test("Connecté du temps de NotchLoft : toujours connecté, rien ne change chez l'agent, et se déconnecte entièrement", arguments: AgentProviderID.allCases)
    func connectedWithNotchLoft(p: AgentProviderID) async throws {
        try write(".claude/skills/a-moi/SKILL.md", "x")
        let before = snapshot()
        try await takeOver([p])
        let linked = snapshot()
        #expect(linked.keys.contains { $0.contains("notchloft") } && !linked.keys.contains { $0.contains("vela-notch") })
        #expect(connection.state(of: p) == .connected)
        #expect(connection.state(of: p == .codex ? .claudeCode : .codex) == .disconnected)
        try write("livre/vela-hook", "#!/bin/sh\necho v2\n", mode: 0o755)
        connection.refreshHelper()
        #expect(read("\(Self.support)/notchloft-hook")?.contains("v2") == true, "le programme suit la version de l'app")
        #expect(snapshot().filter { !$0.key.hasPrefix("livre") } == linked.filter { !$0.key.hasPrefix("livre") })
        try await connection.disconnect(p)
        #expect(connection.state(of: p) == .disconnected)
        #expect(snapshot().filter { !$0.key.hasPrefix(".codex/plugins") && !$0.key.hasPrefix("livre") } == before.filter { !$0.key.hasPrefix("livre") })
        #expect(try fm.contentsOfDirectory(atPath: connection.support.path).isEmpty)
    }

    @Test("Reconnecter depuis Vela remplace l'ancien plugin : jamais deux fois le même signal", arguments: AgentProviderID.allCases)
    func reconnect(p: AgentProviderID) async throws {
        try await takeOver(AgentProviderID.allCases)
        try await connection.connect(p)
        let files = snapshot().keys.filter { $0.hasSuffix("hooks.json") && $0.hasPrefix(p == .codex ? ".codex" : ".claude") }
        #expect(files.count == 1 && files.first?.contains("vela-notch") == true, "\(files)")
        #expect(connection.state(of: .claudeCode) == .connected && connection.state(of: .codex) == .connected, "l'autre agent reste comme il était")
    }

    @Test("Un plugin notchloft qui n'est pas à nous : ignoré, intact")
    func foreignOldPlugin() async throws {
        try write(".claude/skills/notchloft/.claude-plugin/plugin.json", #"{"name":"notchloft","author":{"name":"quelqu'un"}}"#)
        #expect(connection.state(of: .claudeCode) == .disconnected)
        try await connection.connect(.claudeCode)
        try await connection.disconnect(.claudeCode)
        #expect(exists(".claude/skills/notchloft/.claude-plugin/plugin.json"))
    }

    @Test("Mise à jour de Vela : le programme suit, les plugins ne bougent pas")
    func update() async throws {
        connection.refreshHelper()
        #expect(!exists(Self.support), "rien n'est posé sans connexion")
        for p in AgentProviderID.allCases { try await connection.connect(p) }
        let before = snapshot().filter { !$0.key.hasPrefix("livre") }
        try write("livre/vela-hook", "#!/bin/sh\necho v2\n", mode: 0o755)
        connection.refreshHelper()
        #expect(read("\(Self.support)/vela-hook")?.contains("v2") == true && mode("\(Self.support)/vela-hook") == 0o700)
        #expect(snapshot().filter { !$0.key.hasPrefix("livre") } == before)
        #expect(try fm.contentsOfDirectory(atPath: connection.support.path).sorted() == ["Backups", "codex", "vela-hook"], "aucun fichier provisoire")
    }

    @Test("Déconnecter un agent laisse l'autre fonctionner")
    func independent() async throws {
        for p in AgentProviderID.allCases { try await connection.connect(p) }
        try await connection.disconnect(.codex)
        #expect(connection.state(of: .claudeCode) == .connected && connection.state(of: .codex) == .disconnected)
        #expect(exists("\(Self.support)/vela-hook"))
    }

    @Test("Codex refuse, manque, ou l'app est incomplète : erreur claire, rien ne reste")
    func failures() async throws {
        let before = snapshot()
        await #expect(throws: AgentLinkError.helperMissing) { try await make(helper: false).connect(.claudeCode) }
        #expect(make(codex: false).state(of: .codex) == .agentMissing)
        await #expect(throws: AgentLinkError.agentMissing) { try await make(codex: false).connect(.codex) }
        #expect(snapshot() == before)
        try write(".codex/refuse", "")
        await #expect(throws: AgentLinkError.refused) { try await connection.connect(.codex) }
        #expect(connection.state(of: .codex) == .disconnected && read(".codex/config.toml") == Self.config && !exists("\(Self.support)/vela-hook"))
        try fm.removeItem(at: home.appendingPathComponent(".codex/refuse"))
        try await connection.connect(.codex)
        await #expect(throws: AgentLinkError.agentMissing) { try await make(codex: false).disconnect(.codex) }
    }

    @Test("La sauvegarde des réglages de Codex est privée, fidèle, et disparaît avec la connexion")
    func backup() async throws {
        try await connection.connect(.codex)
        #expect(read("\(Self.support)/Backups/codex-config.toml") == Self.config)
        #expect(mode("\(Self.support)/Backups/codex-config.toml") == 0o600 && mode("\(Self.support)/Backups") == 0o700)
        try await connection.connect(.codex)
        #expect(read("\(Self.support)/Backups/codex-config.toml") == Self.config, "réparer ne remplace pas l'original")
        try await connection.disconnect(.codex)
        #expect(!exists("\(Self.support)/Backups"))
    }

    @Test("Les commandes posées réussissent en silence, programme présent, en panne ou absent", arguments: ["/bin/sh", "/bin/zsh", "/bin/bash", "/bin/dash"])
    func commands(shell: String) async throws {
        for p in AgentProviderID.allCases { try await connection.connect(p) }
        for file in ["\(Self.plugin)/hooks/hooks.json", ".codex/plugins/cache/vela-notch/vela-notch/1.0.0/hooks/hooks.json"] {
            let text = try #require(read(file)), o = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: [[String: Any]]]])
            #expect(!text.contains("ExitPlanMode") && !text.contains("\"*\""))
            let commands = Set(o["hooks"]!.values.flatMap { $0 }.flatMap { $0["hooks"] as! [[String: Any]] }.map { $0["command"] as! String })
            #expect(commands.count == 1)
            for body in ["#!/bin/sh\ncat >/dev/null\n", "#!/bin/sh\necho bruit >&2\nexit 2\n", nil] {
                let helper = "\(Self.support)/vela-hook"
                try? fm.removeItem(at: home.appendingPathComponent(helper))
                if let body { try write(helper, body, mode: 0o700) }
                let r = try shellRun(shell, commands.first!)
                #expect(r.status == 0 && r.output.isEmpty, "\(body ?? "absent") : \(r.output)")
            }
        }
    }

    private func shellRun(_ shell: String, _ command: String) throws -> (status: Int32, output: String) {
        let p = Process(), out = Pipe()
        (p.executableURL, p.arguments, p.standardInput) = (URL(fileURLWithPath: shell), ["-c", command], FileHandle.nullDevice)
        (p.standardOutput, p.standardError) = (out, out)
        try p.run()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }

    // MARK: Interface

    @MainActor
    @Test("Du bouton « Connecter » au premier signal, puis à la déconnexion")
    func connector() async throws {
        let suite = testDefaultsName(), defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = fm.temporaryDirectory.appendingPathComponent("nl-\(UUID().uuidString.prefix(8))")
        defer { try? fm.removeItem(at: directory) }
        let monitor = AgentMonitor(directory: directory)
        try monitor.start()
        defer { monitor.stop() }
        var offered: Bool?
        let c = AgentConnector(connection: connection, monitor: monitor, defaults: defaults) { offered = $0 }
        c.refresh()
        for _ in 0..<400 where offered != true { try await Task.sleep(for: .milliseconds(5)) }
        #expect(offered == true && c.link(.codex).status == .disconnected)
        await c.connect(.claudeCode)
        #expect(c.link(.claudeCode).status == .waiting && !c.link(.claudeCode).busy && offered == false)
        let m = AgentMessage(provider: .claudeCode, event: .sessionStarted, session: AgentToken(digest: "s", provider: .claudeCode), at: Date())
        #expect(AgentSocketClient.send(m.encoded(), to: directory))
        for _ in 0..<400 where c.link(.claudeCode).status != .connected { try await Task.sleep(for: .milliseconds(5)) }
        #expect(c.link(.claudeCode).status == .connected && c.link(.codex).status == .disconnected)
        #expect(AgentConnector(connection: connection, monitor: AgentMonitor(directory: directory), defaults: defaults).link(.claudeCode).heard, "retenu au redémarrage")
        await c.disconnect(.claudeCode)
        #expect(c.link(.claudeCode).status == .disconnected && !c.link(.claudeCode).heard && offered == true)
        try write(".codex/refuse", "")
        await c.connect(.codex)
        #expect(c.link(.codex).error == .refused && c.link(.codex).status == .disconnected)
    }
}
