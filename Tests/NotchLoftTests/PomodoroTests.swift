import Foundation
import Testing
@testable import NotchLoft

/// Durées et fréquence : les valeurs par défaut (25, 5, 15, toutes les 4). Aucune session n'est enregistrée hors du domaine jetable.
@MainActor
@Suite("Pomodoro", .serialized)
struct PomodoroTests {
    let defaults: UserDefaults
    let announcer = Announcer()
    let timer: PomodoroTimer

    init() {
        let name = "notchloft.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
        announcer.canShow = { true }
        announcer.userIsBusy = { false }
        announcer.pointerIsDown = { false }
        announcer.isFullscreen = { true }   // la fin de session s'affiche même en plein écran
        announcer.isEnabled = { _ in true }
        timer = PomodoroTimer(defaults: defaults, announcer: announcer)
        Settings.shared.pomodoroSound = false
        Settings.shared.pomodoroAutoStart = false
    }

    private var commands: [String] { [timer.primaryCommand.id] + timer.otherCommands.map(\.id) }

    @Test("Commandes de chaque état")
    func stages() {
        #expect(timer.stage == .ready && commands == ["start", "skip"])
        timer.start()
        #expect(timer.stage == .running && commands == ["pause", "skip"] && timer.endsAt != nil)
        timer.pause()
        #expect(timer.stage == .paused && commands == ["resume", "skip"] && timer.endsAt == nil)
        timer.start()
        timer.finish()
        #expect(timer.stage == .ended(.focus) && commands == ["break", "skipBreak", "extend"])
        timer.start()
        #expect(timer.phase == .shortBreak && timer.running)
        timer.finish()
        #expect(timer.stage == .ended(.shortBreak) && commands == ["focus", "extendBreak"])
        timer.reset()
        #expect(timer.stage == .ready && timer.phase == .focus && timer.completedInCycle == 0)
    }

    @Test("La carte annonce la suite, puis se retire dès que la phase démarre")
    func card() {
        timer.start()
        timer.finish()
        let a = announcer.current
        #expect(a?.pomodoro == PomodoroCardInfo(ended: .focus, next: .shortBreak))
        #expect(a?.duration == 20 && a?.urgent == true && a?.isValid() == true)
        timer.start()
        #expect(announcer.current == nil && a?.isValid() == false)
    }

    @Test("Prolonger, puis terminer : la session ne compte qu'une fois dans le cycle")
    func extend() {
        timer.start()
        timer.finish()
        #expect(timer.completedInCycle == 1)
        timer.extend(minutes: 5)
        #expect(timer.phase == .focus && timer.completedInCycle == 0 && timer.remaining <= 300)
        timer.finish()
        #expect(timer.completedInCycle == 1 && timer.todayMinutes == 30)
    }

    @Test("Pause longue après quatre sessions, annoncée à l'avance")
    func longBreak() {
        for n in 1...4 {
            #expect(timer.nextPhase == (n == 4 ? .longBreak : .shortBreak))
            timer.start(); timer.finish()
            #expect(timer.phase == (n == 4 ? .longBreak : .shortBreak))
            timer.start(); timer.finish()
        }
        #expect(timer.phase == .focus && timer.completedInCycle == 0)
    }

    @Test("Démarrage automatique : « Pas maintenant » l'annule, rappeler la carte ne relance pas les cinq secondes")
    func autoStart() async throws {
        Settings.shared.pomodoroAutoStart = true
        defer { Settings.shared.pomodoroAutoStart = false }
        timer.start()
        timer.finish()
        let at = try #require(timer.autoStartAt)
        #expect(timer.stage == .starting(after: .focus, at: at) && commands == ["now", "postpone"])
        announcer.withdraw(kind: .pomodoro)
        timer.reannounce()
        #expect(timer.autoStartAt == at)
        timer.postpone()
        #expect(timer.stage == .ended(.focus) && timer.autoStartAt == nil)
        try await Task.sleep(for: .seconds(5.3))
        #expect(!timer.running)
    }

    @Test("Placement autour de l'encoche selon la place libre")
    func placement() {
        typealias W = PomodoroCompact.Wings
        #expect(PomodoroCompact.wings(waiting: false, left: 200, right: 200) == W(left: 52, right: 52))
        #expect(PomodoroCompact.wings(waiting: false, left: 200, right: 40) == W(left: 92, right: 0))
        #expect(PomodoroCompact.wings(waiting: true, left: 10, right: 200) == W(left: 0, right: 96))
        #expect(PomodoroCompact.wings(waiting: false, left: 60, right: 60) == nil)
        #expect(PomodoroCompact.shift(W(left: 0, right: 92)) == 46)
    }

    typealias Wings = PomodoroCompact.Wings

    /// Dix points d'air au-delà de l'aile, des deux côtés : à un dixième près, la forme change.
    @Test("Placement : le seuil de dix points, au dixième près", arguments: [
        // En cours : 52 par aile, 92 pour une aile seule.
        (false, 62.0, 62.0, Wings(left: 52, right: 52)), (false, 61.9, 62.0, nil), (false, 62.0, 61.9, nil), (false, 61.9, 61.9, nil),
        (false, 102.0, 0.0, Wings(left: 92, right: 0)), (false, 101.9, 0.0, nil),
        (false, 0.0, 102.0, Wings(left: 0, right: 92)), (false, 0.0, 101.9, nil),
        // En attente : 66 et 96.
        (true, 76.0, 76.0, Wings(left: 66, right: 66)), (true, 75.9, 76.0, nil), (true, 76.0, 75.9, nil),
        (true, 106.0, 0.0, Wings(left: 96, right: 0)), (true, 105.9, 0.0, nil),
        (true, 0.0, 106.0, Wings(left: 0, right: 96)), (true, 0.0, 105.9, nil),
    ] as [(Bool, Double, Double, Wings?)])
    func placementThreshold(waiting: Bool, left: Double, right: Double, expected: Wings?) {
        #expect(PomodoroCompact.gap == 10)
        #expect(PomodoroCompact.wings(waiting: waiting, left: left, right: right) == expected)
    }

    @Test("Placement : le côté le plus libre, la gauche à égalité, et la forme suit son aile")
    func placementSide() {
        // Un côté juste trop étroit pour deux ailes : l'autre porte tout.
        #expect(PomodoroCompact.wings(waiting: false, left: 61.9, right: 300) == Wings(left: 0, right: 92))
        #expect(PomodoroCompact.wings(waiting: false, left: 300, right: 61.9) == Wings(left: 92, right: 0))
        // Assez de place des deux côtés : toujours deux ailes, même très inégales.
        #expect(PomodoroCompact.wings(waiting: false, left: 62, right: 900) == Wings(left: 52, right: 52))
        // Place inconnue (sans l'accès Accessibilité) : supposée libre.
        #expect(PomodoroCompact.wings(waiting: true, left: .greatestFiniteMagnitude, right: .greatestFiniteMagnitude) == Wings(left: 66, right: 66))
        #expect(PomodoroCompact.wings(waiting: false, left: 0, right: 0) == nil)
        #expect(PomodoroCompact.shift(Wings(left: 92, right: 0)) == -46)
        #expect(PomodoroCompact.shift(Wings(left: 0, right: 96)) == 48)
        #expect(PomodoroCompact.shift(Wings(left: 52, right: 52)) == 0)
        #expect(PomodoroCompact.shift(nil) == 0)
    }

    @Test("La semaine : sept jours, aujourd'hui en dernier")
    func week() {
        timer.start(); timer.finish()
        let days = timer.lastWeek
        #expect(days.count == 7 && Set(days.map(\.id)).count == 7)
        #expect(days.last?.today == true && days.last?.minutes == 25 && days.dropLast().allSatisfy { !$0.today && $0.minutes == 0 })
    }
}
