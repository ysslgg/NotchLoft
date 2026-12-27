import AppKit
import Testing
@testable import NotchLoft

@MainActor
@Suite("Liens et dépôt")
struct ClipLinkTests {
    private func path(_ s: String) -> String? { ClipItem(kind: .link, text: s).linkPath }

    @Test("Deux liens du même domaine se distinguent par leur page", arguments: [
        ("https://exemple.test/voyage", "voyage"),
        ("https://www.exemple.test/recettes/tarte/", "recettes/tarte"),
        ("https://video.test/watch?v=dQw4", "watch?v=dQw4"),
        ("https://exemple.test/a#partie", "a#partie"),
        ("https://exemple.test/caf%C3%A9", "café"),
        ("https://exemple.test/a?utm_source=x&id=3&fbclid=y&gclid=z", "a?id=3"),
        ("https://exemple.test/a?utm_source=x", "a"),
    ])
    func distinct(url: String, expected: String) { #expect(path(url) == expected) }

    @Test("Une page d'accueil n'a pas de suite", arguments: ["https://exemple.test", "https://exemple.test/", "https://exemple.test/?utm_medium=x"])
    func home(url: String) { #expect(path(url) == nil) }

    @Test("Ni identifiant, ni mot de passe, ni port")
    func noCredentials() {
        let i = ClipItem(kind: .link, text: "https://personne:fictif@exemple.test:8443/page")
        #expect(i.linkPath == "page")
        #expect(i.linkHost == "exemple.test")
    }

    @Test("Un texte ou une adresse sans domaine n'a pas de page")
    func others() {
        #expect(ClipItem(kind: .text, text: "https://exemple.test/a").linkPath == nil)
        #expect(path("mailto:a@exemple.test") == nil)
        #expect(path("") == nil)
    }

    @Test("« Tout glisser » emporte chaque fichier, une fois", arguments: [1, 2, 7])
    func dragAll(count: Int) {
        let urls = (0..<count).map { URL(fileURLWithPath: "/tmp/fictif-\($0).txt") }
        let items = FilesDragSource.items(for: urls, at: .zero)
        #expect(items.compactMap { ($0.item as? NSURL) as URL? } == urls)
    }
}
