import SwiftUI

/// Étiquette au survol (nom du bouton). Les bulles d'aide de macOS (`.help`) ne s'affichent pas dans
/// l'encoche, une fenêtre d'une app jamais au premier plan : on dessine donc la nôtre, sous le bouton.
@MainActor
final class HoverLabelHub: ObservableObject {
    static let shared = HoverLabelHub()
    @Published private(set) var text: String?
    /// Cadre du bouton survolé, dans les coordonnées de la fenêtre (origine en haut à gauche).
    @Published private(set) var anchor: CGRect = .zero
    private var owner: UUID?
    private var pending: DispatchWorkItem?
    private var menuObserver: Any?
    private var still: CGPoint?

    private init() {
        // Un menu qui s'ouvre remplace l'étiquette de son bouton.
        menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { HoverLabelHub.shared.hideAll() }
        }
    }

    func show(_ text: String, at frame: CGRect, owner id: UUID) {
        pending?.cancel()
        owner = id
        // Court délai : pas d'étiquette qui clignote quand la souris ne fait que passer.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.owner == id, !self.isStill else { return }
            self.anchor = frame
            self.text = text
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (self.text == nil ? 0.35 : 0.05), execute: work)
    }

    /// L'encoche s'ouvre sous une souris qui vient de cliquer : le bouton qui tombe dessous n'a pas été
    /// visé, son étiquette attend que la souris bouge.
    func waitForMove() { still = NSEvent.mouseLocation }

    private var isStill: Bool {
        guard let p = still else { return false }
        let now = NSEvent.mouseLocation
        if hypot(now.x - p.x, now.y - p.y) < 4 { return true }
        still = nil
        return false
    }

    func hide(owner id: UUID) {
        guard owner == id else { return }
        hideAll()
    }

    func hideAll() {
        pending?.cancel()
        owner = nil
        text = nil
    }
}

private struct HoverLabelTracker: View {
    let text: String
    @State private var id = UUID()
    @Environment(\.inWindow) private var inWindow

    var body: some View {
        // Dans une vraie fenêtre, la bulle d'aide de macOS suffit.
        if !inWindow { tracker }
    }

    private var tracker: some View {
        HoverTracker { on, frame in
            if on { HoverLabelHub.shared.show(text, at: frame, owner: id) } else { HoverLabelHub.shared.hide(owner: id) }
        }
    }
}

extension View {
    /// Affiche `text` sous la vue quand la souris la survole (dans l'encoche et le collage rapide).
    func hoverLabel(_ text: String) -> some View {
        background(HoverLabelTracker(text: text)).help(text)
    }
}

/// Calque qui dessine l'étiquette ; à poser par-dessus tout le contenu de la fenêtre.
struct HoverLabelOverlay: View {
    @ObservedObject private var hub = HoverLabelHub.shared
    let windowWidth: CGFloat
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let text = hub.text {
                let w = min(260, CGFloat(text.count) * 6.4 + 22)
                let x = min(max(hub.anchor.midX, w / 2 + 6), windowWidth - w / 2 - 6)
                Text(text)
                    .font(.nlMeta)
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Palette.hover))
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
                    .position(x: x, y: hub.anchor.maxY + 17)
                    .transition(.opacity)
                    .id(text)
            }
        }
        .animation(theme.motion.filter, value: hub.text)
        .allowsHitTesting(false)
    }
}
