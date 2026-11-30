import AppKit
import Carbon.HIToolbox

/// Raccourcis clavier globaux (API Carbon : aucune autorisation nécessaire).
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { HotKeys.shared.actions[key]?() } }
            return noErr
        }, 1, &spec, nil, &handler)
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
    }

    func register(key: Int, modifiers: Int, _ action: @escaping () -> Void) {
        let n = UInt32(actions.count + 1)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4E4C4654), id: n)
        if RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref) == noErr,
           let ref {
            refs.append(ref)
            actions[n] = action
        }
    }

    /// Codes de touche des chiffres 1…9 puis 0.
    static let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                            kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]

    /// (Re)déclare les raccourcis selon les réglages.
    func apply(quickPaste: @escaping () -> Void, pasteRecent: @escaping (Int) -> Void) {
        unregisterAll()
        let s = Settings.shared
        guard s.clipShortcuts, s.enableClipboard else { return }
        let mods: Int
        switch s.quickPasteShortcut {
        case .ctrlCmdV: mods = controlKey | cmdKey
        case .optCmdV: mods = optionKey | cmdKey
        case .shiftCmdV: mods = shiftKey | cmdKey
        case .ctrlOptV: mods = controlKey | optionKey
        }
        register(key: kVK_ANSI_V, modifiers: mods, quickPaste)
        // ⌃⌘1…9 puis ⌃⌘0 : colle directement les 10 dernières copies.
        for (i, k) in Self.digitKeys.enumerated() {
            register(key: k, modifiers: controlKey | cmdKey) { pasteRecent(i) }
        }
    }
}
