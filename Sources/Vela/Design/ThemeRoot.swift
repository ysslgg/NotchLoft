import AppKit
import Combine
import SwiftUI

/// Thème en cours, seule source pour toutes les fenêtres. À part de `Settings`, dont chaque changement relance les outils
/// et replace l'encoche : changer de style ne doit toucher que les vues qui lisent le thème.
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore(defaults: .standard, accent: Settings.shared.$accent.eraseToAnyPublisher())

    @Published private(set) var theme: Theme

    private let defaults: UserDefaults
    private let accessibility: @MainActor () -> AccessibilityOptions
    private let hasNativeGlass: Bool
    private var accent = AccentChoice.blue
    private var cancellables = Set<AnyCancellable>()

    /// Choix de l'utilisateur, enregistré tel quel. Lire le thème n'écrit jamais rien.
    private(set) var style: VisualStyle

    init(defaults: UserDefaults, accent: AnyPublisher<AccentChoice, Never>,
         hasNativeGlass: Bool = Theme.systemHasNativeGlass,
         accessibility: @escaping @MainActor () -> AccessibilityOptions = { .current }) {
        self.defaults = defaults
        self.accessibility = accessibility
        self.hasNativeGlass = hasNativeGlass
        style = VisualStyle(stored: defaults.string(forKey: VisualStyle.key))
        theme = .standard
        accent.sink { [weak self] a in
            MainActor.assumeIsolated { self?.accent = a; self?.refresh() }
        }.store(in: &cancellables)
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
            .store(in: &cancellables)
    }

    func select(_ s: VisualStyle) {
        guard s != style else { return }
        style = s
        defaults.set(s.rawValue, forKey: VisualStyle.key)
        refresh()
    }

    private func refresh() {
        let new = Theme(style: style, accent: accent.color, accessibility: accessibility(), hasNativeGlass: hasNativeGlass)
        guard new != theme else { return }
        withAnimation(new.motion.themeChange) { theme = new }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.standard
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Racine de chaque fenêtre : transmet le thème sans jamais reconstruire le contenu, qui garde donc sa saisie, sa
/// sélection et son focus quand le style change.
struct ThemeRoot<Content: View>: View {
    @ObservedObject private var store: ThemeStore
    private let content: Content

    @MainActor init(store: ThemeStore? = nil, @ViewBuilder content: () -> Content) {
        self.store = store ?? .shared
        self.content = content()
    }

    var body: some View { content.environment(\.theme, store.theme) }
}
