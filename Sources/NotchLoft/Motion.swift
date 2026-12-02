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

/// Moment du dernier changement d'onglet : les éléments créés juste après appartiennent à la nouvelle page.
enum PageSwitch {
    static var last = Date.distantPast
    static var recent: Bool { Date().timeIntervalSince(last) < 0.3 }
}

/// Apparition en cascade : chaque élément glisse un peu vers le haut en s'affichant, un court instant
/// après le précédent, quand l'encoche s'ouvre. Au changement d'onglet, seul le contenu de la page
/// (index 2 et plus) refait la cascade : le titre et la rangée d'onglets, communs à toutes les pages,
/// restent en place.
private struct NotchAppear: ViewModifier {
    let index: Int
    @Environment(\.notchOpen) private var open
    @State private var entered: Bool

    init(index: Int) {
        self.index = index
        _entered = State(initialValue: !(index >= 2 && PageSwitch.recent))
    }

    func body(content: Content) -> some View {
        let visible = open && entered
        content
            .offset(y: visible ? 0 : 10)
            .opacity(visible ? 1 : 0)
            .animation(visible ? .spring(response: 0.42, dampingFraction: 0.8).delay(0.05 + 0.035 * Double(min(index, 10)))
                               : .easeOut(duration: 0.08),
                       value: visible)
            .onAppear { if !entered { DispatchQueue.main.async { entered = true } } }
    }
}

extension View {
    func notchAppear(_ index: Int) -> some View { modifier(NotchAppear(index: index)) }
}

extension AnyTransition {
    /// Changement d'onglet : l'ancienne page s'efface vite, la nouvelle apparaît juste après, au même
    /// endroit (sans décalage, pour que le titre et les onglets ne sautent pas). Elles ne se superposent
    /// presque pas, donc on ne voit jamais deux pages mélangées.
    static var notchPage: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.07)),
                    removal: .opacity.animation(.easeIn(duration: 0.09)))
    }

    /// Carte qui arrive ou s'en va (presse-papiers, étendoir, dépôt).
    static var card: AnyTransition {
        .asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity).combined(with: .offset(x: -20)),
                    removal: .scale(scale: 0.6).combined(with: .opacity))
    }
}
