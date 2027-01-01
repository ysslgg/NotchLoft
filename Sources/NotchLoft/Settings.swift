import AgentBridge
import SwiftUI
import ServiceManagement

enum AccentChoice: String, CaseIterable, Identifiable {
    case violet, lavender, pink, blue, green, orange, white
    var id: String { rawValue }
    var label: String {
        switch self {
        case .violet: tr("Violet")
        case .lavender: tr("Lavender")
        case .pink: tr("Pink")
        case .blue: tr("Blue")
        case .green: tr("Green")
        case .orange: "Orange"
        case .white: tr("White")
        }
    }
    var color: Color {
        switch self {
        case .violet: Color(hue: 0.78, saturation: 0.55, brightness: 1)
        case .lavender: Palette.lavender
        case .pink: Color(hue: 0.92, saturation: 0.6, brightness: 1)
        case .blue: Color(hue: 0.58, saturation: 0.65, brightness: 1)
        case .green: Color(hue: 0.38, saturation: 0.65, brightness: 0.95)
        case .orange: Color(hue: 0.08, saturation: 0.75, brightness: 1)
        case .white: Color(white: 0.95)
        }
    }
}

/// Taille des cartes du presse-papiers dans l'encoche.
enum ClipCardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: tr("Small")
        case .medium: tr("Medium")
        case .large: tr("Large")
        }
    }
    var card: CGSize {
        switch self {
        case .small: CGSize(width: 116, height: 88)
        case .medium: CGSize(width: 135, height: 104)
        case .large: CGSize(width: 164, height: 124)
        }
    }
}

/// Ce que fait un clic sur une carte du presse-papiers.
enum ClipClickAction: String, CaseIterable, Identifiable {
    case paste, copy
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paste: tr("Paste")
        case .copy: tr("Copy only")
        }
    }
}

/// Raccourci qui ouvre le collage rapide.
enum QuickPasteShortcut: String, CaseIterable, Identifiable {
    case ctrlCmdV, optCmdV, shiftCmdV, ctrlOptV
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ctrlCmdV: "⌃⌘V"
        case .optCmdV: "⌥⌘V"
        case .shiftCmdV: "⇧⌘V"
        case .ctrlOptV: "⌃⌥V"
        }
    }
}

/// Limite de taille des images et fichiers enregistrés (0 = aucune).
let clipSizeLimits: [Int] = [1, 5, 10, 25, 50, 100, 250, 0]

/// L'ouverture à la connexion, telle que macOS la connaît.
struct LoginItem {
    var isOn: () -> Bool = { SMAppService.mainApp.status == .enabled }
    var set: (Bool) throws -> Void = { on in if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
}

/// Réglages personnalisables, enregistrés dans UserDefaults.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private let d: UserDefaults
    private let loginItem: LoginItem

    @Published var enableClipboard: Bool { didSet { d.set(enableClipboard, forKey: "enableClipboard") } }
    @Published var enableShelf: Bool { didSet { d.set(enableShelf, forKey: "enableShelf") } }
    @Published var autoUpdateCheck: Bool { didSet { d.set(autoUpdateCheck, forKey: "autoUpdateCheck") } }
    @Published var enableFiles: Bool { didSet { d.set(enableFiles, forKey: "enableFiles") } }
    @Published var enableConverter: Bool { didSet { d.set(enableConverter, forKey: "enableConverter") } }
    @Published var enableSystem: Bool { didSet { d.set(enableSystem, forKey: "enableSystem") } }
    // Pomodoro : durées en minutes, pause longue toutes les N sessions.
    @Published var enablePomodoro: Bool { didSet { d.set(enablePomodoro, forKey: "enablePomodoro") } }
    @Published var enableAgents: Bool { didSet { d.set(enableAgents, forKey: "enableAgents") } }
    /// Montrer l'activité des agents dans l'encoche fermée. Coupé, tout reste lisible dans leur page.
    @Published var agentsInNotch: Bool { didSet { d.set(agentsInNotch, forKey: "agentsInNotch") } }
    /// Écouter les agents reliés. Indépendant des quotas.
    @Published var agentActivity: Bool { didSet { d.set(agentActivity, forKey: "agentActivity") } }
    /// Quotas : rien n'est lu tant que l'utilisateur n'a pas choisi un fournisseur.
    @Published var quotaClaude: Bool { didSet { d.set(quotaClaude, forKey: "quotaClaude") } }
    @Published var quotaCodex: Bool { didSet { d.set(quotaCodex, forKey: "quotaCodex") } }
    @Published var quotaAuto: Bool { didSet { d.set(quotaAuto, forKey: "quotaAuto") } }
    /// En minutes.
    @Published var quotaInterval: Int { didSet { d.set(quotaInterval, forKey: "quotaInterval") } }
    /// Parts restantes, en %, à signaler.
    @Published var quotaThresholds: Set<Int> { didSet { d.set(quotaThresholds.sorted(by: >), forKey: "quotaThresholds") } }
    @Published var quotaNotifications: Bool { didSet { d.set(quotaNotifications, forKey: "quotaNotifications") } }

    static let quotaIntervals = [15, 30, 60]

    var quotaOptions: AgentQuotaOptions { quotaOptions(supporting: AgentQuotaSupport.providers) }

    func quotaOptions(supporting supported: Set<AgentProviderID>) -> AgentQuotaOptions {
        var o = AgentQuotaOptions()
        guard enableAgents else { return o }
        if quotaClaude { o.providers.insert(.claudeCode) }
        if quotaCodex { o.providers.insert(.codex) }
        o.providers.formIntersection(supported)
        o.automatic = quotaAuto
        o.interval = TimeInterval(quotaInterval * 60)
        // Sans moyen de prévenir, aucun seuil n'est retenu comme déjà signalé.
        if quotaNotifications || (announcements && announces(.quota)) { o.thresholds = quotaThresholds }
        return o
    }
    @Published var pomodoroFocus: Int { didSet { d.set(pomodoroFocus, forKey: "pomodoroFocus") } }
    @Published var pomodoroShortBreak: Int { didSet { d.set(pomodoroShortBreak, forKey: "pomodoroShortBreak") } }
    @Published var pomodoroLongBreak: Int { didSet { d.set(pomodoroLongBreak, forKey: "pomodoroLongBreak") } }
    @Published var pomodoroLongEvery: Int { didSet { d.set(pomodoroLongEvery, forKey: "pomodoroLongEvery") } }
    @Published var pomodoroAutoStart: Bool { didSet { d.set(pomodoroAutoStart, forKey: "pomodoroAutoStart") } }
    @Published var pomodoroSound: Bool { didSet { d.set(pomodoroSound, forKey: "pomodoroSound") } }
    /// Info système affichée en grand : battery, cpu, memory, pressure ou disk.
    @Published var systemHero: String { didSet { d.set(systemHero, forKey: "systemHero") } }
    /// Page affichée à l'ouverture : « last » (la dernière utilisée) ou le nom d'une page.
    @Published var openPage: String { didSet { d.set(openPage, forKey: "openPage") } }
    /// Langue de l'app : anglais par défaut, français en option.
    @Published var language: AppLanguage {
        didSet {
            d.set(language.rawValue, forKey: "language")
            if d === UserDefaults.standard { Localization.use(language) }
        }
    }
    @Published var animateArrivals: Bool { didSet { d.set(animateArrivals, forKey: "animateArrivals") } }
    /// Réglage de macOS, pas de l'app : sans la vignette flottante, macOS enregistre la capture tout de suite et elle
    /// arrive aussitôt dans l'étendoir. Avec, il la garde de côté ~5 s, dans un dossier qui nous est fermé.
    /// Simple reflet de ce réglage : seul `setInstantScreenshots` l'écrit, sur action de l'utilisateur.
    @Published private(set) var instantScreenshots: Bool

    /// L'activer n'a de sens qu'avec l'étendoir ; le couper reste toujours possible, pour rendre la vignette à macOS.
    var canChangeInstantScreenshots: Bool { enableShelf || instantScreenshots }

    func setInstantScreenshots(_ on: Bool) {
        // Relu plutôt que supposé, même après un refus ou un échec : l'interrupteur montre ce que macOS a retenu.
        defer { instantScreenshots = !ScreenCapturePrefs.showsThumbnail }
        guard !on || enableShelf else { return }
        let shouldShowThumbnail = !on
        if ScreenCapturePrefs.showsThumbnail != shouldShowThumbnail {
            ScreenCapturePrefs.showsThumbnail = shouldShowThumbnail
        }
    }

    /// Relit le réglage de macOS, sans jamais l'écrire.
    func refreshSystemSettings() {
        let v = !ScreenCapturePrefs.showsThumbnail
        if instantScreenshots != v { instantScreenshots = v }
        // Modifiable aussi dans Réglages Système › Ouverture.
        let login = loginItem.isOn()
        if launchAtLogin != login { launchAtLogin = login }
    }
    /// Annonces dans l'encoche (interrupteur général) et niveau de charge annoncé comme « chargé ».
    @Published var announcements: Bool { didSet { d.set(announcements, forKey: "announcements") } }
    @Published var fullChargeLevel: Int { didSet { d.set(fullChargeLevel, forKey: "fullChargeLevel") } }

    /// Chaque type d'annonce peut être coupé (activé par défaut).
    func announces(_ k: AnnouncementKind) -> Bool { d.object(forKey: k.settingKey) as? Bool ?? k.isOnByDefault }
    func setAnnounces(_ k: AnnouncementKind, _ on: Bool) {
        objectWillChange.send()
        d.set(on, forKey: k.settingKey)
    }

    /// Courte animation de l'encoche fermée à chaque nouvelle copie.
    @Published var animateCopies: Bool { didSet { d.set(animateCopies, forKey: "animateCopies") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    @Published var accent: AccentChoice { didSet { d.set(accent.rawValue, forKey: "accent") } }
    /// Indépendante du style visuel.
    @Published var appIcon: AppIcon { didSet { d.set(appIcon.rawValue, forKey: "appIcon") } }

    // Presse-papiers
    @Published var pauseCapture: Bool { didSet { d.set(pauseCapture, forKey: "pauseCapture") } }
    @Published var clipCardSize: ClipCardSize { didSet { d.set(clipCardSize.rawValue, forKey: "clipCardSize") } }
    @Published var clipClick: ClipClickAction { didSet { d.set(clipClick.rawValue, forKey: "clipClick") } }
    @Published var showClipFilters: Bool { didSet { d.set(showClipFilters, forKey: "showClipFilters") } }
    @Published var clipShortcuts: Bool { didSet { d.set(clipShortcuts, forKey: "clipShortcuts") } }
    @Published var quickPasteShortcut: QuickPasteShortcut { didSet { d.set(quickPasteShortcut.rawValue, forKey: "quickPasteShortcut") } }
    @Published var textShortcuts: Bool { didSet { d.set(textShortcuts, forKey: "textShortcuts") } }
    @Published var clipOCR: Bool { didSet { d.set(clipOCR, forKey: "clipOCR") } }
    @Published var skipImages: Bool { didSet { d.set(skipImages, forKey: "skipImages") } }
    @Published var skipFiles: Bool { didSet { d.set(skipFiles, forKey: "skipFiles") } }
    /// Taille maximale (Mo) des images et fichiers ; 0 = aucune limite.
    @Published var clipMaxMB: Int { didSet { d.set(clipMaxMB, forKey: "clipMaxMB") } }

    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != loginItem.isOn() else { return }
            do {
                try loginItem.set(launchAtLogin)
            } catch {
                NSLog("Vela: could not change launch at login: \(error)")
                launchAtLogin = loginItem.isOn()
            }
        }
    }

    var hasTools: Bool { enableClipboard || enableShelf || enableFiles || enableConverter || enableSystem || enablePomodoro || enableAgents }
    var accentColor: Color { accent.color }

    /// Raccourci du collage rapide, ou nil quand les raccourcis clavier sont coupés. Les couper garde la combinaison choisie.
    var quickPasteChoice: QuickPasteShortcut? {
        get { clipShortcuts ? quickPasteShortcut : nil }
        set {
            if let newValue, newValue != quickPasteShortcut { quickPasteShortcut = newValue }
            if clipShortcuts != (newValue != nil) { clipShortcuts = newValue != nil }
        }
    }

    /// `d` et `loginItem` : ceux de l'app, sauf dans les tests.
    init(_ d: UserDefaults = .standard, loginItem: LoginItem = LoginItem()) {
        self.d = d
        self.loginItem = loginItem
        // Une valeur hors limites (fichier abîmé, commande `defaults`) est ramenée dans ce que l'app sait faire.
        func int(_ key: String, _ def: Int, _ range: ClosedRange<Int>) -> Int {
            min(max(d.object(forKey: key) as? Int ?? def, range.lowerBound), range.upperBound)
        }
        func bool(_ key: String, _ def: Bool = true) -> Bool { d.object(forKey: key) as? Bool ?? def }
        haptics = bool("haptics")
        enableClipboard = bool("enableClipboard")
        enableShelf = bool("enableShelf")
        animateArrivals = bool("animateArrivals")
        instantScreenshots = !ScreenCapturePrefs.showsThumbnail
        animateCopies = bool("animateCopies")
        announcements = bool("announcements")
        fullChargeLevel = int("fullChargeLevel", 100, 50...100)
        language = Localization.saved(in: d)
        openPage = d.string(forKey: "openPage") ?? "last"
        systemHero = d.string(forKey: "systemHero") ?? "battery"
        enableFiles = bool("enableFiles")
        enableSystem = bool("enableSystem")
        enablePomodoro = bool("enablePomodoro")
        enableAgents = bool("enableAgents")
        agentsInNotch = bool("agentsInNotch")
        agentActivity = bool("agentActivity")
        quotaClaude = bool("quotaClaude", false)
        quotaCodex = bool("quotaCodex", false)
        quotaAuto = bool("quotaAuto")
        let minutes = d.object(forKey: "quotaInterval") as? Int ?? 15
        quotaInterval = Self.quotaIntervals.contains(minutes) ? minutes : 15
        quotaThresholds = Set(d.array(forKey: "quotaThresholds") as? [Int] ?? AgentQuotaThresholds.all).intersection(AgentQuotaThresholds.all)
        quotaNotifications = bool("quotaNotifications", false)
        pomodoroFocus = int("pomodoroFocus", 25, 1...600)
        pomodoroShortBreak = int("pomodoroShortBreak", 5, 1...600)
        pomodoroLongBreak = int("pomodoroLongBreak", 15, 1...600)
        pomodoroLongEvery = int("pomodoroLongEvery", 4, 1...100)
        pomodoroAutoStart = bool("pomodoroAutoStart", false)
        pomodoroSound = bool("pomodoroSound")
        enableConverter = bool("enableConverter")
        autoUpdateCheck = bool("autoUpdateCheck")
        accent = AccentChoice(rawValue: d.string(forKey: "accent") ?? "") ?? .blue
        appIcon = AppIcon(rawValue: d.string(forKey: "appIcon") ?? "") ?? .minimal
        pauseCapture = bool("pauseCapture", false)
        clipCardSize = ClipCardSize(rawValue: d.string(forKey: "clipCardSize") ?? "") ?? .medium
        clipClick = ClipClickAction(rawValue: d.string(forKey: "clipClick") ?? "") ?? .paste
        showClipFilters = bool("showClipFilters")
        clipShortcuts = bool("clipShortcuts")
        quickPasteShortcut = QuickPasteShortcut(rawValue: d.string(forKey: "quickPasteShortcut") ?? "") ?? .ctrlCmdV
        textShortcuts = bool("textShortcuts")
        clipOCR = bool("clipOCR")
        skipImages = bool("skipImages", false)
        skipFiles = bool("skipFiles", false)
        clipMaxMB = int("clipMaxMB", 25, 0...100_000)
        launchAtLogin = loginItem.isOn()
    }
}

/// Préférences de l'outil Capture d'écran de macOS (celles de ⌘⇧5 → Options).
enum ScreenCapturePrefs {
    private static var domain: CFString { "com.apple.screencapture" as CFString }
    private static var thumbnailKey: CFString { "show-thumbnail" as CFString }

    /// « Afficher la vignette flottante » : activée par défaut.
    static var showsThumbnail: Bool {
        get {
            CFPreferencesAppSynchronize(domain)
            // Comprend aussi les valeurs posées au Terminal sans « -bool » (0, NO…), que macOS garde comme du texte.
            var valid: DarwinBoolean = false
            let value = CFPreferencesGetAppBooleanValue(thumbnailKey, domain, &valid)
            return valid.boolValue ? value : true
        }
        set {
            let previous = CFPreferencesCopyValue(thumbnailKey, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSetAppValue(thumbnailKey, newValue as CFBoolean, domain)
            guard !CFPreferencesAppSynchronize(domain) else { return }
            // Refusée, la valeur resterait pourtant lisible dans ce processus : on y remet l'ancienne.
            NSLog("Vela: could not save the screenshot thumbnail setting")
            CFPreferencesSetAppValue(thumbnailKey, previous, domain)
            CFPreferencesAppSynchronize(domain)
        }
    }
}
