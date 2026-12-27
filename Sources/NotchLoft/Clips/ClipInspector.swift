import AppKit
import SwiftUI

/// Fiche d'un clip : son contenu et l'action principale d'abord, puis d'où il vient, et enfin de quoi le ranger.
struct ClipInspector: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    /// Contenu sensible affiché à la demande.
    @Binding var shown: Bool
    @State private var text = ""
    @State private var title = ""
    @State private var trigger = ""
    @State private var triggerTaken = false
    @State private var date = Date().addingTimeInterval(3600)
    @State private var opens: Extra?
    /// Choix en attente de confirmation pour un multi-clip à vérifier.
    @State private var decision: Decision?
    @Environment(\.theme) private var theme

    private enum Decision { case delete, safe }
    private enum Extra { case shortcut, reminder }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                heading
                preview
                if !item.isLocked { actions }
                facts
                // À vérifier : une seule question à la fois. Le rangement revient une fois la décision prise.
                if !item.isLocked {
                    Rectangle().fill(theme.line).frame(height: 1)
                    if !item.sensitive { name }
                    collections
                    VStack(spacing: Space.xs) {
                        shortcut
                        reminder
                    }
                }
            }
            .padding(.horizontal, Space.l)
            .padding(.top, 20).padding(.bottom, Space.l)
        }
        .scrollIndicators(.never)
        .alert(decision == .safe ? tr("Show this multi-clip again?") : tr("Delete this multi-clip?"),
               isPresented: Binding(get: { decision != nil }, set: { if !$0 { decision = nil } }), presenting: decision) { d in
            switch d {
            case .delete: Button(tr("Delete"), role: .destructive) { store.remove(item) }
            case .safe: Button(tr("Show it")) { store.markSafe(item) }
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { d in
            Text(d == .delete ? tr("Its text will be erased from NotchLoft's history. This can't be undone. Your backups may still contain it.")
                              : tr("Its content will be visible again and stay saved on this Mac."))
        }
        .onAppear {
            text = item.text
            title = item.title ?? ""
            trigger = item.trigger ?? ""
        }
    }

    private var heading: some View {
        HStack(spacing: Space.s) {
            Image(systemName: item.isMasked ? "lock.fill" : item.kind.symbol).font(.system(size: 13)).foregroundStyle(theme.textSecondary)
                .accessibilityHidden(true)
            Text(item.maskedName ?? item.kind.singular).font(.nlSection).foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !item.isLocked {
                RoundButton(symbol: item.pinned ? "star.fill" : "star", help: item.pinned ? tr("Remove from favorites") : tr("Add to favorites"),
                            on: item.pinned) { store.togglePin(item) }
            }
        }
    }

    // MARK: Contenu

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .combo where item.isLocked: review
        case .combo: parts
        case _ where item.sensitive && !shown: hidden
        case .image: image
        case .color: color
        case .file: files
        case .text, .link, .code: editor
        }
    }

    /// Le texte n'est pas dans la vue, même invisible : ni une capture d'écran ni VoiceOver ne peuvent le lire.
    private var hidden: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(tr("Hidden, and never saved to disk. Forgotten after 2 minutes, unless it's a favorite."))
                .font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            ActionButton(title: tr("Show the text")) { shown = true }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OutlineBox())
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            // Éditeur de texte macOS : Outils d'écriture (Apple Intelligence) disponibles au clic droit.
            TextEditor(text: $text)
                .font(item.kind == .code ? .system(size: 12, design: .monospaced) : .system(size: 13))
                .foregroundStyle(theme.text)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 5).padding(.vertical, Space.s)
                .frame(height: 170)
                .background(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous).fill(Palette.panel))
                .overlay(CardEdge())
                .accessibilityLabel(tr("Text"))
            HStack(spacing: Space.s) {
                if text != item.text { ActionButton(title: tr("Save changes")) { store.setText(item, text) } }
                if item.sensitive { ActionButton(title: tr("Hide the text")) { shown = false } }
            }
        }
    }

    @ViewBuilder private var image: some View {
        if let img = store.image(item) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: 220)
                .accessibilityLabel(item.headline)
        }
        if let ocr = item.ocr, !ocr.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Text found in the image")).font(.nlLabel).foregroundStyle(theme.textSecondary)
                Text(ocr).font(.nlBody).foregroundStyle(theme.text).textSelection(.enabled)
                ActionButton(title: tr("Copy this text")) { store.addCaptured(text: ocr, kind: .text) }
            }
        }
    }

    @ViewBuilder private var color: some View {
        RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous).fill(item.color ?? .gray).frame(height: 96)
            .overlay(RoundedRectangle(cornerRadius: theme.cardRadius, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
            .accessibilityHidden(true)
        if let ns = ClipDetect.parseColor(item.text) {
            FlowLayout(spacing: 6) {
                ForEach(ColorFormats.all(ns).prefix(2), id: \.0) { _, value in
                    Chip(title: value, symbol: "doc.on.doc", code: true) { store.addCaptured(text: value, kind: .color) }
                        .accessibilityLabel(tr("Copy %@", value))
                }
            }
        }
    }

    private var files: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(item.fileURLs, id: \.self) { u in
                HStack(spacing: Space.s) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22)
                    Text(u.lastPathComponent).font(.nlBody).foregroundStyle(theme.text).lineLimit(2).truncationMode(.middle)
                    Spacer(minLength: Space.xs)
                    RoundButton(symbol: "magnifyingglass", help: tr("Show in Finder"), size: 26) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                }
            }
        }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach((item.parts ?? []).compactMap(store.item)) { PartRow(item: $0) }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label(tr("This multi-clip may contain sensitive text"), systemImage: "exclamationmark.shield.fill")
                .font(.nlLabel).foregroundStyle(Palette.amber).fixedSize(horizontal: false, vertical: true)
            Text(tr("It was created by an earlier version. Its content is hidden, but it stays saved on this Mac until you delete it."))
                .font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.s) {
                ActionButton(title: tr("Delete…")) { decision = .delete }
                ActionButton(title: tr("Not sensitive…")) { decision = .safe }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OutlineBox())
    }

    // MARK: Actions et origine

    private var actions: some View {
        HStack(spacing: Space.s) {
            ActionButton(title: store.copiedID == item.id ? tr("Copied") : tr("Copy"), primary: true, strong: true) { store.copy(item) }
            if item.copiesAs {
                ActionMenu(title: tr("Copy as")) {
                    ForEach(CopyStyle.allCases.dropFirst()) { st in Button(st.label) { store.copy(item, style: st) } }
                }
            }
            Spacer(minLength: 0)
            RoundButton(symbol: "trash", help: tr("Delete")) { store.remove(item) }
        }
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: 6) {
            if let app = item.appName {
                fact(tr("App")) {
                    HStack(spacing: 5) {
                        if let icon = ClipFormat.appIcon(item.appBundle) { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                        Text(app)
                    }
                }
            }
            fact(tr("Copied")) { Text(ClipReminders.format(item.date)) }
            let detail = ClipFormat.detail(item)
            if !detail.isEmpty { fact(tr("Contents")) { Text(detail) } }
        }
        .font(.nlBody)
    }

    private func fact(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        GridRow {
            Text(name).foregroundStyle(theme.textSecondary)
            value().foregroundStyle(theme.text)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Rangement

    private var name: some View {
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Name"))
            FieldBox(prompt: tr("Name (optional)"), empty: title.isEmpty) {
                TextField("", text: $title).onSubmit { store.update(item.id) { $0.title = title.isEmpty ? nil : title } }
            }
        }
    }

    private var collections: some View {
        VStack(alignment: .leading, spacing: 6) {
            label(tr("Collections"))
            if store.collections.isEmpty {
                Text(tr("No collection yet: create one in the sidebar.")).font(.nlBody).foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(store.collections) { c in
                        Chip(title: c.name, symbol: c.symbol, on: item.collections.contains(c.id)) { store.toggle(item, in: c) }
                    }
                }
            }
        }
    }

    private func label(_ t: String) -> some View { Text(t).font(.nlLabel).foregroundStyle(theme.textSecondary) }

    private var shortcut: some View {
        Disclosure(title: tr("Text shortcut"), value: item.trigger ?? tr("None"), open: extra(.shortcut)) {
            HStack(spacing: Space.s) {
                FieldBox(prompt: tr(";hello"), empty: trigger.isEmpty) { TextField("", text: $trigger).font(.system(size: 12, design: .monospaced)).onSubmit(saveTrigger) }
                ActionButton(title: tr("Save"), action: saveTrigger)
            }
            Text(triggerTaken ? tr("This shortcut is already used by another clip.")
                 : tr("Type it anywhere: it's replaced by this clip. Needs Accessibility access."))
                .font(.nlMeta).foregroundStyle(triggerTaken ? Palette.coral : theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var reminder: some View {
        let app = item.appBundle == Bundle.main.bundleIdentifier ? nil : item.appName
        let value = item.reminder.map(ClipReminders.format) ?? (item.remindOnReturn ? tr("When I return to %@", app ?? "") : tr("None"))
        return Disclosure(title: tr("Reminder"), value: value, open: extra(.reminder)) {
            HStack(spacing: Space.s) {
                ActionMenu(title: tr("Remind me")) {
                    ForEach(ClipReminders.Preset.allCases) { p in Button(p.label) { ClipReminders.shared.set(item, at: p.date) } }
                }
                if item.reminder != nil { ActionButton(title: tr("Cancel reminder")) { ClipReminders.shared.set(item, at: nil) } }
            }
            HStack(spacing: Space.s) {
                DatePicker(tr("Reminder"), selection: $date, in: Date()...).labelsHidden()
                ActionButton(title: tr("Set")) { ClipReminders.shared.set(item, at: date) }
            }
            if let app {
                Toggle(tr("When I return to %@", app),
                       isOn: Binding(get: { item.remindOnReturn }, set: { ClipReminders.shared.setOnReturn(item, $0) }))
                    .font(.nlBody).foregroundStyle(theme.text)
            }
        }
    }

    private func extra(_ e: Extra) -> Binding<Bool> { Binding(get: { opens == e }, set: { opens = $0 ? e : nil }) }

    private func saveTrigger() {
        triggerTaken = !store.setTrigger(item, trigger)
        if !triggerTaken { TextExpander.shared.refresh() }
    }
}

/// Plusieurs clips choisis : ce qu'ils sont, dans l'ordre, et ce qu'on peut en faire ensemble.
struct MultiInspector: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    @State private var confirms = false
    @Environment(\.theme) private var theme

    var body: some View {
        let items = state.days.flatMap { $0 }.filter(state.selection.contains).compactMap(store.item)
        let mergeable = !items.contains { $0.kind == .combo }
        let editable = !items.contains(where: \.isLocked)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text(tr("%d clips selected", items.count)).font(.nlSection).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
                    Spacer()
                    RoundButton(symbol: "xmark", help: tr("Deselect")) { state.clearSelection() }
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(Array(items.prefix(8).enumerated()), id: \.element.id) { i, it in PartRow(item: it, number: i + 1) }
                    if items.count > 8 { Text(tr("and %d more", items.count - 8)).font(.nlBody).foregroundStyle(theme.textSecondary) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ActionButton(title: tr("Combine into one multi-clip"), primary: true, strong: true) {
                        if let c = store.makeCombo(items.map(\.id)) { state.reveal(c.id) }
                    }
                    .disabled(!mergeable).opacity(mergeable ? 1 : 0.45)
                    Text(!mergeable ? tr("A multi-clip can't contain another one.")
                         : items.contains(where: \.sensitive) ? tr("In this order. It will be hidden too, because one of them is sensitive.")
                         : tr("In this order."))
                        .font(.nlMeta).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Rectangle().fill(theme.line).frame(height: 1)
                if !editable {
                    Text(tr("Items marked “To review” can't be changed until you decide."))
                        .font(.nlMeta).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
                FlowLayout(spacing: Space.s) {
                    if editable { ActionButton(title: tr("Add to favorites")) { for it in items where !it.pinned { store.togglePin(it) } } }
                    if editable, !store.collections.isEmpty {
                        ActionMenu(title: tr("Add to collection")) {
                            ForEach(store.collections) { c in
                                Button(c.name) { for it in items where !it.collections.contains(c.id) { store.toggle(it, in: c) } }
                            }
                        }
                    }
                    ActionButton(title: tr("Delete…")) { confirms = true }
                }
            }
            .padding(.horizontal, Space.l).padding(.top, 20).padding(.bottom, Space.l)
        }
        .scrollIndicators(.never)
        .alert(tr("Delete %d clips?", items.count), isPresented: $confirms) {
            Button(tr("Delete"), role: .destructive) {
                items.forEach(store.remove)
                state.clearSelection()
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { Text(tr("This can't be undone.")) }
    }
}

/// Un clip sur une ligne : son symbole et son nom, jamais son texte s'il est masqué.
private struct PartRow: View {
    let item: ClipItem
    var number: Int?
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s) {
            if let number { Text("\(number)").font(.nlBody.monospacedDigit()).foregroundStyle(theme.textSecondary).frame(width: 14, alignment: .trailing) }
            Image(systemName: item.isMasked ? "lock.fill" : item.kind.symbol).font(.system(size: 12)).foregroundStyle(theme.textSecondary).frame(width: 18)
            Text(item.headline).font(.nlBody).foregroundStyle(theme.text).lineLimit(1).truncationMode(.tail)
        }
        .accessibilityElement(children: .combine)
    }
}
