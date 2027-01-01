import AppKit

@MainActor
enum VelaIcon {
    static let key = "vela.icon.liquidGlass"
    private static let icons = ["AppIcon", "VelaGlass"].map { name in
        Bundle.main.url(forResource: name, withExtension: "icns").flatMap { NSImage(contentsOf: $0) }
    }

    static func image(_ glass: Bool) -> NSImage? {
        icons[glass ? 1 : 0] ?? icons[0]
    }

    static func apply() {
        if let icon = image(UserDefaults.standard.bool(forKey: key)) {
            NSApp.applicationIconImage = icon
        }
    }
}
