import Foundation

public struct EventMusicStore: MusicStore {
    let session: MusicSession
    let settleLimit: Duration
    let settlePoll: Duration

    public static let defaultSettleLimit = Duration.seconds(3)
    public static let defaultSettlePoll = Duration.milliseconds(100)
    static let readChunk = 25

    public init(
        connection: any MusicConnection = SystemMusicConnection(),
        eventTimeout: Duration = MusicSession.defaultEventTimeout,
        settleLimit: Duration = EventMusicStore.defaultSettleLimit,
        settlePoll: Duration = EventMusicStore.defaultSettlePoll
    ) {
        session = MusicSession(connection: connection, eventTimeout: eventTimeout)
        self.settleLimit = settleLimit
        self.settlePoll = settlePoll
    }

    public func availability() -> MusicAvailability {
        session.connection.availability()
    }

    func perform<Result>(_ body: () async throws -> Result) async throws -> Result {
        let state = availability()
        guard !state.blocksCalls else { throw ToolError.notAvailable(state) }
        do {
            return try await body()
        } catch let failure as EventFailure {
            let now = availability()
            if now.blocksCalls { throw ToolError.notAvailable(now) }
            throw session.failure(failure)
        }
    }

    func settled(_ condition: () async throws -> Bool) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + settleLimit
        while true {
            if try await condition() { return true }
            if clock.now >= deadline { return false }
            try await Task.sleep(for: settlePoll)
        }
    }

    func playlistSpecifier(_ persistentID: String) async throws -> Specifier? {
        try await session.resolve(
            MusicTerms.playlist, in: .application,
            where: .equals(property: MusicTerms.persistentID.code, value: .text(persistentID))
        ).first
    }

    func requirePlaylist(_ persistentID: String) async throws -> Specifier {
        guard let found = try await playlistSpecifier(persistentID) else {
            throw ToolError.playlistNotFound(id: persistentID)
        }
        return found
    }

    func libraryPlaylist() async throws -> Specifier {
        let found = try await session.resolve(
            MusicTerms.playlist, in: .application,
            where: .equals(
                property: MusicTerms.playlistProperty("specialKind").code,
                value: .enumerated(MusicTerms.specialKinds.code(named: "Library"))))
        guard let library = found.first else {
            throw ToolError.storeFailure("Music did not give its library playlist.")
        }
        return library
    }

    func libraryTracks(_ persistentIDs: [String]) async throws -> [Specifier] {
        guard !persistentIDs.isEmpty else { return [] }
        let library = try await libraryPlaylist()
        return try await session.resolve(
            MusicTerms.track, in: library, where: Self.anyPersistentID(persistentIDs))
    }

    func libraryTrack(_ persistentID: String) async throws -> Specifier? {
        try await libraryTracks([persistentID]).first
    }

    static func anyPersistentID(_ persistentIDs: [String]) -> Test {
        let terms = persistentIDs.map { Test.equals(property: MusicTerms.persistentID.code, value: .text($0)) }
        return terms.count == 1 ? terms[0] : .anyOf(terms)
    }

    func item(_ reference: ItemReference) async throws -> Specifier {
        if let track = reference.trackPersistentID, !track.isEmpty {
            guard let found = try await libraryTrack(track) else { throw ToolError.notFound(ids: [track]) }
            return found
        }
        if let playlist = reference.playlistPersistentID, !playlist.isEmpty {
            return try await requirePlaylist(playlist)
        }
        throw ToolError.exactlyOne(of: ["track_id", "playlist_id"])
    }

    func identifier(of specifier: Specifier) -> Int? {
        if case .element(_, .identifier(let value), _) = specifier { return value.integerValue }
        return nil
    }

    func trackProperties(_ definitions: [PropertyDefinition], of elements: Specifier) async throws
        -> [[String: EventValue]]
    {
        var rows: [[String: EventValue]] = []
        for definition in definitions {
            let values = try await session.column(definition, of: elements)
            if rows.isEmpty { rows = Array(repeating: [:], count: values.count) }
            guard values.count == rows.count else {
                throw ToolError.storeFailure(
                    "Music answered '\(definition.name)' for \(values.count) objects where \(rows.count) were asked.")
            }
            for (position, value) in values.enumerated() { rows[position][definition.key] = value }
        }
        return rows
    }

    static func trackRow(_ values: [String: EventValue]) throws -> TrackRow {
        func definition(_ key: String) -> PropertyDefinition {
            MusicTerms.rowProperties.first { $0.key == key }!
        }
        func value(_ key: String) -> EventValue { values[key] ?? .missing }
        func text(_ key: String) throws -> String { try definition(key).text(value(key)) }
        func integer(_ key: String) throws -> Int { try definition(key).integer(value(key)) }
        func flag(_ key: String) throws -> Bool { try definition(key).boolean(value(key)) }
        func moment(_ key: String) throws -> Date? { try definition(key).date(value(key)) }
        let cloudStatus = try definition("cloudStatus").choice(value("cloudStatus"))
        return TrackRow(
            persistentID: try text("persistentID"), name: try text("name"), artist: try text("artist"),
            albumArtist: try text("albumArtist"), album: try text("album"), genre: try text("genre"),
            composer: try text("composer"), comment: try text("comment"), kind: try text("kind"),
            cloudStatus: cloudStatus, year: try integer("year"),
            bpm: try integer("bpm"), duration: try definition("duration").real(value("duration")),
            trackNumber: try integer("trackNumber"), discNumber: try integer("discNumber"),
            playedCount: try integer("playedCount"), skippedCount: try integer("skippedCount"),
            rating: try integer("rating"), size: try integer("size"), favorited: try flag("favorited"),
            disliked: try flag("disliked"), compilation: try flag("compilation"),
            playedDate: try moment("playedDate"), skippedDate: try moment("skippedDate"),
            dateAdded: try moment("dateAdded"))
    }

    func trackRows(of elements: Specifier) async throws -> [TrackRow] {
        try await trackProperties(MusicTerms.rowProperties, of: elements).map(Self.trackRow)
    }

    func trackRow(of track: Specifier) async throws -> TrackRow {
        guard let row = try await trackRows(of: track).first else {
            throw ToolError.storeFailure("Music did not read the track.")
        }
        return row
    }

    func playlistDetail(of playlist: Specifier, isUser: Bool) async throws -> PlaylistDetail {
        var unreadable: [String: String] = [:]
        func attempt(_ key: String, _ body: (PropertyDefinition, EventValue) throws -> Void) async throws {
            let definition = MusicTerms.playlistProperty(key)
            switch try await session.outcome(of: playlist.property(definition.code)) {
            case .value(let value): try body(definition, value)
            case .failed(let failure): unreadable[key] = "error \(failure.number)"
            }
        }
        var description = ""
        var favorited = false
        var disliked = false
        var size = 0
        var time = ""
        var visible = true
        var shared = false
        try await attempt("description") { description = try $0.text($1) }
        try await attempt("favorited") { favorited = try $0.boolean($1) }
        try await attempt("disliked") { disliked = try $0.boolean($1) }
        try await attempt("size") { size = try $0.integer($1) }
        try await attempt("time") { time = try $0.text($1) }
        try await attempt("visible") { visible = try $0.boolean($1) }
        if isUser { try await attempt("shared") { shared = try $0.boolean($1) } }
        var parentID = ""
        var parentName = ""
        let parent = MusicTerms.playlistProperty("parent")
        switch try await session.outcome(of: playlist.property(parent.code)) {
        case .value(.specifier(let found)):
            parentID = try MusicTerms.persistentID.text(try await session.read(MusicTerms.persistentID, of: found))
            parentName = try MusicTerms.name.text(try await session.read(MusicTerms.name, of: found))
        case .value(.missing): break
        case .value(let other): throw parent.unexpected(other)
        case .failed(let failure) where failure.number == EventFailure.noSuchObject: break
        case .failed(let failure): unreadable["parent"] = "error \(failure.number)"
        }
        return PlaylistDetail(
            description: description, favorited: favorited, disliked: disliked, shared: shared,
            parentName: parentName, parentID: parentID, size: size, time: time, visible: visible,
            unreadable: unreadable)
    }

    static func propertyValue(_ value: EventValue, of definition: PropertyDefinition) throws -> PropertyValue? {
        switch definition.kind {
        case .text: return .text(try definition.text(value))
        case .integer, .wideInteger: return .integer(try definition.integer(value))
        case .real: return .real(try definition.real(value))
        case .boolean: return .boolean(try definition.boolean(value))
        case .date: return try definition.date(value).map(PropertyValue.date)
        case .choice: return .choice(try definition.choice(value))
        default: return nil
        }
    }

    static func eventValue(_ value: PropertyValue, for definition: PropertyDefinition) throws -> EventValue {
        switch (value, definition.kind) {
        case (.text(let text), _): return .text(text)
        case (.integer(let number), _): return .integer(number)
        case (.real(let number), _): return .real(number)
        case (.boolean(let flag), _): return .boolean(flag)
        case (.date(let moment), _): return .date(moment)
        case (.choice(let name), .choice(let enumeration)):
            guard let code = enumeration.code(for: name) else {
                throw ToolError.badArgument(name: definition.key, reason: "'\(name)' is not one of \(enumeration.names.joined(separator: ", "))")
            }
            return .enumerated(code)
        case (.choice, _): throw definition.unexpected(.missing)
        }
    }
}
