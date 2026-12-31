import AgentBridge
import Foundation

// Contrat des futurs lecteurs de quotas (lot 7d). Aucun lecteur n'existe encore : rien n'est lu ni affiché.

/// Une fenêtre telle que l'agent la décrit. Aucune durée n'est supposée.
struct AgentQuotaWindow: Equatable, Sendable, Identifiable {
    let id: String
    /// nil : l'agent ne donne pas la durée.
    let duration: TimeInterval?
    let percentUsed: Double
    let resetsAt: Date?

    /// nil si le pourcentage n'a pas de sens : mieux vaut « Indisponible » qu'un chiffre corrigé au jugé.
    init?(id: String, duration: TimeInterval?, percentUsed: Double, resetsAt: Date?) {
        guard percentUsed.isFinite, (0...100).contains(percentUsed), duration.map({ $0 > 0 }) ?? true else { return nil }
        (self.id, self.duration, self.percentUsed, self.resetsAt) = (id, duration, percentUsed, resetsAt)
    }

    /// Passé l'heure de réinitialisation, l'ancien chiffre ne vaut plus rien.
    func isCurrent(at now: Date) -> Bool { resetsAt.map { now < $0 } ?? true }
}

struct AgentQuotaReport: Equatable, Sendable {
    let provider: AgentProviderID
    let readAt: Date
    let windows: [AgentQuotaWindow]

    func currentWindows(at now: Date) -> [AgentQuotaWindow] { windows.filter { $0.isCurrent(at: now) } }
}

enum AgentQuotaState: Equatable, Sendable {
    enum Unavailable: Equatable, Sendable { case neverRead, notInstalled, signedOut, notProvided, failed }
    case unavailable(Unavailable)
    case known(AgentQuotaReport)
}

/// Une lecture à la demande, annulable. Le lecteur ne voit ni ne garde aucun identifiant.
protocol AgentQuotaReader: Sendable {
    var provider: AgentProviderID { get }
    func read() async -> AgentQuotaState
}
