import SwiftUI

/// Appui : la commande s'assombrit, sans changer de taille.
struct ThemedPressStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // L'anneau de focus suit l'arrondi des contrôles au lieu d'encadrer un rectangle.
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(configuration.isPressed ? theme.motion.press : theme.motion.release, value: configuration.isPressed)
    }
}

/// Symbole seul, sans fond : une pastille n'apparaît qu'au survol. Choisi, il se remplit et prend la couleur d'accent.
private struct IconLabel: View {
    let symbol: String
    var on = false
    var size: CGFloat = 28
    let hover: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5))
            .foregroundStyle(on ? theme.accent : hover ? theme.text : theme.textSecondary)
            .frame(width: size, height: size)
            .background(ControlSurface(shape: Circle(), level: .hover).opacity(hover ? 1 : 0))
            .contentShape(Circle())
            .animation(theme.motion.hover, value: hover)
            .animation(theme.motion.selection, value: on)
    }
}

struct RoundButton: View {
    let symbol: String
    let help: String
    var on = false
    var size: CGFloat = 28
    let action: () -> Void
    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) { IconLabel(symbol: symbol, on: on, size: size, hover: hover.on) }
            .buttonStyle(ThemedPressStyle())
            .hoverAlways { hover.on = $0 }
            .hoverLabel(help)
            .accessibilityLabel(help)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Symbole qui ouvre un menu : « … » pour les actions secondaires d'une page.
struct IconMenu<Items: View>: View {
    var symbol = "ellipsis"
    var help = tr("More actions")
    var on = false
    @ViewBuilder let items: () -> Items
    @StateObject private var hover = HoverBox()

    var body: some View {
        Menu(content: items) { IconLabel(symbol: symbol, on: on, hover: hover.on) }
            .menuStyle(.button)
            .buttonStyle(ThemedPressStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .hoverAlways { hover.on = $0 }
            .hoverLabel(help)
            .accessibilityLabel(help)
    }
}

/// Commande avec un libellé. Une seule principale par page : aplat d'accent en mat, verre teinté sinon.
struct ActionButton: View {
    let title: String
    var primary = false
    /// Verre plus dense, pour la seule commande d'une grande surface vide.
    var strong = false
    let action: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.nlAction)
                .foregroundStyle(primary && !theme.isGlass ? Palette.ink : theme.text)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 30)
                .background { surface }
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { hover.on = $0 }
        .animation(theme.motion.hover, value: hover.on)
    }

    @ViewBuilder private var surface: some View {
        let shape = RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous)
        if primary {
            if theme.isGlass { ControlSurface(shape: shape, level: strong ? .strong : .active) } else { shape.fill(theme.accent) }
            shape.fill(.white.opacity(hover.on ? 0.12 : 0))
        } else {
            ControlSurface(shape: shape, level: hover.on ? .hover : .rest)
        }
    }
}

/// Même aspect qu'une commande, avec un chevron : elle ouvre un menu.
struct ActionMenu<Items: View>: View {
    let title: String
    @ViewBuilder let items: () -> Items
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Menu(content: items) {
            HStack(spacing: 6) {
                Text(title).font(.nlAction)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).accessibilityHidden(true)
            }
            .foregroundStyle(theme.text)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 14).frame(height: 30)
            .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous), level: hover.on ? .hover : .rest))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(ThemedPressStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverAlways { hover.on = $0 }
        .animation(theme.motion.hover, value: hover.on)
        .accessibilityLabel(title)
    }
}

/// Étiquette à cocher ou à cliquer : collection, idée, valeur à copier.
struct Chip: View {
    let title: String
    let symbol: String
    var on = false
    var code = false
    let action: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark" : symbol).font(.system(size: 10, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? theme.accent : theme.textSecondary).frame(width: 13)
                Text(title).font(code ? .nlCode : .nlBody).foregroundStyle(theme.text)
            }
            .lineLimit(1).fixedSize()
            .padding(.leading, 8).padding(.trailing, 10).frame(height: 26)
            .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.isGlass ? 13 : 7, style: .continuous),
                                       level: on ? .active : hover.on ? .hover : .rest))
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { hover.on = $0 }
        .animation(theme.motion.hover, value: hover.on)
        .animation(theme.motion.selection, value: on)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Fond d'un champ de saisie d'une ligne.
struct FieldBox<Field: View>: View {
    /// Invite, dessinée ici : macOS assombrit celle d'un champ au point de la rendre illisible.
    let prompt: String
    let empty: Bool
    @ViewBuilder let field: () -> Field
    @Environment(\.theme) private var theme

    var body: some View {
        field()
            .textFieldStyle(.plain)
            .font(.nlBody)
            .foregroundStyle(theme.text)
            .tint(theme.accent)
            .accessibilityLabel(prompt)
            .overlay(alignment: .leading) {
                if empty { Text(prompt).font(.nlBody).foregroundStyle(theme.textSecondary).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous)))
    }
}

/// Réglage replié sur une ligne : son nom et sa valeur, le détail à la demande.
struct Disclosure<Content: View>: View {
    let title: String
    let value: String
    @Binding var open: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button { open.toggle() } label: {
                HStack(spacing: Space.s) {
                    Text(title).font(.nlLabel).foregroundStyle(theme.textSecondary)
                    Spacer(minLength: Space.s)
                    Text(value).font(.nlBody).foregroundStyle(theme.text).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.textSecondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(ThemedPressStyle())
            .accessibilityLabel(title)
            .accessibilityValue(value + ", " + (open ? tr("Expanded") : tr("Collapsed")))
            if open { content() }
        }
    }
}

/// Bas d'une page : un filet, puis une ligne d'informations.
struct PageFooter<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.l) { content() }
            .font(.nlMeta)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 32)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
            .padding(.horizontal, ToolStyle.inset)
            .padding(.top, 2)
    }
}

/// Rappel d'une touche : « ↩ Coller ».
struct KeyHint: View {
    let key: String
    let label: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 5) {
            Text(key).foregroundStyle(theme.text)
            Text(label).foregroundStyle(theme.textSecondary)
        }
        .font(.nlMeta).lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Outils de l'encoche, à gauche de la caméra. Une seule rangée pour toutes les pages : elle ne bouge pas quand la page
/// change, seul le repère glisse, et le bouton cliqué reste le même élément pour VoiceOver.
struct NotchTabs: View {
    static let height: CGFloat = 28

    let pages: [NotchPage]
    let current: NotchPage
    /// Largeur disponible à côté de la caméra.
    let available: CGFloat
    let onSelect: (NotchPage) -> Void
    @Environment(\.theme) private var theme

    private var button: CGFloat { min(30, max(22, floor(available / CGFloat(max(1, pages.count))))) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(pages) { p in TabButton(page: p, on: p == current, width: button) { onSelect(p) } }
        }
        .background(alignment: .leading) {
            if let i = pages.firstIndex(of: current) {
                mark.frame(width: button, height: Self.height).offset(x: CGFloat(i) * button)
            }
        }
        .background { if theme.isGlass { ControlSurface(shape: Capsule()) } }
        // Sans fond, ce sont les symboles qui s'alignent sur la marge, pas leurs zones de clic.
        .offset(x: theme.isGlass ? 0 : -(button - 16) / 2)
        .animation(theme.motion.slide, value: current)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Tools"))
    }

    /// Mat : un trait sous l'outil. Verre : une pastille pleine dans la glissière.
    @ViewBuilder private var mark: some View {
        if theme.isGlass {
            // Boutons serrés (sept outils) : plus haute que large, la pastille se déformerait. Un disque la remplace.
            if button < Self.height {
                ControlSurface(shape: Circle(), level: .active).frame(width: 22, height: 22).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ControlSurface(shape: Capsule(), level: .active).padding(2)
            }
        } else {
            Capsule().fill(theme.accent).frame(width: 14, height: 2).frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct TabButton: View {
    let page: NotchPage
    let on: Bool
    let width: CGFloat
    let action: () -> Void
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: page.symbol)
                .font(.system(size: 13))
                .foregroundStyle(on ? (theme.isGlass ? theme.accent : theme.text) : hover.on ? theme.text : theme.textSecondary)
                .frame(width: width, height: NotchTabs.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .hoverAlways { hover.on = $0 }
        .hoverLabel(page.title)
        .animation(theme.motion.hover, value: hover.on)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Choix du style visuel : deux aperçus côte à côte, comme le choix clair ou sombre de macOS.
struct StylePicker: View {
    /// Dans le tutoriel : aperçus deux fois plus grands, chaque style décrit en une ligne.
    var large = false
    @ObservedObject private var store = ThemeStore.shared
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.m) {
            ForEach(VisualStyle.allCases) { s in
                let scale: CGFloat = large ? 2 : 1
                PreviewOption(title: s.title, detail: s.detail, on: store.theme.style == s, large: large) { store.select(s) } preview: {
                    GeometryReader { g in
                        StylePreview()
                            .frame(width: g.size.width / scale, height: g.size.height / scale)
                            .scaleEffect(scale, anchor: .topLeading)
                    }
                    .environment(\.theme, Theme(style: s, accent: theme.accent, accessibility: theme.accessibility, hasNativeGlass: false))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Visual style"))
    }
}

/// Le choix de l'icône de l'app, avec les vraies icônes.
struct AppIconPicker: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        HStack(spacing: Space.m) {
            ForEach(AppIcon.allCases) { i in
                PreviewOption(title: i.title, spoken: tr("%@ icon", i.title), on: settings.appIcon == i) {
                    settings.appIcon = i
                    i.apply()
                } preview: {
                    Image(nsImage: i.image).resizable().frame(width: 58, height: 58)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.06))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Vela icon"))
    }
}

/// Une option montrée par un aperçu : cadre et coche quand elle est choisie.
private struct PreviewOption<Preview: View>: View {
    let title: String
    /// Pour VoiceOver, quand le titre seul prête à confusion.
    var spoken: String?
    var detail: String?
    let on: Bool
    var large = false
    let action: () -> Void
    @ViewBuilder let preview: Preview
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        let radius = large ? Radius.card : Radius.control
        let frame = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Button(action: action) {
            VStack(spacing: 6) {
                preview
                    .frame(height: large ? 124 : 62)
                    .clipShape(frame)
                    .overlay(frame.strokeBorder(.white.opacity(hover && !on ? 0.3 : 0.1), lineWidth: 1))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                        .strokeBorder(on ? theme.accent : .clear, lineWidth: theme.selectionWidth))
                HStack(spacing: 4) {
                    if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.accent) }
                    Text(title).font(large ? .nlSection : .nlBody).foregroundStyle(on || large ? theme.text : theme.textSecondary)
                }
                if large, let detail { Text(detail).font(.nlBody).foregroundStyle(theme.textSecondary).multilineTextAlignment(.center) }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
        .help(detail ?? title)
        .animation(theme.motion.hover, value: hover)
        .accessibilityLabel(spoken ?? title)
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// L'encoche ouverte en miniature, dessinée avec les vraies surfaces du style.
private struct StylePreview: View {
    @Environment(\.theme) private var theme

    var body: some View {
        let notch = UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x4B3A78), Color(hex: 0x8A5A9E)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 5) {
                ControlSurface(shape: RoundedRectangle(cornerRadius: theme.isGlass ? 5 : 3, style: .continuous)).frame(height: 10)
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        let card = RoundedRectangle(cornerRadius: theme.isGlass ? 5 : 3, style: .continuous)
                        ControlSurface(shape: card).overlay { if i == 0 { card.strokeBorder(theme.accent, lineWidth: 1.5) } }
                    }
                }
                .frame(height: 20)
            }
            .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 7)
            .background(NotchBackdrop())
            .clipShape(notch)
            .overlay(NotchRim(shape: notch))
            .padding(.horizontal, 14)
        }
        .accessibilityHidden(true)
    }
}
