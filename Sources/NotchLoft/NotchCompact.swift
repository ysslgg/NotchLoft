import AgentBridge
import SwiftUI

/// Ce que montre l'encoche fermée de part et d'autre de la caméra : les agents, le Pomodoro, ou les deux.
/// Une valeur pure : ce qu'il y a à dire et la place libre donnent les cases de chaque aile.
struct NotchCompact: Equatable {
    enum Cell: Equatable, Identifiable {
        /// L'anneau d'un agent. `signOnly` : faute de seconde aile, le signe de son état prend la place de son icône.
        case agent(AgentBadge, signOnly: Bool)
        /// Le signe d'un état, seul dans l'autre aile.
        case notice(AgentBadge)
        case pomodoroMark, pomodoroValue

        var id: String {
            switch self {
            case .agent(let b, _): b.provider.rawValue
            case .notice(let b): "notice." + b.provider.rawValue
            case .pomodoroMark: "pomodoro"
            case .pomodoroValue: "pomodoro.value"
            }
        }

        var isAgent: Bool {
            switch self {
            case .agent, .notice: true
            case .pomodoroMark, .pomodoroValue: false
            }
        }
    }

    struct Side: Equatable {
        var cells: [Cell] = []
        var width: CGFloat = 0
        var agents: [Cell] { cells.filter(\.isAgent) }
        var others: [Cell] { cells.filter { !$0.isAgent } }
    }

    var left = Side()
    var right = Side()

    var hasAgents: Bool { !(left.agents.isEmpty && right.agents.isEmpty) }
    /// Ailes inégales : la forme se décale pour que la caméra reste à sa place.
    var shift: CGFloat { (right.width - left.width) / 2 }

    func size(_ g: NotchGeometry) -> CGSize { CGSize(width: g.notchWidth + left.width + right.width, height: g.notchHeight) }

    // MARK: Place

    static let ring: CGFloat = 20
    static let spacing: CGFloat = 8
    /// Aile de `n` anneaux : 40 pt pour un, 68 pour deux.
    static func wing(_ n: Int) -> CGFloat { n == 0 ? 0 : 12 + CGFloat(n) * (ring + spacing) }

    /// `pomodoro` : nil sans minuteur, sinon vrai quand la session suivante attend. nil en retour : rien à dire, ou nulle part où le dire.
    static func layout(agents: AgentNotchState, pomodoro: Bool?, left: CGFloat, right: CGFloat) -> NotchCompact? {
        guard let waiting = pomodoro else { return agentsOnly(agents, left: left, right: right) }
        guard let lead = agents.lead else { return pomodoroOnly(waiting, left: left, right: right) }
        let l = left - PomodoroCompact.gap, r = right - PomodoroCompact.gap
        let value = Side(cells: [.pomodoroValue], width: PomodoroCompact.wing(waiting: waiting))
        // Le temps garde son aile : l'état d'un agent tient alors dans son anneau.
        for badges in [agents.badges, [lead]] where l >= wing(badges.count + 1) && r >= value.width {
            return NotchCompact(left: Side(cells: badges.map(compactCell) + [.pomodoroMark], width: wing(badges.count + 1)), right: value)
        }
        let one = Side(cells: [compactCell(lead), .pomodoroMark, .pomodoroValue], width: PomodoroCompact.singleWing(waiting: waiting) + ring + spacing)
        if max(l, r) >= one.width { return l >= r ? NotchCompact(left: one) : NotchCompact(right: one) }
        // Trop étroit pour les deux : un agent qui a besoin de l'utilisateur passe devant, sinon le minuteur.
        let agent = agentsOnly(agents, left: left, right: right), timer = pomodoroOnly(waiting, left: left, right: right)
        return lead.sign <= .failure ? agent ?? timer : timer ?? agent
    }

    /// Au travail, une seule aile. Dès qu'il y a quelque chose à dire, la seconde s'ouvre.
    private static func agentsOnly(_ agents: AgentNotchState, left: CGFloat, right: CGFloat) -> NotchCompact? {
        guard let lead = agents.lead else { return nil }
        let l = left - PomodoroCompact.gap, r = right - PomodoroCompact.gap
        let rings = Side(cells: agents.badges.map { .agent($0, signOnly: false) }, width: wing(agents.badges.count))
        let notices = Side(cells: agents.notices.map { .notice($0) }, width: wing(agents.notices.count))
        if l >= rings.width, r >= notices.width { return NotchCompact(left: rings, right: notices) }
        // Une seule aile possible, du côté le plus libre : tous les agents, sinon le plus pressant.
        for badges in [agents.badges, [lead]] where max(l, r) >= wing(badges.count) {
            let side = Side(cells: badges.map(compactCell), width: wing(badges.count))
            return l >= r ? NotchCompact(left: side) : NotchCompact(right: side)
        }
        return nil
    }

    private static func pomodoroOnly(_ waiting: Bool, left: CGFloat, right: CGFloat) -> NotchCompact? {
        PomodoroCompact.wings(waiting: waiting, left: left, right: right).map { w in
            NotchCompact(left: Side(cells: w.left == 0 ? [] : w.right == 0 ? [.pomodoroMark, .pomodoroValue] : [.pomodoroMark], width: w.left),
                         right: Side(cells: w.right == 0 ? [] : w.left == 0 ? [.pomodoroMark, .pomodoroValue] : [.pomodoroValue], width: w.right))
        }
    }

    private static func compactCell(_ b: AgentBadge) -> Cell { .agent(b, signOnly: b.sign.isNotice) }

    /// Ce que l'encoche fermée affiche en ce moment. Lu par la vue, qui observe chacune de ces sources, et par le suivi de la souris.
    @MainActor static var current: NotchCompact? {
        let s = Settings.shared, p = PomodoroTimer.shared, room = MenuBarRoom.shared
        return layout(agents: s.enableAgents && s.agentsInNotch ? AgentActivity.shared.notch : AgentNotchState(),
                      pomodoro: s.enablePomodoro && (p.active || p.waiting) ? p.waiting : nil, left: room.left, right: room.right)
    }

    /// Quelque chose est à montrer, que la place le permette ou non : la place doit être suivie.
    @MainActor static var isWanted: Bool {
        let s = Settings.shared, p = PomodoroTimer.shared
        return s.enablePomodoro && (p.active || p.waiting) || s.enableAgents && s.agentsInNotch && !AgentActivity.shared.notch.badges.isEmpty
    }

    // MARK: Souris

    /// Zones qui parlent des agents, caméra exclue : elle garde son rôle, ouvrir l'encoche.
    func agentZones(around notch: CGRect) -> [CGRect] { zones(around: notch).filter(\.agent).map(\.rect) }

    /// Zones du minuteur seul.
    func timerZones(around notch: CGRect) -> [CGRect] { zones(around: notch).filter { !$0.agent }.map(\.rect) }

    private func zones(around notch: CGRect) -> [(agent: Bool, rect: CGRect)] {
        [(left, notch.minX - left.width), (right, notch.maxX)].flatMap { side, x -> [(Bool, CGRect)] in
            guard side.width > 0 else { return [] }
            func rect(_ from: CGFloat, _ w: CGFloat) -> CGRect { CGRect(x: x + from, y: notch.minY, width: w, height: notch.height + 4) }
            guard !side.agents.isEmpty else { return [(false, rect(0, side.width))] }
            guard !side.others.isEmpty else { return [(true, rect(0, side.width))] }
            // Les agents sont toujours les premiers de l'aile.
            let w = 6 + CGFloat(side.agents.count) * (Self.ring + Self.spacing)
            return [(true, rect(0, w)), (false, rect(w, side.width - w))]
        }
    }
}

/// La forme noire dessinée quand l'encoche est fermée : seule, élargie par ses indicateurs, une copie, une annonce ou l'aperçu.
/// La vue la dessine, et un fichier qu'on y amène ouvre le dépôt : ce qui se voit est ce qui reçoit.
struct ClosedNotch: Equatable {
    var size: CGSize
    /// Décalage qui garde la caméra à sa place quand les ailes sont inégales.
    var shift: CGFloat = 0

    static func make(_ g: NotchGeometry, announcement: CGSize?, flash: Bool, preview: CGSize?, compact: NotchCompact?) -> ClosedNotch {
        if let s = announcement ?? preview { return ClosedNotch(size: s) }
        if flash { return ClosedNotch(size: CGSize(width: g.notchWidth + 2 * CopyFlash.wing, height: g.notchHeight)) }
        if let c = compact { return ClosedNotch(size: c.size(g), shift: c.shift) }
        return ClosedNotch(size: CGSize(width: g.notchWidth, height: g.notchHeight))
    }

    /// À l'écran, collée en haut, avec un peu de tolérance au bord.
    func rect(in screen: CGRect) -> CGRect {
        CGRect(x: screen.midX - size.width / 2 + shift, y: screen.maxY - size.height, width: size.width, height: size.height + 4)
    }
}

// MARK: - Dessin

struct NotchCompactView: View {
    let layout: NotchCompact
    let geometry: NotchGeometry
    let openAgents: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            side(layout.left, nudge: 2)
            Spacer(minLength: geometry.notchWidth)
            side(layout.right, nudge: -2)
        }
        .frame(width: layout.size(geometry).width, height: geometry.notchHeight)
        .accessibilityElement(children: .contain)
    }

    /// Toutes les cases d'une aile, dans l'ordre. Avec un agent, elles se rapprochent un peu de la caméra : le coin de l'encoche est arrondi.
    @ViewBuilder private func side(_ s: NotchCompact.Side, nudge: CGFloat) -> some View {
        if s.width > 0 {
            HStack(spacing: layout.hasAgents ? NotchCompact.spacing : 7) {
                if !s.agents.isEmpty {
                    Button(action: openAgents) {
                        HStack(spacing: NotchCompact.spacing) {
                            ForEach(s.agents) { c in
                                cell(c).frame(width: NotchCompact.ring, height: NotchCompact.ring).transition(theme.motion.noticeSwap)
                            }
                        }
                        // Toute la hauteur de l'aile répond au clic, pas seulement les anneaux.
                        .padding(.horizontal, 10).frame(height: geometry.notchHeight)
                        .contentShape(Rectangle())
                        .padding(.horizontal, -10)
                    }
                    .buttonStyle(ThemedPressStyle())
                    .accessibilityHidden(s != spokenSide)
                    .accessibilityLabel(tr("AI agents"))
                    .accessibilityValue(spoken)
                    .accessibilityHint(tr("Opens the AI agents page"))
                    .transition(theme.motion.noticeSwap)
                }
                ForEach(s.others) { c in cell(c).transition(theme.motion.noticeSwap) }
            }
            .offset(x: layout.hasAgents ? nudge : 0)
            .frame(width: s.width)
            .transition(theme.motion.noticeSwap)
        }
    }

    /// Un seul élément pour VoiceOver, même quand les agents occupent les deux ailes.
    private var spokenSide: NotchCompact.Side { layout.left.agents.isEmpty ? layout.right : layout.left }

    private var spoken: String {
        spokenSide.agents.compactMap { c in
            if case .agent(let b, _) = c { tr("%@: %@", b.provider.name, AgentText.spoken(b.sign)) } else { nil }
        }.joined(separator: ". ")
    }

    @ViewBuilder private func cell(_ c: NotchCompact.Cell) -> some View {
        switch c {
        case .agent(let b, let signOnly): AgentRing(provider: b.provider, sign: b.sign, signOnly: signOnly)
        case .notice(let b): AgentSignView(sign: b.sign, size: 13).id(b.sign).transition(theme.motion.noticeSwap)
        case .pomodoroMark: PomodoroMark()
        case .pomodoroValue: PomodoroValue()
        }
    }
}
