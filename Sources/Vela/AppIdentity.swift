import AppKit

/// Le nom montré à l'utilisateur. Ce qui vient de NotchLoft, son nom jusqu'à la 4.0.0, est repris par Takeover.
enum AppIdentity {
    static let name = "Vela"
}

/// L'icône montrée dans le menu, les dialogues et le Dock. Celle du Finder est fixe : la changer demanderait d'écrire
/// dans l'app, ce qui casserait sa signature.
enum AppIcon: String, CaseIterable, Identifiable {
    case minimal, glass
    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimal: VisualStyle.minimal.title
        case .glass: VisualStyle.glass.title
        }
    }

    private var file: String {
        switch self {
        case .minimal: "AppIcon"
        case .glass: "VelaGlass"
        }
    }

    @MainActor private static let images = Dictionary(uniqueKeysWithValues: allCases.compactMap { i in
        Bundle.main.url(forResource: i.file, withExtension: "icns").flatMap(NSImage.init(contentsOf:)).map { (i, $0) }
    })

    @MainActor var image: NSImage { Self.images[self] ?? NSApp.applicationIconImage }

    /// Sans image, macOS reprend l'icône de l'app : Premium Minimal.
    @MainActor func apply() { NSApp.applicationIconImage = self == .minimal ? nil : Self.images[self] }
}
