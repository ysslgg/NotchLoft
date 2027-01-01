import AppKit

/// NotchLoft vit sans icône dans le Dock (app « accessoire »). Sous macOS 14 et plus, une telle app ne peut
/// pas toujours passer au premier plan quand on clique dans l'encoche : ses fenêtres (bibliothèque,
/// accueil) s'ouvraient derrière l'app en cours et le clavier restait chez elle. Le temps qu'une de ces
/// fenêtres est ouverte, l'app devient « normale » (icône dans le Dock, ⌘Tab) puis redevient discrète.
@MainActor
enum WindowActivation {
    private static var open = Set<ObjectIdentifier>()

    /// macOS remet l'icône du fichier chaque fois que l'app entre dans le Dock : celle choisie se repose après.
    private static func showInDock() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        Settings.shared.appIcon.apply()
    }

    static func bringForward(_ window: NSWindow) {
        open.insert(ObjectIdentifier(window))
        showInDock()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        // Deuxième essai, une fois le changement de rôle pris en compte par le système.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    static func closed(_ window: NSWindow) {
        open.remove(ObjectIdentifier(window))
        if open.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    /// Fenêtre « Ouvrir » au premier plan, puis retour au mode discret.
    static func runOpenPanel(_ panel: NSOpenPanel) -> [URL]? {
        showInDock()
        NSApp.activate()
        let ok = panel.runModal() == .OK
        if open.isEmpty { NSApp.setActivationPolicy(.accessory) }
        return ok ? panel.urls : nil
    }

    /// Alerte au premier plan, puis retour au mode discret.
    static func runAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        showInDock()
        NSApp.activate()
        let r = alert.runModal()
        if open.isEmpty { NSApp.setActivationPolicy(.accessory) }
        return r
    }
}
