import Combine
import Foundation
import Testing
@testable import NotchLoft

@MainActor
@Suite("Annonces : une seule à la fois, sans déranger")
struct AnnouncerTests {
    /// État du Mac simulé : aucun test ne dépend de la vraie souris, du clavier ni des réglages.
    final class World { var open = false, busy = false, down = false, fullscreen = false, off = Set<AnnouncementKind>(), valid = true }
    let world = World()
    let announcer = Announcer()

    init() {
        let w = world
        announcer.canShow = { !w.open }
        announcer.userIsBusy = { w.busy }
        announcer.pointerIsDown = { w.down }
        announcer.isFullscreen = { w.fullscreen }
        announcer.isEnabled = { !w.off.contains($0) }
        announcer.gap = 0.01
        announcer.retryDelay = 0.02
        announcer.fullscreenDelay = 0.02
    }

    private func item(_ kind: AnnouncementKind, _ title: String, subject: String = "", duration: TimeInterval = 30, urgent: Bool = false,
                      answers: Bool = false, maxWait: TimeInterval = .infinity, linger: TimeInterval = 0.1) -> Announcement {
        let w = world
        return Announcement(kind: kind, subject: subject, icon: .symbol("circle"), title: title, duration: duration, urgent: urgent,
                            answersUser: answers, maxWait: maxWait, isValid: { w.valid }, lingerAfterHover: linger)
    }

    /// Attend une condition, sans dépendre d'une durée exacte.
    private func until(_ limit: TimeInterval = 3, _ ok: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(limit)
        while !ok() { if Date() > end { return false }; try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }
    private func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    @Test("Alerte de quota en plein écran : elle attend la sortie, sans retenir une annonce urgente")
    func quotaWaitsForFullscreen() async {
        world.fullscreen = true
        announcer.post(item(.quota, "Claude · 18 %"))
        await pause(80)
        #expect(announcer.current == nil)
        announcer.post(item(.power, "Batterie faible", urgent: true))
        #expect(await until { announcer.current?.kind == .power })
        announcer.dismiss()
        await pause(80)
        #expect(announcer.current == nil)
        world.fullscreen = false
        #expect(await until { announcer.current?.kind == .quota })
    }

    @Test("Trois téléchargements en rafale : chacun son tour, dans l'ordre")
    func burst() async {
        for n in ["a", "b", "c"] { announcer.post(item(.download, n, subject: n)) }
        for n in ["a", "b", "c"] {
            #expect(await until { announcer.current?.title == n })
            announcer.dismiss()
            #expect(announcer.current == nil)
        }
        await pause(60)
        #expect(announcer.current == nil)
    }

    @Test("Encoche ouverte pendant que VoiceOver lit une annonce : de retour, elle s'efface toujours toute seule")
    func suspendedWhileFocused() async {
        announcer.post(item(.download, "a", duration: 0.05))
        announcer.focused = true
        announcer.suspend()
        announcer.resume()
        #expect(announcer.current?.title == "a")
        #expect(await until { announcer.current == nil })
    }

    @Test("Coupure trop brève pour être annoncée : pas de « connexion rétablie » non plus")
    func briefNetworkLoss() {
        var n = NetworkNews()
        func change(_ on: Bool) -> Bool { n.changed(to: on) }
        func confirm(_ on: Bool) -> Bool { n.confirm(on) }
        #expect(!change(true))
        // Une seconde de coupure : seul le dernier état est confirmé.
        #expect(change(false))
        #expect(change(true))
        #expect(!confirm(true))
        // Vraie coupure, puis vrai retour : chacun est annoncé une fois.
        #expect(change(false))
        #expect(confirm(false))
        #expect(!confirm(false))
        #expect(change(true))
        #expect(confirm(true))
    }

    @Test("Un nouveau fichier ne change pas la cible du bouton déjà affiché")
    func stableTarget() {
        announcer.post(item(.download, "a", subject: "a"))
        let id = announcer.current?.id
        announcer.post(item(.download, "b", subject: "b"))
        #expect(announcer.current?.title == "a" && announcer.current?.id == id)
    }

    @Test("Même sujet : le contenu change sur place, la carte reste la même")
    func replaceInPlace() {
        announcer.post(item(.capsLock, "activé"))
        let id = announcer.current?.id
        announcer.post(item(.capsLock, "désactivé"))
        #expect(announcer.current?.title == "désactivé" && announcer.current?.id == id)
    }

    @Test("Le résultat d'une éjection ne supprime pas l'annonce d'un autre disque")
    func otherDiskKept() async {
        announcer.post(item(.disk, "A", subject: "/A"))
        announcer.post(item(.disk, "B", subject: "/B"))
        announcer.post(item(.disk, "A éjecté", subject: "/A"))
        #expect(announcer.current?.title == "A éjecté")
        announcer.dismiss()
        #expect(await until { announcer.current?.title == "B" })
    }

    @Test("Pendant une saisie ou un glissement, rien n'apparaît ; ensuite, si")
    func waitsForUser() async {
        world.busy = true
        announcer.post(item(.download, "a", subject: "a"))
        announcer.post(item(.pomodoro, "fin", urgent: true))
        await pause(80)
        #expect(announcer.current == nil)
        world.busy = false
        #expect(await until { announcer.current?.title == "fin" })
    }

    @Test("Verr. Maj répond à la frappe : il n'attend pas")
    func capsWhileTyping() {
        world.busy = true
        announcer.post(item(.download, "a", subject: "a"))
        announcer.post(item(.capsLock, "activé", answers: true))
        #expect(announcer.current?.title == "activé")
    }

    @Test("Encoche ouverte : l'annonce s'efface, puis revient à la fermeture")
    func notchOpens() async {
        announcer.post(item(.download, "a", subject: "a"))
        world.open = true
        announcer.suspend()
        #expect(announcer.current == nil)
        await pause(60)
        #expect(announcer.current == nil)
        world.open = false
        announcer.resume()
        #expect(announcer.current?.title == "a")
    }

    @Test("Une annonce périmée, trop ancienne ou désactivée entre-temps ne revient pas", arguments: ["périmée", "ancienne", "désactivée", "retirée"])
    func stale(_ why: String) async {
        world.busy = true
        announcer.post(item(.wifi, "perdue", maxWait: why == "ancienne" ? 0.03 : 60))
        await pause(50)
        switch why {
        case "périmée": world.valid = false
        case "désactivée": world.off = [.wifi]
        case "retirée": announcer.withdraw(kind: .wifi)
        default: break
        }
        world.busy = false
        await pause(80)
        #expect(announcer.current == nil)
    }

    @Test("Batterie faible : devant les annonces ordinaires, sans couper celle qu'on lit")
    func lowBatteryFirst() async {
        announcer.post(item(.download, "a", subject: "a"))
        announcer.post(item(.download, "b", subject: "b"))
        announcer.post(item(.power, "faible", urgent: true))
        #expect(announcer.current?.title == "a")
        announcer.dismiss()
        #expect(await until { announcer.current?.title == "faible" })
    }

    @Test("Plein écran : seules la batterie faible et le Pomodoro passent")
    func fullscreen() {
        world.fullscreen = true
        announcer.post(item(.download, "a", subject: "a"))
        #expect(announcer.current == nil)
        announcer.post(item(.pomodoro, "fin", urgent: true))
        #expect(announcer.current?.title == "fin")
    }

    /// Note l'heure exacte où la carte disparaît. Regarder « après 40 ms » ne prouve rien : quand un autre test occupe déjà le
    /// fil principal, la carte et la pause reprennent ensemble, en retard, et la carte, partie à l'heure, semble partie trop tôt.
    private func watchEnd() -> (gone: () -> Date?, stop: AnyCancellable) {
        final class Box { var date: Date? }
        let box = Box()
        let c = announcer.$current.dropFirst().sink { if $0 == nil { box.date = Date() } }
        return ({ box.date }, c)
    }
    /// Un autre travail attend déjà le fil principal, comme pendant la suite complète : sans précaution, le test échoue à coup sûr.
    private func busyMain() { DispatchQueue.main.async { Thread.sleep(forTimeInterval: 0.15) } }

    @Test("Survol : la carte reste ; un simple passage ne raccourcit pas sa lecture")
    func hover() async throws {
        announcer.post(item(.audio, "a", duration: 0.15))
        announcer.hovering = true
        await pause(250)
        #expect(announcer.current != nil)
        var end = watchEnd()
        let left = Date()
        announcer.hovering = false
        #expect(await until { announcer.current == nil })
        #expect(try #require(end.gone()).timeIntervalSince(left) >= 0.1, "elle reste tout le délai prévu après le départ de la souris")

        end = watchEnd()
        let posted = Date()
        busyMain()
        announcer.post(item(.pomodoro, "longue", duration: 0.6, linger: 0.02))
        #expect(announcer.current?.title == "longue")
        announcer.hovering = true
        announcer.hovering = false
        #expect(await until { announcer.current == nil })
        #expect(try #require(end.gone()).timeIntervalSince(posted) >= 0.6, "toute la lecture prévue, malgré le passage de la souris")
    }

    @Test("Un fichier glissé hors de la carte : elle ne disparaît pas sous le geste")
    func draggingOut() async {
        world.down = true
        announcer.post(item(.download, "a", subject: "a", duration: 0.05))
        world.busy = false
        await pause(300)
        #expect(announcer.current != nil)
        world.down = false
        #expect(await until { announcer.current == nil })
    }

    @Test("Complément tardif : il met à jour la carte, sans la faire revenir")
    func lateUpdate() async {
        var a = item(.audio, "Casque")
        announcer.post(a)
        a.subtitle = "80 %"
        announcer.update(a)
        #expect(announcer.current?.subtitle == "80 %")
        announcer.dismiss()
        announcer.update(a)
        await pause(50)
        #expect(announcer.current == nil)
    }

    @Test("Les sept catégories gardent leur temps de lecture")
    func readingTimes() throws {
        let u = URL(fileURLWithPath: "/tmp/x"), b = BatteryInfo(hasBattery: true, percent: 54, isPluggedIn: true)
        #expect(Announcement.download(u, size: 1).duration == 5)
        #expect(Announcement.disk(u, name: "x", free: 1).duration == 6)
        #expect(Announcement.ejected(u, name: "x").duration == 3.5)
        #expect(Announcement.ejectFailed(u, name: "x", inUse: true).duration == 3.5)
        #expect(Announcement.plug(b).duration == 4.5)
        #expect(Announcement.plug(BatteryInfo(hasBattery: true, percent: 54)).duration == 3.5)
        #expect(Announcement.lowBattery(b, level: 10).duration == 5 && Announcement.lowBattery(b, level: 10).urgent)
        #expect(Announcement.charged(b, target: 80).duration == 4.5)
        #expect(Announcement.audio("x", symbol: "tv", bluetooth: false).duration == 4)
        #expect(Announcement.capsLock(true).duration == 1.6)
        #expect(Announcement.network(online: false, wifi: false).duration == 3)
        #expect(PomodoroTimer.cardDuration == 20 && PomodoroTimer.autoStartDelay == 5)
    }
}

/// Vraie éjection, sur une petite image disque jetable montée hors du Finder : aucun disque de l'utilisateur n'est touché.
@Suite("Éjection réelle", .serialized)
struct EjectTests {
    private func run(_ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = args
        p.standardOutput = Pipe(); p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        try #require(p.terminationStatus == 0)
    }

    @Test("Fichier ouvert : échec expliqué. Fermé : disque éjecté")
    func eject() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("notchloft-tests-\(UUID().uuidString)")
        let image = dir.appendingPathComponent("essai.dmg"), mount = dir.appendingPathComponent("volume")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        try run("create", "-size", "2m", "-fs", "HFS+", "-volname", "NotchLoftEssai", image.path)
        try run("attach", image.path, "-nobrowse", "-mountpoint", mount.path)
        let file = mount.appendingPathComponent("ouvert.txt")
        fm.createFile(atPath: file.path, contents: Data("x".utf8))
        let handle = try FileHandle(forReadingFrom: file)
        #expect(await AnnouncementSources.unmount(mount)?.isBusy == true)
        try handle.close()
        #expect(await AnnouncementSources.unmount(mount) == nil)
        #expect(!fm.fileExists(atPath: file.path))
    }
}
