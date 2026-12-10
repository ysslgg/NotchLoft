import AppKit

/// Place libre dans la barre des menus de chaque côté de l'encoche, pour que le minuteur de l'encoche fermée
/// ne cache pas les icônes de droite ni les menus de l'app au premier plan (une annonce ou l'encoche ouverte, si).
/// Lu par Accessibilité (seule source des positions des icônes) ; sans autorisation, la place est supposée libre.
@MainActor
final class MenuBarRoom: ObservableObject {
    static let shared = MenuBarRoom()

    /// Écart libre entre chaque bord de l'encoche et l'élément le plus proche, de chaque côté.
    @Published private(set) var left: CGFloat = .greatestFiniteMagnitude
    @Published private(set) var right: CGFloat = .greatestFiniteMagnitude

    /// Rectangle de l'encoche en coordonnées écran Cocoa, fourni par la fenêtre de l'encoche.
    var notchFrame: () -> CGRect? = { nil }

    private let queue = DispatchQueue(label: "notchloft.menubar", qos: .utility)
    /// Apps qui ont des icônes dans la barre des menus : interroger toutes les apps coûte ~2 s.
    private var extrasPIDs: [pid_t] = []
    private var needsFullScan = true
    private var busy = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var active = false

    private init() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MenuBarRoom.shared.needsFullScan = true }
            })
        }
        observers.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                        queue: .main) { _ in
            MainActor.assumeIsolated { MenuBarRoom.shared.refresh() }
        })
    }

    /// Mesure régulière tant que l'encoche fermée affiche quelque chose dans ses ailes.
    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        timer?.invalidate(); timer = nil
        guard on else { return }
        refresh()
        let t = Timer(timeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { MenuBarRoom.shared.refresh() }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Mesure tout de suite (une annonce va s'afficher, l'app au premier plan a changé…).
    func refresh() {
        // Aide aux tests : NOTCHLOFT_MENUBAR_ROOM=<gauche>,<droite> impose la place libre (en points).
        if let v = ProcessInfo.processInfo.environment["NOTCHLOFT_MENUBAR_ROOM"]?.split(separator: ",")
            .compactMap({ Double($0) }), v.count == 2 {
            left = v[0]; right = v[1]
            return
        }
        guard !busy, AXIsProcessTrusted(), let notch = notchFrame(),
              let primary = NSScreen.screens.first?.frame.height else { return }
        busy = true
        // Coordonnées d'Accessibilité : origine en haut à gauche de l'écran principal.
        let top = primary - notch.maxY
        let band = CGRect(x: notch.minX, y: top, width: notch.width, height: max(notch.height, 24))
        let full = needsFullScan
        needsFullScan = false
        let known = extrasPIDs
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let candidates = full
            ? NSWorkspace.shared.runningApplications.map(\.processIdentifier)
            : known
        queue.async {
            var pids: [pid_t] = []
            var frames: [CGRect] = []
            for pid in candidates {
                let items = Self.items(of: pid, attribute: "AXExtrasMenuBar")
                if items != nil { pids.append(pid) }
                frames += items ?? []
            }
            if let front { frames += Self.items(of: front, attribute: kAXMenuBarAttribute) ?? [] }
            let (l, r) = Self.room(around: band, frames: frames)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let me = MenuBarRoom.shared
                    me.busy = false
                    if full { me.extrasPIDs = pids }
                    if abs(me.left - l) > 0.5 { me.left = l }
                    if abs(me.right - r) > 0.5 { me.right = r }
                }
            }
        }
    }

    /// Plus petit écart entre l'encoche et un élément visible de la barre, à gauche comme à droite.
    nonisolated private static func room(around notch: CGRect, frames: [CGRect]) -> (CGFloat, CGFloat) {
        var left = CGFloat.greatestFiniteMagnitude, right = CGFloat.greatestFiniteMagnitude
        for f in frames where f.width > 0 && f.minY < notch.maxY && f.maxY > notch.minY {
            // Ce que macOS range sous l'encoche est masqué : il ne gêne pas.
            if f.minX >= notch.minX - 1 && f.maxX <= notch.maxX + 1 { continue }
            if f.midX >= notch.midX {
                right = min(right, max(0, f.minX - notch.maxX))
            } else {
                left = min(left, max(0, notch.minX - f.maxX))
            }
        }
        return (left, right)
    }

    /// Cadres des éléments d'une barre (menus de l'app ou icônes à droite), ou nil si l'app n'en a pas.
    nonisolated private static func items(of pid: pid_t, attribute: String) -> [CGRect]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, attribute as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        var kids: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &kids) == .success,
              let list = kids as? [AXUIElement] else { return [] }
        return list.compactMap { el in
            var p: CFTypeRef?, s: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p) == .success,
                  AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s) == .success,
                  let p, let s else { return nil }
            var pt = CGPoint.zero, sz = CGSize.zero
            AXValueGetValue(p as! AXValue, .cgPoint, &pt)
            AXValueGetValue(s as! AXValue, .cgSize, &sz)
            return CGRect(origin: pt, size: sz)
        }
    }
}
