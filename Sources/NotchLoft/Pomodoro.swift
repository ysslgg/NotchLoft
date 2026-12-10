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
    private var lastMinutes = 0
    static let autoStartDelay: TimeInterval = 5

    private var endDate: Date?
    private var timer: Timer?
    private let d = UserDefaults.standard

    private init() {
        history = (UserDefaults.standard.dictionary(forKey: "pomodoroHistory") as? [String: Int]) ?? [:]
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
        Announcer.shared.withdraw(kind: .pomodoro)
    }

    /// Survol de la pastille « Prête » : l'annonce revient avec ses boutons.
    func reannounce() {
        guard waiting, let ended = lastEnded, Announcer.shared.current == nil,
              Date().timeIntervalSince(lastReannounce) > 1.5 else { return }
        lastReannounce = Date()
        announce(ended: ended, minutes: lastMinutes)
    }

    private func clearWaiting() {
        autoStartWork?.cancel(); autoStartWork = nil
        autoStartAt = nil
        if waiting { waiting = false }
        Announcer.shared.withdraw(kind: .pomodoro)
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
        lastMinutes = minutes
        active = false
        waiting = true
        if auto {
            // Quelques secondes pour dire « Pas maintenant » avant que la phase suivante ne démarre.
            autoStartAt = Date().addingTimeInterval(Self.autoStartDelay)
            let w = DispatchWorkItem { MainActor.assumeIsolated { PomodoroTimer.shared.start() } }
            autoStartWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoStartDelay, execute: w)
        }
        announce(ended: ended, minutes: minutes)
        if Settings.shared.pomodoroSound { NSSound(named: ended == .focus ? "Glass" : "Hero")?.play() }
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
    private func announce(ended: PomodoroPhase, minutes: Int) {
        let auto = autoStartAt != nil
        Announcer.shared.post(Announcement(
            kind: .pomodoro, icon: .symbol(phase.symbol, phase.color),
            title: "", subtitle: nil,
            duration: auto ? Self.autoStartDelay + 0.4 : 20,
            urgent: true,
            lingerAfterHover: 3,
            pomodoro: PomodoroCardInfo(ended: ended, next: phase,
                                       minutes: minutes)))
    }

    // MARK: Statistiques

    /// Un seul formateur : la série et le graphique en demandent des dizaines à chaque affichage.
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String { dayFormatter.string(from: date) }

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
    @ObservedObject var ui: NotchUIState
    @Environment(\.notchOpen) private var open
    /// Contenu présent seulement encoche ouverte (et le temps de son fondu de fermeture). Encoche fermée, la page
    /// restait là, invisible, et son anneau lumineux se redessinait à chaque seconde d'une session : ~20 % de CPU.
    @State private var live = false

    var body: some View {
        ZStack {
            if live { PomodoroPageContent(ui: ui) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: open) {
            if open {
                live = true
            } else {
                try? await Task.sleep(for: .milliseconds(450))
                if !Task.isCancelled { live = false }
            }
        }
    }
}

private struct PomodoroPageContent: View {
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
    /// Ailes un peu plus larges pour la pastille « Prête ».
    static func wing(waiting: Bool) -> CGFloat { waiting ? 66 : wing }

    /// Ailes de chaque côté de l'encoche. Quand un côté manque de place (icônes de la barre des menus), tout le
    /// minuteur passe dans une seule aile, du côté libre ; s'il n'y a de place nulle part, l'encoche fermée reste
    /// nue, comme au repos (le minuteur reste dans la page Pomodoro).
    struct Wings: Equatable {
        var left: CGFloat
        var right: CGFloat
        var single: Bool { left == 0 || right == 0 }
    }

    /// Aile seule : l'anneau et le temps côte à côte, ou « Prête ▶ ».
    static func singleWing(waiting: Bool) -> CGFloat { waiting ? 96 : 92 }

    /// nil : pas de place, rien ne s'affiche.
    @MainActor static func wings(waiting: Bool) -> Wings? {
        let mb = MenuBarRoom.shared
        // Un peu d'air entre l'encoche et les icônes, sinon elles semblent collées.
        let gap: CGFloat = 10
        let l = mb.left - gap, r = mb.right - gap
        let w = wing(waiting: waiting)
        if l >= w && r >= w { return Wings(left: w, right: w) }
        let one = singleWing(waiting: waiting)
        if l >= one || r >= one { return l >= r ? Wings(left: one, right: 0) : Wings(left: 0, right: one) }
        return nil
    }

    static func size(_ wings: Wings, notchWidth: CGFloat, notchHeight: CGFloat) -> CGSize {
        CGSize(width: notchWidth + wings.left + wings.right, height: notchHeight)
    }

    /// Décalage horizontal de la forme quand ses ailes ne sont pas égales.
    static func shift(_ wings: Wings?) -> CGFloat {
        guard let wings else { return 0 }
        return (wings.right - wings.left) / 2
    }

    @ObservedObject var timer = PomodoroTimer.shared
    let notchWidth: CGFloat
    let height: CGFloat
    var wings = Wings(left: PomodoroCompact.wing, right: PomodoroCompact.wing)

    var body: some View {
        if wings.single { side(wings) } else if timer.waiting && !timer.active { ready } else { counting }
    }

    /// Tout dans une seule aile, du côté où la barre des menus laisse de la place.
    private func side(_ wings: Wings) -> some View {
        let w = max(wings.left, wings.right)
        return HStack(spacing: 0) {
            if wings.left > 0 { compactRow.frame(width: w) }
            Spacer(minLength: notchWidth)
            if wings.right > 0 { compactRow.frame(width: w) }
        }
        .frame(width: notchWidth + w, height: height)
    }

    /// Anneau et temps restant côte à côte (ou « Prête ▶ »), pour l'aile seule.
    private var compactRow: some View {
        let ready = timer.waiting && !timer.active
        let color = timer.phase.color
        return HStack(spacing: 7) {
            if ready {
                Image(systemName: timer.phase.symbol)
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                    .symbolEffect(.pulse, options: .repeating)
                HStack(spacing: 4) {
                    Text(tr("Ready")).font(.system(size: 11.5, weight: .semibold))
                    Image(systemName: "play.fill").font(.system(size: 8, weight: .heavy))
                }
                .foregroundStyle(color)
            } else {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 2)
                    Circle().trim(from: 0, to: timer.fraction)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: timer.running ? timer.phase.symbol : "pause.fill")
                        .font(.system(size: 6.5, weight: .bold)).foregroundStyle(color)
                }
                .frame(width: 15, height: 15)
                Text(timer.clock)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(timer.running ? .white : .white.opacity(0.5))
            }
        }
    }

    private var counting: some View {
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
            // Sans animation des chiffres : encoche fermée, elle tournait à chaque seconde de la session, dessinée
            // par le processeur.
            Text(timer.clock)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(timer.running ? .white : .white.opacity(0.5))
                .frame(width: Self.wing)
        }
        .frame(width: notchWidth + 2 * Self.wing, height: height)
    }

    /// La session suivante attend : icône de la phase qui pulse à gauche, « Prête ▶ » à droite.
    private var ready: some View {
        let wing = Self.wing(waiting: true)
        let color = timer.phase.color
        return HStack(spacing: 0) {
            Image(systemName: timer.phase.symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 22, height: 22)
                .background(Circle().fill(color.opacity(0.2)))
                .symbolEffect(.pulse, options: .repeating)
                .frame(width: wing)
            Spacer(minLength: notchWidth)
            HStack(spacing: 4) {
                Text(tr("Ready")).font(.system(size: 11.5, weight: .semibold))
                Image(systemName: "play.fill").font(.system(size: 8, weight: .heavy))
            }
            .foregroundStyle(color)
            .frame(width: wing)
        }
        .frame(width: notchWidth + 2 * wing, height: height)
    }
}

// MARK: - Carte de fin de session

struct PomodoroCardInfo: Equatable {
    let ended: PomodoroPhase
    let next: PomodoroPhase
    /// Durée de la session qui vient de finir.
    let minutes: Int
}

/// Annonce de fin de session : ce qui vient de finir, la suite, et les boutons pour la lancer (ou la repousser).
/// Avec le démarrage automatique, un compte à rebours dans l'anneau laisse le temps de dire « Pas maintenant ».
struct PomodoroAnnouncementView: View {
    static let wing: CGFloat = 134
    static let extraHeight: CGFloat = 112
    let card: PomodoroCardInfo
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    @ObservedObject private var timer = PomodoroTimer.shared
    @State private var shown = false

    private var next: PomodoroPhase { card.next }
    private var nextMinutes: Int { Int(timer.duration(of: next) / 60) }
    private var every: Int { max(1, Settings.shared.pomodoroLongEvery) }

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: notchHeight)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: timer.autoStartAt == nil)) { ctx in
                content(left: timer.autoStartAt.map { max(0, $0.timeIntervalSince(ctx.date)) })
            }
        }
        .frame(width: notchWidth + 2 * Self.wing, height: notchHeight + Self.extraHeight, alignment: .top)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78).delay(0.15)) { shown = true }
        }
    }

    private func content(left: TimeInterval?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                ring(left: left)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(left: left))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: left.map { Int($0.rounded(.up)) })
                    Text(subtitle(auto: left != nil))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                    if card.ended == .focus && left == nil { cycleDots.padding(.top, 4) }
                }
                .lineLimit(1)
                .offset(x: shown ? 0 : -10)
                .opacity(shown ? 1 : 0)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                buttons(auto: left != nil)
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 6)
        }
        .padding(.leading, 26)
        .padding(.trailing, 22)
        .padding(.top, 8)
    }

    private func ring(left: TimeInterval?) -> some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 4)
            Circle().trim(from: 0, to: left.map { $0 / PomodoroTimer.autoStartDelay } ?? 1)
                .stroke(next.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let left {
                Text("\(Int(left.rounded(.up)))")
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(left.rounded(.up)))
            } else {
                Image(systemName: next.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(next.color)
            }
        }
        .frame(width: 46, height: 46)
        .scaleEffect(shown ? 1 : 0.5)
        .opacity(shown ? 1 : 0)
    }

    private func title(left: TimeInterval?) -> String {
        if let left {
            let n = Int(left.rounded(.up))
            return card.ended == .focus ? tr("Break starts in %d s", n) : tr("Focus resumes in %d s", n)
        }
        return card.ended == .focus ? tr("Well done, %d min of focus", card.minutes) : tr("Break over, back to it?")
    }

    private func subtitle(auto: Bool) -> String {
        if auto { return next.title + " · " + tr("%d min", nextMinutes) }
        if card.ended == .focus {
            return next == .longBreak ? tr("Time for a long break of %d min", nextMinutes)
                                      : tr("Time for a short break of %d min", nextMinutes)
        }
        return tr("Session %d of %d · %d min", min(timer.completedInCycle + 1, every), every, nextMinutes)
    }

    /// Sessions faites dans le cycle, avant la pause longue.
    private var cycleDots: some View {
        HStack(spacing: 4) {
            ForEach(0..<every, id: \.self) { i in
                Circle()
                    .fill(i < timer.completedInCycle ? PomodoroPhase.focus.color : Color.white.opacity(0.2))
                    .frame(width: 7, height: 7)
            }
            Text(next == .longBreak ? tr("Cycle complete")
                                    : tr("%d of %d before the long break", timer.completedInCycle, every))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.leading, 4)
        }
    }

    @ViewBuilder private func buttons(auto: Bool) -> some View {
        if auto {
            CardButton(title: tr("Not now")) { timer.postpone() }
            CardButton(title: tr("Now"), color: next.color) { timer.start() }
        } else if card.ended == .focus {
            CardButton(title: tr("Skip break")) { timer.skipBreak() }
            CardButton(title: tr("5 more min")) { timer.extend(minutes: 5) }
            CardButton(title: tr("Start break · %d min", nextMinutes), symbol: "play.fill", color: next.color) {
                timer.start()
            }
        } else {
            CardButton(title: tr("+2 min of break")) { timer.extend(minutes: 2) }
            CardButton(title: tr("Resume · %d min", nextMinutes), symbol: "play.fill", color: next.color) {
                timer.start()
            }
        }
    }
}

/// Bouton de la carte : discret, ou plein dans la couleur de la phase pour l'action principale.
private struct CardButton: View {
    let title: String
    var symbol: String?
    var color: Color?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .heavy)) }
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(color == nil ? Color.white : Color.black.opacity(0.85))
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(color.map { AnyShapeStyle($0) }
                                       ?? AnyShapeStyle(Color.white.opacity(hover ? 0.18 : 0.11))))
            .brightness(color != nil && hover ? 0.06 : 0)
            .fixedSize()
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
    }
}
