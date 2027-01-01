import AppKit

/// Cherche une version plus récente dans les releases GitHub du dépôt.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    enum State: Equatable {
        case idle, checking, upToDate, failed
        case available(version: String, url: URL)
    }

    @Published private(set) var state: State = .idle

    /// La version d'essai ne cherche, n'annonce et n'ouvre aucune mise à jour publique.
    #if NOTCHLOFT_CANDIDATE
    static let isAvailable = false
    #else
    static let isAvailable = true
    #endif

    private let repo = "ysslgg/NotchLoft"
    private var timer: Timer?

    var currentVersion: String {
        TestSwitch.value("FAKE_VERSION")
            ?? Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    var hasUpdate: Bool {
        if case .available = state { return true }
        return false
    }

    /// Vérifie au lancement puis une fois par jour, si le réglage est actif.
    func startAutomaticChecks() {
        guard Self.isAvailable else { return }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if Settings.shared.autoUpdateCheck { self?.check(manual: false) } }
        }
        if Settings.shared.autoUpdateCheck { check(manual: false) }
    }

    func check(manual: Bool) {
        guard Self.isAvailable else { return }
        if case .checking = state { return }
        state = .checking
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        request.timeoutInterval = 10
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NotchLoft/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        Task {
            let answer = try? await URLSession.shared.data(for: request)
            // L'alerte attend une réponse : par la boucle d'événements, pour ne pas bloquer la file principale.
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { self.finish(Self.parse(answer?.0), manual: manual) } }
        }
    }

    private struct Release: Sendable { let version: String; let page: URL; let dmg: URL? }

    private nonisolated static func parse(_ data: Data?) -> Release? {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(safeURL) else { return nil }
        let assets = json["assets"] as? [[String: Any]] ?? []
        let dmg = assets.first { ($0["name"] as? String)?.hasSuffix(".dmg") == true }
            .flatMap { ($0["browser_download_url"] as? String).flatMap(safeURL) }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, page: page, dmg: dmg)
    }

    /// L'app n'ouvre que GitHub, quoi que dise la réponse.
    nonisolated static func safeURL(_ s: String) -> URL? {
        URL(string: s).flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
    }

    private func finish(_ release: Release?, manual: Bool) {
        guard let release else {
            state = .failed
            if manual { alert(tr("Couldn't check for updates"), tr("Check your Internet connection and try again.")) }
            return
        }
        if Self.isNewer(release.version, than: currentVersion) {
            let url = release.dmg ?? release.page
            state = .available(version: release.version, url: url)
            if manual {
                let a = NSAlert()
                a.messageText = tr("NotchLoft %@ is available", release.version)
                a.informativeText = tr("You are using version %@.", currentVersion)
                a.addButton(withTitle: tr("Download"))
                a.addButton(withTitle: tr("Later"))
                if WindowActivation.runAlert(a) == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
            }
        } else {
            state = .upToDate
            if manual { alert(tr("NotchLoft is up to date"), tr("You are using the latest version (%@).", currentVersion)) }
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        _ = WindowActivation.runAlert(a)
    }

    /// Comparaison numérique composante par composante : 2.10.0 > 2.9.0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        let y = b.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
