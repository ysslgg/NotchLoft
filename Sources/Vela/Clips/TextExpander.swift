import AppKit
import ApplicationServices

/// Raccourcis de texte : taper « ;bonjour » n'importe où le remplace par le clip associé.
/// Écoute le clavier (lecture seule) seulement quand au moins un raccourci existe.
@MainActor
final class TextExpander {
    static let shared = TextExpander()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var buffer = ""
    private var triggers: [String: UUID] = [:]
    private var busy = false
    weak var store: ClipboardStore?
    /// Presse-papiers et clavier du Mac, sauf dans les tests.
    var pasteboard = NSPasteboard.general
    var backspace: (Int) -> Void = { Paster.backspace($0) }
    var paste: () -> Void = { Paster.pasteShortcut(after: 0) }

    /// Met à jour la liste des raccourcis et démarre/arrête l'écoute du clavier.
    func refresh() {
        guard let store else { return }
        load(Settings.shared.textShortcuts && Settings.shared.enableClipboard ? store.items : [])
        if triggers.isEmpty { stop() } else { start() }
    }

    func load(_ items: [ClipItem]) {
        var map: [String: UUID] = [:]
        for it in items { if let t = it.trigger { map[t] = it.id } }
        triggers = map
    }

    private func start() {
        guard tap == nil else { return }
        guard Paster.ensureTrusted() else { return }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { MainActor.assumeIsolated { TextExpander.shared.reenable() } }
                return Unmanaged.passUnretained(event)
            }
            guard event.getIntegerValueField(.eventSourceUserData) != Paster.marker else {
                return Unmanaged.passUnretained(event)
            }
            if type != .keyDown {
                DispatchQueue.main.async { MainActor.assumeIsolated { TextExpander.shared.reset() } }
                return Unmanaged.passUnretained(event)
            }
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            var len = 0
            var chars = [UniChar](repeating: 0, count: 8)
            event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &len, unicodeString: &chars)
            let s = String(utf16CodeUnits: chars, count: len)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { TextExpander.shared.key(code: code, flags: flags, chars: s) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .listenOnly, eventsOfInterest: CGEventMask(mask),
                                           callback: callback, userInfo: nil) else {
            CGRequestListenEventAccess()
            return
        }
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tap = nil
        source = nil
        buffer = ""
    }

    private func reenable() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }
    private func reset() { buffer = "" }

    func key(code: Int64, flags: CGEventFlags, chars: String) {
        guard !busy else { return }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) { buffer = ""; return }
        switch code {
        case 51: if !buffer.isEmpty { buffer.removeLast() }; return     // retour arrière
        case 36, 48, 53, 76, 123, 124, 125, 126: buffer = ""; return    // entrée, tab, échap, flèches
        default: break
        }
        guard !chars.isEmpty, !chars.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return }
        buffer += chars
        if buffer.count > 64 { buffer = String(buffer.suffix(64)) }
        // Le plus long raccourci qui termine ce qu'on vient de taper.
        guard let (trigger, id) = triggers.filter({ buffer.hasSuffix($0.key) }).max(by: { $0.key.count < $1.key.count }),
              let store, let item = store.item(id) else { return }
        buffer = ""
        expand(trigger: trigger, item: item, store: store)
    }

    private func expand(trigger: String, item: ClipItem, store: ClipboardStore) {
        guard !item.isLocked else { return }
        busy = true
        let saved = PasteboardSnapshot(pasteboard)
        backspace(trigger.count)
        store.write(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.paste()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                MainActor.assumeIsolated {
                    saved.restore(self.pasteboard)
                    store.ignoreCurrentPasteboard()
                    self.busy = false
                }
            }
        }
    }
}
