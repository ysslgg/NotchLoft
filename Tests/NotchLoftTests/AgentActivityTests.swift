import AgentBridge
import AppKit
import Combine
import Testing
@testable import NotchLoft

/// Le lien entre AgentMonitor et l'interface, avec un vrai socket dans un dossier jetable et des événements inventés.
@MainActor
@Suite("Agents : cycle de vie", .serialized)
final class AgentActivityTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nl-\(UUID().uuidString.prefix(8))")
    var socket: Bool { FileManager.default.fileExists(atPath: directory.appendingPathComponent(AgentSocketPath.socket).path) }
    private var cancellables = Set<AnyCancellable>()

    deinit { try? FileManager.default.removeItem(at: directory) }

    @discardableResult
    private func send(_ e: AgentEvent, _ p: AgentProviderID = .claudeCode, session: String = "s1", ago: Double = 0, background: Int? = nil) -> Bool {
        var m = AgentScript(provider: p, session: session).make(e, 0, background: background)
        m.at = Date() - ago
        m.pid = getpid()
        return AgentSocketClient.send(m.encoded(), to: directory)
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    @Test("Démarrages répétés, arrêt, redémarrage : un seul récepteur, rien ne traîne")
    func lifecycle() async {
        let a = AgentActivity(monitor: AgentMonitor(directory: directory))
        #expect(!a.monitor.isRunning && !socket, "rien ne démarre tout seul")
        for _ in 0..<5 { a.setEnabled(true) }
        #expect(a.monitor.isRunning && socket && !a.isUnavailable)
        send(.turnStarted)
        #expect(await until { a.notch.badges == [AgentBadge(provider: .claudeCode, sign: .working)] })
        a.setEnabled(false)
        a.setEnabled(false)
        #expect(!a.monitor.isRunning && !socket)
        #expect(a.notch.badges.isEmpty && !a.hasAlarm && a.contentHeight == AgentPageLayout.emptyHeight, "tout s'efface dès l'arrêt")
        a.setEnabled(true)
        #expect(a.monitor.isRunning && a.notch.badges.isEmpty, "aucun ancien état ne revient")
        a.setEnabled(false)
    }

    /// Un programme lancé au même instant hérite un moment du verrou : sans le rendre explicitement, le redémarrage était refusé.
    @Test("Arrêter puis redémarrer pendant que l'app lance des programmes : jamais « déjà ouvert ailleurs »")
    func restartWhileSpawning() async throws {
        let spawner = Task.detached { () -> Int in
            var n = 0
            while !Task.isCancelled {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
                try p.run()
                p.waitUntilExit()
                n += 1
            }
            return n
        }
        let m = AgentMonitor(directory: directory)
        var refused = 0
        let end = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < end {
            do { try m.start() } catch { refused += 1 }
            m.stop()
            await Task.yield()
        }
        spawner.cancel()
        #expect(try await spawner.value > 20)
        #expect(refused == 0)
    }

    @Test("Une autre copie écoute déjà : la page le dit, puis se rétablit à sa réouverture")
    func unavailable() {
        let first = AgentActivity(monitor: AgentMonitor(directory: directory)), second = AgentActivity(monitor: AgentMonitor(directory: directory))
        first.setEnabled(true)
        second.setEnabled(true)
        #expect(second.isUnavailable && !second.monitor.isRunning && first.monitor.isRunning)
        first.setEnabled(false)
        second.pageSeen()
        #expect(!second.isUnavailable && second.monitor.isRunning)
        second.setEnabled(false)
        second.pageSeen()
        #expect(!second.monitor.isRunning, "coupé, ouvrir la page ne le relance pas")
    }

    @Test("Travail, réponse, coche de 3 secondes, puis rien : un seul réveil, qui se désarme")
    func check() async {
        let a = AgentActivity(monitor: AgentMonitor(directory: directory))
        a.setEnabled(true)
        send(.turnStarted, ago: 1)
        #expect(await until { a.notch.lead?.sign == .working })
        #expect(!a.hasAlarm, "au travail, aucun réveil n'est armé")
        send(.turnFinished, background: 0)
        #expect(await until { a.notch.lead?.sign == .finished })
        let shown = ContinuousClock.now
        #expect(a.hasAlarm)
        #expect(await until { a.notch.badges.isEmpty })
        let time = ContinuousClock.now - shown
        #expect(time > .milliseconds(2500) && time < .milliseconds(3600), "\(time)")
        #expect(!a.hasAlarm && a.cards(at: Date()).first?.sign == .finished, "la page garde l'état")
        a.setEnabled(false)
    }

    @Test("Deux mille événements : l'encoche n'est prévenue que si ce qu'elle montre change")
    func quiet() async {
        let a = AgentActivity(monitor: AgentMonitor(directory: directory))
        a.setEnabled(true)
        send(.turnStarted, ago: 3)
        #expect(await until { a.notch.lead?.sign == .working })
        var changes = 0
        a.objectWillChange.sink { changes += 1 }.store(in: &cancellables)
        for i in 0..<2000 {
            send(.activity, ago: 2 - Double(i) / 1000)
            if i % 100 == 0 { await Task.yield() }
        }
        send(.permissionRequested)
        #expect(await until { a.notch.lead?.sign == .permission })
        #expect(changes == 1, "un seul changement visible, \(changes) notifications")
        a.setEnabled(false)
    }

    @Test("Déplier une carte : seulement si elle a des sessions, et elle se replie quand elles partent")
    func expand() async {
        let a = AgentActivity(monitor: AgentMonitor(directory: directory))
        a.setEnabled(true)
        a.toggle(.codex)
        #expect(a.expanded.isEmpty)
        send(.turnStarted, .codex)
        #expect(await until { a.notch.lead != nil })
        let folded = a.contentHeight
        a.toggle(.codex)
        #expect(a.expanded == [.codex] && a.contentHeight > folded)
        a.toggle(.codex)
        #expect(a.expanded.isEmpty && a.contentHeight == folded)
        a.toggle(.codex)
        a.setEnabled(false)
        #expect(a.expanded.isEmpty)
    }

    @Test("Quota : absent par défaut, puis périmé tout seul à l'heure de sa réinitialisation")
    func quota() async {
        let a = AgentActivity(monitor: AgentMonitor(directory: directory))
        #expect(a.quotas.isEmpty, "aucun chiffre n'est inventé")
        let w = AgentQuotaWindow(id: "x", duration: 60, percentUsed: 50, resetsAt: Date() + 0.4)!
        a.setQuota(.known(AgentQuotaReport(provider: .codex, readAt: Date(), windows: [w])), of: .codex)
        let before = a.contentHeight
        #expect(a.hasAlarm && a.cards(at: Date()).last?.quotas.first?.used == 50)
        #expect(await until(3) { a.contentHeight < before }, "la jauge disparaît, la page se resserre")
        #expect(a.cards(at: Date()).last?.quotas.first?.status == .stale && !a.hasAlarm)
    }

    @Test("Réglages : suivi et indicateur actifs par défaut, comme les autres outils")
    func settings() {
        #expect(NotchPage.agents.isEnabled == Settings.shared.enableAgents)
        #expect(Settings.shared.hasTools)
    }
}

/// L'anneau : quand il tourne, et surtout quand il ne tourne pas.
@MainActor
@Suite("Agents : anneau d'activité")
struct ActivityRingTests {
    private func look(_ m: ActivityRingView.Mode, animated: Bool = true) -> ActivityRingView.Look { .init(mode: m, color: .blue, track: .gray, animated: animated) }

    private func window() -> NSWindow {
        NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
    }

    @Test("Il ne tourne qu'au travail, et dans une fenêtre")
    func turning() {
        let v = ActivityRingView(look(.turning))
        #expect(!v.isTurning, "hors d'une fenêtre, aucune animation")
        let w = window()
        w.contentView?.addSubview(v)
        #expect(v.isTurning)
        for m in [ActivityRingView.Mode.still, .dashed, .quiet] {
            v.show(look(m))
            #expect(!v.isTurning, "une attente ne bouge pas")
            v.show(look(.turning))
            #expect(v.isTurning)
        }
        v.removeFromSuperview()
        #expect(!v.isTurning, "retiré de l'écran, il s'arrête")
    }

    @Test("Animations réduites : le travail est un anneau plein, immobile")
    func reduced() {
        let v = ActivityRingView(look(.still, animated: false))
        let w = window()
        w.contentView?.addSubview(v)
        #expect(!v.isTurning)
        v.show(look(.dashed, animated: false))
        #expect(v.layer?.sublayers?.allSatisfy { ($0.animationKeys() ?? []).isEmpty } == true, "aucun fondu non plus")
    }

    @Test("Réduire les animations fige l'anneau ; sinon seul le travail tourne")
    func motion() {
        for reduced in [false, true] {
            let theme = Theme(style: .minimal, accent: .blue, accessibility: AccessibilityOptions(reduceMotion: reduced), hasNativeGlass: false)
            for sign in AgentSign.allCases {
                let l = ActivityRing.look(sign, theme)
                #expect((l.mode == .turning) == (sign == .working && !reduced), "\(sign), réduit : \(reduced)")
                #expect(l.animated == !reduced)
            }
        }
    }

    @Test("Revenir après une annonce ne rejoue pas la fermeture de l'anneau")
    func noReplay() {
        let v = ActivityRingView(look(.still))
        let w = window()
        w.contentView?.addSubview(v)
        #expect(v.layer?.sublayers?.contains { $0.animation(forKey: "close") != nil } == false)
        v.show(look(.turning))
        v.show(look(.still))
        #expect(v.layer?.sublayers?.contains { $0.animation(forKey: "close") != nil } == true, "la vraie fin, elle, est animée")
    }

    /// Une fenêtre dont le test décide si elle est couverte.
    private final class CoverableWindow: NSWindow {
        var isCovered = false { didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) } }
        override var isVisible: Bool { true }
        override var occlusionState: NSWindow.OcclusionState { isCovered ? [] : .visible }
    }

    @Test("Fenêtre couverte ou écran éteint : il s'arrête, puis reprend")
    func covered() {
        let w = CoverableWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: true)
        let v = ActivityRingView(look(.turning))
        w.contentView?.addSubview(v)
        #expect(v.isTurning)
        w.isCovered = true
        #expect(!v.isTurning)
        v.show(look(.still))
        v.show(look(.turning))
        #expect(!v.isTurning, "un changement d'état ne le relance pas sous une autre fenêtre")
        w.isCovered = false
        #expect(v.isTurning)
        v.removeFromSuperview()
        w.isCovered = true
        w.contentView?.addSubview(v)
        #expect(!v.isTurning, "arrivé dans une fenêtre déjà couverte")
        v.removeFromSuperview()
        w.isCovered = false
        #expect(!v.isTurning, "une fenêtre quittée ne le relance plus")
    }

    @Test("Il ménage l'affichage : une seule image, douze pas par seconde")
    func light() {
        let v = ActivityRingView(look(.turning))
        v.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
        let w = window()
        w.contentView?.addSubview(v)
        v.layoutSubtreeIfNeeded()
        #expect(v.isFlat)
        let turn = v.turn as? CAKeyframeAnimation
        #expect(turn?.calculationMode == .discrete, "entre deux pas, rien à recomposer")
        #expect(Double(ActivityRingView.steps) / ActivityRingView.period <= 12)
        #expect(turn?.values?.count == ActivityRingView.steps && turn?.keyTimes?.count == ActivityRingView.steps + 1)
        #expect(turn?.duration == ActivityRingView.period)
        // Le pas ne dépasse pas l'épaisseur du trait (à un cheveu près) : pas de saut visible.
        #expect(2 * .pi * 9 / CGFloat(ActivityRingView.steps) <= ActivityRingView.lineWidth * 1.06)
    }

    @Test("Le même état ne redessine rien")
    func same() { #expect(look(.turning) == look(.turning) && look(.turning) != look(.still)) }
}
