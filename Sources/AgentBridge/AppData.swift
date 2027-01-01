import Foundation

/// Le dossier de données de l'app. La version d'essai (« V4 Candidate ») a le sien : elle ne touche jamais à celui de la
/// version installée.
package enum AppData {
    package static let publicFolder = "NotchLoft"
    #if NOTCHLOFT_CANDIDATE
    package static let folder = "NotchLoft Candidate"
    #else
    package static let folder = publicFolder
    #endif

    package static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    package static var directory: URL { support.appendingPathComponent(folder, isDirectory: true) }
}
