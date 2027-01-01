import AgentBridge
import Foundation

// Quotas d'abonnement : le modèle commun aux deux fournisseurs. Une valeur absente reste absente : jamais 0 %, jamais 100 %.

/// Ce que couvre une limite. Un quota propre à un produit n'est jamais présenté comme celui de tout l'abonnement.
enum AgentQuotaScope: Equatable, Codable, Sendable {
    /// Toute l'utilisation de l'abonnement, conversations classiques comprises.
    case shared
    /// Limite principale du programme, sans preuve que les conversations classiques y comptent aussi.
    case unconfirmed
    case product(String)
    case model(String)

    var name: String? {
        switch self {
        case .shared, .unconfirmed: nil
        case .product(let n), .model(let n): n
        }
    }
}

/// Une fenêtre telle que le fournisseur la décrit. Aucune durée n'est supposée.
struct AgentQuotaWindow: Equatable, Codable, Sendable, Identifiable {
    /// Nom donné par le fournisseur quand il n'annonce pas de durée.
    enum Period: String, Codable, Sendable { case session, week }

    let id: String
    /// nil : le fournisseur ne donne pas la durée.
    let duration: TimeInterval?
    let percentUsed: Double
    let resetsAt: Date?
    let period: Period?
    let scope: AgentQuotaScope

    /// nil si le pourcentage n'a pas de sens : mieux vaut « Indisponible » qu'un chiffre corrigé au jugé.
    init?(id: String, duration: TimeInterval?, percentUsed: Double, resetsAt: Date?, period: Period? = nil, scope: AgentQuotaScope = .unconfirmed) {
        guard percentUsed.isFinite, (0...100).contains(percentUsed), duration.map({ $0 > 0 && $0.isFinite }) ?? true else { return nil }
        (self.id, self.duration, self.percentUsed, self.resetsAt, self.period, self.scope) = (id, duration, percentUsed, resetsAt, period, scope)
    }

    /// Passé l'heure de réinitialisation, l'ancien chiffre ne vaut plus rien.
    func isCurrent(at now: Date) -> Bool { resetsAt.map { now < $0 } ?? true }

    /// La part restante, à l'unité. La part utilisée est arrondie vers le bas : « 0 % » n'apparaît jamais avant l'épuisement.
    var percentLeft: Int { 100 - Int(percentUsed) }
}

struct AgentQuotaReport: Equatable, Codable, Sendable {
    let provider: AgentProviderID
    let readAt: Date
    let windows: [AgentQuotaWindow]

    func currentWindows(at now: Date) -> [AgentQuotaWindow] { windows.filter { $0.isCurrent(at: now) } }
}

enum AgentQuotaState: Equatable, Sendable {
    enum Unavailable: Equatable, Sendable {
        case neverRead, notInstalled
        /// Un programme est là, mais ce n'est pas celui du fournisseur : il n'est pas lancé.
        case notTrusted
        case signedOut, notProvided, offline
        /// Le fournisseur demande d'attendre.
        case limited
        case timedOut
        /// La réponse a changé de forme : rien n'en est déduit.
        case unknownFormat
        case failed, cancelled
    }

    case unavailable(Unavailable)
    case known(AgentQuotaReport)
    /// La dernière lecture a échoué : le chiffre précédent reste, avec son heure.
    case outdated(AgentQuotaReport, Unavailable)

    var report: AgentQuotaReport? {
        switch self {
        case .known(let r), .outdated(let r, _): r
        case .unavailable: nil
        }
    }

    var problem: Unavailable? {
        switch self {
        case .known: nil
        case .unavailable(let u), .outdated(_, let u): u
        }
    }
}

/// Une lecture à la demande, annulable. Le lecteur ne voit ni ne garde aucun identifiant.
protocol AgentQuotaReader: Sendable {
    var provider: AgentProviderID { get }
    func read() async -> AgentQuotaState
}

/// Fournisseurs dont cette version lit les quotas. `CLAUDE_QUOTA=0 ./build.sh` prépare une version sans ceux de Claude : le
/// réglage n'apparaît pas, et Claude Code n'est jamais lancé pour ça. Suivre son activité reste possible.
enum AgentQuotaSupport {
    #if NOTCHLOFT_NO_CLAUDE_QUOTA
    static let providers: Set<AgentProviderID> = [.codex]
    #else
    static let providers = Set(AgentProviderID.allCases)
    #endif
}

extension AgentProviderID {
    /// Le nom de l'abonnement, pas celui du programme.
    var service: String { self == .claudeCode ? "Claude" : "ChatGPT" }
    /// Ce que mesure le quota affiché : tout Claude, mais Codex seulement tant que le partage avec ChatGPT n'est pas confirmé.
    var quotaName: String { self == .claudeCode ? "Claude" : "Codex" }
    /// La page du fournisseur, qui fait foi.
    var usagePage: URL {
        URL(string: self == .claudeCode ? "https://claude.ai/settings/usage" : "https://chatgpt.com/codex/settings/usage")!
    }
}
