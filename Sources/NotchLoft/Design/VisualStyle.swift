import Foundation

/// Style visuel choisi par l'utilisateur. Il ne change que l'aspect : mêmes composants, mêmes dimensions, mêmes
/// raccourcis dans les deux. Les noms sont les mêmes dans toutes les langues.
enum VisualStyle: String, CaseIterable, Identifiable {
    case minimal, glass

    static let key = "visualStyle"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimal: "Premium Minimal"
        case .glass: "Liquid Glass"
        }
    }

    var detail: String {
        switch self {
        case .minimal: tr("Matte surfaces, thin lines and crisp contrast.")
        case .glass: tr("Translucent controls with subtle highlights on active items.")
        }
    }

    /// Préférence absente ou inconnue (venue d'une version plus récente) : Premium Minimal.
    init(stored: String?) { self = stored.flatMap(VisualStyle.init(rawValue:)) ?? .minimal }
}
