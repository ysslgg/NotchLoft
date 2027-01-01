import AppKit
import QuickLookThumbnailing
import SwiftUI

// Interface du presse-papiers dans l'encoche : favoris et menu « … » à droite de la caméra, recherche sur toute la
// largeur, une rangée de cartes, puis une ligne de pied qui détaille le clip survolé ou choisi.

enum ClipStyle {
    static let previewHeight: CGFloat = 236
    static let previewGap: CGFloat = 8

    static func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return tr("Today") }
        if cal.isDateInYesterday(d) { return tr("Yesterday") }
        let f = DateFormatter()
        f.locale = Locale(identifier: Localization.language.rawValue)
        f.setLocalizedDateFormatFromTemplate(cal.isDate(d, equalTo: Date(), toGranularity: .year) ? "EEEEdMMMM" : "dMMMMyyyy")
        // Seule la première lettre : en français, le mois ne prend pas de majuscule.
        return f.string(from: d).uppercasedFirst
    }
}

/// Clip sous la souris. À part de `ClipBrowse` : seul le pied de page doit se redessiner au survol.
@MainActor
final class HoveredClip: ObservableObject {
    static let shared = HoveredClip()
    @Published var id: UUID?
}

/// Contenu complet de la page presse-papiers (encoche au survol, ou collage rapide au clavier).
struct ClipPanelContent: View {
    @ObservedObject var store: ClipboardStore
    let geometry: NotchGeometry
    let width: CGFloat
    let accent: Color
    /// Collage rapide : vraie zone de recherche, cartes numérotées, sélection au clavier.
    var quick = false
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        let items = browse.list(store)
        VStack(alignment: .leading, spacing: 0) {
            PageHeader(geometry: geometry, width: width) {
                // Encoche au survol : ses onglets sont dessinés par-dessus, une seule fois pour toutes les pages.
                if quick { Text(tr("Quick paste")).font(.nlAction).foregroundStyle(theme.textSecondary).lineLimit(1) }
            } actions: {
                RoundButton(symbol: browse.favorites ? "star.fill" : "star", help: tr("Favorites"), on: browse.favorites) {
                    browse.favorites.toggle()
                }
                more
            } row: {
                ClipSearch(store: store, quick: quick)
            }

            ClipStrip(store: store, items: items, scope: browse.scope, accent: accent, selected: quick ? browse.selected : nil, quick: quick,
                      onPick: quick ? { QuickPaste.shared.pick($0) } : nil)
                .frame(height: settings.clipCardSize.card.height + 8)
                .padding(.top, 8)

            ClipFooter(store: store, items: items, quick: quick).notchAppear(3)
            Spacer(minLength: 0)
        }
        // L'aperçu porte des actions : il se ferme dès que la recherche ou un filtre exclut son clip.
        .onChange(of: items.map(\.id)) { _, ids in browse.keep(ids) }
    }

    /// Actions secondaires. Vider l'historique passe toujours par la même demande de confirmation.
    private var more: some View {
        IconMenu {
            Button { ClipLibrary.shared.show(select: store.addNote().id) } label: { Label(tr("New note"), systemImage: "square.and.pencil") }
            Button {
                QuickPaste.shared.close()
                CaptureTools.captureText(store: store)
            } label: { Label(tr("Capture text from the screen"), systemImage: "text.viewfinder") }
            Button {
                QuickPaste.shared.close()
                CaptureTools.pickColor(store: store)
            } label: { Label(tr("Pick a color on screen"), systemImage: "eyedropper") }
            Divider()
            Button { ClipLibrary.shared.show() } label: { Label(tr("Open the library"), systemImage: "books.vertical") }
            Button { ClipLibrary.shared.show(newCollection: true) } label: { Label(tr("New collection") + "…", systemImage: "folder.badge.plus") }
            Divider()
            Button(role: .destructive) { ClearHistory.ask(.history(keepFavorites: true)) } label: {
                Label(tr("Clear history (keep favorites)") + "…", systemImage: "trash")
            }
            Button(role: .destructive) { ClearHistory.ask(.history(keepFavorites: false)) } label: {
                Label(tr("Clear everything, favorites included") + "…", systemImage: "trash.fill")
            }
            Button(role: .destructive) { ClearHistory.ask(.both) } label: {
                Label(tr("Clear history and shelf") + "…", systemImage: "trash.square")
            }
        }
    }
}

// MARK: - Recherche

/// Recherche sur toute la largeur, avec les filtres au bout. Au survol, l'encoche ne reçoit pas le clavier : le champ
/// ouvre alors le collage rapide, où l'on tape.
private struct ClipSearch: View {
    @ObservedObject var store: ClipboardStore
    let quick: Bool
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared
    @FocusState private var focused: Bool
    /// Accent en cours de composition (touche morte) : déjà affiché dans le champ, pas encore dans `query`.
    @State private var composing = false
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.xs) {
            if quick {
                HStack(spacing: 10) {
                    glass
                    TextField(tr("Search"), text: $browse.query, prompt: Text(""))
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundStyle(theme.text)
                        .tint(theme.accent)
                        .focused($focused)
                        .accessibilityLabel(tr("Search"))
                        // macOS assombrit l'invite d'un champ qui a le focus, quelle que soit sa couleur : elle est dessinée ici.
                        .overlay(alignment: .leading) {
                            if browse.query.isEmpty, !composing { placeholder.padding(.leading, 3).allowsHitTesting(false).accessibilityHidden(true) }
                        }
                }
            } else {
                Button { QuickPaste.shared.show() } label: {
                    HStack(spacing: 10) {
                        glass
                        placeholder
                        Spacer(minLength: 0)
                        if settings.clipShortcuts {
                            Text(settings.quickPasteShortcut.label).font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize()
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
                .accessibilityLabel(tr("Search (%@)", settings.quickPasteShortcut.label))
            }
            if let name = activeFilter {
                Button { browse.kind = nil; browse.app = nil; browse.collection = nil } label: {
                    HStack(spacing: 5) {
                        Text(name).font(.nlBody)
                        Image(systemName: "xmark").font(.system(size: 9, weight: .medium))
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, Space.s).frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
                .fixedSize()
                .hoverLabel(tr("Remove the filter"))
            }
            if settings.showClipFilters { filters }
        }
        .padding(.leading, 13).padding(.trailing, 5)
        .frame(maxHeight: .infinity)
        .background(ControlSurface(shape: RoundedRectangle(cornerRadius: theme.fieldRadius, style: .continuous)))
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { note in
            guard quick, focused, let editor = note.object as? NSTextView, editor.isFieldEditor else { return }
            composing = editor.hasMarkedText()
        }
        .onAppear {
            guard quick else { return }
            // Le champ ne peut prendre le focus qu'une fois le panneau devenu fenêtre clé.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true }
        }
    }

    private var glass: some View {
        Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(theme.textSecondary).accessibilityHidden(true)
    }

    private var placeholder: some View {
        Text(tr("Search")).font(.system(size: 14)).foregroundStyle(theme.textSecondary).lineLimit(1)
    }

    private var activeFilter: String? {
        let names = [browse.kind?.title, store.collections.first { $0.id == browse.collection }?.name,
                     store.sourceApps.first { $0.bundle == browse.app }?.name].compactMap { $0 }
        return names.isEmpty ? nil : names.joined(separator: " · ")
    }

    private var filters: some View {
        let kinds = ClipKind.allCases.filter { k in store.items.contains { $0.kind == k } }
        return IconMenu(symbol: "line.3.horizontal.decrease", help: tr("Filter"), on: activeFilter != nil) {
            Button(tr("All")) { browse.clearFilters() }
            if !store.collections.isEmpty {
                Section(tr("Collections")) {
                    ForEach(store.collections) { c in choice(c.name, c.id, $browse.collection) }
                }
            }
            Section(tr("Type")) { ForEach(kinds) { k in choice(k.title, k, $browse.kind) } }
            if !store.sourceApps.isEmpty {
                Section(tr("App")) {
                    ForEach(Array(store.sourceApps.prefix(8)), id: \.bundle) { a in choice(a.name, a.bundle, $browse.app) }
                }
            }
        }
    }

    /// Ligne cochée quand elle est active ; la choisir à nouveau l'enlève.
    private func choice<V: Equatable>(_ title: String, _ value: V, _ selection: Binding<V?>) -> some View {
        Toggle(title, isOn: Binding(get: { selection.wrappedValue == value }, set: { selection.wrappedValue = $0 ? value : nil }))
    }
}

// MARK: - Pied de page

/// À gauche, les touches (collage rapide) ou le nombre de clips. À droite, le clip survolé ou choisi : c'est ici que se
/// lisent son app, son heure et son raccourci, que les cartes ne portent pas.
private struct ClipFooter: View {
    @ObservedObject var store: ClipboardStore
    let items: [ClipItem]
    let quick: Bool
    @ObservedObject private var hovered = HoveredClip.shared
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        PageFooter {
            if quick {
                KeyHint(key: "↩", label: tr("Paste"))
                KeyHint(key: "⇧↩", label: tr("Plain text"))
                KeyHint(key: tr("Space"), label: tr("Preview"))
                KeyHint(key: tr("Esc"), label: tr("Close"))
            } else if !store.items.isEmpty, settings.pauseCapture || !items.isEmpty {
                Text(settings.pauseCapture ? tr("Capture paused") : items.count == 1 ? tr("1 item") : tr("%d items", items.count))
                    .foregroundStyle(settings.pauseCapture ? Palette.amber : theme.textSecondary)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            if let toast = store.toast {
                Text(toast).foregroundStyle(theme.text)
            } else if store.comboDraft.count >= 2 {
                Button { store.makeCombo() } label: {
                    Text(tr("Combine %d", store.comboDraft.count)).font(.nlLabel).foregroundStyle(theme.accent)
                        .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(ThemedPressStyle())
                .hoverLabel(tr("Merge the selected clips into one card"))
            } else if let detail {
                Text(detail).foregroundStyle(theme.textSecondary)
            }
        }
        // Historique vide : rien à légender, donc pas de filet non plus. La place reste réservée.
        .opacity(store.items.isEmpty && store.toast == nil && !quick ? 0 : 1)
    }

    private var detail: String? {
        guard let id = hovered.id ?? (quick ? browse.selected : nil), let i = items.firstIndex(where: { $0.id == id }) else { return nil }
        let it = items[i]
        return [it.appName, ClipFormat.relative(it.date), it.trigger, ClipStrip.shortcut(it, at: i, quick: quick, store: store)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Rangée de cartes

struct ClipStrip: View {
    @ObservedObject var store: ClipboardStore
    let items: [ClipItem]
    let scope: String
    let accent: Color
    let selected: UUID?
    var quick = false
    var onPick: ((ClipItem) -> Void)?
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var browse = ClipBrowse.shared
    @Environment(\.theme) private var theme

    var body: some View {
        let card = settings.clipCardSize.card
        if items.isEmpty {
            empty
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                            if i > 0, !Calendar.current.isDate(it.date, inSameDayAs: items[i - 1].date) {
                                // Changement de jour : un filet, l'heure se lit dans le pied de page.
                                Rectangle().fill(theme.line).frame(width: 1, height: card.height - 32).accessibilityHidden(true)
                            }
                            ClipCard(item: it, store: store, accent: accent, size: card,
                                     shortcut: Self.shortcut(it, at: i, quick: quick, store: store), selected: selected == it.id, onPick: onPick)
                                // La place de la carte suit la rangée, pas l'animation de sa propre sélection.
                                .geometryGroup()
                                .id(it.id)
                                .transition(.clip(theme.motion))
                                .notchAppear(3 + i)
                        }
                    }
                    .padding(.horizontal, ToolStyle.inset)
                    .padding(.vertical, 4)
                    .animation(theme.motion.reflow, value: items.map(\.id))
                    // Filtre ou recherche : autre rangée, posée sans fondu ni glissement, pour ne jamais mêler deux listes.
                    .id(scope)
                    .transition(.identity)
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                             .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .onChange(of: Focus(selected: selected, ids: items.map(\.id))) { old, new in
                    guard let id = new.selected, id != old.selected else { return }
                    // Après une suppression, la rangée attend que la carte se soit effacée : le défilement aussi.
                    withAnimation(old.ids == new.ids ? theme.motion.slide : theme.motion.reflow) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    /// Quatre raisons différentes de ne rien voir : chacune dit la sienne et propose sa sortie.
    @ViewBuilder private var empty: some View {
        if store.items.isEmpty {
            if settings.pauseCapture {
                EmptyNote(symbol: "pause.circle", title: tr("History paused"), actionTitle: tr("Resume capture")) { settings.pauseCapture = false }
            } else {
                EmptyNote(symbol: "doc.on.clipboard", title: tr("Copy some text or an image to get started"))
            }
        } else if browse.favorites, browse.kind == nil, browse.app == nil, browse.collection == nil, browse.query.isEmpty {
            EmptyNote(symbol: "star", title: tr("No favorites yet"), detail: tr("The star on a card keeps it here."))
        } else {
            EmptyNote(symbol: "magnifyingglass", title: tr("No results"), actionTitle: tr("Clear filters")) {
                browse.clearFilters()
                browse.query = ""
            }
        }
    }

    private struct Focus: Equatable { let selected: UUID?; let ids: [UUID] }

    /// Collage rapide : ⌘1…9, 0 colle la n-ième carte affichée. Partout ailleurs, ⌃⌘1…9, 0 colle la n-ième copie récente.
    static func shortcut(_ it: ClipItem, at i: Int, quick: Bool, store: ClipboardStore) -> String? {
        if quick { return i < 10 ? "⌘\((i + 1) % 10)" : nil }
        guard Settings.shared.clipShortcuts, let n = store.items.prefix(10).firstIndex(where: { $0.id == it.id }) else { return nil }
        return "⌃⌘\((n + 1) % 10)"
    }
}

struct ClipCard: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let accent: Color
    let size: CGSize
    /// Raccourci complet ; la carte n'en montre que le chiffre.
    var shortcut: String?
    var selected = false
    var onPick: ((ClipItem) -> Void)?
    /// Bibliothèque : app d'origine et heure sous le visuel. Dans l'encoche, c'est le pied de page qui les donne.
    var showsSource = false
    /// ⌘-clic (par défaut : ajoute à la multi-copie).
    var onCommandPick: ((ClipItem) -> Void)?
    @StateObject private var hover = HoverBox()
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous)
        VStack(spacing: 0) {
            ClipVisual(item: item, store: store, size: CGSize(width: size.width, height: size.height - legendHeight))
                .frame(width: size.width, height: size.height - legendHeight)
                .clipped()
            if showsSource { sourceLegend.frame(height: legendHeight) } else { legend.frame(height: legendHeight) }
        }
        .frame(width: size.width, height: size.height)
        .background(CardSurface(hover: hover.on))
        .overlay(alignment: .topTrailing) {
            if hover.on {
                HStack(spacing: 4) {
                    // Dans la Bibliothèque, la fiche de droite est l'aperçu.
                    if !showsSource { CardCircle(symbol: "eye", help: tr("Preview")) { ClipBrowse.shared.previewID = item.id } }
                    if !item.isLocked {
                        CardCircle(symbol: item.pinned ? "star.fill" : "star",
                                   help: item.pinned ? tr("Remove from favorites") : tr("Add to favorites")) { store.togglePin(item) }
                    }
                    CardCircle(symbol: "trash", help: tr("Delete")) {
                        if ClipBrowse.shared.previewID == item.id { ClipBrowse.shared.previewID = nil }
                        withAnimation(theme.motion.cardOut) { store.remove(item) }
                    }
                }
                .padding(6)
                .transition(.opacity)
            }
        }
        .clipShape(shape)
        .overlay(CardEdge(selected: isOn))
        .animation(theme.motion.hover, value: hover.on)
        .animation(theme.motion.selection, value: isOn)
        .animation(theme.motion.selection, value: store.copiedID == item.id)
        .contentShape(shape)
        .modifier(CardHover(box: hover, id: item.id))
        .onTapGesture {
            if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.command) {
                if let onCommandPick { onCommandPick(item) } else { store.toggleCombo(item) }
                return
            }
            activate()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ClipSpeech.label(item))
        .accessibilityValue(ClipSpeech.value(item))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { activate() }
        .accessibilityActions {
            Button(tr("Preview")) { if showsSource { activate() } else { ClipBrowse.shared.previewID = item.id } }
            if !item.isLocked { Button(item.pinned ? tr("Remove from favorites") : tr("Add to favorites")) { store.togglePin(item) } }
            Button(tr("Delete")) { store.remove(item) }
        }
        .onDrag { ClipDrag.provider(item, store: store) }
        .contextMenu { ClipMenu(item: item, store: store) }
        .help(Settings.shared.clipClick == .paste ? tr("Click: paste · ⌘-click: multi-copy · Drag: drop anywhere")
                                                  : tr("Click: copy · ⌘-click: multi-copy · Drag: drop anywhere"))
    }

    private func activate() {
        if let onPick { onPick(item) } else { store.activate(item) }
    }

    static let legend: CGFloat = 28
    private var legendHeight: CGFloat { showsSource && !caption.isEmpty ? Self.legend + 18 : Self.legend }
    /// Choisie au clavier, dans la Bibliothèque ou pour une multi-copie.
    private var isOn: Bool { selected || store.comboDraft.contains(item.id) }
    /// Pendant une multi-copie, seules les cartes ajoutées portent la coche : la carte pointée au clavier n'a que son contour.
    private var isChecked: Bool { store.comboDraft.isEmpty ? selected : store.comboDraft.contains(item.id) }

    /// Une seule ligne sous le visuel : le nom, puis favori, rappel et chiffre du raccourci (une coche s'il est choisi). Si
    /// la place manque, ce sont ces repères qui s'effacent, pas le nom.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            legendRow(marks: true)
            legendRow(marks: isChecked)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
    }

    private func legendRow(marks: Bool) -> some View {
        HStack(spacing: 5) {
            if store.copiedID == item.id {
                Label(tr("Copied"), systemImage: "checkmark").foregroundStyle(theme.accent)
            } else {
                Text(caption).foregroundStyle(theme.text).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if marks {
                HStack(spacing: 4) {
                    if item.reminder != nil || item.remindOnReturn { Image(systemName: "bell.fill").font(.system(size: 9)) }
                    if item.pinned { Image(systemName: "star.fill").font(.system(size: 9)) }
                    if isChecked { SelectionCheck(size: 16) } else if let n = shortcut?.last { Text(String(n)).font(.nlMeta.monospacedDigit()) }
                }
                .foregroundStyle(theme.textSecondary)
            }
        }
        .font(.nlBody)
        .lineLimit(1)
    }

    /// Le nom s'il y en a un, puis l'app et l'heure. Faute de place, l'icône seule désigne l'app : son nom reste dans la
    /// fiche et pour VoiceOver.
    private var sourceLegend: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !caption.isEmpty {
                Text(caption).font(.nlBody).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ViewThatFits(in: .horizontal) {
                sourceRow(name: true)
                sourceRow(name: false)
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 10)
    }

    private func sourceRow(name: Bool) -> some View {
        HStack(spacing: 5) {
            if store.copiedID == item.id {
                Label(tr("Copied"), systemImage: "checkmark").foregroundStyle(theme.accent)
            } else {
                let icon = ClipFormat.appIcon(item.appBundle)
                if let icon { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
                if let app = item.appName, name || icon == nil { Text(app) }
            }
            Spacer(minLength: 4)
            if item.reminder != nil || item.remindOnReturn { Image(systemName: "bell.fill").font(.system(size: 9)) }
            if item.pinned { Image(systemName: "star.fill").font(.system(size: 9)) }
            Text(ClipFormat.time(item.date)).monospacedDigit().fixedSize()
            if isChecked { SelectionCheck(size: 16) }
        }
        .font(.nlMeta)
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
    }

    /// Texte et code remplissent déjà la carte : seul un nom donné par l'utilisateur s'ajoute.
    private var caption: String {
        if let masked = item.maskedName { return masked }
        switch item.kind {
        case .color: return item.text.uppercased()
        case .link: return item.title?.isEmpty == false ? item.headline : item.linkHost ?? item.text
        case .text, .code: return item.title ?? ""
        default: return item.headline
        }
    }
}

/// Ce que VoiceOver dit d'une carte. Jamais le texte ni le nom d'un contenu masqué.
@MainActor
enum ClipSpeech {
    static func label(_ item: ClipItem) -> String {
        if let masked = item.maskedName { return masked }
        let name = [item.headline, item.linkPath].compactMap { $0 }.joined(separator: ", ")
        return item.kind.singular + ", " + String(name.prefix(120))
    }

    /// App d'origine, ancienneté, favori.
    static func value(_ item: ClipItem) -> String {
        [item.appName.map { tr("Copied from %@", $0) }, ClipFormat.relative(item.date), item.pinned ? tr("Favorites") : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

private struct CardHover: ViewModifier {
    let box: HoverBox
    let id: UUID
    @Environment(\.inWindow) private var inWindow

    func body(content: Content) -> some View {
        content.hoverAlways { on in
            box.on = on
            // Le pied de page de l'encoche ne suit que les cartes de l'encoche.
            if !inWindow {
                if on { HoveredClip.shared.id = id } else if HoveredClip.shared.id == id { HoveredClip.shared.id = nil }
            }
        }
    }
}

/// Visuel d'une carte : le contenu lui-même (image, couleur, aperçu du fichier, début du texte) ou un symbole.
private struct ClipVisual: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let size: CGSize
    @Environment(\.theme) private var theme

    var body: some View {
        if item.isMasked {
            symbol("lock.fill")
        } else {
            switch item.kind {
            case .image:
                if let img = store.thumbnail(item) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    symbol("photo")
                }
            case .color:
                Circle().fill(item.color ?? .gray).frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))   // couleur proche du fond
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: 4)
            case .file: FileThumb(url: item.fileURLs.first, size: size, bare: true)
            case .link: if let path = item.linkPath { link(path) } else { symbol("globe") }
            case .combo: symbol("square.stack")
            case .code: excerpt(.nlCode)
            case .text: excerpt(.system(size: 12))
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 24, weight: .light)).foregroundStyle(theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: 4)   // centré sur la carte plutôt que sur la zone au-dessus du nom
    }

    /// La page précise : le domaine, lui, est dans la légende. Trop longue, elle garde son début et sa fin.
    /// Le globe tient à gauche des boutons qui apparaissent au survol.
    private func link(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "globe").font(.system(size: 15, weight: .light)).foregroundStyle(theme.textSecondary)
            Text(path).font(.nlBody).foregroundStyle(theme.text).lineLimit(2).truncationMode(.middle)
        }
        .padding(.horizontal, 10).padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Le texte continue au-delà de la carte et s'estompe, sans points de suspension.
    private func excerpt(_ font: Font) -> some View {
        Text(item.text.prefix(400))
            .font(font)
            .lineSpacing(2)
            .foregroundStyle(theme.text)
            .frame(width: size.width - 20, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            .frame(width: size.width, height: size.height, alignment: .top)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.66), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
    }
}

/// Miniature Quick Look d'un fichier (aperçu réel du document, sinon son icône).
struct FileThumb: View {
    let url: URL?
    let size: CGSize
    /// Sans fond blanc ni décalage tant qu'il n'y a que l'icône à montrer.
    var bare = false
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if !bare || image != nil { Color(white: 0.92) }
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 44, height: 44)
                    .offset(y: bare ? 4 : -10)
            }
        }
        .task(id: url) {
            guard let url else { return }
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let req = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: scale, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                image = rep.nsImage
            }
        }
    }
}

// MARK: - Aperçu sous l'encoche

/// Fond de l'aperçu, le même que celui de l'encoche au-dessus.
struct PreviewBlock: ViewModifier {
    @Environment(\.theme) private var theme
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    func body(content: Content) -> some View {
        content.background(Palette.notch).clipShape(shape).overlay { if theme.isGlass { GlassEdge(shape: shape, strength: 0.2) } }
    }
}

/// Grand aperçu d'un clip, dans un second bloc noir sous l'encoche (œil ou barre d'espace).
struct ClipPreviewBox: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let accent: Color
    let close: () -> Void
    @Environment(\.theme) private var theme

    /// Contour d'une image, d'un fichier ou d'une couleur, le même que sur les cartes.
    private var media: RoundedRectangle { RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: item.kind.symbol).font(.system(size: 12)).accessibilityHidden(true)
                    Text(item.kind.singular).font(.nlAction)
                }
                .foregroundStyle(theme.text)
                .padding(.trailing, 4).frame(height: 26)
                if let icon = ClipFormat.appIcon(item.appBundle) {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
                }
                Text([item.appName, ClipFormat.relative(item.date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.nlMeta).foregroundStyle(theme.textSecondary).lineLimit(1)
                Spacer()
                HStack(spacing: 0) {
                    Button { store.copy(item) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.copiedID == item.id ? "checkmark" : "doc.on.doc").accessibilityHidden(true)
                            Text(store.copiedID == item.id ? tr("Copied") : tr("Copy"))
                        }
                        .font(.nlBody)
                        .foregroundStyle(theme.text)
                        .padding(.leading, 10).padding(.trailing, 4).frame(height: 26)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ThemedPressStyle())
                    Menu {
                        Button(tr("Copy")) { store.copy(item) }
                        if item.kind == .color, let ns = ClipDetect.parseColor(item.text) {
                            ForEach(ColorFormats.all(ns), id: \.0) { name, value in
                                Button(tr("Copy %@", name)) { store.addCaptured(text: value, kind: .color) }
                            }
                        }
                        if ![.image, .file, .combo, .color].contains(item.kind) {
                            Divider()
                            ForEach(CopyStyle.allCases.dropFirst()) { st in
                                Button(tr("Copy as %@", st.label)) { store.copy(item, style: st) }
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium)).foregroundStyle(theme.text)
                            .frame(width: 24, height: 26)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(ThemedPressStyle())
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .hoverLabel(tr("Copy as"))
                    .accessibilityLabel(tr("Copy as"))
                }
                .background(ControlSurface(shape: Capsule()))
                RoundButton(symbol: "trash", help: tr("Delete"), size: 26) {
                    close()
                    store.remove(item)
                }
                RoundButton(symbol: "pencil", help: tr("Edit in the library"), size: 26) {
                    ClipLibrary.shared.show(select: item.id)
                }
                RoundButton(symbol: "xmark", help: tr("Close"), size: 26, action: close)
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(18)
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            HStack(alignment: .top, spacing: 12) {
                if let img = store.image(item) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .accessibilityLabel(item.headline)
                        .clipShape(media)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                infoTable([(tr("Size"), ClipFormat.detail(item)),
                           (tr("Text"), item.ocr.map { String($0.prefix(160)) } ?? "—")])
                    .frame(width: 190)
            }
        case .color:
            VStack(alignment: .leading, spacing: 10) {
                media.fill(item.color ?? .gray).frame(height: 64).accessibilityHidden(true)
                if let ns = ClipDetect.parseColor(item.text) {
                    infoTable([(tr("Saved"), item.text)] + ColorFormats.all(ns), code: true)
                }
            }
        case .file:
            HStack(alignment: .top, spacing: 12) {
                FileThumb(url: item.fileURLs.first, size: CGSize(width: 200, height: 150))
                    .frame(width: 200, height: 150)
                    .clipShape(media)
                    .accessibilityHidden(true)   // le nom du fichier est écrit à côté
                infoTable(item.fileURLs.prefix(5).map { ($0.lastPathComponent, $0.deletingLastPathComponent().path) })
            }
        default:
            ScrollView {
                Text(item.isLocked ? tr("Hidden: this multi-clip may contain sensitive text. Open it in the library to delete it or mark it as not sensitive.")
                     : item.sensitive ? tr("Sensitive content: hidden and never saved to disk.") : item.text)
                    .font(item.kind == .code ? .nlCode : .nlBody)
                    .foregroundStyle(theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Chasse fixe pour les seules valeurs à recopier dans du code.
    private func infoTable(_ rows: [(String, String)], code: Bool = false) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow(alignment: .firstTextBaseline) {
                    Text(row.0).foregroundStyle(theme.textSecondary)
                    Text(row.1).foregroundStyle(theme.text).lineLimit(3).textSelection(.enabled)
                }
            }
        }
        .font(code ? .nlCode : .nlBody)
    }
}

enum ColorFormats {
    static func all(_ c: NSColor) -> [(String, String)] {
        guard let s = c.usingColorSpace(.sRGB) else { return [] }
        let r = s.redComponent, g = s.greenComponent, b = s.blueComponent
        let k = 1 - max(r, g, b)
        func pct(_ v: CGFloat) -> Int { Int((v * 100).rounded()) }
        let cmyk = k >= 1 ? "cmyk(0%, 0%, 0%, 100%)"
            : "cmyk(\(pct((1 - r - k) / (1 - k)))%, \(pct((1 - g - k) / (1 - k)))%, \(pct((1 - b - k) / (1 - k)))%, \(pct(k))%)"
        // HSL
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2
        let d = mx - mn
        var h: CGFloat = 0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        let sat = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return [
            ("HEX", ClipDetect.hex(s)),
            ("RGB", "rgb(\(Int((r * 255).rounded())), \(Int((g * 255).rounded())), \(Int((b * 255).rounded())))"),
            ("CMYK", cmyk),
            ("HSL", "hsl(\(Int(h.rounded())), \(pct(sat))%, \(pct(l))%)"),
        ]
    }
}
