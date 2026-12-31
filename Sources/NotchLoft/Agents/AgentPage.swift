import AgentBridge
import SwiftUI

/// Dimensions de la page et de l'aperçu, calculées avant de les dessiner : l'encoche connaît sa taille avant de s'ouvrir,
/// et ne garde aucune place pour ce qui n'est pas là.
enum AgentPageLayout {
    static let padding: CGFloat = 14
    static let gap: CGFloat = 8
    /// Nom, puis état.
    static let head: CGFloat = 20 + 5 + 16
    static let quotaTitle: CGFloat = 14 + 14
    static let quotaTop: CGFloat = 9
    static let quotaRowGap: CGFloat = 12
    static let sessionRow: CGFloat = 24
    /// Filet et marges au-dessus de la liste des sessions.
    static let listTop: CGFloat = 12 + 1 + 6
    static let note: CGFloat = 10 + 14
    static let emptyHeight: CGFloat = 112
    /// Avec le bouton qui propose de relier un agent.
    static let connectHeight: CGFloat = 156
    /// Au-delà, la liste défile ; la dernière ligne visible, coupée, le laisse deviner.
    static let maxRows = 6
    /// Colonne « nom et état » de l'aperçu avec quotas.
    static let previewState: CGFloat = 178
    /// Plus haute carte que la fenêtre de l'encoche puisse contenir.
    static let maxCard: CGFloat = 372

    static func quotaHeight(_ q: AgentQuotaLine) -> CGFloat {
        switch q.status {
        case .known(_, let r), .exhausted(let r): 15 + 5 + 4 + 5 + 14 + (r == nil ? 0 : 2 + 14)
        case .stale: 15 + 3 + 14
        }
    }

    /// Deux fenêtres par rangée.
    static func quotaRows(_ q: [AgentQuotaLine]) -> [[AgentQuotaLine]] {
        stride(from: 0, to: q.count, by: 2).map { Array(q[$0..<min($0 + 2, q.count)]) }
    }

    /// Carte repliée. `showsMissing` : l'autre agent a des quotas, l'absence des siens doit se lire.
    static func baseHeight(_ c: AgentCard, showsMissing: Bool) -> CGFloat {
        let rows = quotaRows(c.quotas)
        let quotas = rows.isEmpty ? (showsMissing ? quotaTitle : 0)
            : quotaTitle + quotaTop + rows.reduce(0) { $0 + ($1.map(quotaHeight).max() ?? 0) } + CGFloat(rows.count - 1) * quotaRowGap
        return 2 * padding + head + quotas
    }

    static func listHeight(_ c: AgentCard, base: CGFloat) -> CGFloat {
        let all = CGFloat(c.sessions.count) * sessionRow
        let room = min((CGFloat(maxRows) - 0.5) * sessionRow, maxCard - base - listTop)
        return c.sessions.count <= maxRows && all <= maxCard - base - listTop ? all : max(sessionRow * 2.5, room)
    }

    static func cardHeight(_ c: AgentCard, expanded: Bool, showsMissing: Bool) -> CGFloat {
        let base = baseHeight(c, showsMissing: showsMissing)
        return expanded && !c.sessions.isEmpty ? base + listTop + listHeight(c, base: base) : base
    }

    /// Aucun quota nulle part : une seule phrase sous les cartes, au lieu d'une par carte.
    static func showsMissing(_ cards: [AgentCard]) -> Bool { cards.contains { !$0.quotas.isEmpty } }

    static func contentHeight(_ cards: [AgentCard], expanded: Set<AgentProviderID>) -> CGFloat {
        guard !cards.isEmpty else { return emptyHeight }
        let missing = showsMissing(cards)
        return (cards.map { cardHeight($0, expanded: expanded.contains($0.provider), showsMissing: missing) }.max() ?? 0) + (missing ? 0 : note)
    }

    static let top: CGFloat = 10
    static func pageHeight(_ content: CGFloat) -> CGFloat { ToolStyle.chromeHeight + top + content + ToolStyle.bottom }

    // Aperçu
    static func previewSize(_ cards: [AgentCard], _ g: NotchGeometry) -> CGSize {
        let quotas = showsMissing(cards), n = CGFloat(cards.count)
        let row: CGFloat = quotas ? 43 : 20
        return CGSize(width: max(quotas ? 500 : 372, g.notchWidth + 2 * NotchCompact.wing(2)),
                      height: g.notchHeight + 12 + n * row + max(0, n - 1) * (quotas ? 14 : 10) + 18)
    }
}

// MARK: - Page

struct AgentsPage: View {
    let ui: NotchUIState
    @Environment(\.notchOpen) private var open
    /// Comme la page Pomodoro : rien n'existe, donc rien ne tourne, quand l'encoche est fermée.
    @State private var live = false

    var body: some View {
        ZStack {
            if live { AgentsPageContent(ui: ui, activity: .shared, monitor: AgentActivity.shared.monitor) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Changement d'onglet. La fermeture de l'encoche, elle, le signale avant de montrer les indicateurs.
        .onDisappear { if open { AgentActivity.shared.pageSeen() } }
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

struct AgentsPageContent: View {
    @ObservedObject var ui: NotchUIState
    @ObservedObject var activity: AgentActivity
    @ObservedObject var monitor: AgentMonitor
    @FocusState private var focused: AgentProviderID?
    @Environment(\.theme) private var theme

    var body: some View {
        // Les durées sont en minutes : trois relectures par minute suffisent.
        TimelineView(.periodic(from: .now, by: 20)) { t in
            let now = max(t.date, Date()), cards = activity.cards(at: now)
            VStack(spacing: 0) {
                ToolChrome(ui: ui, page: .agents, subtitle: AgentText.summary(cards, now: now)) {
                    RoundButton(symbol: "gearshape", help: tr("AI agent settings")) { MenuPanelController.shared.show(section: .agents) }
                }
                Group {
                    if cards.isEmpty { empty } else { list(cards, now: now) }
                }
                .padding(.top, AgentPageLayout.top)
                .notchAppear(2)
            }
        }
        .onAppear { activity.pageSeen() }
        // Au clavier, la première carte est prête à être dépliée. Au survol, rien ne prend jamais le focus.
        .task(id: ui.keyboard) { if ui.keyboard { focused = activity.cards(at: Date()).first { !$0.sessions.isEmpty }?.provider } }
    }

    @ViewBuilder private var empty: some View {
        if activity.isUnavailable {
            EmptyNote(symbol: "exclamationmark.triangle", title: tr("Activity can't be followed"),
                      detail: tr("Another copy of NotchLoft may be open. Reopen this page to try again."))
                .frame(height: AgentPageLayout.emptyHeight)
        } else if activity.offersConnection {
            EmptyNote(symbol: "sparkle", title: tr("No agent connected"),
                      detail: tr("Connect Claude Code or Codex to see here when they work, and when they need you."),
                      actionTitle: tr("Connect an agent")) { MenuPanelController.shared.show(section: .agents) }
                .frame(height: AgentPageLayout.connectHeight)
        } else {
            EmptyNote(symbol: "sparkle", title: tr("No session"),
                      detail: tr("Claude Code and Codex will appear here when they work."))
                .frame(height: AgentPageLayout.emptyHeight)
        }
    }

    private func list(_ cards: [AgentCard], now: Date) -> some View {
        let missing = AgentPageLayout.showsMissing(cards)
        // Chaque carte a la hauteur de son contenu : celle sans quota ne garde pas un vide pour ressembler à l'autre.
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: AgentPageLayout.gap) {
                ForEach(cards) { c in
                    AgentCardView(card: c, now: now, expanded: activity.expanded.contains(c.provider), showsMissing: missing) { activity.toggle(c.provider) }
                        .focused($focused, equals: c.provider)
                }
            }
            if !missing {
                Text(tr("Quotas unavailable")).font(.nlMeta).foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: 14).padding(.top, 10)
            }
        }
        .padding(.horizontal, ToolStyle.inset)
        .animation(theme.motion.resize, value: activity.expanded)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { k in
            let list = cards.filter { !$0.sessions.isEmpty }.map(\.provider)
            guard let f = focused, let i = list.firstIndex(of: f) else { return .ignored }
            let next = k.key == .leftArrow ? i - 1 : i + 1
            guard list.indices.contains(next) else { return .handled }
            focused = list[next]
            return .handled
        }
    }
}

// MARK: - Carte

struct AgentCardView: View {
    let card: AgentCard
    let now: Date
    let expanded: Bool
    let showsMissing: Bool
    let toggle: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    /// Sans session, il n'y a rien à déplier : la carte n'est pas un bouton.
    private var canExpand: Bool { !card.sessions.isEmpty }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        let base = AgentPageLayout.baseHeight(card, showsMissing: showsMissing)
        VStack(spacing: 0) {
            if canExpand {
                Button(action: toggle) { face(height: base) }
                    .buttonStyle(CardPressStyle())
                    .focusable()
                    .onKeyPress(keys: [.space, .return]) { _ in toggle(); return .handled }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(card.provider.name)
                    .accessibilityValue(spoken + ", " + (expanded ? tr("Expanded") : tr("Collapsed")))
                    .accessibilityHint(expanded ? tr("Hides the sessions") : tr("Shows the sessions"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { toggle() }
            } else {
                face(height: base)
                    .accessibilityElement(children: .ignore)
                    // Tout dans le nom : VoiceOver ne lit pas la valeur d'un élément sans rôle.
                    .accessibilityLabel(card.provider.name + ", " + spoken)
                    .accessibilityAddTraits(.isStaticText)
            }
            if expanded, canExpand {
                AgentSessionList(card: card, now: now, height: AgentPageLayout.listHeight(card, base: base))
                    .transition(.asymmetric(insertion: .opacity.animation(theme.motion.pageIn), removal: .opacity.animation(theme.motion.pageOut)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .background(CardSurface(hover: hover.on && canExpand))
        .clipShape(shape)
        .overlay(CardEdge())
        .contentShape(shape)
        .hoverAlways { hover.on = $0 }
        .animation(theme.motion.hover, value: hover.on)
    }

    private func face(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                AgentIcon(provider: card.provider).frame(width: 18)
                Text(card.provider.name).font(.nlSection).foregroundStyle(theme.text)
                Spacer(minLength: 4)
                // Un signe par session. Dépliée, la liste les montre déjà.
                if !expanded { ForEach(card.sessions.prefix(5)) { AgentSignView(sign: AgentSign($0)) } }
                if canExpand {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.textSecondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
            }
            .frame(height: 20)
            HStack(spacing: 6) {
                if expanded {
                    Text(AgentText.sessions(card.sessions.count)).foregroundStyle(theme.text)
                } else {
                    AgentStatusText(session: card.lead, now: now)
                        .foregroundStyle(card.sign == .working ? theme.text : card.sign.color(theme))
                    Spacer(minLength: 4)
                    if card.sessions.count != 1 { Text(AgentText.sessions(card.sessions.count)).font(.nlMeta).foregroundStyle(theme.textSecondary).fixedSize() }
                }
            }
            .font(.nlBody).frame(height: 16).padding(.top, 5)
            quotas
        }
        .lineLimit(1)
        .padding(AgentPageLayout.padding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .top)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var quotas: some View {
        if !card.quotas.isEmpty || showsMissing {
            HStack {
                Text(card.quotas.isEmpty ? tr("Quotas unavailable") : tr("Quotas used"))
                Spacer(minLength: 4)
                if let r = card.readAt { Text(AgentText.readAt(r, now: now)) }
            }
            .font(.nlMeta).foregroundStyle(theme.textSecondary).frame(height: 14).padding(.top, 14)
        }
        if !card.quotas.isEmpty {
            VStack(spacing: AgentPageLayout.quotaRowGap) {
                ForEach(AgentPageLayout.quotaRows(card.quotas), id: \.first?.id) { row in
                    HStack(alignment: .top, spacing: 18) { ForEach(row) { AgentQuotaView(quota: $0, now: now).frame(maxWidth: .infinity) } }
                }
            }
            .padding(.top, AgentPageLayout.quotaTop)
        }
    }

    private var spoken: String {
        var parts = [card.lead.map { AgentText.status($0, now: now) } ?? tr("Idle"), AgentText.sessions(card.sessions.count)]
        parts += card.quotas.isEmpty ? [tr("Quotas unavailable")] : card.quotas.map { AgentText.spoken($0, readAt: card.readAt, now: now) }
        return parts.joined(separator: ", ")
    }
}

/// Une carte s'éclaircit au survol : à l'appui, elle ne s'efface pas, elle s'assombrit à peine.
private struct CardPressStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(configuration.isPressed ? theme.motion.press : theme.motion.release, value: configuration.isPressed)
    }
}

/// Les sessions d'un agent, celles qui attendent l'utilisateur en tête. Ni nom ni dossier : l'app ne les connaît pas.
private struct AgentSessionList: View {
    let card: AgentCard
    let now: Date
    let height: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(theme.line).frame(height: 1).padding(.bottom, 6)
            ScrollView(.vertical) {
                VStack(spacing: 0) { ForEach(card.sessions) { row($0) } }
            }
            .scrollDisabled(CGFloat(card.sessions.count) * AgentPageLayout.sessionRow <= height)
            .frame(height: height)
        }
        .padding(.horizontal, AgentPageLayout.padding)
        // Le filet se pose dans la marge basse du haut de la carte ; la liste rend la sienne.
        .padding(.top, 12 - AgentPageLayout.padding).padding(.bottom, AgentPageLayout.padding)
    }

    private func row(_ s: AgentSessionSnapshot) -> some View {
        let sign = AgentSign(s)
        return HStack(spacing: 8) {
            AgentSignView(sign: sign, size: 12).frame(width: 18)
            Text(AgentText.detail(s)).font(.nlBody).foregroundStyle(sign.isNotice && sign != .finished ? sign.color(theme) : theme.text)
            Spacer(minLength: 4)
            if let t = AgentText.time(s, now: now) { Text(t).font(.nlMeta).foregroundStyle(theme.textSecondary) }
        }
        .lineLimit(1)
        .frame(height: AgentPageLayout.sessionRow)
        .accessibilityElement(children: .combine)
    }
}

/// Une fenêtre de quota : sa durée et la part utilisée, une jauge, puis ce qui reste. Sans chiffre valable, pas de jauge :
/// vide, elle passerait pour 0 %.
struct AgentQuotaView: View {
    let quota: AgentQuotaLine
    let now: Date
    /// Aperçu : la part restante se déduit, la place manque.
    var short = false
    @Environment(\.theme) private var theme

    private var tight: Bool { (quota.used ?? 0) >= 90 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(AgentText.window(quota.duration)).font(.nlBody).foregroundStyle(quota.used == nil ? theme.textSecondary : theme.text)
                Spacer(minLength: 4)
                Text(value).font(.nlLabel.monospacedDigit()).foregroundStyle(quota.used == nil ? theme.textSecondary : tight ? Palette.coral : theme.text)
            }
            .frame(height: 15)
            if let used = quota.used {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.track)
                        if used > 0 { Capsule().fill(tight ? Palette.coral : theme.accent).frame(width: max(4, g.size.width * CGFloat(used) / 100)) }
                    }
                }
                .frame(height: 4).padding(.vertical, 5)
                VStack(alignment: .leading, spacing: 2) {
                    if !short { Text(tr("%d%% left", 100 - used)).frame(height: 14) }
                    if let r = reset { Text(r).frame(height: 14) } else if short { Text(tr("%d%% left", 100 - used)).frame(height: 14) }
                }
                .font(.nlMeta).foregroundStyle(theme.textSecondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var reset: String? {
        switch quota.status {
        case .known(_, let r), .exhausted(let r): AgentText.reset(r, now: now)
        case .stale: nil
        }
    }

    private var value: String {
        switch quota.status {
        case .known(let u, _): tr("%d%%", u)
        case .exhausted: tr("Used up")
        case .stale: tr("Outdated")
        }
    }
}

// MARK: - Aperçu

/// « Réponse terminée · il y a 8 min ». Sans la place pour la durée, l'état reste entier plutôt que coupé.
private struct AgentStatusText: View {
    let session: AgentSessionSnapshot?
    let now: Date

    var body: some View {
        if let session {
            ViewThatFits(in: .horizontal) {
                Text(AgentText.status(session, now: now)).fixedSize()
                Text(AgentText.state(session))
            }
        } else {
            Text(tr("Idle"))
        }
    }
}

/// Au survol de l'indicateur : une ligne par agent, sans rien à manipuler. Un clic n'importe où ouvre la page.
struct AgentPreview: View {
    let ui: NotchUIState
    @ObservedObject var activity: AgentActivity
    @ObservedObject var monitor: AgentMonitor
    let openAgents: () -> Void
    @Environment(\.theme) private var theme

    /// Seulement les agents dont il y a quelque chose à dire.
    @MainActor static func cards(_ activity: AgentActivity, now: Date) -> [AgentCard] {
        activity.cards(at: now).filter { !$0.sessions.isEmpty || !$0.quotas.isEmpty }
    }

    @MainActor static func size(_ activity: AgentActivity, _ g: NotchGeometry) -> CGSize {
        AgentPageLayout.previewSize(cards(activity, now: Date()), g)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { t in
            let now = max(t.date, Date()), cards = Self.cards(activity, now: now), size = AgentPageLayout.previewSize(cards, ui.geometry)
            let quotas = AgentPageLayout.showsMissing(cards)
            Button(action: openAgents) {
                VStack(spacing: quotas ? 14 : 10) {
                    ForEach(cards) { c in
                        if quotas { full(c, now: now).frame(height: 43, alignment: .top) } else { line(c, now: now).frame(height: 20) }
                    }
                }
                .lineLimit(1)
                .padding(.horizontal, 24).padding(.top, ui.geometry.notchHeight + 12)
                .frame(width: size.width, height: size.height, alignment: .top)
                .contentShape(Rectangle())
            }
            .buttonStyle(ThemedPressStyle())
            // L'indicateur dit déjà la même chose, et l'aperçu ne s'affiche qu'à la souris.
            .accessibilityHidden(true)
        }
    }

    private func state(_ c: AgentCard, now: Date) -> some View {
        HStack(spacing: 6) {
            AgentSignView(sign: c.sign, size: 10)
            AgentStatusText(session: c.lead, now: now).font(.nlMeta)
                .foregroundStyle(c.sign.isNotice ? c.sign.color(theme) : theme.textSecondary)
        }
    }

    private func line(_ c: AgentCard, now: Date) -> some View {
        HStack(spacing: 10) {
            AgentIcon(provider: c.provider, size: 14).frame(width: 18)
            Text(c.provider.name).font(.nlLabel).foregroundStyle(theme.text)
            Spacer(minLength: 8)
            state(c, now: now)
        }
    }

    private func full(_ c: AgentCard, now: Date) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AgentIcon(provider: c.provider).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 4) {
                Text(c.provider.name).font(.nlLabel).foregroundStyle(theme.text)
                state(c, now: now)
            }
            .frame(width: AgentPageLayout.previewState, alignment: .leading)
            if c.quotas.isEmpty {
                Text(tr("Quotas unavailable")).font(.nlMeta).foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
            } else {
                ForEach(c.quotas.prefix(2)) { AgentQuotaView(quota: $0, now: now, short: true).frame(maxWidth: .infinity) }
            }
        }
    }
}
