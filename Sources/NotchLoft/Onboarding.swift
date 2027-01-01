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
        case .notifications: tr("Clip reminders, and quota alerts if you turn them on.")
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
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Permission.allCases) { p in
                if p != Permission.allCases.first { Rectangle().fill(theme.line).frame(height: 1).padding(.leading, 40) }
                row(p)
            }
        }
        .padding(.horizontal, 14)
        .background(OutlineBox())
        .onAppear { center.startWatching() }
        .onDisappear { center.stopWatching() }
    }

    private func row(_ p: Permission) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: p.symbol).font(.system(size: 15)).foregroundStyle(theme.textSecondary).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.nlAction).foregroundStyle(theme.text)
                Text(p.why).font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
            if center.granted[p] ?? false {
                Label(tr("Allowed"), systemImage: "checkmark").font(.nlLabel).foregroundStyle(Palette.mint).fixedSize()
            } else {
                ActionButton(title: tr("Allow…")) { center.request(p) }
                    .accessibilityLabel(tr("Allow…") + " " + p.title)
            }
        }
        .frame(minHeight: 52)
    }
}

// MARK: - Accueil et tutoriel

enum OnboardingPage: Int, CaseIterable {
    case welcome, paste, style, permissions
}

/// Fenêtre d'accueil (premier lancement), tutoriel et vérification des autorisations.
@MainActor
final class Onboarding: NSObject, NSWindowDelegate {
    static let shared = Onboarding()
    private var window: NSWindow?
    let state = OnboardingState()

    static var isDone: Bool { UserDefaults.standard.bool(forKey: "onboardingDone") }

    func showIfNeeded() {
        // Aide aux captures : NOTCHLOFT_ONBOARDING_PAGE=0…3 ouvre directement cette page du tutoriel.
        if let n = TestSwitch.value("ONBOARDING_PAGE").flatMap(Int.init),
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
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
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
        window?.title = state.permissionsOnly ? tr("Permissions") : tr("Welcome to NotchLoft")
        let view = NSHostingView(rootView: ThemeRoot {
            OnboardingView(state: state) { [weak self] in self?.finish() }.environment(\.inWindow, true)
        })
        // La fenêtre fixe la taille : sinon la vue y ajoute la hauteur de la barre de titre.
        view.sizingOptions = []
        window?.contentView = view
        guard let window else { return }
        WindowActivation.bringForward(window)
        // Aucun bouton n'a le focus d'office ; Tab le donne.
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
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

    func go(_ d: Int) {
        if let p = OnboardingPage(rawValue: page.rawValue + d) { page = p }
    }
}

/// Quatre pages, une idée chacune : ouvrir l'encoche, coller, choisir le style, autoriser. La démonstration se manipule.
private struct OnboardingView: View {
    static let size = CGSize(width: 760, height: 540)

    @ObservedObject var state: OnboardingState
    let done: () -> Void
    @ObservedObject private var settings = Settings.shared
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Group {
                    switch state.page {
                    case .welcome: page(tr("Welcome to NotchLoft"), tr("Everything you copy, and your tools, live in the notch. Hover it to open it.")) { NotchDemo() }
                    case .paste: page(tr("Find it, paste it"), tr("Three ways to use a clip, from any app.")) { PasteGuide(shortcut: settings.quickPasteShortcut.label) }
                    case .style: page(tr("Pick your style"), tr("Optional. You can change it anytime from the menu bar.")) { StylePicker(large: true).frame(width: 560) }
                    case .permissions: page(tr("Allow access"), tr("macOS asks for your consent. Only allow what you use.")) { permissions }
                    }
                }
                .id(state.page)
                .transition(.notchPage(theme.motion))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(theme.motion.pageIn, value: state.page)
            footer
        }
        .padding(.horizontal, 44)
        .padding(.top, 40)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OnboardingBackdrop())
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onChange(of: state.page) {
            // Après un clic, macOS donnerait le focus au premier bouton de la nouvelle page.
            guard NSApp.currentEvent?.type == .leftMouseUp else { return }
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .id(settings.language.rawValue)
    }

    private func page(_ title: String, _ detail: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(title).font(.nlWindowTitle).foregroundStyle(theme.text).accessibilityAddTraits(.isHeader)
                Text(detail).font(.nlAction).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            content().frame(maxHeight: .infinity)
        }
    }

    private var permissions: some View {
        VStack(spacing: Space.m) {
            PermissionsList().frame(width: 600)
            HStack(spacing: Space.m) {
                Text(tr("NotchLoft missing from the list? Drag the app into it. macOS may ask again after an update."))
                    .font(.nlBody).foregroundStyle(theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                ActionButton(title: tr("Show the app in the Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
            }
            .frame(width: 600)
        }
    }

    // MARK: Pied : retour, progression, suite

    private var footer: some View {
        ZStack {
            if !state.permissionsOnly { progress }
            HStack {
                if !state.permissionsOnly {
                    if state.page == .welcome { ActionButton(title: tr("Skip"), action: done) } else { ActionButton(title: tr("Back")) { state.go(-1) } }
                }
                Spacer()
                let last = state.page == .permissions
                ActionButton(title: !last ? tr("Next") : state.permissionsOnly ? tr("Done") : tr("Start using NotchLoft"), primary: true, strong: true) {
                    if last { done() } else { state.go(1) }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(height: 32)
    }

    private var progress: some View {
        let all = OnboardingPage.allCases
        return HStack(spacing: 6) {
            ForEach(all, id: \.rawValue) { p in
                Capsule().fill(p == state.page ? theme.accent : theme.textSecondary.opacity(0.4)).frame(width: p == state.page ? 16 : 6, height: 6)
            }
        }
        .animation(theme.motion.slide, value: state.page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Step %d of %d", state.page.rawValue + 1, all.count))
        .accessibilityAddTraits(.isImage)
    }
}

/// Fond uni sous les explications ; en verre, un peu de la couleur d'accent remonte du bas.
private struct OnboardingBackdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Palette.window
            if theme.isGlass, !theme.accessibility.reduceTransparency {
                LinearGradient(colors: [theme.accent.opacity(0), theme.accent.opacity(0.1)], startPoint: .center, endPoint: .bottom)
            }
        }
    }
}
