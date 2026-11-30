import AppKit

/// Suit la miniature flottante que macOS affiche après une capture (fenêtre du processus « screencaptureui »),
/// pour que notre animation parte exactement de sa place, au moment où elle disparaît.
/// La liste des fenêtres n'est consultée que pendant que screencaptureui tourne.
@MainActor
final class NativeThumbWatcher {
    static let shared = NativeThumbWatcher()

    /// Dernier cadre connu de la miniature macOS (coordonnées écran Cocoa, origine en bas à gauche).
    private(set) var lastFrame: CGRect?
    private(set) var disappearedAt = Date.distantPast
    private var visible = false
    private var timer: Timer?
    private var observation: NSKeyValueObservation?

    private static let bundleID = "com.apple.screencaptureui"

    func start() {
        guard observation == nil else { return }
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial, .new]) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { NativeThumbWatcher.shared.updatePolling() } }
        }
    }

    /// Cadre de la miniature si elle vient de disparaître (ou est encore là), sinon nil.
    func recentFrame(within seconds: TimeInterval = 2.5) -> CGRect? {
        guard let lastFrame else { return nil }
        if visible || Date().timeIntervalSince(disappearedAt) < seconds { return lastFrame }
        return nil
    }

    private func updatePolling() {
        let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }
        if running, timer == nil {
            let t = Timer(timeInterval: 0.08, repeats: true) { _ in
                MainActor.assumeIsolated { NativeThumbWatcher.shared.poll() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !running, let t = timer {
            t.invalidate()
            timer = nil
            if visible { visible = false; disappearedAt = Date() }
        }
    }

    private func poll() {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var found: CGRect?
        for w in list {
            guard (w[kCGWindowOwnerName as String] as? String)?.lowercased() == "screencaptureui",
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let wd = b["Width"], let h = b["Height"] else { continue }
            // La miniature : petite fenêtre (pas la barre d'outils ni le voile de sélection plein écran).
            guard (60...520).contains(wd), (40...520).contains(h) else { continue }
            found = CGRect(x: x, y: primaryHeight - y - h, width: wd, height: h)
        }
        if let found {
            lastFrame = found
            visible = true
        } else if visible {
            visible = false
            disappearedAt = Date()
        }
    }
}
