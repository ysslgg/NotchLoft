import AppKit
import QuickLookThumbnailing
import SwiftUI

// Interface du presse-papiers dans l'encoche : recherche et actions dans les « ailes » de part et
// d'autre de l'encoche physique, puces de filtre, puis une rangée de cartes remplies par leur contenu.

enum ClipStyle {
    static let chipFill = Color.white.opacity(0.12)
    static let chipHover = Color.white.opacity(0.2)
    static let cardRadius: CGFloat = 14
    static let previewHeight: CGFloat = 236
    static let previewGap: CGFloat = 8

    static func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return tr("Today") }
        if cal.isDateInYesterday(d) { return tr("Yesterday") }
        let f = DateFormatter()
        f.locale = Locale(identifier: Settings.shared.language.rawValue)
        f.setLocalizedDateFormatFromTemplate(cal.isDate(d, equalTo: Date(), toGranularity: .year) ? "EEEEdMMMM" : "dMMMMyyyy")
        return f.string(from: d).capitalized
    }
}

/// Contenu complet de la page presse-papiers (encoche au survol, ou collage rapide au clavier).
struct ClipPanelContent: View {
    @ObservedObject var store: ClipboardStore
    let geometry: NotchGeometry
    let width: CGFloat
    let accent: Color
    /// Collage rapide : vraie zone de recherche, cartes numérotées, sélection au clavier.
    var quick = false
    /// Autres outils de l'encoche (boutons ronds) ; vide dans le collage rapide.
    var tools: [NotchPage] = []
    var onTool: ((NotchPage) -> Void)?
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared
    @FocusState private var focused: Bool
    @StateObject private var clearConfirm = HoverBox()

    var body: some View {
        let items = browse.list(store)
        let wing = max(140, (width - geometry.notchWidth) / 2)
        VStack(alignment: .leading, spacing: 0) {
            // Ailes : recherche à gauche, actions à droite
            HStack(spacing: 0) {
                search.frame(width: wing - ToolStyle.inset, alignment: .leading).padding(.leading, ToolStyle.inset)
                Spacer(minLength: geometry.notchWidth)
                actions.frame(width: wing - ToolStyle.inset, alignment: .trailing).padding(.trailing, ToolStyle.inset)
            }
            .frame(height: max(geometry.notchHeight, 30))
            .padding(.top, 4)
            .notchAppear(0)

            ClipFilterRow(store: store, accent: accent, tools: tools, onTool: onTool)
                .frame(height: 34)
                .padding(.top, 6)
                .notchAppear(1)

            HStack {
                if let toast = store.toast {
                    Text(toast).foregroundStyle(accent).transition(.opacity)
                } else if let first = items.first {
                    Text(settings.pauseCapture ? tr("Paused") + " · " + ClipStyle.dayLabel(first.date)
                                               : ClipStyle.dayLabel(first.date))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if store.comboDraft.count >= 2 {
                    Button { store.makeCombo() } label: {
                        Text(tr("Combine %d", store.comboDraft.count))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8).frame(height: 18)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(PressStyle())
                    .hoverLabel(tr("Merge the selected clips into one card"))
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 24)
            .frame(height: 22)
            .animation(.easeOut(duration: 0.15), value: store.toast)
            .notchAppear(2)

            ClipStrip(store: store, items: items, accent: accent, selected: quick ? browse.selected : nil,
                      onPick: quick ? { QuickPaste.shared.pick($0) } : nil)
                .frame(height: settings.clipCardSize.card.height + 8)

            if quick {
                Text(tr("← → choose · Space preview · ↩ paste · ⇧↩ plain text · ⌘⌫ delete · esc"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            guard quick else { return }
            // Le champ ne peut prendre le focus qu'une fois le panneau devenu fenêtre clé.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true }
        }
    }

    @ViewBuilder private var search: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            if quick {
                TextField(tr("Search"), text: $browse.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white)
                    .focused($focused)
            } else {
                Text(tr("Search")).font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !quick { QuickPaste.shared.show() } }
        .hoverLabel(tr("Search (%@)", settings.quickPasteShortcut.label))
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if !clearConfirm.on {
                RoundButton(symbol: "square.and.pencil", help: tr("New note")) {
                    let n = store.addNote()
                    ClipLibrary.shared.show(select: n.id)
                }
                RoundButton(symbol: "text.viewfinder", help: tr("Capture text from the screen")) {
                    QuickPaste.shared.close()
                    CaptureTools.captureText(store: store)
                }
            }
            RoundButton(symbol: "eyedropper", help: tr("Pick a color on screen")) {
                QuickPaste.shared.close()
                CaptureTools.pickColor(store: store)
            }
            RoundButton(symbol: "arrow.up.right", help: tr("Open the library")) { ClipLibrary.shared.show() }
            ClearAllButton(store: store, confirm: clearConfirm)
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: clearConfirm.on)
    }
}

/// Vider le presse-papiers : un premier clic demande confirmation, le second efface (favoris gardés).
/// Clic droit : tout effacer, favoris compris.
struct ClearAllButton: View {
    @ObservedObject var store: ClipboardStore
    /// État « confirmer ? », partagé avec la rangée pour libérer de la place.
    @ObservedObject var confirm: HoverBox

    var body: some View {
        Group {
            if confirm.on {
                Button {
                    store.clearAll()
                    confirm.on = false
                } label: {
                    Text(tr("Clear all?")).font(.system(size: 11.5, weight: .bold)).foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Capsule().fill(Color(red: 0.9, green: 0.25, blue: 0.25)))
                }
                .buttonStyle(PressStyle())
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                RoundButton(symbol: "trash", help: tr("Clear all")) {
                    confirm.on = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirm.on = false }
                }
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: confirm.on)
        .contextMenu {
            Button(tr("Clear history (keep favorites)")) { store.clearAll() }
            Button(tr("Clear everything, favorites included")) { store.clearAll(keepFavorites: false) }
        }
    }
}

/// Bouton rond gris (style des actions de l'encoche).
struct RoundButton: View {
    let symbol: String
    let help: String
    var on = false
    var size: CGFloat = 28
    let action: () -> Void
    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .foregroundStyle(on ? Color.black : .white.opacity(0.92))
                .frame(width: size, height: size)
                .background(Circle().fill(on ? Color.white : (hover.on ? ClipStyle.chipHover : ClipStyle.chipFill)))
                .contentShape(Circle())
                .scaleEffect(hover.on && !on ? 1.08 : 1)
        }
        .buttonStyle(PressStyle())
        .hoverAlways { hover.on = $0 }
        .hoverLabel(help)
        .animation(.spring(response: 0.28, dampingFraction: 0.65), value: hover.on)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: on)
    }
}

/// Rangée sous les ailes : favoris et autres outils en boutons ronds, puis puces de filtre.
struct ClipFilterRow: View {
    @ObservedObject var store: ClipboardStore
    let accent: Color
    var tools: [NotchPage] = []
    var onTool: ((NotchPage) -> Void)?
    @ObservedObject private var browse = ClipBrowse.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let kinds = ClipKind.allCases.filter { k in store.items.contains { $0.kind == k } }
        let apps = Array(store.sourceApps.prefix(4))
        HStack(spacing: 6) {
            // Mêmes boutons d'outils que sur les autres onglets (le presse-papiers en blanc), puis les favoris.
            ForEach(tools) { p in
                RoundButton(symbol: p.symbol, help: p.title, on: p == .clipboard) { onTool?(p) }
            }
            if !tools.isEmpty {
                Capsule().fill(.white.opacity(0.18)).frame(width: 1.5, height: 18).padding(.horizontal, 2)
            }
            RoundButton(symbol: "star.fill", help: tr("Favorites"), on: browse.favorites) { browse.favorites.toggle() }
            if settings.showClipFilters {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Pill(label: tr("All"), on: !browse.isFiltered) { browse.clearFilters() }
                        ForEach(store.collections) { c in
                            Pill(label: c.name, on: browse.collection == c.id) {
                                browse.collection = browse.collection == c.id ? nil : c.id
                            }
                        }
                        ForEach(kinds) { k in
                            Pill(label: k.title, on: browse.kind == k) { browse.kind = browse.kind == k ? nil : k }
                        }
                        ForEach(apps, id: \.bundle) { a in
                            Pill(label: a.name, icon: ClipFormat.appIcon(a.bundle), on: browse.app == a.bundle) {
                                browse.app = browse.app == a.bundle ? nil : a.bundle
                            }
                        }
                    }
                }
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.93),
                                             .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            } else {
                Spacer()
            }
            RoundButton(symbol: "plus", help: tr("New collection")) { ClipLibrary.shared.show(newCollection: true) }
        }
        .padding(.horizontal, 20)
    }
}

/// Puce de filtre : blanche quand elle est active.
struct Pill: View {
    let label: String
    var icon: NSImage?
    let on: Bool
    let action: () -> Void
    @StateObject private var hover = HoverBox()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 15, height: 15) }
                Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(on ? Color.black : .white.opacity(0.92))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(on ? Color.white : (hover.on ? ClipStyle.chipHover : ClipStyle.chipFill)))
            .contentShape(Capsule())
            .scaleEffect(hover.on && !on ? 1.04 : 1)
        }
        .buttonStyle(PressStyle())
        .hoverAlways { hover.on = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.65), value: hover.on)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: on)
    }
}

// MARK: - Rangée de cartes

struct ClipStrip: View {
    @ObservedObject var store: ClipboardStore
    let items: [ClipItem]
    let accent: Color
    let selected: UUID?
    var onPick: ((ClipItem) -> Void)?
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let card = settings.clipCardSize.card
        if items.isEmpty {
            Text(store.items.isEmpty ? tr("Copy anything and it shows up here.") : tr("No clip matches."))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                            if i > 0, !Calendar.current.isDate(it.date, inSameDayAs: items[i - 1].date) {
                                DaySeparator(label: ClipStyle.dayLabel(it.date), height: card.height)
                            }
                            ClipCard(item: it, store: store, accent: accent, size: card,
                                     shortcut: shortcutNumber(it), selected: selected == it.id, onPick: onPick)
                                .id(it.id)
                                .transition(.card)
                                .notchAppear(3 + i)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                    .animation(.spring(response: 0.42, dampingFraction: 0.78), value: items.map(\.id))
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                             .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .onChange(of: selected) { _, id in
                    guard let id else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }

    /// Les 10 copies les plus récentes ont un raccourci ⌃⌘1…9, 0.
    private func shortcutNumber(_ it: ClipItem) -> Int? {
        guard settings.clipShortcuts, let i = store.items.prefix(10).firstIndex(where: { $0.id == it.id }) else { return nil }
        return (i + 1) % 10
    }
}

private struct DaySeparator: View {
    let label: String
    let height: CGFloat
    var body: some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 14, height: 70)
            Capsule().fill(.white.opacity(0.12)).frame(width: 1.5)
        }
        .frame(width: 14, height: height)
    }
}

struct ClipCard: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let accent: Color
    let size: CGSize
    var shortcut: Int?
    var selected = false
    var onPick: ((ClipItem) -> Void)?
    /// Dans une vraie fenêtre (bibliothèque), le survol natif de SwiftUI fonctionne.
    var nativeHover = false
    /// ⌘-clic (par défaut : ajoute à la multi-copie).
    var onCommandPick: ((ClipItem) -> Void)?
    @StateObject private var hover = HoverBox()

    private var r: CGFloat { ClipStyle.cardRadius }

    var body: some View {
        let inCombo = store.comboDraft.contains(item.id)
        ZStack(alignment: .bottomLeading) {
            ClipFill(item: item, store: store, accent: accent, size: size)
                .frame(width: size.width, height: size.height)
                .clipped()
            // Dégradé et légende en bas de la carte
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.35),
                                   .init(color: .black.opacity(0.82), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                if !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    if let icon = ClipFormat.appIcon(item.appBundle) {
                        Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                    }
                    Text(ClipFormat.relative(item.date))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let t = item.trigger {
                        Text(t).font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white).lineLimit(1)
                            .padding(.horizontal, 4).frame(height: 15)
                            .background(RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.85)))
                    } else if let shortcut {
                        Text("⌃⌘\(shortcut)")
                            .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 4).frame(height: 15)
                            .background(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.55)))
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 7)
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) {
            if store.copiedID == item.id {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 22, height: 22).background(Circle().fill(.white)).padding(6)
            } else if hover.on {
                HStack(spacing: 4) {
                    circle("eye") { ClipBrowse.shared.previewID = item.id }
                        .hoverLabel(tr("Preview"))
                    circle(item.pinned ? "star.fill" : "star") { store.togglePin(item) }
                        .hoverLabel(item.pinned ? tr("Remove from favorites") : tr("Add to favorites"))
                    circle("trash") {
                        if ClipBrowse.shared.previewID == item.id { ClipBrowse.shared.previewID = nil }
                        withAnimation(.easeOut(duration: 0.2)) { store.remove(item) }
                    }
                    .hoverLabel(tr("Delete"))
                }
                .padding(6)
                .transition(.opacity)
            } else if item.pinned || item.reminder != nil || item.remindOnReturn {
                HStack(spacing: 3) {
                    if item.reminder != nil || item.remindOnReturn { Image(systemName: "bell.fill") }
                    if item.pinned { Image(systemName: "star.fill") }
                }
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).frame(height: 18)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(6)
            }
        }
        .overlay(alignment: .topLeading) {
            if inCombo {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(.white, accent)
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: r, style: .continuous)
            .strokeBorder(selected || inCombo ? accent : .white.opacity(0.1), lineWidth: selected || inCombo ? 2.5 : 0.5))
        .scaleEffect(hover.on ? 1.025 : 1)
        .animation(.easeOut(duration: 0.12), value: hover.on)
        .contentShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        .modifier(CardHover(native: nativeHover, box: hover))
        .onTapGesture {
            if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.command) {
                if let onCommandPick { onCommandPick(item) } else { store.toggleCombo(item) }
                return
            }
            if let onPick { onPick(item) } else { store.activate(item) }
        }
        .onDrag { ClipDrag.provider(item, store: store) }
        .contextMenu { ClipMenu(item: item, store: store) }
        .help(Settings.shared.clipClick == .paste ? tr("Click: paste · ⌘-click: multi-copy · Drag: drop anywhere")
                                                  : tr("Click: copy · ⌘-click: multi-copy · Drag: drop anywhere"))
    }

    private var caption: String {
        if item.sensitive { return tr("Sensitive content") }
        switch item.kind {
        case .color: return item.text.uppercased()
        case .link: return item.text.replacingOccurrences(of: "https://", with: "")
        // Texte et code : le contenu remplit déjà la carte, on n'affiche que le nom éventuel.
        case .text, .code: return item.title ?? ""
        default: return item.headline
        }
    }

    private func circle(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.black.opacity(0.62)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
    }
}

private struct CardHover: ViewModifier {
    let native: Bool
    let box: HoverBox
    func body(content: Content) -> some View {
        if native { content.onHover { box.on = $0 } } else { content.hoverAlways { box.on = $0 } }
    }
}

/// Fond d'une carte : le contenu lui-même (image, couleur, aperçu du fichier, texte).
struct ClipFill: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let accent: Color
    let size: CGSize

    var body: some View {
        if item.isMasked {
            ZStack {
                Color(white: 0.16)
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 18)).foregroundStyle(.white.opacity(0.7))
                    Text(String(repeating: "•", count: min(10, item.text.count))).foregroundStyle(.white.opacity(0.5))
                }
                .offset(y: -12)
            }
        } else {
            switch item.kind {
            case .image:
                if let img = store.thumbnail(item) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color(white: 0.16)
                }
            case .color:
                item.color ?? .gray
            case .file:
                FileThumb(url: item.fileURLs.first, size: size)
            case .link:
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(white: 0.2), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: "globe").font(.system(size: 20, weight: .light)).foregroundStyle(.white.opacity(0.85))
                        Text(URL(string: item.text)?.host ?? item.text)
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(10)
                }
            case .code:
                ZStack(alignment: .topLeading) {
                    Color(red: 0.1, green: 0.11, blue: 0.14)
                    Text(item.text)
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(Color(red: 0.72, green: 0.88, blue: 1))
                        .lineLimit(9)
                        .padding(8)
                }
            case .combo:
                ZStack(alignment: .topLeading) {
                    Color(white: 0.17)
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 22)).foregroundStyle(accent).padding(10)
                }
            case .text:
                ZStack(alignment: .topLeading) {
                    Color(white: 0.17)
                    Text(item.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(5)
                        .padding(9)
                }
            }
        }
    }
}

/// Miniature Quick Look d'un fichier (aperçu réel du document, sinon son icône).
struct FileThumb: View {
    let url: URL?
    let size: CGSize
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color(white: 0.92)
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 44, height: 44)
                    .offset(y: -10)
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

/// Grand aperçu d'un clip, dans un second bloc noir sous l'encoche (œil ou barre d'espace).
struct ClipPreviewBox: View {
    let item: ClipItem
    @ObservedObject var store: ClipboardStore
    let accent: Color
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: item.kind.symbol).font(.system(size: 10, weight: .semibold))
                    Text(item.kind.singular).font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(ClipStyle.chipFill))
                if let icon = ClipFormat.appIcon(item.appBundle) {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text([item.appName, ClipFormat.relative(item.date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                Spacer()
                HStack(spacing: 0) {
                Button { store.copy(item) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.copiedID == item.id ? "checkmark" : "doc.on.doc")
                        Text(store.copiedID == item.id ? tr("Copied") : tr("Copy"))
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.leading, 10).padding(.trailing, 4).frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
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
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .padding(.trailing, 8)
                .frame(height: 26)
                }
                .background(Capsule().fill(ClipStyle.chipFill))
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
        .padding(14)
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            HStack(alignment: .top, spacing: 12) {
                if let img = store.image(item) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                infoTable([(tr("Size"), ClipFormat.detail(item)),
                           (tr("Text"), item.ocr.map { String($0.prefix(160)) } ?? "—")])
                    .frame(width: 190)
            }
        case .color:
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(item.color ?? .gray).frame(height: 64)
                if let ns = ClipDetect.parseColor(item.text) {
                    infoTable([(tr("Saved"), item.text)] + ColorFormats.all(ns))
                }
            }
        case .file:
            HStack(alignment: .top, spacing: 12) {
                FileThumb(url: item.fileURLs.first, size: CGSize(width: 200, height: 150))
                    .frame(width: 200, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                infoTable(item.fileURLs.prefix(5).map { ($0.lastPathComponent, $0.deletingLastPathComponent().path) })
            }
        default:
            ScrollView {
                Text(item.isLocked ? tr("Hidden: this multi-clip may contain sensitive text. Open it in the library to delete it or mark it as not sensitive.")
                     : item.sensitive ? tr("Sensitive content: hidden and never saved to disk.") : item.text)
                    .font(item.kind == .code ? .system(size: 11, design: .monospaced) : .system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.92))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.11)))
        }
    }

    private func infoTable(_ rows: [(String, String)]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0).foregroundStyle(.white.opacity(0.45))
                    Text(row.1).foregroundStyle(.white.opacity(0.9)).lineLimit(3).textSelection(.enabled)
                }
            }
        }
        .font(.system(size: 11, design: .monospaced))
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
