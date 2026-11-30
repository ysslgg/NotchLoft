import AppKit
import ApplicationServices
import SwiftUI
import UserNotifications

// MARK: - Autorisations

/// Accès macOS utiles à NotchLoft : ce qu'ils permettent, leur état et comment les accorder.
enum Permission: String, CaseIterable, Identifiable {
    case accessibility, inputMonitoring, screenRecording, notifications, screenshots
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .accessibility: "hand.tap"
        case .inputMonitoring: "keyboard"
        case .screenRecording: "text.viewfinder"
        case .notifications: "bell.badge"
        case .screenshots: "photo.on.rectangle.angled"
        }
    }

    var title: String {
        switch self {
        case .accessibility: tr("Accessibility")
        case .inputMonitoring: tr("Input Monitoring")
        case .screenRecording: tr("Screen Recording")
        case .notifications: tr("Notifications")
        case .screenshots: tr("Screenshots folder")
        }
    }

    var why: String {
        switch self {
        case .accessibility: tr("Paste a clip straight into the app you're using (click, ⌃⌘V, ⌃⌘1…9).")
        case .inputMonitoring: tr("Text shortcuts: type “;hello” anywhere to insert a clip.")
        case .screenRecording: tr("Capture text from the screen (OCR of a selected area).")
        case .notifications: tr("Clip reminders.")
        case .screenshots: tr("Show your latest screenshots on the shelf.")
        }
    }

    /// Réglages Système, au bon panneau.
    var settingsURL: URL? {
        let base = "x-apple.systempreferences:com.apple.preference.security?"
        switch self {
        case .accessibility: return URL(string: base + "Privacy_Accessibility")
        case .inputMonitoring: return URL(string: base + "Privacy_ListenEvent")
        case .screenRecording: return URL(string: base + "Privacy_ScreenCapture")
        case .screenshots: return URL(string: base + "Privacy_FilesAndFolders")
        case .notifications:
            return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
        }
    }
}

/// État des autorisations, relu chaque seconde tant qu'une fenêtre l'affiche.
@MainActor
final class PermissionCenter: ObservableObject {
    static let shared = PermissionCenter()
    @Published private(set) var granted: [Permission: Bool] = [:]
    private var timer: Timer?
    private var watchers = 0

    func startWatching() {
        watchers += 1
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { PermissionCenter.shared.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopWatching() {
        watchers = max(0, watchers - 1)
        if watchers == 0 { timer?.invalidate(); timer = nil }
    }

    var missingCount: Int { Permission.allCases.filter { granted[$0] == false }.count }

    func refresh() {
        var g: [Permission: Bool] = [:]
        g[.accessibility] = AXIsProcessTrusted()
        g[.inputMonitoring] = CGPreflightListenEventAccess()
        g[.screenRecording] = CGPreflightScreenCaptureAccess()
        // Dossier des captures : si on ne peut pas le lire, l'étendoir l'a déjà signalé.
        g[.screenshots] = !ToolsHub.shared.shelf.accessDenied
        g[.notifications] = granted[.notifications] ?? false
        granted = g
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if PermissionCenter.shared.granted[.notifications] != ok { PermissionCenter.shared.granted[.notifications] = ok }
                }
            }
        }
    }

    /// Demande l'accès (fenêtre de macOS quand elle existe), puis ouvre le bon panneau des Réglages.
    func request(_ p: Permission) {
        switch p {
        case .accessibility:
            Paster.ensureTrusted()
        case .inputMonitoring:
            if !CGRequestListenEventAccess() { open(p) }
            return
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() { open(p) }
            return
        case .notifications:
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if !ok { PermissionCenter.shared.open(p) }
                        PermissionCenter.shared.refresh()
                    }
                }
            }
            return
        case .screenshots:
            ToolsHub.shared.shelf.retryAccess()
        }
        open(p)
    }

    func open(_ p: Permission) {
        if let u = p.settingsURL { NSWorkspace.shared.open(u) }
    }
}

struct PermissionsList: View {
    @ObservedObject private var center = PermissionCenter.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Permission.allCases) { p in
                let ok = center.granted[p] ?? false
                HStack(spacing: 12) {
                    Image(systemName: p.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        Text(p.why).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    if ok {
                        Label(tr("Allowed"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(red: 0.35, green: 0.85, blue: 0.5))
                    } else {
                        if p != .notifications && p != .screenshots {
                            // Si l'app n'est pas dans la liste des Réglages : la montrer pour l'y glisser (ou via +).
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            } label: {
                                Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                            .help(tr("Not in the list? Show this copy of NotchLoft in the Finder, then drag it into the list (or use +)."))
                        }
                        Button { center.request(p) } label: {
                            Text(tr("Allow…")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 28)
                                .background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
            }
            Text(tr("NotchLoft not in the list in System Settings? Click 🔍 to show this copy of the app, then drag it into the list or add it with +."))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
            Text(tr("Only allow what you use. After an update, macOS may ask again because the app isn't signed by Apple."))
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
        .onAppear { center.startWatching() }
        .onDisappear { center.stopWatching() }
    }
}

// MARK: - Accueil et tutoriel

enum OnboardingPage: Int, CaseIterable {
    case welcome, notch, quickPaste, organize, tools, permissions
}

/// Fenêtre d'accueil (premier lancement), tutoriel et vérification des autorisations.
@MainActor
final class Onboarding: NSObject, NSWindowDelegate {
    static let shared = Onboarding()
    private var window: NSWindow?
    let state = OnboardingState()

    static var isDone: Bool { UserDefaults.standard.bool(forKey: "onboardingDone") }

    func showIfNeeded() {
        // Aide aux captures : NOTCHLOFT_ONBOARDING_PAGE=0…5 ouvre directement cette page du tutoriel.
        if let n = ProcessInfo.processInfo.environment["NOTCHLOFT_ONBOARDING_PAGE"].flatMap(Int.init),
           let p = OnboardingPage(rawValue: n) {
            show(page: p)
            state.permissionsOnly = false
            return
        }
        if !Self.isDone { show(page: .welcome) }
    }

    func show(page: OnboardingPage) {
        state.page = page
        state.permissionsOnly = page == .permissions && Self.isDone
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = .black
            w.delegate = self
            w.center()
            window = w
        }
        window?.title = tr("Welcome to NotchLoft")
        window?.contentView = NSHostingView(rootView: OnboardingView(state: state) { [weak self] in self?.finish() })
        if let window { WindowActivation.bringForward(window) }
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: "onboardingDone")
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        // Fermer la fenêtre vaut « vu » : elle ne revient pas à chaque lancement.
        UserDefaults.standard.set(true, forKey: "onboardingDone")
        window?.contentView = nil
        if let window { WindowActivation.closed(window) }
    }
}

@MainActor
final class OnboardingState: ObservableObject {
    @Published var page: OnboardingPage = .welcome
    /// Ouvert depuis « Vérifier les autorisations » : seulement la liste, sans les autres pages.
    @Published var permissionsOnly = false
}

private struct OnboardingView: View {
    @ObservedObject var state: OnboardingState
    let done: () -> Void
    @ObservedObject private var settings = Settings.shared

    private var pages: [OnboardingPage] { state.permissionsOnly ? [.permissions] : OnboardingPage.allCases }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.22), .black], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Group {
                    switch state.page {
                    case .welcome: welcome
                    case .notch: notch
                    case .quickPaste: quickPaste
                    case .organize: organize
                    case .tools: tools
                    case .permissions: permissions
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 30)),
                                        removal: .opacity.combined(with: .offset(x: -30))))
                .id(state.page)
                footer
            }
            .padding(.horizontal, 44)
            .padding(.top, 38)
            .padding(.bottom, 26)
        }
        .frame(width: 760, height: 540)
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: state.page)
        .id(settings.language.rawValue)
    }

    // MARK: Pied : points, retour, suivant

    private var footer: some View {
        HStack {
            if state.permissionsOnly {
                Spacer()
                primary(tr("Done")) { done() }
            } else {
                if state.page != .welcome {
                    secondary(tr("Back")) { go(-1) }
                } else {
                    secondary(tr("Skip")) { done() }
                }
                Spacer()
                HStack(spacing: 7) {
                    ForEach(pages, id: \.rawValue) { p in
                        Capsule().fill(Color.white.opacity(p == state.page ? 0.95 : 0.25))
                            .frame(width: p == state.page ? 18 : 7, height: 7)
                    }
                }
                Spacer()
                if state.page == .permissions {
                    primary(tr("Start using NotchLoft")) { done() }
                } else {
                    primary(state.page == .welcome ? tr("Get started") : tr("Next")) { go(1) }
                }
            }
        }
        .frame(height: 36)
    }

    private func go(_ d: Int) {
        if let p = OnboardingPage(rawValue: state.page.rawValue + d) { state.page = p }
    }

    private func primary(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                .padding(.horizontal, 18).frame(height: 34)
                .background(Capsule().fill(Color.white))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .keyboardShortcut(.defaultAction)
    }

    private func secondary(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 16).frame(height: 34)
                .background(Capsule().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    // MARK: Pages

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
            Text(subtitle).font(.system(size: 14)).foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center).frame(maxWidth: 520)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon).resizable().frame(width: 128, height: 128)
                    .shadow(color: Color(red: 0.2, green: 0.4, blue: 1).opacity(0.5), radius: 30, y: 10)
            }
            header(tr("Welcome to NotchLoft"),
                   tr("Your clipboard and tools, hidden in your MacBook's notch. Here's how it works in one minute."))
            Spacer()
        }
    }

    private var notch: some View {
        VStack(spacing: 26) {
            NotchDemo()
            header(tr("Hover the notch"),
                   tr("Move your pointer to the top of the screen, onto the notch: it opens. Everything you copy shows up as a card."))
            tips([("cursorarrow.click", tr("Click a card to paste it into the app you're using.")),
                  ("hand.draw", tr("Drag a card into any app, or onto the Desktop.")),
                  ("eye", tr("Hover a card: preview, favorite or delete it."))])
        }
    }

    private var quickPaste: some View {
        VStack(spacing: 26) {
            HStack(spacing: 10) { ForEach(settings.quickPasteShortcut.label.map(String.init), id: \.self) { keycap($0) } }
                .padding(.top, 20)
            header(tr("Paste from the keyboard"),
                   tr("Press %@ in any app: the notch opens with search. Type a word, even one inside an image.", settings.quickPasteShortcut.label))
            tips([("arrow.left.arrow.right", tr("← → to choose, Space to preview, ↩ to paste.")),
                  ("number", tr("⌃⌘1 … ⌃⌘9 paste your latest copies without opening anything.")),
                  ("textformat", tr("⇧↩ pastes as plain text, without formatting."))])
        }
    }

    private var organize: some View {
        VStack(spacing: 26) {
            HStack(spacing: 14) {
                bigIcon("star.fill"); bigIcon("folder"); bigIcon("keyboard"); bigIcon("bell")
            }
            .padding(.top, 20)
            header(tr("Keep what matters"),
                   tr("Your history stays on your Mac. Organize it from the notch or the library (↗ button)."))
            tips([("star", tr("Favorites and collections are never erased automatically.")),
                  ("keyboard", tr("Give a clip a text shortcut like ;hello and type it anywhere.")),
                  ("bell", tr("Set a reminder on a clip, or get reminded when you return to its app."))])
        }
    }

    private var tools: some View {
        VStack(spacing: 22) {
            header(tr("More tools in the notch"), tr("Switch with the round buttons under the notch."))
                .padding(.top, 12)
            VStack(spacing: 10) {
                toolRow(.shelf, tr("Your latest screenshots fly into the notch; drag them anywhere."))
                toolRow(.files, tr("Drop files on the notch to keep them at hand."))
                toolRow(.convert, tr("Drop a file and pick a format: images, video, audio, documents…"))
                toolRow(.system, tr("Battery, CPU, memory and disk at a glance."))
            }
            .frame(maxWidth: 560)
            Text(tr("Tip: drag a file onto the notch to hang it or convert it."))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
        }
    }

    private var permissions: some View {
        VStack(spacing: 12) {
            header(tr("Allow access"),
                   tr("macOS asks before an app can paste, read the keyboard or the screen. Allow what you need."))
            PermissionsList().frame(maxWidth: 600)
        }
    }

    // MARK: Éléments

    private func tips(_ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.1) { symbol, text in
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.1)))
                    Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8))
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: 520)
    }

    private func keycap(_ k: String) -> some View {
        Text(k).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 64, height: 64)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 1))
    }

    private func bigIcon(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 64, height: 64)
            .background(Circle().fill(Color.white.opacity(0.1)))
    }

    private func toolRow(_ p: NotchPage, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(p.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// Illustration de la page « Survole l'encoche » : un écran de Mac avec sa barre des menus, et l'encoche
/// ouverte comme dans l'app (recherche, boutons, cartes). Elle s'ouvre une fois, en douceur, à l'arrivée.
private struct NotchDemo: View {
    @State private var open = false
    private let screen = CGSize(width: 520, height: 200)
    private let notchClosed = CGSize(width: 96, height: 16)
    private let notchOpen = CGSize(width: 380, height: 132)

    var body: some View {
        ZStack(alignment: .top) {
            // Fond d'écran et barre des menus
            LinearGradient(colors: [Color(red: 0.16, green: 0.36, blue: 0.95), Color(red: 0.55, green: 0.8, blue: 1)],
                           startPoint: .top, endPoint: .bottom)
            HStack(spacing: 10) {
                Image(systemName: "apple.logo").font(.system(size: 9, weight: .bold))
                ForEach(0..<4, id: \.self) { i in Capsule().frame(width: [26, 30, 22, 34][i], height: 4) }
                Spacer()
                ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 6, height: 6) }
                Capsule().frame(width: 30, height: 4)
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 12)
            .frame(height: 16)
            .background(Color.black.opacity(0.18))

            // Encoche
            ZStack(alignment: .top) {
                Color.black
                content.opacity(open ? 1 : 0)
            }
            .frame(width: open ? notchOpen.width : notchClosed.width,
                   height: open ? notchOpen.height : notchClosed.height, alignment: .top)
            .clipShape(NotchShape(topRadius: open ? 9 : 4, bottomRadius: open ? 16 : 6))
            .shadow(color: .black.opacity(open ? 0.35 : 0), radius: 12, y: 6)

            // Pointeur posé sur l'encoche
            Image(systemName: "cursorarrow")
                .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                .offset(x: 70, y: open ? 6 : 120)
                .opacity(open ? 1 : 0.9)
        }
        .frame(width: screen.width, height: screen.height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .onAppear {
            open = false
            withAnimation(.spring(response: 0.6, dampingFraction: 0.82).delay(0.35)) { open = true }
        }
    }

    /// Contenu de l'encoche ouverte, en miniature : recherche, boutons ronds, cartes.
    private var content: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").font(.system(size: 7, weight: .semibold))
                Capsule().frame(width: 30, height: 3)
                Spacer()
                ForEach(0..<4, id: \.self) { _ in Circle().fill(Color.white.opacity(0.16)).frame(width: 11, height: 11) }
            }
            .foregroundStyle(.white.opacity(0.5))
            .padding(.top, 5)
            HStack(spacing: 4) {
                Circle().fill(Color.white).frame(width: 11, height: 11)
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.white.opacity(0.16)).frame(width: 11, height: 11) }
                Capsule().fill(Color.white).frame(width: 20, height: 11)
                Capsule().fill(Color.white.opacity(0.16)).frame(width: 30, height: 11)
                Capsule().fill(Color.white.opacity(0.16)).frame(width: 24, height: 11)
            }
            HStack(spacing: 6) {
                card(caption: "#7C5CFF") { Color(red: 0.49, green: 0.36, blue: 1) }
                card(caption: "") {
                    ZStack(alignment: .topLeading) {
                        Color(white: 0.17)
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                Capsule().fill(.white.opacity(0.55)).frame(width: [46, 38, 42][i], height: 3)
                            }
                        }
                        .padding(6)
                    }
                }
                card(caption: "1600 × 1000") {
                    ZStack(alignment: .bottom) {
                        LinearGradient(colors: [Color(red: 0.45, green: 0.4, blue: 0.9), Color(red: 1, green: 0.6, blue: 0.5)],
                                       startPoint: .top, endPoint: .bottom)
                        Ellipse().fill(Color(red: 0.25, green: 0.18, blue: 0.5)).frame(width: 80, height: 26).offset(y: 12)
                    }
                }
                card(caption: "apple.com") {
                    ZStack(alignment: .topLeading) {
                        Color(white: 0.2)
                        Image(systemName: "globe").font(.system(size: 10)).foregroundStyle(.white).padding(6)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private func card<F: View>(caption: String, @ViewBuilder _ fill: () -> F) -> some View {
        ZStack(alignment: .bottomLeading) {
            fill()
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            if !caption.isEmpty {
                Text(caption).font(.system(size: 6.5, weight: .bold)).foregroundStyle(.white).padding(5)
            }
        }
        .frame(width: 80, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
