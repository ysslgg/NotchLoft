import Combine
import Foundation

/// Regroupe les outils et active/désactive leur surveillance selon les réglages.
@MainActor
final class ToolsHub {
    static let shared = ToolsHub()

    let clipboard = ClipboardStore()
    let shelf = ScreenshotShelf()
    let tray = FileTray()
    let converter = ConverterModel()
    let system = SystemMonitor()

    private var observers: [AnyCancellable] = []
    private var current: (Bool, Bool)?
    private var agents: Bool?
    private var keys: (Bool, Bool, QuickPasteShortcut)?

    func start() {
        QuickPaste.shared.store = clipboard
        shelf.inUse = { [weak self] in
            guard let self else { return [] }
            return Set(self.tray.items.map(\.path)).union(self.clipboard.items.flatMap { $0.fileURLs.map(\.path) })
        }
        ClipLibrary.shared.store = clipboard
        TextExpander.shared.store = clipboard
        ClipReminders.shared.start(store: clipboard)
        ClipReminders.shared.onOpen = { id in ClipLibrary.shared.show(select: id) }
        apply()
        observers.append(Settings.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } }
        })
        // Raccourcis de texte : la liste suit les modifications de l'historique.
        observers.append(clipboard.$items
            .map { $0.compactMap(\.trigger) }
            .removeDuplicates()
            .sink { _ in DispatchQueue.main.async { MainActor.assumeIsolated { TextExpander.shared.refresh() } } })
    }

    private func apply() {
        let s = Settings.shared
        let wanted = (s.enableClipboard, s.enableShelf)
        if current == nil || wanted.0 != current!.0 { clipboard.setEnabled(wanted.0) }
        if current == nil || wanted.1 != current!.1 { shelf.setEnabled(wanted.1) }
        current = wanted
        let k = (s.enableClipboard, s.clipShortcuts, s.quickPasteShortcut)
        if keys == nil || keys! != k {
            keys = k
            HotKeys.shared.apply(quickPaste: { QuickPaste.shared.toggle() },
                                 pasteRecent: { QuickPaste.shared.pasteRecent($0) })
        }
        TextExpander.shared.refresh()
        PomodoroTimer.shared.settingsChanged()
        let follows = s.enableAgents && s.agentActivity
        if agents != follows {
            agents = follows
            AgentActivity.shared.setEnabled(follows)
            if follows { AgentConnector.shared.start() }
        }
        AgentQuotaCenter.shared.apply(s.quotaOptions)
    }
}
