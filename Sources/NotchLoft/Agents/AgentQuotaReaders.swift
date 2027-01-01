import AgentBridge
import Foundation
import Security

// Les deux lecteurs. Chacun lance brièvement le programme officiel du fournisseur, qui utilise sa propre connexion, lui pose
// une seule question et le referme. De la réponse, seuls sortent les pourcentages, les fenêtres et leurs heures : ni compte,
// ni adresse, ni texte ne quittent ce fichier.

/// Où trouver le programme officiel, et la preuve que c'est bien lui.
struct AgentQuotaProgram: Sendable {
    let candidates: [URL]
    /// Identifiant d'équipe Apple du fournisseur.
    let team: String
    var verify: @Sendable (URL, String) -> Bool = { isSigned($0, by: $1) }

    enum Lookup: Equatable { case found(URL), missing, untrusted }

    func find() -> Lookup {
        var seen = false
        for c in candidates {
            // Le lien est suivi avant la vérification : ce qui est vérifié est ce qui sera lancé.
            let u = c.resolvingSymlinksInPath()
            var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), !dir.boolValue, FileManager.default.isExecutableFile(atPath: u.path) else { continue }
            if verify(u, team) { return .found(u) }
            seen = true
        }
        return seen ? .untrusted : .missing
    }

    /// Signé par le fournisseur. Le contenu n'est pas relu ici (200 Mo) : macOS le vérifie lui-même en l'exécutant.
    static func isSigned(_ url: URL, by team: String) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"" as CFString
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text, [], &rule) == errSecSuccess, let rule else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), rule) == errSecSuccess
    }
}

/// Lecture commune : trouver le programme, le lancer, l'écouter.
private func ask(_ program: AgentQuotaProgram, _ arguments: [String], home: URL, timeout: TimeInterval, dialogue: AgentQuotaDialogue) async -> AgentQuotaState {
    switch program.find() {
    case .missing: return .unavailable(.notInstalled)
    case .untrusted: return .unavailable(.notTrusted)
    case .found(let url):
        // Rien de l'environnement de NotchLoft ne passe, hormis de quoi retrouver la session de l'utilisateur.
        let environment = ["HOME": home.path, "USER": NSUserName(), "LOGNAME": NSUserName(), "TMPDIR": NSTemporaryDirectory(),
                           "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "DISABLE_AUTOUPDATER": "1"]
        return await AgentQuotaProcess.run(url, arguments, environment: environment, timeout: timeout, dialogue: dialogue)
    }
}

// MARK: - Claude

/// `claude -p /usage` : documenté, sans appel au modèle ni conversation enregistrée.
struct ClaudeQuotaReader: AgentQuotaReader {
    let provider = AgentProviderID.claudeCode
    let program: AgentQuotaProgram
    let home: URL
    var timeout: TimeInterval = 30

    /// Mode sécurisé : ni hooks, ni extensions, ni serveurs MCP, ni CLAUDE.md.
    static let arguments = ["--safe-mode", "-p", "/usage", "--no-session-persistence", "--output-format", "stream-json", "--verbose"]

    func read() async -> AgentQuotaState {
        await ask(program, Self.arguments, home: home, timeout: timeout, dialogue: ClaudeQuotaDialogue())
    }
}

struct ClaudeQuotaDialogue: AgentQuotaDialogue {
    var opening: [String] { [] }

    private struct Line: Decodable {
        struct Usage: Decodable { let rate_limits: Limits? }
        struct Limits: Decodable { let limits: [Lossy<Row>]? }
        let type: String
        let usage_report: Usage?
    }

    private struct Row: Decodable {
        struct Scope: Decodable {
            struct Named: Decodable { let display_name: String }
            let model: Named?
            let surface: Named?
        }
        let kind: String
        let group: String
        let percent: Double
        let resets_at: String?
        let scope: Scope?
    }

    mutating func receive(_ line: Data) -> AgentQuotaStep {
        // Une ligne d'un autre type peut avoir n'importe quelle forme : seul le rapport doit être lisible.
        guard let kind = try? JSONDecoder().decode(Kind.self, from: line), kind.type == "assistant" else { return .wait }
        guard let m = try? JSONDecoder().decode(Line.self, from: line) else { return .done(.unavailable(.unknownFormat)) }
        // Sans abonnement connecté, Claude Code répond sans rapport.
        guard let usage = m.usage_report else { return .done(.unavailable(.signedOut)) }
        guard let limits = usage.rate_limits else { return .done(.unavailable(.notProvided)) }
        // Chiffres injoignables. Le texte de la réponse en cite alors d'anciens, sans le dire : ils sont ignorés.
        guard let rows = limits.limits else { return .done(.unavailable(.failed)) }
        guard !rows.isEmpty else { return .done(.unavailable(.notProvided)) }
        var ids = Set<String>()
        let windows = rows.compactMap(\.value).compactMap { r -> AgentQuotaWindow? in
            let w = Self.window(r)
            return w.flatMap { ids.insert($0.id).inserted ? $0 : nil }
        }
        guard !windows.isEmpty else { return .done(.unavailable(.unknownFormat)) }
        return .done(.known(AgentQuotaReport(provider: .claudeCode, readAt: Date(), windows: windows)))
    }

    private struct Kind: Decodable { let type: String }

    private static func window(_ r: Row) -> AgentQuotaWindow? {
        // Une heure annoncée mais illisible : la ligne entière est douteuse.
        let reset = r.resets_at.flatMap(date)
        guard (r.resets_at == nil) == (reset == nil) else { return nil }
        let scope: AgentQuotaScope
        if let m = r.scope?.model.flatMap({ label($0.display_name) }) { scope = .model(m) }
        else if let s = r.scope?.surface.flatMap({ label($0.display_name) }) { scope = .product(s) }
        else if r.scope == nil, ["session", "weekly_all"].contains(r.kind) { scope = .shared }
        // Une limite d'un type inconnu garde son nom technique plutôt que de passer pour le quota général.
        else if let k = label(r.kind.replacingOccurrences(of: "_", with: " ")) { scope = .product(k) }
        else { return nil }
        let period: AgentQuotaWindow.Period? = switch r.group { case "session": .session; case "weekly": .week; default: nil }
        return AgentQuotaWindow(id: [r.kind, scope.name].compactMap { $0 }.joined(separator: "."), duration: nil, percentUsed: full(r.percent),
                                resetsAt: reset, period: period, scope: scope)
    }

    private static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}

// MARK: - ChatGPT

/// `codex app-server`, l'interface documentée de Codex : une seule question, `account/rateLimits/read`. Aucun fil n'est créé.
struct CodexQuotaReader: AgentQuotaReader {
    let provider = AgentProviderID.codex
    let program: AgentQuotaProgram
    let home: URL
    var timeout: TimeInterval = 20

    /// Les extensions sont coupées pour ce lancement seulement : sinon Codex les synchronise avec `git` au démarrage.
    static let arguments = ["-c", "features.plugins=false", "-c", "features.remote_plugin=false", "-c", "features.apps=false",
                            "app-server", "--listen", "stdio://"]

    func read() async -> AgentQuotaState {
        await ask(program, Self.arguments, home: home, timeout: timeout, dialogue: CodexQuotaDialogue())
    }
}

struct CodexQuotaDialogue: AgentQuotaDialogue {
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    var opening: [String] {
        [#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"notchloft","title":"NotchLoft","version":"\#(Self.version)"}}}"#]
    }
    static let question = [#"{"method":"initialized"}"#, #"{"id":2,"method":"account/rateLimits/read"}"#]

    private struct Head: Decodable {
        struct Failure: Decodable { let message: String? }
        let id: Int?
        let method: String?
        let error: Failure?
    }

    private struct Answer: Decodable {
        struct Result: Decodable {
            let rateLimits: Bucket
            let rateLimitsByLimitId: [String: Lossy<Bucket>]?
        }
        let result: Result
    }

    private struct Bucket: Decodable {
        struct Window: Decodable {
            let usedPercent: Double
            let windowDurationMins: Double?
            let resetsAt: Double?
        }
        let limitId: String?
        let limitName: String?
        let normalModelSlug: String?
        let primary: Window?
        let secondary: Window?
    }

    mutating func receive(_ line: Data) -> AgentQuotaStep {
        guard let h = try? JSONDecoder().decode(Head.self, from: line), h.method == nil, let id = h.id else { return .wait }
        if let e = h.error { return .done(.unavailable(Self.problem(e.message ?? ""))) }
        if id == 1 { return .send(Self.question) }
        guard id == 2 else { return .wait }
        guard let r = (try? JSONDecoder().decode(Answer.self, from: line))?.result else { return .done(.unavailable(.unknownFormat)) }
        let main = r.rateLimits.limitId ?? "codex"
        // La limite principale d'abord, les autres ensuite, toujours dans le même ordre.
        let others = (r.rateLimitsByLimitId ?? [:]).filter { $0.key != main }.sorted { $0.key < $1.key }.compactMap { k, v in v.value.map { (k, $0) } }
        let windows = Self.windows(r.rateLimits, id: main, scope: .unconfirmed) + others.flatMap { k, b -> [AgentQuotaWindow] in
            guard let name = label(b.limitName ?? k) else { return [] }
            return Self.windows(b, id: k, scope: b.normalModelSlug == nil ? .product(name) : .model(name))
        }
        return .done(windows.isEmpty ? .unavailable(.notProvided) : .known(AgentQuotaReport(provider: .codex, readAt: Date(), windows: windows)))
    }

    private static func windows(_ b: Bucket, id: String, scope: AgentQuotaScope) -> [AgentQuotaWindow] {
        [("primary", b.primary), ("secondary", b.secondary)].compactMap { name, w in
            w.flatMap { AgentQuotaWindow(id: "\(id).\(name)", duration: $0.windowDurationMins.map { $0 * 60 }, percentUsed: full($0.usedPercent),
                                         resetsAt: $0.resetsAt.map(Date.init(timeIntervalSince1970:)), scope: scope) }
        }
    }

    /// Le message ne sert qu'à reconnaître la panne : il n'est ni gardé, ni affiché, ni journalisé.
    static func problem(_ message: String) -> AgentQuotaState.Unavailable {
        let m = message.lowercased()
        func has(_ s: String...) -> Bool { s.contains { m.contains($0) } }
        if has("429", "too many requests") { return .limited }
        if has("authentication required", "401 unauthorized", "not logged in", "sign in again", "log in again") { return .signedOut }
        if has("error sending request", "connection", "dns") { return .offline }
        return .failed
    }
}

// MARK: - Lecture prudente

/// Un élément illisible est laissé de côté sans perdre les autres.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Un nom venu du fournisseur : une seule ligne, courte.
private func label(_ s: String) -> String? {
    let t = s.components(separatedBy: .whitespacesAndNewlines.union(.controlCharacters)).filter { !$0.isEmpty }.joined(separator: " ")
    return t.isEmpty ? nil : String(t.prefix(28))
}

/// Au-delà de 100 %, la limite est dépassée : épuisée, sans ambiguïté.
private func full(_ percent: Double) -> Double { percent > 100 && percent.isFinite ? 100 : percent }
