import SwiftUI

// Pages sans contenu et zones de dépôt : un symbole, une phrase, et l'action utile s'il y en a une.

/// Rien à montrer pour l'instant. Posé à même la page, sans cadre : il n'y a rien à y faire glisser.
struct EmptyNote: View {
    let symbol: String
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: () -> Void = {}
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.s) {
            StateLabel(symbol: symbol, title: title, detail: detail)
            if let actionTitle { ActionButton(title: actionTitle, action: action) }
        }
        .padding(.horizontal, ToolStyle.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Emplacement où déposer un fichier ; un clic ouvre le choix de fichiers. Mat : un fin pointillé. Verre : une plaque dont
/// l'arête accroche la lumière. Seule la zone visée prend la couleur d'accent, sans bouger ni changer de taille.
struct DropZone: View {
    let symbol: String
    let title: String
    var detail: String?
    var targeted = false
    /// nil : simple cible, pendant un glissement.
    var action: (() -> Void)?
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let action {
                Button(action: action) { face }.buttonStyle(ThemedPressStyle()).hoverAlways { hover.on = $0 }
            } else {
                face
            }
        }
        .animation(theme.motion.hover, value: targeted)
        .animation(theme.motion.hover, value: hover.on)
    }

    private var face: some View {
        StateLabel(symbol: symbol, title: title, detail: detail, on: targeted)
            .padding(.horizontal, Space.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { DropSurface(targeted: targeted, hover: hover.on) }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }
}

private struct DropSurface: View {
    let targeted: Bool
    let hover: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        ZStack {
            if theme.isGlass {
                GlassFill(shape: shape, strength: hover ? 0.12 : 0.07)
                GlassEdge(shape: shape, strength: hover ? 0.36 : 0.26)
            } else {
                shape.fill(Palette.panel.opacity(hover ? 1 : 0.55))
                shape.strokeBorder(.white.opacity(targeted ? 0 : theme.accessibility.increaseContrast ? 0.6 : hover ? 0.34 : 0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            shape.fill(theme.accent.opacity(targeted ? ControlSurface<Capsule>.activeTint : 0))
            shape.strokeBorder(theme.accent.opacity(targeted ? 1 : 0), lineWidth: 1.5)
            shape.strokeBorder(theme.outline, lineWidth: 1)
        }
    }
}

private struct StateLabel: View {
    let symbol: String
    let title: String
    let detail: String?
    var on = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: symbol).font(.system(size: 20, weight: .light))
                // Hauteur commune : deux zones côte à côte alignent leurs textes quel que soit le symbole.
                .frame(height: 24)
                .foregroundStyle(on ? theme.accent : theme.textSecondary)
                .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(title).font(.nlAction).foregroundStyle(theme.text)
                if let detail { Text(detail).font(.nlBody).foregroundStyle(theme.textSecondary) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
