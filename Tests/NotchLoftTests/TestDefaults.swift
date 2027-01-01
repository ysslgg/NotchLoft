import Foundation

/// Réglages jetables. Un chemin complet les range dans le dossier temporaire : sous un simple nom, macOS laissait un
/// fichier par test dans la bibliothèque de l'utilisateur, même vidé.
func testDefaultsName() -> String {
    FileManager.default.temporaryDirectory.appendingPathComponent("notchloft-reglages-\(UUID().uuidString)").path
}
