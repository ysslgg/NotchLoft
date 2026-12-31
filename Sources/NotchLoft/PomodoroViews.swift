import SwiftUI

// MARK: - Page de l'encoche

struct PomodoroPage: View {
    @ObservedObject var ui: NotchUIState
    @Environment(\.notchOpen) private var open
    /// Contenu présent seulement encoche ouverte (et le temps de son fondu de fermeture) : fermée, la page se
    /// redessinait, invisible, à chaque seconde d'une session.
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

/// Le temps à gauche, les commandes au centre, la semaine à droite. Seules les deux premières suivent chaque seconde.
private struct PomodoroPageContent: View {
    let ui: NotchUIState
    @State private var streak = 0

    private var timer: PomodoroTimer { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToolChrome(ui: ui, page: .pomodoro, subtitle: streak > 1 ? tr("%d days in a row", streak) : tr("Stay focused, take breaks")) {
                RoundButton(symbol: "arrow.counterclockwise", help: tr("Reset")) { timer.reset() }
            }
            HStack(spacing: 0) {
                PomodoroDial(timer: timer)
                PomodoroStatus(timer: timer)
                    .padding(.leading, 22)
                    // Un libellé plus long que prévu déborde ici, sans pousser le reste de la page.
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                PomodoroWeek(timer: timer)
            }
            .padding(.horizontal, ToolStyle.inset)
            .padding(.top, 6)
            .notchAppear(2)
        }
        .onReceive(timer.$history) { _ in Task { streak = timer.streak } }
    }
}

private struct PomodoroDial: View {
    @ObservedObject var timer: PomodoroTimer
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    private var caption: String {
        switch timer.stage {
        case .running:
            guard let end = timer.endsAt else { return "" }
            let locale = Locale(identifier: settings.language.rawValue)
            return tr("until %@", end.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)))
        case .paused: return tr("Paused")
        default: return tr("Ready")
        }
    }

    var body: some View {
        ZStack {
            Arc(fraction: timer.active ? timer.fraction : 0, color: timer.phase.color)
                // L'anneau n'avance que d'un tiers de point par seconde : l'animer à chaque seconde coûtait 3 % de processeur
                // sans rien montrer. Seuls le départ et la remise à zéro s'animent.
                .animation(theme.motion.gauge, value: timer.active)
                .animation(theme.motion.slide, value: timer.phase)
            VStack(spacing: 0) {
                Text(timer.clock)
                    .font(.system(size: 38, weight: .regular).monospacedDigit())
                    .foregroundStyle(theme.text)
                Text(caption).font(.nlBody.monospacedDigit()).foregroundStyle(theme.textSecondary)
            }
            .lineLimit(1).fixedSize()
        }
        .frame(width: 146, height: 146)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(timer.phase.title)
        .accessibilityValue("\(timer.clock), \(caption)")
        .accessibilityAddTraits(.isImage)
    }
}

/// Phase, ce qui suit, commandes et cycle. La commande dominante garde sa place d'un état à l'autre.
private struct PomodoroStatus: View {
    @ObservedObject var timer: PomodoroTimer
    @Environment(\.theme) private var theme

    private var between: Bool {
        switch timer.stage {
        case .ended, .starting: true
        default: false
        }
    }

    /// Entre deux phases, la phase à venir ; sinon, celle d'après.
    private var detail: String {
        if between { return timer.phase.summary(minutes: Int(timer.duration(of: timer.phase) / 60)) }
        let next = timer.nextPhase
        return tr("Then: %@", next.summary(minutes: Int(timer.duration(of: next) / 60)).lowercasedFirst)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                Image(systemName: timer.phase.symbol).font(.system(size: 14)).foregroundStyle(timer.phase.color)
                    .frame(width: 18)
                PomodoroTitle(stage: timer.stage, phase: timer.phase).font(.nlSection).foregroundStyle(theme.text)
            }
            .frame(height: 20)
            // Masquer l'icône ne suffit pas ici : VoiceOver l'annonçait quand même (« profil de tête montrant le cerveau »).
            .accessibilityRepresentation { PomodoroTitle(stage: timer.stage, phase: timer.phase) }
            Text(detail).font(.nlBody).foregroundStyle(theme.textSecondary).padding(.top, 5)
            HStack(spacing: Space.s) {
                PomodoroPrimaryButton(timer: timer)
                if !between { otherButtons }
            }
            .padding(.top, 14)
            ZStack(alignment: .leading) {
                if between { HStack(spacing: Space.s) { otherButtons } } else { CycleMarks(timer: timer) }
            }
            .frame(height: 30)
            .padding(.top, 10)
        }
        .lineLimit(1).fixedSize()
        .animation(theme.motion.filter, value: between)
    }

    private var otherButtons: some View {
        ForEach(timer.otherCommands) { c in ActionButton(title: c.title, action: c.action) }
    }
}

/// Commande dominante, dans la couleur de la phase qu'elle lance ou met en pause.
private struct PomodoroPrimaryButton: View {
    @ObservedObject var timer: PomodoroTimer
    @Environment(\.theme) private var theme

    var body: some View {
        let c = timer.primaryCommand
        ActionButton(title: c.title, primary: true, strong: true, action: c.action)
            .environment(\.theme, theme.tinted(timer.phase.color))
    }
}

/// Titre d'un état, décompte du démarrage automatique compris. L'heure vient du minuteur : réafficher ne relance rien.
struct PomodoroTitle: View {
    let stage: PomodoroStage
    let phase: PomodoroPhase

    var body: some View {
        switch stage {
        case .ready, .running, .paused: Text(phase.title)
        case .ended(let p): Text(p == .focus ? tr("Session finished") : tr("Break over"))
        case .starting(let p, let at):
            Countdown(to: at) { n in
                Text(p == .focus ? tr("Break in %d s", n) : tr("Focus in %d s", n)).monospacedDigit()
            }
        }
    }
}

/// Secondes restantes avant le démarrage automatique, une mise à jour par seconde.
private struct Countdown<Content: View>: View {
    let to: Date
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        TimelineView(.periodic(from: to.addingTimeInterval(-PomodoroTimer.autoStartDelay), by: 1)) { ctx in
            content(max(0, Int((to.timeIntervalSince(ctx.date) - 0.02).rounded(.up))))
        }
    }

    init(to: Date, @ViewBuilder content: @escaping (Int) -> Content) {
        (self.to, self.content) = (to, content)
    }
}

/// Sessions faites avant la pause longue : plein ou creux, jamais la seule couleur.
private struct CycleMarks: View {
    @ObservedObject var timer: PomodoroTimer
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        let every = max(1, settings.pomodoroLongEvery), done = min(timer.completedInCycle, every)
        HStack(spacing: 5) {
            ForEach(0..<every, id: \.self) { i in
                Capsule().strokeBorder(i < done ? .clear : theme.textSecondary, lineWidth: 1)
                    .background(Capsule().fill(i < done ? PomodoroPhase.focus.color : .clear))
                    .frame(width: 14, height: 6)
            }
            Text(tr("%d of %d", done, every)).font(.nlMeta.monospacedDigit()).foregroundStyle(theme.textSecondary).padding(.leading, 5)
        }
        .animation(theme.motion.cardIn, value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("%d of %d before the long break", done, every))
        .accessibilityAddTraits(.isImage)
    }
}

/// Les sept derniers jours : une barre et sa valeur par jour, le total au-dessus.
private struct PomodoroWeek: View {
    let timer: PomodoroTimer
    @State private var days: [PomodoroTimer.Day] = []
    @Environment(\.theme) private var theme

    private var total: Int { days.reduce(0) { $0 + $1.minutes } }
    private var today: Int { days.last?.minutes ?? 0 }

    var body: some View {
        let top = max(25, days.map(\.minutes).max() ?? 0)
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("%@ today", minutesText(today))).font(.nlLabel).foregroundStyle(theme.text)
            Text(tr("%@ over 7 days", minutesText(total))).font(.nlMeta).foregroundStyle(theme.textSecondary).padding(.top, 3)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    VStack(spacing: 3) {
                        Text(day.minutes > 0 ? "\(day.minutes)" : " ")
                            .font(.nlMeta.monospacedDigit())
                            .foregroundStyle(day.today ? theme.text : theme.textSecondary)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(day.minutes == 0 ? theme.track : day.today ? PomodoroPhase.focus.color : theme.textSecondary.opacity(0.65))
                            .frame(width: 14, height: day.minutes > 0 ? max(4, 58 * CGFloat(day.minutes) / CGFloat(top)) : 2)
                        Text(day.label).font(.system(size: 11, weight: day.today ? .semibold : .regular))
                            .foregroundStyle(day.today ? theme.text : theme.textSecondary)
                    }
                    .frame(width: 25)
                }
            }
            .frame(height: 104, alignment: .bottom)
            .padding(.leading, -5)
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(width: 170, alignment: .leading)
        .onReceive(timer.$history) { _ in Task { days = timer.lastWeek } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Focus over the last 7 days"))
        .accessibilityValue(tr("%@ today", minutesText(today)) + ". "
                            + days.map { "\($0.name) \(minutesText($0.minutes))" }.joined(separator: ", "))
        .accessibilityAddTraits(.isImage)
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    var uppercasedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Encoche fermée

/// Pendant un Pomodoro : phase à gauche de la caméra, temps restant à droite.
enum PomodoroCompact {
    static let wing: CGFloat = 52
    /// Ailes un peu plus larges pour la pastille « Prête ».
    static func wing(waiting: Bool) -> CGFloat { waiting ? 66 : wing }

    /// Ailes de chaque côté de l'encoche. Quand un côté manque de place (icônes de la barre des menus), tout le
    /// minuteur passe dans une seule aile, du côté libre ; s'il n'y a de place nulle part, l'encoche fermée reste
    /// nue, comme au repos (le minuteur reste dans la page Pomodoro et le menu).
    struct Wings: Equatable {
        var left: CGFloat
        var right: CGFloat
        var single: Bool { left == 0 || right == 0 }
    }

    /// Aile seule : l'anneau et le temps côte à côte, ou « Prête ».
    static func singleWing(waiting: Bool) -> CGFloat { waiting ? 96 : 92 }

    /// Un peu d'air entre l'encoche et les icônes, sinon elles semblent collées.
    static let gap: CGFloat = 10

    /// nil : pas de place, rien ne s'affiche.
    @MainActor static func wings(waiting: Bool) -> Wings? {
        wings(waiting: waiting, left: MenuBarRoom.shared.left, right: MenuBarRoom.shared.right)
    }

    static func wings(waiting: Bool, left: CGFloat, right: CGFloat) -> Wings? {
        let l = left - gap, r = right - gap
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
}

/// Phase en cours : l'arc se vide avec la session.
struct PomodoroMark: View {
    @ObservedObject private var timer = PomodoroTimer.shared

    var body: some View {
        let ready = timer.waiting && !timer.active
        ZStack {
            if !ready { Arc(fraction: timer.fraction, color: timer.phase.color, width: 2) }
            Image(systemName: ready || timer.running ? timer.phase.symbol : "pause.fill")
                .font(.system(size: ready ? 12 : 8, weight: .medium)).foregroundStyle(timer.phase.color)
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

/// Temps restant, ou « Prête ». Aucune animation des chiffres : encoche fermée, elle tournerait à chaque seconde de la session.
struct PomodoroValue: View {
    @ObservedObject private var timer = PomodoroTimer.shared
    @Environment(\.theme) private var theme

    var body: some View {
        let ready = timer.waiting && !timer.active
        Text(ready ? tr("Ready") : timer.clock)
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(ready ? timer.phase.color : timer.running ? theme.text : theme.textSecondary)
            .lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(timer.phase.title)
            .accessibilityValue(ready ? tr("Ready") : timer.running ? timer.clock : "\(timer.clock), \(tr("Paused"))")
            .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Carte de fin de session

/// Ce qui vient de finir, la suite, et les boutons pour la lancer ou la repousser.
struct PomodoroAnnouncementView: View {
    static let wing: CGFloat = 134
    static let extraHeight: CGFloat = 112
    let card: PomodoroCardInfo
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    @ObservedObject private var timer = PomodoroTimer.shared
    @State private var closed = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: Space.m) {
                ring.frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    PomodoroTitle(stage: stage, phase: card.next).font(.nlSection).foregroundStyle(theme.text)
                    Text(card.next.summary(minutes: Int(timer.duration(of: card.next) / 60)))
                        .font(.nlBody).foregroundStyle(theme.textSecondary)
                }
                Spacer(minLength: 0)
                if card.ended == .focus { CycleMarks(timer: timer) }
            }
            HStack(spacing: Space.s) {
                Spacer(minLength: 0)
                ForEach(timer.otherCommands) { c in ActionButton(title: c.title, action: c.action) }
                PomodoroPrimaryButton(timer: timer)
            }
        }
        .lineLimit(1)
        .padding(.leading, 26).padding(.trailing, 24)
        .frame(width: notchWidth + 2 * Self.wing, height: Self.extraHeight)
        .padding(.top, notchHeight)
        // La carte qui s'efface garde ses textes : le minuteur, lui, est déjà passé à la suite.
        .allowsHitTesting(timer.waiting)
        .onAppear { withAnimation(theme.motion.arrive) { closed = true } }
    }

    private var stage: PomodoroStage { timer.waiting ? timer.stage : .ended(card.ended) }

    /// L'arc de la session se ferme une fois. En démarrage automatique, il se vide avec les secondes.
    @ViewBuilder private var ring: some View {
        if case .starting(_, let at) = stage {
            Countdown(to: at) { n in
                ZStack {
                    Arc(fraction: Double(n) / PomodoroTimer.autoStartDelay, color: card.next.color, width: 3)
                        .animation(theme.motion.gauge, value: n)
                    Text("\(n)").font(.system(size: 17).monospacedDigit()).foregroundStyle(theme.text)
                }
            }
            .accessibilityHidden(true)
        } else {
            ZStack {
                Arc(fraction: closed || theme.motion.reduced ? 1 : 0.8, color: card.next.color, width: 3)
                Image(systemName: card.next.symbol).font(.system(size: 16)).foregroundStyle(card.next.color)
            }
            .accessibilityHidden(true)
        }
    }
}
