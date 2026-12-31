import AgentBridge
import Foundation
import Testing
@testable import NotchLoft

/// Fabrique d'événements synthétiques : aucune vraie session, aucun vrai agent.
struct AgentScript {
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    static let process = AgentProcessIdentity(pid: 4242, startedAt: 1)

    var provider = AgentProviderID.claudeCode
    var session = "s1"
    var process: AgentProcessIdentity? = AgentScript.process

    func token(_ s: String) -> AgentToken { AgentToken(digest: s, provider: provider) }

    func make(_ event: AgentEvent, _ at: Double, turn: String? = "t1", tool: String? = nil, agent: String? = nil,
              failure: AgentFailure? = nil, background: Int? = nil) -> AgentMessage {
        AgentMessage(provider: provider, event: event, session: token(session), turn: turn.map(token), agent: agent.map(token),
                     tool: tool.map(token), at: Self.t0 + at, failure: failure ?? (event == .turnFailed ? .server : nil), background: background)
    }

    var key: AgentSessionKey { AgentSessionKey(provider: provider, session: token(session)) }
}

extension AgentSessionBook {
    /// Reçoit chaque message à l'instant où il est émis.
    mutating func play(_ script: AgentScript = AgentScript(), _ messages: AgentMessage...) {
        for m in messages { receive(m, process: script.process, now: m.at) }
    }

    func snapshot(_ script: AgentScript = AgentScript(), at: Double) -> AgentSessionSnapshot? {
        overview(at: AgentScript.t0 + at).sessions.first { $0.id == script.key }
    }

    func phase(_ script: AgentScript = AgentScript(), at: Double) -> AgentPhase? { snapshot(script, at: at)?.phase }
}

@Suite("Agents : états")
struct AgentStateTests {
    let s = AgentScript()

    // MARK: Table complète des transitions

    private static let columns = ["start", "turn", "attempt", "activity", "permission", "answer", "idle", "finish", "finish+2", "fail", "interrupt", "end", "exit"]
    /// i inactif, w en cours, p autorisation, a réponse attendue, f terminé, x interrompu, e erreur, u inconnu, - plus affiché
    private static let table: [(String, String)] = [
        ("i", "i w w w p a i f w e x - -"),
        ("w", "i w w w p a i f w e x u u"),
        ("p", "i w p w p p i f w e x u u"),
        ("a", "i w a w p a i f w e x u u"),
        ("f", "i w f w p a f f w e f f f"),
        ("x", "i w x x x x x x x x x x x"),
        ("e", "i w w w p a e f w e x e e"),
        ("u", "i w e u u u u f u e x u u"),
    ]

    private func letter(_ p: AgentPhase?) -> String {
        switch p {
        case nil: "-"
        case .inactive: "i"
        case .working: "w"
        case .waitingForPermission: "p"
        case .waitingForAnswer: "a"
        case .finished: "f"
        case .interrupted: "x"
        case .failed: "e"
        case .unknown: "u"
        }
    }

    @Test("Chaque état face à chaque événement", arguments: table.map(\.0))
    func transitions(from: String) throws {
        let expected = try #require(Self.table.first { $0.0 == from }).1.split(separator: " ").map(String.init)
        for (column, want) in zip(Self.columns, expected) {
            var book = AgentSessionBook()
            book.play(s, s.make(.sessionStarted, 0, turn: nil))
            if from != "i" { book.play(s, s.make(.turnStarted, 1)) }
            switch from {
            case "p": book.play(s, s.make(.permissionRequested, 2, tool: "Bash"))
            case "a": book.play(s, s.make(.answerRequested, 2, tool: "Ask"))
            case "f": book.play(s, s.make(.turnFinished, 2, background: 0))
            case "x": book.play(s, s.make(.interrupted, 2))
            case "e": book.play(s, s.make(.turnFailed, 2))
            case "u": book.processExited(AgentScript.process, now: AgentScript.t0 + 2)
            default: break
            }
            #expect(letter(book.phase(at: 2)) == from, "préparation de \(from)")
            switch column {
            case "start": book.play(s, s.make(.sessionStarted, 3, turn: nil))
            case "turn": book.play(s, s.make(.turnStarted, 3, turn: "t2"))
            case "attempt": book.play(s, s.make(.attemptFailed, 3))
            case "activity": book.play(s, s.make(.activity, 3))
            case "permission": book.play(s, s.make(.permissionRequested, 3, tool: "Edit"))
            case "answer": book.play(s, s.make(.answerRequested, 3, tool: "Plan"))
            case "idle": book.play(s, s.make(.idle, 3))
            case "finish": book.play(s, s.make(.turnFinished, 3, background: 0))
            case "finish+2": book.play(s, s.make(.turnFinished, 3, background: 2))
            case "fail": book.play(s, s.make(.turnFailed, 3))
            case "interrupt": book.play(s, s.make(.interrupted, 3))
            case "end": book.play(s, s.make(.sessionEnded, 3))
            default: book.processExited(AgentScript.process, now: AgentScript.t0 + 3)
            }
            #expect(letter(book.phase(at: 3)) == want, "\(from) + \(column)")
        }
    }

    // MARK: Déroulés

    @Test("Session normale : ouverte, en cours, terminée, fermée, oubliée")
    func normal() {
        var b = AgentSessionBook()
        b.play(s, s.make(.sessionStarted, 0, turn: nil))
        #expect(b.phase(at: 0) == .inactive)
        b.play(s, s.make(.turnStarted, 10), s.make(.activity, 20, tool: "Bash"))
        #expect(b.snapshot(at: 60)?.since == AgentScript.t0 + 10 && b.phase(at: 60) == .working)
        b.play(s, s.make(.turnFinished, 70, background: 0), s.make(.sessionEnded, 71))
        #expect(b.phase(at: 71) == .finished && b.snapshot(at: 71)?.isEnded == true)
        #expect(b.watchedProcesses.isEmpty)
        b.prune(now: AgentScript.t0 + 71 + 301)
        #expect(b.sessions.isEmpty)
    }

    @Test("Le silence n'est jamais une réussite")
    func silence() {
        var watched = AgentSessionBook(), blind = AgentSessionBook()
        var noProcess = s
        noProcess.process = nil
        watched.play(s, s.make(.turnStarted, 0))
        blind.play(noProcess, noProcess.make(.turnStarted, 0))
        for hours in 0..<48 {
            let at = Double(hours) * 3600 + 1
            // Un processus vivant ne prouve pas que la session travaille encore : l'app Codex en garde un seul pour toutes.
            #expect(watched.phase(at: at) == (hours < 2 ? .working : .unknown(.silent)))
            #expect(blind.phase(at: at) == (hours == 0 ? .working : .unknown(.silent)))
        }
        blind.play(noProcess, noProcess.make(.activity, 7200))
        #expect(blind.phase(at: 7200) == .working)
        watched.play(s, s.make(.activity, 9000))
        #expect(watched.phase(at: 9000) == .working && watched.phase(at: 9000 + 7200) == .unknown(.silent))
        watched.prune(now: AgentScript.t0 + 9000 + 12 * 3600)
        #expect(watched.sessions.isEmpty)
    }

    @Test("Codex, réseau coupé : pas d'erreur annoncée tant qu'un essai doit encore suivre")
    func retryBackoff() {
        let x = AgentScript(provider: .codex)
        var b = AgentSessionBook()
        b.play(x, x.make(.turnStarted, 0), x.make(.attemptFailed, 1))
        #expect(b.phase(x, at: 30) == .working && b.phase(x, at: 31) == .failed(.lastAttempt), "sans autre essai : le délai habituel")
        // Délais relevés sur le vrai Codex : 5, 10, 20 s, puis 40.
        b.play(x, x.make(.activity, 6), x.make(.attemptFailed, 7), x.make(.activity, 17), x.make(.attemptFailed, 18), x.make(.activity, 38), x.make(.attemptFailed, 39))
        #expect(b.phase(x, at: 78) == .working && b.phase(x, at: 98.9) == .working)
        #expect(b.nextChange(after: AgentScript.t0 + 40) == AgentScript.t0 + 99)
        #expect(b.phase(x, at: 99) == .failed(.lastAttempt))
        b.play(x, x.make(.turnStarted, 200, turn: "t2"), x.make(.attemptFailed, 201, turn: "t2"))
        #expect(b.phase(x, at: 231) == .failed(.lastAttempt), "une nouvelle demande repart de zéro")
    }

    @Test("Codex : une demande dont la fenêtre a été fermée n'attend pas sans fin, même si son service vit encore")
    func abandonedWait() {
        let x = AgentScript(provider: .codex)
        var b = AgentSessionBook()
        b.play(x, x.make(.turnStarted, 0), x.make(.permissionRequested, 5, tool: "Bash"))
        #expect(b.phase(x, at: 7000) == .waitingForPermission && b.phase(x, at: 5 + 7200) == .unknown(.silent))
        b.play(x, x.make(.activity, 8000, tool: "Bash"))
        #expect(b.phase(x, at: 8000) == .working, "la réponse arrive tard : l'état redevient exact")
        b.prune(now: AgentScript.t0 + 8000 + 12 * 3600)
        #expect(b.sessions.isEmpty)
    }

    @Test("Une demande sans réponse attend toute la nuit, tant que l'agent vit")
    func patientWait() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.permissionRequested, 5, tool: "Bash"))
        b.prune(now: AgentScript.t0 + 40 * 3600)
        #expect(b.phase(at: 40 * 3600) == .waitingForPermission && b.nextChange(after: AgentScript.t0 + 60) == nil)
        b.processExited(AgentScript.process, now: AgentScript.t0 + 41 * 3600)
        #expect(b.phase(at: 41 * 3600) == .unknown(.processExited))
    }

    @Test("Autorisation, puis reprise : seul l'outil concerné lève l'attente")
    func permission() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.permissionRequested, 5, tool: "Bash"))
        b.play(s, s.make(.permissionRequested, 11))   // rappel sans outil
        #expect(b.phase(at: 11) == .waitingForPermission && b.snapshot(at: 11)?.since == AgentScript.t0 + 5)
        b.play(s, s.make(.activity, 12, tool: "Read"), s.make(.activity, 13, tool: "Bash", agent: "sub"))
        #expect(b.phase(at: 13) == .waitingForPermission)
        b.play(s, s.make(.activity, 14, tool: "Bash"))
        #expect(b.phase(at: 14) == .working && b.snapshot(at: 14)?.since == AgentScript.t0)
    }

    @Test("Autorisation et question en même temps : chacune se lève séparément")
    func twoWaits() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.answerRequested, 1, tool: "Ask"), s.make(.permissionRequested, 2, tool: "Bash", agent: "sub"))
        #expect(b.phase(at: 2) == .waitingForPermission)
        b.play(s, s.make(.activity, 3, tool: "Bash", agent: "sub"))
        #expect(b.phase(at: 3) == .waitingForAnswer)
        b.play(s, s.make(.activity, 4, tool: "Ask"))
        #expect(b.phase(at: 4) == .working)
    }

    @Test("Interruption : le résultat tardif de l'outil coupé ne relance rien, une nouvelle demande si")
    func interruption() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.interrupted, 5), s.make(.activity, 6, tool: "Bash"))
        #expect(b.phase(at: 6) == .interrupted)
        b.play(s, s.make(.turnStarted, 7, turn: "t2"), s.make(.interrupted, 8, turn: "t1"))
        #expect(b.phase(at: 8) == .working)
    }

    @Test("Tâches de fond : pas de fin tant qu'il en reste")
    func background() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.turnFinished, 10, background: 2))
        #expect(b.phase(at: 10) == .working && b.snapshot(at: 10)?.isBackgroundOnly == true)
        b.play(s, s.make(.idle, 70))
        #expect(b.phase(at: 70) == .working)
        // L'agent est réveillé par une tâche, avec le même tour.
        b.play(s, s.make(.turnStarted, 80))
        #expect(b.snapshot(at: 80)?.isBackgroundOnly == false)
        b.play(s, s.make(.activity, 81, tool: "Bash"), s.make(.turnFinished, 90, background: 0))
        #expect(b.phase(at: 90) == .finished)
        // Fermée avec une tâche en route : son sort est inconnu.
        var c = AgentSessionBook()
        c.play(s, s.make(.turnStarted, 0), s.make(.turnFinished, 10, background: 1), s.make(.sessionEnded, 11))
        #expect(c.phase(at: 11) == .unknown(.endedWithoutOutcome))
    }

    @Test("Un sous-agent ne termine, n'interrompt ni ne relance l'agent principal")
    func subagents() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0))
        for e in [AgentEvent.turnFinished, .turnFailed, .interrupted, .attemptFailed] { b.play(s, s.make(e, 1, agent: "sub")) }
        #expect(b.phase(at: 60) == .working)
        b.play(s, s.make(.turnFinished, 61, background: 0), s.make(.activity, 62, tool: "Bash", agent: "sub"))
        #expect(b.phase(at: 62) == .finished)
    }

    @Test("Codex : un essai raté n'est une erreur que si rien ne suit")
    func codexRetry() {
        let c = AgentScript(provider: .codex)
        var b = AgentSessionBook()
        b.play(c, c.make(.turnStarted, 0), c.make(.attemptFailed, 5))
        #expect(b.phase(c, at: 34) == .working)
        #expect(b.nextChange(after: AgentScript.t0 + 5) == AgentScript.t0 + 35)
        #expect(b.phase(c, at: 35) == .failed(.lastAttempt))
        b.play(c, c.make(.activity, 50))
        #expect(b.phase(c, at: 50) == .working)
        b.play(c, c.make(.attemptFailed, 51), c.make(.activity, 53), c.make(.turnFinished, 60))
        #expect(b.phase(c, at: 200) == .finished)
        // Fermeture propre juste après l'échec, comme observé avec le vrai Codex.
        b.play(c, c.make(.turnStarted, 210, turn: "t2"), c.make(.attemptFailed, 211, turn: "t2"), c.make(.sessionEnded, 212, turn: nil))
        #expect(b.phase(c, at: 212) == .failed(.lastAttempt))
    }

    @Test("Claude Code : erreur, puis nouvelle demande")
    func errorThenRetry() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0), s.make(.turnFailed, 5, failure: .rateLimit))
        #expect(b.phase(at: 5) == .failed(.rateLimit))
        b.play(s, s.make(.turnStarted, 6, turn: "t2"), s.make(.turnFinished, 9, turn: "t2", background: 0))
        #expect(b.phase(at: 9) == .finished)
    }

    @Test("Processus tué : inconnu ; une fin déjà connue reste une fin")
    func killed() {
        var b = AgentSessionBook()
        let other = AgentScript(session: "s2"), idle = AgentScript(session: "s3")
        b.play(s, s.make(.turnStarted, 0))
        b.play(other, other.make(.turnStarted, 0), other.make(.turnFinished, 1, background: 0))
        b.play(idle, idle.make(.sessionStarted, 0, turn: nil))
        b.processExited(AgentScript.process, now: AgentScript.t0 + 2)
        #expect(b.phase(at: 2) == .unknown(.processExited))
        #expect(b.phase(other, at: 2) == .finished)
        #expect(b.phase(idle, at: 2) == nil)
        // Le dernier message avait simplement pris du retard : il est remis avant la disparition.
        b.receive(s.make(.turnFinished, 1, background: 0), process: nil, now: AgentScript.t0 + 3)
        #expect(b.phase(at: 3) == .finished)
    }

    @Test("Redémarrage : la mort de l'ancien processus n'atteint pas la session reprise")
    func restart() {
        var b = AgentSessionBook()
        var again = s
        again.process = AgentProcessIdentity(pid: 4242, startedAt: 2)   // même numéro, autre processus
        b.play(s, s.make(.turnStarted, 0))
        b.play(again, again.make(.sessionStarted, 5, turn: nil), again.make(.turnStarted, 6, turn: "t2"))
        b.processExited(AgentScript.process, now: AgentScript.t0 + 7)
        #expect(b.phase(at: 7) == .working)
        b.processExited(again.process!, now: AgentScript.t0 + 8)
        #expect(b.phase(at: 8) == .unknown(.processExited))
        // Reprise après une mort : la session repart sans garder l'ancien processus.
        again.process = nil
        b.play(again, again.make(.sessionStarted, 9, turn: nil))
        #expect(b.phase(at: 9) == .inactive && b.watchedProcesses.isEmpty)
    }

    @Test("Reprise annoncée en retard : la mort de l'ancien processus, déjà notée, ne compte plus")
    func lateRestart() {
        var b = AgentSessionBook()
        var again = s
        again.process = AgentProcessIdentity(pid: 5353, startedAt: 9)
        b.play(s, s.make(.turnStarted, 0))
        b.processExited(AgentScript.process, now: AgentScript.t0 + 7)
        #expect(b.phase(at: 7) == .unknown(.processExited))
        b.receive(again.make(.sessionStarted, 5, turn: nil), process: again.process, now: AgentScript.t0 + 8)
        b.receive(again.make(.turnStarted, 6, turn: "t2"), process: again.process, now: AgentScript.t0 + 8)
        #expect(b.phase(at: 8) == .working && b.watchedProcesses == [again.process!])
    }

    // MARK: Ordre et doublons

    @Test("L'ordre d'arrivée et les doublons ne changent pas le résultat", arguments: 0..<40)
    func anyOrder(seed: Int) {
        var random = SplitMix(state: UInt64(seed) &+ 1)
        let events: [AgentEvent] = [.turnStarted, .activity, .permissionRequested, .answerRequested, .attemptFailed,
                                    .turnFinished, .turnFailed, .interrupted, .idle, .sessionEnded, .sessionStarted]
        let story = (0..<24).map { i -> AgentMessage in
            let e = events[Int(random.next() % UInt64(events.count))]
            return s.make(e, Double(i / 2), turn: "t\(i / 8)", tool: [.activity, .permissionRequested, .answerRequested].contains(e) ? "x\(random.next() % 2)" : nil,
                          background: e == .turnFinished ? Int(random.next() % 2) : nil)
        }
        let end = AgentScript.t0 + 30
        var straight = AgentSessionBook(), shuffled = AgentSessionBook()
        for m in story { straight.receive(m, process: s.process, now: end) }
        for m in (story + story).shuffled(using: &random) { shuffled.receive(m, process: s.process, now: end) }
        #expect(straight.overview(at: end) == shuffled.overview(at: end))
    }

    @Test("Un message d'avant le journal est ignoré, le journal reste borné")
    func tooLate() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 0))
        for i in 1...200 { b.play(s, s.make(.activity, Double(i), tool: "Bash")) }
        let accepted = b.receive(s.make(.turnFinished, 0.5, background: 0), process: s.process, now: AgentScript.t0 + 201)
        #expect(!accepted && b.phase(at: 201) == .working)
    }

    @Test("Horloge reculée : la session repart au lieu de rester bloquée")
    func clockBack() {
        var b = AgentSessionBook()
        b.play(s, s.make(.turnStarted, 7200), s.make(.turnFinished, 0, background: 0))
        #expect(b.phase(at: 0) == .finished)
    }

    // MARK: Plusieurs sessions

    @Test("Plusieurs sessions et agents : indépendants, le plus pressant d'abord")
    func many() {
        let a = AgentScript(session: "a"), b = AgentScript(session: "b"), c = AgentScript(provider: .codex, session: "a")
        var book = AgentSessionBook()
        book.play(a, a.make(.turnStarted, 0), a.make(.turnFinished, 9, background: 0))
        book.play(b, b.make(.turnStarted, 1))
        book.play(c, c.make(.turnStarted, 2), c.make(.permissionRequested, 8, tool: "Bash"))
        let o = book.overview(at: AgentScript.t0 + 10), now = AgentScript.t0 + 10
        #expect(o.sessions.count == 3 && o.sessions(of: .claudeCode).count == 2)
        #expect(o.headline(at: now, outcomeLifetime: 4)?.id == c.key)
        // Une session finit, l'autre travaille encore : jamais « Terminé » pour l'ensemble.
        #expect(o.headline(at: now, outcomeLifetime: 4, provider: .claudeCode)?.phase == .working)
        book.play(b, b.make(.turnFinished, 10, background: 0))
        let done = book.overview(at: now)
        #expect(done.headline(at: now, outcomeLifetime: 4, provider: .claudeCode)?.id == b.key)
        #expect(done.headline(at: now + 5, outcomeLifetime: 4, provider: .claudeCode) == nil)
    }

    @Test("Nettoyage : nombre borné, les sessions actives gardées en dernier")
    func bounded() {
        var b = AgentSessionBook()
        let active = AgentScript(session: "active")
        b.play(active, active.make(.turnStarted, 0))
        for i in 1...300 {
            let x = AgentScript(session: "n\(i)")
            b.play(x, x.make(.turnStarted, Double(i)), x.make(.turnFinished, Double(i) + 0.5, background: 0))
        }
        #expect(b.sessions.count == 64 && b.phase(active, at: 400) == .working)
        b.prune(now: AgentScript.t0 + 13 * 3600)
        #expect(b.sessions.isEmpty, "même en cours : sans nouvelles depuis douze heures, elle n'apprend plus rien")
    }

    @Test("Quotas : aucune valeur inventée ni périmée")
    func quotas() throws {
        let t = AgentScript.t0
        #expect(AgentQuotaWindow(id: "w", duration: 18000, percentUsed: 101, resetsAt: nil) == nil)
        #expect(AgentQuotaWindow(id: "w", duration: 18000, percentUsed: .nan, resetsAt: nil) == nil)
        #expect(AgentQuotaWindow(id: "w", duration: 0, percentUsed: 1, resetsAt: nil) == nil)
        let w = try #require(AgentQuotaWindow(id: "w", duration: nil, percentUsed: 42, resetsAt: t + 60))
        let r = AgentQuotaReport(provider: .codex, readAt: t, windows: [w])
        #expect(r.currentWindows(at: t) == [w] && r.currentWindows(at: t + 60).isEmpty)
    }
}

/// Hasard reproductible.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
