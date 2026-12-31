import Foundation

/// Ce qui est gardé d'un événement envoyé par un agent : une poignée de champs courts.
/// Tout le reste (message, réponse, code, commande, chemin) défile octet par octet sans être décodé ni conservé.
package struct AgentHook {
    /// Liste fermée, au premier niveau seulement : un champ du même nom dans les données d'un outil est ignoré.
    package enum Field: String, CaseIterable {
        case event = "hook_event_name", session = "session_id"
        case claudeTurn = "prompt_id", codexTurn = "turn_id"
        case agent = "agent_id", tool = "tool_name"
        case source, error, status, kind
        case notification = "notification_type", background = "background_tasks"
        /// Seule compte l'absence de valeur (hasNoTranscript) : le chemin lui-même n'est jamais copié.
        case transcript = "transcript_path"
    }

    private var texts: [Field: String] = [:]
    private var counts: [Field: Int] = [:]
    /// La session n'est enregistrée nulle part : `transcript_path` vaut null.
    package private(set) var hasNoTranscript = false

    package init?(_ data: Data) {
        var r = Reader()
        data.withUnsafeBytes { r.read($0) }
        guard let h = r.finish() else { return nil }
        self = h
    }

    private init(texts: [Field: String], counts: [Field: Int], hasNoTranscript: Bool) {
        (self.texts, self.counts, self.hasNoTranscript) = (texts, counts, hasNoTranscript)
    }

    /// Absent, vide, trop long ou contenant une séquence d'échappement : nil. Aucun identifiant n'est ainsi fait.
    func text(_ f: Field) -> String? { texts[f] }
    /// Nombre d'éléments d'une liste, jamais leur contenu.
    func count(_ f: Field) -> Int? { counts[f] }

    /// Lecture au fil de l'eau : la mémoire utilisée ne dépend pas de la taille de l'événement.
    package struct Reader {
        private static let maxText = 256
        private static let fields = Dictionary(uniqueKeysWithValues: Field.allCases.map { (Array($0.rawValue.utf8), $0) })

        private var texts: [Field: String] = [:]
        private var counts: [Field: Int] = [:]
        private var hasNoTranscript = false
        private var depth = 0
        private var ended = false
        private var invalid = false
        private var inString = false
        private var escaped = false
        /// Texte en cours de copie : une clé du premier niveau, ou la valeur d'un champ voulu.
        private var copying = false
        private var usable = true
        private var copy: [UInt8] = []
        private var expectsKey = true
        private var readsKey = false
        private var field: Field?
        /// Liste comptée, et si l'élément en cours l'a déjà été.
        private var counted: Field?
        private var inElement = false

        package init() {}

        package mutating func read(_ bytes: UnsafeRawBufferPointer) {
            var i = 0
            while i < bytes.count, !invalid {
                let c = bytes[i]
                i += 1
                if inString {
                    if !copying {
                        // Contenu ignoré : on ne cherche que la fin du texte.
                        if escaped { escaped = false } else if c == 0x5C { escaped = true } else if c == 0x22 { inString = false }
                    } else if escaped {
                        escaped = false
                    } else if c == 0x5C {
                        (escaped, usable) = (true, false)
                    } else if c == 0x22 {
                        endText()
                    } else if copy.count < Self.maxText {
                        copy.append(c)
                    } else {
                        usable = false
                    }
                    continue
                }
                switch c {
                case 0x20, 0x09, 0x0A, 0x0D: continue
                case _ where ended || (depth == 0 && c != 0x7B): invalid = true
                case 0x22:
                    noteElement()
                    inString = true
                    if depth == 1, expectsKey || (field != nil && field != .transcript) {
                        (copying, usable, readsKey) = (true, true, expectsKey)
                        copy.removeAll(keepingCapacity: true)
                    }
                case 0x7B, 0x5B:
                    noteElement()
                    if depth == 1, c == 0x5B, let f = field { (counted, counts[f], inElement) = (f, 0, false) }
                    depth += 1
                case 0x7D, 0x5D:
                    depth -= 1
                    if depth == 1 { counted = nil }
                    if depth == 0 { ended = true }
                case 0x2C:
                    if depth == 1 { (expectsKey, field) = (true, nil) }
                    if depth == 2 { inElement = false }
                case 0x3A: break
                default:
                    noteElement()
                    if depth == 1, field == .transcript, c == 0x6E { hasNoTranscript = true }   // « n » de null
                }
            }
        }

        private mutating func noteElement() {
            guard depth == 2, let f = counted, !inElement else { return }
            inElement = true
            counts[f, default: 0] += 1
        }

        private mutating func endText() {
            (inString, copying) = (false, false)
            if readsKey {
                field = usable ? Self.fields[copy] : nil
                expectsKey = false
            } else if let f = field, usable, !copy.isEmpty {
                texts[f] = String(decoding: copy, as: UTF8.self)
            }
        }

        /// nil si l'événement est coupé ou n'est pas un objet JSON.
        package func finish() -> AgentHook? { ended && !invalid ? AgentHook(texts: texts, counts: counts, hasNoTranscript: hasNoTranscript) : nil }
    }
}
