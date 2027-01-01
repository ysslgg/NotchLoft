import AppKit
import SwiftUI

/// Colonne centrale : la recherche, ce qu'elle trouve et où elle cherche, puis les cartes, jour par jour.
struct LibraryResults: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        let list = store.filtered(in: state.section, query: state.query)
        let days = LibraryGrid.byDay(list)
        VStack(spacing: 0) {
            HStack(spacing: Space.xs) {
                LibrarySearch(state: state).padding(.trailing, Space.xs)
                RoundButton(symbol: "square.and.pencil", help: tr("New note")) { state.reveal(store.addNote().id) }
                more
            }
            .padding(.top, 18)
            // Petite fenêtre : la pause passe sous le titre, qui reste toujours lisible.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) { heading(list.count); Spacer(minLength: Space.s); paused }.frame(height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Space.s) { heading(list.count); Spacer(minLength: 0) }.frame(height: 30)
                    HStack(spacing: Space.s) { paused; Spacer(minLength: 0) }
                }
            }
            .padding(.top, Space.m).padding(.bottom, Space.xs)
            if list.isEmpty { empty } else { LibraryGrid(store: store, state: state, days: days) }
        }
        .padding(.horizontal, 18)
        .animation(theme.motion.filter, value: settings.pauseCapture)
        // Ici et non dans la grille, qui n'existe plus quand rien ne correspond.
        .onChange(of: days.map { $0.items.map(\.id) }, initial: true) { _, ids in state.show(ids) }
    }

    private func heading(_ n: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(state.section.title(store)).font(.nlSection).foregroundStyle(theme.text).lineLimit(1)
            Text(count(n)).font(.nlBody.monospacedDigit()).foregroundStyle(theme.textSecondary).fixedSize()
        }
    }

    @ViewBuilder private var paused: some View {
        if settings.pauseCapture {
            Image(systemName: "pause.fill").font(.system(size: 10)).foregroundStyle(Palette.amber).accessibilityHidden(true)
            Text(tr("History paused")).font(.nlBody).foregroundStyle(Palette.amber).fixedSize()
            ActionButton(title: tr("Resume")) { settings.pauseCapture = false }
        }
    }

    private var more: some View {
        IconMenu {
            Button { CaptureTools.captureText(store: store) } label: { Label(tr("Capture text from the screen"), systemImage: "text.viewfinder") }
            Button { CaptureTools.pickColor(store: store) } label: { Label(tr("Pick a color on screen"), systemImage: "eyedropper") }
            Divider()
            Button { settings.pauseCapture.toggle() } label: {
                Label(settings.pauseCapture ? tr("Resume capture") : tr("Pause capture"), systemImage: settings.pauseCapture ? "play" : "pause")
            }
            Divider()
            Button(tr("Clear history (keep favorites)") + "…") { ClearHistory.ask(.history(keepFavorites: true)) }
            Button(tr("Clear everything, favorites included") + "…") { ClearHistory.ask(.history(keepFavorites: false)) }
            Button(tr("Clear history and shelf") + "…") { ClearHistory.ask(.both) }
        }
    }

    private func count(_ n: Int) -> String {
        if state.query.isEmpty { return n == 1 ? tr("1 item") : tr("%d items", n) }
        return n == 1 ? tr("1 result") : tr("%d results", n)
    }

    /// Quatre situations différentes : elles ne se confondent pas.
    @ViewBuilder private var empty: some View {
        if store.items.isEmpty {
            EmptyNote(symbol: "square.on.square", title: tr("Copy some text or an image to get started"))
        } else if !state.query.isEmpty {
            EmptyNote(symbol: "magnifyingglass", title: tr("No results"),
                      detail: state.section == .all ? nil : tr("in “%@”", state.section.title(store)),
                      actionTitle: state.section == .all ? tr("Clear the search") : tr("Search all clips")) {
                if state.section == .all { state.query = "" } else { state.open(.all) }
            }
        } else if state.section == .review {
            EmptyNote(symbol: "checkmark.shield", title: tr("Everything is reviewed"), actionTitle: tr("Back to all clips")) { state.open(.all) }
        } else {
            EmptyNote(symbol: state.section.symbol, title: tr("Nothing here yet"), detail: state.section.hint)
        }
    }
}

extension ClipboardStore {
    func filtered(in s: LibrarySection, query: String) -> [ClipItem] {
        switch s {
        case .all: filtered(query: query)
        case .favorites: filtered(favorites: true, query: query)
        case .shortcuts: filtered(shortcuts: true, query: query)
        case .reminders: filtered(reminders: true, query: query)
        case .review: filtered(review: true, query: query)
        case .kind(let k): filtered(kind: k, query: query)
        case .app(let a): filtered(app: a, query: query)
        case .collection(let c): filtered(collection: c, query: query)
        }
    }
}

extension LibrarySection {
    @MainActor func title(_ store: ClipboardStore) -> String {
        switch self {
        case .all: tr("All clips")
        case .favorites: tr("Favorites")
        case .shortcuts: tr("Text shortcuts")
        case .reminders: tr("Reminders")
        case .review: tr("To review")
        case .kind(let k): k.title
        case .app(let b): store.sourceApps.first { $0.bundle == b }?.name ?? tr("Apps")
        case .collection(let id): store.collections.first { $0.id == id }?.name ?? tr("Collections")
        }
    }

    var symbol: String {
        switch self {
        case .favorites: "star"
        case .shortcuts: "keyboard"
        case .reminders: "bell"
        case .kind(let k): k.symbol
        case .collection: "folder"
        case .all, .review, .app: "tray"
        }
    }

    /// Comment remplir une rubrique vide.
    var hint: String? {
        switch self {
        case .favorites: tr("Favorites are never erased automatically.")
        case .shortcuts: tr("Pick a clip and give it a text shortcut.")
        case .reminders: tr("Pick a clip and set a reminder on it.")
        case .collection: tr("Pick a clip and add it to this collection.")
        case .all, .review, .app, .kind: nil
        }
    }
}

/// Champ de recherche : ⌘F y mène, Échap ou la croix l'efface, ↓ descend dans les cartes.
private struct LibrarySearch: View {
    @ObservedObject var state: LibraryState
    @FocusState private var focused: Bool
    /// Accent en cours de composition : déjà affiché dans le champ, pas encore dans `query`.
    @State private var composing = false
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.fieldRadius, style: .continuous)
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.textSecondary).accessibilityHidden(true)
            TextField(tr("Search"), text: $state.query, prompt: Text(""))
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(theme.text)
                .tint(theme.accent)
                .focused($focused)
                .accessibilityLabel(tr("Search"))
                // macOS assombrit l'invite d'un champ : elle est dessinée ici, et s'efface dès la première touche morte.
                .overlay(alignment: .leading) {
                    if state.query.isEmpty, !composing {
                        Text(tr("Text, image, app…")).font(.system(size: 14)).foregroundStyle(theme.textSecondary).lineLimit(1)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            if state.query.isEmpty {
                Text("⌘F").font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize().accessibilityHidden(true)
            } else {
                RoundButton(symbol: "xmark", help: tr("Clear the search"), size: 24) { state.query = ""; focused = true }
            }
        }
        .padding(.leading, 12).padding(.trailing, state.query.isEmpty ? 12 : 6)
        .frame(height: 34)
        .background(ControlSurface(shape: shape))
        .overlay(shape.strokeBorder(theme.accent.opacity(focused ? 0.8 : 0), lineWidth: 1.5))
        .animation(theme.motion.hover, value: focused)
        .onChange(of: focused) { _, on in state.searching = on }
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { note in
            if focused, let editor = note.object as? NSTextView, editor.isFieldEditor { composing = editor.hasMarkedText() }
        }
        .onChange(of: state.searchRequest, initial: true) { _, n in
            // La fenêtre doit être devenue fenêtre clé pour que le champ prenne le focus.
            guard n > 0 else { return }
            focused = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if state.searchRequest == n { focused = true } }
        }
    }
}

struct LibraryGrid: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    let days: [(day: Date, items: [ClipItem])]
    @Environment(\.theme) private var theme

    private static let gap: CGFloat = 12
    private static let cardHeight: CGFloat = 140

    var body: some View {
        GeometryReader { g in
            // 8 points à droite pour la barre de défilement ; les cartes remplissent la largeur, sans vide entre elles.
            let width = g.size.width, columns = Self.columns(width), card = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(days, id: \.day) { d in
                            Text(ClipStyle.dayLabel(d.day)).font(.nlLabel).foregroundStyle(theme.textSecondary)
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(card), spacing: Self.gap), count: columns), spacing: Self.gap) {
                                ForEach(d.items) { it in self.card(it, width: card).id(it.id) }
                            }
                        }
                    }
                    .padding(.bottom, 18)
                }
                .scrollIndicators(.never)
                .onChange(of: state.revealed, initial: true) { _, id in if let id, state.selection.contains(id) { proxy.scrollTo(id) } }
            }
            .onChange(of: columns, initial: true) { _, n in state.columns = n }
        }
    }

    private func card(_ it: ClipItem, width: CGFloat) -> some View {
        ClipCard(item: it, store: store, accent: theme.accent, size: CGSize(width: width, height: Self.cardHeight),
                 selected: state.selection.contains(it.id),
                 onPick: { picked in
                     // Les flèches suivent la carte choisie, plus le champ de recherche.
                     NSApp.keyWindow?.makeFirstResponder(nil)
                     let shift = (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift)
                     if shift { state.extend(to: picked.id) } else { state.pick(picked.id) }
                 },
                 showsSource: true,
                 onCommandPick: { state.toggle($0.id) })
            .simultaneousGesture(TapGesture(count: 2).onEnded { store.copy(it) })
    }

    static func columns(_ width: CGFloat) -> Int { max(1, Int((width + gap) / (150 + gap))) }

    static func byDay(_ items: [ClipItem]) -> [(day: Date, items: [ClipItem])] {
        Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }.map { (day: $0.key, items: $0.value) }
    }

    /// Carte voisine. Haut et bas passent d'un jour à l'autre en gardant la colonne, ou la dernière carte de la ligne.
    /// Sans point de départ, la première carte ; au bord, on y reste.
    static func neighbor(of id: UUID?, days: [[UUID]], columns: Int, dx: Int, dy: Int) -> UUID? {
        let rows = days.flatMap { day in stride(from: 0, to: day.count, by: max(1, columns)).map { Array(day[$0..<min($0 + max(1, columns), day.count)]) } }
        guard let id, let r = rows.firstIndex(where: { $0.contains(id) }), let c = rows[r].firstIndex(of: id) else { return rows.first?.first }
        if dy != 0 {
            guard rows.indices.contains(r + dy) else { return id }
            return rows[r + dy][min(c, rows[r + dy].count - 1)]
        }
        let all = days.flatMap { $0 }
        let i = all.firstIndex(of: id)! + dx
        return all.indices.contains(i) ? all[i] : id
    }
}
