import AgentBridge
import Foundation
import Testing
@testable import NotchLoft

@Suite("Agents : protocole et confidentialité")
struct AgentMessageTests {
    let now = AgentScript.t0
    let valid = AgentScript().make(.turnFinished, 0, background: 1)

    private func json(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var o = try #require(try JSONSerialization.jsonObject(with: valid.encoded()) as? [String: Any])
        change(&o)
        return try JSONSerialization.data(withJSONObject: o)
    }

    @Test("Aller et retour, sans perte")
    func roundTrip() throws {
        var m = AgentScript().make(.permissionRequested, -0.125, tool: "Bash", agent: "sub")
        m.pid = 4242
        #expect(try AgentMessage.decode(m.encoded(), now: now) == m)
        #expect(try AgentMessage.decode(valid.encoded(), now: now) == valid)
        #expect(m.encoded().count < AgentMessage.maxBytes / 2)
    }

    @Test("Tout ce qui n'est pas exactement attendu est refusé")
    func rejected() throws {
        func refuse(_ data: Data, _ why: AgentMessage.Rejection, line: Int = #line) {
            #expect(throws: why, "ligne \(line)") { try AgentMessage.decode(data, now: now) }
        }
        for bad in ["", "{", "[]", "null", "42", "\"texte\"", "{}", "{\"v\":\"1\"}", "\u{0}\u{1}\u{2}"] { refuse(Data(bad.utf8), .malformed) }
        refuse(Data([0xFF, 0xFE, 0x80]), .malformed)
        refuse(try json { $0["v"] = 2 }, .unsupportedVersion)
        for extra in ["prompt", "cwd", "transcript_path", "last_assistant_message", "tool_input", "V"] {
            refuse(try json { $0[extra] = "x" }, .unknownField)
        }
        for (field, value) in [("session", "/Users/quelquun/projet" as Any), ("session", valid.session.hex.uppercased()), ("session", valid.session.hex + "0"),
                               ("session", NSNull()), ("turn", 12), ("id", ""), ("event", "turn.success"), ("provider", "autre"), ("at", "hier"), ("at", true),
                               ("pid", 0), ("pid", 1), ("pid", -5), ("pid", 1 << 40), ("background", -1), ("background", 1000), ("background", 1.5),
                               ("failure", "rate_limit"), ("tool", valid.session.hex)] {
            refuse(try json { $0[field] = value }, .invalidValue)
        }
        for field in ["id", "session", "at", "provider", "event"] { refuse(try json { $0[field] = nil }, .invalidValue) }
        refuse(try json { $0["background"] = nil; $0["event"] = "turn.fail" }, .invalidValue)
        refuse(try json { $0["background"] = nil; $0["event"] = "turn.fail"; $0["failure"] = "last_attempt" }, .invalidValue)
        refuse(valid.encoded() + Data(repeating: 32, count: 1024), .tooLarge)
        var late = valid
        late.at = now + 11
        refuse(late.encoded(), .outOfTime)
        late.at = now - 86_401
        refuse(late.encoded(), .outOfTime)
    }

    @Test("Un agent ne peut pas annoncer ce qu'il ne sait pas dire")
    func capabilities() {
        for (p, e) in [(AgentProviderID.codex, AgentEvent.turnFailed), (.codex, .idle), (.claudeCode, .attemptFailed)] {
            let m = AgentScript(provider: p).make(e, 0)
            #expect(throws: AgentMessage.Rejection.notSupportedByProvider) { try AgentMessage.decode(m.encoded(), now: now) }
        }
    }

    // MARK: Traduction

    private static let canaries = ["CANARI-prompt", "CANARI-reponse", "CANARI-code", "/Users/canari", "CANARI-erreur", "CANARI-session", "CANARI-tour", "CANARI-outil", "CANARI-agent"]

    /// Un événement tel que les agents en envoient, chaque champ libre portant une marque reconnaissable.
    private func hook(_ name: String, _ extra: [String: Any] = [:]) -> Data {
        var o: [String: Any] = [
            "hook_event_name": name, "session_id": "CANARI-session", "prompt_id": "CANARI-tour", "turn_id": "CANARI-tour",
            "transcript_path": "/Users/canari/t.jsonl", "cwd": "/Users/canari/projet", "prompt": "CANARI-prompt",
            "last_assistant_message": "CANARI-reponse", "message": "CANARI-reponse", "title": "CANARI-reponse", "session_title": "CANARI-prompt",
            "error_details": "CANARI-erreur", "agent_id": "CANARI-agent", "agent_type": "CANARI-agent", "tool_name": "CANARI-outil",
            "tool_input": ["command": "CANARI-code"], "tool_response": "CANARI-code", "model": "m",
        ]
        o.merge(extra) { $1 }
        return try! JSONSerialization.data(withJSONObject: o)
    }

    private static let claude: [(String, [String: String], AgentEvent?)] = [
        ("SessionStart", ["source": "startup"], .sessionStarted), ("SessionStart", ["source": "compact"], nil), ("UserPromptSubmit", [:], .turnStarted),
        ("PreToolUse", ["tool_name": "AskUserQuestion"], nil), ("PermissionRequest", ["tool_name": "AskUserQuestion"], .answerRequested),
        ("PermissionRequest", [:], .permissionRequested), ("PermissionRequest", ["tool_name": "ExitPlanMode"], .answerRequested),
        ("PostToolUse", [:], .activity), ("PostToolUseFailure", [:], .activity), ("Elicitation", [:], .answerRequested), ("ElicitationResult", [:], .activity),
        ("Notification", ["notification_type": "permission_prompt"], .permissionRequested), ("Notification", ["notification_type": "idle_prompt"], .idle),
        ("Notification", ["notification_type": "elicitation_dialog"], .answerRequested), ("Notification", ["notification_type": "quota_auto_resume_fired"], .activity),
        ("Notification", ["notification_type": "auth_success"], nil), ("Stop", [:], .turnFinished), ("StopFailure", ["error": "rate_limit"], .turnFailed),
        ("StopFailure", ["error": "CANARI-erreur"], .turnFailed), ("Interrupt", ["source": "user"], .interrupted), ("SessionEnd", ["reason": "other"], .sessionEnded),
        ("SubagentStop", [:], nil), ("InconnuDemain", [:], nil),
    ]
    private static let codex: [(String, [String: String], AgentEvent?)] = [
        ("SessionStart", ["source": "startup"], .sessionStarted), ("UserPromptSubmit", [:], .turnStarted), ("PermissionRequest", [:], .permissionRequested),
        ("PreToolUse", ["tool_name": "Bash"], nil), ("PreToolUse", ["tool_name": "request_user_input"], .answerRequested),
        ("PostToolUse", [:], .activity), ("PreModelRequest", [:], .activity), ("PostModelRequest", ["status": "completed"], .activity),
        ("PreModelRequest", ["kind": "sampling"], .activity), ("PreModelRequest", ["kind": "foreground_compaction"], nil),
        ("PostModelRequest", ["kind": "foreground_compaction", "status": "completed"], nil), ("PostModelRequest", ["kind": "foreground_compaction", "status": "failed"], nil),
        ("PostModelRequest", ["status": "failed", "error": "CANARI-erreur"], .attemptFailed), ("PostModelRequest", ["status": "cancelled"], nil),
        ("Stop", [:], .turnFinished), ("Interrupt", [:], .interrupted), ("SessionEnd", ["reason": "other"], .sessionEnded), ("SubagentStop", [:], nil),
    ]

    @Test("Traduction de chaque événement, sans qu'aucune donnée personnelle ne passe", arguments: AgentProviderID.allCases)
    func translation(provider: AgentProviderID) throws {
        for (name, extra, want) in provider == .codex ? Self.codex : Self.claude {
            let m = AgentHook(hook(name, extra)).flatMap { provider.adapter.message(from: $0, at: now, pid: 4242) }
            #expect(m?.event == want, "\(name) \(extra)")
            guard let m else { continue }
            let wantsTool = !["SessionStart", "UserPromptSubmit", "PreModelRequest", "PostModelRequest", "Elicitation", "ElicitationResult",
                              "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd"].contains(name)
            func token(_ s: String) -> AgentToken { AgentToken(digest: s, provider: provider) }
            #expect(m.session == token("CANARI-session") && m.turn == token("CANARI-tour") && m.agent == token("CANARI-agent"))
            #expect(m.tool == (wantsTool ? token(extra["tool_name"] ?? "CANARI-outil") : nil), "\(name)")
            let sent = m.encoded()
            #expect(try AgentMessage.decode(sent, now: now) == m, "\(name)")
            var book = AgentSessionBook()
            book.receive(m, process: AgentScript.process, now: now)
            var exposed = ""
            dump(book, to: &exposed)
            dump(book.overview(at: now), to: &exposed)
            for text in [String(decoding: sent, as: UTF8.self), exposed] {
                #expect(!text.localizedCaseInsensitiveContains("canari"), "\(name)")
                for c in Self.canaries { #expect(!text.contains(c)) }
            }
        }
    }

    @Test("Codex : un fil interne, que Codex n'enregistre pas, n'annonce rien")
    func hiddenCodexThread() throws {
        for (name, extra, want) in Self.codex where want != nil {
            func message(_ transcript: Any) throws -> AgentMessage? {
                let data = hook(name, (extra as [String: Any]).merging(["transcript_path": transcript]) { $1 })
                for size in [1, 7, data.count] {
                    #expect(read(data, by: size)?.hasNoTranscript == (transcript is NSNull), "\(name)")
                }
                return try #require(AgentHook(data)).message(by: .codex, at: now)
            }
            #expect(try message(NSNull()) == nil, "\(name)")
            #expect(try message("/Users/CANARI/null.jsonl")?.event == want, "\(name)")
        }
        // Le chemin n'est ni gardé, ni même copié ; et Claude Code n'est pas concerné.
        let h = try #require(AgentHook(hook("Stop", ["transcript_path": "/Users/CANARI/a.jsonl"])))
        var kept = ""
        dump(h, to: &kept)
        #expect(!kept.contains("a.jsonl"))
        #expect(try #require(AgentHook(hook("Stop", ["transcript_path": NSNull()]))).message(by: .claudeCode, at: now)?.event == .turnFinished)
        #expect(try #require(AgentHook(hook("Stop", ["tool_input": ["transcript_path": NSNull()]]))).message(by: .codex, at: now)?.event == .turnFinished)
    }

    @Test("Tâches de fond : seul leur nombre passe")
    func backgroundCount() {
        let tasks = [["id": "1", "command": "CANARI-code"], ["id": "2", "description": "CANARI-code"]]
        func background(_ extra: [String: Any]) -> Int? {
            AgentHook(hook("Stop", extra)).flatMap { AgentProviderID.claudeCode.adapter.message(from: $0, at: now, pid: nil) }?.background
        }
        #expect(background(["background_tasks": tasks]) == 2)
        #expect(background(["background_tasks": [Any]()]) == 0)
        #expect(background(["background_tasks": ["a,b", ["x", "y"], 3, [1, 2, [3]]]]) == 4)
        #expect(background([:]) == nil)
    }

    @Test("Sans session, vide ou illisible : rien n'est envoyé")
    func unusable() {
        for data in [Data(), Data("[]".utf8), hook("Stop", ["session_id": ""]), hook("Stop", ["session_id": String(repeating: "x", count: 300)])] {
            #expect(AgentHook(data).flatMap { AgentProviderID.claudeCode.adapter.message(from: $0, at: now, pid: nil) } == nil)
        }
    }

    // MARK: Lecture au fil de l'eau

    private func read(_ data: Data, by size: Int) -> AgentHook? {
        var r = AgentHook.Reader()
        for i in stride(from: 0, to: data.count, by: size) { data[i..<min(i + size, data.count)].withUnsafeBytes { r.read($0) } }
        return r.finish()
    }

    @Test("Seuls les champs du premier niveau comptent, quel que soit le découpage")
    func reader() throws {
        let trap = #"{"session_id":"FAUX","hook_event_name":"FAUX","a":[{"tool_name":"FAUX"}],"t":"\"session_id\":\"FAUX\" }]\\"}"#
        let raw = Data(#" { "tool_input" : \#(trap), "session_id" : "vrai" , "prompt":"\"}, \"session_id\": \"FAUX\"", "n":-1.5e3,"b":true,"z":null, "hook_event_name":"Stop","background_tasks":[\#(trap),{}] } "#.utf8)
        for size in [1, 2, 3, 7, 64, 10_000] {
            let h = try #require(read(raw, by: size), "découpage \(size)")
            #expect(!Mirror(reflecting: h).children.map { "\($0.value)" }.joined().contains("FAUX"))
            let m = try #require(AgentProviderID.claudeCode.adapter.message(from: h, at: now, pid: nil))
            #expect(m.event == .turnFinished && m.background == 2 && m.session == AgentToken(digest: "vrai", provider: .claudeCode))
        }
        for bad in ["", "[]", "\"session_id\"", "{", "{\"a\":1", "{} {}", "{}x", "x{}", "{\"session_id\":\"a"] { #expect(read(Data(bad.utf8), by: 4) == nil, "\(bad)") }
        #expect(read(raw.dropLast(3), by: 5) == nil)
    }

    @Test("Le contenu ignoré ne reste pas en mémoire, même très long")
    func readerKeepsNothing() throws {
        let h = try #require(AgentHook(hook("PostToolUse", ["tool_response": String(repeating: "CANARI-code \\\" ", count: 200_000), "error": String(repeating: "x", count: 257)])))
        var kept = ""
        dump(h, to: &kept)
        #expect(kept.utf8.count < 2_000 && !kept.contains("CANARI-code") && !kept.contains("xxx") && !kept.contains("/Users/"))
    }

    @Test("Les états montrés à l'interface n'ont que des champs prévus")
    func exposedFields() {
        let snapshot = AgentSessionSnapshot(id: AgentScript().key, phase: .working, since: now, turnStartedAt: now, backgroundTasks: 1, isEnded: false)
        #expect(Mirror(reflecting: snapshot).children.compactMap(\.label) == ["id", "phase", "since", "turnStartedAt", "backgroundTasks", "isEnded"])
        #expect(Mirror(reflecting: AgentOverview()).children.compactMap(\.label) == ["sessions"])
    }
}

private extension AgentHook {
    func message(by provider: AgentProviderID, at date: Date) -> AgentMessage? { provider.adapter.message(from: self, at: date, pid: nil) }
}
