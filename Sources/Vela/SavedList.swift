import Foundation

/// Lecture tolérante des listes enregistrées par l'app (historique, collections, dépôt de fichiers).
enum SavedList {
    /// Un élément illisible ne fait pas perdre les autres.
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) { value = try? T(from: decoder) }
    }

    /// Fichier abîmé, ou écrit par une version plus récente : on garde ce qui se lit, et l'original est mis de côté avant
    /// que le prochain enregistrement ne le remplace. nil : pas de fichier, ou rien de lisible.
    static func read<T: Decodable>(_ url: URL) -> [T]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let all = try? JSONDecoder().decode([Lenient<T>].self, from: data)
        let good = all?.compactMap(\.value)
        if good == nil || good!.count < all!.count { try? data.write(to: aside(url), options: .atomic) }
        return good
    }

    static func aside(_ url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-unreadable.json")
    }
}
