import AppKit
import CoreAudio
import IOKit.ps
import Network
import SwiftUI

// Annonces : l'encoche fermée s'élargit quelques secondes pour signaler un événement du Mac
// (téléchargement terminé, disque branché, chargeur, sortie audio, Verr. Maj, Wi-Fi), puis s'efface.

enum AnnouncementKind: String, CaseIterable, Identifiable {
    case download, disk, power, audio, capsLock, wifi, pomodoro
    var id: String { rawValue }

    var title: String {
        switch self {
        case .download: tr("Downloads")
        case .disk: tr("Disks")
        case .power: tr("Charger & battery")
        case .audio: tr("Headphones & audio output")
        case .capsLock: tr("Caps Lock")
        case .wifi: tr("Wi-Fi")
        case .pomodoro: tr("Pomodoro")
        }
    }

    var settingKey: String { "announce." + rawValue }
}

struct Announcement: Identifiable, Equatable {
    enum Icon { case symbol(String, Color), image(NSImage) }

    let id = UUID()
    let kind: AnnouncementKind
    var icon: Icon
    var title: String
    var subtitle: String?
    /// Bouton à droite (« Afficher », « Éjecter »…).
    var actionLabel: String?
    var action: (() -> Void)?
    var duration: TimeInterval = 3.5
    /// Affichée même en plein écran (batterie faible).
    var urgent = false
    /// Remplace l'annonce en cours du même type au lieu d'attendre (Verr. Maj tapé deux fois…).
    var replacesSameKind = true
    /// Fichier : on peut glisser l'icône hors de l'encoche.
    var fileURL: URL?
    /// Mise en charge : niveau de batterie (0…1), dessiné comme un remplissage qui monte avec une vague.
    var chargeLevel: Double?
    /// Temps qu'elle reste une fois la souris partie.
    var lingerAfterHover: TimeInterval = 1.2
    /// Fin d'une session Pomodoro : grande carte avec ses boutons (PomodoroAnnouncementView).
    var pomodoro: PomodoroCardInfo?

    static func == (a: Announcement, b: Announcement) -> Bool { a.id == b.id }
}

/// File d'attente des annonces : une à la fois, quelques secondes chacune.
@MainActor
final class Announcer: ObservableObject {
    static let shared = Announcer()
    @Published private(set) var current: Announcement?
    /// La souris est sur l'annonce : elle reste affichée.
    var hovering = false { didSet { if !hovering { scheduleEnd(after: current?.lingerAfterHover ?? 1.2) } } }
    /// Faux tant que l'encoche est ouverte ou utilisée : les annonces attendent.
    var canShow: () -> Bool = { true }

    private var queue: [Announcement] = []
    private var endWork: DispatchWorkItem?

    func post(_ a: Announcement) {
        let s = Settings.shared
        guard s.announcements, UserDefaults.standard.object(forKey: a.kind.settingKey) as? Bool ?? true else { return }
        if !a.urgent && FullscreenCheck.frontAppIsFullscreen() { return }
        if a.replacesSameKind {
            queue.removeAll { $0.kind == a.kind }
            if current?.kind == a.kind { current = a; scheduleEnd(after: a.duration); return }
        }
        queue.append(a)
        next()
    }

    func dismiss() {
        endWork?.cancel()
        current = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.next() }
    }

    /// Retire les annonces d'un type, affichée ou en attente (session Pomodoro lancée depuis ailleurs…).
    func withdraw(kind: AnnouncementKind) {
        queue.removeAll { $0.kind == kind }
        if current?.kind == kind { dismiss() }
    }

    /// L'encoche s'ouvre : l'annonce en cours s'efface, les suivantes attendent.
    func suspend() {
        if let c = current { queue.insert(c, at: 0) }
        endWork?.cancel()
        current = nil
    }

    func resume() { next() }

    private func next() {
        guard current == nil, !queue.isEmpty, canShow() else { return }
        let a = queue.removeFirst()
        current = a
        scheduleEnd(after: a.duration)
    }

    private func scheduleEnd(after t: TimeInterval) {
        endWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.hovering else { return }
                self.dismiss()
            }
        }
        endWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }
}

/// Une app est en plein écran devant : on n'interrompt pas une vidéo ou une présentation.
enum FullscreenCheck {
    @MainActor
    static func frontAppIsFullscreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, let screen = NSScreen.main,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            if (b["Width"] ?? 0) >= screen.frame.width, (b["Height"] ?? 0) >= screen.frame.height { return true }
        }
        return false
    }
}

// MARK: - Sources

/// Observe le Mac et publie les annonces.
@MainActor
final class AnnouncementSources {
    static let shared = AnnouncementSources()
    private let announcer = Announcer.shared
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        watchDownloads()
        watchDisks()
        watchPower()
        watchAudio()
        watchCapsLock()
        watchNetwork()
        // Aide aux tests et aux captures : NOTCHLOFT_ANNOUNCE_DEMO=power (ou audio, wifi…) affiche un exemple.
        if let demo = ProcessInfo.processInfo.environment["NOTCHLOFT_ANNOUNCE_DEMO"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { self.demo(demo) } }
        }
    }

    private func demo(_ name: String) {
        let green = Color(red: 0.35, green: 0.85, blue: 0.5)
        let a: Announcement
        switch name {
        case "power": a = Announcement(kind: .power, icon: .symbol("bolt.fill", green), title: tr("Charging · %d %%", 54),
                                       subtitle: tr("%@ until full", "1 h 20"), duration: 8, chargeLevel: 0.54)
        case "power100": a = Announcement(kind: .power, icon: .symbol("bolt.fill", green), title: tr("Charging · %d %%", 100),
                                          subtitle: tr("You can unplug your Mac."), duration: 8, chargeLevel: 1)
        case "full": a = Announcement(kind: .power, icon: .symbol("battery.100percent.bolt", green), title: tr("Fully charged"),
                                      subtitle: tr("You can unplug your Mac."), duration: 8, chargeLevel: 1)
        case "download":
            let u = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
            a = Announcement(kind: .download, icon: .image(NSWorkspace.shared.icon(forFileType: "pdf")), title: tr("Download complete"),
                             subtitle: "Rapport trimestriel.pdf · 2.4 MB", actionLabel: tr("Show"), action: { _ = u }, duration: 8)
        case "disk":
            a = Announcement(kind: .disk, icon: .image(NSWorkspace.shared.icon(forFile: "/Volumes")), title: "Clé USB",
                             subtitle: tr("%@ free", "28.4 GB"), actionLabel: tr("Eject"), action: {}, duration: 8)
        case "eject":
            a = Announcement(kind: .disk, icon: .symbol("checkmark.circle.fill", green), title: tr("Safe to disconnect"),
                             subtitle: "Clé USB", duration: 8)
        case "caps":
            a = Announcement(kind: .capsLock, icon: .symbol("capslock.fill", .white), title: tr("Caps Lock on"), duration: 8)
        case "low": a = Announcement(kind: .power, icon: .symbol("battery.25percent", Color(red: 1, green: 0.4, blue: 0.4)),
                                     title: tr("Low battery · %d %%", 10), subtitle: tr("Plug in your Mac soon."), duration: 8, urgent: true)
        case "audio": a = Announcement(kind: .audio, icon: .symbol("airpodspro", .white), title: tr("%@ connected", "AirPods Pro"),
                                       subtitle: [tr("L %@", "80 %"), tr("R %@", "75 %"), tr("Case %@", "40 %")].joined(separator: " · "),
                                       duration: 8)
        case "wifi": a = Announcement(kind: .wifi, icon: .symbol("wifi", .white), title: tr("Wi-Fi connected"), duration: 8)
        case "offline": a = Announcement(kind: .wifi, icon: .symbol("wifi.slash", Color(red: 1, green: 0.7, blue: 0.3)),
                                         title: tr("No Internet connection"), duration: 8)
        default: return
        }
        announcer.post(a)
    }

    // MARK: Téléchargements

    private var downloadsWatcher: DispatchSourceFileSystemObject?
    /// Fichiers déjà vus, repérés par leur nom et leur date d'arrivée dans le dossier : un fichier
    /// retéléchargé sous le même nom (Safari remplace alors l'ancien) compte comme un nouveau.
    private var knownDownloads = Set<String>()
    private var downloadScan: DispatchWorkItem?
    private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "tmp", "opdownload"]

    private var downloadsURL: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    /// L'ouverture du dossier peut déclencher la demande d'accès de macOS, qui bloque l'appel tant qu'on
    /// n'y a pas répondu : elle se fait donc en arrière-plan pour que l'app reste utilisable.
    private func watchDownloads() {
        let path = downloadsURL.path
        DispatchQueue.global(qos: .utility).async {
            let fd = open(path, O_EVTONLY)
            let keys = Set(Self.downloadEntries(in: URL(fileURLWithPath: path)).map(\.key))
            DispatchQueue.main.async {
                MainActor.assumeIsolated { AnnouncementSources.shared.startDownloadsSource(fd: fd, keys: keys) }
            }
        }
    }

    private func startDownloadsSource(fd: Int32, keys: Set<String>) {
        knownDownloads = keys
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                // Courte attente : laisse le navigateur finir de renommer le fichier.
                self?.downloadScan?.cancel()
                let w = DispatchWorkItem { MainActor.assumeIsolated { self?.scanDownloads() } }
                self?.downloadScan = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        downloadsWatcher = src
    }

    private struct DownloadEntry {
        let url: URL
        let added: Date
        let size: Int?
        var key: String { "\(url.lastPathComponent)|\(added.timeIntervalSince1970)" }
    }

    private nonisolated static func downloadEntries(in dir: URL) -> [DownloadEntry] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey, .fileSizeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        return urls.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return DownloadEntry(url: u, added: v?.addedToDirectoryDate ?? v?.creationDate ?? .distantPast, size: v?.fileSize)
        }
    }

    private func scanDownloads() {
        let entries = Self.downloadEntries(in: downloadsURL)
        let fresh = entries.filter { !knownDownloads.contains($0.key) }
        knownDownloads = Set(entries.map(\.key))
        for entry in fresh {
            let url = entry.url, name = url.lastPathComponent
            guard !Self.partialExtensions.contains(url.pathExtension.lowercased()) else { continue }
            // Seulement un fichier qui vient d'arriver (pas un renommage d'ancien fichier).
            guard -entry.added.timeIntervalSinceNow < 30 else { continue }
            let size = entry.size.map { ClipFormat.bytes($0) }
            announcer.post(Announcement(kind: .download, icon: .image(NSWorkspace.shared.icon(forFile: url.path)),
                                        title: tr("Download complete"),
                                        subtitle: [name, size].compactMap { $0 }.joined(separator: " · "),
                                        actionLabel: tr("Show"),
                                        action: { NSWorkspace.shared.activateFileViewerSelecting([url]) },
                                        duration: 5, replacesSameKind: false, fileURL: url))
        }
    }

    // MARK: Disques

    private func watchDisks() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { AnnouncementSources.shared.mounted(url) }
        }
    }

    private func mounted(_ url: URL) {
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
                                         .volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeIsBrowsableKey]
        guard let v = try? url.resourceValues(forKeys: keys), v.volumeIsBrowsable == true,
              v.volumeIsInternal != true || v.volumeIsEjectable == true || v.volumeIsRemovable == true else { return }
        let name = v.volumeLocalizedName ?? url.lastPathComponent
        let free = v.volumeAvailableCapacity.map { tr("%@ free", ClipFormat.bytes($0)) }
        announcer.post(Announcement(kind: .disk, icon: .image(NSWorkspace.shared.icon(forFile: url.path)),
                                    title: name, subtitle: free, actionLabel: tr("Eject"),
                                    action: { AnnouncementSources.shared.eject(url, name: name) }, duration: 6,
                                    replacesSameKind: false))
    }

    private func eject(_ url: URL, name: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = true
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: url) } catch { ok = false }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Announcer.shared.post(Announcement(
                        kind: .disk,
                        icon: .symbol(ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                                      ok ? Color(red: 0.35, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.7, blue: 0.3)),
                        title: ok ? tr("Safe to disconnect") : tr("Can't eject %@", name),
                        subtitle: ok ? name : tr("A file on it is still in use."), duration: 3.5))
                }
            }
        }
    }

    // MARK: Chargeur et batterie

    private var lastBattery: BatteryInfo?
    private var powerSource: CFRunLoopSource?

    private func watchPower() {
        lastBattery = SystemMonitor.readBattery()
        let src = IOPSNotificationCreateRunLoopSource({ _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { AnnouncementSources.shared.powerChanged() } }
        }, nil)?.takeRetainedValue()
        if let src {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            powerSource = src
        }
    }

    private func powerChanged() {
        let b = SystemMonitor.readBattery()
        guard b.hasBattery, let old = lastBattery else { lastBattery = b; return }
        lastBattery = b
        let green = Color(red: 0.35, green: 0.85, blue: 0.5)
        if b.isPluggedIn != old.isPluggedIn {
            let detail = b.minutes.map { m in
                b.isPluggedIn ? tr("%@ until full", Self.duration(m)) : tr("%@ left", Self.duration(m))
            }
            announcer.post(Announcement(kind: .power,
                                        icon: .symbol(b.isPluggedIn ? "bolt.fill" : "battery.75percent", b.isPluggedIn ? green : .white),
                                        title: b.isPluggedIn ? tr("Charging · %d %%", b.percent) : tr("On battery · %d %%", b.percent),
                                        subtitle: detail, duration: b.isPluggedIn ? 4.5 : 3.5,
                                        chargeLevel: b.isPluggedIn ? Double(b.percent) / 100 : nil))
            return
        }
        // Batterie faible : à 20 % puis 10 %, en descendant, sur batterie.
        if !b.isPluggedIn, let level = [10, 20].first(where: { b.percent <= $0 && old.percent > $0 }) {
            announcer.post(Announcement(kind: .power, icon: .symbol("battery.25percent", Color(red: 1, green: 0.4, blue: 0.4)),
                                        title: tr("Low battery · %d %%", b.percent),
                                        subtitle: level == 10 ? tr("Plug in your Mac soon.") : b.minutes.map { tr("%@ left", Self.duration($0)) },
                                        duration: 5, urgent: true))
            return
        }
        // Charge atteinte (niveau choisi), sur secteur.
        let target = Settings.shared.fullChargeLevel
        if b.isPluggedIn, b.percent >= target, old.percent < target {
            announcer.post(Announcement(kind: .power, icon: .symbol("battery.100percent.bolt", green),
                                        title: target >= 100 ? tr("Fully charged") : tr("Charged to %d %%", b.percent),
                                        subtitle: tr("You can unplug your Mac."), duration: 4.5,
                                        chargeLevel: Double(b.percent) / 100))
        }
    }

    private static func duration(_ m: Int) -> String {
        m >= 60 ? tr("%d h %02d", m / 60, m % 60) : tr("%d min", m)
    }

    // MARK: Sortie audio

    private var lastOutput: AudioDeviceID = 0

    private func watchAudio() {
        lastOutput = Self.defaultOutput()
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main) { _, _ in
            MainActor.assumeIsolated { AnnouncementSources.shared.outputChanged() }
        }
    }

    private static func defaultOutput() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func deviceName(_ id: AudioDeviceID) -> String {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name else { return "?" }
        return n.takeRetainedValue() as String
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32 {
        var t: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
        return t
    }

    private func outputChanged() {
        let id = Self.defaultOutput()
        guard id != 0, id != lastOutput else { return }
        lastOutput = id
        let name = Self.deviceName(id)
        let lower = name.lowercased()
        let bluetooth = Self.transport(id) == kAudioDeviceTransportTypeBluetooth
            || Self.transport(id) == kAudioDeviceTransportTypeBluetoothLE
        let symbol = lower.contains("airpods max") ? "airpodsmax"
            : lower.contains("airpods pro") ? "airpodspro"
            : lower.contains("airpods") ? "airpods"
            : lower.contains("beats") || bluetooth ? "headphones"
            : lower.contains("hdmi") || lower.contains("display") ? "tv" : "hifispeaker.fill"
        var a = Announcement(kind: .audio, icon: .symbol(symbol, .white),
                             title: bluetooth ? tr("%@ connected", name) : tr("Sound output: %@", name),
                             subtitle: nil, duration: 4)
        announcer.post(a)
        // Batterie des écouteurs Bluetooth, quand macOS la connaît (lecture un peu lente : en arrière-plan).
        guard bluetooth else { return }
        let id0 = a.id
        DispatchQueue.global(qos: .utility).async {
            let battery = Self.bluetoothBattery(named: name)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let battery, Announcer.shared.current?.id == id0 else { return }
                    a.subtitle = battery
                    Announcer.shared.post(a)
                }
            }
        }
    }

    /// « G 80 % · D 75 % · Boîtier 40 % », lu dans le rapport Bluetooth du système.
    private nonisolated static func bluetoothBattery(named name: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        for item in items {
            for (_, value) in item {
                guard let devices = value as? [[String: Any]] else { continue }
                for dev in devices {
                    guard let (devName, info) = dev.first, devName == name, let info = info as? [String: Any] else { continue }
                    var parts: [String] = []
                    if let l = info["device_batteryLevelLeft"] as? String { parts.append(tr("L %@", l)) }
                    if let r = info["device_batteryLevelRight"] as? String { parts.append(tr("R %@", r)) }
                    if let c = info["device_batteryLevelCase"] as? String { parts.append(tr("Case %@", c)) }
                    if parts.isEmpty, let m = info["device_batteryLevelMain"] as? String { parts.append(m) }
                    return parts.isEmpty ? nil : parts.joined(separator: " · ")
                }
            }
        }
        return nil
    }

    // MARK: Verr. Maj

    private var capsOn = NSEvent.modifierFlags.contains(.capsLock)
    private var flagsMonitors: [Any] = []

    private func watchCapsLock() {
        let handler: (NSEvent) -> Void = { e in
            let on = e.modifierFlags.contains(.capsLock)
            MainActor.assumeIsolated { AnnouncementSources.shared.capsChanged(on) }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler) { flagsMonitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { handler($0); return $0 }) {
            flagsMonitors.append(m)
        }
    }

    private func capsChanged(_ on: Bool) {
        guard on != capsOn else { return }
        capsOn = on
        announcer.post(Announcement(kind: .capsLock, icon: .symbol(on ? "capslock.fill" : "capslock", .white),
                                    title: on ? tr("Caps Lock on") : tr("Caps Lock off"), duration: 1.6))
    }

    // MARK: Wi-Fi

    private let pathMonitor = NWPathMonitor()
    private var lastOnline: Bool?
    private var netWork: DispatchWorkItem?

    private func watchNetwork() {
        pathMonitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { AnnouncementSources.shared.networkChanged(online: online, wifi: wifi) }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "notchloft.network"))
    }

    private func networkChanged(online: Bool, wifi: Bool) {
        guard let last = lastOnline else { lastOnline = online; return }
        guard online != last else { return }
        lastOnline = online
        // Attente : une coupure d'une seconde (changement de borne) n'est pas annoncée.
        netWork?.cancel()
        let w = DispatchWorkItem {
            MainActor.assumeIsolated {
                let s = AnnouncementSources.shared
                guard s.lastOnline == online else { return }
                s.announcer.post(Announcement(
                    kind: .wifi,
                    icon: .symbol(online ? "wifi" : "wifi.slash", online ? .white : Color(red: 1, green: 0.7, blue: 0.3)),
                    title: online ? (wifi ? tr("Wi-Fi connected") : tr("Back online")) : tr("No Internet connection"),
                    duration: 3))
            }
        }
        netWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }
}

// MARK: - Vue

/// L'annonce, façon Dynamic Island : l'encoche grandit vers le bas ; dessous, l'icône animée, le titre et le
/// détail, le bouton éventuel, et un fin trait qui montre le temps restant. Chaque type a son animation, qui
/// occupe toute l'île (balayage lumineux, ondes, lueur, égaliseur, étincelles…).
struct AnnouncementView: View {
    static let wing: CGFloat = 104
    static let extraHeight: CGFloat = 56

    /// Taille de l'île pour cette annonce (la carte Pomodoro est plus grande).
    static func size(for item: Announcement, notchWidth: CGFloat, notchHeight: CGFloat) -> CGSize {
        if item.pomodoro != nil {
            return CGSize(width: notchWidth + 2 * PomodoroAnnouncementView.wing,
                          height: notchHeight + PomodoroAnnouncementView.extraHeight)
        }
        return CGSize(width: notchWidth + 2 * wing, height: notchHeight + extraHeight)
    }
    let item: Announcement
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    @State private var shown = false
    @State private var progress: CGFloat = 1
    @State private var fill: Double = 0

    private var tint: Color {
        if case .symbol(_, let c) = item.icon, c != .white { return c }
        switch item.kind {
        case .download: return Color(red: 0.35, green: 0.62, blue: 1)
        case .disk: return Color(red: 1, green: 0.72, blue: 0.35)
        case .power: return Color(red: 0.35, green: 0.85, blue: 0.5)
        case .audio: return Color(red: 0.75, green: 0.6, blue: 1)
        case .capsLock: return Color(red: 1, green: 0.85, blue: 0.35)
        case .wifi: return Color(red: 0.4, green: 0.8, blue: 1)
        case .pomodoro: return PomodoroPhase.focus.color
        }
    }

    /// Animation propre au type d'annonce.
    private var motion: AnnouncementMotion {
        let symbol: String? = { if case .symbol(let n, _) = item.icon { return n }; return nil }()
        switch item.kind {
        case .download: return .download
        case .disk:
            if symbol == "checkmark.circle.fill" { return .ejected }
            if symbol != nil { return .failure }
            return .plugIn
        case .capsLock: return .press
        case .wifi: return symbol == "wifi.slash" ? .failure : .wifi
        case .audio: return .audio
        case .pomodoro: return symbol == "checkmark.seal.fill" ? .full : .charge
        case .power:
            if item.chargeLevel != nil && symbol == "bolt.fill" { return .charge }
            if symbol == "battery.25percent" { return .low }
            if symbol == "battery.100percent.bolt" { return .full }
            return .none
        }
    }

    private var contentHeight: CGFloat { Self.extraHeight - 10 }
    /// Centre de l'icône dans l'île (pour les ondes et les étincelles).
    private var iconCenter: CGPoint { CGPoint(x: 26 + 18, y: notchHeight + contentHeight / 2) }

    var body: some View {
        let size = CGSize(width: notchWidth + 2 * Self.wing, height: notchHeight + Self.extraHeight)
        ZStack(alignment: .topLeading) {
            // Fond animé de l'île.
            IslandEffects(motion: motion, tint: tint, size: size, iconCenter: iconCenter, bottomBand: Self.extraHeight,
                          duration: item.duration)
            if let level = item.chargeLevel {
                // Seulement sous l'encoche : à 100 %, la vague s'arrête juste sous la ligne de l'encoche.
                ChargeFill(level: fill, tint: tint)
                    .frame(width: size.width, height: Self.extraHeight + 2)
                    .offset(y: size.height - Self.extraHeight - 2)
                    .onAppear {
                        withAnimation(.easeOut(duration: 1.3).delay(0.2)) { fill = max(0.08, min(1, level)) }
                    }
            }

            VStack(spacing: 0) {
                Spacer().frame(height: notchHeight)
                HStack(spacing: 11) {
                    AnimatedAnnouncementIcon(item: item, tint: tint, motion: motion)
                        .onDrag { item.fileURL.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let sub = item.subtitle, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .offset(x: shown ? 0 : -10)
                    .opacity(shown ? 1 : 0)
                    Spacer(minLength: 6)
                    if let label = item.actionLabel, let action = item.action {
                        Button {
                            action()
                            Announcer.shared.dismiss()
                        } label: {
                            Text(label)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 13).frame(height: 26)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(PressStyle())
                        .scaleEffect(shown ? 1 : 0.6)
                        .opacity(shown ? 1 : 0)
                    } else if motion == .audio {
                        // Écouteurs : un petit égaliseur qui danse à droite.
                        EqualizerBars(tint: tint).frame(width: 28, height: 20).opacity(shown ? 1 : 0)
                    }
                }
                // Marges mesurées depuis le bord noir visible (la forme rentre de ses arrondis du haut).
                .padding(.leading, 26)
                .padding(.trailing, 24)
                .frame(height: contentHeight)
                // Temps restant avant que l'annonce ne s'efface.
                GeometryReader { g in
                    Capsule().fill(tint.opacity(0.6))
                        .frame(width: max(0, g.size.width * progress), height: 2)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(height: 2)
                .padding(.horizontal, 40)
                .padding(.bottom, 6)
            }
            .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.75).delay(0.18)) { shown = true }
            withAnimation(.linear(duration: item.duration)) { progress = 0 }
        }
    }
}

enum AnnouncementMotion { case download, plugIn, ejected, failure, press, wifi, audio, charge, low, full, none }

// MARK: - Icône animée

private struct AnimatedAnnouncementIcon: View {
    let item: Announcement
    let tint: Color
    let motion: AnnouncementMotion
    /// Étapes de l'animation (0 avant l'apparition, puis 1, 2…).
    @State private var step = 0
    @State private var ring: CGFloat = 0
    @State private var bounce = 0
    @State private var shake: CGFloat = 0

    private var symbolName: String? { if case .symbol(let n, _) = item.icon { return n }; return nil }

    var body: some View {
        ZStack {
            switch motion {
            case .download:
                // 1. La flèche descend et un anneau se remplit (téléchargement), 2. le vrai fichier apparaît.
                if step < 2 {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.opacity(0.2))
                    Image(systemName: "arrow.down")
                        .font(.system(size: 16, weight: .bold)).foregroundStyle(tint)
                        .offset(y: step == 1 ? 0 : -14)
                        .symbolEffect(.bounce.down, value: bounce)
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .trim(from: 0, to: ring)
                        .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .transition(.opacity)
                } else {
                    fileIcon.transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            case .plugIn:
                fileIcon
                    .offset(y: step >= 1 ? 0 : 26)
                    .rotationEffect(.degrees(step >= 1 ? 0 : 8))
                    .scaleEffect(step >= 2 ? 1 : (step == 1 ? 1.12 : 0.6))
            case .ejected:
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.opacity(0.2))
                if step < 2 {
                    Image(systemName: "eject.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .offset(y: step == 1 ? -26 : 0).opacity(step == 1 ? 0 : 1)
                }
                CheckShape().trim(from: 0, to: ring)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 12)
            default:
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.opacity(step >= 1 ? 0.2 : 0))
                symbol
            }
        }
        .frame(width: 36, height: 36)
        .modifier(ShakeEffect(progress: shake))
        .scaleEffect(step == 0 ? 0.3 : 1)
        .opacity(step == 0 ? 0 : 1)
        .onAppear(perform: start)
    }

    @ViewBuilder private var fileIcon: some View {
        if case .image(let img) = item.icon {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
        } else {
            symbol
        }
    }

    @ViewBuilder private var symbol: some View {
        let name = symbolName ?? "circle"
        let base = Image(systemName: name).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
        switch motion {
        case .wifi:
            base.symbolEffect(.variableColor.iterative.reversing, isActive: step == 1)
        case .low:
            base.symbolEffect(.pulse, isActive: step >= 1)
        case .press:
            base.scaleEffect(step == 1 ? 0.62 : 1).offset(y: step == 1 ? 2 : 0)
        case .charge, .audio, .full:
            base.symbolEffect(.bounce.up, value: bounce)
        default:
            base
        }
    }

    private func start() {
        let pop = Animation.spring(response: 0.4, dampingFraction: 0.65)
        switch motion {
        case .download:
            withAnimation(pop.delay(0.15)) { step = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { bounce += 1 }
            withAnimation(.easeInOut(duration: 0.75).delay(0.3)) { ring = 1 }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6).delay(1.15)) { step = 2 }
        case .plugIn:
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.15)) { step = 1 }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5).delay(0.6)) { step = 2 }
        case .ejected:
            withAnimation(pop.delay(0.1)) { step = 1 }
            withAnimation(.easeOut(duration: 0.4).delay(0.3)) { step = 1 }
            withAnimation(.easeInOut(duration: 0.45).delay(0.6)) { ring = 1; step = 2 }
        case .failure:
            withAnimation(pop.delay(0.1)) { step = 1 }
            withAnimation(.linear(duration: 0.6).delay(0.35)) { shake = 1 }
        case .press:
            withAnimation(.easeOut(duration: 0.12).delay(0.25)) { step = 1 }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.4).delay(0.42)) { step = 2 }
        case .wifi:
            withAnimation(pop.delay(0.1)) { step = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { step = 2 }
        case .charge, .audio, .full:
            withAnimation(pop.delay(0.1)) { step = 1 }
            for i in 0..<2 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45 + Double(i) * 0.7) { bounce += 1 } }
        case .low, .none:
            withAnimation(pop.delay(0.1)) { step = 1 }
        }
    }
}

// MARK: - Effets sur toute l'île

private struct IslandEffects: View {
    let motion: AnnouncementMotion
    let tint: Color
    let size: CGSize
    let iconCenter: CGPoint
    let bottomBand: CGFloat
    let duration: TimeInterval

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Halo permanent très léger, du côté de l'icône.
            RadialGradient(colors: [tint.opacity(0.24), .clear], center: UnitPoint(x: iconCenter.x / size.width,
                                                                                   y: iconCenter.y / size.height),
                           startRadius: 0, endRadius: 200)
            switch motion {
            case .download, .ejected, .plugIn:
                Sweep(tint: tint, delay: motion == .download ? 1.1 : 0.55)
            case .full:
                Sweep(tint: tint, delay: 0.35)
                Sparkles(tint: tint, origin: iconCenter)
            case .charge:
                Sweep(tint: tint, delay: 1.2)
            case .wifi:
                Waves(tint: tint, origin: iconCenter, count: 3, cycles: 2)
            case .audio:
                Waves(tint: tint, origin: iconCenter, count: 3, cycles: 3)
            case .press:
                BottomGlow(tint: tint, cycles: 1, peak: 0.55, delay: 0.25)
            case .low:
                BottomGlow(tint: tint, cycles: 4, peak: 0.6, delay: 0.2)
            case .failure:
                BottomGlow(tint: tint, cycles: 2, peak: 0.45, delay: 0.3)
            case .none:
                EmptyView()
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Reflet lumineux qui balaie l'île de gauche à droite, une fois.
private struct Sweep: View {
    let tint: Color
    let delay: Double
    @State private var x: CGFloat = -0.5

    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, tint.opacity(0.28), Color.white.opacity(0.22), tint.opacity(0.28), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.35, height: g.size.height * 2)
                .rotationEffect(.degrees(18))
                .offset(x: g.size.width * x, y: -g.size.height * 0.5)
                .blendMode(.plusLighter)
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.0).delay(delay)) { x = 1.3 } }
    }
}

/// Ondes qui partent de l'icône et traversent l'île (Wi-Fi, écouteurs).
private struct Waves: View {
    let tint: Color
    let origin: CGPoint
    let count: Int
    let cycles: Int
    @State private var go = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<count, id: \.self) { i in
                Circle()
                    .stroke(tint.opacity(0.55), lineWidth: 1.5)
                    .frame(width: 40, height: 40)
                    .scaleEffect(go ? 7 : 0.9)
                    .opacity(go ? 0 : 0.9)
                    .position(origin)
                    .animation(.easeOut(duration: 1.5).repeatCount(cycles, autoreverses: false).delay(0.2 + Double(i) * 0.38),
                               value: go)
            }
        }
        .onAppear { go = true }
    }
}

/// Lueur qui monte du bas de l'île (Verr. Maj, batterie faible, erreur).
private struct BottomGlow: View {
    let tint: Color
    let cycles: Int
    let peak: Double
    let delay: Double
    @State private var on = false

    var body: some View {
        LinearGradient(colors: [.clear, tint.opacity(peak)], startPoint: .center, endPoint: .bottom)
            .opacity(on ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45).repeatCount(cycles * 2, autoreverses: true).delay(delay)) { on = true }
                // Retombe à la fin (un nombre pair d'allers-retours laisse la lueur allumée).
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.45 * Double(cycles * 2) + 0.05) {
                    withAnimation(.easeOut(duration: 0.4)) { on = false }
                }
            }
    }
}

/// Étincelles qui jaillissent de l'icône dans toute l'île.
private struct Sparkles: View {
    let tint: Color
    let origin: CGPoint
    @State private var go = false
    private static func part(_ i: Int) -> (angle: Double, dist: CGFloat, size: CGFloat, white: Bool) {
        let angle: Double = Double(i) / 18.0 * 2.0 * Double.pi + Double(i % 3) * 0.2
        let dist: CGFloat = CGFloat(40 + (i * 37) % 90)
        let size: CGFloat = CGFloat(2.5 + Double(i % 3))
        return (angle, dist, size, i % 3 == 0)
    }
    private let parts = (0..<18).map { Sparkles.part($0) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                Image(systemName: "sparkle")
                    .font(.system(size: p.size * 2.4, weight: .bold))
                    .foregroundStyle(p.white ? Color.white : tint)
                    .position(x: origin.x + CGFloat(cos(p.angle)) * (go ? p.dist * 1.6 : 4),
                              y: origin.y + CGFloat(sin(p.angle)) * (go ? p.dist * 0.55 : 4))
                    .opacity(go ? 0 : 1)
                    .scaleEffect(go ? 0.4 : 1)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 1.1).delay(0.3)) { go = true } }
    }
}

/// Petit égaliseur qui danse (écouteurs connectés).
private struct EqualizerBars: View {
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    let v = 0.5 + 0.5 * sin(t * (5 + Double(i) * 1.3) + Double(i) * 1.1)
                    Capsule().fill(tint).frame(width: 3, height: 5 + 15 * v)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

/// Secousse horizontale : quatre allers-retours qui s'amortissent.
private struct ShakeEffect: GeometryEffect {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let x = sin(progress * .pi * 8) * 5 * (1 - progress)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

/// Coche dessinée (pour qu'elle puisse se tracer).
private struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// Remplissage de mise en charge : dégradé vert jusqu'au niveau, surface en vague qui ondule doucement.
private struct ChargeFill: View {
    let level: Double
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 40)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                Wave(level: level, phase: t * 2.2, amplitude: 3.5)
                    .fill(LinearGradient(colors: [tint.opacity(0.10), tint.opacity(0.30)], startPoint: .top, endPoint: .bottom))
                Wave(level: level, phase: t * 1.6 + 1.7, amplitude: 2.5)
                    .fill(tint.opacity(0.10))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct Wave: Shape {
    var level: Double
    let phase: Double
    let amplitude: CGFloat

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let top = rect.maxY - rect.height * CGFloat(level)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: top))
        let steps = 48
        for i in 0...steps {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(steps)
            let y = top + amplitude * CGFloat(sin(Double(i) / Double(steps) * .pi * 3 + phase))
            p.addLine(to: CGPoint(x: x, y: y))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
