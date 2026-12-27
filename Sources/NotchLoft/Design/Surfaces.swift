import SwiftUI

// Fonds des composants. Le choix entre les deux styles se fait ici et seulement ici, dans une couche placée derrière le
// contenu : brancher autour du contenu le recréerait à chaque changement de style.
//
// Mat : des aplats graphite, sans contour. Verre : une matière à peine plus claire que ce qu'elle recouvre, dont seule
// l'arête accroche la lumière. Aucun halo coloré dans les deux cas.

/// Fond d'une commande : champ, bouton survolé, commande choisie.
struct ControlSurface<S: InsettableShape>: View {
    enum Level { case rest, hover, active, strong }

    /// Verre teinté d'une commande choisie : son symbole, posé dessus, prend la couleur d'accent.
    static var activeTint: Double { 0.18 }
    /// Commande principale renforcée : un verre plus dense, encore assez sombre pour un texte clair.
    static var strongTint: Double { 0.32 }

    let shape: S
    var level = Level.rest
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if theme.isGlass { glass } else { shape.fill(level == .rest ? Palette.panel : Palette.hover) }
            shape.strokeBorder(theme.outline, lineWidth: 1)
        }
    }

    /// Verre dessiné : sur le noir opaque de l'encoche, celui de macOS ne donne qu'un gris uniforme.
    @ViewBuilder private var glass: some View {
        if level == .strong {
            shape.fill(LinearGradient(colors: [theme.accent.opacity(ControlSurface.strongTint), theme.accent.opacity(ControlSurface.strongTint * 0.7)],
                                      startPoint: .top, endPoint: .bottom)
                .shadow(.inner(color: .white.opacity(0.16), radius: 4, y: 1)))
            shape.strokeBorder(theme.accent.opacity(0.8), lineWidth: 1)
        } else if level == .active {
            shape.fill(theme.accent.opacity(ControlSurface.activeTint))
            shape.strokeBorder(theme.accent.opacity(0.55), lineWidth: 0.75)
        } else {
            GlassFill(shape: shape, strength: level == .hover ? 0.16 : 0.105)
            GlassEdge(shape: shape, strength: level == .hover ? 0.36 : 0.26)
        }
    }
}

/// Corps du verre : plus clair en haut, avec une ombre intérieure qui lui donne une épaisseur.
struct GlassFill<S: Shape>: View {
    let shape: S
    var strength = 0.105

    var body: some View {
        shape.fill(LinearGradient(colors: [.white.opacity(strength), .white.opacity(strength * 0.5)], startPoint: .top, endPoint: .bottom)
            .shadow(.inner(color: .white.opacity(strength * 0.7), radius: 5, y: 1)))
    }
}

/// Arête du verre : la lumière vient d'en haut à gauche et ressort, plus faible, à l'opposé.
struct GlassEdge<S: InsettableShape>: View {
    let shape: S
    var strength = 0.26

    var body: some View {
        shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(strength), location: 0),
                                                  .init(color: .white.opacity(strength * 0.18), location: 0.45),
                                                  .init(color: .white.opacity(strength * 0.5), location: 1)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
    }
}

/// Fond de l'encoche : noir, pour se confondre avec la caméra. En verre, le bas du panneau ouvert reçoit un peu de la
/// couleur d'accent : c'est elle que les surfaces de verre laissent voir.
struct NotchBackdrop: View {
    var open = true
    /// Hauteur à partir de laquelle la couleur apparaît : jamais à côté de la caméra.
    var start: CGFloat = 0.22
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Palette.notch
            if theme.isGlass, !theme.accessibility.reduceTransparency {
                LinearGradient(stops: [.init(color: theme.accent.opacity(0), location: start),
                                       .init(color: theme.accent.opacity(0.07), location: start + (1 - start) * 0.51),
                                       .init(color: theme.accent.opacity(0.17), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .opacity(open ? 1 : 0)
            }
        }
    }
}

/// Tranche du panneau de verre : un filet de lumière sur le bord bas, éteint avant d'atteindre la barre des menus.
struct NotchRim<S: Shape>: View {
    let shape: S
    var open = true
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.isGlass {
            shape.stroke(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .white.opacity(0.24), location: 1)],
                                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(open ? 1 : 0)
                .allowsHitTesting(false)
        }
    }
}

/// Fond d'un panneau flottant (menu) : mat, ou verre de macOS s'il existe, sinon un matériau dépoli.
struct PanelSurface<S: InsettableShape>: View {
    /// Teinte du verre : assez dense pour lire le texte secondaire sur un fond blanc.
    static var tint: Double { 0.68 }

    let shape: S
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            switch theme.floating {
            case .matte:
                shape.fill(Palette.window)
                shape.strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
            case .nativeGlass:
                if #available(macOS 26, *) {
                    Color.clear.glassEffect(.regular.tint(Palette.window.opacity(Self.tint)), in: shape)
                }
                GlassEdge(shape: shape, strength: 0.34)
            case .material:
                shape.fill(.ultraThinMaterial)
                shape.fill(Palette.window.opacity(Self.tint))
                GlassEdge(shape: shape, strength: 0.34)
            case .opaqueGlass:
                shape.fill(Palette.window)
                GlassEdge(shape: shape, strength: 0.45)
            }
            shape.strokeBorder(theme.outline, lineWidth: 1)
        }
        .transition(.opacity)
    }
}

/// Fond d'une carte, sous son contenu.
struct CardSurface: View {
    var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        if theme.isGlass { GlassFill(shape: shape, strength: hover ? 0.15 : 0.1) } else { shape.fill(hover ? Palette.hover : Palette.panel) }
    }
}

/// Encadré qui contient des boutons : un simple trait, car leur aplat se confondrait avec celui d'une carte.
struct OutlineBox: View {
    @Environment(\.theme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous).strokeBorder(theme.line, lineWidth: 1)
    }
}

/// Bord d'une carte, au-dessus de son contenu : rien en mat, l'arête en verre, et l'anneau de sélection, détaché du
/// contenu par un filet noir pour rester net sur une image de la même couleur.
struct CardEdge: View {
    var selected = false
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        ZStack {
            if selected {
                shape.inset(by: theme.selectionWidth).strokeBorder(.black, lineWidth: 2)
                shape.strokeBorder(theme.accent, lineWidth: theme.selectionWidth)
            } else {
                if theme.isGlass { GlassEdge(shape: shape, strength: 0.24) }
                shape.strokeBorder(theme.outline, lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Coche d'un élément choisi : la sélection ne repose jamais sur la seule couleur.
struct SelectionCheck: View {
    var size: CGFloat = 18
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: size * 0.48, weight: .bold))
            .foregroundStyle(Palette.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(theme.accent))
            .accessibilityHidden(true)
    }
}
