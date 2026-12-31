import CryptoKit
import Foundation

// Ce que NotchLoft et son petit programme intermédiaire ont en commun : de quoi nommer un agent, une session, une erreur.
// Aucun de ces types ne peut contenir un message, du code ou un chemin.

/// Les agents suivis. En ajouter un : un cas ici, son adaptateur dans AgentProviders.swift, sa connexion dans AgentConnection.swift.
package enum AgentProviderID: String, Codable, CaseIterable, Sendable {
    case claudeCode = "claude-code"
    case codex
}

/// Identifiant opaque : 32 chiffres hexadécimaux, jamais la valeur d'origine.
package struct AgentToken: Hashable, Comparable, Sendable {
    package let hex: String

    package init?(hex: String) {
        guard hex.utf8.count == 32, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        self.hex = hex
    }

    /// Empreinte d'une valeur fournie par l'agent (session, tour, outil). L'agent en fait partie :
    /// deux agents qui numéroteraient leurs sessions pareil ne se mélangent pas.
    package init(digest value: String, provider: AgentProviderID) {
        hex = SHA256.hash(data: Data("\(provider.rawValue):\(value)".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    package static func random() -> AgentToken {
        AgentToken(hex: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased())!
    }

    package static func < (a: AgentToken, b: AgentToken) -> Bool { a.hex < b.hex }
}

/// Nature d'une erreur, ramenée à une liste fermée : le texte d'origine peut contenir une adresse ou un nom.
package enum AgentFailure: String, Codable, CaseIterable, Sendable {
    case rateLimit = "rate_limit"
    case authentication, billing, server
    case invalidRequest = "invalid_request"
    case modelUnavailable = "model_unavailable"
    case outputLimit = "output_limit"
    /// Un essai a échoué et rien n'a suivi. Déduit ici, jamais reçu.
    case lastAttempt = "last_attempt"
    case other
}
