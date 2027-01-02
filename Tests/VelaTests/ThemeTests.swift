import AppKit
import Combine
import SwiftUI
import Testing
@testable import Vela

/// Préférences jetables : jamais celles de l'app installée.
private func scratchDefaults() -> UserDefaults {
    let name = testDefaultsName()
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@MainActor
private func store(_ d: UserDefaults, accent: AnyPublisher<AccentChoice, Never> = Just(.blue).eraseToAnyPublisher(),
                   nativeGlass: Bool = true, _ a: AccessibilityOptions = .init()) -> ThemeStore {
    ThemeStore(defaults: d, accent: accent, hasNativeGlass: nativeGlass, accessibility: { a })
}

private func luminance(_ c: Color) -> Double {
    let s = NSColor(c).usingColorSpace(.sRGB)!
    func lin(_ v: CGFloat) -> Double { v <= 0.04045 ? Double(v) / 12.92 : pow((Double(v) + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(s.redComponent) + 0.7152 * lin(s.greenComponent) + 0.0722 * lin(s.blueComponent)
}

private func contrast(_ a: Color, _ b: Color) -> Double {
    let x = luminance(a), y = luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

/// `top` à l'opacité `alpha` sur `bottom`.
private func blend(_ top: Color, _ alpha: Double, over bottom: Color) -> Color {
    let t = NSColor(top).usingColorSpace(.sRGB)!, b = NSColor(bottom).usingColorSpace(.sRGB)!
    func m(_ x: CGFloat, _ y: CGFloat) -> Double { Double(x) * alpha + Double(y) * (1 - alpha) }
    return Color(.sRGB, red: m(t.redComponent, b.redComponent), green: m(t.greenComponent, b.greenComponent),
                 blue: m(t.blueComponent, b.blueComponent))
}

@MainActor
@Suite("Thèmes")
struct ThemeTests {
    @Test("Sans préférence, ou avec une valeur inconnue : Premium Minimal, et rien n'est écrit", arguments: [nil, "aurora", ""])
    func fallback(stored: String?) {
        let d = scratchDefaults()
        if let stored { d.set(stored, forKey: VisualStyle.key) }
        #expect(store(d).theme.style == .minimal)
        #expect(d.string(forKey: VisualStyle.key) == stored)
    }

    @Test("Le choix est retrouvé après relance")
    func persistence() {
        let d = scratchDefaults()
        store(d).select(.glass)
        #expect(store(d).theme.style == .glass)
        store(d).select(.minimal)
        #expect(store(d).theme.style == .minimal)
    }

    @Test("Changer de style n'écrit que visualStyle : la couleur et les autres réglages restent")
    func otherPreferencesUntouched() {
        let d = scratchDefaults()
        d.set("orange", forKey: "accent"); d.set("fr", forKey: "language"); d.set(50, forKey: "clipMaxMB")
        let s = store(d, accent: Just(.orange).eraseToAnyPublisher())
        s.select(.glass)
        #expect(d.string(forKey: "accent") == "orange")
        #expect(d.string(forKey: "language") == "fr")
        #expect(d.integer(forKey: "clipMaxMB") == 50)
        #expect(s.theme.accent == AccentChoice.orange.color)
    }

    @Test("Transparence réduite et macOS sans verre changent le rendu, pas le choix")
    func constraintsKeepChoice() {
        let d = scratchDefaults()
        d.set("glass", forKey: VisualStyle.key)
        #expect(store(d).theme.floating == .nativeGlass)
        #expect(store(d, nativeGlass: false).theme.floating == .material)
        #expect(store(d, .init(reduceTransparency: true)).theme.floating == .opaqueGlass)
        #expect(store(d, .init(reduceTransparency: true)).style == .glass)
        #expect(d.string(forKey: VisualStyle.key) == "glass")
    }

    @Test("Resélectionner le même style ne republie rien")
    func noRedundantUpdate() {
        let s = store(scratchDefaults())
        var n = 0
        let c = s.objectWillChange.sink { n += 1 }
        s.select(.minimal)
        #expect(n == 0)
        s.select(.glass)
        #expect(n == 1)
        c.cancel()
    }

    @Test("La couleur suit le réglage à chaud")
    func accentFollows() {
        let accent = CurrentValueSubject<AccentChoice, Never>(.blue)
        let s = store(scratchDefaults(), accent: accent.eraseToAnyPublisher())
        accent.send(.lavender)
        #expect(s.theme.accent == Palette.lavender)
    }

    @Test("Bleu par défaut, anciennes couleurs toujours reconnues, lavande ajoutée")
    func accents() {
        #expect(["violet", "pink", "blue", "green", "orange", "white", "lavender"].allSatisfy { AccentChoice(rawValue: $0) != nil })
        #expect(Theme.standard.accent == AccentChoice.blue.color)
    }

    @Test("Animations réduites : aucun déplacement, fondus de 80 ms au plus")
    func reducedMotion() {
        let m = Motion(reduced: true)
        #expect(m.slide == nil && m.resize == nil && m.themeChange == nil && m.unlessReduced(.default) == nil)
        #expect(m.pageOut == .easeOut(duration: Motion.pageGap))
        #expect(m.pageIn == .easeOut(duration: 0.08).delay(Motion.pageGap))
        #expect(Motion(reduced: false).slide != nil)
    }

    @Test("Animations réduites : l'ouverture ne s'échelonne plus, les fondus AppKit restent courts")
    func reducedCascade() {
        let m = Motion(reduced: true)
        #expect((0..<4).allSatisfy { m.cascade($0) == m.contentOut })
        #expect(m.seconds(0.14) <= 0.08 && m.seconds(0.05) == 0.05)
        #expect(Motion(reduced: false).cascade(0) != Motion(reduced: false).cascade(2))
        #expect(Motion(reduced: false).seconds(0.14) == 0.14)
    }

    @Test("Contraste augmenté : la piste des jauges se détache du fond (3:1)")
    func trackContrast() {
        for style in VisualStyle.allCases {
            let strong = Theme(style: style, accent: Palette.lavender, accessibility: .init(increaseContrast: true), hasNativeGlass: true)
            #expect(contrast(mix(.white, over: Palette.notch, 0.4), Palette.notch) >= 3)
            #expect(strong.track == Color.white.opacity(0.4))
            #expect(strong.track != Theme(style: style, accent: Palette.lavender, accessibility: .init(), hasNativeGlass: true).track)
        }
    }

    @Test("Contraste d'au moins 4,5 pour chaque couleur, dans les deux styles", arguments: AccentChoice.allCases)
    func contrastOnAccent(a: AccentChoice) {
        // Coche et pastilles : texte sombre sur l'accent plein.
        #expect(contrast(Palette.ink, a.color) >= 4.5)
        // Liens, filtre actif : l'accent sur les fonds mats.
        for bg in [Palette.notch, Palette.window, Palette.panel] { #expect(contrast(a.color, bg) >= 4.5) }
        // Verre : le symbole choisi est posé sur sa propre teinte.
        #expect(contrast(a.color, blend(a.color, ControlSurface<Capsule>.activeTint, over: Palette.panel)) >= 4.5)
    }

    /// Fond du verre renforcé au plus clair, survol compris. La lueur du bord s'arrête avant le texte.
    @Test("Bouton principal du Pomodoro en verre : plus présent que le verre ordinaire, texte toujours lisible")
    func strongGlassContrast() {
        typealias Surface = ControlSurface<Capsule>
        #expect(Surface.strongTint > Surface.activeTint)
        for c in [PomodoroPhase.focus.color, PomodoroPhase.shortBreak.color, PomodoroPhase.longBreak.color] + AccentChoice.allCases.map(\.color) {
            let glass = mix(c, over: Palette.notch, Surface.strongTint)
            #expect(contrast(glass, Palette.notch) > contrast(mix(c, over: Palette.notch, Surface.activeTint), Palette.notch))
            #expect(contrast(Palette.text, mix(.white, over: glass, 0.12)) >= 4.5)
        }
    }

    private func mix(_ a: Color, over b: Color, _ t: Double) -> Color {
        let x = NSColor(a).usingColorSpace(.sRGB)!, y = NSColor(b).usingColorSpace(.sRGB)!
        func m(_ p: CGFloat, _ q: CGFloat) -> Double { Double(p) * t + Double(q) * (1 - t) }
        return Color(.sRGB, red: m(x.redComponent, y.redComponent), green: m(x.greenComponent, y.greenComponent), blue: m(x.blueComponent, y.blueComponent))
    }

    @Test("Textes lisibles sur tous les fonds")
    func textContrast() {
        for bg in [Palette.notch, Palette.window, Palette.panel, Palette.hover] {
            #expect(contrast(Palette.text, bg) >= 7)
            #expect(contrast(Palette.textSecondary, bg) >= 4.5)
        }
        #expect(contrast(Palette.coral, Palette.panel) >= 4.5)
    }

    @Test("Phases du Pomodoro et tons des annonces : lisibles sur le noir, texte sombre lisible dessus")
    func phaseContrast() {
        for c in [PomodoroPhase.focus.color, PomodoroPhase.shortBreak.color, PomodoroPhase.longBreak.color, Palette.amber, Palette.coral] {
            #expect(contrast(c, Palette.notch) >= 4.5)
            #expect(contrast(Palette.ink, c) >= 4.5)
        }
    }

    @Test("Les textes ajoutés existent en français")
    func translations() {
        for k in ["Lavender", "Visual style", "Matte surfaces, thin lines and crisp contrast.", "This can't be undone.",
                  "Translucent controls with subtle highlights on active items.", "Clear clipboard history?",
                  "The content just changed. Please confirm again.", "Expanded", "Collapsed", "Nothing to clear", "An old history that Vela can't read will be erased.", "More actions", "Filter", "Remove the filter",
                  "Plain text", "Space", "Esc", "1 item", "Pause capture", "Resume capture",
                  "Drop files here, or click to choose", "Add", "Release to add to the tray",
                  "Removing a file from the tray keeps the original.", "Drag all", "Drag every file at once",
                  "No screenshots yet", "The screenshots folder is locked", "Try again",
                  "Current load", "%.0f%% in use", "History paused",
                  "Copy some text or an image to get started", "No favorites yet", "No results",
                  "Clear filters", "More options", "Keyboard shortcuts",
                  "%@ and ⌃⌘1…9", "Off", "Maximum size",
                  "%d MB",
                  "%@ not ejected", "A file is still open", "macOS refused to eject it", "Announcement", "Connected",
                  "Connection lost", "Connection restored", "Disk ejected", "Downloaded", "Ejecting…",
                  "Internet available", "No Internet access", "Sound output", "View", "You can unplug %@",
                  "Session finished", "%d min of focus", "Short break of %d min", "Long break of %d min", "Pause timer",
                  "Start break", "+5 min", "Break in %d s", "Focus in %d s", "Then: %@",
                  "until %@", "%d of %d", "%@ today", "%@ over 7 days", "%d days in a row",
                  "Focus over the last 7 days", "Not now", "Now", "Skip break", "+2 min of break"] {
            #expect(Localization.fr[k] != nil, "\(k)")
        }
    }
}
