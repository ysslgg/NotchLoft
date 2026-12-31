import AppKit
import SwiftUI

/// Rubriques de la Bibliothèque. Collections, types et apps se replient séparément.
struct LibrarySidebar: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    @State private var newName = ""
    @FocusState private var naming: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row(tr("All clips"), "tray.full", .all, store.items.count)
                row(tr("Favorites"), "star", .favorites, store.items.filter(\.pinned).count)
                row(tr("Text shortcuts"), "keyboard", .shortcuts, store.items.filter { $0.trigger != nil }.count)
                row(tr("Reminders"), "bell", .reminders, store.items.filter { $0.reminder != nil || $0.remindOnReturn }.count)
                let review = store.toReview.count
                if review > 0 || state.section == .review { row(tr("To review"), "exclamationmark.shield", .review, review) }

                SidebarGroup(title: tr("Collections"), add: { state.addsCollection.toggle() }, addHelp: tr("New collection")) {
                    if state.addsCollection { newCollection }
                    ForEach(store.collections) { c in
                        row(c.name, c.symbol, .collection(c.id), store.items.filter { $0.collections.contains(c.id) }.count)
                            .contextMenu { Button(tr("Delete collection")) { delete(c) } }
                            .accessibilityAction(named: tr("Delete collection")) { delete(c) }
                    }
                }
                SidebarGroup(title: tr("Types")) {
                    ForEach(ClipKind.allCases) { k in
                        let n = store.items.filter { $0.kind == k }.count
                        if n > 0 { row(k.title, k.symbol, .kind(k), n) }
                    }
                }
                if !store.sourceApps.isEmpty {
                    SidebarGroup(title: tr("Apps")) {
                        ForEach(store.sourceApps, id: \.bundle) { a in
                            row(a.name, "app.dashed", .app(a.bundle), a.count, icon: ClipFormat.appIcon(a.bundle))
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 44)   // boutons de la fenêtre
            .padding(.bottom, Space.l)
        }
        .scrollIndicators(.never)
        .onChange(of: state.addsCollection, initial: true) { _, on in
            newName = ""
            // Le champ n'existe qu'au tour suivant.
            if on { DispatchQueue.main.async { naming = true } }
        }
    }

    private func row(_ title: String, _ symbol: String, _ s: LibrarySection, _ n: Int, icon: NSImage? = nil) -> some View {
        SidebarRow(title: title, symbol: symbol, icon: icon, count: n, on: state.section == s) { state.open(s) }
    }

    private func delete(_ c: ClipCollection) {
        if state.section == .collection(c.id) { state.open(.all) }
        store.deleteCollection(c)
    }

    /// Nom libre, ou une idée à un clic.
    private var newCollection: some View {
        let taken = Set(store.collections.map { $0.name.lowercased() })
        let ideas = ClipboardStore.suggestions.filter { !taken.contains($0.name.lowercased()) }
        return VStack(alignment: .leading, spacing: Space.s) {
            FieldBox(prompt: tr("Name"), empty: newName.isEmpty) {
                TextField("", text: $newName).focused($naming).onSubmit { create(newName, "folder") }
                    .onExitCommand { state.addsCollection = false }
            }
            if !ideas.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(ideas, id: \.name) { i in Chip(title: i.name, symbol: i.symbol) { create(i.name, i.symbol) } }
                }
            }
        }
        .padding(.vertical, Space.xs)
    }

    private func create(_ name: String, _ symbol: String) {
        if let c = store.addCollection(name, symbol: symbol) { state.open(.collection(c.id)) }
        state.addsCollection = false
    }
}

private struct SidebarGroup<Content: View>: View {
    let title: String
    var add: (() -> Void)?
    var addHelp = ""
    @ViewBuilder let content: () -> Content
    @State private var open = true
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: 5) {
                    Text(title).font(.nlLabel)
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).rotationEffect(.degrees(open ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(theme.textSecondary)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(ThemedPressStyle())
            .accessibilityValue(open ? tr("Expanded") : tr("Collapsed"))
            if let add { RoundButton(symbol: "plus", help: addHelp, size: 24) { open = true; add() } }
        }
        .padding(.leading, 10)
        .padding(.top, Space.m)
        if open { content() }
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let icon: NSImage?
    let count: Int
    let on: Bool
    let action: () -> Void
    @State private var hover = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Group {
                    if let icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                    else { Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(on ? theme.accent : theme.textSecondary) }
                }
                .frame(width: 18)
                Text(title).font(on ? .nlLabel : .nlBody).foregroundStyle(theme.text).lineLimit(1)
                Spacer(minLength: Space.xs)
                if count > 0 { Text("\(count)").font(.nlMeta.monospacedDigit()).foregroundStyle(theme.textSecondary) }
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background {
                let shape = RoundedRectangle(cornerRadius: theme.isGlass ? 10 : Radius.control, style: .continuous)
                ControlSurface(shape: shape, level: on ? .active : .hover).opacity(on || hover ? 1 : 0)
                if on, !theme.isGlass { Capsule().fill(theme.accent).frame(width: 2, height: 14).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemedPressStyle())
        .onHover { hover = $0 }
        .help(title)
        .animation(theme.motion.hover, value: hover)
        // Le bouton garde son propre élément d'accessibilité : un élément de remplacement perdrait le focus clavier pour VoiceOver.
        .accessibilityLabel(title)
        .accessibilityValue(count == 1 ? tr("1 item") : tr("%d items", count))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
