import Foundation

/// Le dossier de données de l'app, défini à un seul endroit.
package enum AppData {
    package static let folder = "NotchLoft"

    package static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    package static var directory: URL { support.appendingPathComponent(folder, isDirectory: true) }
}
