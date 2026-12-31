import SwiftUI

/// Pages (outils) de l'encoche.
enum NotchPage: String, CaseIterable, Identifiable {
    case clipboard, shelf, files, convert, system, pomodoro, agents

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .shelf: "photo.on.rectangle.angled"
        case .files: "tray.and.arrow.down"
        case .convert: "arrow.triangle.2.circlepath"
        case .system: "battery.75percent"
        case .pomodoro: "timer"
        case .agents: "sparkle"
        }
    }

    var title: String {
        switch self {
        case .clipboard: tr("Clipboard")
        case .shelf: tr("Shelf")
        case .files: tr("File tray")
        case .convert: tr("File converter")
        case .system: tr("Battery & system")
        case .pomodoro: tr("Pomodoro")
        case .agents: tr("AI agents")
        }
    }

    /// Taille de l'encoche ouverte sur cette page.
    var size: CGSize {
        switch self {
        case .clipboard, .shelf, .files:
            return CGSize(width: 640, height: ToolStyle.cardPageHeight(Settings.shared.clipCardSize.card.height))
        case .convert:
            // Vide : aussi compact que l'étendoir et le dépôt ; un fichier chargé agrandit la page.
            let idle = MainActor.assumeIsolated { ToolsHub.shared.converter.phase == .idle }
            return idle ? NotchPage.files.size : CGSize(width: 640, height: ToolStyle.chromeHeight + 316)
        case .system: return CGSize(width: 640, height: ToolStyle.chromeHeight + 214)
        case .pomodoro: return CGSize(width: 640, height: ToolStyle.chromeHeight + 168)
        case .agents:
            // Juste la place des cartes : elles varient avec les quotas connus et les sessions dépliées.
            return CGSize(width: 640, height: MainActor.assumeIsolated { AgentPageLayout.pageHeight(AgentActivity.shared.contentHeight) })
        }
    }

    var isEnabled: Bool {
        let s = Settings.shared
        switch self {
        case .clipboard: return s.enableClipboard
        case .shelf: return s.enableShelf
        case .files: return s.enableFiles
        case .convert: return s.enableConverter
        case .system: return s.enableSystem
        case .pomodoro: return s.enablePomodoro
        case .agents: return s.enableAgents
        }
    }

    static var enabled: [NotchPage] { allCases.filter(\.isEnabled) }
}
