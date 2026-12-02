import SwiftUI

// Animations communes à toute l'app : apparition en cascade à l'ouverture de l'encoche, transition entre
// onglets, entrée et sortie des cartes.

private struct NotchOpenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// L'encoche est ouverte (vrai hors de l'encoche : bibliothèque, collage rapide…).
    var notchOpen: Bool {
        get { self[NotchOpenKey.self] }
        set { self[NotchOpenKey.self] = newValue }
    }
}

/// Apparition en cascade : chaque élément glisse un peu vers le haut en s'affichant, un court instant
/// après le précédent, quand l'encoche s'ouvre.
private struct NotchAppear: ViewModifier {
    let index: Int
    @Environment(\.notchOpen) private var open

    func body(content: Content) -> some View {
        content
            .offset(y: open ? 0 : 10)
            .opacity(open ? 1 : 0)
            .animation(open ? .spring(response: 0.42, dampingFraction: 0.8).delay(0.05 + 0.035 * Double(min(index, 10)))
                            : .easeOut(duration: 0.08),
                       value: open)
    }
}

extension View {
    func notchAppear(_ index: Int) -> some View { modifier(NotchAppear(index: index)) }
}

extension AnyTransition {
    /// Changement d'onglet : la nouvelle page glisse légèrement en apparaissant.
    static var notchPage: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)).combined(with: .scale(scale: 0.985, anchor: .top)),
                    removal: .opacity)
    }

    /// Carte qui arrive ou s'en va (presse-papiers, étendoir, dépôt).
    static var card: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity).combined(with: .offset(x: -20)),
                    removal: .scale(scale: 0.6).combined(with: .opacity))
    }
}
