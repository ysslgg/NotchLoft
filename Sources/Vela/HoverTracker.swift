import AppKit
import SwiftUI

/// Position de la souris dans les coordonnées de la fenêtre de l'encoche (origine en haut à gauche).
/// Alimentée par le suivi de souris du contrôleur : `onHover` de SwiftUI reste muet tant que l'app
/// n'est pas active, ce qui est toujours le cas ici (ni Dock, ni fenêtre au premier plan).
@MainActor
final class MouseHub: ObservableObject {
    static let shared = MouseHub()
    @Published var location = CGPoint(x: -10_000, y: -10_000)
}

/// Compare la position de la souris au cadre de la vue. Le cadre compte autant que la souris : une carte qui défile ou qui
/// prend la place d'une autre sous un pointeur immobile est survolée elle aussi.
struct HoverTracker: View {
    /// Survolée ou non, et son cadre dans la fenêtre.
    let onChange: (Bool, CGRect) -> Void
    @ObservedObject private var hub = MouseHub.shared

    var body: some View {
        GeometryReader { g in
            let frame = g.frame(in: .global)
            Color.clear
                .onChange(of: frame.contains(hub.location), initial: true) { old, new in
                    if new || old { onChange(new, frame) }
                }
        }
        .allowsHitTesting(false)
        .onDisappear { onChange(false, .zero) }
    }
}

private struct InWindowKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Vue placée dans une vraie fenêtre (Bibliothèque, tutoriel) : l'app y est active, le survol de SwiftUI fonctionne, et
    /// la position de souris de l'encoche n'y veut rien dire.
    var inWindow: Bool {
        get { self[InWindowKey.self] }
        set { self[InWindowKey.self] = newValue }
    }
}

private struct HoverAlways: ViewModifier {
    let onChange: (Bool) -> Void
    @Environment(\.inWindow) private var inWindow

    func body(content: Content) -> some View {
        if inWindow { content.onHover(perform: onChange) } else { content.background(HoverTracker { on, _ in onChange(on) }) }
    }
}

extension View {
    func hoverAlways(_ onChange: @escaping (Bool) -> Void) -> some View { modifier(HoverAlways(onChange: onChange)) }
}
