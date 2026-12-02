import AppKit
import SwiftUI

// Pomodoro : sessions de concentration et pauses enchaînées, temps restant sur l'encoche fermée,
// annonce à chaque fin de session, séries de jours et graphique des 7 derniers jours.

enum PomodoroPhase: String, Codable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: tr("Focus")
        case .shortBreak: tr("Short break")
        case .longBreak: tr("Long break")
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
        case .focus: Color(red: 1, green: 0.42, blue: 0.36)
        case .shortBreak: Color(red: 0.35, green: 0.85, blue: 0.6)
        case .longBreak: Color(red: 0.4, green: 0.72, blue: 1)
        }
    }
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

    private var endDate: Date?
    private var timer: Timer?
    private let d = UserDefaults.standard

    private init() {
        history = (UserDefaults.standard.dictionary(forKey: "pomodoroHistory") as? [String: Int]) ?? [:]
        remaining = TimeInterval(Settings.shared.pomodoroFocus * 60)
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
        let total = duration(of: phase)
        return total > 0 ? max(0, min(1, 1 - remaining / total)) : 0
    }

    var clock: String {
        let s = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Commandes

    func start() {
        if !active { remaining = duration(of: phase) }
        active = true
        running = true
        endDate = Date().addingTimeInterval(remaining)
        tickTimer()
    }

    /// Aide aux tests : NOTCHLOFT_POMODORO_DEMO=8 lance une session qui finit au bout de 8 s, sans l'enregistrer.
    private var demoRun = false
    func runDemoIfRequested() {
        guard let v = ProcessInfo.processInfo.environment["NOTCHLOFT_POMODORO_DEMO"], let secs = Double(v) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated {
                let t = PomodoroTimer.shared
                t.reset()
                t.demoRun = true
                t.active = true
                t.remaining = secs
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
        active = false
        phase = .focus
        completedInCycle = 0
        remaining = duration(of: .focus)
    }

    /// Passe à la phase suivante sans la compter.
    func skip() {
        let wasRunning = running
        pause()
        advance(counted: false)
        if wasRunning || Settings.shared.pomodoroAutoStart { start() }
    }

    /// Les durées ont changé dans les réglages : une session non commencée suit tout de suite.
    func settingsChanged() {
        if !active { remaining = duration(of: phase) }
    }

    // MARK: Décompte

    private func tickTimer() {
        timer?.invalidate()
        // Décompte calé sur l'heure de fin : aucune dérive, même si l'app est occupée.
        let t = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { PomodoroTimer.shared.tick() }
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

    private func finish() {
        let ended = phase
        pause()
        if ended == .focus && !demoRun { record(minutes: Int(duration(of: .focus) / 60)) }
        demoRun = false
        advance(counted: true)
        announce(ended: ended)
        if Settings.shared.pomodoroSound { NSSound(named: ended == .focus ? "Glass" : "Hero")?.play() }
        if Settings.shared.pomodoroAutoStart { start() } else { active = false }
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
    }

    private func announce(ended: PomodoroPhase) {
        let next = phase
        let title = ended == .focus ? tr("Focus session done") : tr("Break over")
        let subtitle = ended == .focus
            ? tr("Time for a %@ · %d min", next.title.lowercased(), Int(duration(of: next) / 60))
            : tr("Back to focus · %d min", Int(duration(of: .focus) / 60))
        Announcer.shared.post(Announcement(
            kind: .pomodoro, icon: .symbol(ended == .focus ? "checkmark.seal.fill" : next.symbol, next.color),
            title: title, subtitle: subtitle,
            actionLabel: Settings.shared.pomodoroAutoStart ? nil : tr("Start"),
            action: Settings.shared.pomodoroAutoStart ? nil : { PomodoroTimer.shared.start() },
            duration: 6, urgent: true))
    }

    // MARK: Statistiques

    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func record(minutes: Int) {
        let key = Self.dayKey(Date())
        history[key, default: 0] += minutes
        // On garde 60 jours.
        let cutoff = Self.dayKey(Date().addingTimeInterval(-60 * 86400))
        history = history.filter { $0.key >= cutoff }
        d.set(history, forKey: "pomodoroHistory")
    }

    var todayMinutes: Int { history[Self.dayKey(Date())] ?? 0 }

    /// Jours consécutifs avec au moins une session (aujourd'hui compris s'il y en a une, sinon jusqu'à hier).
    var streak: Int {
        var n = 0
        var day = Date()
        if history[Self.dayKey(day)] == nil { day = day.addingTimeInterval(-86400) }
        while (history[Self.dayKey(day)] ?? 0) > 0 {
            n += 1
            day = day.addingTimeInterval(-86400)
        }
        return n
    }

    /// Les 7 derniers jours, du plus ancien à aujourd'hui.
    var lastWeek: [(label: String, minutes: Int, today: Bool)] {
        let f = DateFormatter()
        f.locale = Locale(identifier: Settings.shared.language.rawValue)
        f.setLocalizedDateFormatFromTemplate("EEEEE")
        return (0..<7).reversed().map { back in
            let day = Date().addingTimeInterval(-Double(back) * 86400)
            return (f.string(from: day).capitalized, history[Self.dayKey(day)] ?? 0, back == 0)
        }
    }
}

// MARK: - Page de l'encoche

struct PomodoroPage: View {
    @ObservedObject var timer = PomodoroTimer.shared
    @ObservedObject var ui: NotchUIState
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .pomodoro,
                       subtitle: timer.streak > 0 ? tr("%d-day streak 🔥", timer.streak) : tr("Stay focused, take breaks")) {
                RoundButton(symbol: "forward.end.fill", help: tr("Skip to next")) { timer.skip() }
                RoundButton(symbol: "arrow.counterclockwise", help: tr("Reset")) { timer.reset() }
            }
            HStack(alignment: .center, spacing: 18) {
                ring
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: timer.phase.symbol).foregroundStyle(timer.phase.color)
                        Text(timer.phase.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .contentTransition(.opacity)
                    }
                    .animation(.easeInOut(duration: 0.3), value: timer.phase)
                    sessionDots
                    HStack(spacing: 8) {
                        Button { timer.toggle() } label: {
                            Label(timer.running ? tr("Pause") : (timer.active ? tr("Resume") : tr("Start")),
                                  systemImage: timer.running ? "pause.fill" : "play.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 30)
                                .background(Capsule().fill(Color.white))
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(PressStyle())
                        Text(tr("%d min focus · %d min break", settings.pomodoroFocus, settings.pomodoroShortBreak))
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                Spacer(minLength: 0)
                weekChart
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: ToolStyle.panelRadius, style: .continuous).fill(ToolStyle.panel))
            .padding(.horizontal, ToolStyle.inset)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .notchAppear(2)
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: 7)
            Circle()
                .trim(from: 0, to: timer.fraction)
                .stroke(timer.phase.color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: timer.phase.color.opacity(timer.running ? 0.6 : 0), radius: 6)
                .animation(.linear(duration: 0.25), value: timer.fraction)
            VStack(spacing: 0) {
                Text(timer.clock)
                    .font(.system(size: 27, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: timer.clock)
                Text(timer.running ? tr("running") : (timer.active ? tr("paused") : tr("ready")))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .frame(width: 112, height: 112)
    }

    private var sessionDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(1, settings.pomodoroLongEvery), id: \.self) { i in
                Capsule()
                    .fill(i < timer.completedInCycle ? PomodoroPhase.focus.color : Color.white.opacity(0.14))
                    .frame(width: i == timer.completedInCycle && timer.phase == .focus && timer.active ? 22 : 10, height: 7)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: timer.completedInCycle)
            }
        }
    }

    private var weekChart: some View {
        let days = timer.lastWeek
        let maxMin = max(25, days.map(\.minutes).max() ?? 0)
        return VStack(alignment: .trailing, spacing: 6) {
            Text(tr("%d min today", timer.todayMinutes))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.numericText())
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    VStack(spacing: 3) {
                        Capsule()
                            .fill(day.today ? PomodoroPhase.focus.color : Color.white.opacity(day.minutes > 0 ? 0.45 : 0.12))
                            .frame(width: 12, height: max(5, 62 * CGFloat(day.minutes) / CGFloat(maxMin)))
                        Text(day.label).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            .frame(height: 78, alignment: .bottom)
        }
    }
}

/// Encoche fermée pendant un Pomodoro : pastille de phase à gauche, temps restant à droite.
struct PomodoroCompact: View {
    static let wing: CGFloat = 52
    @ObservedObject var timer = PomodoroTimer.shared
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 2.5)
                Circle().trim(from: 0, to: timer.fraction)
                    .stroke(timer.phase.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: timer.running ? timer.phase.symbol : "pause.fill")
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(timer.phase.color)
            }
            .frame(width: 18, height: 18)
            .frame(width: Self.wing)
            Spacer(minLength: notchWidth)
            Text(timer.clock)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(timer.running ? .white : .white.opacity(0.5))
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: timer.clock)
                .frame(width: Self.wing)
        }
        .frame(width: notchWidth + 2 * Self.wing, height: height)
    }
}
