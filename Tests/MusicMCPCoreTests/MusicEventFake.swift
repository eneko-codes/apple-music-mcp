import Foundation
import Synchronization

@testable import MusicMCPCore

func describe(_ value: EventValue) -> String {
    switch value {
    case .text(let text): return "\"\(text)\""
    case .integer(let number): return "\(number)"
    case .real(let number): return "\(number)"
    case .boolean(let flag): return "\(flag)"
    case .enumerated(let code): return "\(code)"
    case .date(let moment): return "date \(Int(moment.timeIntervalSince1970))"
    case .specifier(let specifier): return describe(specifier)
    case .type(let code): return "type \(code)"
    case .file(let path): return "file \(path)"
    case .list(let items): return "{" + items.map(describe).joined(separator: ", ") + "}"
    case .missing: return "missing"
    default: return "?"
    }
}

func describe(_ test: Test) -> String {
    switch test {
    case .compare(let property, let comparison, let value):
        let symbol = comparison == .equals ? "=" : comparison == .atLeast ? ">=" : "<="
        return "\(property)\(symbol)\(describe(value))"
    case .allOf(let terms): return terms.map(describe).joined(separator: " and ")
    case .anyOf(let terms): return terms.map(describe).joined(separator: " or ")
    }
}

func describe(_ specifier: Specifier) -> String {
    switch specifier {
    case .application:
        return "app"
    case .property(let code, let container):
        return "\(describe(container)).\(code)"
    case .element(let kind, let selector, let container):
        let chosen: String
        switch selector {
        case .index(let position): chosen = "[\(position)]"
        case .range(let first, let last): chosen = "[\(first):\(last)]"
        case .all: chosen = "[*]"
        case .name(let name): chosen = "[\"\(name)\"]"
        case .identifier(let value): chosen = "[id \(describe(value))]"
        case .test(let test): chosen = "[whose \(describe(test))]"
        case .other(let form): chosen = "[\(form)]"
        }
        return "\(describe(container)).\(kind)\(chosen)"
    }
}

final class FakeMusicConnection: MusicConnection, @unchecked Sendable {
    typealias Reply = Result<EventValue, EventFailure>

    private let state = Mutex<State>(State())

    struct State {
        var events: [ScriptEvent] = []
        var scripts: [String: [Reply]] = [:]
        var availability = MusicAvailability.ready
    }

    var events: [ScriptEvent] { state.withLock { $0.events } }

    func availability() -> MusicAvailability { state.withLock { $0.availability } }

    func setAvailability(_ value: MusicAvailability) { state.withLock { $0.availability = value } }

    func answer(_ key: String, _ value: EventValue) { state.withLock { $0.scripts[key] = [.success(value)] } }

    func answers(_ key: String, _ values: [EventValue]) {
        state.withLock { $0.scripts[key] = values.map { .success($0) } }
    }

    func fail(_ key: String, _ failure: EventFailure) { state.withLock { $0.scripts[key] = [.failure(failure)] } }

    func key(_ event: ScriptEvent) -> String {
        let verb = event.eventID == "getd" ? "get" : event.eventID == "cnte" ? "count" : "\(event.eventClass)\(event.eventID)"
        guard let direct = event.directObject else { return verb }
        return "\(verb) \(describe(direct))"
    }

    func send(_ event: ScriptEvent, timeout: Duration) async throws -> EventValue {
        let outcome: Reply = state.withLock { state in
            state.events.append(event)
            let name = key(event)
            if let direct = event.directObject, let refused = Music.refusal(of: direct) { return .failure(refused) }
            guard var queue = state.scripts[name], !queue.isEmpty else { return .success(.missing) }
            let next = queue.count > 1 ? queue.removeFirst() : queue[0]
            state.scripts[name] = queue
            return next
        }
        return try outcome.get()
    }

    func sent(_ name: String) -> [ScriptEvent] { events.filter { key($0) == name } }

    func sent(prefix: String) -> [ScriptEvent] { events.filter { key($0).hasPrefix(prefix) } }
}

enum Music {
    static let library = Specifier.application.identified(MusicTerms.playlist, .integer(1))
    static let libraryName = describe(library)

    static func refusal(of value: EventValue) -> EventFailure? {
        guard case .specifier(var specifier) = value else { return nil }
        while true {
            switch specifier {
            case .application: return nil
            case .property(_, let container): specifier = container
            case .element(let kind, .range, let container):
                if kind == MusicTerms.track && container == library { return nil }
                return EventFailure(number: kind == MusicTerms.track ? EventFailure.noSuchObject : -1708, message: nil)
            case .element(_, _, let container): specifier = container
            }
        }
    }

    static func playlist(_ identifier: Int) -> Specifier {
        .application.identified(MusicTerms.playlist, .integer(identifier))
    }

    static func track(_ identifier: Int, in container: Specifier = library) -> Specifier {
        container.identified(MusicTerms.track, .integer(identifier))
    }

    static func byPersistentID(_ id: String) -> Test { .equals(property: MusicTerms.persistentID.code, value: .text(id)) }

    static func whosePlaylist(_ id: String) -> String {
        "get " + describe(Specifier.application.whose(MusicTerms.playlist, byPersistentID(id)))
    }

    static var libraryLookup: String {
        "get " + describe(
            Specifier.application.whose(
                MusicTerms.playlist,
                .equals(
                    property: MusicTerms.playlistProperty("specialKind").code,
                    value: .enumerated(MusicTerms.specialKinds.code(named: "Library")))))
    }

    static func prepareLibrary(_ connection: FakeMusicConnection) {
        connection.answer(libraryLookup, .list([.specifier(library)]))
    }

    static func preparePlaylist(
        _ connection: FakeMusicConnection, id: String, number: Int, name: String, tracks: Int = 0,
        kind: String = "kNon", classCode: Code = "cUsP", smart: Bool = false, genius: Bool = false
    ) -> Specifier {
        let spec = playlist(number)
        let path = describe(spec)
        connection.answer(whosePlaylist(id), .list([.specifier(spec)]))
        connection.answer("get \(path).pPIS", .text(id))
        connection.answer("get \(path).pnam", .text(name))
        connection.answer("count \(path)", .integer(tracks))
        connection.answer("get \(path).pDur", .integer(tracks * 200))
        connection.answer("get \(path).pSpK", .enumerated(Code(kind)))
        connection.answer("get \(path).pcls", .type(classCode))
        connection.answer("get \(path).pSmt", .boolean(smart))
        connection.answer("get \(path).pGns", .boolean(genius))
        return spec
    }

    static func rowValues(id: String, name: String) -> [String: EventValue] {
        [
            "persistentID": .text(id), "name": .text(name), "artist": .text("Invented Band"),
            "albumArtist": .text(""), "album": .text("Invented Album"), "genre": .text("Pop"),
            "composer": .text(""), "comment": .text(""), "kind": .text("MPEG audio file"),
            "cloudStatus": .enumerated("kPur"), "year": .integer(2001), "bpm": .integer(0),
            "duration": .real(200.5), "trackNumber": .integer(1), "discNumber": .integer(1),
            "playedCount": .integer(3), "skippedCount": .integer(0), "rating": .integer(60),
            "size": .integer(5_000_000_000), "favorited": .boolean(false), "disliked": .boolean(false),
            "compilation": .boolean(false), "playedDate": .missing, "skippedDate": .missing,
            "dateAdded": .date(Date(timeIntervalSince1970: 1_600_000_000)),
        ]
    }

    static func prepareTrackRows(
        _ connection: FakeMusicConnection, elements: Specifier, rows: [[String: EventValue]], single: Bool = false
    ) {
        let path = describe(elements)
        for definition in MusicTerms.rowProperties {
            let column = rows.map { $0[definition.key] ?? .missing }
            connection.answer("get \(path).\(definition.code)", single ? column[0] : .list(column))
        }
    }
}
