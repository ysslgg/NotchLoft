import AppKit
import SwiftUI

// Valeurs communes à toute l'interface. Une vue demande un rôle (« texte secondaire », « rayon de carte ») et jamais
// une opacité ou une taille à elle.

enum Palette {
    static let notch = Color.black
    static let window = Color(hex: 0x141416)
    static let panel = Color(hex: 0x1B1B1E)
    static let hover = Color(hex: 0x29292D)
    static let text = Color(hex: 0xF5F5F7)
    static let textSecondary = Color(hex: 0xB4B3BC)
    static let lavender = Color(hex: 0xCBB6FF)
    /// Texte posé sur une couleur d'accent ou un avertissement : toutes sont claires, du blanc y serait illisible.
    static let ink = Color(hex: 0x191326)
    static let mint = Color(hex: 0x7DE2B1)
    static let sky = Color(hex: 0x9CCBFF)
    static let amber = Color(hex: 0xFFCB77)
    static let coral = Color(hex: 0xFF8F8F)
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum Radius {
    static let control: CGFloat = 8
    static let card: CGFloat = 12
    /// Fenêtres flottantes : le menu, la scène du tutoriel.
    static let panel: CGFloat = 14
}

extension Font {
    static let nlWindowTitle = Font.system(size: 20, weight: .semibold)
    static let nlSection = Font.system(size: 15, weight: .medium)
    static let nlAction = Font.system(size: 13)
    static let nlBody = Font.system(size: 12)
    static let nlLabel = Font.system(size: 12, weight: .medium)
    /// Précisions courtes et secondaires ; rien d'utile en dessous de cette taille.
    static let nlMeta = Font.system(size: 11)
    static let nlCode = Font.system(size: 11, design: .monospaced)
}

/// Réglages d'accessibilité de macOS qui changent le rendu.
struct AccessibilityOptions: Equatable {
    var reduceMotion = false
    var reduceTransparency = false
    var increaseContrast = false
    var differentiateWithoutColor = false

    @MainActor static var current: AccessibilityOptions {
        #if DEBUG
        // Aide aux tests : NOTCHLOFT_ACCESSIBILITY=motion,transparency,contrast,color, sans toucher aux réglages du Mac.
        if let forced = ProcessInfo.processInfo.environment["NOTCHLOFT_ACCESSIBILITY"] {
            let on = Set(forced.split(separator: ",").map(String.init))
            return .init(reduceMotion: on.contains("motion"), reduceTransparency: on.contains("transparency"),
                         increaseContrast: on.contains("contrast"), differentiateWithoutColor: on.contains("color"))
        }
        #endif
        let w = NSWorkspace.shared
        return .init(reduceMotion: w.accessibilityDisplayShouldReduceMotion,
                     reduceTransparency: w.accessibilityDisplayShouldReduceTransparency,
                     increaseContrast: w.accessibilityDisplayShouldIncreaseContrast,
                     differentiateWithoutColor: w.accessibilityDisplayShouldDifferentiateWithoutColor)
    }
}

/// Rendu effectif, calculé à partir du choix de l'utilisateur, de sa couleur et de ce que permet ce Mac. Une contrainte
/// (transparence réduite, macOS plus ancien) change le rendu, jamais le choix enregistré.
struct Theme: Equatable {
    /// Fond des surfaces flottantes (menu). L'encoche reste noire et opaque dans tous les cas.
    enum Floating: Equatable { case matte, nativeGlass, material, opaqueGlass }

    let style: VisualStyle
    let accent: Color
    let accessibility: AccessibilityOptions
    let floating: Floating

    static let standard = Theme(style: .minimal, accent: AccentChoice.blue.color, accessibility: .init(), hasNativeGlass: false)

    init(style: VisualStyle, accent: Color, accessibility: AccessibilityOptions, hasNativeGlass: Bool) {
        self.style = style
        self.accent = accent
        self.accessibility = accessibility
        floating = switch style {
        case .minimal: .matte
        case .glass where accessibility.reduceTransparency: .opaqueGlass
        case .glass: hasNativeGlass ? .nativeGlass : .material
        }
    }

    /// Même thème, autre teinte : la phase du Pomodoro garde sa couleur.
    func tinted(_ c: Color) -> Theme { Theme(copying: self, accent: c) }

    private init(copying t: Theme, accent: Color) {
        (style, self.accent, accessibility, floating) = (t.style, accent, t.accessibility, t.floating)
    }

    static var systemHasNativeGlass: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    var isGlass: Bool { style == .glass }
    var motion: Motion { Motion(reduced: accessibility.reduceMotion) }

    var text: Color { Palette.text }
    var textSecondary: Color { accessibility.increaseContrast ? Palette.text : Palette.textSecondary }
    /// Filet entre deux groupes.
    var line: Color { .white.opacity(accessibility.increaseContrast ? 0.5 : 0.11) }
    /// Contour des surfaces : seulement en contraste renforcé. Sinon la matière suffit.
    var outline: Color { .white.opacity(accessibility.increaseContrast ? 0.5 : 0) }
    /// Partie vide d'une jauge ou d'un arc : discrète, mais on doit pouvoir lire où il s'arrête.
    var track: Color { .white.opacity(accessibility.increaseContrast ? 0.4 : 0.15) }
    var selectionWidth: CGFloat { accessibility.increaseContrast || accessibility.differentiateWithoutColor ? 3 : 2 }
    var cardRadius: CGFloat { isGlass ? 14 : 10 }
    var fieldRadius: CGFloat { isGlass ? 17 : 10 }
    var controlRadius: CGFloat { isGlass ? 15 : Radius.control }
}

/// Durées communes. Aucun rebond sur le texte, les cartes et les boutons. Animations réduites : plus aucun déplacement,
/// et un fondu très court là où un changement sec se remarquerait mal.
struct Motion: Equatable {
    let reduced: Bool

    private func fade(_ d: Double, delay: Double = 0) -> Animation {
        reduced ? .easeOut(duration: min(d, 0.08)) : .easeOut(duration: d).delay(delay)
    }

    var hover: Animation { fade(0.09) }
    var press: Animation { fade(0.06) }
    var release: Animation { fade(0.1) }
    var selection: Animation { fade(0.11) }
    var filter: Animation { fade(0.1) }
    var cardIn: Animation { fade(0.15) }
    var cardOut: Animation { fade(0.08) }
    /// L'ancienne page a fini de s'effacer quand la nouvelle commence : jamais deux contenus l'un sur l'autre.
    static let pageGap = 0.08
    var pageOut: Animation { fade(Self.pageGap) }
    var pageIn: Animation { reduced ? .easeOut(duration: 0.08).delay(Self.pageGap) : .easeOut(duration: 0.16).delay(Self.pageGap + 0.03) }
    var menuIn: Animation { fade(0.14) }
    var menuOut: Animation { fade(0.1) }
    /// Contenu de l'encoche qui s'ouvre et se ferme.
    var contentIn: Animation { fade(0.2, delay: 0.1) }
    var contentOut: Animation { fade(0.08) }

    /// Contenu de l'encoche à son ouverture : chaque élément suit le précédent d'un court instant.
    func cascade(_ index: Int) -> Animation {
        reduced ? contentOut : .spring(response: 0.42, dampingFraction: 0.8).delay(0.05 + 0.035 * Double(min(index, 10)))
    }
    /// Durée d'un fondu piloté par AppKit.
    func seconds(_ d: Double) -> Double { reduced ? min(d, 0.08) : d }

    // Déplacements et changements de taille : immédiats si les animations sont réduites.
    var slide: Animation? { reduced ? nil : .easeInOut(duration: 0.15) }
    /// Cartes voisines d'une arrivée ou d'un départ : elles bougent quand la carte supprimée s'est effacée.
    var reflow: Animation? { reduced ? nil : .easeInOut(duration: 0.15).delay(0.07) }
    var resize: Animation? { reduced ? nil : .smooth(duration: 0.22) }
    var themeChange: Animation? { reduced ? nil : .easeInOut(duration: 0.15) }
    /// Jauges et valeurs mesurées.
    var gauge: Animation? { reduced ? nil : .easeOut(duration: 0.24) }
    /// Annonces : la carte entre, son symbole se pose, elle sort. Animations réduites : seul un fondu.
    var noticeIn: Animation? { reduced ? nil : .easeOut(duration: 0.16) }
    var noticeOut: Animation? { reduced ? nil : .easeIn(duration: 0.13) }
    var arrive: Animation? { reduced ? nil : .easeOut(duration: 0.24).delay(0.08) }
    /// Contenu d'une carte ou du minuteur replié : l'ancien a disparu quand le nouveau commence.
    var noticeSwap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(reduced ? .easeOut(duration: 0.08) : .easeOut(duration: 0.1).delay(0.08)),
                    removal: .opacity.animation(.easeOut(duration: 0.07)))
    }
    func unlessReduced(_ a: Animation) -> Animation? { reduced ? nil : a }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}
