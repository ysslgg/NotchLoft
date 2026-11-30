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

    func show(_ text: String, at frame: CGRect, owner id: UUID) {
        pending?.cancel()
        owner = id
        // Court délai : pas d'étiquette qui clignote quand la souris ne fait que passer.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.owner == id else { return }
            self.anchor = frame
            self.text = text
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (self.text == nil ? 0.35 : 0.05), execute: work)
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
    @ObservedObject private var mouse = MouseHub.shared
    @State private var id = UUID()
    @State private var inside = false

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onChange(of: mouse.location) { _, p in
                    let frame = g.frame(in: .global)
                    let now = frame.contains(p)
                    guard now != inside else { return }
                    inside = now
                    if now { HoverLabelHub.shared.show(text, at: frame, owner: id) }
                    else { HoverLabelHub.shared.hide(owner: id) }
                }
                .onDisappear { HoverLabelHub.shared.hide(owner: id) }
        }
        .allowsHitTesting(false)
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

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let text = hub.text {
                let w = min(260, CGFloat(text.count) * 6.4 + 22)
                let x = min(max(hub.anchor.midX, w / 2 + 6), windowWidth - w / 2 - 6)
                Text(text)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Color(white: 0.16)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
                    .position(x: x, y: hub.anchor.maxY + 17)
                    .transition(.opacity)
                    .id(text)
            }
        }
        .animation(.easeOut(duration: 0.12), value: hub.text)
        .allowsHitTesting(false)
    }
}
