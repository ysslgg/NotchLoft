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
    /// Centre de notifications de macOS, sauf dans les tests.
    var askPermission: () -> Void = { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    var post: (UNNotificationRequest, @escaping @Sendable (Error?) -> Void) -> Void = { UNUserNotificationCenter.current().add($0, withCompletionHandler: $1) }

    func start(store: ClipboardStore) {
        self.store = store
        UNUserNotificationCenter.current().delegate = self
        // Boutons de la notification : copier le clip, ou l'ouvrir dans la bibliothèque.
        let copy = UNNotificationAction(identifier: "copy", title: tr("Copy"), options: [])
        let show = UNNotificationAction(identifier: "show", title: tr("Show in library"), options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "clipReminder", actions: [copy, show], intentIdentifiers: [], options: []),
        ])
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
        t.tolerance = 5   // laisse macOS grouper ce réveil avec d'autres
        RunLoop.main.add(t, forMode: .common)
        timer = t
        checkDue()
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
        var date: Date { date() }

        func date(from now: Date = Date(), calendar cal: Calendar = .current) -> Date {
            let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86400)
            switch self {
            case .min15: return now.addingTimeInterval(15 * 60)
            case .hour1: return now.addingTimeInterval(3600)
            case .evening:
                let d = cal.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
                return d > now ? d : cal.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
            case .tomorrow:
                return cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
            }
        }
    }

    func set(_ item: ClipItem, at date: Date?) {
        guard store?.item(item.id)?.isLocked == false else { return }
        if date != nil { askPermission() }
        store?.update(item.id) { $0.reminder = date }
        if let date { store?.flash(tr("Reminder set: %@", Self.format(date))) }
    }

    func setOnReturn(_ item: ClipItem, _ on: Bool) {
        guard store?.item(item.id)?.isLocked == false else { return }
        if on { askPermission() }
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

    func checkDue() {
        guard let store else { return }
        let now = Date()
        for it in store.items where (it.reminder ?? .distantFuture) <= now {
            store.apply(it.id) { $0.reminder = nil }
            notify(it)
        }
    }

    private func appActivated(_ bundle: String?) {
        guard let store, let bundle else { return }
        for it in store.items where it.remindOnReturn && it.appBundle == bundle {
            store.apply(it.id) { $0.remindOnReturn = false }
            notify(it)
        }
    }

    /// Notification claire : quoi (nom du clip), d'où et quand il a été copié, puis son contenu.
    private func notify(_ item: ClipItem) {
        let c = UNMutableNotificationContent()
        let name = (item.title?.isEmpty == false && !item.isMasked) ? item.title! : item.kind.singular
        c.title = tr("⏰ Reminder: %@", name)
        c.subtitle = [item.appName.map { tr("Copied from %@", $0) }, ClipFormat.relative(item.date)]
            .compactMap { $0 }.joined(separator: " · ")
        c.body = Self.preview(item)
        c.sound = .default
        c.categoryIdentifier = "clipReminder"
        c.userInfo = ["clip": item.id.uuidString]
        // Image : miniature jointe à la notification (copie temporaire, macOS déplace le fichier).
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-\(UUID().uuidString).png")
        if item.kind == .image, let store {
            if (try? FileManager.default.copyItem(at: store.blobURL(item.id, "png"), to: tmp)) != nil,
               let att = try? UNNotificationAttachment(identifier: "image", url: tmp) {
                c.attachments = [att]
            }
        }
        let req = UNNotificationRequest(identifier: "clip-\(item.id.uuidString)-\(Date().timeIntervalSince1970)",
                                        content: c, trigger: nil)
        // Notification refusée : la copie temporaire de l'image ne doit pas rester.
        post(req) { _ in try? FileManager.default.removeItem(at: tmp) }
    }

    private static func preview(_ item: ClipItem) -> String {
        if item.isMasked { return tr("Sensitive content") }
        switch item.kind {
        case .image:
            let size = item.pixelWidth.map { "\($0) × \(item.pixelHeight ?? 0)" } ?? ""
            if let ocr = item.ocr, !ocr.isEmpty { return size + " · " + String(ocr.prefix(140)) }
            return tr("Image") + (size.isEmpty ? "" : " · " + size)
        case .file: return item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")
        case .combo: return tr("%d items together", item.parts?.count ?? 0)
        default:
            let flat = item.text.replacingOccurrences(of: "\n", with: " ")
            return String(flat.prefix(220)) + (flat.count > 220 ? "…" : "")
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if info[AgentQuotaAlerts.notificationKey] != nil {
            DispatchQueue.main.async { MainActor.assumeIsolated { QuickPaste.shared.notch?.openForKeyboard(page: .agents) } }
            return completionHandler()
        }
        let s = info["clip"] as? String
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let s, let id = UUID(uuidString: s), let store = ClipReminders.shared.store, let it = store.item(id)
                else { return }
                switch action {
                case "copy":
                    store.copy(it)
                case "show":
                    ClipReminders.shared.onOpen?(id)
                default:
                    // Clic sur la notification : copie le clip et l'affiche dans la bibliothèque.
                    store.copy(it)
                    ClipReminders.shared.onOpen?(id)
                }
            }
        }
        completionHandler()
    }
}
