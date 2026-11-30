import AppKit
import UserNotifications

/// Rappels sur un clip : à une heure donnée, ou au retour dans l'app d'où il vient.
@MainActor
final class ClipReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ClipReminders()
    weak var store: ClipboardStore?
    /// Ouvre la bibliothèque sur un clip (clic sur la notification).
    var onOpen: ((UUID) -> Void)?
    private var timer: Timer?

    func start(store: ClipboardStore) {
        self.store = store
        UNUserNotificationCenter.current().delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundle = app?.bundleIdentifier
            MainActor.assumeIsolated { ClipReminders.shared.appActivated(bundle) }
        }
        // Les rappels datés sont vérifiés ici plutôt que confiés à macOS : ils survivent aux changements.
        let t = Timer(timeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { ClipReminders.shared.checkDue() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        checkDue()
    }

    private func requestAuth() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    enum Preset: CaseIterable, Identifiable {
        case min15, hour1, evening, tomorrow
        var id: Self { self }
        var label: String {
            switch self {
            case .min15: tr("In 15 minutes")
            case .hour1: tr("In 1 hour")
            case .evening: tr("This evening (6 pm)")
            case .tomorrow: tr("Tomorrow morning (9 am)")
            }
        }
        var date: Date {
            let cal = Calendar.current, now = Date()
            switch self {
            case .min15: return now.addingTimeInterval(15 * 60)
            case .hour1: return now.addingTimeInterval(3600)
            case .evening:
                let d = cal.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
                return d > now ? d : d.addingTimeInterval(86400)
            case .tomorrow:
                let d = cal.date(bySettingHour: 9, minute: 0, second: 0, of: now.addingTimeInterval(86400)) ?? now
                return d
            }
        }
    }

    func set(_ item: ClipItem, at date: Date?) {
        requestAuth()
        store?.update(item.id) { $0.reminder = date }
        if let date { store?.flash(tr("Reminder set: %@", Self.format(date))) }
    }

    func setOnReturn(_ item: ClipItem, _ on: Bool) {
        requestAuth()
        store?.update(item.id) { $0.remindOnReturn = on }
        if on { store?.flash(tr("Reminder when you return to %@", item.appName ?? "")) }
    }

    static func format(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Settings.shared.language.rawValue)
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: d)
    }

    private func checkDue() {
        guard let store else { return }
        let now = Date()
        for it in store.items where (it.reminder ?? .distantFuture) <= now {
            store.update(it.id) { $0.reminder = nil }
            notify(it)
        }
    }

    private func appActivated(_ bundle: String?) {
        guard let store, let bundle else { return }
        for it in store.items where it.remindOnReturn && it.appBundle == bundle {
            store.update(it.id) { $0.remindOnReturn = false }
            notify(it)
        }
    }

    private func notify(_ item: ClipItem) {
        let c = UNMutableNotificationContent()
        c.title = tr("Clip reminder")
        c.body = item.kind == .image ? tr("Image from %@", item.appName ?? "?") : String(item.headline.prefix(180))
        c.sound = .default
        c.userInfo = ["clip": item.id.uuidString]
        let req = UNNotificationRequest(identifier: "clip-\(item.id.uuidString)-\(Date().timeIntervalSince1970)",
                                        content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let s = response.notification.request.content.userInfo["clip"] as? String
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let s, let id = UUID(uuidString: s), let store = ClipReminders.shared.store, let it = store.item(id) {
                    store.copy(it)
                    ClipReminders.shared.onOpen?(id)
                }
            }
        }
        completionHandler()
    }
}
