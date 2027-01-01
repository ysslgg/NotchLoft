import AppKit
import ApplicationServices

/// Envoie ⌘V (ou des retours arrière) à l'app au premier plan. Demande l'accès Accessibilité.
@MainActor
enum Paster {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Affiche la demande d'accès Accessibilité de macOS (une fois par lancement).
    private static var asked = false
    @discardableResult
    static func ensureTrusted(prompt: Bool = true) -> Bool {
        if AXIsProcessTrusted() { return true }
        if prompt && !asked {
            asked = true
            // Valeur de kAXTrustedCheckOptionPrompt, que le SDK déclare comme une variable globale modifiable.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        return false
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Événements créés par l'app : le raccourci de texte les reconnaît et les ignore.
    static let marker: Int64 = 0x4E4C4F46

    private static func post(key: CGKeyCode, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cghidEventTap)
        }
    }

    /// ⌘V dans l'app active. Renvoie false sans l'accès Accessibilité.
    @discardableResult
    static func pasteShortcut(after delay: TimeInterval = 0.08) -> Bool {
        guard ensureTrusted() else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { post(key: 9, flags: .maskCommand) }
        return true
    }

    static func backspace(_ count: Int) {
        for _ in 0..<count { post(key: 51) }
    }
}

extension NSPasteboard.PasteboardType {
    /// Marque vide posée sur ce que l'app remet elle-même : l'étendoir n'y voit pas une nouvelle capture.
    static let fromNotchLoft = Self("com.notchloft.clip")
}

/// Copie complète du presse-papiers, pour le remettre en place après un collage automatique.
struct PasteboardSnapshot {
    private var items: [[NSPasteboard.PasteboardType: Data]] = []

    init(_ pb: NSPasteboard = .general) {
        for item in pb.pasteboardItems ?? [] {
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            items.append(d)
        }
    }

    func restore(_ pb: NSPasteboard = .general) {
        pb.clearContents()
        let objs: [NSPasteboardItem] = items.map { dict in
            let it = NSPasteboardItem()
            for (t, data) in dict { it.setData(data, forType: t) }
            it.setData(Data(), forType: .fromNotchLoft)
            return it
        }
        if !objs.isEmpty { pb.writeObjects(objs) }
    }
}
