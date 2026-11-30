import SwiftUI

/// Pages (outils) de l'encoche.
enum NotchPage: String, CaseIterable, Identifiable {
    case clipboard, shelf, files, convert, system

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .shelf: "photo.on.rectangle.angled"
        case .files: "tray.and.arrow.down"
        case .convert: "arrow.triangle.2.circlepath"
        case .system: "battery.75percent"
        }
    }

    var title: String {
        switch self {
        case .clipboard: tr("Clipboard")
        case .shelf: tr("Shelf")
        case .files: tr("File tray")
        case .convert: tr("File converter")
        case .system: tr("Battery & system")
        }
    }

    /// Taille de l'encoche ouverte sur cette page.
    var size: CGSize {
        switch self {
        case .clipboard:
            let card = Settings.shared.clipCardSize.card
            return CGSize(width: 640, height: 36 + 6 + 34 + 22 + card.height + 8 + 14)
        case .shelf: return CGSize(width: 530, height: 180)
        case .files: return CGSize(width: 480, height: 178)
        case .convert: return CGSize(width: 520, height: 296)
        case .system: return CGSize(width: 480, height: 190)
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
        }
    }

    static var enabled: [NotchPage] { allCases.filter(\.isEnabled) }
}
