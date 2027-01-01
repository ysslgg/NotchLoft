import AgentBridge
import AppKit
import Testing
@testable import NotchLoft

private let t0 = AgentScript.t0
private let hour: TimeInterval = 3600

/// Sessions et quotas inventés, à une heure fixe.
private func session(_ p: AgentProviderID, _ phase: AgentPhase, _ id: String = "a", since: Double = -60, background: Int? = nil) -> AgentSessionSnapshot {
    AgentSessionSnapshot(id: AgentSessionKey(provider: p, session: AgentToken(digest: id, provider: p)), phase: phase, since: t0 + since,
                         turnStartedAt: nil, backgroundTasks: background, isEnded: false)
}

private func overview(_ s: AgentSessionSnapshot...) -> AgentOverview { AgentOverview(sessions: s) }

private func report(_ p: AgentProviderID, read: Double = -120, _ w: (hours: Double?, used: Double, reset: Double?)...) -> AgentQuotaState {
    .known(AgentQuotaReport(provider: p, readAt: t0 + read, windows: w.enumerated().map { i, w in
        AgentQuotaWindow(id: "\(i)", duration: w.hours.map { $0 * hour }, percentUsed: w.used, resetsAt: w.reset.map { t0 + $0 })!
    }))
}

private func notch(_ s: AgentSessionSnapshot..., at: Double = 0, seen: Date = .distantPast) -> [AgentBadge] {
    AgentNotchState.make(AgentOverview(sessions: s), at: t0 + at, seenAt: seen).badges
}

private typealias Cell = NotchCompact.Cell
private func badge(_ p: AgentProviderID, _ s: AgentSign) -> AgentBadge { AgentBadge(provider: p, sign: s) }
private let free: CGFloat = 400

@Suite("Agents : ce que montre l'encoche")
struct AgentNotchStateTests {
    @Test("Un signe par état, dans l'ordre d'urgence demandé")
    func signs() {
        #expect(AgentSign(session(.codex, .waitingForPermission)) == .permission)
        #expect(AgentSign(session(.codex, .waitingForAnswer)) == .answer)
        #expect(AgentSign(session(.codex, .failed(.server))) == .failure)
        #expect(AgentSign(session(.codex, .working)) == .working)
        #expect(AgentSign(session(.codex, .working, background: 2)) == .background)
        #expect(AgentSign(session(.codex, .finished)) == .finished)
        #expect(AgentSign(session(.codex, .interrupted)) == .interrupted)
        #expect(AgentSign(session(.codex, .unknown(.silent))) == .unknown)
        #expect(AgentSign(session(.codex, .inactive)) == .idle)
        let order: [AgentSign] = [.permission, .failure, .working, .finished, .unknown, .idle]
        #expect(order == order.sorted())
        #expect(AgentSign.allCases.filter { !$0.isNotice } == [.working, .background, .idle])
    }

    @Test("La coche reste 3 secondes, pas une de plus")
    func check() {
        let s = session(.claudeCode, .finished, since: 0)
        #expect(notch(s, at: 0) == [badge(.claudeCode, .finished)])
        #expect(notch(s, at: 2.9) == [badge(.claudeCode, .finished)])
        #expect(notch(s, at: 3).isEmpty)
        #expect(AgentNotchState.nextChange(overview(s), after: t0) == t0 + 3)
        #expect(AgentNotchState.nextChange(overview(s), after: t0 + 3) == nil, "plus rien à réveiller")
    }

    @Test("Une attente ou un travail restent tant qu'ils durent ; une erreur et un doute s'effacent")
    func lifetimes() {
        for phase in [AgentPhase.waitingForPermission, .waitingForAnswer, .working] {
            #expect(notch(session(.codex, phase, since: -8 * hour)).count == 1)
            #expect(AgentNotchState.nextChange(overview(session(.codex, phase)), after: t0) == nil, "aucun réveil pendant une attente")
        }
        #expect(notch(session(.codex, .failed(.server), since: -299)).count == 1 && notch(session(.codex, .failed(.server), since: -300)).isEmpty)
        #expect(notch(session(.codex, .unknown(.silent), since: -9)).count == 1 && notch(session(.codex, .unknown(.silent), since: -10)).isEmpty)
        #expect(notch(session(.codex, .unknown(.notObserved), since: 0)).isEmpty, "une session ouverte avant NotchLoft n'est pas une alerte")
        #expect(notch(session(.codex, .inactive)).isEmpty)
    }

    @Test("Plusieurs sessions : la plus urgente représente l'agent, le travail passe avant les tâches de fond")
    func priority() {
        let work = session(.claudeCode, .working, "b", since: -300), back = session(.claudeCode, .working, "c", since: -1, background: 1)
        #expect(notch(back, work) == [badge(.claudeCode, .working)])
        #expect(notch(back) == [badge(.claudeCode, .background)])
        #expect(notch(work, session(.claudeCode, .finished, "d", since: 0)) == [badge(.claudeCode, .working)], "jamais « terminé » si une autre travaille")
        #expect(notch(work, session(.claudeCode, .failed(.server), "d")) == [badge(.claudeCode, .failure)])
        #expect(notch(work, session(.claudeCode, .failed(.server), "d"), session(.claudeCode, .waitingForAnswer, "e")) == [badge(.claudeCode, .answer)])
        // Les agents gardent leur ordre, quelle que soit l'urgence.
        #expect(notch(session(.codex, .waitingForPermission), work).map(\.provider) == [.claudeCode, .codex])
    }

    @Test("Une issue vue dans la page n'est plus signalée ; une attente, si")
    func seen() {
        let failed = session(.codex, .failed(.server), since: -60)
        #expect(notch(failed, seen: t0 - 30).isEmpty)
        #expect(notch(failed, seen: t0 - 90).count == 1, "une erreur survenue après reste à voir")
        #expect(notch(session(.codex, .waitingForPermission, since: -60), seen: t0).count == 1)
    }
}

@Suite("Encoche fermée : places et activités")
struct NotchCompactTests {
    private func layout(_ badges: [AgentBadge], pomodoro: Bool? = nil, _ left: CGFloat = free, _ right: CGFloat = free) -> NotchCompact? {
        NotchCompact.layout(agents: AgentNotchState(badges: badges), pomodoro: pomodoro, left: left, right: right)
    }

    private func widths(_ c: NotchCompact?) -> [CGFloat]? { c.map { [$0.left.width, $0.right.width] } }
    private let claude = AgentProviderID.claudeCode, codex = AgentProviderID.codex

    @Test("Au travail, une seule aile ; la seconde s'ouvre dès qu'il y a quelque chose à dire")
    func wings() {
        #expect(widths(layout([badge(claude, .working)])) == [40, 0])
        #expect(widths(layout([badge(codex, .working)])) == [40, 0])
        #expect(widths(layout([badge(claude, .background)])) == [40, 0])
        #expect(widths(layout([badge(claude, .working), badge(codex, .working)])) == [68, 0])
        for sign in AgentSign.allCases where sign.isNotice {
            let c = layout([badge(claude, sign)])
            #expect(widths(c) == [40, 40])
            #expect(c?.left.cells == [.agent(badge(claude, sign), signOnly: false)], "l'agent reste reconnaissable")
            #expect(c?.right.cells == [.notice(badge(claude, sign))])
        }
        // Un agent travaille, l'autre attend : seul l'état à signaler occupe l'autre aile.
        let mixed = layout([badge(claude, .working), badge(codex, .permission)])
        #expect(widths(mixed) == [68, 40] && mixed?.right.cells == [.notice(badge(codex, .permission))])
        // Les deux ont quelque chose à dire : deux signes, dans le même ordre que les agents.
        #expect(layout([badge(claude, .finished), badge(codex, .permission)])?.right.cells
                == [.notice(badge(claude, .finished)), .notice(badge(codex, .permission))])
        #expect(layout([]) == nil)
    }

    @Test("Place d'un seul côté : une aile, où le signe remplace l'icône")
    func narrow() {
        let ask = badge(claude, .permission)
        #expect(layout([ask], 400, 30) == NotchCompact(left: .init(cells: [.agent(ask, signOnly: true)], width: 40)))
        #expect(layout([ask], 30, 400) == NotchCompact(right: .init(cells: [.agent(ask, signOnly: true)], width: 40)))
        #expect(layout([badge(claude, .working)], 30, 400)?.right.cells == [.agent(badge(claude, .working), signOnly: false)])
        // Deux agents, place pour un seul : le plus pressant.
        #expect(layout([badge(claude, .working), badge(codex, .permission)], 55, 0)?.left.cells == [.agent(badge(codex, .permission), signOnly: true)])
        #expect(layout([ask], 49, 49) == nil, "moins que 40 pt et leur marge : l'encoche reste nue")
    }

    @Test("Avec le Pomodoro : le temps garde son aile, l'état de l'agent tient dans son anneau")
    func pomodoro() {
        let work = badge(claude, .working), ask = badge(codex, .permission)
        let c = layout([work], pomodoro: false)
        #expect(widths(c) == [68, 52])
        #expect(c?.left.cells == [.agent(work, signOnly: false), .pomodoroMark] && c?.right.cells == [.pomodoroValue])
        #expect(layout([ask], pomodoro: false)?.left.cells == [.agent(ask, signOnly: true), .pomodoroMark])
        #expect(widths(layout([work, ask], pomodoro: false)) == [96, 52])
        #expect(widths(layout([work], pomodoro: true)) == [68, 66], "« Prête » demande un peu plus de place")
        #expect(widths(layout([work, ask], pomodoro: false, 80, 80)) == [68, 52], "place pour un agent : le plus pressant")
        #expect(layout([work, ask], pomodoro: false, 80, 80)?.left.cells.first == .agent(ask, signOnly: true))
        #expect(widths(layout([work], pomodoro: false, 0, 200)) == [0, 120])
    }

    @Test("Pas la place pour les deux : une demande passe avant le minuteur, un travail non")
    func crowded() {
        #expect(layout([badge(claude, .permission)], pomodoro: false, 0, 105)?.hasAgents == true)
        #expect(layout([badge(claude, .failure)], pomodoro: false, 0, 105)?.hasAgents == true)
        #expect(layout([badge(claude, .working)], pomodoro: false, 0, 105) == layout([], pomodoro: false, 0, 105))
        #expect(layout([badge(claude, .working)], pomodoro: false, 0, 60)?.hasAgents == true, "le minuteur ne tient pas, l'anneau si")
    }

    @Test("Sans agent, le Pomodoro garde exactement ses dimensions d'avant", arguments: [false, true])
    func pomodoroAlone(waiting: Bool) {
        for l in stride(from: CGFloat(0), through: 130, by: 1) {
            for r in stride(from: CGFloat(0), through: 130, by: 1) {
                let old = PomodoroCompact.wings(waiting: waiting, left: l, right: r), new = layout([], pomodoro: waiting, l, r)
                #expect(old.map { [$0.left, $0.right] } == widths(new))
                #expect(new?.shift ?? 0 == PomodoroCompact.shift(old))
            }
        }
    }

    @Test("Un fichier est reçu par toute la forme visible : ailes, annonce, copie, aperçu")
    func dropArea() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), g = NotchGeometry(notchWidth: 185, notchHeight: 32, hasHardwareNotch: true)
        let camera = CGRect(x: 756 - 92.5, y: 950, width: 185, height: 32)
        func area(_ a: CGSize? = nil, _ flash: Bool = false, _ p: CGSize? = nil, _ c: NotchCompact? = nil) -> CGRect {
            ClosedNotch.make(g, announcement: a, flash: flash, preview: p, compact: c).rect(in: screen)
        }
        #expect(area().minX == camera.minX && area().maxX == camera.maxX, "au repos, la caméra seule, comme avant")
        // Chaque aile est couverte jusqu'au bord, et la caméra reste dessous quel que soit le côté.
        for set in [[badge(claude, .working)], [badge(claude, .working), badge(codex, .permission)]] {
            for timer in [nil, false, true] as [Bool?] {
                for (l, r) in [(150, 150), (60, 0), (0, 60), (150, 40)] as [(CGFloat, CGFloat)] {
                    guard let c = layout(set, pomodoro: timer, l, r) else { continue }
                    let z = area(nil, false, nil, c)
                    #expect(abs(z.minX - (camera.minX - c.left.width)) < 0.01 && abs(z.maxX - (camera.maxX + c.right.width)) < 0.01)
                    for zone in c.agentZones(around: camera) + c.timerZones(around: camera) { #expect(z.insetBy(dx: -0.01, dy: -0.01).contains(zone)) }
                }
            }
        }
        let card = CGSize(width: 500, height: 120)
        #expect(area(card).width == 500 && area(nil, false, card).height == 124)
        #expect(area(nil, true).width == 185 + 2 * CopyFlash.wing)
        #expect(area(card, true, nil, layout([badge(claude, .working)], pomodoro: nil, 150, 150)) == area(card), "l'annonce passe devant, comme à l'écran")
    }

    @Test("Jamais par-dessus la barre des menus, et chaque case tient dans son aile")
    func fits() {
        let one = AgentSign.allCases.filter { $0 != .idle }.map { [badge(claude, $0)] }
        let sets = one + [[badge(claude, .working), badge(codex, .permission)], [badge(claude, .finished), badge(codex, .failure)], [badge(claude, .working), badge(codex, .working)]]
        for set in sets {
            for timer in [nil, false, true] as [Bool?] {
                for l in stride(from: CGFloat(0), through: 150, by: 5) {
                    for r in stride(from: CGFloat(0), through: 150, by: 5) {
                        guard let c = layout(set, pomodoro: timer, l, r) else { continue }
                        #expect(c.left.width == 0 || c.left.width + PomodoroCompact.gap <= l)
                        #expect(c.right.width == 0 || c.right.width + PomodoroCompact.gap <= r)
                        for side in [c.left, c.right] {
                            let cells = side.cells.reduce(CGFloat(0)) { $0 + ($1 == .pomodoroMark ? 18 : $1 == .pomodoroValue ? (timer == true ? 34 : 36) : 20) }
                            #expect(cells + CGFloat(max(0, side.cells.count - 1)) * 8 <= side.width || side.cells.isEmpty)
                            #expect(Set(side.cells.map(\.id)).count == side.cells.count)
                        }
                        // Si une place existe pour l'agent seul, quelque chose est montré.
                        #expect(!c.left.cells.isEmpty || !c.right.cells.isEmpty)
                    }
                }
            }
        }
    }

    @Test("Souris : l'indicateur ne touche ni la caméra ni le minuteur")
    func zones() throws {
        let camera = CGRect(x: 600, y: 900, width: 185, height: 32)
        for (set, timer) in [([badge(claude, .working)], nil), ([badge(claude, .permission)], nil), ([badge(claude, .working)], false),
                             ([badge(claude, .working), badge(codex, .permission)], true)] as [([AgentBadge], Bool?)] {
            for room in [(free, free), (CGFloat(0), free), (free, CGFloat(0))] {
                let c = try #require(layout(set, pomodoro: timer, room.0, room.1))
                let agents = c.agentZones(around: camera), timers = c.timerZones(around: camera)
                #expect(!agents.isEmpty && timers.isEmpty == (timer == nil))
                #expect((agents + timers).allSatisfy { !$0.insetBy(dx: 0.5, dy: 0).intersects(camera) })
                #expect(agents.allSatisfy { a in timers.allSatisfy { !a.insetBy(dx: 0.5, dy: 0).intersects($0) } })
                #expect((agents + timers).reduce(0) { $0 + $1.width } == c.left.width + c.right.width)
            }
        }
        #expect(try #require(layout([], pomodoro: true)).agentZones(around: camera).isEmpty)
    }
}

@Suite("Agents : page et aperçu")
struct AgentPageTests {
    private func line(_ hours: Double?, _ used: Double, reset: Double? = 7200, read: Double = -120) -> AgentQuotaLine {
        AgentQuotaLine(AgentQuotaWindow(id: "x", duration: hours.map { $0 * hour }, percentUsed: used, resetsAt: reset.map { t0 + $0 })!, readAt: t0 + read, now: t0)
    }

    private func height(_ o: AgentOverview, _ q: [AgentProviderID: AgentQuotaState] = [:], open: Set<AgentProviderID> = []) -> CGFloat {
        AgentPageLayout.contentHeight(AgentCard.all(o, quotas: q, now: t0), expanded: open)
    }

    @Test("Quota connu, épuisé ou périmé : jamais confondus")
    func quotas() {
        #expect(line(5, 42).status == .known(used: 42, resetsAt: t0 + 7200))
        #expect(line(5, 99.9).used == 99, "pas de « 100 % » avant l'épuisement")
        #expect(line(5, 100).status == .exhausted(resetsAt: t0 + 7200))
        #expect(line(5, 100, reset: -1).status == .stale && line(5, 42, reset: 0).status == .stale)
        #expect(line(5, 42, reset: nil, read: -4 * hour).used == 42)
        #expect(line(5, 42, reset: nil, read: -5 * hour).status == .stale, "sans heure annoncée, un chiffre plus vieux que sa fenêtre ne vaut plus rien")
        #expect(line(nil, 42, reset: nil, read: -25 * hour).status == .stale)
        #expect(line(5, 42, reset: -1).used == nil, "aucun pourcentage quand il est périmé")
    }

    @Test("Les fenêtres sont celles de l'agent, pas « 5 h » en dur")
    func windows() {
        #expect([5, 168, 24, 1, 72, 3, 720].map { AgentText.window($0 * hour) }
                == [tr("%d hours", 5), tr("Week"), tr("Day"), tr("1 hour"), tr("%d days", 3), tr("%d hours", 3), tr("%d days", 30)])
        #expect(AgentText.window(nil) == tr("Current window") && AgentText.window(1800) == "30 min" && AgentText.window(1.5 * hour) == tr("%d h %02d", 1, 30))
    }

    @Test("Version sans quotas Claude : sa carte n'en parle pas, celle de Codex ne change pas")
    func unsupportedQuota() {
        let o = overview(session(.claudeCode, .working), session(.codex, .working, "b")), q = [AgentProviderID.codex: report(.codex, (168, 30, 90_000))]
        let some = AgentCard.all(o, quotas: q, supporting: [.codex], now: t0), every = AgentCard.all(o, quotas: q, supporting: Set(AgentProviderID.allCases), now: t0)
        func h(_ c: AgentCard) -> CGFloat { AgentPageLayout.baseHeight(c, showsMissing: true) }
        #expect(h(some[0]) == 2 * AgentPageLayout.padding + AgentPageLayout.head, "« Quotas non suivis » laisserait croire à un réglage à activer")
        #expect(h(every[0]) > h(some[0]) && h(every[1]) == h(some[1]))
    }

    @Test("Aucun agent, aucun quota : l'état vide")
    func empty() {
        #expect(AgentCard.all(.empty, quotas: [:], now: t0).isEmpty)
        #expect(AgentCard.all(.empty, quotas: [.codex: .unavailable(.signedOut)], now: t0).count == 2, "un quota suivi se voit toujours, même illisible")
        #expect(AgentCard.all(.empty, quotas: [.codex: report(.codex, (5, 10, 60))], now: t0).count == 2)
        #expect(height(.empty) == AgentPageLayout.emptyHeight)
        let apart = AgentCard.all(.empty, quotas: [.codex: report(.codex, (5, 10, 60))], tracked: [], now: t0)
        #expect(apart.allSatisfy { !$0.isTracked }, "sans agent relié, « Inactif » serait une supposition")
    }

    @Test("Les sessions qui attendent l'utilisateur viennent en premier")
    func order() {
        let o = overview(session(.claudeCode, .inactive, "a"), session(.claudeCode, .working, "b", background: 1), session(.claudeCode, .finished, "c"),
                         session(.claudeCode, .working, "d"), session(.claudeCode, .waitingForAnswer, "e"), session(.claudeCode, .unknown(.silent), "f"),
                         session(.claudeCode, .failed(.server), "g"), session(.claudeCode, .waitingForPermission, "h"), session(.codex, .working, "i"))
        let c = AgentCard(.claudeCode, overview: o, quota: nil, now: t0)
        #expect(c.sessions.map(AgentSign.init) == [.permission, .answer, .failure, .working, .background, .finished, .unknown, .idle])
        #expect(c.sign == .permission)
    }

    @Test("Une vieille erreur ne masque pas un travail en cours, mais reste lisible quand tout est calme")
    func lead() {
        let old = session(.codex, .failed(.server), "a", since: -hour)
        #expect(AgentCard(.codex, overview: overview(old, session(.codex, .working, "b")), quota: nil, now: t0).sign == .working)
        #expect(AgentCard(.codex, overview: overview(old, session(.codex, .inactive, "b")), quota: nil, now: t0).sign == .failure)
    }

    @Test("Hauteur : seulement ce qui existe, et toujours dans la fenêtre")
    func heights() {
        let work = overview(session(.claudeCode, .working))
        let both: [AgentProviderID: AgentQuotaState] = [.claudeCode: report(.claudeCode, (5, 42, 7200), (168, 18, 90_000)), .codex: report(.codex, (168, 30, 90_000))]
        #expect(height(work) < height(work, [.codex: both[.codex]!]), "sans quota, la page est plus basse")
        #expect(height(work) == 2 * 14 + 41 + AgentPageLayout.note, "le nom, l'état, une seule phrase pour les quotas absents")
        #expect(height(work, both, open: [.claudeCode]) > height(work, both))
        #expect(height(work, open: [.codex]) == height(work), "rien à déplier : rien ne change")
        // Toutes les tailles possibles, dépliées, avec jusqu'à huit limites et trente sessions.
        for n in [1, 2, 6, 7, 30] {
            for w in 0...8 {
                let o = AgentOverview(sessions: (0..<n).map { session(.claudeCode, .working, "\($0)") })
                let q: AgentQuotaState = .known(AgentQuotaReport(provider: .claudeCode, readAt: t0, windows: (0..<w).map {
                    AgentQuotaWindow(id: "\($0)", duration: 5 * hour, percentUsed: 10, resetsAt: t0 + 60, scope: $0 < 2 ? .shared : .model("\($0)"))! }))
                let page = AgentPageLayout.pageHeight(height(o, [.claudeCode: q], open: [.claudeCode]))
                #expect(page <= NotchGeometry.panelSize.height - 6, "\(n) sessions, \(w) fenêtres : \(page)")
                let card = AgentCard(.claudeCode, overview: o, quota: q, now: t0)
                let list = AgentPageLayout.listHeight(card, base: AgentPageLayout.baseHeight(card, showsMissing: false))
                #expect(list >= min(CGFloat(n), 2.5) * AgentPageLayout.sessionRow, "au moins deux sessions lisibles")
                #expect(n > 6 || w > 2 || list == CGFloat(n) * AgentPageLayout.sessionRow, "six sessions tiennent sans défiler")
            }
        }
    }

    @Test("Durées et heures : courtes, et seulement quand elles sont connues")
    func texts() {
        #expect(AgentText.span(59) == tr("< 1 min") && AgentText.span(60) == "1 min" && AgentText.span(-5) == tr("< 1 min"))
        #expect(AgentText.span(2 * hour + 14 * 60) == tr("%d h %02d", 2, 14) && AgentText.span(2 * hour) == tr("%d h", 2))
        #expect(AgentText.span(49 * hour) == tr("%d d", 2))
        #expect(AgentText.reset(nil, now: t0) == nil)
        #expect(AgentText.time(session(.codex, .inactive), now: t0) == nil && AgentText.time(session(.codex, .unknown(.notObserved)), now: t0) == nil)
        #expect(AgentText.time(session(.codex, .working, since: -240), now: t0) == "4 min")
        #expect(AgentText.time(session(.codex, .finished, since: -240), now: t0) == tr("%@ ago", "4 min"))
        #expect(AgentText.time(session(.codex, .finished, since: -5), now: t0) == tr("just now"))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let noon = utc.startOfDay(for: t0) + 12 * hour
        let today = AgentText.readAt(noon - hour, now: noon, calendar: utc), yesterday = AgentText.readAt(noon - 20 * hour, now: noon, calendar: utc)
        #expect(today.contains("11") && yesterday.contains("16") && yesterday.hasPrefix(tr("yesterday at %@", "")))
        #expect(!AgentText.readAt(noon - 80 * hour, now: noon, calendar: utc).contains(":"), "plus vieux : la date suffit")
    }

    @Test("L'heure de réinitialisation suit le fuseau du Mac, et nomme le jour")
    func resetDates() {
        var paris = Calendar(identifier: .gregorian), tokyo = paris
        paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = paris.startOfDay(for: t0) + 20 * hour
        #expect(AgentText.resetDate(now + hour, now: now, calendar: paris).hasPrefix(tr("today at %@", "")))
        #expect(AgentText.resetDate(now + 9 * hour, now: now, calendar: paris).hasPrefix(tr("tomorrow at %@", "")))
        #expect(AgentText.resetDate(now + hour, now: now, calendar: tokyo) != AgentText.resetDate(now + hour, now: now, calendar: paris))
        let far = AgentText.resetDate(now + 72 * hour, now: now, calendar: paris)
        #expect(far.contains(":") && !far.hasPrefix(tr("today at %@", "")) && !far.hasPrefix(tr("tomorrow at %@", "")))
    }

    @Test("Une limite de Codex n'est jamais annoncée comme celle de ChatGPT ; un modèle garde son nom")
    func scopes() {
        func card(_ p: AgentProviderID, _ s: AgentQuotaScope...) -> AgentCard {
            AgentCard(p, overview: .empty, quota: .known(AgentQuotaReport(provider: p, readAt: t0, windows: s.enumerated().map {
                AgentQuotaWindow(id: "\($0)", duration: nil, percentUsed: 10, resetsAt: nil, period: .week, scope: $1)! })), now: t0)
        }
        #expect(AgentText.scope(card(.claudeCode, .shared)) == tr("%@, all uses", "Claude"))
        #expect(!AgentText.scope(card(.codex, .unconfirmed)).contains("ChatGPT"))
        let c = card(.claudeCode, .shared, .model("Opus"), .shared, .product("Design"))
        #expect(c.mainQuotas.count == 2 && c.otherQuotas.map(\.scope.name) == ["Opus", "Design"])
        #expect(AgentText.spoken(c.otherQuotas[0], readAt: nil, now: t0).hasPrefix("Opus"))
        let many = card(.claudeCode, .model("A"), .model("B"), .model("C"), .model("D"), .model("E"))
        #expect(AgentPageLayout.lines(many).shown.count == 2 && AgentPageLayout.lines(many).hidden == 3, "rien n'est caché sans le dire")
    }

    @Test("Chaque panne a ses mots")
    func problems() {
        let all: [AgentQuotaState.Unavailable] = [.neverRead, .notInstalled, .notTrusted, .signedOut, .notProvided, .offline, .limited, .timedOut, .unknownFormat, .failed]
        #expect(Set(all.map { AgentText.problem($0, .codex) }).count == all.count)
    }

    @Test("Résumé de la page : l'intervention d'abord")
    func summary() {
        func text(_ s: AgentSessionSnapshot...) -> String? { AgentText.summary(AgentCard.all(AgentOverview(sessions: s), quotas: [:], now: t0), now: t0) }
        #expect(text() == nil && text(session(.codex, .inactive)) == nil)
        #expect(text(session(.claudeCode, .working)) == tr("1 agent working"))
        #expect(text(session(.claudeCode, .working), session(.codex, .working)) == tr("%d agents working", 2))
        #expect(text(session(.claudeCode, .working), session(.codex, .waitingForPermission)) == tr("%@ is waiting for you", "Codex"))
        #expect(text(session(.claudeCode, .waitingForAnswer), session(.codex, .waitingForPermission)) == tr("%d agents are waiting for you", 2))
        #expect(text(session(.claudeCode, .working), session(.codex, .failed(.server))) == tr("%@ stopped", "Codex"))
        #expect(text(session(.claudeCode, .finished)) == tr("%@ has replied", "Claude Code"))
        #expect(text(session(.claudeCode, .finished, since: -hour)) == nil, "une réponse d'il y a une heure n'est plus une nouvelle")
    }

    @Test("Chaque état se lit sans la couleur : un mot et une forme propres")
    func words() {
        #expect(Set(AgentSign.allCases.map(AgentText.spoken)).count == AgentSign.allCases.count)
        let failures: [AgentFailure] = [.rateLimit, .authentication, .billing, .server, .invalidRequest, .modelUnavailable, .outputLimit, .lastAttempt, .other]
        #expect(Set(failures.map(AgentText.failure)).count == failures.count)
        #expect(AgentText.spoken(line(5, 100), readAt: t0, now: t0).contains(tr("Used up")))
        #expect(!AgentText.spoken(line(5, 42, reset: -1), readAt: t0, now: t0).contains("42"))
        #expect(AgentText.spoken(line(5, 42), readAt: t0, now: t0).contains("58"))
    }

    @Test("Aucun état n'est coupé, ni dans l'aperçu, ni sur une carte, dans les deux langues")
    func statesFit() {
        func width(_ t: String, _ size: CGFloat) -> CGFloat { (t as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width }
        // Les clés anglaises, telles qu'écrites dans AgentText.
        let states = ["Needs your permission", "Needs your answer", "In the background", "Working", "Reply finished", "Interrupted", "Unknown state",
                      "Idle", "Usage limit reached", "Sign-in needed", "Billing problem", "Service unavailable", "Request refused", "Model unavailable",
                      "Reply too long", "Last attempt failed", "Error"]
        let card: CGFloat = 250, count = width("12 sessions", 11) + 10
        for key in states {
            for text in [key, Localization.fr[key] ?? ""] {
                #expect(!text.isEmpty)
                #expect(width(text, 11) + 16 <= AgentPageLayout.previewState, "aperçu : \(text)")
                #expect(width(text, 12) + count <= card, "carte : \(text)")
            }
        }
        // Les états courants gardent aussi leur durée.
        for text in ["Attend ton accord · 23 h 59", "Attend ta réponse · 23 h 59", "Réponse terminée · à l'instant", "Travaille · 23 h 59"] {
            #expect(width(text, 11) + 16 <= AgentPageLayout.previewState, "\(text) : \(width(text, 11))")
        }
    }

    @Test("Aucun texte de quota n'est coupé, dans les deux langues")
    func quotaTextsFit() {
        func width(_ t: String, _ size: CGFloat) -> CGFloat { (t as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size)]).width }
        // Intérieur d'une carte, puis d'une de ses deux colonnes.
        let card: CGFloat = 249, cell = (card - 18) / 2
        func texts(_ key: String, _ v: String = "") -> [String] { [key, Localization.fr[key] ?? "manque"].map { $0.replacingOccurrences(of: "%@", with: v) } }
        // Avec l'heure de la dernière lecture à côté, dans la même langue.
        let read = texts("yesterday at %@", "20:08").map { width($0, 11) + 8 }
        func check(_ t: [String], _ symbol: CGFloat) {
            for (t, r) in zip(t, read) { #expect(width(t, 11) + symbol + r <= card, "\(t) : \(width(t, 11) + symbol + r)") }
        }
        [texts("%@, all uses", "ChatGPT"), texts("Codex, sharing unclear")].forEach { check($0, 0) }
        [texts("No quota provided"), texts("Offline"), texts("%@ asks to wait", "ChatGPT"), texts("%@: no answer", "ChatGPT"),
         texts("Incompatible format"), texts("Couldn't be read")].forEach { check($0, 18) }
        for t in texts("%@ not recognized, not opened", "Claude Code") + texts("%@ not found", "Claude Code") + texts("Sign in to %@", "Claude Code") { #expect(width(t, 11) + 18 <= card, "\(t)") }
        for t in texts("Period over, refresh") + texts("resets in %@", "23 h 59") + ["mer. 30 sept. à 20:08", "Wed, Sep 30 at 20:08", "aujourd'hui à 20:08"] {
            #expect(width(t, 11) <= cell, "\(t) : \(width(t, 11)) > \(cell)")
        }
        // Aperçu au survol : le nom de la fenêtre et ce qu'il reste, côte à côte.
        let left = texts("%d%% left").map { $0.replacingOccurrences(of: "%d", with: "100").replacingOccurrences(of: "%%", with: "%") }
        for names in [texts("Session"), texts("Week"), ["5 hours", "5 heures"], ["30 min", "30 min"], ["30 days", "30 jours"]] {
            for (n, l) in zip(names, left) { #expect(width(n, 12) + 4 + width(l, 12.5) <= AgentPageLayout.previewCell, "\(n) \(l)") }
        }
        #expect(AgentText.shortWindow(AgentQuotaLine(AgentQuotaWindow(id: "s", duration: 5 * 3600, percentUsed: 82, resetsAt: nil, period: .session, scope: .shared)!, readAt: t0, now: t0)) == tr("Session"))
    }

    @Test("Chaque texte de l'app a sa traduction française")
    func translations() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var keys = Set<String>()
        let call = try Regex(#"\btr\("((?:[^"\\]|\\.)*)""#, as: (Substring, Substring).self)
        for f in files {
            for m in try String(contentsOf: f, encoding: .utf8).matches(of: call) {
                keys.insert(String(m.1).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: "\n"))
            }
        }
        #expect(keys.count > 200)
        #expect(keys.filter { Localization.fr[$0] == nil && !$0.contains("\\(") }.sorted() == [])
    }

    @Test("Les tailles suivent la page ouverte dans l'encoche")
    @MainActor func page() {
        #expect(NotchPage.agents.size.width == NotchPage.system.size.width)
        #expect(NotchPage.agents.size.height == AgentPageLayout.pageHeight(AgentActivity.shared.contentHeight))
        #expect(NotchPage.allCases.last == .agents && NotchPage.allCases.count == 7)
    }
}
