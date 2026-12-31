import Foundation

// Traduction des événements de chaque agent vers le langage commun.
// Ces fonctions tourneront dans le petit programme lancé par l'agent (lot 7c), pas dans l'app : le contenu
// de la conversation passe devant elles, mais seuls les champs nommés ici sont lus, et aucun ne ressort en clair.

protocol AgentProvider: Sendable {
    var id: AgentProviderID { get }
    /// Ce que l'agent sait vraiment signaler. Le récepteur refuse le reste.
    var events: Set<AgentEvent> { get }
    /// Nom du champ qui identifie le tour.
    var turnField: String { get }
    /// nil : l'événement n'apprend rien sur l'état.
    func signal(_ hook: AgentHook) -> AgentSignal?
}

struct AgentSignal: Equatable {
    var event: AgentEvent
    /// L'outil compte : seule sa propre fin lève une attente.
    var usesTool = false
    var failure: AgentFailure?
    var background: Int?
}

/// Accès restreint à ce qu'un agent envoie : quelques champs courts, le reste est invisible.
struct AgentHook {
    private let fields: [String: Any]

    init?(_ data: Data) {
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        fields = o
    }

    func text(_ name: String) -> String? {
        guard let s = fields[name] as? String, !s.isEmpty, s.utf8.count <= 256 else { return nil }
        return s
    }

    func count(_ name: String) -> Int? { (fields[name] as? [Any])?.count }
}

extension AgentProviderID {
    var adapter: any AgentProvider {
        switch self {
        case .claudeCode: ClaudeCodeAgent()
        case .codex: CodexAgent()
        }
    }
}

extension AgentProvider {
    func message(from payload: Data, at date: Date, pid: Int32?) -> AgentMessage? {
        guard let hook = AgentHook(payload), let session = hook.text("session_id"), let s = signal(hook) else { return nil }
        func token(_ field: String) -> AgentToken? { hook.text(field).map { AgentToken(digest: $0, provider: id) } }
        return AgentMessage(provider: id, event: s.event, session: AgentToken(digest: session, provider: id),
                            turn: token(turnField), agent: token("agent_id"), tool: s.usesTool ? token("tool_name") : nil,
                            at: date, pid: pid, failure: s.failure, background: s.background.map { min($0, 999) })
    }
}

struct ClaudeCodeAgent: AgentProvider {
    let id = AgentProviderID.claudeCode
    let turnField = "prompt_id"
    let events: Set<AgentEvent> = [.sessionStarted, .turnStarted, .activity, .permissionRequested, .answerRequested, .idle,
                                   .turnFinished, .turnFailed, .interrupted, .sessionEnded]

    /// Ces deux outils posent une question ; tous les autres demandent une autorisation.
    private static let questions: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    func signal(_ hook: AgentHook) -> AgentSignal? {
        let asks = hook.text("tool_name").map(Self.questions.contains) ?? false
        switch hook.text("hook_event_name") {
        case "SessionStart": return hook.text("source") == "compact" ? nil : AgentSignal(event: .sessionStarted)
        case "UserPromptSubmit": return AgentSignal(event: .turnStarted)
        case "PreToolUse": return asks ? AgentSignal(event: .answerRequested, usesTool: true) : nil
        case "PermissionRequest": return AgentSignal(event: asks ? .answerRequested : .permissionRequested, usesTool: true)
        case "PostToolUse", "PostToolUseFailure": return AgentSignal(event: .activity, usesTool: true)
        case "Elicitation": return AgentSignal(event: .answerRequested)
        case "ElicitationResult": return AgentSignal(event: .activity)
        case "Notification":
            switch hook.text("notification_type") {
            case "permission_prompt": return AgentSignal(event: .permissionRequested)
            case "elicitation_dialog", "elicitation_url_dialog": return AgentSignal(event: .answerRequested)
            case "elicitation_response", "elicitation_complete", "quota_auto_resume_fired": return AgentSignal(event: .activity)
            case "idle_prompt": return AgentSignal(event: .idle)
            default: return nil
            }
        case "Stop": return AgentSignal(event: .turnFinished, background: hook.count("background_tasks"))
        case "StopFailure": return AgentSignal(event: .turnFailed, failure: failure(hook.text("error")))
        case "Interrupt": return AgentSignal(event: .interrupted)
        case "SessionEnd": return AgentSignal(event: .sessionEnded)
        default: return nil
        }
    }

    private func failure(_ code: String?) -> AgentFailure {
        switch code {
        case "rate_limit": .rateLimit
        case "authentication_failed", "oauth_org_not_allowed", "cloud_credential_error": .authentication
        case "billing_error", "account_on_hold": .billing
        case "server_error": .server
        case "invalid_request": .invalidRequest
        case "model_not_found": .modelUnavailable
        case "max_output_tokens": .outputLimit
        default: .other
        }
    }
}

/// Codex ne signale ni ses questions, ni ses tâches de fond, ni l'échec d'un tour : seulement l'échec d'un essai.
struct CodexAgent: AgentProvider {
    let id = AgentProviderID.codex
    let turnField = "turn_id"
    let events: Set<AgentEvent> = [.sessionStarted, .turnStarted, .attemptFailed, .activity, .permissionRequested,
                                   .turnFinished, .interrupted, .sessionEnded]

    func signal(_ hook: AgentHook) -> AgentSignal? {
        switch hook.text("hook_event_name") {
        case "SessionStart": return hook.text("source") == "compact" ? nil : AgentSignal(event: .sessionStarted)
        case "UserPromptSubmit": return AgentSignal(event: .turnStarted)
        case "PermissionRequest": return AgentSignal(event: .permissionRequested, usesTool: true)
        case "PostToolUse": return AgentSignal(event: .activity, usesTool: true)
        case "PreModelRequest": return AgentSignal(event: .activity)
        case "PostModelRequest":
            switch hook.text("status") {
            case "completed": return AgentSignal(event: .activity)
            case "failed": return AgentSignal(event: .attemptFailed)
            default: return nil   // annulé : l'interruption arrive à part
            }
        case "Stop": return AgentSignal(event: .turnFinished)
        case "Interrupt": return AgentSignal(event: .interrupted)
        case "SessionEnd": return AgentSignal(event: .sessionEnded)
        default: return nil
        }
    }
}
