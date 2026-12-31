import AgentBridge
import AppKit
import SwiftUI

// Les signes des agents, partagés par l'encoche fermée, l'aperçu et la page. Une forme par état : la couleur confirme,
// elle n'est jamais seule à parler.

extension AgentSign {
    func color(_ t: Theme) -> Color {
        switch self {
        case .permission, .answer: Palette.amber
        case .failure: Palette.coral
        case .finished: Palette.mint
        case .working: t.accent
        case .background, .interrupted, .unknown, .idle: t.textSecondary
        }
    }
}

struct AgentIcon: View {
    let provider: AgentProviderID
    var size: CGFloat = 15
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: provider == .claudeCode ? "asterisk" : "chevron.left.forwardslash.chevron.right")
            // Le symbole de Codex est plus large : un peu réduit, il pèse autant que l'autre.
            .font(.system(size: provider == .claudeCode ? size : size * 0.86, weight: .semibold))
            .foregroundStyle(theme.text)
            .accessibilityHidden(true)
    }
}

/// Le signe d'un état, sans l'agent.
struct AgentSignView: View {
    let sign: AgentSign
    var size: CGFloat = 13
    @Environment(\.theme) private var theme

    var body: some View {
        let c = sign.color(theme)
        Group {
            switch sign {
            case .permission: symbol("hand.raised.fill", 1)
            case .answer: symbol("text.bubble.fill", 0.92)
            case .failure: symbol("exclamationmark.triangle.fill", 0.95)
            case .finished: symbol("checkmark", 0.95, .bold)
            case .interrupted: symbol("stop.fill", 0.8)
            case .working: ActivityRing(sign: .working).frame(width: size, height: size)
            case .background: Circle().fill(c).frame(width: size * 0.36, height: size * 0.36)
            case .unknown:
                symbol("questionmark", 0.62, .bold).frame(width: size * 1.2, height: size * 1.2)
                    .overlay(Circle().stroke(c, style: StrokeStyle(lineWidth: 1.2, dash: [2, 2.1])))
            case .idle: Circle().stroke(c.opacity(0.7), lineWidth: 1.2).frame(width: size * 0.5, height: size * 0.5)
            }
        }
        .foregroundStyle(c)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String, _ scale: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        Image(systemName: name).font(.system(size: size * scale, weight: weight))
    }
}

/// L'anneau d'un agent dans l'encoche fermée. Au travail, une traînée de lumière en fait le tour : rien ne se remplit, donc
/// rien ne laisse croire à une progression, contrairement à l'arc du Pomodoro qui part toujours du haut.
struct AgentRing: View {
    let provider: AgentProviderID
    let sign: AgentSign
    var signOnly = false
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            ActivityRing(sign: sign)
            if signOnly {
                AgentSignView(sign: sign, size: 9).id(sign).transition(theme.motion.noticeSwap)
            } else {
                AgentIcon(provider: provider, size: 9.5).opacity(sign == .background ? 0.65 : 1).transition(theme.motion.noticeSwap)
            }
        }
        // Quand l'aile s'élargit, le signe qui arrive suit son anneau au lieu de l'attendre à sa place finale.
        .geometryGroup()
    }
}

/// Pont vers l'anneau dessiné par Core Animation.
struct ActivityRing: NSViewRepresentable {
    let sign: AgentSign
    @Environment(\.theme) private var theme

    func makeNSView(context: Context) -> ActivityRingView { ActivityRingView(Self.look(sign, theme)) }
    func updateNSView(_ view: ActivityRingView, context: Context) { view.show(Self.look(sign, theme)) }

    static func look(_ sign: AgentSign, _ theme: Theme) -> ActivityRingView.Look {
        let mode: ActivityRingView.Mode = switch sign {
        case .working: theme.motion.reduced ? .still : .turning
        case .background, .idle: .quiet
        case .unknown: .dashed
        default: .still
        }
        return .init(mode: mode, color: sign.color(theme), track: theme.track, animated: !theme.motion.reduced)
    }
}

/// Le mouvement est confié au serveur de rendu : pendant que l'anneau tourne, l'app ne calcule aucune image.
/// Hors d'une fenêtre, ou sous une autre qui la couvre, il n'y a plus d'animation du tout.
final class ActivityRingView: NSView {
    enum Mode { case turning, still, dashed, quiet }

    struct Look: Equatable {
        var mode: Mode
        var color: Color
        var track: Color
        /// Faux avec les animations réduites : chaque état s'affiche d'un coup.
        var animated: Bool
    }

    /// Un tour lent, en peu de pas. macOS recompose l'écran à chaque pas, et un agent peut travailler des heures : le coût
    /// suit le nombre d'images, pas la vitesse. Douze par seconde tombent juste à 60 comme à 120 Hz, et chaque pas avance
    /// de l'épaisseur du trait : la traînée glisse au lieu de sauter.
    static let period: CFTimeInterval = 2.5
    static let steps = 30
    static let lineWidth: CGFloat = 1.8
    private static let key = "turn"
    /// Part du cercle déjà couverte par la traînée quand elle se referme en anneau.
    private static let trail: CGFloat = 0.55

    private(set) var look: Look
    private let track = CAShapeLayer()
    private let ring = CAShapeLayer()
    private let comet = CALayer()
    private var trailColor: NSColor?
    /// La fenêtre est entièrement couverte, ou l'écran éteint.
    private var covered = false

    var isTurning: Bool { turn != nil }
    var turn: CAAnimation? { comet.animation(forKey: Self.key) }
    /// La traînée est bien une seule image, sans calque à recomposer.
    var isFlat: Bool { comet.contents != nil && comet.mask == nil && (comet.sublayers ?? []).isEmpty }

    init(_ look: Look) {
        self.look = look
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        for l in [track, ring] {
            l.fillColor = nil
            l.lineWidth = Self.lineWidth
        }
        [track, comet, ring].forEach { layer?.addSublayer($0) }
        draw(animated: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ new: Look) {
        guard new != look else { return }
        let old = look
        look = new
        let animated = new.animated && window != nil
        draw(animated: animated)
        // La traînée se referme en un anneau plein, à partir de l'endroit où elle se trouve.
        if animated, old.mode == .turning, new.mode == .still { closeRing() }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = bounds, w = Self.lineWidth
        // SwiftUI renverse l'axe vertical des vues qu'il accueille : sans cela, l'anneau tournerait à l'envers.
        layer?.sublayerTransform = layer?.contentsAreFlipped() == true ? CATransform3DMakeScale(1, -1, 1) : CATransform3DIdentity
        let circle = CGPath(ellipseIn: b.insetBy(dx: w / 2 + 0.1, dy: w / 2 + 0.1), transform: nil)
        for l in [track, ring] {
            l.frame = b
            l.path = circle
        }
        comet.frame = b
        paintComet()
        CATransaction.commit()
    }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        guard let new else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: new)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibilityChanged()
    }

    @objc private func visibilityChanged() {
        covered = window.map { $0.isVisible && !$0.occlusionState.contains(.visible) } ?? false
        updateTurning()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        for l in [track, ring] { l.contentsScale = scale }
        paintComet()
    }

    /// La traînée est une image peinte une fois : le serveur de rendu n'a qu'à la faire tourner, sans dégradé ni masque à
    /// recalculer. Une fois et demie la densité de l'écran, pour rester nette une fois inclinée.
    private func paintComet() {
        let scale = (window?.backingScaleFactor ?? 2) * 1.5, side = min(bounds.width, bounds.height), w = Self.lineWidth
        let px = Int((side * scale).rounded(.up)), space = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let color = trailColor, px > 0, let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        c.scaleBy(x: scale, y: scale)
        let mid = CGPoint(x: side / 2, y: side / 2), r = side / 2 - w / 2 - 0.1, top = CGFloat.pi / 2
        // La tête est en haut, la traînée la suit : elle s'éteint en remontant le sens de rotation.
        c.setLineWidth(w)
        c.setBlendMode(.copy)
        let steps = 72, arc = 2 * CGFloat.pi * Self.trail / CGFloat(steps)
        for i in (0..<steps).reversed() {
            let a = top + CGFloat(i) * arc
            c.setStrokeColor(color.withAlphaComponent(1 - (CGFloat(i) + 0.5) / CGFloat(steps)).cgColor)
            c.addArc(center: mid, radius: r, startAngle: a, endAngle: a + arc * 1.4, clockwise: false)
            c.strokePath()
        }
        c.setFillColor(color.cgColor)
        c.fillEllipse(in: CGRect(x: mid.x - w / 2, y: mid.y + r - w / 2, width: w, height: w))
        comet.contents = c.makeImage()
        comet.contentsScale = scale
    }

    private func draw(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.28)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        let color = NSColor(look.color)
        let turning = look.mode == .turning, ringed = look.mode == .still || look.mode == .dashed
        track.strokeColor = NSColor(look.track).cgColor
        track.opacity = ringed ? 0 : 1
        // La couleur de la traînée ne change qu'avec l'accent : en s'effaçant, elle garde la sienne.
        if turning {
            trailColor = color
            paintComet()
        }
        comet.opacity = turning ? 1 : 0
        ring.strokeColor = color.cgColor
        ring.lineDashPattern = look.mode == .dashed ? [2.4, 2.6] : nil
        ring.opacity = ringed ? 1 : 0
        CATransaction.commit()
        updateTurning()
    }

    private func updateTurning() {
        guard look.mode == .turning, window != nil, !covered else {
            comet.removeAnimation(forKey: Self.key)
            return
        }
        guard !isTurning else { return }
        // Des pas francs, et non une cadence demandée : entre deux, le serveur de rendu n'a rien à faire.
        let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        a.calculationMode = .discrete
        a.values = (0..<Self.steps).map { -2 * CGFloat.pi * CGFloat($0) / CGFloat(Self.steps) }
        a.keyTimes = (0...Self.steps).map { NSNumber(value: Double($0) / Double(Self.steps)) }
        a.duration = Self.period
        a.repeatCount = .infinity
        // Calé sur l'horloge et non sur l'apparition : l'anneau revient là où il en serait, et deux agents tournent ensemble.
        a.beginTime = 0.001
        comet.add(a, forKey: Self.key)
    }

    private func closeRing() {
        let n = Double(Self.steps), turn = (CACurrentMediaTime().truncatingRemainder(dividingBy: Self.period) / Self.period * n).rounded(.down) / n
        // Le cercle commence à droite et tourne dans l'autre sens : on le retourne pour qu'il parte de la queue de la traînée.
        let a = CABasicAnimation(keyPath: "strokeEnd")
        a.fromValue = Self.trail
        a.toValue = 1
        let t = CATransform3DScale(CATransform3DMakeRotation(.pi / 2 - 2 * .pi * (turn - Self.trail), 0, 0, 1), 1, -1, 1)
        let hold = CABasicAnimation(keyPath: "transform")
        hold.fromValue = t
        hold.toValue = t
        let g = CAAnimationGroup()
        g.animations = [a, hold]
        g.duration = 0.4
        g.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(g, forKey: "close")
    }
}
