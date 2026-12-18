import Foundation

struct PlaylistColumns {
    let persistentIDs: [EventValue]
    let names: [EventValue]
    let durations: [EventValue]
    let kinds: [EventValue]
    let classes: [EventValue]

    func page(_ positions: Range<Int>) -> PlaylistColumns {
        PlaylistColumns(
            persistentIDs: Array(persistentIDs[positions]), names: Array(names[positions]),
            durations: Array(durations[positions]), kinds: Array(kinds[positions]),
            classes: Array(classes[positions]))
    }
}

extension EventMusicStore {

    static func test(for filter: TrackFilter) -> Test? {
        func code(_ key: String) -> Code { MusicTerms.trackProperty(key)!.code }
        var terms: [Test] = []
        if let genre = filter.genre { terms.append(.equals(property: code("genre"), value: .text(genre))) }
        if let year = filter.yearFrom {
            terms.append(.compare(property: code("year"), comparison: .atLeast, value: .integer(year)))
        }
        if let year = filter.yearTo {
            terms.append(.compare(property: code("year"), comparison: .atMost, value: .integer(year)))
        }
        if let added = filter.addedFrom {
            terms.append(.compare(property: code("dateAdded"), comparison: .atLeast, value: .date(added)))
        }
        if let added = filter.addedTo {
            terms.append(.compare(property: code("dateAdded"), comparison: .atMost, value: .date(added)))
        }
        if let played = filter.playedCountFrom {
            terms.append(.compare(property: code("playedCount"), comparison: .atLeast, value: .integer(played)))
        }
        if let played = filter.playedCountTo {
            terms.append(.compare(property: code("playedCount"), comparison: .atMost, value: .integer(played)))
        }
        if let rating = filter.ratingFrom {
            terms.append(.compare(property: code("rating"), comparison: .atLeast, value: .integer(rating)))
        }
        if let favorited = filter.favorited {
            terms.append(.equals(property: code("favorited"), value: .boolean(favorited)))
        }
        switch terms.count {
        case 0: return nil
        case 1: return terms[0]
        default: return .allOf(terms)
        }
    }

    func container(for playlistPersistentID: String?) async throws -> Specifier {
        if let playlistPersistentID, !playlistPersistentID.isEmpty { return try await requirePlaylist(playlistPersistentID) }
        return try await libraryPlaylist()
    }

    func identifiers(of elements: Specifier) async throws -> [Int] {
        switch try await session.outcome(of: elements.property(MusicTerms.identifier.code)) {
        case .value(let value):
            return try (value.listValue ?? [value]).map { try MusicTerms.identifier.integer($0) }
        case .failed(let failure) where failure.number == EventFailure.noSuchObject:
            return []
        case .failed(let failure):
            throw MusicSession.readFailure(failure, property: MusicTerms.identifier.name)
        }
    }

    func libraryPage(of library: Specifier, walk: Walk) async throws -> TrackPage {
        let total = try await session.count(MusicTerms.track, of: library)
        var index = min(max(walk.skip, 0), total)
        var rows: [TrackRow] = []
        var stop = WalkStop.end
        while index < total {
            if rows.count >= walk.read {
                stop = .readLimit
                break
            }
            if let deadline = walk.deadline, deadline.timeIntervalSinceNow <= 0 {
                stop = .deadline
                break
            }
            let size = min(Self.readChunk, walk.read - rows.count, total - index)
            let chunk = try await trackRows(
                of: library.range(MusicTerms.track, from: index + 1, through: index + size))
            guard chunk.count == size else {
                throw ToolError.storeFailure("Music answered \(chunk.count) tracks where \(size) were asked.")
            }
            rows += chunk
            index += size
        }
        return TrackPage(rows: rows, scanned: rows.count, stop: stop, candidates: stop == .end ? index : total)
    }

    func identifiedTracks(in container: Specifier, identifiers: [Int], walk: Walk) async throws -> TrackPage {
        let total = identifiers.count
        var index = min(max(walk.skip, 0), total)
        var rows: [TrackRow] = []
        var stop = WalkStop.end
        var scanned = 0
        while index < total {
            if scanned >= walk.read {
                stop = .readLimit
                break
            }
            if let deadline = walk.deadline, deadline.timeIntervalSinceNow <= 0 {
                stop = .deadline
                break
            }
            let size = min(Self.readChunk, walk.read - scanned, total - index)
            let wanted = Array(identifiers[index..<(index + size)])
            var unique: [Int] = []
            for identifier in wanted where !unique.contains(identifier) { unique.append(identifier) }
            let test = Test.anyOf(unique.map { .equals(property: MusicTerms.identifier.code, value: .integer($0)) })
            let found = try await trackProperties(
                MusicTerms.rowProperties + [MusicTerms.identifier],
                of: container.whose(MusicTerms.track, test.singleTerm))
            var byIdentifier: [Int: TrackRow] = [:]
            for values in found {
                let identifier = try MusicTerms.identifier.integer(values["id"] ?? .missing)
                if byIdentifier[identifier] == nil { byIdentifier[identifier] = try Self.trackRow(values) }
            }
            rows += wanted.compactMap { byIdentifier[$0] }
            scanned = rows.count
            index += size
        }
        return TrackPage(rows: rows, scanned: scanned, stop: stop, candidates: stop == .end ? index : total)
    }

    public func tracks(matching filter: TrackFilter, walk: Walk) async throws -> TrackPage {
        try await perform {
            let source = try await container(for: filter.playlistPersistentID)
            let chosen: Specifier
            if let test = Self.test(for: filter) {
                chosen = source.whose(MusicTerms.track, test)
            } else if filter.playlistPersistentID?.isEmpty == false {
                chosen = source.every(MusicTerms.track)
            } else {
                return try await libraryPage(of: source, walk: walk)
            }
            let identifiers = try await identifiers(of: chosen)
            return try await identifiedTracks(in: source, identifiers: identifiers, walk: walk)
        }
    }

    public func search(
        query: String, area: String?, playlistPersistentID: String?, walk: Walk
    ) async throws -> TrackPage {
        try await perform {
            let source = try await container(for: playlistPersistentID)
            var fields: [(String, EventValue)] = [("for", .text(query))]
            if let area, let code = MusicTerms.searchAreas.code(for: area) { fields.append(("only", .enumerated(code))) }
            let reply: EventValue
            do {
                reply = try await session.send(
                    MusicTerms.Commands.search.event(direct: .specifier(source), fields))
            } catch let failure as EventFailure where failure.number == EventFailure.noSuchObject {
                reply = .missing
            }
            let found = try session.specifiers(of: reply)
            let identifiers = try found.map { specifier -> Int in
                guard let identifier = identifier(of: specifier) else {
                    throw ToolError.storeFailure("Music answered the search with a track that has no id.")
                }
                return identifier
            }
            return try await identifiedTracks(in: source, identifiers: identifiers, walk: walk)
        }
    }

    func playlistInfos(
        specifiers: [Specifier], columns: PlaylistColumns, detail: Bool
    ) async throws -> [PlaylistInfo] {
        var infos: [PlaylistInfo] = []
        let durationProperty = MusicTerms.playlistProperty("duration")
        let kindProperty = MusicTerms.playlistProperty("specialKind")
        for (position, specifier) in specifiers.enumerated() {
            guard case .type(let classCode) = columns.classes[position] else {
                throw MusicTerms.className.unexpected(columns.classes[position])
            }
            let isUser = MusicTerms.userPlaylistClasses.contains(classCode)
            var smart = false
            var genius = false
            if isUser {
                let smartProperty = MusicTerms.playlistProperty("smart")
                let geniusProperty = MusicTerms.playlistProperty("genius")
                smart = try smartProperty.boolean(try await session.read(smartProperty, of: specifier))
                genius = try geniusProperty.boolean(try await session.read(geniusProperty, of: specifier))
            }
            let kindName = try kindProperty.choice(columns.kinds[position])
            infos.append(
                PlaylistInfo(
                    persistentID: try MusicTerms.persistentID.text(columns.persistentIDs[position]),
                    name: try MusicTerms.name.text(columns.names[position]),
                    trackCount: try await session.count(MusicTerms.track, of: specifier),
                    duration: try durationProperty.integer(columns.durations[position]),
                    specialKind: kindName == "none" ? "" : kindName, isSmart: smart, isGenius: genius,
                    isUserPlaylist: isUser,
                    detail: detail ? try await playlistDetail(of: specifier, isUser: isUser) : nil))
        }
        return infos
    }

    func playlistColumns(of elements: Specifier, count: Int) async throws -> PlaylistColumns {
        func column(_ definition: PropertyDefinition) async throws -> [EventValue] {
            let values = try await session.column(definition, of: elements)
            guard values.count == count else {
                throw ToolError.storeFailure(
                    "Music answered '\(definition.name)' for \(values.count) playlists where \(count) were asked.")
            }
            return values
        }
        return PlaylistColumns(
            persistentIDs: try await column(MusicTerms.persistentID), names: try await column(MusicTerms.name),
            durations: try await column(MusicTerms.playlistProperty("duration")),
            kinds: try await column(MusicTerms.playlistProperty("specialKind")),
            classes: try await column(MusicTerms.className))
    }

    func playlistInfo(of playlist: Specifier, detail: Bool = false) async throws -> PlaylistInfo {
        guard let info = try await playlistInfos(
            specifiers: [playlist], columns: try await playlistColumns(of: playlist, count: 1), detail: detail).first
        else { throw ToolError.storeFailure("Music did not read the playlist.") }
        return info
    }

    public func playlists(walk: Walk) async throws -> PlaylistPage {
        try await perform {
            let every = Specifier.application.every(MusicTerms.playlist)
            let found = try session.specifiers(of: try await session.get(every))
            let total = found.count
            let columns = try await playlistColumns(of: every, count: total)
            var index = min(max(walk.skip, 0), total)
            var rows: [PlaylistInfo] = []
            var stop = WalkStop.end
            while index < total {
                if rows.count >= walk.read {
                    stop = .readLimit
                    break
                }
                if let deadline = walk.deadline, deadline.timeIntervalSinceNow <= 0 {
                    stop = .deadline
                    break
                }
                let size = min(Self.readChunk, walk.read - rows.count, total - index)
                let page = index..<(index + size)
                let chunk = try await playlistInfos(
                    specifiers: Array(found[page]), columns: columns.page(page), detail: false)
                rows += chunk
                index += size
            }
            return PlaylistPage(rows: rows, scanned: rows.count, stop: stop, candidates: stop == .end ? index : total)
        }
    }

    public func playlist(persistentID: String) async throws -> PlaylistInfo? {
        try await perform {
            guard let found = try await playlistSpecifier(persistentID) else { return nil }
            return try await playlistInfo(of: found, detail: true)
        }
    }

    public func track(persistentID: String, includeExtras: Bool) async throws -> TrackDetail? {
        try await perform {
            guard let found = try await libraryTrack(persistentID) else { return nil }
            return try await trackDetail(of: found, includeExtras: includeExtras)
        }
    }

    func trackDetail(of track: Specifier, includeExtras: Bool) async throws -> TrackDetail {
        let row = try await trackRow(of: track)
        var unreadable: [String: String] = [:]
        var texts: [String: String] = [:]
        for definition in [MusicTerms.lyrics, MusicTerms.sortName] {
            switch try await session.outcome(of: track.property(definition.code)) {
            case .value(let value): texts[definition.key] = try definition.text(value)
            case .failed(let failure): unreadable[definition.key] = "error \(failure.number)"
            }
        }
        var extras: [String: PropertyValue] = [:]
        if includeExtras {
            let classValue = try await session.read(MusicTerms.className, of: track)
            var isURLTrack = false
            if case .type(let classCode) = classValue { isURLTrack = classCode == MusicTerms.urlTrack }
            for property in PropertyTable.track {
                guard let definition = MusicTerms.trackProperty(property.key) else { continue }
                if definition.key == MusicTerms.address.key && !isURLTrack { continue }
                switch try await session.outcome(of: track.property(definition.code)) {
                case .value(let value):
                    if let converted = try Self.propertyValue(value, of: definition) { extras[definition.key] = converted }
                case .failed(let failure): unreadable[definition.key] = "error \(failure.number)"
                }
            }
        }
        return TrackDetail(
            row: row, lyrics: texts["lyrics"] ?? "", sortName: texts["sortName"] ?? "", extras: extras,
            unreadable: unreadable)
    }
}

extension Test {
    var singleTerm: Test {
        if case .anyOf(let terms) = self, terms.count == 1 { return terms[0] }
        return self
    }
}
