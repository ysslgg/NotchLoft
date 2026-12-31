import Foundation

// Traduction des événements de chaque agent vers le langage commun.
// Ces fonctions tournent dans le petit programme lancé par l'agent, pas dans l'app. Il ne garde que les champs
// d'AgentHook, et aucun ne ressort en clair.

package protocol AgentProvider: Sendable {
    var id: AgentProviderID { get }
    /// Ce que l'agent sait vraiment signaler. Le récepteur refuse le reste.
    var events: Set<AgentEvent> { get }
    /// Champ qui identifie le tour.
    var turnField: AgentHook.Field { get }
    /// nil : l'événement n'apprend rien sur l'état.
    func signal(_ hook: AgentHook) -> AgentSignal?
}

package struct AgentSignal: Equatable {
    package var event: AgentEvent
    /// L'outil compte : seule sa propre fin lève une attente.
    var usesTool = false
    var failure: AgentFailure?
    var background: Int?
}

extension AgentProviderID {
    package var adapter: any AgentProvider {
        switch self {
        case .claudeCode: ClaudeCodeAgent()
        case .codex: CodexAgent()
        }
    }
}

extension AgentProvider {
    package func message(from hook: AgentHook, at date: Date, pid: Int32?) -> AgentMessage? {
        guard let session = hook.text(.session), let s = signal(hook) else { return nil }
        func token(_ field: AgentHook.Field) -> AgentToken? { hook.text(field).map { AgentToken(digest: $0, provider: id) } }
        return AgentMessage(provider: id, event: s.event, session: AgentToken(digest: session, provider: id),
                            turn: token(turnField), agent: token(.agent), tool: s.usesTool ? token(.tool) : nil,
                            at: date, pid: pid, failure: s.failure, background: s.background.map { min($0, 999) })
    }
}

struct ClaudeCodeAgent: AgentProvider {
    let id = AgentProviderID.claudeCode
    let turnField = AgentHook.Field.claudeTurn
    let events: Set<AgentEvent> = [.sessionStarted, .turnStarted, .activity, .permissionRequested, .answerRequested, .idle,
                                   .turnFinished, .turnFailed, .interrupted, .sessionEnded]

    /// Ces deux outils posent une question ; tous les autres demandent une autorisation.
    private static let questions: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    func signal(_ hook: AgentHook) -> AgentSignal? {
        let asks = hook.text(.tool).map(Self.questions.contains) ?? false
        switch hook.text(.event) {
        case "SessionStart": return hook.text(.source) == "compact" ? nil : AgentSignal(event: .sessionStarted)
        case "UserPromptSubmit": return AgentSignal(event: .turnStarted)
        case "PermissionRequest": return AgentSignal(event: asks ? .answerRequested : .permissionRequested, usesTool: true)
        case "PostToolUse", "PostToolUseFailure": return AgentSignal(event: .activity, usesTool: true)
        case "Elicitation": return AgentSignal(event: .answerRequested)
        case "ElicitationResult": return AgentSignal(event: .activity)
        case "Notification":
            switch hook.text(.notification) {
            case "permission_prompt": return AgentSignal(event: .permissionRequested)
            case "elicitation_dialog", "elicitation_url_dialog": return AgentSignal(event: .answerRequested)
            case "elicitation_response", "elicitation_complete", "quota_auto_resume_fired": return AgentSignal(event: .activity)
            case "idle_prompt": return AgentSignal(event: .idle)
            default: return nil
            }
        case "Stop": return AgentSignal(event: .turnFinished, background: hook.count(.background))
        case "StopFailure": return AgentSignal(event: .turnFailed, failure: failure(hook.text(.error)))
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

/// Codex ne signale ni ses tâches de fond, ni l'échec d'un tour : seulement l'échec d'un essai.
package struct CodexAgent: AgentProvider {
    package let id = AgentProviderID.codex
    package let turnField = AgentHook.Field.codexTurn
    package let events: Set<AgentEvent> = [.sessionStarted, .turnStarted, .attemptFailed, .activity, .permissionRequested, .answerRequested,
                                   .turnFinished, .interrupted, .sessionEnded]

    /// L'outil par lequel Codex pose une question.
    package static let question = "request_user_input"

    package func signal(_ hook: AgentHook) -> AgentSignal? {
        // Un fil que Codex n'enregistre pas : l'app de bureau en lance pour elle-même après une réponse, et les coupe aussitôt.
        // Sans ce tri, l'encoche annoncerait « Interrompu » pour une demande réussie. `codex exec --ephemeral` se tait donc aussi.
        guard !hook.hasNoTranscript else { return nil }
        let answers = (hook.text(.kind) ?? "sampling") == "sampling"
        switch hook.text(.event) {
        case "SessionStart": return hook.text(.source) == "compact" ? nil : AgentSignal(event: .sessionStarted)
        case "UserPromptSubmit": return AgentSignal(event: .turnStarted)
        case "PermissionRequest": return AgentSignal(event: .permissionRequested, usesTool: true)
        case "PreToolUse": return hook.text(.tool) == Self.question ? AgentSignal(event: .answerRequested, usesTool: true) : nil
        case "PostToolUse": return AgentSignal(event: .activity, usesTool: true)
        // Une compaction demandée à la main est un appel au modèle sans réponse à la clé : rien n'en annoncerait la fin.
        case "PreModelRequest": return answers ? AgentSignal(event: .activity) : nil
        case "PostModelRequest":
            guard answers else { return nil }
            switch hook.text(.status) {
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
