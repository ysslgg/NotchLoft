import AppKit
import SwiftUI

// Pomodoro : sessions de concentration et pauses enchaînées, temps restant sur l'encoche fermée,
// annonce à chaque fin de session, séries de jours et graphique des 7 derniers jours.
// Ici le minuteur ; les vues sont dans PomodoroViews.swift.

enum PomodoroPhase: String, Codable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: tr("Focus")
        case .shortBreak: tr("Short break")
        case .longBreak: tr("Long break")
        }
    }

    /// « 25 min de concentration », « Pause courte de 5 min ».
    func summary(minutes: Int) -> String {
        switch self {
        case .focus: tr("%d min of focus", minutes)
        case .shortBreak: tr("Short break of %d min", minutes)
        case .longBreak: tr("Long break of %d min", minutes)
        }
    }

    var symbol: String {
        switch self {
        case .focus: "brain.head.profile"
        case .shortBreak: "cup.and.saucer.fill"
        case .longBreak: "figure.walk"
        }
    }

    var color: Color {
        switch self {
        case .focus: Palette.lavender
        case .shortBreak: Palette.mint
        case .longBreak: Palette.sky
        }
    }
}

/// Où en est le minuteur, pour choisir le titre et les commandes.
enum PomodoroStage: Equatable {
    case ready, running, paused
    /// Phase terminée : la suivante attend un clic.
    case ended(PomodoroPhase)
    /// Phase terminée : la suivante démarre seule à cette heure.
    case starting(after: PomodoroPhase, at: Date)
}

struct PomodoroCommand: Identifiable {
    let id: String
    let title: String
    let action: @MainActor () -> Void
}

/// Ce qui vient de finir et ce qui suit, pour la carte de fin de session.
struct PomodoroCardInfo: Equatable {
    let ended: PomodoroPhase
    let next: PomodoroPhase
}

@MainActor
final class PomodoroTimer: ObservableObject {
    static let shared = PomodoroTimer()

    @Published private(set) var phase: PomodoroPhase = .focus
    @Published private(set) var running = false
    /// Une session est en cours (même en pause).
    @Published private(set) var active = false
    @Published private(set) var remaining: TimeInterval
    /// Sessions de concentration terminées dans le cycle en cours (une pause longue toutes les N).
    @Published private(set) var completedInCycle = 0
    /// Minutes de concentration par jour (« 2026-12-02 » → 75).
    @Published private(set) var history: [String: Int]
    /// Une session vient de finir et la suivante attend d'être lancée (pastille « Prête » sur l'encoche).
    @Published private(set) var waiting = false
    /// Démarrage automatique : heure à laquelle la phase suivante se lance, sauf « Pas maintenant ».
    @Published private(set) var autoStartAt: Date?
    /// Durée de la session en cours (une prolongation de 5 min n'est pas une session entière).
    @Published private(set) var sessionLength: TimeInterval
    /// Phase qui vient de finir et compteur du cycle avant le passage à la suivante, pour prolonger.
    private(set) var lastEnded: PomodoroPhase?
    private var cycleBeforeAdvance = 0
    private var autoStartWork: DispatchWorkItem?
    private var lastReannounce = Date.distantPast
    static let autoStartDelay: TimeInterval = 5
    static let cardDuration: TimeInterval = 20

    private var endDate: Date?
    private var timer: Timer?
    private let d: UserDefaults
    private let announcer: Announcer

    init(defaults: UserDefaults = .standard, announcer: Announcer = .shared) {
        d = defaults
        self.announcer = announcer
        history = (defaults.dictionary(forKey: "pomodoroHistory") as? [String: Int]) ?? [:]
        remaining = TimeInterval(Settings.shared.pomodoroFocus * 60)
        sessionLength = TimeInterval(Settings.shared.pomodoroFocus * 60)
    }

    func duration(of p: PomodoroPhase) -> TimeInterval {
        let s = Settings.shared
        switch p {
        case .focus: return TimeInterval(s.pomodoroFocus * 60)
        case .shortBreak: return TimeInterval(s.pomodoroShortBreak * 60)
        case .longBreak: return TimeInterval(s.pomodoroLongBreak * 60)
        }
    }

    /// Part écoulée de la session (0…1).
    var fraction: Double {
        let total = sessionLength
        return total > 0 ? max(0, min(1, 1 - remaining / total)) : 0
    }

    var clock: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Heure de fin prévue ; rien tant que le décompte est arrêté.
    var endsAt: Date? { running ? endDate : nil }

    var stage: PomodoroStage {
        if active { return running ? .running : .paused }
        guard waiting, let ended = lastEnded else { return .ready }
        return autoStartAt.map { .starting(after: ended, at: $0) } ?? .ended(ended)
    }

    /// Commande dominante du moment, puis les autres choix.
    var primaryCommand: PomodoroCommand {
        switch stage {
        case .ready: .init(id: "start", title: tr("Start")) { self.start() }
        case .running: .init(id: "pause", title: tr("Pause timer")) { self.pause() }
        case .paused: .init(id: "resume", title: tr("Resume")) { self.start() }
        case .ended(.focus): .init(id: "break", title: tr("Start break")) { self.start() }
        case .ended: .init(id: "focus", title: tr("Resume")) { self.start() }
        case .starting: .init(id: "now", title: tr("Now")) { self.start() }
        }
    }

    var otherCommands: [PomodoroCommand] {
        switch stage {
        case .ready, .running, .paused: [.init(id: "skip", title: tr("Skip")) { self.skip() }]
        case .ended(.focus): [.init(id: "skipBreak", title: tr("Skip break")) { self.skipBreak() },
                              .init(id: "extend", title: tr("+5 min")) { self.extend(minutes: 5) }]
        case .ended: [.init(id: "extendBreak", title: tr("+2 min of break")) { self.extend(minutes: 2) }]
        case .starting: [.init(id: "postpone", title: tr("Not now")) { self.postpone() }]
        }
    }

    // MARK: Commandes

    func start() {
        if !active { remaining = duration(of: phase); sessionLength = remaining }
        clearWaiting()
        active = true
        running = true
        endDate = Date().addingTimeInterval(remaining)
        tickTimer()
    }

    /// Aide aux tests : NOTCHLOFT_POMODORO_DEMO=8 lance une session qui finit au bout de 8 s, sans l'enregistrer.
    /// NOTCHLOFT_POMODORO_DEMO_PHASE=shortBreak démarre sur une pause, NOTCHLOFT_POMODORO_DEMO_AUTO=1 simule
    /// le démarrage automatique, sans toucher aux réglages.
    private var demoRun = false
    private var demoAuto = false
    func runDemoIfRequested() {
        guard let v = ProcessInfo.processInfo.environment["NOTCHLOFT_POMODORO_DEMO"], let secs = Double(v) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated {
                let t = PomodoroTimer.shared
                t.reset()
                let env = ProcessInfo.processInfo.environment
                if let p = env["NOTCHLOFT_POMODORO_DEMO_PHASE"].flatMap(PomodoroPhase.init(rawValue:)) {
                    t.phase = p
                    if p != .focus { t.completedInCycle = 2 }
                }
                t.demoAuto = env["NOTCHLOFT_POMODORO_DEMO_AUTO"] == "1"
                t.demoRun = true
                t.active = true
                t.remaining = secs
                t.sessionLength = secs
                t.start()
            }
        }
    }

    func pause() {
        guard running else { return }
        running = false
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        endDate = nil
        timer?.invalidate(); timer = nil
    }

    func toggle() { running ? pause() : start() }

    /// Arrête et revient au début d'une session de concentration.
    func reset() {
        pause()
        clearWaiting()
        active = false
        phase = .focus
        completedInCycle = 0
        remaining = duration(of: .focus)
        sessionLength = remaining
    }

    /// Passe à la phase suivante sans la compter.
    func skip() {
        let wasRunning = running
        pause()
        clearWaiting()
        active = false
        advance(counted: false)
        if wasRunning || Settings.shared.pomodoroAutoStart { start() }
    }

    /// Les durées ont changé dans les réglages : une session non commencée suit tout de suite.
    func settingsChanged() {
        if !active { remaining = duration(of: phase); sessionLength = remaining }
    }

    // MARK: Entre deux sessions

    /// Prolonge la phase qui vient de finir (« Encore 5 min », « +2 min de pause ») au lieu de passer à la suivante.
    func extend(minutes: Int) {
        guard waiting, let ended = lastEnded else { return }
        phase = ended
        completedInCycle = cycleBeforeAdvance
        remaining = TimeInterval(minutes * 60)
        sessionLength = remaining
        active = true
        start()
    }

    /// Fin de concentration : on saute la pause et on repart pour une session.
    func skipBreak() {
        guard waiting, phase != .focus else { start(); return }
        if phase == .longBreak { completedInCycle = 0 }
        phase = .focus
        active = false
        start()
    }

    /// « Pas maintenant » : le démarrage automatique est annulé, la phase reste prête dans la pastille.
    func postpone() {
        autoStartWork?.cancel(); autoStartWork = nil
        autoStartAt = nil
        announcer.withdraw(kind: .pomodoro)
    }

    /// Survol de la pastille « Prête » : l'annonce revient avec ses boutons.
    func reannounce() {
        guard waiting, let ended = lastEnded, announcer.current == nil,
              Date().timeIntervalSince(lastReannounce) > 1.5 else { return }
        lastReannounce = Date()
        announce(ended: ended, recalled: true)
    }

    private func clearWaiting() {
        autoStartWork?.cancel(); autoStartWork = nil
        autoStartAt = nil
        if waiting { waiting = false }
        announcer.withdraw(kind: .pomodoro)
    }

    // MARK: Décompte

    private func tickTimer() {
        timer?.invalidate()
        // Décompte calé sur l'heure de fin : aucune dérive, même si l'app est occupée.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard running, let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        if left <= 0 {
            finish()
        } else if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) {
            remaining = left
        }
    }

    /// La phase en cours est arrivée à son terme.
    func finish() {
        let ended = phase
        // Une session de démo de quelques secondes s'affiche comme une vraie.
        let minutes = demoRun ? Int(duration(of: ended) / 60) : Int((sessionLength / 60).rounded())
        let auto = Settings.shared.pomodoroAutoStart || demoAuto
        pause()
        if ended == .focus && !demoRun { record(minutes: minutes) }
        demoRun = false
        demoAuto = false
        cycleBeforeAdvance = completedInCycle
        advance(counted: true)
        lastEnded = ended
        active = false
        waiting = true
        if auto {
            // Quelques secondes pour dire « Pas maintenant » avant que la phase suivante ne démarre.
            autoStartAt = Date().addingTimeInterval(Self.autoStartDelay)
            let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.start() } }
            autoStartWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoStartDelay, execute: w)
        }
        announce(ended: ended)
        if Settings.shared.pomodoroSound { NSSound(named: ended == .focus ? "Glass" : "Hero")?.play() }
    }

    /// Phase qui suivra celle en cours si elle va à son terme.
    var nextPhase: PomodoroPhase {
        guard phase == .focus else { return .focus }
        return completedInCycle + 1 >= max(1, Settings.shared.pomodoroLongEvery) ? .longBreak : .shortBreak
    }

    private func advance(counted: Bool) {
        let every = max(1, Settings.shared.pomodoroLongEvery)
        switch phase {
        case .focus:
            if counted { completedInCycle += 1 }
            phase = completedInCycle >= every ? .longBreak : .shortBreak
        case .shortBreak:
            phase = .focus
        case .longBreak:
            completedInCycle = 0
            phase = .focus
        }
        remaining = duration(of: phase)
        sessionLength = remaining
    }

    /// La carte de fin de session reste affichée le temps de choisir, puis se range dans la pastille « Prête ».
    private func announce(ended: PomodoroPhase, recalled: Bool = false) {
        let next = phase
        announcer.post(Announcement(
            kind: .pomodoro, icon: .symbol(next.symbol), title: ended == .focus ? tr("Session finished") : tr("Break over"),
            subtitle: next.summary(minutes: Int(duration(of: next) / 60)),
            duration: autoStartAt.map { max(1, $0.timeIntervalSinceNow) + 0.4 } ?? Self.cardDuration,
            urgent: true, answersUser: recalled,
            isValid: { [weak self] in self.map { $0.waiting && $0.phase == next } ?? false },
            lingerAfterHover: 3, pomodoro: PomodoroCardInfo(ended: ended, next: next)))
    }

    // MARK: Statistiques

    /// Un seul formateur : la série et le graphique en demandent des dizaines à chaque affichage.
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

    static func day(_ back: Int, before now: Date = Date(), calendar: Calendar = .current) -> Date {
        // En jours de calendrier : aux changements d'heure, un jour dure 23 ou 25 heures.
        calendar.date(byAdding: .day, value: -back, to: now) ?? now.addingTimeInterval(-Double(back) * 86400)
    }

    private func record(minutes: Int) {
        let key = Self.dayKey(Date())
        history[key, default: 0] += minutes
        // On garde 60 jours.
        let cutoff = Self.dayKey(Self.day(60))
        history = history.filter { $0.key >= cutoff }
        d.set(history, forKey: "pomodoroHistory")
    }

    var todayMinutes: Int { history[Self.dayKey(Date())] ?? 0 }

    /// Jours consécutifs avec au moins une session (aujourd'hui compris s'il y en a une, sinon jusqu'à hier).
    var streak: Int {
        var n = 0
        var back = history[Self.dayKey(Date())] == nil ? 1 : 0
        while (history[Self.dayKey(Self.day(back))] ?? 0) > 0 {
            n += 1
            back += 1
        }
        return n
    }

    struct Day: Identifiable, Equatable {
        let id: String
        /// Initiale, et nom entier pour VoiceOver.
        let label, name: String
        let minutes: Int
        let today: Bool
    }

    /// Les 7 derniers jours, du plus ancien à aujourd'hui.
    var lastWeek: [Day] {
        let short = DateFormatter(), long = DateFormatter()
        for (f, format) in [(short, "EEEEE"), (long, "EEEE")] {
            f.locale = Locale(identifier: Settings.shared.language.rawValue)
            f.setLocalizedDateFormatFromTemplate(format)
        }
        return (0..<7).reversed().map { back in
            let day = Self.day(back), key = Self.dayKey(day)
            return Day(id: key, label: short.string(from: day).capitalized, name: long.string(from: day),
                       minutes: history[key] ?? 0, today: back == 0)
        }
    }
}
