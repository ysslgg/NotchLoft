import AppKit
import SwiftUI

/// Fenêtre « Bibliothèque » : parcourir, organiser et modifier tout l'historique.
@MainActor
final class ClipLibrary: NSObject, NSWindowDelegate {
    static let shared = ClipLibrary()
    weak var store: ClipboardStore?
    private var window: NSWindow?
    let state = LibraryState()

    func show(select id: UUID? = nil, newCollection: Bool = false, review: Bool = false) {
        guard let store else { return }
        QuickPaste.shared.close()
        if let id { state.selection = [id]; state.section = .all }
        if review, let first = store.toReview.first { state.selection = [first.id]; state.section = .review; state.query = "" }
        state.wantsNewCollection = newCollection
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = tr("Clipboard library")
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 860, height: 500)
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = .black
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("NotchLoftLibrary")
            window = w
        }
        window?.contentView = NSHostingView(rootView: LibraryView(store: store, state: state))
        if let window { WindowActivation.bringForward(window) }
    }

    func windowWillClose(_ notification: Notification) {
        // Libère la vue (et ses images) ; la fenêtre sera reconstruite à la prochaine ouverture.
        window?.contentView = nil
        if let window { WindowActivation.closed(window) }
    }
}

enum LibrarySection: Hashable {
    case all, favorites, shortcuts, reminders, review, kind(ClipKind), app(String), collection(UUID)
}

@MainActor
final class LibraryState: ObservableObject {
    @Published var section: LibrarySection = .all
    @Published var query = ""
    @Published var selection: Set<UUID> = []
    @Published var newCollection = ""
    @Published var wantsNewCollection = false
}

struct LibraryView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var state: LibraryState
    @ObservedObject private var settings = Settings.shared
    @FocusState private var newFocused: Bool
    @StateObject private var clearConfirm = HoverBox()

    private var items: [ClipItem] {
        switch state.section {
        case .all: store.filtered(query: state.query)
        case .favorites: store.filtered(favorites: true, query: state.query)
        case .shortcuts: store.filtered(shortcuts: true, query: state.query)
        case .reminders: store.filtered(reminders: true, query: state.query)
        case .review: store.filtered(review: true, query: state.query)
        case .kind(let k): store.filtered(kind: k, query: state.query)
        case .app(let a): store.filtered(app: a, query: state.query)
        case .collection(let c): store.filtered(collection: c, query: state.query)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 220)
                .background(Color(white: 0.06))
            VStack(spacing: 0) {
                topBar
                chips
                grid
            }
            .background(Color.black)
            if state.selection.count == 1, let id = state.selection.first, let it = store.item(id) {
                ClipDetail(item: it, store: store)
                    .frame(width: 330)
                    .background(Color(white: 0.06))
                    .id(id)
            } else if state.selection.count > 1 {
                multiPanel.frame(width: 330).background(Color(white: 0.06))
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .id(settings.language.rawValue)
        .onAppear { if state.wantsNewCollection { newFocused = true } }
        .onChange(of: state.wantsNewCollection) { _, on in if on { newFocused = true } }
    }

    // MARK: Barre latérale

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Spacer().frame(height: 44)
                row(tr("All clips"), "tray.full", .all, store.items.count)
                row(tr("Favorites"), "star", .favorites, store.items.filter(\.pinned).count)
                row(tr("Text shortcuts"), "keyboard", .shortcuts, store.items.filter { $0.trigger != nil }.count)
                row(tr("Reminders"), "bell", .reminders, store.items.filter { $0.reminder != nil || $0.remindOnReturn }.count)
                let review = store.toReview.count
                if review > 0 || state.section == .review { row(tr("To review"), "exclamationmark.shield", .review, review) }

                header(tr("Collections"))
                ForEach(store.collections) { c in
                    row(c.name, c.symbol, .collection(c.id), store.items.filter { $0.collections.contains(c.id) }.count)
                        .contextMenu {
                            Button(tr("Delete collection")) {
                                if state.section == .collection(c.id) { state.section = .all }
                                store.deleteCollection(c)
                            }
                        }
                }
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                        .frame(width: 18)
                    TextField(tr("New collection"), text: $state.newCollection)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .focused($newFocused)
                        .onSubmit {
                            if let c = store.addCollection(state.newCollection) { state.section = .collection(c.id) }
                            state.newCollection = ""
                            state.wantsNewCollection = false
                        }
                }
                .padding(.horizontal, 10).frame(height: 30)
                // Exemples à un clic pendant la saisie d'une nouvelle collection.
                if newFocused || state.wantsNewCollection {
                    let taken = Set(store.collections.map { $0.name.lowercased() })
                    let ideas = ClipboardStore.suggestions.filter { !taken.contains($0.name.lowercased()) }
                    if !ideas.isEmpty {
                        Text(tr("Ideas")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
                            .padding(.horizontal, 10).padding(.top, 2)
                        FlowLayout(spacing: 5) {
                            ForEach(ideas, id: \.name) { idea in
                                Button {
                                    if let c = store.addCollection(idea.name, symbol: idea.symbol) {
                                        state.section = .collection(c.id)
                                    }
                                    state.newCollection = ""
                                    state.wantsNewCollection = false
                                } label: {
                                    Label(idea.name, systemImage: idea.symbol)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .padding(.horizontal, 8).frame(height: 24)
                                        .background(Capsule().fill(ClipStyle.chipFill))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10).padding(.bottom, 4)
                    }
                }

                header(tr("Types"))
                ForEach(ClipKind.allCases) { k in
                    let n = store.items.filter { $0.kind == k }.count
                    if n > 0 { row(k.title, k.symbol, .kind(k), n) }
                }

                header(tr("Apps"))
                ForEach(store.sourceApps, id: \.bundle) { a in
                    row(a.name, nil, .app(a.bundle), a.count, icon: ClipFormat.appIcon(a.bundle))
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
            .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 4)
    }

    private func row(_ title: String, _ symbol: String?, _ s: LibrarySection, _ n: Int, icon: NSImage? = nil) -> some View {
        let on = state.section == s
        return Button {
            state.section = s
            state.selection = []
        } label: {
            HStack(spacing: 8) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 16, height: 16).frame(width: 18) }
                else if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 18)
                }
                Text(title).font(.system(size: 12.5, weight: on ? .semibold : .regular)).lineLimit(1)
                Spacer()
                Text("\(n)").font(.system(size: 11).monospacedDigit()).foregroundStyle(on ? .black.opacity(0.5) : .white.opacity(0.35))
            }
            .foregroundStyle(on ? Color.black : .white.opacity(0.88))
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.white : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Barre du haut

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                TextField(tr("Search clips, text in images, apps…"), text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Capsule().fill(ClipStyle.chipFill))
            libButton("square.and.pencil", tr("New note")) { state.selection = [store.addNote().id]; state.section = .all }
            libButton("text.viewfinder", tr("Capture text from the screen")) { CaptureTools.captureText(store: store) }
            libButton("eyedropper", tr("Pick a color on screen")) { CaptureTools.pickColor(store: store) }
            libButton(settings.pauseCapture ? "play.fill" : "pause.fill",
                      settings.pauseCapture ? tr("Resume capture") : tr("Pause capture")) { settings.pauseCapture.toggle() }
            ClearAllButton(store: store, confirm: clearConfirm)
        }
        .padding(.horizontal, 18)
        .padding(.top, 34)
        .padding(.bottom, 10)
    }

    private func libButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Circle().fill(ClipStyle.chipFill))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                libPill(tr("All"), .all)
                libPill(tr("Favorites"), .favorites)
                ForEach(store.collections) { c in libPill(c.name, .collection(c.id)) }
                ForEach(ClipKind.allCases.filter { k in store.items.contains { $0.kind == k } }) { k in libPill(k.title, .kind(k)) }
            }
            .padding(.horizontal, 18)
        }
        .frame(height: 40)
    }

    private func libPill(_ t: String, _ s: LibrarySection) -> some View {
        let on = state.section == s
        return Button { state.section = s; state.selection = [] } label: {
            Text(t).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? Color.black : .white.opacity(0.92))
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(on ? Color.white : ClipStyle.chipFill))
        }
        .buttonStyle(.plain)
    }

    // MARK: Grille

    private var grid: some View {
        let list = items
        let days = Dictionary(grouping: list) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        return ScrollView {
            if list.isEmpty {
                Text(store.items.isEmpty ? tr("Copy anything and it shows up here.") : tr("No clip matches."))
                    .foregroundStyle(.secondary)
                    .padding(.top, 80)
            }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(days, id: \.key) { day, dayItems in
                    Text(ClipStyle.dayLabel(day)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 6)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 176, maximum: 230), spacing: 12)], spacing: 12) {
                        ForEach(dayItems) { it in card(it, list: list) }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
    }

    private func card(_ it: ClipItem, list: [ClipItem]) -> some View {
        ClipCard(item: it, store: store, accent: settings.accentColor, size: CGSize(width: 184, height: 136),
                 selected: state.selection.contains(it.id),
                 onPick: { picked in
                     if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift), let last = state.selection.first,
                        let a = list.firstIndex(where: { $0.id == last }),
                        let b = list.firstIndex(where: { $0.id == picked.id }) {
                         state.selection = Set(list[min(a, b)...max(a, b)].map(\.id))
                     } else {
                         state.selection = [picked.id]
                     }
                 },
                 nativeHover: true,
                 onCommandPick: { picked in
                     if state.selection.contains(picked.id) { state.selection.remove(picked.id) }
                     else { state.selection.insert(picked.id) }
                 })
            .simultaneousGesture(TapGesture(count: 2).onEnded { store.copy(it) })
    }

    private var multiPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer().frame(height: 30)
            Text(tr("%d clips selected", state.selection.count)).font(.headline)
            Button {
                let ordered = items.filter { state.selection.contains($0.id) }.map(\.id)
                if let c = store.makeCombo(ordered) { state.selection = [c.id] }
            } label: { Label(tr("Combine into one multi-clip"), systemImage: "square.stack.3d.up") }
            Menu(tr("Add to collection")) {
                ForEach(store.collections) { c in
                    Button(c.name) {
                        for id in state.selection {
                            if let it = store.item(id), !it.collections.contains(c.id) { store.toggle(it, in: c) }
                        }
                    }
                }
            }
            Button {
                for id in state.selection { if let it = store.item(id), !it.pinned { store.togglePin(it) } }
            } label: { Label(tr("Add to favorites"), systemImage: "star") }
            Button(role: .destructive) {
                for id in state.selection { if let it = store.item(id) { store.remove(it) } }
                state.selection = []
            } label: { Label(tr("Delete"), systemImage: "trash") }
            Spacer()
        }
        .padding(16)
    }
}

// MARK: - Détail d'un clip

private struct ClipDetail: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    @State private var text = ""
    @State private var title = ""
    @State private var trigger = ""
    @State private var triggerTaken = false
    @State private var date = Date().addingTimeInterval(3600)
    /// Choix en attente de confirmation pour un multi-clip à vérifier.
    private enum Decision { case delete, safe }
    @State private var decision: Decision?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: item.kind.symbol)
                    Text(item.kind.title).font(.headline)
                    Spacer()
                    Button { store.togglePin(item) } label: {
                        Image(systemName: item.pinned ? "star.fill" : "star")
                    }
                    .buttonStyle(.borderless)
                    .help(item.pinned ? tr("Remove from favorites") : tr("Add to favorites"))
                }
                if !item.isLocked {
                    TextField(tr("Name (optional)"), text: $title)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { store.update(item.id) { $0.title = title.isEmpty ? nil : title } }
                }

                preview

                info

                GroupBox(tr("Text shortcut")) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField(";hello", text: $trigger)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.body, design: .monospaced))
                                .onSubmit(saveTrigger)
                            Button(tr("Save"), action: saveTrigger)
                        }
                        Text(triggerTaken ? tr("This shortcut is already used by another clip.")
                             : tr("Type it anywhere: it's replaced by this clip. Needs Accessibility access."))
                            .font(.caption).foregroundStyle(triggerTaken ? .red : .secondary)
                    }
                    .padding(4)
                }

                GroupBox(tr("Collections")) {
                    VStack(alignment: .leading) {
                        if store.collections.isEmpty {
                            Text(tr("No collection yet: create one in the sidebar."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(store.collections) { c in
                            Toggle(isOn: Binding(get: { item.collections.contains(c.id) },
                                                 set: { _ in store.toggle(item, in: c) })) {
                                Label(c.name, systemImage: c.symbol)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                GroupBox(tr("Reminder")) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let r = item.reminder {
                            HStack {
                                Text(ClipReminders.format(r))
                                Spacer()
                                Button(tr("Cancel")) { ClipReminders.shared.set(item, at: nil) }
                            }
                        }
                        Menu(tr("Remind me")) {
                            ForEach(ClipReminders.Preset.allCases) { p in
                                Button(p.label) { ClipReminders.shared.set(item, at: p.date) }
                            }
                        }
                        HStack {
                            DatePicker("", selection: $date, in: Date()...).labelsHidden()
                            Button(tr("Set")) { ClipReminders.shared.set(item, at: date) }
                        }
                        if let app = item.appName, item.appBundle != Bundle.main.bundleIdentifier {
                            Toggle(tr("When I return to %@", app),
                                   isOn: Binding(get: { item.remindOnReturn },
                                                 set: { ClipReminders.shared.setOnReturn(item, $0) }))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                HStack {
                    Button(tr("Copy")) { store.copy(item) }.keyboardShortcut("c")
                    if ![.image, .file, .combo].contains(item.kind) {
                        Menu(tr("Copy as")) {
                            ForEach(CopyStyle.allCases.dropFirst()) { st in Button(st.label) { store.copy(item, style: st) } }
                        }
                        .fixedSize()
                    }
                    Spacer()
                    Button(role: .destructive) {
                        if item.isLocked { decision = .delete } else { store.remove(item) }
                    } label: { Image(systemName: "trash") }
                }
            }
            .padding(16)
            .padding(.top, 26)
        }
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

    private func saveTrigger() {
        triggerTaken = !store.setTrigger(item, trigger)
        if !triggerTaken { TextExpander.shared.refresh() }
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .image:
            if let img = store.image(item) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if let ocr = item.ocr, !ocr.isEmpty {
                Text(tr("Text found in the image")).font(.caption.bold()).foregroundStyle(.secondary)
                Text(ocr).font(.caption).textSelection(.enabled)
                Button(tr("Copy this text")) { store.addCaptured(text: ocr, kind: .text) }
            }
        case .color:
            RoundedRectangle(cornerRadius: 10).fill(item.color ?? .gray).frame(height: 90)
            if let ns = ClipDetect.parseColor(item.text)?.usingColorSpace(.sRGB) {
                let rgb = "rgb(\(Int(ns.redComponent * 255)), \(Int(ns.greenComponent * 255)), \(Int(ns.blueComponent * 255)))"
                HStack {
                    Button(ClipDetect.hex(ns)) { store.addCaptured(text: ClipDetect.hex(ns), kind: .color) }
                    Button(rgb) { store.addCaptured(text: rgb, kind: .color) }
                }
                .font(.system(.caption, design: .monospaced))
            }
        case .file:
            VStack(alignment: .leading) {
                ForEach(item.fileURLs, id: \.self) { u in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 22, height: 22)
                        Text(u.lastPathComponent).lineLimit(1)
                        Spacer()
                        Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.borderless)
                    }
                }
            }
        case .combo where item.isLocked:
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("This multi-clip may contain sensitive text"), systemImage: "exclamationmark.shield.fill")
                    .font(.callout.bold()).foregroundStyle(.orange)
                Text(tr("It was created by an earlier version. Its content is hidden, but it stays saved on this Mac until you delete it."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("Delete…")) { decision = .delete }
                    Button(tr("Not sensitive…")) { decision = .safe }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        case .combo:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.parts ?? [], id: \.self) { id in
                    if let p = store.item(id) {
                        Label(p.sensitive ? tr("Sensitive content") : p.headline,
                              systemImage: p.sensitive ? "lock.fill" : p.kind.symbol).lineLimit(1)
                    }
                }
            }
        default:
            if item.sensitive {
                Label(tr("Sensitive content: hidden and never saved to disk."), systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // Éditeur de texte macOS : Outils d'écriture (Apple Intelligence) disponibles au clic droit.
            TextEditor(text: $text)
                .font(item.kind == .code ? .system(.body, design: .monospaced) : .body)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            if text != item.text {
                Button(tr("Save changes")) { store.setText(item, text) }
            }
        }
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let a = item.appName {
                HStack(spacing: 5) {
                    if let icon = ClipFormat.appIcon(item.appBundle) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
                    Text(a)
                }
            }
            Text(ClipReminders.format(item.date))
            Text(ClipFormat.detail(item))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
