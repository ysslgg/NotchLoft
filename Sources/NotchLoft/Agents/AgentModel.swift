import CryptoKit
import Foundation

// Suivi des agents IA. Ce que l'interface pourra lire : des états, des heures, des compteurs.
// Ni message, ni réponse, ni code, ni chemin, ni numéro de processus : aucun type d'ici ne peut en contenir.

/// Les agents suivis. En ajouter un : un cas ici, et son adaptateur dans AgentProviders.swift.
enum AgentProviderID: String, Codable, CaseIterable, Sendable {
    case claudeCode = "claude-code"
    case codex
}

/// Identifiant opaque : 32 chiffres hexadécimaux, jamais la valeur d'origine.
struct AgentToken: Hashable, Comparable, Sendable {
    let hex: String

    init?(hex: String) {
        guard hex.utf8.count == 32, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        self.hex = hex
    }

    /// Empreinte d'une valeur fournie par l'agent (session, tour, outil). L'agent en fait partie :
    /// deux agents qui numéroteraient leurs sessions pareil ne se mélangent pas.
    init(digest value: String, provider: AgentProviderID) {
        hex = SHA256.hash(data: Data("\(provider.rawValue):\(value)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func random() -> AgentToken {
        AgentToken(hex: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())!
    }

    static func < (a: AgentToken, b: AgentToken) -> Bool { a.hex < b.hex }
}

/// Nature d'une erreur, ramenée à une liste fermée : le texte d'origine peut contenir une adresse ou un nom.
enum AgentFailure: String, Codable, CaseIterable, Sendable {
    case rateLimit = "rate_limit"
    case authentication, billing, server
    case invalidRequest = "invalid_request"
    case modelUnavailable = "model_unavailable"
    case outputLimit = "output_limit"
    /// Un essai a échoué et rien n'a suivi. Déduit ici, jamais reçu.
    case lastAttempt = "last_attempt"
    case other
}

/// Pourquoi l'état est inconnu.
enum AgentUnknownReason: Equatable, Sendable {
    /// Le processus a disparu sans prévenir.
    case processExited
    /// La session s'est fermée sans dire comment son tour s'est terminé.
    case endedWithoutOutcome
    /// Plus aucun signe, et pas de processus à surveiller.
    case silent
    /// Session aperçue, mais rien ne dit encore ce qu'elle fait.
    case notObserved
}

enum AgentPhase: Equatable, Sendable {
    /// Session ouverte, rien en cours.
    case inactive
    case working
    case waitingForPermission
    case waitingForAnswer
    /// L'agent a fini de répondre. Ne dit rien de la qualité du travail.
    case finished
    case interrupted
    case failed(AgentFailure)
    case unknown(AgentUnknownReason)

    /// Ordre d'affichage quand plusieurs sessions se disputent la même place : 0 passe devant.
    var rank: Int {
        switch self {
        case .waitingForPermission: 0
        case .waitingForAnswer: 1
        case .failed: 2
        case .working: 3
        case .finished: 4
        case .interrupted: 5
        case .unknown: 6
        case .inactive: 7
        }
    }

    /// En cours ou en attente : vrai tant que l'agent n'a pas rendu la main.
    var isActive: Bool { self == .working || self == .waitingForPermission || self == .waitingForAnswer }
}

struct AgentSessionKey: Hashable, Sendable {
    let provider: AgentProviderID
    let session: AgentToken
}

struct AgentSessionSnapshot: Identifiable, Equatable, Sendable {
    let id: AgentSessionKey
    let phase: AgentPhase
    /// Début de cet état.
    let since: Date
    /// Début du tour, s'il est connu.
    let turnStartedAt: Date?
    /// Tâches de fond encore ouvertes après la réponse. nil : l'agent ne le dit pas.
    let backgroundTasks: Int?
    let isEnded: Bool

    var provider: AgentProviderID { id.provider }
    /// La réponse est finie, seules des tâches de fond restent : l'état est « En cours », mais l'agent ne répond plus.
    var isBackgroundOnly: Bool { phase == .working && (backgroundTasks ?? 0) > 0 }

    /// La plus pressante d'abord ; à égalité, une réponse en cours avant de simples tâches de fond, puis la plus récente.
    func precedes(_ o: Self) -> Bool {
        (phase.rank, isBackgroundOnly ? 1 : 0, o.since, id.session) < (o.phase.rank, o.isBackgroundOnly ? 1 : 0, since, o.id.session)
    }
}

/// Tout ce que l'interface aura besoin de lire.
struct AgentOverview: Equatable, Sendable {
    var sessions: [AgentSessionSnapshot] = []

    static let empty = AgentOverview()

    func sessions(of provider: AgentProviderID) -> [AgentSessionSnapshot] { sessions.filter { $0.provider == provider } }

    /// La session à montrer quand il n'y a de place que pour une. Une fin, une erreur ou une interruption
    /// ne compte que pendant `outcomeLifetime` : au-delà, elle ne masque plus rien.
    /// « Terminé » ne peut donc sortir que si aucune autre session ne travaille ni n'attend.
    func headline(at now: Date, outcomeLifetime: TimeInterval, provider: AgentProviderID? = nil) -> AgentSessionSnapshot? {
        headline(at: now, provider: provider) { _ in outcomeLifetime }
    }

    /// Même règle, avec une durée propre à chaque issue.
    func headline(at now: Date, provider: AgentProviderID? = nil, outcomeLifetime: (AgentSessionSnapshot) -> TimeInterval) -> AgentSessionSnapshot? {
        sessions
            .filter { s in
                (provider == nil || s.provider == provider) && s.phase != .inactive
                    && (s.phase.isActive || now.timeIntervalSince(s.since) < outcomeLifetime(s))
            }
            .min { $0.precedes($1) }
    }
}
