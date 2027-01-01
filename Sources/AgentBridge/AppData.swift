import Foundation

/// Le dossier de données de l'app. La version d'essai (« V4 Candidate ») a le sien : elle ne touche jamais à celui de la
/// version installée.
package enum AppData {
    /// Pas « Vela » tout court : d'autres apps de ce nom s'en servent déjà, et leur désinstallation l'effacerait.
    package static let publicFolder = "Vela Notch"
    #if VELA_CANDIDATE
    package static let folder = "Vela Candidate"
    #else
    package static let folder = publicFolder
    #endif

    /// Jusqu'à la 4.0.0, l'app s'appelait NotchLoft. Après la reprise (Takeover), un lien mène de ce dossier au nouveau.
    package static let oldFolder = "NotchLoft"

    package static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    package static var directory: URL { support.appendingPathComponent(folder, isDirectory: true) }

    /// Un chemin enregistré par NotchLoft dans son propre dossier mène au même fichier, à sa place d'aujourd'hui.
    package static func current(_ path: String, support: URL = support) -> String {
        let old = support.appendingPathComponent(oldFolder).path + "/"
        return path.hasPrefix(old) ? support.appendingPathComponent(folder).path + "/" + path.dropFirst(old.count) : path
    }
}
