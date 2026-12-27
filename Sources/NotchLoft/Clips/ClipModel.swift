import AppKit
import SwiftUI

/// Type d'un élément copié.
enum ClipKind: String, Codable, CaseIterable, Identifiable {
    case text, link, code, color, image, file, combo
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .color: "paintpalette"
        case .image: "photo"
        case .file: "doc"
        case .combo: "square.stack.3d.up"
        }
    }

    /// Nom au singulier (aperçu d'un clip).
    var singular: String {
        switch self {
        case .text: tr("Text")
        case .link: tr("Link")
        case .code: tr("Code")
        case .color: tr("Color")
        case .image: tr("Image")
        case .file: tr("File")
        case .combo: tr("Multi-clip")
        }
    }

    var title: String {
        switch self {
        case .text: tr("Text")
        case .link: tr("Links")
        case .code: tr("Code")
        case .color: tr("Colors")
        case .image: tr("Images")
        case .file: tr("Files")
        case .combo: tr("Multi-clips")
        }
    }
}

/// Collection créée par l'utilisateur (Prompts, Inspirations…).
struct ClipCollection: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String = "folder"
}

/// Un élément de l'historique du presse-papiers.
struct ClipItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: ClipKind
    /// Texte, adresse, couleur (#RRGGBB) ou chemins de fichiers (un par ligne).
    var text: String = ""
    /// Le texte avait une mise en forme (RTF enregistré à part).
    var hasRich = false
    /// Taille en pixels (images).
    var pixelWidth: Int?
    var pixelHeight: Int?
    /// Taille en octets (images, fichiers).
    var bytes: Int?
    /// Texte reconnu dans l'image.
    var ocr: String?
    var appBundle: String?
    var appName: String?
    var date = Date()
    var pinned = false
    var collections: [UUID] = []
    /// Raccourci de texte (« ;bonjour ») : le taper n'importe où le remplace par ce clip.
    var trigger: String?
    var reminder: Date?
    /// Rappel quand on revient dans l'app d'où vient le clip.
    var remindOnReturn = false
    /// Contenu sensible (mot de passe, carte, clé…) : masqué et jamais écrit sur le disque.
    var sensitive = false
    /// Éléments regroupés (multi-copie).
    var parts: [UUID]?
    /// Multi-clip d'une version ≤ 3.3.2, qui n'y signalait pas les textes sensibles. nil : pas encore examiné ;
    /// true : à vérifier par l'utilisateur, masqué d'ici là ; false : rien trouvé, ou déclaré sans risque.
    /// Facultatif : absent des historiques déjà enregistrés.
    var toReview: Bool?
    /// En attente d'une décision : ni son texte, ni ses éléments, ni son titre ne sortent de l'historique.
    var isLocked: Bool { toReview == true }
    /// Contenu à ne pas montrer.
    var isMasked: Bool { sensitive || isLocked }
    /// Ce qui remplace le nom et le texte d'un contenu masqué, à l'écran comme pour VoiceOver.
    var maskedName: String? { isLocked ? tr("To review") : sensitive ? tr("Sensitive content") : nil }
    /// Nom donné par l'utilisateur.
    var title: String?
    /// Empreinte du contenu (images), pour éviter les doublons.
    var digest: String?

    var fileURLs: [URL] {
        guard kind == .file else { return [] }
        return text.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    var color: Color? {
        guard kind == .color, let ns = ClipDetect.parseColor(text) else { return nil }
        return Color(nsColor: ns)
    }

    /// Une ligne de résumé (titre, première ligne du texte, nom du fichier…).
    var headline: String {
        if let maskedName { return maskedName }
        if let title, !title.isEmpty { return title }
        switch kind {
        case .image: return pixelWidth.map { "\($0) × \(pixelHeight ?? 0)" } ?? tr("Image")
        case .file:
            let urls = fileURLs
            return urls.count == 1 ? urls[0].lastPathComponent : tr("%d files", urls.count)
        case .link: return URL(string: text)?.host ?? text
        default:
            return text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        }
    }

    /// Domaine d'un lien, sans « www. ».
    var linkHost: String? {
        guard kind == .link, let host = URLComponents(string: text)?.host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Ce qui distingue deux liens d'un même domaine : la suite de l'adresse, sans les paramètres de suivi. nil pour une
    /// page d'accueil. Identifiants et port n'y figurent jamais.
    var linkPath: String? {
        guard linkHost != nil, let c = URLComponents(string: text) else { return nil }
        var s = c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let query = (c.queryItems ?? []).filter { !$0.name.hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name) }
        if !query.isEmpty { s += "?" + query.map { $0.name + ($0.value.map { "=" + $0 } ?? "") }.joined(separator: "&") }
        if let f = c.fragment, !f.isEmpty { s += "#" + f }
        return s.isEmpty ? nil : s
    }

    /// Texte utilisé pour la recherche. D'un contenu masqué, seulement ce que sa carte montre déjà : sinon, taper le début
    /// d'un secret suffirait à savoir lequel le contient.
    var searchable: String {
        let shown = [appName, kind.title, kind.singular]
        return (isMasked ? shown + [maskedName] : shown + [title, text, ocr, trigger]).compactMap { $0 }.joined(separator: "\n")
    }

    /// Tous les mots de `words` (déjà passés par `ClipQuery`) figurent dans le clip.
    func matches(_ words: [String]) -> Bool {
        guard !words.isEmpty else { return true }
        let hay = ClipQuery.fold(searchable)
        return words.allSatisfy(hay.contains)
    }
}

/// Recherche sans tenir compte des majuscules ni des accents : « reserver » trouve « Réserver ».
enum ClipQuery {
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
    static func words(_ query: String) -> [String] { fold(query).split(whereSeparator: \.isWhitespace).map(String.init) }
}

// MARK: - Détection du type et du contenu sensible

enum ClipDetect {
    static func kind(forText t: String, app: String?) -> ClipKind {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if parseColor(s) != nil { return .color }
        if !s.contains(where: \.isWhitespace), let u = URL(string: s), let scheme = u.scheme?.lowercased(),
           ["http", "https", "mailto", "ftp", "ssh"].contains(scheme), u.host != nil || scheme == "mailto" {
            return .link
        }
        if looksLikeCode(s, app: app) { return .code }
        return .text
    }

    private static let codeApps: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.sublimetext.4",
        "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.apple.Terminal", "com.googlecode.iterm2",
        "dev.zed.Zed", "com.panic.Nova", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
    ]

    static func looksLikeCode(_ s: String, app: String?) -> Bool {
        if let app, codeApps.contains(app), s.count > 2 { return true }
        let lines = s.split(whereSeparator: \.isNewline)
        var score = 0
        let markers = ["func ", "let ", "var ", "const ", "import ", "return ", "def ", "class ", "=>", "->",
                       "#include", "public ", "private ", "</", "/>", "SELECT ", "fn ", "if (", "for (", "#!/"]
        for m in markers where s.contains(m) { score += 1 }
        let symbolLines = lines.filter { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            return t.hasSuffix(";") || t.hasSuffix("{") || t.hasSuffix("}") || t.hasSuffix(")") || t.hasPrefix("//")
        }.count
        if lines.count >= 2 && Double(symbolLines) / Double(lines.count) > 0.4 { score += 2 }
        if lines.contains(where: { $0.hasPrefix("    ") || $0.hasPrefix("\t") }) && lines.count > 2 { score += 1 }
        return score >= 2
    }

    static func parseColor(_ raw: String) -> NSColor? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard s.count <= 40 else { return nil }
        if s.hasPrefix("#") || s.range(of: #"^[0-9a-f]{6}$"#, options: .regularExpression) != nil {
            var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
            guard hex.range(of: #"^([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$"#, options: .regularExpression) != nil
            else { return nil }
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let v = UInt64(hex, radix: 16) else { return nil }
            let has8 = hex.count == 8
            let r = Double((v >> (has8 ? 24 : 16)) & 0xff) / 255
            let g = Double((v >> (has8 ? 16 : 8)) & 0xff) / 255
            let b = Double((v >> (has8 ? 8 : 0)) & 0xff) / 255
            let a = has8 ? Double(v & 0xff) / 255 : 1
            return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
        let nums = s.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
            .compactMap(Double.init)
        if s.hasPrefix("rgb"), nums.count >= 3 {
            return NSColor(srgbRed: nums[0] / 255, green: nums[1] / 255, blue: nums[2] / 255,
                           alpha: nums.count > 3 ? min(1, nums[3]) : 1)
        }
        if s.hasPrefix("hsl"), nums.count >= 3 {
            // HSL → HSB
            let h = nums[0] / 360, sl = nums[1] / 100, l = nums[2] / 100
            let v = l + sl * min(l, 1 - l)
            let sv = v == 0 ? 0 : 2 * (1 - l / v)
            return NSColor(hue: h, saturation: sv, brightness: v, alpha: nums.count > 3 ? min(1, nums[3]) : 1)
        }
        return nil
    }

    static func hex(_ c: NSColor) -> String {
        guard let c = c.usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }

    /// Texte d'un multi-clip : ses éléments y sont séparés par une ligne vide.
    static func comboLooksSensitive(_ s: String) -> Bool {
        s.components(separatedBy: "\n\n").contains(where: isSensitive)
    }

    /// Mots de passe, cartes bancaires, IBAN, clés d'API, clés privées, jetons…
    static func isSensitive(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 8, t.count < 5000 else { return false }
        let patterns = [
            #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
            #"\b(sk|pk|rk)[-_](live|test|proj|ant)?[-_]?[A-Za-z0-9_\-]{16,}"#,
            #"\bgh[pousr]_[A-Za-z0-9]{30,}"#,
            #"\bgithub_pat_[A-Za-z0-9_]{40,}"#,
            #"\bAKIA[0-9A-Z]{16}\b"#,
            #"\bxox[abpr]-[A-Za-z0-9-]{10,}"#,
            #"\bAIza[0-9A-Za-z_\-]{35}\b"#,
            #"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}"#,
            #"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}(?: ?[A-Z0-9]{1,4})?\b"#,
        ]
        for p in patterns where t.range(of: p, options: .regularExpression) != nil { return true }
        // Carte bancaire : 13 à 19 chiffres qui passent la clé de Luhn.
        let digits = t.filter(\.isNumber)
        if (13...19).contains(digits.count),
           t.range(of: #"^[\d \-]+$"#, options: .regularExpression) != nil, luhn(digits) { return true }
        // Mot de passe probable : un seul « mot » de 10 à 64 caractères mêlant majuscules, minuscules,
        // chiffres et symboles.
        if !t.contains(where: \.isWhitespace), (10...64).contains(t.count), URL(string: t)?.scheme == nil {
            let classes = [t.contains(where: \.isUppercase), t.contains(where: \.isLowercase),
                           t.contains(where: \.isNumber),
                           t.contains(where: { !$0.isLetter && !$0.isNumber })].filter { $0 }.count
            if classes == 4 && !t.contains("@") && !t.contains("/") && !t.contains(".") { return true }
        }
        return false
    }

    private static func luhn(_ digits: String) -> Bool {
        var sum = 0
        for (i, ch) in digits.reversed().enumerated() {
            guard var d = ch.wholeNumberValue else { return false }
            if i % 2 == 1 { d *= 2; if d > 9 { d -= 9 } }
            sum += d
        }
        return sum % 10 == 0
    }
}
