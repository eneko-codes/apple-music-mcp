import Foundation

extension EventMusicStore {

    static let notEditableReason = "Music maintains it itself."

    static func canOrganise(_ info: PlaylistInfo) -> Bool {
        info.isUserPlaylist && !info.isGenius && (info.specialKind.isEmpty || info.specialKind == "folder")
    }

    func checkEditable(_ info: PlaylistInfo) throws {
        guard info.isEditable else {
            throw ToolError.playlistNotEditable(name: info.name, reason: Self.notEditableReason)
        }
    }

    func checkCanOrganise(_ info: PlaylistInfo) throws {
        guard Self.canOrganise(info) else {
            throw ToolError.playlistNotEditable(name: info.name, reason: Self.notEditableReason)
        }
    }

    func libraryTrackSpecifiers(_ persistentIDs: [String]) async throws -> [String: Specifier] {
        guard !persistentIDs.isEmpty else { return [:] }
        let library = try await libraryPlaylist()
        let elements = library.whose(MusicTerms.track, Self.anyPersistentID(persistentIDs))
        let found: [Specifier]
        do {
            found = try session.specifiers(of: try await session.get(elements))
        } catch let failure as EventFailure where failure.number == EventFailure.noSuchObject {
            return [:]
        }
        guard !found.isEmpty else { return [:] }
        let identifiers = try await session.column(MusicTerms.persistentID, of: elements)
        guard identifiers.count == found.count else {
            throw ToolError.storeFailure("Music answered \(identifiers.count) ids for \(found.count) tracks.")
        }
        var byIdentifier: [String: Specifier] = [:]
        for (position, value) in identifiers.enumerated() {
            let identifier = try MusicTerms.persistentID.text(value)
            if byIdentifier[identifier] == nil { byIdentifier[identifier] = found[position] }
        }
        return byIdentifier
    }

    func entryCount(_ entries: Specifier) async throws -> Int {
        switch try await session.outcome(of: entries.property(MusicTerms.index.code)) {
        case .value(.missing): return 0
        case .value(let value): return (value.listValue ?? [value]).count
        case .failed(let failure) where failure.number == EventFailure.noSuchObject: return 0
        case .failed(let failure): throw MusicSession.readFailure(failure, property: MusicTerms.index.name)
        }
    }

    public func createPlaylist(named name: String, folder: Bool) async throws -> PlaylistInfo {
        try await perform {
            let reply = try await session.send(
                MusicTerms.Commands.make.event(
                    [
                        ("new", .type(folder ? MusicTerms.folderPlaylist : MusicTerms.userPlaylist)),
                        ("with properties", .record([RecordField(MusicTerms.name.code, .text(name))])),
                    ], subject: .application))
            guard let created = try session.specifiers(of: reply).first else {
                throw ToolError.storeFailure("Music accepted the playlist but did not say which one it made.")
            }
            return try await playlistInfo(of: created)
        }
    }

    public func addTracks(persistentIDs: [String], toPlaylist playlistPersistentID: String) async throws
        -> AddOutcome
    {
        try await perform {
            let playlist = try await requirePlaylist(playlistPersistentID)
            let info = try await playlistInfo(of: playlist)
            try checkEditable(info)
            var unique: [String] = []
            for identifier in persistentIDs where !unique.contains(identifier) { unique.append(identifier) }
            let found = try await libraryTrackSpecifiers(unique)
            var added = 0
            var missing: [String] = []
            var failed: [String] = []
            var lost = false
            for identifier in persistentIDs {
                guard let track = found[identifier] else {
                    missing.append(identifier)
                    continue
                }
                if lost {
                    failed.append(identifier)
                    continue
                }
                do {
                    try await session.send(
                        MusicTerms.Commands.duplicate.event(
                            direct: .specifier(track), [("to", .specifier(playlist))]))
                    added += 1
                } catch let failure as EventFailure {
                    failed.append(identifier)
                    lost = failure.musicIsLost
                }
            }
            return AddOutcome(playlistName: info.name, added: added, missing: missing, failed: failed)
        }
    }

    struct PropertyEdit {
        let key: String
        let argument: String
        let definition: PropertyDefinition
        let value: PropertyValue
    }

    func applyEdits(
        _ edits: [PropertyEdit], to target: Specifier
    ) async throws -> (previous: [String: PropertyValue], readBack: [String: PropertyValue]) {
        var previous: [String: PropertyValue] = [:]
        var total = 0
        for edit in edits {
            guard
                let before = try Self.propertyValue(
                    try await session.read(edit.definition, of: target), of: edit.definition)
            else { continue }
            let size = before.shown.count
            guard size <= ToolCatalog.previousValueWidth else {
                throw ToolError.previousTooLong(
                    property: edit.argument, characters: size, limit: ToolCatalog.previousValueWidth)
            }
            total += size
            previous[edit.key] = before
        }
        guard total <= ToolCatalog.previousValuesTotal else {
            throw ToolError.previousTooLong(
                property: "the properties together", characters: total, limit: ToolCatalog.previousValuesTotal)
        }
        var readBack: [String: PropertyValue] = [:]
        var changed: [PropertyEdit] = []
        do {
            for edit in edits {
                try await session.set(edit.definition, of: target, to: try Self.eventValue(edit.value, for: edit.definition))
                changed.append(edit)
                if let kept = try Self.propertyValue(try await session.read(edit.definition, of: target), of: edit.definition) {
                    readBack[edit.key] = kept
                }
            }
        } catch {
            guard !changed.isEmpty else { throw error }
            let cause: String
            switch error {
            case let failure as EventFailure: cause = session.failure(failure).message
            case let known as ToolError: cause = known.message
            default: cause = error.localizedDescription
            }
            throw ToolError.partlyChanged(
                changed: changed.map {
                    ChangedProperty(argument: $0.argument, previous: previous[$0.key]?.shown ?? "(not read)")
                }, cause: cause)
        }
        return (previous, readBack)
    }

    public func updateTrack(persistentID: String, changes: [String: PropertyValue]) async throws -> TrackUpdate {
        try await perform {
            guard let track = try await libraryTrack(persistentID) else { throw ToolError.notFound(ids: [persistentID]) }
            let edits = try changes.keys.sorted().map { key -> PropertyEdit in
                guard let definition = MusicTerms.trackProperty(key), definition.writable, let value = changes[key]
                else {
                    throw ToolError.badArgument(name: key, reason: "it is not a track property this server writes")
                }
                return PropertyEdit(
                    key: key, argument: PropertyTable.property(key, in: PropertyTable.track)?.argument ?? key,
                    definition: definition, value: value)
            }
            let applied = try await applyEdits(edits, to: track)
            return TrackUpdate(
                detail: try await trackDetail(of: track, includeExtras: false), readBack: applied.readBack,
                previous: applied.previous)
        }
    }

    public func deleteTrack(persistentID: String, fromPlaylist playlistPersistentID: String) async throws
        -> RemovalOutcome
    {
        try await perform {
            let playlist = try await requirePlaylist(playlistPersistentID)
            let info = try await playlistInfo(of: playlist)
            try checkEditable(info)
            let entries = playlist.whose(MusicTerms.track, Self.anyPersistentID([persistentID]))
            let before = try await entryCount(entries)
            guard before > 0 else { throw ToolError.trackNotInPlaylist(id: persistentID, playlist: info.name) }
            guard let first = try session.specifiers(of: try await session.get(entries)).first else {
                throw ToolError.trackNotInPlaylist(id: persistentID, playlist: info.name)
            }
            try await session.delete(first)
            var after = before
            let reached = try await settled {
                after = try await entryCount(entries)
                return after == before - 1
            }
            guard reached else {
                throw ToolError.storeFailure(
                    "Music removed \(before - after) of the \(before) entries of the track from the playlist instead of one.")
            }
            guard try await libraryTrack(persistentID) != nil else {
                throw ToolError.storeFailure(
                    "The track is no longer in the library after Music removed it from the playlist.")
            }
            return RemovalOutcome(playlistName: info.name, remaining: after)
        }
    }

    public func updatePlaylist(persistentID: String, changes: [String: PropertyValue]) async throws
        -> PlaylistUpdate
    {
        try await perform {
            let playlist = try await requirePlaylist(persistentID)
            try checkCanOrganise(try await playlistInfo(of: playlist))
            let edits = try changes.keys.sorted().map { key -> PropertyEdit in
                guard
                    let definition = (MusicTerms.playlistProperties + MusicTerms.userPlaylistProperties)
                        .first(where: { $0.key == key }),
                    definition.writable, let value = changes[key]
                else {
                    throw ToolError.badArgument(name: key, reason: "it is not a playlist property this server writes")
                }
                return PropertyEdit(
                    key: key, argument: PropertyTable.property(key, in: PropertyTable.playlist)?.argument ?? key,
                    definition: definition, value: value)
            }
            let applied = try await applyEdits(edits, to: playlist)
            return PlaylistUpdate(
                playlist: try await playlistInfo(of: playlist), readBack: applied.readBack,
                previous: applied.previous)
        }
    }

    func parentIdentifier(of playlist: Specifier) async throws -> Int? {
        let parent = MusicTerms.playlistProperty("parent")
        switch try await session.outcome(of: playlist.property(parent.code)) {
        case .value(.specifier(let found)): return identifier(of: found)
        case .value(.missing): return nil
        case .value(let other): throw parent.unexpected(other)
        case .failed(let failure) where failure.number == EventFailure.noSuchObject: return nil
        case .failed(let failure): throw MusicSession.readFailure(failure, property: parent.name)
        }
    }

    public func movePlaylist(persistentID: String, intoFolder folderPersistentID: String) async throws
        -> PlaylistInfo
    {
        try await perform {
            let playlist = try await requirePlaylist(persistentID)
            guard let folder = try await playlistSpecifier(folderPersistentID) else {
                throw ToolError.notAFolder(name: folderPersistentID)
            }
            let info = try await playlistInfo(of: playlist)
            let folderInfo = try await playlistInfo(of: folder)
            try checkCanOrganise(info)
            guard folderInfo.specialKind == "folder" else { throw ToolError.notAFolder(name: folderInfo.name) }
            try await session.send(
                MusicTerms.Commands.move.event(direct: .specifier(playlist), [("to", .specifier(folder))]))
            let moved = try await settled { try await parentIdentifier(of: playlist) == identifier(of: folder) }
            guard moved else { throw ToolError.storeFailure("Music did not move the playlist into the folder.") }
            return try await playlistInfo(of: playlist)
        }
    }

    func playlistsInside(_ folder: Specifier) async throws -> Int {
        let all = try session.specifiers(of: try await session.get(Specifier.application.every(MusicTerms.playlist)))
        var count = 0
        for candidate in all where identifier(of: candidate) != identifier(of: folder) {
            if try await parentIdentifier(of: candidate) == identifier(of: folder) { count += 1 }
        }
        return count
    }

    public func deletePlaylist(persistentID: String) async throws -> PlaylistInfo {
        try await perform {
            let playlist = try await requirePlaylist(persistentID)
            let info = try await playlistInfo(of: playlist)
            try checkCanOrganise(info)
            if info.specialKind == "folder" {
                let children = try await playlistsInside(playlist)
                if children > 0 { throw ToolError.folderNotEmpty(name: info.name, playlists: children) }
            }
            try await session.delete(playlist)
            let gone = try await settled { try await playlistSpecifier(persistentID) == nil }
            guard gone else { throw ToolError.storeFailure("Music did not delete the playlist.") }
            return info
        }
    }

    public func download(trackPersistentID: String?, playlistPersistentID: String?) async throws {
        try await perform {
            let target = try await item(
                ItemReference(trackPersistentID: trackPersistentID, playlistPersistentID: playlistPersistentID))
            try await session.send(MusicTerms.Commands.download.event(direct: .specifier(target)))
        }
    }

    public func deleteLibraryTrack(persistentID: String) async throws -> TrackRow {
        try await perform {
            guard let track = try await libraryTrack(persistentID) else { throw ToolError.notFound(ids: [persistentID]) }
            let row = try await trackRow(of: track)
            try await session.delete(track)
            let gone = try await settled { try await libraryTrack(persistentID) == nil }
            guard gone else { throw ToolError.storeFailure("Music did not remove the track from the library.") }
            return row
        }
    }

    public func reveal(_ item: ItemReference, select: Bool) async throws {
        try await perform {
            let target = try await self.item(item)
            let command = select ? MusicTerms.Commands.select : MusicTerms.Commands.reveal
            try await session.send(command.event(direct: .specifier(target)))
        }
    }

    func persistentIDs(of reply: EventValue) async throws -> [String] {
        var found: [String] = []
        for specifier in try session.specifiers(of: reply) {
            found.append(try MusicTerms.persistentID.text(try await session.read(MusicTerms.persistentID, of: specifier)))
        }
        return found
    }

    public func addFiles(paths: [String], toPlaylist playlistPersistentID: String?) async throws -> IDOutcome {
        try await perform {
            var fields: [(String, EventValue)] = []
            if let playlistPersistentID, !playlistPersistentID.isEmpty {
                let playlist = try await requirePlaylist(playlistPersistentID)
                try checkEditable(try await playlistInfo(of: playlist))
                fields.append(("to", .specifier(playlist)))
            }
            let reply = try await session.send(
                MusicTerms.Commands.add.event(direct: .list(paths.map(EventValue.file)), fields))
            return IDOutcome(done: try await persistentIDs(of: reply))
        }
    }

    public func trackNames(persistentIDs requested: [String]) async throws -> [String: String] {
        try await perform {
            var unique: [String] = []
            for identifier in requested where !unique.contains(identifier) { unique.append(identifier) }
            let found = try await libraryTrackSpecifiers(unique)
            let artist = MusicTerms.rowProperties.first { $0.key == "artist" }!
            var names: [String: String] = [:]
            for (identifier, track) in found {
                names[identifier] = Format.trackName(
                    title: try MusicTerms.name.text(try await session.read(MusicTerms.name, of: track)),
                    artist: try artist.text(try await session.read(artist, of: track)))
            }
            return names
        }
    }

    public func convertTracks(persistentIDs requested: [String]) async throws -> IDOutcome {
        try await perform {
            var unique: [String] = []
            for identifier in requested where !unique.contains(identifier) { unique.append(identifier) }
            let found = try await libraryTrackSpecifiers(unique)
            let missing = unique.filter { found[$0] == nil }
            let tracks = unique.compactMap { found[$0] }
            guard !tracks.isEmpty else { return IDOutcome(done: [], missing: missing) }
            let reply = try await session.send(
                MusicTerms.Commands.convert.event(direct: .list(tracks.map(EventValue.specifier))))
            return IDOutcome(done: try await persistentIDs(of: reply), missing: missing)
        }
    }

    public func refreshTracks(persistentIDs requested: [String]) async throws -> IDOutcome {
        try await perform {
            var unique: [String] = []
            for identifier in requested where !unique.contains(identifier) { unique.append(identifier) }
            let found = try await libraryTrackSpecifiers(unique)
            var done: [String] = []
            var failed: [String] = []
            var lost = false
            for identifier in unique {
                guard let track = found[identifier] else { continue }
                if lost {
                    failed.append(identifier)
                    continue
                }
                do {
                    try await session.send(MusicTerms.Commands.refresh.event(direct: .specifier(track)))
                    done.append(identifier)
                } catch let failure as EventFailure {
                    failed.append(identifier)
                    lost = failure.musicIsLost
                }
            }
            return IDOutcome(done: done, missing: unique.filter { found[$0] == nil }, failed: failed)
        }
    }

    public func exportPlaylist(persistentID: String, format: String?) async throws -> String {
        try await perform {
            let playlist = try await requirePlaylist(persistentID)
            var fields: [(String, EventValue)] = []
            if let format, let code = MusicTerms.exportFormats.code(for: format) {
                fields.append(("as", .enumerated(code)))
            }
            let reply = try await session.send(MusicTerms.Commands.export.event(direct: .specifier(playlist), fields))
            switch reply {
            case .text(let text): return text
            case .missing: return ""
            default:
                throw ToolError.storeFailure("Music answered the export with \(reply.typeName) where text was expected.")
            }
        }
    }
}
