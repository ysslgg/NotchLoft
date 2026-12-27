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

/// Apparition en cascade à l'ouverture de l'encoche : chaque élément glisse un peu vers le haut en s'affichant, un court
/// instant après le précédent. Au changement d'onglet, rien ne se rejoue : la page apparaît en fondu, sur place.
private struct NotchAppear: ViewModifier {
    let index: Int
    @Environment(\.notchOpen) private var open
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .offset(y: open || theme.motion.reduced ? 0 : 10)
            .opacity(open ? 1 : 0)
            .animation(!open || theme.motion.reduced ? .easeOut(duration: 0.08)
                       : .spring(response: 0.42, dampingFraction: 0.8).delay(0.05 + 0.035 * Double(min(index, 10))),
                       value: open)
    }
}

extension View {
    func notchAppear(_ index: Int) -> some View { modifier(NotchAppear(index: index)) }
}

extension AnyTransition {
    /// Changement d'onglet : l'ancienne page s'efface entièrement, puis la nouvelle apparaît au même endroit
    /// (sans décalage). Les onglets, eux, ne bougent pas.
    static func notchPage(_ m: Motion) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(m.pageIn), removal: .opacity.animation(m.pageOut))
    }

    /// Clip qui arrive ou s'en va : simple fondu, une fois sa place faite. Voir `Motion.reflow`.
    static func clip(_ m: Motion) -> AnyTransition {
        .asymmetric(insertion: .opacity.animation(m.reduced ? m.cardIn : m.cardIn.delay(0.18)), removal: .opacity.animation(m.cardOut))
    }
}
