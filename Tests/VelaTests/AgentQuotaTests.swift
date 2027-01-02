import AgentBridge
import Foundation
import Testing
@testable import Vela

private let t0 = AgentScript.t0
private let minute: TimeInterval = 60
private let hour: TimeInterval = 3600

private func line(_ s: String) -> Data { Data(s.utf8) }

private func windows(_ s: AgentQuotaStep) -> [AgentQuotaWindow]? {
    if case .done(.known(let r)) = s { r.windows } else { nil }
}

private func problem(_ s: AgentQuotaStep) -> AgentQuotaState.Unavailable? {
    if case .done(.unavailable(let u)) = s { u } else { nil }
}

// MARK: - Réponses des fournisseurs

@Suite("Quotas : lecture des réponses de Claude")
struct ClaudeQuotaDialogueTests {
    private func read(_ limits: String) -> AgentQuotaStep {
        var d = ClaudeQuotaDialogue()
        return d.receive(line(#"{"type":"assistant","message":{"content":[{"type":"text","text":"Session 99% used"}]},"usage_report":{"rate_limits":{"limits":\#(limits)}}}"#))
    }

    @Test("Session, semaine et limite d'un modèle : chacune avec son heure et ce qu'elle couvre")
    func usual() throws {
        let w = try #require(windows(read("""
        [{"kind":"session","group":"session","percent":10,"resets_at":"2027-01-01T04:30:00.123456+00:00","scope":null,"is_active":true},
         {"kind":"weekly_all","group":"weekly","percent":43.5,"resets_at":"2027-01-03T12:00:00Z","scope":null},
         {"kind":"weekly_scoped","group":"weekly","percent":5,"resets_at":"2027-01-03T12:00:00Z","scope":{"model":{"display_name":"Opus"},"surface":null}},
         {"kind":"weekly_scoped","group":"weekly","percent":7,"resets_at":null,"scope":{"model":null,"surface":{"display_name":"Claude Design"}}}]
        """)))
        #expect(w.map(\.percentLeft) == [90, 57, 95, 93])
        #expect(w.map(\.scope) == [.shared, .shared, .model("Opus"), .product("Claude Design")])
        #expect(w.map(\.period) == [.session, .week, .week, .week])
        #expect(w.allSatisfy { $0.duration == nil }, "Claude ne donne pas la durée : elle n'est pas supposée")
        #expect(w[1].resetsAt == ISO8601DateFormatter().date(from: "2027-01-03T12:00:00Z") && w[0].resetsAt != nil && w[3].resetsAt == nil)
        #expect(Set(w.map(\.id)).count == 4)
    }

    @Test("Pas de chiffres : la raison, jamais un pourcentage")
    func missing() {
        var d = ClaudeQuotaDialogue()
        #expect(problem(d.receive(line(#"{"type":"assistant","message":{}}"#))) == .signedOut)
        #expect(problem(d.receive(line(#"{"type":"assistant","usage_report":{"rate_limits":null}}"#))) == .notProvided)
        #expect(problem(read("null")) == .failed, "hors ligne, le texte cite d'anciens chiffres : ils sont ignorés")
        #expect(problem(read("[]")) == .notProvided)
        #expect(problem(read(#"[{"kind":"session","group":"session"}]"#)) == .unknownFormat)
        #expect(problem(read(#"{"session":12}"#)) == .unknownFormat)
        #expect(problem(read(#"[{"kind":"session","group":"session","percent":"10","resets_at":null}]"#)) == .unknownFormat)
    }

    @Test("Une ligne douteuse est écartée sans emporter les autres")
    func partial() {
        let w = windows(read("""
        [{"kind":"session","group":"session","percent":-4,"resets_at":null},{"kind":"weekly_all","group":"weekly","percent":20,"resets_at":"bientôt"},
         42,{"kind":"nouveau_type","group":"monthly","percent":30,"resets_at":null},{"kind":"weekly_all","group":"weekly","percent":130,"resets_at":null},
         {"kind":"weekly_all","group":"weekly","percent":1,"resets_at":null}]
        """))
        #expect(w?.map(\.percentLeft) == [70, 0], "au-delà de 100 : épuisé ; un doublon ne remplace pas le premier")
        #expect(w?.first?.scope == .product("nouveau type"), "un type inconnu ne passe pas pour le quota général")
    }

    @Test("Le reste de la conversation est ignoré")
    func noise() {
        var d = ClaudeQuotaDialogue()
        for l in [#"{"type":"system","subtype":"init"}"#, "pas du JSON", "{}", "[]", #"{"type":"result","total_cost_usd":0}"#] { #expect(d.receive(line(l)) == .wait) }
        #expect(d.opening.isEmpty)
    }
}

@Suite("Quotas : lecture des réponses de Codex")
struct CodexQuotaDialogueTests {
    private func read(_ result: String) -> AgentQuotaStep {
        var d = CodexQuotaDialogue()
        #expect(d.receive(line(#"{"id":1,"result":{"userAgent":"x"}}"#)) == .send(CodexQuotaDialogue.question))
        return d.receive(line(#"{"id":2,"result":\#(result)}"#))
    }

    private let main = #"{"limitId":"codex","primary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1798762591},"secondary":{"usedPercent":24,"windowDurationMins":10080,"resetsAt":1799201782}}"#

    @Test("Les fenêtres annoncées, et le partage avec ChatGPT jamais affirmé")
    func usual() throws {
        let w = try #require(windows(read(#"{"rateLimits":\#(main),"rateLimitsByLimitId":{"codex":\#(main)}}"#)))
        #expect(w.map(\.percentLeft) == [78, 76] && w.map(\.duration) == [5 * hour, 168 * hour])
        #expect(w.allSatisfy { $0.scope == .unconfirmed }, "jamais .shared : Codex ne dit rien du reste de ChatGPT")
        #expect(w[0].resetsAt == Date(timeIntervalSince1970: 1_798_762_591))
    }

    @Test("Une limite par modèle s'ajoute ; une fenêtre ou une durée absente reste absente")
    func extra() throws {
        let w = try #require(windows(read(#"{"rateLimits":{"limitId":"codex","primary":{"usedPercent":5},"secondary":null},"rateLimitsByLimitId":{"codex_x":{"limitName":"GPT-X","normalModelSlug":"gpt-x","primary":{"usedPercent":100,"windowDurationMins":60,"resetsAt":1798762591}},"abîmé":7}}"#)))
        #expect(w.count == 2 && w[0].duration == nil && w[0].resetsAt == nil)
        #expect(w[1].scope == .model("GPT-X") && w[1].percentLeft == 0)
    }

    @Test("Erreurs : reconnues, sans jamais garder leur texte")
    func errors() {
        #expect(problem(read(#"{"rateLimits":{"limitId":"codex","primary":null,"secondary":null}}"#)) == .notProvided)
        #expect(problem(read(#"{"limites":[]}"#)) == .unknownFormat)
        #expect(problem(read(#"{"rateLimits":{"primary":{"usedPercent":"22"}}}"#)) == .unknownFormat)
        for (m, u) in [("codex account authentication required to read rate limits", .signedOut), ("status 429 Too Many Requests", .limited),
                       ("error sending request for url (https://exemple)", .offline), ("boum", .failed)] as [(String, AgentQuotaState.Unavailable)] {
            var d = CodexQuotaDialogue()
            #expect(problem(d.receive(line(#"{"id":2,"error":{"code":-1,"message":"\#(m)"}}"#))) == u)
        }
        var d = CodexQuotaDialogue()
        #expect(d.receive(line(#"{"method":"account/updated","params":{}}"#)) == .wait, "une notification n'est pas une réponse")
    }

    @Test("Seule question posée : la lecture. Ni fil, ni réinitialisation dépensée")
    func question() {
        let sent = (CodexQuotaDialogue().opening + CodexQuotaDialogue.question).joined()
        #expect(sent.contains("account/rateLimits/read") && !sent.contains("thread") && !sent.contains("turn") && !sent.contains("consume"))
        #expect(ClaudeQuotaReader.arguments.contains("--safe-mode") && ClaudeQuotaReader.arguments.contains("--no-session-persistence"))
    }
}

// MARK: - Programmes

/// De vrais processus, mais inventés : aucun compte, aucun réseau.
@Suite("Quotas : lancement et fermeture du programme")
final class AgentQuotaProcessTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nlq-\(UUID().uuidString.prefix(8))")
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    static let answer = #"{"type":"assistant","usage_report":{"rate_limits":{"limits":[{"kind":"session","group":"session","percent":10,"resets_at":null}]}}}"#

    private func program(_ body: String, name: String = "claude") throws -> URL {
        let u = folder.appendingPathComponent(name)
        try ("#!/bin/sh\necho $$ > \(folder.path)/pid\n" + body + "\n").write(to: u, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        return u
    }

    private func reader(_ u: URL, timeout: TimeInterval = 10, trusted: Bool = true) -> ClaudeQuotaReader {
        ClaudeQuotaReader(program: AgentQuotaProgram(candidates: [u], team: "X", verify: { _, _ in trusted }), home: folder, timeout: timeout)
    }

    private var alive: Bool {
        guard let p = (try? String(contentsOf: folder.appendingPathComponent("pid"), encoding: .utf8)).flatMap({ pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) else { return false }
        return kill(p, 0) == 0
    }

    @Test("Réponse lue, programme terminé, environnement réduit au nécessaire")
    func success() async throws {
        setenv("VELA_TEST_SECRET", "non", 1)
        let s = await reader(try program("env > \(folder.path)/env; printf '%s\\n' \"$@\" > \(folder.path)/args; echo bruit; echo '\(Self.answer)'")).read()
        #expect(s.report?.windows.first?.percentLeft == 90 && !alive)
        let env = try String(contentsOf: folder.appendingPathComponent("env"), encoding: .utf8)
        #expect(!env.contains("VELA_TEST_SECRET") && env.contains("HOME=\(folder.path)"))
        #expect(try String(contentsOf: folder.appendingPathComponent("args"), encoding: .utf8).split(separator: "\n").map(String.init) == ClaudeQuotaReader.arguments)
    }

    @Test("Absent, non signé par le fournisseur, dossier : jamais lancé")
    func trust() async throws {
        #expect(await reader(folder.appendingPathComponent("rien")).read() == .unavailable(.notInstalled))
        #expect(await reader(folder).read() == .unavailable(.notInstalled))
        let u = try program("echo '\(Self.answer)'")
        #expect(await reader(u, trusted: false).read() == .unavailable(.notTrusted))
        let real = ClaudeQuotaReader(program: AgentQuotaProgram(candidates: [u, URL(fileURLWithPath: "/bin/ls")], team: "Q6L2SF6YDW"), home: folder)
        #expect(await real.read() == .unavailable(.notTrusted), "la vraie vérification refuse un script et un programme d'Apple")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("pid").path))
    }

    @Test("Muet, sourd à l'arrêt, bavard sans fin, mort sans répondre : chaque fois une raison, et plus rien derrière")
    func failures() async throws {
        let start = ContinuousClock.now
        #expect(await reader(try program("exec sleep 60"), timeout: 0.4).read() == .unavailable(.timedOut) && !alive)
        #expect(await reader(try program("trap '' TERM; while :; do sleep 0.1; done", name: "sourd"), timeout: 0.4).read() == .unavailable(.timedOut) && !alive)
        #expect(await reader(try program("yes 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'", name: "bavard"), timeout: 20).read() == .unavailable(.unknownFormat) && !alive)
        #expect(await reader(try program("exit 3", name: "mort")).read() == .unavailable(.failed))
        #expect(ContinuousClock.now - start < .seconds(15))
    }

    @Test("Le programme répond puis s'attarde : il est refermé")
    func lingering() async throws {
        let s = await reader(try program("echo '\(Self.answer)'; exec sleep 60"), timeout: 30).read()
        #expect(s.report != nil && !alive)
    }

    @Test("Annulation : rendue tout de suite, programme arrêté")
    func cancel() async throws {
        let r = reader(try program("exec sleep 60"), timeout: 30)
        let t = Task { await r.read() }
        for _ in 0..<200 where !alive { try await Task.sleep(for: .milliseconds(10)) }
        t.cancel()
        #expect(await t.value == .unavailable(.cancelled) && !alive)
        let before = Task { withUnsafeCurrentTask { $0?.cancel() }; return await r.read() }
        #expect(await before.value == .unavailable(.cancelled))
    }

    @Test("Codex : la question part après l'accueil, et l'entrée se ferme")
    func codex() async throws {
        let u = try program("""
        read a; echo '{"id":1,"result":{}}'; read b; read c
        printf '%s\\n' "$a" "$b" "$c" > \(folder.path)/recu
        echo '{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1798762591}}}}'
        while read d; do :; done
        """, name: "codex")
        let r = CodexQuotaReader(program: AgentQuotaProgram(candidates: [u], team: "X", verify: { _, _ in true }), home: folder, timeout: 10)
        let s = await r.read()
        #expect(s.report?.windows.map(\.percentLeft) == [78] && !alive)
        #expect(try String(contentsOf: folder.appendingPathComponent("recu"), encoding: .utf8).split(separator: "\n").count == 3)
    }
}

// MARK: - Rythme

@Suite("Quotas : quand lire")
struct AgentQuotaPaceTests {
    private func known(_ reset: Double?, read: Double = 0) -> AgentQuotaState {
        .known(AgentQuotaReport(provider: .codex, readAt: t0 + read, windows: [AgentQuotaWindow(id: "a", duration: nil, percentUsed: 10, resetsAt: reset.map { t0 + $0 })!]))
    }
    private func next(_ s: AgentQuotaState, start: Double? = 0, failures: Int = 0) -> TimeInterval? {
        AgentQuotaPace.next(s, lastStart: start.map { t0 + $0 }, failures: failures, interval: 15 * minute)?.timeIntervalSince(t0)
    }

    @Test("Toutes les quinze minutes, ou peu après une réinitialisation")
    func success() {
        #expect(next(known(3 * hour)) == 15 * minute)
        #expect(next(known(5 * minute)) == 5 * minute + AgentQuotaPace.afterReset)
        #expect(next(known(1)) == 60, "jamais deux lectures en moins d'une minute")
        #expect(next(known(-30)) == 15 * minute, "une heure déjà passée à la lecture ne relance pas sans fin")
        #expect(AgentQuotaPace.next(.unavailable(.neverRead), lastStart: nil, failures: 0, interval: 900) == .distantPast, "jamais lu : tout de suite")
    }

    @Test("En échec, l'attente s'allonge ; sans programme, rien n'est relancé")
    func failures() {
        #expect((1...6).map { next(.unavailable(.failed), failures: $0)! / minute } == [2, 5, 15, 30, 60, 60])
        #expect((1...5).map { next(.unavailable(.limited), failures: $0)! / minute } == [15, 30, 60, 120, 120])
        #expect(next(.unavailable(.signedOut), failures: 1) == hour && next(.unavailable(.unknownFormat), failures: 1) == hour)
        #expect(next(.unavailable(.notProvided), failures: 1) == 5 * minute && next(.unavailable(.notProvided), failures: 2) == hour)
        #expect(next(.unavailable(.notInstalled), failures: 1) == nil && next(.unavailable(.notTrusted), failures: 1) == nil)
    }
}

// MARK: - Seuils

@Suite("Quotas : seuils")
struct AgentQuotaThresholdTests {
    private typealias Memory = [String: AgentQuotaMemory.Alerted]
    private func check(_ left: Double, _ m: inout Memory, reset: Double? = 7200, at now: Double = 0, on: Set<Int> = [20, 10, 5, 0], id: String = "session") -> [Int] {
        let w = AgentQuotaWindow(id: id, duration: nil, percentUsed: 100 - left, resetsAt: reset.map { t0 + $0 })!
        let (a, n) = AgentQuotaThresholds.check(AgentQuotaReport(provider: .claudeCode, readAt: t0 + now, windows: [w]), memory: m, thresholds: on, now: t0 + now)
        m = n
        return a.map(\.level)
    }

    @Test("Une alerte par seuil et par période, même relue ou redémarrée")
    func once() throws {
        var m = Memory()
        #expect(check(21, &m).isEmpty && check(20, &m) == [20] && check(20, &m).isEmpty && check(14, &m).isEmpty)
        m = try JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(m))
        #expect(check(14, &m).isEmpty, "après un redémarrage non plus")
        #expect(check(3, &m) == [5], "10 et 5 franchis d'un coup : un seul signal, le plus utile")
        #expect(check(0, &m) == [0] && check(0, &m).isEmpty)
    }

    @Test("Nouvelle période : il faut que le fournisseur la confirme")
    func renewal() {
        var m = Memory()
        #expect(check(8, &m) == [10])
        #expect(check(8, &m, reset: 7230).isEmpty && check(8, &m, reset: 9000).isEmpty, "une heure qui glisse n'est pas une nouvelle période")
        #expect(check(9, &m, reset: 9000).isEmpty)
        #expect(check(100, &m, reset: 9000 + 18_000, at: 9001).isEmpty && check(8, &m, reset: 27_000, at: 9300) == [10])
        var n = Memory()
        #expect(check(4, &n, reset: nil) == [5] && check(3, &n, reset: nil).isEmpty && check(90, &n, reset: nil).isEmpty && check(4, &n, reset: nil) == [5])
    }

    @Test("Seuils coupés, chiffre périmé, autre période : rien de faux")
    func quiet() {
        var m = Memory()
        #expect(check(4, &m, on: []).isEmpty && m.isEmpty)
        #expect(check(4, &m, on: [20]) == [20])
        #expect(check(4, &m, on: [20, 5]) == [5], "un seuil activé ensuite compte encore")
        #expect(check(4, &m, reset: 10, at: 20, id: "vieux").isEmpty)
        #expect(check(15, &m, id: "semaine") == [20], "chaque période a ses alertes")
        #expect(m["session"]?.level == 5, "une période absente d'une réponse n'est pas oubliée")
    }

    @Test("Le texte dit le vrai reste, et Codex ne parle pas au nom de ChatGPT")
    func texts() {
        func alert(_ p: AgentProviderID, _ used: Double, _ s: AgentQuotaScope = .shared) -> AgentQuotaAlert {
            AgentQuotaAlert(provider: p, window: AgentQuotaWindow(id: "s", duration: nil, percentUsed: used, resetsAt: t0 + 85 * minute, period: .session, scope: s)!, level: 20)
        }
        #expect(AgentQuotaAlerts.title(alert(.claudeCode, 82)) == tr("%@ · %d%% left", "Claude", 18))
        #expect(AgentQuotaAlerts.title(alert(.codex, 95, .unconfirmed)) == tr("%@ · %d%% left", "Codex", 5))
        #expect(AgentQuotaAlerts.title(alert(.claudeCode, 100, .model("Opus"))) == tr("%@ · Quota used up", "Claude Opus"))
        #expect(AgentQuotaAlerts.detail(alert(.claudeCode, 82), now: t0) == tr("Session") + " · " + tr("resets in %@", tr("%d h %02d", 1, 25)))
    }
}

// MARK: - Centre

private final class FakeReader: AgentQuotaReader, @unchecked Sendable {
    let provider: AgentProviderID
    private let lock = NSLock()
    private var _next: AgentQuotaState = .unavailable(.failed), _count = 0, _hold = false
    init(_ p: AgentProviderID) { provider = p }
    var next: AgentQuotaState { get { lock.withLock { _next } } set { lock.withLock { _next = newValue } } }
    var count: Int { lock.withLock { _count } }
    var hold: Bool { get { lock.withLock { _hold } } set { lock.withLock { _hold = newValue } } }

    func read() async -> AgentQuotaState {
        lock.withLock { _count += 1 }
        while hold, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        return Task.isCancelled ? .unavailable(.cancelled) : next
    }
}

@MainActor
@Suite("Quotas : lectures, mémoire et alertes", .serialized)
final class AgentQuotaCenterTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nlqc-\(UUID().uuidString.prefix(8))")
    private let claude = FakeReader(.claudeCode), codex = FakeReader(.codex)
    private let activity: AgentActivity
    private var clock = t0
    private var delivered: [AgentQuotaAlert] = []
    private var store: AgentQuotaStore { AgentQuotaStore(file: folder.appendingPathComponent("Quotas/quotas.json")) }
    private lazy var center = make()

    init() { activity = AgentActivity(monitor: AgentMonitor(directory: folder.appendingPathComponent("Agents")), now: { t0 }) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func make() -> AgentQuotaCenter {
        let c = AgentQuotaCenter(readers: [claude, codex], store: store, activity: activity, usesTimers: false) { [unowned self] in clock }
        c.deliver = { [unowned self] in delivered.append($0); return true }
        return c
    }

    private func report(_ p: AgentProviderID, left: Double, reset: Double = 3 * hour) -> AgentQuotaState {
        .known(AgentQuotaReport(provider: p, readAt: clock, windows: [AgentQuotaWindow(id: "session", duration: nil, percentUsed: 100 - left, resetsAt: t0 + reset)!]))
    }

    private func settle(_ c: AgentQuotaCenter) async { while !c.reading.isEmpty { try? await Task.sleep(for: .milliseconds(1)) } }
    private func options(_ p: Set<AgentProviderID>, auto: Bool = true, on: Set<Int> = [20, 10, 5, 0]) -> AgentQuotaOptions {
        AgentQuotaOptions(providers: p, automatic: auto, interval: 15 * minute, thresholds: on)
    }

    @Test("Éteint : rien n'est lu, rien n'est écrit. Allumé : un seul fournisseur, celui choisi")
    func off() async {
        center.apply(AgentQuotaOptions())
        center.pageOpened(); center.tick(); center.refreshAll()
        #expect(claude.count + codex.count == 0 && activity.quotas.isEmpty && !FileManager.default.fileExists(atPath: store.file.path))
        claude.next = report(.claudeCode, left: 90)
        center.apply(options([.claudeCode]))
        #expect(activity.quotas == [.claudeCode: .unavailable(.neverRead)] && center.due(.claudeCode).map { $0 <= clock } == true)
        center.tick()
        #expect(activity.reading == [.claudeCode])
        await settle(center)
        #expect(claude.count == 1 && codex.count == 0 && activity.quotas[.claudeCode] == claude.next && activity.reading.isEmpty)
    }

    @Test("Jamais deux lectures à la fois, ni plus d'une par minute")
    func single() async {
        center.apply(options([.claudeCode]))
        claude.next = report(.claudeCode, left: 50)
        claude.hold = true
        for _ in 0..<20 { center.refreshAll(); center.pageOpened(); center.tick() }
        #expect(!center.canRead(.claudeCode))
        claude.hold = false
        await settle(center)
        for _ in 0..<20 { center.refreshAll(); center.pageOpened(); center.tick() }
        clock += 59
        center.refreshAll()
        #expect(claude.count == 1)
        clock += 1
        center.refreshAll()
        await settle(center)
        #expect(claude.count == 2)
    }

    @Test("Ouvrir la page : relu après cinq minutes, ou dès que la période est finie")
    func page() async {
        claude.next = report(.claudeCode, left: 50, reset: 3 * minute)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        clock += 2 * minute
        center.pageOpened(); await settle(center)
        #expect(claude.count == 1)
        clock += 1.5 * minute
        claude.next = report(.claudeCode, left: 100)
        center.pageOpened(); await settle(center)
        #expect(claude.count == 2, "un chiffre d'avant la réinitialisation n'est pas récent")
        clock += 5 * minute
        center.pageOpened(); await settle(center)
        #expect(claude.count == 3)
        center.apply(options([.claudeCode], auto: false))
        clock += hour
        center.pageOpened(); center.tick(); await settle(center)
        #expect(claude.count == 3 && center.due(.claudeCode) == nil, "sans actualisation automatique, seulement à la main")
        center.refreshAll(); await settle(center)
        #expect(claude.count == 4)
    }

    @Test("Échec : le dernier chiffre reste, signalé comme ancien ; déconnecté, il s'en va")
    func failures() async {
        claude.next = report(.claudeCode, left: 50)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        guard let r = claude.next.report else { return }
        claude.next = .unavailable(.failed)
        clock += 15 * minute
        center.tick(); await settle(center)
        #expect(activity.quotas[.claudeCode] == .outdated(r, .failed))
        #expect(center.due(.claudeCode) == clock + 2 * minute)
        for _ in 0..<10 { center.pageOpened() }
        #expect(claude.count == 2, "ouvrir la page dix fois ne fait pas dix tentatives")
        clock += 2 * minute
        center.tick(); await settle(center)
        #expect(claude.count == 3 && center.due(.claudeCode) == clock + 5 * minute)
        claude.next = .unavailable(.signedOut)
        clock += hour
        center.tick(); await settle(center)
        #expect(activity.quotas[.claudeCode] == .unavailable(.signedOut) && store.load().isEmpty, "le compte a pu changer")
    }

    @Test("Veille et réseau : aucune lecture pendant, une seule après")
    func signals() async {
        claude.next = report(.claudeCode, left: 50)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        center.sleepChanged(true)
        #expect(center.alarmDate == nil, "aucun réveil programmé pendant la veille")
        clock += 2 * hour
        center.tick(); center.refreshAll(); center.pageOpened()
        #expect(claude.count == 1)
        center.sleepChanged(false); center.tick(); center.pageOpened(); await settle(center)
        #expect(claude.count == 2)
        center.networkChanged(false)
        clock += hour
        center.tick(); center.refreshAll(); await settle(center)
        #expect(claude.count == 2 && activity.quotas[.claudeCode]?.problem == .offline && activity.quotas[.claudeCode]?.report != nil)
        center.networkChanged(true); center.networkChanged(true); await settle(center)
        #expect(claude.count == 3 && activity.quotas[.claudeCode]?.problem == nil)
    }

    @Test("Réseau qui clignote : seul un retour qui tient relance une lecture")
    func flapping() async throws {
        claude.next = report(.claudeCode, left: 50)
        center.apply(options([.claudeCode]))
        center.pathChanged(false)
        center.pathChanged(true, settle: 0.05)
        center.pathChanged(false)
        try await Task.sleep(for: .milliseconds(150))
        center.tick()
        #expect(!center.online && claude.count == 0, "le retour annoncé avant la nouvelle coupure ne compte pas")
        center.pathChanged(true, settle: 0.05)
        try await Task.sleep(for: .milliseconds(150)); await settle(center)
        #expect(center.online && claude.count == 1)
    }

    @Test("Horloge reculée ou avancée : les lectures reprennent")
    func clockChange() async {
        claude.next = report(.claudeCode, left: 50)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        clock -= 48 * hour
        claude.next = report(.claudeCode, left: 49)
        #expect(center.due(.claudeCode) == clock)
        center.tick(); await settle(center)
        #expect(claude.count == 2)
        clock += 400 * hour
        center.pageOpened(); await settle(center)
        #expect(claude.count == 3)
    }

    @Test("Un fournisseur en panne ne touche pas l'autre")
    func isolation() async {
        claude.next = report(.claudeCode, left: 50)
        codex.next = .unavailable(.limited)
        center.apply(options([.claudeCode, .codex]))
        center.tick(); await settle(center)
        #expect(activity.quotas[.claudeCode]?.report != nil && activity.quotas[.codex] == .unavailable(.limited))
        #expect(center.due(.claudeCode) == clock + 15 * minute && center.due(.codex) == clock + 15 * minute)
    }

    @Test("Redémarrage : dernier chiffre retrouvé, aucune relecture inutile, aucune alerte répétée")
    func restart() async throws {
        claude.next = report(.claudeCode, left: 8)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        #expect(delivered.map(\.level) == [10])
        let fm = FileManager.default
        #expect(try fm.attributesOfItem(atPath: store.file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try fm.attributesOfItem(atPath: store.file.deletingLastPathComponent().path)[.posixPermissions] as? Int == 0o700)
        let second = make()
        second.apply(options([.claudeCode]))
        second.tick()
        #expect(claude.count == 1 && activity.quotas[.claudeCode] == claude.next, "lu il y a un instant")
        clock += 20 * minute
        second.tick(); await settle(second)
        clock += 2 * minute
        second.refreshAll(); await settle(second)
        #expect(claude.count == 3 && delivered.count == 1)
    }

    @Test("Une alerte qui n'a pas pu être montrée sera proposée à la lecture suivante")
    func undelivered() async {
        var shown = 0, ok = false
        center.deliver = { _ in shown += 1; return ok }
        claude.next = report(.claudeCode, left: 4)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        ok = true
        for _ in 0..<2 { clock += 2 * minute; center.refreshAll(); await settle(center) }
        #expect(shown == 2)
    }

    @Test("Décocher ou effacer pendant une lecture : la réponse ne revient pas")
    func erase() async {
        claude.next = report(.claudeCode, left: 50)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        #expect(center.hasData)
        clock += 2 * minute
        claude.hold = true
        center.refreshAll()
        center.erase()
        await settle(center)
        #expect(!center.hasData && !FileManager.default.fileExists(atPath: store.file.deletingLastPathComponent().path))
        #expect(activity.quotas == [.claudeCode: .unavailable(.neverRead)])
        claude.hold = false
        clock += 2 * minute
        center.refreshAll(); await settle(center)
        claude.hold = true
        clock += 2 * minute
        center.refreshAll()
        center.apply(AgentQuotaOptions())
        await settle(center)
        #expect(activity.quotas.isEmpty && !FileManager.default.fileExists(atPath: store.file.path))
    }

    @Test("Fichier abîmé, échangé entre fournisseurs ou impossible : ignoré")
    func damaged() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for bad in ["", "{", #"{"codex":{"alerted":{},"report":{"provider":"claude-code","readAt":0,"windows":[]}}}"#,
                    #"{"claude-code":{"alerted":{},"report":{"provider":"claude-code","readAt":0,"windows":[{"id":"a","percentUsed":-500,"scope":{"shared":{}}}]}}}"#] {
            try Data(bad.utf8).write(to: store.file)
            #expect(store.load().isEmpty, "\(bad)")
        }
        // Le même fichier, sain, se lit : les refus ci-dessus viennent bien de ce qui est abîmé.
        try Data(#"{"claude-code":{"alerted":{},"report":{"provider":"claude-code","readAt":0,"windows":[{"id":"a","percentUsed":50,"scope":{"shared":{}}}]}}}"#.utf8).write(to: store.file)
        #expect(store.load()[.claudeCode]?.report?.windows.first?.percentLeft == 50)
    }

    @Test("Ce qui est gardé : des chiffres et des heures, rien d'autre")
    func content() async throws {
        claude.next = report(.claudeCode, left: 8)
        center.apply(options([.claudeCode]))
        center.tick(); await settle(center)
        let text = try String(contentsOf: store.file, encoding: .utf8)
        let words = Set(text.split { !$0.isLetter }.map(String.init))
        #expect(words.isSubset(of: ["claude", "code", "report", "alerted", "provider", "readAt", "windows", "id", "session", "percentUsed", "resetsAt", "scope", "unconfirmed", "level", "E"]), "\(words)")
    }
}

@MainActor
@Suite("Quotas : agents lus par cette version")
struct AgentQuotaSupportTests {
    @Test("Claude et Codex dans la version publique ; sans la lecture de Claude, il n'est ni lu ni proposé")
    func supported() throws {
        let name = testDefaultsName()
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        d.set(true, forKey: "quotaClaude"); d.set(true, forKey: "quotaCodex")
        let s = Settings(d)
        #expect(s.quotaOptions(supporting: [.codex]).providers == [.codex])
        #expect(s.quotaOptions(supporting: Set(AgentProviderID.allCases)).providers == Set(AgentProviderID.allCases))
        #expect(s.quotaOptions.providers == AgentQuotaSupport.providers)
        #if VELA_NO_CLAUDE_QUOTA
        #expect(AgentQuotaSupport.providers == [.codex])
        #else
        #expect(AgentQuotaSupport.providers == [.claudeCode, .codex])
        #endif
    }
}
