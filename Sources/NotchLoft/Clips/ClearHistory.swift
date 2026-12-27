import AppKit

/// Ce qu'un effacement de l'historique va retirer, figé au moment de la question.
struct ClearPlan: Equatable {
    let ids: Set<UUID>
    let keepFavorites: Bool
    /// Favoris gardés, ou effacés avec le reste si `keepFavorites` est faux.
    let favorites: Int
    /// Anciens multi-clips encore à vérifier, compris dans l'effacement.
    let toReview: Int

    init(items: [ClipItem], keepFavorites: Bool) {
        let dropped = items.filter { !(keepFavorites && $0.pinned) }
        ids = Set(dropped.map(\.id))
        self.keepFavorites = keepFavorites
        favorites = items.filter(\.pinned).count
        toReview = dropped.filter(\.isLocked).count
    }

    var count: Int { ids.count }
}

/// Seul chemin des commandes « Effacer l'historique » du menu et du clic droit : rien ne part sans confirmation.
@MainActor
enum ClearHistory {
    static func ask(store: ClipboardStore, keepFavorites: Bool) {
        // La commande vient d'un menu encore en train de se refermer : l'alerte attend le tour suivant. Par la boucle
        // d'événements et non par la file principale, qu'une alerte lancée depuis elle bloquerait : l'oubli des contenus
        // sensibles, par exemple, attendrait la réponse.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { start(store: store, keepFavorites: keepFavorites) }
        }
    }

    private static func start(store: ClipboardStore, keepFavorites: Bool) {
        if ClearPlan(items: store.items, keepFavorites: keepFavorites).count == 0 {
            let a = NSAlert()
            a.messageText = tr("Nothing to clear")
            _ = WindowActivation.runAlert(a)
        } else {
            run(store: store, keepFavorites: keepFavorites, confirm: present)
        }
    }

    /// N'efface que ce que l'utilisateur a accepté. Si l'historique a changé pendant qu'il lisait (nouvelle copie, contenu
    /// sensible oublié…), la nouvelle portée lui est soumise à son tour.
    static func run(store: ClipboardStore, keepFavorites: Bool, confirm: (_ plan: ClearPlan, _ changed: Bool) -> Bool) {
        var plan = ClearPlan(items: store.items, keepFavorites: keepFavorites)
        var changed = false
        while plan.count > 0, confirm(plan, changed) {
            let now = ClearPlan(items: store.items, keepFavorites: keepFavorites)
            if now == plan { return store.clear(plan) }
            plan = now
            changed = true
        }
    }

    private static func present(_ plan: ClearPlan, changed: Bool) -> Bool {
        let a = alert(for: plan, changed: changed)
        // « Annuler » répond déjà à Retour, et un bouton n'a qu'une touche : Échap est relayé ici.
        let esc = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.keyCode == 53 else { return e }
            MainActor.assumeIsolated { a.buttons[0].performClick(nil) }
            return nil
        }
        defer { if let esc { NSEvent.removeMonitor(esc) } }
        return WindowActivation.runAlert(a) == .alertSecondButtonReturn
    }

    static func alert(for plan: ClearPlan, changed: Bool) -> NSAlert {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = plan.keepFavorites ? tr("Clear clipboard history?") : tr("Clear everything, favorites included?")
        a.informativeText = (changed ? tr("The history just changed. Please confirm again.") + "\n" : "") + message(for: plan)
        a.addButton(withTitle: tr("Cancel")).keyEquivalent = "\r"
        let clear = a.addButton(withTitle: tr("Clear"))
        clear.hasDestructiveAction = true
        clear.keyEquivalent = ""
        return a
    }

    static func message(for plan: ClearPlan) -> String {
        var lines = [plan.count == 1 ? tr("1 clip will be erased, even if it is in a collection.")
                                     : tr("%d clips will be erased, including those in collections.", plan.count)]
        if plan.toReview > 0 { lines.append(tr("Multi-clips to review among them: %d.", plan.toReview)) }
        if plan.favorites > 0 {
            lines.append(plan.keepFavorites ? tr("Favorites kept: %d.", plan.favorites)
                                            : tr("Favorites erased: %d.", plan.favorites))
        }
        lines.append(tr("This can't be undone."))
        return lines.joined(separator: "\n")
    }
}
