import AgentBridge
import Combine
import Foundation

/// Ce que l'utilisateur voit de la connexion d'un agent.
struct AgentLink: Equatable {
    var state = AgentLinkState.disconnected
    /// Au moins un événement reçu depuis la connexion : la preuve que tout marche, approbation de Codex comprise.
    var heard = false
    var busy = false
    var error: AgentLinkError?
    /// Résultat de la dernière vérification demandée.
    var check: AgentConnection.Check?

    enum Status { case missing, disconnected, waiting, connected, damaged, occupied }

    var status: Status {
        switch state {
        case .agentMissing: .missing
        case .disconnected: .disconnected
        case .connected: heard ? .connected : .waiting
        case .damaged: .damaged
        case .occupied: .occupied
        }
    }
}

/// Relie les réglages à AgentConnection. Ne surveille rien : l'état des fichiers est relu à l'ouverture des réglages.
@MainActor
final class AgentConnector: ObservableObject {
    static let shared = AgentConnector(connection: .live, monitor: AgentActivity.shared.monitor,
                                       offers: { AgentActivity.shared.setOffersConnection($0) }, connected: { AgentActivity.shared.setConnected($0) })

    @Published private(set) var links: [AgentProviderID: AgentLink] = [:]

    private let connection: AgentConnection
    private let defaults: UserDefaults
    private let offers: (Bool) -> Void
    private let connected: (Set<AgentProviderID>) -> Void
    private var cancellable: AnyCancellable?

    /// `offers` : reçoit vrai tant qu'aucun agent n'est relié et qu'au moins un pourrait l'être.
    init(connection: AgentConnection, monitor: AgentMonitor, defaults: UserDefaults = .standard,
         offers: @escaping (Bool) -> Void = { _ in }, connected: @escaping (Set<AgentProviderID>) -> Void = { _ in }) {
        (self.connection, self.defaults, self.connected, self.offers) = (connection, defaults, connected, offers)
        for p in AgentProviderID.allCases { links[p] = AgentLink(state: .agentMissing, heard: defaults.bool(forKey: Self.key(p))) }
        cancellable = monitor.$overview.sink { [weak self] o in
            MainActor.assumeIsolated {
                for p in AgentProviderID.allCases where !o.sessions(of: p).isEmpty { self?.heard(p) }
            }
        }
    }

    private static func key(_ p: AgentProviderID) -> String { "agentHeard.\(p.rawValue)" }

    func link(_ p: AgentProviderID) -> AgentLink { links[p] ?? AgentLink() }

    /// Au lancement : le programme intermédiaire suit la version de l'app.
    func start() {
        Task.detached(priority: .utility) { [connection] in connection.refreshHelper() }
        refresh()
    }

    func refresh() {
        Task {
            let states = await Task.detached { [connection] in AgentProviderID.allCases.map { ($0, connection.state(of: $0)) } }.value
            for (p, s) in states where !link(p).busy { update(p) { $0.state = s } }
        }
    }

    func connect(_ p: AgentProviderID) async {
        await perform(p) { try await $0.connect(p) }
        if link(p).error == nil { setHeard(p, false) }
    }

    func disconnect(_ p: AgentProviderID) async {
        await perform(p) { try await $0.disconnect(p) }
        if link(p).state == .disconnected { setHeard(p, false) }
    }

    func check(_ p: AgentProviderID) async {
        guard !link(p).busy else { return }
        update(p) { ($0.busy, $0.error, $0.check) = (true, nil, nil) }
        let (state, result) = await Task.detached { [connection] in (connection.state(of: p), await connection.check()) }.value
        update(p) { ($0.busy, $0.state, $0.check) = (false, state, state == .connected ? result : nil) }
    }

    private func perform(_ p: AgentProviderID, _ action: @escaping @Sendable (AgentConnection) async throws -> Void) async {
        guard !link(p).busy else { return }
        update(p) { ($0.busy, $0.error, $0.check) = (true, nil, nil) }
        let (state, error) = await Task.detached { [connection] () -> (AgentLinkState, AgentLinkError?) in
            do { try await action(connection) } catch { return (connection.state(of: p), error as? AgentLinkError ?? .system) }
            return (connection.state(of: p), nil)
        }.value
        update(p) { ($0.busy, $0.state, $0.error) = (false, state, error) }
    }

    private func heard(_ p: AgentProviderID) {
        if !link(p).heard { setHeard(p, true) }
    }

    private func setHeard(_ p: AgentProviderID, _ on: Bool) {
        defaults.set(on, forKey: Self.key(p))
        update(p) { $0.heard = on }
    }

    private func update(_ p: AgentProviderID, _ change: (inout AgentLink) -> Void) {
        var l = link(p)
        change(&l)
        guard l != links[p] else { return }
        links[p] = l
        let states = links.values.map(\.state)
        connected(Set(links.filter { [.connected, .damaged].contains($0.value.state) }.keys))
        offers(states.contains(.disconnected) && !states.contains(.connected) && !states.contains(.damaged))
    }
}
