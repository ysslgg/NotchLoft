import Foundation

// Le seul langage admis sur le socket : un objet JSON par connexion, 1 024 octets au plus.
// Une clé inconnue, un type inattendu ou une valeur hors liste : tout le message est refusé.

package enum AgentEvent: String, Codable, CaseIterable, Sendable {
    case sessionStarted = "session.start"
    case turnStarted = "turn.start"
    /// Un essai d'appel au modèle a échoué. L'agent peut recommencer.
    case attemptFailed = "attempt.fail"
    /// L'agent avance : un outil a rendu son résultat, un nouvel essai part…
    case activity
    case permissionRequested = "wait.permission"
    case answerRequested = "wait.answer"
    /// L'agent attend une nouvelle demande, sans dire comment la précédente s'est finie.
    case idle = "session.idle"
    case turnFinished = "turn.finish"
    case turnFailed = "turn.fail"
    case interrupted = "turn.interrupt"
    case sessionEnded = "session.end"

    /// Départage deux événements de la même milliseconde : une fin ne passe jamais avant un début.
    package var order: Int { Self.allCases.firstIndex(of: self)! }
}

package struct AgentMessage: Equatable, Sendable {
    package static let version = 1
    package static let maxBytes = 1024
    /// Avance d'horloge tolérée, et âge maximal (un message peut attendre le réveil du Mac).
    package static let maxFuture: TimeInterval = 10
    package static let maxAge: TimeInterval = 24 * 3600

    package enum Rejection: Error, Equatable {
        case tooLarge, malformed, unsupportedVersion, unknownField, invalidValue, outOfTime
        /// L'agent ne sait pas dire cela : le message est faux.
        case notSupportedByProvider
    }

    package let id: AgentToken
    package let provider: AgentProviderID
    package let event: AgentEvent
    package let session: AgentToken
    package var turn: AgentToken?
    /// Sous-agent à l'origine de l'événement. nil : l'agent principal.
    package var agent: AgentToken?
    package var tool: AgentToken?
    /// Heure de l'événement, à la milliseconde.
    package var at: Date
    /// Processus de l'agent, pour remarquer sa disparition.
    package var pid: Int32?
    package var failure: AgentFailure?
    /// Tâches de fond restantes à la fin d'une réponse. nil : inconnu.
    package var background: Int?

    package init(id: AgentToken = .random(), provider: AgentProviderID, event: AgentEvent, session: AgentToken, turn: AgentToken? = nil,
                 agent: AgentToken? = nil, tool: AgentToken? = nil, at: Date, pid: Int32? = nil, failure: AgentFailure? = nil, background: Int? = nil) {
        (self.id, self.provider, self.event, self.session, self.turn, self.agent) = (id, provider, event, session, turn, agent)
        (self.tool, self.at, self.pid, self.failure, self.background) = (tool, at, pid, failure, background)
    }

    // MARK: Lecture

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
        init(_ field: Field) { stringValue = field.rawValue }
    }

    /// Liste fermée des champs admis.
    enum Field: String, CaseIterable {
        case version = "v", id, provider, event, session, turn, agent, tool, at, pid, failure, background
    }

    private struct Wire: Decodable {
        let message: AgentMessage

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let version = try? c.decode(Int.self, forKey: Key(.version)) else { throw Rejection.malformed }
            guard version == AgentMessage.version else { throw Rejection.unsupportedVersion }
            guard c.allKeys.allSatisfy({ Field(rawValue: $0.stringValue) != nil }) else { throw Rejection.unknownField }

            func value<T: Decodable>(_ field: Field, _: T.Type = T.self) throws -> T? {
                guard c.contains(Key(field)) else { return nil }
                // Un champ présent doit avoir le bon type : null ou un nombre à la place d'un texte est refusé.
                guard let v = try? c.decode(T.self, forKey: Key(field)) else { throw Rejection.invalidValue }
                return v
            }
            func token(_ field: Field) throws -> AgentToken? {
                guard let s: String = try value(field) else { return nil }
                guard let t = AgentToken(hex: s) else { throw Rejection.invalidValue }
                return t
            }
            guard let id = try token(.id), let session = try token(.session), let ms: Int64 = try value(.at),
                  let provider: AgentProviderID = try value(.provider), let event: AgentEvent = try value(.event)
            else { throw Rejection.invalidValue }
            message = AgentMessage(id: id, provider: provider, event: event, session: session,
                                   turn: try token(.turn), agent: try token(.agent), tool: try token(.tool),
                                   at: Date(timeIntervalSince1970: Double(ms) / 1000), pid: try value(.pid),
                                   failure: try value(.failure), background: try value(.background))
        }
    }

    package static func decode(_ data: Data, now: Date) throws -> AgentMessage {
        guard data.count <= maxBytes else { throw Rejection.tooLarge }
        let message: AgentMessage
        do { message = try JSONDecoder().decode(Wire.self, from: data).message }
        catch let r as Rejection { throw r }
        catch { throw Rejection.malformed }
        try message.validate(now: now)
        return message
    }

    /// Un champ n'est admis qu'avec l'événement qu'il précise.
    private func validate(now: Date) throws {
        guard provider.adapter.events.contains(event) else { throw Rejection.notSupportedByProvider }
        guard (failure != nil) == (event == .turnFailed), failure != .lastAttempt,
              background == nil || (event == .turnFinished && (0...999).contains(background!)),
              tool == nil || [.activity, .permissionRequested, .answerRequested].contains(event),
              pid == nil || pid! > 1
        else { throw Rejection.invalidValue }
        let age = now.timeIntervalSince(at)
        guard age >= -Self.maxFuture, age <= Self.maxAge else { throw Rejection.outOfTime }
    }

    // MARK: Écriture

    package func encoded() -> Data {
        var o: [Field: Any] = [.version: Self.version, .id: id.hex, .provider: provider.rawValue, .event: event.rawValue,
                               .session: session.hex, .at: Int64((at.timeIntervalSince1970 * 1000).rounded())]
        o[.turn] = turn?.hex
        o[.agent] = agent?.hex
        o[.tool] = tool?.hex
        o[.pid] = pid
        o[.failure] = failure?.rawValue
        o[.background] = background
        let named = Dictionary(uniqueKeysWithValues: o.map { ($0.key.rawValue, $0.value) })
        return try! JSONSerialization.data(withJSONObject: named, options: .sortedKeys)
    }
}
