import AppKit

/// Ce qu'un effacement de l'historique va retirer, figé au moment de la question.
struct ClearPlan: Equatable {
    let ids: Set<UUID>
    let keepFavorites: Bool
    /// Favoris gardés, ou effacés avec le reste si `keepFavorites` est faux.
    let favorites: Int
    /// Anciens multi-clips encore à vérifier, compris dans l'effacement.
    let toReview: Int
    /// Un ancien historique illisible, mis de côté, part aussi : ses clips ne sont comptés nulle part.
    let unreadable: Bool

    init(items: [ClipItem], keepFavorites: Bool, unreadable: Bool = false) {
        let dropped = items.filter { !(keepFavorites && $0.pinned) }
        ids = Set(dropped.map(\.id))
        self.keepFavorites = keepFavorites
        favorites = items.filter(\.pinned).count
        toReview = dropped.filter(\.isLocked).count
        self.unreadable = unreadable
    }

    var count: Int { ids.count }
    var isEmpty: Bool { ids.isEmpty && !unreadable }
}

/// Ce que l'utilisateur demande d'effacer. L'historique et l'étendoir sont deux choses : effacer l'un garde l'autre.
enum ClearScope: Equatable { case history(keepFavorites: Bool), shelf, both }

/// Tout ce qui partira, figé au moment de la question.
struct ClearRequest: Equatable {
    var clips: ClearPlan?
    var shelf: ShelfPlan?
    /// Ce qui reste sur l'étendoir quand on n'efface que l'historique.
    var shelfKept = 0

    var count: Int { (clips?.count ?? 0) + (shelf?.count ?? 0) }
    var isEmpty: Bool { clips?.isEmpty ?? true && shelf?.count ?? 0 == 0 }
}

/// Seul chemin des commandes d'effacement du menu, de l'étendoir et du clic droit : rien ne part sans confirmation.
@MainActor
enum ClearHistory {
    static func ask(_ scope: ClearScope, tools: ToolsHub? = nil) {
        let tools = tools ?? .shared
        Task {
            // Ce qui est annoncé est ce qui est vraiment sur le disque, même si l'outil est désactivé.
            await tools.shelf.refresh()
            // La commande vient d'un menu encore en train de se refermer : l'alerte attend le tour suivant. Par la boucle
            // d'événements et non par la file principale, qu'une alerte lancée depuis elle bloquerait : l'oubli des contenus
            // sensibles, par exemple, attendrait la réponse.
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { start(scope, tools.clipboard, tools.shelf, tools.tray) }
            }
        }
    }

    private static func start(_ scope: ClearScope, _ store: ClipboardStore, _ shelf: ScreenshotShelf, _ tray: FileTray) {
        if request(scope, store, shelf, tray).isEmpty {
            let a = NSAlert()
            a.messageText = tr("Nothing to clear")
            _ = WindowActivation.runAlert(a)
        } else {
            run(scope, store: store, shelf: shelf, tray: tray, confirm: present)
        }
    }

    static func request(_ scope: ClearScope, _ store: ClipboardStore, _ shelf: ScreenshotShelf, _ tray: FileTray) -> ClearRequest {
        store.finishCopy()
        var r = ClearRequest()
        switch scope {
        case .history(let keep): r.clips = ClearPlan(items: store.items, keepFavorites: keep, unreadable: store.hasUnreadable)
        case .both: r.clips = ClearPlan(items: store.items, keepFavorites: true, unreadable: store.hasUnreadable)
        case .shelf: break
        }
        // Un clip qui part en même temps ne retient plus sa copie.
        let gone = r.clips?.ids ?? []
        let inUse = Set(tray.items.map(\.path)).union(store.items.filter { !gone.contains($0.id) }.flatMap { $0.fileURLs.map(\.path) })
        let plan = shelf.clearPlan(inUse: inUse)
        if case .history = scope { r.shelfKept = plan.count + plan.kept } else { r.shelf = plan }
        return r
    }

    /// N'efface que ce que l'utilisateur a accepté. Si le contenu a changé pendant qu'il lisait (nouvelle copie, contenu
    /// sensible oublié…), la nouvelle portée lui est soumise à son tour.
    static func run(_ scope: ClearScope, store: ClipboardStore, shelf: ScreenshotShelf, tray: FileTray,
                    confirm: (_ plan: ClearRequest, _ changed: Bool) -> Bool) {
        var plan = request(scope, store, shelf, tray)
        var changed = false
        while !plan.isEmpty, confirm(plan, changed) {
            let now = request(scope, store, shelf, tray)
            if now == plan {
                if let c = plan.clips, !c.isEmpty { store.clear(c) }
                if let s = plan.shelf, s.count > 0 { shelf.clear(s) }
                return
            }
            plan = now
            changed = true
        }
    }

    private static func present(_ plan: ClearRequest, changed: Bool) -> Bool {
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

    static func alert(for plan: ClearRequest, changed: Bool) -> NSAlert {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = plan.clips == nil ? tr("Clear the shelf?")
            : plan.shelf != nil ? tr("Clear history and shelf?")
            : plan.clips?.keepFavorites == true ? tr("Clear clipboard history?") : tr("Clear everything, favorites included?")
        a.informativeText = (changed ? tr("The content just changed. Please confirm again.") + "\n" : "") + message(for: plan)
        a.addButton(withTitle: tr("Cancel")).keyEquivalent = "\r"
        let clear = a.addButton(withTitle: tr("Clear"))
        clear.hasDestructiveAction = true
        clear.keyEquivalent = ""
        return a
    }

    static func message(for plan: ClearRequest) -> String {
        var lines: [String] = []
        if let c = plan.clips {
            if c.count > 0 {
                lines.append(c.count == 1 ? tr("1 clip will be erased, even if it is in a collection.")
                                          : tr("%d clips will be erased, including those in collections.", c.count))
            }
            if c.unreadable { lines.append(tr("An old history that Vela can't read will be erased.")) }
            if c.toReview > 0 { lines.append(tr("Multi-clips to review among them: %d.", c.toReview)) }
            if c.favorites > 0 {
                lines.append(c.keepFavorites ? tr("Favorites kept: %d.", c.favorites) : tr("Favorites erased: %d.", c.favorites))
            }
        }
        if let s = plan.shelf {
            if !s.originals.isEmpty { lines.append(tr("Screenshots taken off the shelf, files kept in their folder: %d.", s.originals.count)) }
            if !s.copies.isEmpty { lines.append(tr("Copied captures moved to the Trash: %d.", s.copies.count)) }
            if s.kept > 0 { lines.append(tr("Kept because used in the file tray or the history: %d.", s.kept)) }
        }
        if plan.clips == nil { lines.append(tr("The clipboard history is kept.")) }
        if plan.shelfKept > 0 { lines.append(tr("The screenshot shelf is kept.")) }
        if plan.clips != nil { lines.append(tr("Erased clips can't be recovered.")) }
        return lines.joined(separator: "\n")
    }
}
