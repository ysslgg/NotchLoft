import AppKit
import CoreAudio
import IOKit.ps
import Network
import SwiftUI
import UniformTypeIdentifiers

// Annonces : l'encoche fermée s'élargit quelques secondes pour signaler un événement du Mac
// (téléchargement terminé, disque branché, chargeur, sortie audio, Verr. Maj, Wi-Fi, Pomodoro), puis s'efface.
// Ici la file et les sources ; le dessin est dans AnnouncementViews.swift.

enum AnnouncementKind: String, CaseIterable, Identifiable {
    case download, disk, power, audio, capsLock, wifi, pomodoro, quota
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
        case .quota: tr("AI quotas")
        }
    }

    /// Une annonce nouvelle ne s'invite pas : celle des quotas est à activer.
    var isOnByDefault: Bool { self != .quota }
    var settingKey: String { "announce." + rawValue }
}

struct Announcement: Identifiable, Equatable {
    enum Icon { case symbol(String), image(NSImage) }
    /// Une seule couleur par annonce, portée par son symbole.
    enum Tone { case neutral, good, warning, alert }

    /// Garde sa valeur quand une annonce en remplace une autre du même sujet : la carte reste en place, son contenu change.
    fileprivate(set) var id = UUID()
    let kind: AnnouncementKind
    /// Ce dont parle l'annonce (volume, fichier). Une nouvelle annonce ne remplace que celle du même sujet.
    var subject = ""
    var icon: Icon
    var tone = Tone.neutral
    var title: String
    var subtitle: String?
    /// Bouton à droite (« Voir », « Éjecter »…).
    var actionLabel: String?
    var action: (@MainActor () -> Void)?
    /// L'action donne elle-même la suite dans la carte (éjection en cours, puis son résultat).
    var staysAfterAction = false
    var duration: TimeInterval = 3.5
    /// Affichée même en plein écran, et avant les annonces ordinaires en attente (batterie faible, fin de session).
    var urgent = false
    /// Réponse directe à un geste (Verr. Maj, éjection) : elle n'attend pas la fin de la saisie.
    var answersUser = false
    /// Au-delà, une annonce qui n'a pas pu s'afficher n'apprend plus rien.
    var maxWait: TimeInterval = .infinity
    /// Vérifié juste avant l'affichage : fichier toujours là, disque toujours branché…
    var isValid: @MainActor () -> Bool = { true }
    /// Fichier : on peut glisser l'icône hors de l'encoche.
    var fileURL: URL?
    /// Niveau de batterie (0…1), dessiné autour du symbole.
    var level: Double?
    /// Temps qu'elle reste au moins, une fois la souris partie.
    var lingerAfterHover: TimeInterval = 1.2
    /// Fin d'une session Pomodoro : grande carte avec ses boutons (PomodoroAnnouncementView).
    var pomodoro: PomodoroCardInfo?

    /// Attend la fin du plein écran au lieu d'être abandonnée : une alerte de quota ne vient qu'une fois.
    var waitsForFullscreen: Bool { kind == .quota }

    var isProblem: Bool { tone == .warning || tone == .alert }
    /// Lu par VoiceOver à l'apparition.
    var spoken: String { [title, subtitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }

    static func == (a: Announcement, b: Announcement) -> Bool { a.id == b.id && a.title == b.title && a.subtitle == b.subtitle }

    func isAbout(_ other: Announcement) -> Bool { kind == other.kind && subject == other.subject }
}

/// File des annonces : une seule visible à la fois, jamais pendant que l'utilisateur écrit, glisse ou utilise l'encoche.
@MainActor
final class Announcer: ObservableObject {
    static let shared = Announcer()
    @Published private(set) var current: Announcement?

    /// La souris est sur l'annonce : elle reste affichée, puis encore un instant après son départ, sans jamais perdre le
    /// temps de lecture qui lui restait.
    var hovering = false { didSet { if oldValue, !hovering { release() } } }
    /// Même règle quand VoiceOver lit l'annonce.
    var focused = false { didSet { if oldValue, !focused { release() } } }

    /// Faux tant que l'encoche est ouverte ou utilisée : les annonces attendent.
    var canShow: () -> Bool = { true }
    var userIsBusy: () -> Bool = { UserActivity.isBusy }
    var pointerIsDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    var isFullscreen: () -> Bool = { FullscreenCheck.frontAppIsFullscreen() }
    var isEnabled: (AnnouncementKind) -> Bool = { Settings.shared.announcements && Settings.shared.announces($0) }
    /// Temps laissé à la carte pour s'effacer avant la suivante.
    var gap: TimeInterval = 0.35
    var retryDelay: TimeInterval = 0.4
    /// Plus espacé : chercher une fenêtre en plein écran coûte davantage.
    var fullscreenDelay: TimeInterval = 5

    private var queue: [(item: Announcement, since: Date)] = []
    private var deadline = Date.distantPast
    private var endTask: Task<Void, Never>?
    private var nextTask: Task<Void, Never>?

    func post(_ a: Announcement) {
        guard isEnabled(a.kind), a.urgent || a.waitsForFullscreen || !isFullscreen() else { return }
        queue.removeAll { $0.item.isAbout(a) }
        if let c = current, c.isAbout(a) {
            var a = a
            a.id = c.id
            read(a)
            return
        }
        enqueue(a)
        showNext()
    }

    func dismiss() {
        endTask?.cancel()
        current = nil
        focused = false
        retry(after: gap)
    }

    /// Complète une annonce déjà affichée ou en attente (niveau des écouteurs, connu après coup). Déjà partie, elle ne revient pas.
    func update(_ a: Announcement) {
        if let c = current, c.isAbout(a) { post(a) }
        else if let i = queue.firstIndex(where: { $0.item.isAbout(a) }) { queue[i].item = a }
    }

    /// Retire les annonces d'un type, ou d'un seul sujet, affichées ou en attente (session lancée, disque débranché…).
    func withdraw(kind: AnnouncementKind, subject: String? = nil) {
        func gone(_ a: Announcement) -> Bool { a.kind == kind && (subject == nil || a.subject == subject) }
        queue.removeAll { gone($0.item) }
        if let current, gone(current) { dismiss() }
    }

    /// Retire toutes les annonces dont le sujet commence ainsi (un fournisseur et ses périodes).
    func withdraw(kind: AnnouncementKind, subjectPrefix: String) {
        for s in Set((queue.map(\.item) + [current].compactMap { $0 }).filter { $0.kind == kind && $0.subject.hasPrefix(subjectPrefix) }.map(\.subject)) {
            withdraw(kind: kind, subject: s)
        }
    }

    /// L'encoche s'ouvre : l'annonce en cours s'efface, et reviendra en premier si elle est encore vraie.
    func suspend() {
        if let current { queue.insert((current, Date()), at: 0) }
        endTask?.cancel()
        current = nil
        focused = false   // la carte a disparu, VoiceOver ne la lit plus
    }

    func resume() { showNext() }

    private func enqueue(_ a: Announcement) {
        let i = a.urgent ? queue.firstIndex { !$0.item.urgent } : nil
        queue.insert((a, Date()), at: i ?? queue.endIndex)
    }

    private func showNext() {
        guard current == nil else { return }
        queue.removeAll { !$0.item.isValid() || !isEnabled($0.item.kind) || -$0.since.timeIntervalSinceNow > $0.item.maxWait }
        guard !queue.isEmpty else { return }
        let busy = userIsBusy()
        guard canShow(), let i = queue.firstIndex(where: { $0.item.answersUser || !busy }) else { return retry(after: retryDelay) }
        let (a, since) = queue.remove(at: i)
        guard a.urgent || !isFullscreen() else {
            guard a.waitsForFullscreen else { return showNext() }
            queue.insert((a, since), at: i)
            return retry(after: fullscreenDelay)
        }
        read(a)
        AccessibilityNotification.Announcement(a.spoken).post()
    }

    private func retry(after t: TimeInterval) {
        nextTask?.cancel()
        nextTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(t))
            if !Task.isCancelled { self?.showNext() }
        }
    }

    private func read(_ a: Announcement) {
        current = a
        deadline = Date().addingTimeInterval(a.duration)
        scheduleEnd()
    }

    private func release() {
        guard let current else { return }
        deadline = max(deadline, Date().addingTimeInterval(current.lingerAfterHover))
        scheduleEnd()
    }

    private func scheduleEnd() {
        endTask?.cancel()
        endTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                let left = self.deadline.timeIntervalSinceNow
                if left > 0 {
                    try? await Task.sleep(for: .seconds(left))
                } else if self.hovering || self.focused {
                    return   // `release` reprendra
                } else if self.pointerIsDown() {
                    try? await Task.sleep(for: .seconds(0.2))   // un fichier est peut-être en train d'être glissé hors de la carte
                } else {
                    return self.dismiss()
                }
            }
        }
    }
}

/// L'utilisateur écrit, sélectionne ou glisse quelque chose, dans n'importe quelle app.
enum UserActivity {
    /// Pause dans la frappe à partir de laquelle une annonce peut apparaître.
    static let typingPause: TimeInterval = 1

    @MainActor static var isBusy: Bool {
        NSEvent.pressedMouseButtons != 0
            || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < typingPause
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
        // Aide aux tests et aux captures : NOTCHLOFT_ANNOUNCE_DEMO=power (ou audio, wifi…) affiche un exemple ;
        // plusieurs noms séparés par des virgules arrivent en même temps, « + » entre deux noms les espace d'une seconde.
        if let demo = TestSwitch.value("ANNOUNCE_DEMO") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                for step in demo.split(separator: "+") {
                    for name in step.split(separator: ",") { Self.example(String(name)).map(announcer.post) }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    /// Mêmes textes que les vraies annonces, avec des données inventées et sans effet sur le Mac.
    static func example(_ name: String) -> Announcement? {
        func battery(_ percent: Int, plugged: Bool, minutes: Int? = 80) -> BatteryInfo {
            BatteryInfo(hasBattery: true, percent: percent, isPluggedIn: plugged, minutes: minutes)
        }
        let volume = URL(fileURLWithPath: "/Volumes/Exemple")
        var a: Announcement
        switch name {
        case "download": a = .download(URL(fileURLWithPath: "/tmp/Rapport trimestriel.pdf"), size: 2_400_000)
        case "download2": a = .download(URL(fileURLWithPath: "/tmp/Photos de vacances en montagne, été 2026.zip"), size: 184_000_000)
        case "disk": a = .disk(volume, name: "SSD Photos", free: 28_400_000_000)
        case "ejecting": a = .ejecting(volume, name: "SSD Photos")
        case "eject": a = .ejected(volume, name: "SSD Photos")
        case "ejectfail": a = .ejectFailed(volume, name: "SSD Photos", inUse: true)
        case "power": a = .plug(battery(54, plugged: true))
        case "unplug": a = .plug(battery(76, plugged: false, minutes: 395))
        case "low": a = .lowBattery(battery(10, plugged: false), level: 10)
        case "full": a = .charged(battery(100, plugged: true), target: 100)
        case "audio": a = .audio("AirPods Pro", symbol: "airpodspro", bluetooth: true)
            a.subtitle = [tr("L %@", "80 %"), tr("R %@", "75 %"), tr("Case %@", "40 %")].joined(separator: " · ")
        case "speaker": a = .audio("Haut-parleurs", symbol: "hifispeaker.fill", bluetooth: false)
        case "caps": a = .capsLock(true)
        case "capsoff": a = .capsLock(false)
        case "wifi": a = .network(online: true, wifi: true)
        case "offline": a = .network(online: false, wifi: false)
        case "quota", "quotaend":
            let used = name == "quota" ? 82.0 : 100
            guard let w = AgentQuotaWindow(id: "session", duration: nil, percentUsed: used, resetsAt: Date() + 85 * 60, period: .session, scope: .shared) else { return nil }
            a = .quota(AgentQuotaAlert(provider: .claudeCode, window: w, level: name == "quota" ? 20 : 0))
        default: return nil
        }
        a.duration = 8
        a.isValid = { true }
        if a.action != nil { a.action = {} }
        return a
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
            let url = entry.url
            guard !Self.partialExtensions.contains(url.pathExtension.lowercased()) else { continue }
            // Seulement un fichier qui vient d'arriver (pas un renommage d'ancien fichier).
            guard -entry.added.timeIntervalSinceNow < 30 else { continue }
            announcer.post(.download(url, size: entry.size))
        }
    }

    // MARK: Disques

    private func watchDisks() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { AnnouncementSources.shared.mounted(url) }
        }
        // Débranché ou éjecté ailleurs : « Éjecter » n'a plus de sens. Notre propre éjection annonce son résultat.
        nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated {
                guard !AnnouncementSources.shared.ejecting.contains(url.path) else { return }
                Announcer.shared.withdraw(kind: .disk, subject: url.path)
            }
        }
    }

    private func mounted(_ url: URL) {
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
                                         .volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeIsBrowsableKey]
        guard let v = try? url.resourceValues(forKeys: keys), v.volumeIsBrowsable == true,
              v.volumeIsInternal != true || v.volumeIsEjectable == true || v.volumeIsRemovable == true else { return }
        let name = v.volumeLocalizedName ?? url.lastPathComponent
        announcer.post(.disk(url, name: name, free: v.volumeAvailableCapacity))
    }

    private var ejecting = Set<String>()

    func eject(_ url: URL, name: String) {
        guard ejecting.insert(url.path).inserted else { return }
        announcer.post(.ejecting(url, name: name))
        Task {
            let failure = await Self.unmount(url)
            ejecting.remove(url.path)
            announcer.post(failure.map { .ejectFailed(url, name: name, inUse: $0.isBusy) } ?? .ejected(url, name: name))
        }
    }

    struct EjectFailure: Error { let isBusy: Bool }

    /// Hors du fil principal : macOS attend que le disque ait fini d'écrire. nil : réussi.
    nonisolated static func unmount(_ url: URL) async -> EjectFailure? {
        await Task.detached(priority: .userInitiated) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                return nil
            } catch {
                return EjectFailure(isBusy: (error as NSError).code == fBsyErr)
            }
        }.value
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
        if b.isPluggedIn != old.isPluggedIn {
            announcer.post(.plug(b))
            return
        }
        // Batterie faible : à 20 % puis 10 %, en descendant, sur batterie.
        if !b.isPluggedIn, let level = [10, 20].first(where: { b.percent <= $0 && old.percent > $0 }) {
            announcer.post(.lowBattery(b, level: level))
            return
        }
        // Charge atteinte (niveau choisi), sur secteur.
        let target = Settings.shared.fullChargeLevel
        if b.isPluggedIn, b.percent >= target, old.percent < target {
            announcer.post(.charged(b, target: target))
        }
    }

    fileprivate var pluggedIn: Bool? { lastBattery?.isPluggedIn }

    // MARK: Sortie audio

    fileprivate private(set) var lastOutput: AudioDeviceID = 0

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
        var a = Announcement.audio(name, symbol: symbol, bluetooth: bluetooth)
        a.isValid = { AnnouncementSources.shared.lastOutput == id }
        announcer.post(a)
        // Batterie des écouteurs Bluetooth, quand macOS la connaît (lecture un peu lente : en arrière-plan).
        guard bluetooth else { return }
        Task { [a] in
            let battery = await withCheckedContinuation { c in
                DispatchQueue.global(qos: .utility).async { c.resume(returning: Self.bluetoothBattery(named: name)) }
            }
            guard let battery, AnnouncementSources.shared.lastOutput == id else { return }
            var b = a
            b.subtitle = battery
            Announcer.shared.update(b)
        }
    }

    /// « G 80 % · D 75 % · Boîtier 40 % », lu dans le rapport Bluetooth du système.
    private nonisolated static func bluetoothBattery(named name: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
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
        announcer.post(.capsLock(on))
    }

    // MARK: Wi-Fi

    private let pathMonitor = NWPathMonitor()
    private var news = NetworkNews()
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
        guard news.changed(to: online) else { return }
        // Attente : une coupure d'une seconde (changement de borne) n'est pas annoncée.
        netWork?.cancel()
        let w = DispatchWorkItem {
            MainActor.assumeIsolated {
                let s = AnnouncementSources.shared
                guard s.news.confirm(online) else { return }
                var a = Announcement.network(online: online, wifi: wifi)
                a.isValid = { s.news.online == online }
                s.announcer.post(a)
            }
        }
        netWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }
}

/// Ce que l'utilisateur sait de sa connexion. Une coupure trop brève pour être annoncée n'a pas de « retour » à annoncer.
struct NetworkNews {
    private(set) var online: Bool?
    private var told: Bool?

    /// Vrai si l'état vient de changer : à confirmer un peu plus tard.
    mutating func changed(to new: Bool) -> Bool {
        defer { online = new }
        if online == nil { told = new }
        return online != nil && online != new
    }

    /// Vrai si l'état a tenu et que l'utilisateur ne le connaît pas encore.
    mutating func confirm(_ state: Bool) -> Bool {
        guard online == state, told != state else { return false }
        told = state
        return true
    }
}

// MARK: - Textes

/// Chaque annonce répond à « Que vient-il de se passer ? » : le sujet d'abord, la précision dessous, puis l'action.
@MainActor
extension Announcement {
    static func download(_ url: URL, size: Int?) -> Announcement {
        let exists = FileManager.default.fileExists(atPath: url.path)
        let icon = exists ? NSWorkspace.shared.icon(forFile: url.path)
            : NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? .data)
        return Announcement(kind: .download, subject: url.path, icon: .image(icon), title: url.lastPathComponent,
                            subtitle: [tr("Downloaded"), size.map { ClipFormat.bytes($0) }].compactMap { $0 }.joined(separator: " · "),
                            actionLabel: tr("View"), action: { NSWorkspace.shared.activateFileViewerSelecting([url]) },
                            duration: 5, isValid: { FileManager.default.fileExists(atPath: url.path) }, fileURL: url)
    }

    static func disk(_ url: URL, name: String, free: Int?) -> Announcement {
        Announcement(kind: .disk, subject: url.path, icon: .symbol("externaldrive"), title: name,
                     subtitle: [tr("Connected"), free.map { tr("%@ free", ClipFormat.bytes($0)) }].compactMap { $0 }.joined(separator: " · "),
                     actionLabel: tr("Eject"), action: { AnnouncementSources.shared.eject(url, name: name) },
                     staysAfterAction: true, duration: 6, isValid: { FileManager.default.fileExists(atPath: url.path) })
    }

    static func ejecting(_ url: URL, name: String) -> Announcement {
        Announcement(kind: .disk, subject: url.path, icon: .symbol("externaldrive"), title: name, subtitle: tr("Ejecting…"),
                     duration: 30, answersUser: true)
    }

    static func ejected(_ url: URL, name: String) -> Announcement {
        Announcement(kind: .disk, subject: url.path, icon: .symbol("checkmark.circle.fill"), tone: .good, title: tr("Disk ejected"),
                     subtitle: tr("You can unplug %@", name), duration: 3.5, answersUser: true)
    }

    static func ejectFailed(_ url: URL, name: String, inUse: Bool) -> Announcement {
        Announcement(kind: .disk, subject: url.path, icon: .symbol("exclamationmark.triangle.fill"), tone: .warning,
                     title: tr("%@ not ejected", name), subtitle: inUse ? tr("A file is still open") : tr("macOS refused to eject it"),
                     duration: 3.5, answersUser: true)
    }

    /// Chargeur branché ou débranché.
    static func plug(_ b: BatteryInfo) -> Announcement {
        let time = b.minutes.map(minutesText)
        let plugged = b.isPluggedIn
        return Announcement(kind: .power, icon: .symbol(plugged ? "bolt.fill" : "bolt.slash.fill"), tone: plugged ? .good : .neutral,
                            title: plugged ? tr("Charging · %d%%", b.percent) : tr("On battery · %d%%", b.percent),
                            subtitle: time.map { plugged ? tr("%@ until full", $0) : tr("%@ left", $0) },
                            duration: plugged ? 4.5 : 3.5, maxWait: 60, isValid: { AnnouncementSources.shared.pluggedIn == plugged },
                            level: Double(b.percent) / 100)
    }

    static func lowBattery(_ b: BatteryInfo, level: Int) -> Announcement {
        Announcement(kind: .power, icon: .symbol("bolt.fill"), tone: .alert, title: tr("Low battery · %d%%", b.percent),
                     subtitle: level == 10 ? tr("Plug in your Mac soon") : b.minutes.map { tr("%@ left", minutesText($0)) },
                     duration: 5, urgent: true, isValid: { AnnouncementSources.shared.pluggedIn == false },
                     level: Double(b.percent) / 100)
    }

    static func charged(_ b: BatteryInfo, target: Int) -> Announcement {
        Announcement(kind: .power, icon: .symbol("bolt.fill"), tone: .good,
                     title: target >= 100 ? tr("Fully charged") : tr("Charged to %d%%", b.percent),
                     subtitle: tr("You can unplug your Mac"), duration: 4.5,
                     isValid: { AnnouncementSources.shared.pluggedIn == true }, level: Double(b.percent) / 100)
    }

    static func audio(_ name: String, symbol: String, bluetooth: Bool) -> Announcement {
        Announcement(kind: .audio, icon: .symbol(symbol), title: name, subtitle: bluetooth ? tr("Connected") : tr("Sound output"),
                     duration: 4, maxWait: 60)
    }

    static func capsLock(_ on: Bool) -> Announcement {
        Announcement(kind: .capsLock, icon: .symbol(on ? "capslock.fill" : "capslock"), title: on ? tr("Caps Lock on") : tr("Caps Lock off"),
                     duration: 1.6, answersUser: true, maxWait: 1.5)
    }

    static func network(online: Bool, wifi: Bool) -> Announcement {
        Announcement(kind: .wifi, icon: .symbol(online ? "wifi" : "wifi.slash"), tone: online ? .neutral : .warning,
                     title: online ? tr("Connection restored") : tr("Connection lost"),
                     subtitle: online ? (wifi ? tr("Wi-Fi") : tr("Internet available")) : tr("No Internet access"), duration: 3, maxWait: 60)
    }
}

/// « 45 min », « 1 h 15 ».
func minutesText(_ m: Int) -> String { m >= 60 ? tr("%d h %02d", m / 60, m % 60) : tr("%d min", m) }
