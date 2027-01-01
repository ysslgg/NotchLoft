import AgentBridge
import AppKit
@preconcurrency import UserNotifications

/// Annonce un seuil franchi : dans l'encoche, et par une notification de macOS si l'utilisateur l'a demandée.
/// Un pourcentage, le nom d'une période et une heure : rien d'autre ne sort d'ici.
@MainActor
enum AgentQuotaAlerts {
    nonisolated static let notificationKey = "quota"

    /// Faux si rien n'a pu être montré : l'alerte sera reproposée à la lecture suivante.
    static func deliver(_ a: AgentQuotaAlert) -> Bool {
        let s = Settings.shared, announcer = Announcer.shared
        var shown = false
        if announcer.isEnabled(.quota), !announcer.isFullscreen() {
            announcer.post(.quota(a))
            shown = true
        }
        if s.quotaNotifications { notify(a); shown = true }
        return shown
    }

    nonisolated static func title(_ a: AgentQuotaAlert) -> String {
        let name = [a.provider.quotaName, a.window.scope.name].compactMap { $0 }.joined(separator: " ")
        return a.percentLeft == 0 ? tr("%@ · Quota used up", name) : tr("%@ · %d%% left", name, a.percentLeft)
    }

    nonisolated static func detail(_ a: AgentQuotaAlert, now: Date = Date()) -> String {
        let line = AgentQuotaLine(a.window, readAt: now, now: now)
        return [AgentText.window(line), AgentText.reset(a.window.resetsAt, now: now)].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Notifications de macOS

    /// Hors d'une app (tests), macOS n'a pas de centre de notifications à donner.
    private static var notifications: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    }

    private static func notify(_ a: AgentQuotaAlert) {
        let c = UNMutableNotificationContent()
        c.title = title(a)
        // Une heure, pas un délai : la notification peut être lue bien plus tard.
        c.body = [AgentText.window(AgentQuotaLine(a.window, readAt: Date(), now: Date())),
                  a.window.resetsAt.map { tr("resets %@", AgentText.resetDate($0, now: Date())) }].compactMap { $0 }.joined(separator: " · ")
        c.userInfo = [notificationKey: a.provider.rawValue]
        // Un seul identifiant par fenêtre : la suivante remplace la précédente au lieu de s'empiler.
        notifications?.add(UNNotificationRequest(identifier: "quota.\(a.provider.rawValue).\(a.window.id)", content: c, trigger: nil))
    }

    /// Seul endroit où l'autorisation est demandée pour les quotas : l'utilisateur vient d'activer l'option.
    static func askPermission() async -> Bool {
        guard let n = notifications else { return false }
        return (try? await n.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Retire les notifications déjà affichées d'un fournisseur qui n'est plus suivi.
    static func withdraw(_ p: AgentProviderID) {
        Announcer.shared.withdraw(kind: .quota, subjectPrefix: p.rawValue)
        notifications?.getDeliveredNotifications { all in
            let old = all.map(\.request.identifier).filter { $0.hasPrefix("quota.\(p.rawValue).") }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: old)
        }
    }
}

extension Announcement {
    static func quota(_ a: AgentQuotaAlert) -> Announcement {
        let reset = a.window.resetsAt
        return Announcement(kind: .quota, subject: "\(a.provider.rawValue).\(a.window.id)", icon: .symbol("gauge.with.dots.needle.\(a.percentLeft == 0 ? "0" : "33")percent"),
                            tone: a.percentLeft <= AgentQuotaView.low ? .alert : .warning, title: AgentQuotaAlerts.title(a),
                            subtitle: AgentQuotaAlerts.detail(a), actionLabel: tr("View"),
                            action: { QuickPaste.shared.notch?.openForKeyboard(page: .agents) }, duration: 5, maxWait: 3600,
                            isValid: { reset.map { Date() < $0 } ?? true })
    }
}
