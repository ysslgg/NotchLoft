import AgentBridge
import Combine
import Foundation

/// Relie AgentMonitor à l'interface. L'encoche n'observe que cet objet : il ne prévient que si ce qu'elle montre change,
/// pas à chaque événement reçu. La page, elle, lit les sessions dans `monitor`.
@MainActor
final class AgentActivity: ObservableObject {
    static let shared = AgentActivity()

    let monitor: AgentMonitor
    @Published private(set) var notch = AgentNotchState()
    /// Hauteur des cartes de la page, connue avant de l'afficher : l'encoche s'ouvre directement à la bonne taille.
    @Published private(set) var contentHeight = AgentPageLayout.emptyHeight
    /// Cartes dépliées par l'utilisateur.
    @Published private(set) var expanded: Set<AgentProviderID> = []
    /// Quotas des fournisseurs suivis, lus ou pas encore. Rempli par AgentQuotaCenter, indépendamment de l'activité.
    @Published private(set) var quotas: [AgentProviderID: AgentQuotaState] = [:]
    @Published private(set) var reading: Set<AgentProviderID> = []
    /// Agents reliés à NotchLoft : des autres, on ne sait rien.
    @Published private(set) var connected = Set(AgentProviderID.allCases)
    /// Le récepteur n'a pas pu démarrer : la page le dit au lieu d'attendre des agents pour rien.
    @Published private(set) var isUnavailable = false

    /// Aucun agent relié alors qu'au moins un pourrait l'être : la page vide propose de le faire.
    @Published private(set) var offersConnection = false

    private let now: () -> Date
    private var overview = AgentOverview.empty
    private var wanted = false
    private var seenAt = Date.distantPast
    private var alarm: Task<Void, Never>?
    private var alarmDate: Date?
    private var cancellables = Set<AnyCancellable>()

    init(monitor: AgentMonitor? = nil, now: @escaping () -> Date = { Date() }) {
        let monitor = monitor ?? AgentMonitor(directory: AgentConnection.liveSupport)
        (self.monitor, self.now) = (monitor, now)
        // `removeDuplicates` : le premier état, vide, ne déclenche rien.
        monitor.$overview.dropFirst().removeDuplicates().sink { [weak self] o in
            MainActor.assumeIsolated { self?.overviewChanged(o) }
        }.store(in: &cancellables)
    }

    /// Démarre ou arrête le suivi. Sans effet si rien ne change ; un démarrage raté est retenté à l'appel suivant.
    func setEnabled(_ on: Bool) {
        wanted = on
        guard on else {
            monitor.stop()
            // `monitor` prévient de sa remise à zéro ; à l'arrêt de l'app, on n'attend pas ce tour.
            overviewChanged(.empty)
            isUnavailable = false
            return
        }
        guard !monitor.isRunning else { return }
        do {
            try monitor.start()
            if isUnavailable { isUnavailable = false }
            #if DEBUG
            loadDemoQuotas()
            #endif
        } catch {
            // Seule la nature de l'erreur : son texte pourrait contenir un chemin.
            NSLog("NotchLoft: could not listen to AI agents (%@)", "\(error)")
            if !isUnavailable { isUnavailable = true }
        }
    }

    // MARK: Page

    /// La page est à l'écran, ou vient de se refermer : les issues qu'elle montre sont vues, l'encoche n'a plus à les signaler.
    func pageSeen() {
        seenAt = now()
        if wanted, !monitor.isRunning { setEnabled(true) }
        refresh()
    }

    func toggle(_ p: AgentProviderID) {
        if expanded.contains(p) { expanded.remove(p) } else if !overview.sessions(of: p).isEmpty { expanded.insert(p) }
        refresh()
    }

    /// nil : ses quotas ne sont pas suivis.
    func setQuota(_ q: AgentQuotaState?, of p: AgentProviderID) {
        guard quotas[p] != q else { return }
        quotas[p] = q
        refresh()
    }

    func setReading(_ on: Bool, of p: AgentProviderID) {
        guard reading.contains(p) != on else { return }
        if on { reading.insert(p) } else { reading.remove(p) }
    }

    func setConnected(_ c: Set<AgentProviderID>) {
        if c != connected { connected = c }
    }

    func setOffersConnection(_ on: Bool) {
        guard offersConnection != on else { return }
        offersConnection = on
        refresh()
    }

    func cards(at date: Date) -> [AgentCard] {
        AgentCard.all(overview, quotas: quotas, reading: reading, tracked: wanted ? connected : [], now: date)
    }

    // MARK: Mise à jour

    private func overviewChanged(_ o: AgentOverview) {
        guard o != overview else { return }
        overview = o
        let gone = expanded.filter { o.sessions(of: $0).isEmpty }
        if !gone.isEmpty { expanded.subtract(gone) }
        refresh()
    }

    private func refresh() {
        let date = now()
        let n = AgentNotchState.make(overview, at: date, seenAt: seenAt)
        if n != notch { notch = n }
        let cards = cards(at: date)
        let h = cards.isEmpty && offersConnection && !isUnavailable ? AgentPageLayout.connectHeight : AgentPageLayout.contentHeight(cards, expanded: expanded)
        if h != contentHeight { contentHeight = h }
        schedule([AgentNotchState.nextChange(overview, after: date), nextReset(after: date)].compactMap { $0 }.min(), from: date)
    }

    private func nextReset(after date: Date) -> Date? {
        quotas.values.flatMap { q -> [Date] in
            q.report.map { r in r.windows.map { AgentQuotaLine.expiry($0, readAt: r.readAt) }.filter { $0 > date } } ?? []
        }.min()
    }

    /// Un seul réveil, pour effacer une issue ou un quota à l'heure dite. Rien d'armé quand rien ne doit changer.
    private func schedule(_ date: Date?, from start: Date) {
        guard date != alarmDate else { return }
        alarm?.cancel()
        (alarm, alarmDate) = (nil, date)
        guard let date else { return }
        alarm = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, date.timeIntervalSince(start)) + 0.01), tolerance: .milliseconds(50))
            guard !Task.isCancelled, let self else { return }
            (self.alarm, self.alarmDate) = (nil, nil)
            self.refresh()
        }
    }

    var hasAlarm: Bool { alarm != nil }
}

#if DEBUG
extension AgentActivity {
    /// Aide aux captures, absente des versions publiées : NOTCHLOFT_AGENT_QUOTAS=<fichier JSON> remplit des quotas inventés.
    /// {"codex": {"read": -120, "windows": [{"hours": 5, "used": 42, "reset": 8040}]}}, en secondes par rapport à maintenant.
    private func loadDemoQuotas() {
        guard let path = ProcessInfo.processInfo.environment["NOTCHLOFT_AGENT_QUOTAS"], let data = FileManager.default.contents(atPath: path),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return }
        for (name, q) in all {
            guard let p = AgentProviderID(rawValue: name) else { continue }
            let windows = (q["windows"] as? [[String: Double]] ?? []).enumerated().compactMap { i, w in
                AgentQuotaWindow(id: "\(i)", duration: w["hours"].map { $0 * 3600 }, percentUsed: w["used"] ?? 0, resetsAt: w["reset"].map { Date() + $0 },
                                 period: p == .claudeCode ? (i == 0 ? .session : .week) : nil,
                                 scope: i > 1 ? .model("Modèle \(i - 1)") : p == .claudeCode ? .shared : .unconfirmed)
            }
            let report = AgentQuotaReport(provider: p, readAt: Date() + (q["read"] as? Double ?? 0), windows: windows)
            let problems: [String: AgentQuotaState.Unavailable] = ["offline": .offline, "limited": .limited, "signedOut": .signedOut, "notInstalled": .notInstalled,
                                                                   "notProvided": .notProvided, "unknownFormat": .unknownFormat, "neverRead": .neverRead, "failed": .failed]
            let problem = (q["problem"] as? String).flatMap { problems[$0] }
            setQuota(windows.isEmpty ? .unavailable(problem ?? .neverRead) : problem.map { .outdated(report, $0) } ?? .known(report), of: p)
        }
    }
}
#endif
