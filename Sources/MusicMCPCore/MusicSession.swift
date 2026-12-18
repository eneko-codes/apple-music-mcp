import Foundation

public struct MusicSession: Sendable {
    public let connection: any MusicConnection
    public let eventTimeout: Duration

    public static let defaultEventTimeout = Duration.seconds(30)

    public init(connection: any MusicConnection, eventTimeout: Duration = MusicSession.defaultEventTimeout) {
        self.connection = connection
        self.eventTimeout = eventTimeout
    }

    enum Outcome: Sendable {
        case value(EventValue)
        case failed(EventFailure)
    }

    func failure(_ failure: EventFailure) -> ToolError {
        if failure.number == EventFailure.timedOut {
            return .eventTimedOut(seconds: Int(eventTimeout.components.seconds))
        }
        let detail = failure.message.map { ": \(ToolStandard.echo($0))" } ?? ""
        return .storeFailure("Music did not carry out an Apple event (error \(failure.number))\(detail)")
    }

    @discardableResult
    func send(_ event: ScriptEvent) async throws -> EventValue {
        try await connection.send(event, timeout: eventTimeout)
    }

    func outcome(of target: Specifier) async throws -> Outcome {
        do {
            return .value(try await send(MusicTerms.Commands.get.event(direct: .specifier(target))))
        } catch let failure as EventFailure where !failure.musicIsLost {
            return .failed(failure)
        }
    }

    func get(_ target: Specifier) async throws -> EventValue {
        try await send(MusicTerms.Commands.get.event(direct: .specifier(target)))
    }

    func read(_ definition: PropertyDefinition, of target: Specifier) async throws -> EventValue {
        switch try await outcome(of: target.property(definition.code)) {
        case .value(let value): return value
        case .failed(let failure): throw Self.readFailure(failure, property: definition.name)
        }
    }

    func readAbsentWhenNoSuchObject(_ definition: PropertyDefinition, of target: Specifier) async throws
        -> EventValue
    {
        switch try await outcome(of: target.property(definition.code)) {
        case .value(let value): return value
        case .failed(let failure) where failure.number == EventFailure.noSuchObject: return .missing
        case .failed(let failure): throw Self.readFailure(failure, property: definition.name)
        }
    }

    static func readFailure(_ failure: EventFailure, property: String) -> ToolError {
        .readFailed(property: property, number: failure.number, detail: failure.message)
    }

    func column(_ definition: PropertyDefinition, of elements: Specifier) async throws -> [EventValue] {
        let reply = try await read(definition, of: elements)
        return reply.listValue ?? [reply]
    }

    func set(_ definition: PropertyDefinition, of target: Specifier, to value: EventValue) async throws {
        try await send(
            MusicTerms.Commands.set.event(direct: .specifier(target.property(definition.code)), [("to", value)]))
    }

    func count(_ kind: Code, of container: Specifier) async throws -> Int {
        let reply = try await send(
            MusicTerms.Commands.count.event(direct: .specifier(container), [("each", .type(kind))]))
        guard let total = reply.integerValue else {
            throw ToolError.storeFailure("Music did not answer a count with a number.")
        }
        return total
    }

    func delete(_ target: Specifier) async throws {
        try await send(MusicTerms.Commands.delete.event(direct: .specifier(target)))
    }

    func specifiers(of reply: EventValue) throws -> [Specifier] {
        switch reply {
        case .missing: return []
        case .specifier(let found): return [found]
        case .list(let items):
            return try items.flatMap { try specifiers(of: $0) }
        default:
            throw ToolError.storeFailure("Music answered with \(reply.typeName) where objects were expected.")
        }
    }

    func resolve(_ kind: Code, in container: Specifier, where test: Test) async throws -> [Specifier] {
        do {
            return try specifiers(of: try await get(container.whose(kind, test)))
        } catch let failure as EventFailure where failure.number == EventFailure.noSuchObject {
            return []
        }
    }
}

extension EventValue {
    var typeName: String {
        switch self {
        case .missing: return "a missing value"
        case .boolean: return "a boolean"
        case .integer: return "an integer"
        case .real: return "a real number"
        case .text: return "text"
        case .date: return "a date"
        case .file: return "a file"
        case .type: return "a type"
        case .enumerated: return "an enumerator"
        case .list: return "a list"
        case .record: return "a record"
        case .specifier: return "an object"
        case .insertion: return "a location"
        case .data(let code, let bytes): return "\(bytes.count) bytes of type '\(code)'"
        }
    }
}

extension PropertyDefinition {
    func unexpected(_ value: EventValue) -> ToolError {
        .storeFailure("Music answered '\(name)' with \(value.typeName) where a different type was expected.")
    }

    func text(_ value: EventValue) throws -> String {
        switch value {
        case .text(let text): return text
        case .missing: return ""
        default: throw unexpected(value)
        }
    }

    func integer(_ value: EventValue) throws -> Int {
        switch value {
        case .missing: return 0
        default:
            guard let number = value.integerValue else { throw unexpected(value) }
            return number
        }
    }

    func real(_ value: EventValue) throws -> Double {
        switch value {
        case .missing: return 0
        default:
            guard let number = value.realValue else { throw unexpected(value) }
            return number
        }
    }

    func boolean(_ value: EventValue) throws -> Bool {
        switch value {
        case .missing: return false
        case .boolean(let flag): return flag
        default: throw unexpected(value)
        }
    }

    func date(_ value: EventValue) throws -> Date? {
        switch value {
        case .missing: return nil
        case .date(let moment): return moment.timeIntervalSince1970 < 0 ? nil : moment
        default: throw unexpected(value)
        }
    }

    func choice(_ value: EventValue) throws -> String {
        guard case .choice(let enumeration) = kind else { preconditionFailure("'\(name)' is not an enumeration") }
        switch value {
        case .missing: return ""
        case .enumerated(let code), .type(let code): return enumeration.name(for: code) ?? code.description
        default: throw unexpected(value)
        }
    }
}
