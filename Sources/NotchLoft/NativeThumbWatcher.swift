import AppKit
import ApplicationServices

/// Suit la miniature flottante que macOS affiche après une capture (processus « screencaptureui »),
/// pour que notre animation parte exactement de sa place, au moment où elle disparaît.
/// Rien n'est consulté tant que screencaptureui ne tourne pas.
@MainActor
final class NativeThumbWatcher {
    static let shared = NativeThumbWatcher()

    /// Dernier cadre connu de la miniature macOS (coordonnées écran Cocoa, origine en bas à gauche).
    private(set) var lastFrame: CGRect?
    private(set) var disappearedAt = Date.distantPast
    private var visible = false
    private var timer: Timer?
    private var observation: NSKeyValueObservation?

    /// Lecture par l'accessibilité, hors du fil principal : un screencaptureui figé ne doit pas nous bloquer.
    private let queue = DispatchQueue(label: "notchloft.nativethumb", qos: .userInitiated)
    private var reading = false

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

    /// Place où macOS pose sa miniature pour une image donnée, quand on n'a pas pu la lire : au plus 180 pt de
    /// large, aux proportions de l'écran au plus, à 16 pt du bord droit et du Dock (mesuré sur macOS 27).
    /// Approché : macOS descend par exemple une miniature étroite à côté du Dock quand elle y tient.
    static func expectedFrame(for image: CGSize, on screen: NSScreen) -> CGRect? {
        guard image.width > 0, image.height > 0, screen.frame.width > 0 else { return nil }
        let maxWidth: CGFloat = 180, margin: CGFloat = 16
        let maxHeight = maxWidth * screen.frame.height / screen.frame.width
        let scale = min(maxWidth / image.width, maxHeight / image.height)
        let w = image.width * scale, h = image.height * scale
        let area = screen.visibleFrame
        return CGRect(x: area.maxX - margin - w, y: area.minY + margin, width: w, height: h)
    }

    private func updatePolling() {
        let running = Self.process != nil
        if running, timer == nil {
            let t = Timer(timeInterval: 0.08, repeats: true) { _ in
                MainActor.assumeIsolated { NativeThumbWatcher.shared.poll() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !running, let t = timer {
            t.invalidate()
            timer = nil
            update(nil)
        }
    }

    private static var process: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }
    }

    private func poll() {
        // Reconnu à son processus et non au nom de ses fenêtres, que macOS traduit (« Capture d’écran »).
        guard let pid = Self.process?.processIdentifier else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        if let frame = Self.smallWindow(of: pid) {
            update(Self.flipped(frame, primaryHeight))
        } else if AXIsProcessTrusted() {
            guard !reading else { return }
            reading = true
            queue.async {
                let frame = Self.accessibleThumbnail(of: pid)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        let watcher = NativeThumbWatcher.shared
                        watcher.reading = false
                        guard watcher.timer != nil else { return }   // screencaptureui a quitté entre-temps
                        watcher.update(frame.map { Self.flipped($0, primaryHeight) })
                    }
                }
            }
        } else {
            update(nil)
        }
    }

    private func update(_ frame: CGRect?) {
        if let frame {
            lastFrame = frame
            visible = true
        } else if visible {
            visible = false
            disappearedAt = Date()
        }
    }

    /// Les fenêtres se mesurent depuis le haut de l'écran principal, Cocoa depuis le bas.
    private static func flipped(_ r: CGRect, _ primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// La miniature a sa propre petite fenêtre (à ne pas confondre avec la barre d'outils ou le voile de sélection).
    private static func smallWindow(of pid: pid_t) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        return list.lazy.compactMap { w -> CGRect? in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let wd = b["Width"], let h = b["Height"],
                  (60...520).contains(wd), (40...520).contains(h) else { return nil }
            return CGRect(x: x, y: y, width: wd, height: h)
        }.first
    }

    /// Sur macOS 27, la miniature est dessinée dans une fenêtre qui couvre tout l'écran : seule l'accessibilité
    /// donne sa vraie place.
    private nonisolated static func accessibleThumbnail(of pid: pid_t) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        func value(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
            var v: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
        }
        for w in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            var origin = CGPoint.zero, size = CGSize.zero
            guard let p = value(w, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
                  let s = value(w, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
                  AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size),
                  (10...340).contains(size.width), (10...340).contains(size.height) else { continue }
            return CGRect(origin: origin, size: size)
        }
        return nil
    }
}
