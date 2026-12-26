import Foundation
import ImageIO
import Synchronization

public struct ToolReply: Sendable {
    public var text: String
    public var objects: [TouchedObject]
    public var count: Int?

    public init(_ text: String, objects: [TouchedObject], count: Int? = nil) {
        self.text = text
        self.objects = objects
        self.count = count
    }
}

final class Subject: Sendable {
    private let held = Mutex<[TouchedObject]>([])
    var objects: [TouchedObject] { held.withLock { $0 } }
    func set(_ objects: [TouchedObject]) { held.withLock { $0 = objects } }
}

public struct MusicTools: ToolHandler {
    @TaskLocal static var subject: Subject?

    private let store: any MusicStore
    private let calendar: Calendar
    private let format: Format
    private let timeout: Duration
    private let readBudget: Duration
    private let files: any FileAccess

    public static let defaultTimeout = Duration.seconds(55)

    public static let defaultReadBudget = Duration.seconds(40)

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    static let confirmations: [String: String] = [
        ToolCatalog.deleteTrackName:
            "permanently removes one entry of a track from one playlist (the track stays in the library)",
        ToolCatalog.deletePlaylistName: "permanently removes a playlist",
        ToolCatalog.deleteLibraryTrackName:
            "permanently removes a track from the library itself, and so from every playlist",
        ToolCatalog.refreshName:
            "replaces the library's tags of the tracks with those of their files, which are not kept",
        ToolCatalog.updateArtworkName:
            "replaces an artwork piece, or adds one, and a replaced image is not kept",
    ]

    static let renamers: [String: String] = [
        ToolCatalog.updateTrackName: ToolCatalog.renameTrackName,
        ToolCatalog.updatePlaylistName: ToolCatalog.renamePlaylistName,
    ]

    public init(
        store: any MusicStore, calendar: Calendar = .current,
        timeout: Duration = MusicTools.defaultTimeout,
        readBudget: Duration = MusicTools.defaultReadBudget,
        files: any FileAccess = SystemFileAccess()
    ) {
        self.files = files
        self.store = store
        self.calendar = calendar
        self.format = Format(calendar: calendar)
        self.timeout = timeout
        self.readBudget = readBudget
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let subject = Subject()
        let trail = FinderAlias.Trail()
        let outcome = await Self.$subject.withValue(subject) {
            await FinderAlias.$trail.withValue(trail) {
                await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                    await Deadline.run(within: timeout) {
                        do {
                            return Result<ToolReply, any Error>.success(try await run(parameters))
                        } catch {
                            return .failure(error)
                        }
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(text: ToolStandard.withNotices(trail.notices, reply.text), objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: parameters.name, since: started, objects: subject.objects, notices: trail.notices)
        case nil:
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds), tool: parameters.name),
                tool: parameters.name, since: started, objects: subject.objects, notices: trail.notices)
        }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant,
        objects: [TouchedObject], notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        var known = error as? ToolError ?? .storeFailure(error.localizedDescription)
        if case .eventTimedOut(let seconds) = known { known = .timedOut(seconds: seconds, tool: tool) }
        return ToolOutput(failure: Diagnostics.kind(of: known), text: ToolStandard.withNotices(notices, known.message), objects: objects)
    }

    private func concerning(_ objects: [TouchedObject]) {
        Self.subject?.set(objects)
    }

    private func object(_ row: TrackRow) -> TouchedObject {
        TouchedObject(name: Format.trackName(row), identifier: row.persistentID)
    }

    private func object(_ playlist: PlaylistInfo) -> TouchedObject {
        TouchedObject(name: playlist.name, identifier: playlist.persistentID)
    }

    private func trackObjects(_ ids: [String], names: [String: String]) -> [TouchedObject] {
        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }.map {
            TouchedObject(name: names[$0] ?? "(name not read)", identifier: $0)
        }
    }

    private func requireName(_ expected: String, is present: String, kind: String) throws {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard trimmed(expected).caseInsensitiveCompare(trimmed(present)) == .orderedSame else {
            throw ToolError.nameMismatch(kind: kind, expected: expected, present: present)
        }
    }

    private func trackName(of id: String) async throws -> TouchedObject {
        guard let name = try await store.trackNames(persistentIDs: [id])[id] else {
            throw ToolError.notFound(ids: [id])
        }
        return TouchedObject(name: name, identifier: id)
    }

    private func requirePlaylist(_ id: String) async throws -> PlaylistInfo {
        guard let playlist = try await store.playlist(persistentID: id)
        else { throw ToolError.playlistNotFound(id: id) }
        return playlist
    }

    private func owner(of reference: ItemReference) async throws -> TouchedObject {
        if let id = reference.trackPersistentID { return try await trackName(of: id) }
        return object(try await requirePlaylist(reference.playlistPersistentID ?? ""))
    }

    private func nameLine(_ object: TouchedObject) -> String {
        "\"\(Format.oneLine(object.name))\" (id=\(object.identifier ?? ""))"
    }

    private func paged<Row>(
        _ rows: [Row], page: (limit: Int, offset: Int), things: String, notices: [String],
        render: ([Row]) -> String, object: (Row) -> TouchedObject
    ) -> ToolReply {
        var shown: [Row] = []
        let text = ToolStandard.page(
            of: rows, limit: page.limit, offset: page.offset, things: things, notices: notices
        ) { part in
            shown = part
            return render(part)
        }
        return ToolReply(text, objects: shown.map(object))
    }

    private func run(_ parameters: ToolCall) async throws -> ToolReply {
        guard let tool = ToolCatalog.all().first(where: { $0.name == parameters.name }) else {
            throw ToolError.unknownTool(parameters.name)
        }
        let arguments = Arguments(parameters.arguments, calendar: calendar)
        if let renamer = Self.renamers[tool.name], arguments.has("name") {
            throw ToolError.renameElsewhere(tool: tool.name, use: renamer)
        }
        try arguments.check(against: ToolCatalog.argumentNames(of: tool), tool: tool.name)
        if let what = Self.confirmations[tool.name] {
            try arguments.requireConfirmation(tool: tool.name, what: what)
        }
        let readDeadline = Date().addingTimeInterval(MusicTools.seconds(readBudget))

        if parameters.name == ToolCatalog.statusName {
            return ToolReply(
                format.status(
                    store.availability(), binaryPath: Self.binaryPath, timeout: timeout,
                    readableFolders: files.readableFolders),
                objects: [])
        }

        let state = store.availability()
        guard !state.blocksCalls else { throw ToolError.notAvailable(state) }

        switch parameters.name {
        case ToolCatalog.playerGetName: return try await playerGet(arguments)
        case ToolCatalog.searchName: return try await search(arguments, readDeadline: readDeadline)
        case ToolCatalog.tracksName: return try await tracksList(arguments, readDeadline: readDeadline)
        case ToolCatalog.playlistsName: return try await playlistsList(arguments, readDeadline: readDeadline)
        case ToolCatalog.playlistGetName: return try await playlistGet(arguments, readDeadline: readDeadline)
        case ToolCatalog.trackGetName: return try await trackGet(arguments)
        case ToolCatalog.sourcesName: return try await sourcesList(arguments)
        case ToolCatalog.exportName: return try await exportPlaylist(arguments)
        case ToolCatalog.artworkListName: return try await artworkList(arguments)
        case ToolCatalog.movePlaylistName: return try await movePlaylist(arguments)
        case ToolCatalog.addFilesName: return try await addFiles(arguments)
        case ToolCatalog.convertName: return try await trackBatch(arguments, tool: ToolCatalog.convertName)
        case ToolCatalog.refreshName: return try await trackBatch(arguments, tool: ToolCatalog.refreshName)
        case ToolCatalog.saveExportName: return try await saveExport(arguments)
        case ToolCatalog.saveArtworkName: return try await saveArtwork(arguments)
        case ToolCatalog.updateArtworkName: return try await updateArtwork(arguments)
        case ToolCatalog.revealName: return try await reveal(arguments, select: false)
        case ToolCatalog.selectName: return try await reveal(arguments, select: true)
        case ToolCatalog.deleteLibraryTrackName: return try await deleteLibraryTrack(arguments)
        case ToolCatalog.airPlayListName: return try await airPlayList(arguments)
        case ToolCatalog.eqListName: return try await eqList(arguments)
        case ToolCatalog.updatePlayerName: return try await updatePlayer(arguments)
        case ToolCatalog.playName: return try await play(arguments)
        case ToolCatalog.controlName: return try await control(arguments)
        case ToolCatalog.updateTrackName: return try await updateTrack(arguments)
        case ToolCatalog.createPlaylistName: return try await createPlaylist(arguments)
        case ToolCatalog.updatePlaylistName: return try await updatePlaylist(arguments)
        case ToolCatalog.renameTrackName: return try await renameTrack(arguments)
        case ToolCatalog.renamePlaylistName: return try await renamePlaylist(arguments)
        case ToolCatalog.addToPlaylistName: return try await addToPlaylist(arguments)
        case ToolCatalog.updateAirPlayName: return try await updateAirPlay(arguments)
        case ToolCatalog.updateEQName: return try await updateEQ(arguments)
        case ToolCatalog.downloadName: return try await download(arguments)
        case ToolCatalog.deleteTrackName: return try await deleteTrack(arguments)
        case ToolCatalog.deletePlaylistName: return try await deletePlaylist(arguments)
        default: throw ToolError.unknownTool(parameters.name)
        }
    }

    private func playerReply(_ status: PlayerStatus, text: String) -> ToolReply {
        ToolReply(text, objects: status.track.map { [object($0)] } ?? [])
    }

    private func playerGet(_ arguments: Arguments) async throws -> ToolReply {
        let width = try arguments.int(
            "text_width", default: ToolCatalog.longTextClipWidth, in: ToolCatalog.textWidthRange)
        let status = try await store.playerStatus()
        return playerReply(
            status,
            text: ToolStandard.fitting(width) { shown in
                format.player(status, notices: arguments.notices, textWidth: shown)
            })
    }

    private func search(_ arguments: Arguments, readDeadline: Date) async throws -> ToolReply {
        let query = try arguments.requiredString("query")
        let playlistID = try arguments.optionalString("playlist_id")
        let area = try arguments.choice("only", from: PropertyTable.searchAreas)
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultTrackLimit, limits: ToolCatalog.trackLimitRange)

        let read = try await store.search(
            query: query, area: area, playlistPersistentID: playlistID,
            walk: Walk(skip: page.offset, read: page.limit, deadline: readDeadline))
        var scope = Self.quoted(query)
        if playlistID != nil { scope += " · in one playlist" }
        if let area { scope += " · \(area) only" }
        var shown = 0
        let text = ToolStandard.fitting(page.limit) { size in
            shown = min(size, read.rows.count)
            return format.trackListing(
                Array(read.rows.prefix(size)), offset: page.offset, read: read, scope: scope,
                order: playlistID == nil ? "Music's search order" : "Music's search order in the playlist",
                notices: arguments.notices,
                whenEmpty:
                    "This searches tracks only, so it does not show that no playlist has that name; "
                    + "\(ToolCatalog.playlistsName) lists the playlists with their names.")
        }
        return ToolReply(text, objects: read.rows.prefix(shown).map(object))
    }

    private func tracksList(_ arguments: Arguments, readDeadline: Date) async throws -> ToolReply {
        var filter = TrackFilter()
        filter.genre = try arguments.optionalString("genre")
        filter.yearFrom = try arguments.optionalInt("year_from", in: ToolCatalog.yearRange)
        filter.yearTo = try arguments.optionalInt("year_to", in: ToolCatalog.yearRange)
        filter.addedFrom = try arguments.optionalDate("from_date")?.date
        filter.addedTo = try arguments.optionalDate("to_date").map { parsed in
            Self.endOfPrecision(parsed.date, unit: parsed.unit, calendar: calendar)
        }
        filter.playedCountFrom = try arguments.optionalInt(
            "played_count_from", in: ToolCatalog.playedCountRange)
        filter.playedCountTo = try arguments.optionalInt(
            "played_count_to", in: ToolCatalog.playedCountRange)
        filter.ratingFrom = try arguments.optionalInt("rating_from", in: ToolCatalog.ratingRange)
        filter.favorited = try arguments.optionalBool("favorited")
        filter.playlistPersistentID = try arguments.optionalString("playlist_id")

        try Self.checkYears(filter)
        if let from = filter.playedCountFrom, let to = filter.playedCountTo, from > to {
            throw ToolError.badArgument(
                name: "played_count_to", reason: "it is below 'played_count_from' (\(from))")
        }
        if filter.playlistPersistentID != nil {
            for name in ["from_date", "to_date"] where arguments.has(name) {
                throw ToolError.badArgument(
                    name: name,
                    reason: "it bounds the date a track was added to the library, and inside "
                        + "'playlist_id' Music reports the date it was added to that playlist; "
                        + "leave out one or the other")
            }
        }
        if let from = filter.addedFrom, let to = filter.addedTo, from > to {
            throw ToolError.badArgument(
                name: "to_date", reason: "it is before 'from_date'")
        }

        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultTrackLimit, limits: ToolCatalog.trackLimitRange)

        let read = try await store.tracks(
            matching: filter,
            walk: Walk(skip: page.offset, read: page.limit, deadline: readDeadline))
        let scope = describe(filter)
        var shown = 0
        let text = ToolStandard.fitting(page.limit) { size in
            shown = min(size, read.rows.count)
            return format.trackListing(
                Array(read.rows.prefix(size)), offset: page.offset, read: read, scope: scope,
                order: Self.order(filter), notices: arguments.notices,
                whenEmpty:
                    "Music compares a genre as a whole name and the dates in this Mac's time zone, so an empty result does not show that no track has a similar value.")
        }
        return ToolReply(text, objects: read.rows.prefix(shown).map(object))
    }

    private func playlistsList(_ arguments: Arguments, readDeadline: Date) async throws -> ToolReply {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultPlaylistLimit, limits: ToolCatalog.playlistLimitRange)
        let read = try await store.playlists(
            walk: Walk(skip: page.offset, read: page.limit, deadline: readDeadline))
        var shown = 0
        let text = ToolStandard.fitting(page.limit) { size in
            shown = min(size, read.rows.count)
            return format.playlistListing(
                Array(read.rows.prefix(size)), offset: page.offset, read: read,
                notices: arguments.notices)
        }
        return ToolReply(text, objects: read.rows.prefix(shown).map(object))
    }

    private func playlistGet(_ arguments: Arguments, readDeadline: Date) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultTrackLimit, limits: ToolCatalog.trackLimitRange)
        let width = try arguments.int(
            "text_width", default: ToolCatalog.longTextClipWidth, in: ToolCatalog.textWidthRange)
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])

        var filter = TrackFilter()
        filter.playlistPersistentID = id
        let read = try await store.tracks(
            matching: filter,
            walk: Walk(skip: page.offset, read: page.limit, deadline: readDeadline))
        let text = ToolStandard.fitting(width) { shownWidth in
            ToolStandard.fitting(page.limit) { size in
                format.playlistDetail(
                    playlist, tracks: Array(read.rows.prefix(size)), offset: page.offset, read: read,
                    notices: arguments.notices, textWidth: shownWidth)
            }
        }
        return ToolReply(text, objects: [object(playlist)])
    }

    private func trackGet(_ arguments: Arguments) async throws -> ToolReply {
        let ids = try arguments.stringArray("ids")
        guard !ids.isEmpty else { throw ToolError.missingArgument("ids") }
        let most = ToolCatalog.trackIDsRange.upperBound
        guard ids.count <= most else {
            throw ToolError.tooManyIDs(argument: "ids", given: ids.count, most: most)
        }
        for name in ["character_offset", "max_characters"] where ids.count > 1 && arguments.has(name) {
            throw ToolError.badArgument(
                name: name,
                reason: "it windows the record of one track, and \(ids.count) ids were given; "
                    + "pass a single id")
        }
        let window = try arguments.window()

        var details: [TrackDetail] = []
        var missing: [String] = []
        for id in ids {
            if let detail = try await store.track(persistentID: id, includeExtras: ids.count == 1) {
                details.append(detail)
            } else {
                missing.append(id)
            }
        }
        guard !details.isEmpty else { throw ToolError.notFound(ids: ids) }
        let objects = details.map { object($0.row) }

        if ids.count == 1, let detail = details.first {
            let record = format.trackRecord(detail)
            let text = ToolStandard.fitting(window.maxCharacters) { size in
                let part = ToolStandard.window(
                    of: record, characterOffset: window.characterOffset, maxCharacters: size)
                return ToolStandard.withNotices(
                    arguments.notices + [part.notice].compactMap { $0 }, part.text)
            }
            return ToolReply(text, objects: objects)
        }
        let text = ToolStandard.fitting(details.count) { count in
            ToolStandard.fitting(ToolCatalog.lyricsClipWidth) { width in
                format.trackRecords(
                    Array(details.prefix(count)), heldIDs: details.dropFirst(count).map(\.row.persistentID), missing: missing,
                    lyricsWidth: width, notices: arguments.notices)
            }
        }
        return ToolReply(text, objects: objects)
    }

    private func airPlayList(_ arguments: Arguments) async throws -> ToolReply {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultDeviceLimit, limits: ToolCatalog.deviceLimitRange)
        let devices = try await store.airPlayDevices()
        return paged(
            devices, page: page, things: "devices", notices: arguments.notices,
            render: { format.airPlayDevices($0, total: devices.count) },
            object: { TouchedObject(name: $0.name) })
    }

    private func eqList(_ arguments: Arguments) async throws -> ToolReply {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultPresetLimit, limits: ToolCatalog.presetLimitRange)
        let presets = try await store.eqPresets()
        return paged(
            presets, page: page, things: "presets", notices: arguments.notices,
            render: { format.eqPresets($0, total: presets.count) },
            object: { TouchedObject(name: $0.name) })
    }

    private func sourcesList(_ arguments: Arguments) async throws -> ToolReply {
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultSourceLimit, limits: ToolCatalog.sourceLimitRange)
        let sources = try await store.sources()
        return paged(
            sources, page: page, things: "sources", notices: arguments.notices,
            render: { format.sources($0, total: sources.count) },
            object: { TouchedObject(name: $0.name, identifier: $0.persistentID) })
    }

    private func updatePlayer(_ arguments: Arguments) async throws -> ToolReply {
        var changes = PlayerChanges()
        changes.playerPosition = try arguments.optionalDouble(
            "player_position", in: ToolCatalog.positionRange)
        changes.soundVolume = try arguments.optionalInt("sound_volume", in: ToolCatalog.volumeRange)
        changes.mute = try arguments.optionalBool("mute")
        changes.shuffleEnabled = try arguments.optionalBool("shuffle_enabled")
        changes.eqEnabled = try arguments.optionalBool("eq_enabled")
        changes.shuffleMode = try arguments.choice("shuffle_mode", from: PropertyTable.shuffleModes)
        changes.songRepeat = try arguments.choice("song_repeat", from: PropertyTable.songRepeats)
        guard !changes.isEmpty else {
            throw ToolError.nothingToChange(
                tool: ToolCatalog.updatePlayerName,
                arguments: [
                    "player_position", "sound_volume", "mute", "shuffle_enabled", "shuffle_mode",
                    "song_repeat", "eq_enabled",
                ])
        }
        let status = try await store.updatePlayer(changes)
        var unkept: [String] = []
        if let volume = changes.soundVolume, status.volume != volume { unkept.append("sound_volume") }
        if let mute = changes.mute, status.mute != mute { unkept.append("mute") }
        if let shuffle = changes.shuffleEnabled, status.shuffleEnabled != shuffle {
            unkept.append("shuffle_enabled")
        }
        if let equalizer = changes.eqEnabled, status.eqEnabled != equalizer {
            unkept.append("eq_enabled")
        }
        if let mode = changes.shuffleMode, status.shuffleMode != mode { unkept.append("shuffle_mode") }
        if let repeating = changes.songRepeat, status.songRepeat != repeating {
            unkept.append("song_repeat")
        }
        return playerReply(
            status,
            text: format.player(
                status, heading: "Player settings changed.", notices: arguments.notices,
                unkept: unkept, tool: ToolCatalog.updatePlayerName))
    }

    private func play(_ arguments: Arguments) async throws -> ToolReply {
        let trackID = try arguments.optionalString("track_id")
        let playlistID = try arguments.optionalString("playlist_id")
        if trackID != nil, playlistID != nil {
            throw ToolError.exactlyOne(of: ["track_id", "playlist_id"])
        }
        let once = try arguments.bool("once", default: false)
        let status = try await store.play(
            trackPersistentID: trackID, playlistPersistentID: playlistID, once: once)
        return playerReply(
            status,
            text: format.player(
                status, heading: "Playback requested.", notices: arguments.notices, unkept: [],
                tool: ToolCatalog.playName))
    }

    private func control(_ arguments: Arguments) async throws -> ToolReply {
        let command = try arguments.command()
        let status = try await store.control(command)
        return playerReply(
            status,
            text: format.player(
                status, heading: "Sent \(command.rawValue).", notices: arguments.notices, unkept: [],
                tool: ToolCatalog.controlName))
    }

    private func changes(
        _ arguments: Arguments, table: [WritableProperty]
    ) throws -> [String: PropertyValue] {
        var changes: [String: PropertyValue] = [:]
        for property in table {
            switch property.kind {
            case .text:
                if let text = try arguments.optionalText(property.argument) {
                    changes[property.key] = .text(text)
                }
            case .integer(let range):
                if let number = try arguments.optionalInt(property.argument, in: range) {
                    changes[property.key] = .integer(number)
                }
            case .real(let range):
                if let number = try arguments.optionalDouble(property.argument, in: range) {
                    changes[property.key] = .real(number)
                }
            case .boolean:
                if let flag = try arguments.optionalBool(property.argument) {
                    changes[property.key] = .boolean(flag)
                }
            case .date:
                if let parsed = try arguments.optionalDate(property.argument) {
                    changes[property.key] = .date(parsed.date)
                }
            case .choice(let names):
                if let name = try arguments.choice(property.argument, from: names) {
                    changes[property.key] = .choice(name)
                }
            }
        }
        return changes
    }

    private func updateTrack(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let asked = try changes(arguments, table: PropertyTable.track)
        guard !asked.isEmpty else {
            throw ToolError.nothingToChange(
                tool: ToolCatalog.updateTrackName,
                arguments: PropertyTable.track.map(\.argument).filter { $0 != "name" })
        }
        concerning([try await trackName(of: id)])
        return try await applyTrackChanges(id: id, asked: asked, arguments: arguments, tool: ToolCatalog.updateTrackName)
    }

    private func renameTrack(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let expected = try arguments.requiredString("expected_name")
        let title = try arguments.requiredString("name")
        guard title.count <= ToolCatalog.longestText else {
            throw ToolError.badArgument(
                name: "name",
                reason: "at most \(ToolCatalog.longestText) characters were expected, and it has \(title.count)")
        }
        let track = try await trackName(of: id)
        concerning([track])
        try requireName(expected, is: track.name, kind: "track")
        return try await applyTrackChanges(
            id: id, asked: ["name": .text(title)], arguments: arguments, tool: ToolCatalog.renameTrackName)
    }

    private func applyTrackChanges(
        id: String, asked: [String: PropertyValue], arguments: Arguments, tool: String
    ) async throws -> ToolReply {
        let update = try await store.updateTrack(persistentID: id, changes: asked)
        let unkept = PropertyTable.unkept(
            asked: asked, found: update.readBack, table: PropertyTable.track)
        let record = format.trackRecord(update.detail)
        let changed = format.changeLines(
            table: PropertyTable.track, asked: asked, previous: update.previous)
        let text = ToolStandard.fitting(ToolCatalog.defaultMaxCharacters) { size in
            let part = ToolStandard.window(of: record, characterOffset: 0, maxCharacters: size)
            let rest = part.notice == nil ? [] : [Format.restNotice(of: record, shown: part.text.count, id: id)]
            return ToolStandard.withNotices(
                arguments.notices + rest + changed.notices
                    + Format.unkeptNotice(unkept, tool: tool),
                part.text + "\n\n" + changed.text)
        }
        return ToolReply(text, objects: [object(update.detail.row)])
    }

    private func createPlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let name = try arguments.requiredString("name")
        guard name.count <= ToolCatalog.longestPlaylistName else {
            throw ToolError.badArgument(
                name: "name",
                reason: "at most \(ToolCatalog.longestPlaylistName) characters were expected, "
                    + "and it has \(name.count)")
        }
        let folder = try arguments.bool("folder", default: false)
        concerning([TouchedObject(name: name)])
        let created = try await store.createPlaylist(named: name, folder: folder)
        return ToolReply(format.createdPlaylist(created, folder: folder), objects: [object(created)])
    }

    private func updatePlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let asked = try changes(arguments, table: PropertyTable.playlist)
        guard !asked.isEmpty else {
            throw ToolError.nothingToChange(
                tool: ToolCatalog.updatePlaylistName,
                arguments: PropertyTable.playlist.map(\.argument).filter { $0 != "name" })
        }
        concerning([object(try await requirePlaylist(id))])
        return try await applyPlaylistChanges(
            id: id, asked: asked, arguments: arguments, tool: ToolCatalog.updatePlaylistName)
    }

    private func renamePlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let expected = try arguments.requiredString("expected_name")
        let name = try arguments.requiredString("name")
        guard name.count <= ToolCatalog.longestPlaylistName else {
            throw ToolError.badArgument(
                name: "name",
                reason: "between 1 and \(ToolCatalog.longestPlaylistName) characters were "
                    + "expected, and it has \(name.count)")
        }
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])
        try requireName(expected, is: playlist.name, kind: "playlist")
        return try await applyPlaylistChanges(
            id: id, asked: ["name": .text(name)], arguments: arguments, tool: ToolCatalog.renamePlaylistName)
    }

    private func applyPlaylistChanges(
        id: String, asked: [String: PropertyValue], arguments: Arguments, tool: String
    ) async throws -> ToolReply {
        let update = try await store.updatePlaylist(persistentID: id, changes: asked)
        let unkept = PropertyTable.unkept(
            asked: asked, found: update.readBack, table: PropertyTable.playlist)
        let changed = format.changeLines(
            table: PropertyTable.playlist, asked: asked, previous: update.previous)
        let text = format.updatedPlaylist(
            update.playlist, readBack: update.readBack,
            notices: arguments.notices + changed.notices
                + Format.unkeptNotice(unkept, tool: tool))
        return ToolReply(text + "\n\n" + changed.text, objects: [object(update.playlist)])
    }

    private func movePlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let folderID = try arguments.requiredString("folder_id")
        let expected = try arguments.requiredString("expected_name")
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])
        try requireName(expected, is: playlist.name, kind: "playlist")
        let folder = try await requirePlaylist(folderID)
        concerning([object(playlist), object(folder)])
        let previousFolder = playlist.detail.flatMap { $0.parentName.isEmpty ? nil : $0.parentName }
        let moved = try await store.movePlaylist(persistentID: id, intoFolder: folderID)
        return ToolReply(
            format.movedPlaylist(moved, folder: folder, previousFolder: previousFolder),
            objects: [object(moved), object(folder)])
    }

    private func addToPlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let playlistID = try arguments.requiredString("playlist_id")
        let trackIDs = try arguments.stringArray("track_ids")
        guard !trackIDs.isEmpty else { throw ToolError.noTracksGiven }
        let most = ToolCatalog.addedTracksRange.upperBound
        guard trackIDs.count <= most else {
            throw ToolError.tooManyIDs(argument: "track_ids", given: trackIDs.count, most: most)
        }

        let playlist = try await requirePlaylist(playlistID)
        concerning([object(playlist)])
        guard playlist.isEditable else {
            throw ToolError.playlistNotEditable(
                name: playlist.name, reason: Self.notEditableReason(playlist))
        }

        let outcome = try await store.addTracks(persistentIDs: trackIDs, toPlaylist: playlistID)
        let names = try await store.trackNames(persistentIDs: trackIDs)
        let skipped = Set(outcome.missing + outcome.failed)
        let went = trackObjects(trackIDs.filter { !skipped.contains($0) }, names: names)
        return ToolReply(
            format.added(outcome, playlistID: playlistID, requested: trackIDs, names: names),
            objects: [object(playlist)] + went)
    }

    private func updateAirPlay(_ arguments: Arguments) async throws -> ToolReply {
        let name = try arguments.requiredString("name")
        let selected = try arguments.optionalBool("selected")
        let volume = try arguments.optionalInt("sound_volume", in: ToolCatalog.volumeRange)
        guard selected != nil || volume != nil else {
            throw ToolError.nothingToChange(
                tool: ToolCatalog.updateAirPlayName, arguments: ["selected", "sound_volume"])
        }
        concerning([TouchedObject(name: name)])
        let device = try await store.updateAirPlayDevice(
            named: name, selected: selected, soundVolume: volume)
        var unkept: [String] = []
        if let selected, device.selected != selected { unkept.append("selected") }
        if let volume, device.soundVolume != volume { unkept.append("sound_volume") }
        return ToolReply(
            ToolStandard.withNotices(
                arguments.notices + Format.unkeptNotice(unkept, tool: ToolCatalog.updateAirPlayName),
                format.airPlayDevices([device], total: 1)),
            objects: [TouchedObject(name: device.name)])
    }

    private func updateEQ(_ arguments: Arguments) async throws -> ToolReply {
        let name = try arguments.requiredString("name")
        var changes = EQPresetChanges()
        changes.preamp = try arguments.optionalDouble("preamp", in: ToolCatalog.equalizerLevelRange)
        for band in ToolCatalog.equalizerBandRange {
            if let level = try arguments.optionalDouble(
                "band_\(band)", in: ToolCatalog.equalizerLevelRange)
            {
                changes.bands[band] = level
            }
        }
        guard !changes.isEmpty else {
            throw ToolError.nothingToChange(
                tool: ToolCatalog.updateEQName,
                arguments: ["preamp"] + ToolCatalog.equalizerBandRange.map { "band_\($0)" })
        }
        concerning([TouchedObject(name: name)])
        let before = try await store.eqPresets().filter { $0.name == name }
        let preset = try await store.updateEQPreset(named: name, changes: changes)
        concerning([TouchedObject(name: preset.name)])
        var unkept: [String] = []
        if let preamp = changes.preamp, abs(preset.preamp - preamp) > 0.05 { unkept.append("preamp") }
        for (band, level) in changes.bands.sorted(by: { $0.key < $1.key })
        where preset.bands.count < band || abs(preset.bands[band - 1] - level) > 0.05 {
            unkept.append("band_\(band)")
        }
        var was: [String] = []
        if let old = before.first, before.count == 1 {
            if changes.preamp != nil {
                was.append("  preamp: \(Format.level(old.preamp))")
            }
            for band in changes.bands.keys.sorted() where old.bands.count >= band {
                was.append("  band_\(band): \(Format.level(old.bands[band - 1]))")
            }
        }
        let receipt = was.isEmpty ? "" : "\n\nPrevious levels in dB, before this change:\n" + was.joined(separator: "\n")
        return ToolReply(
            ToolStandard.withNotices(
                arguments.notices + Format.unkeptNotice(unkept, tool: ToolCatalog.updateEQName),
                format.eqPresets([preset], total: 1) + receipt),
            objects: [TouchedObject(name: preset.name)])
    }

    private func download(_ arguments: Arguments) async throws -> ToolReply {
        let reference = try item(arguments)
        let target = try await owner(of: reference)
        concerning([target])
        try await store.download(
            trackPersistentID: reference.trackPersistentID,
            playlistPersistentID: reference.playlistPersistentID)
        return ToolReply(
            "Music accepted the download request for \(nameLine(target)). The download goes on in Music.",
            objects: [target])
    }

    private func deleteTrack(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let playlistID = try arguments.requiredString("playlist_id")
        let expected = try arguments.stringArray("expected_names")
        guard expected.count == 2 else {
            throw ToolError.badArgument(
                name: "expected_names",
                reason: "exactly two names were expected, the track's then the playlist's, and \(expected.count) were given")
        }
        let track = try await trackName(of: id)
        let playlist = try await requirePlaylist(playlistID)
        concerning([track, object(playlist)])
        try requireName(expected[0], is: track.name, kind: "track")
        try requireName(expected[1], is: playlist.name, kind: "playlist")
        let outcome = try await store.deleteTrack(persistentID: id, fromPlaylist: playlistID)
        return ToolReply(
            format.removedTrack(outcome, track: nameLine(track), playlistID: playlistID),
            objects: [track, object(playlist)])
    }

    private func deletePlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let expected = try arguments.requiredString("expected_name")
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])
        try requireName(expected, is: playlist.name, kind: "playlist")
        let deleted = try await store.deletePlaylist(persistentID: id)
        return ToolReply(format.deletedPlaylist(deleted), objects: [object(deleted)])
    }

    private func deleteLibraryTrack(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let expected = try arguments.requiredString("expected_name")
        let track = try await trackName(of: id)
        concerning([track])
        try requireName(expected, is: track.name, kind: "track")
        let row = try await store.deleteLibraryTrack(persistentID: id)
        return ToolReply(
            "Removed \(nameLine(object(row))) from the library. It is gone from every playlist.",
            objects: [object(row)])
    }

    private func item(_ arguments: Arguments) throws -> ItemReference {
        let trackID = try arguments.optionalString("track_id")
        let playlistID = try arguments.optionalString("playlist_id")
        guard (trackID == nil) != (playlistID == nil) else {
            throw ToolError.exactlyOne(of: ["track_id", "playlist_id"])
        }
        return ItemReference(trackPersistentID: trackID, playlistPersistentID: playlistID)
    }

    private func exportPlaylist(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let kind = try arguments.choice("format", from: PropertyTable.exportFormats)
        let window = try arguments.window()
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])
        let text = try await store.exportPlaylist(persistentID: id, format: kind)
        let heading = "Export of the playlist \(nameLine(object(playlist)))"
            + (kind.map { ", format \($0)" } ?? "") + "."
        let reply = ToolStandard.fitting(window.maxCharacters) { size in
            let part = ToolStandard.window(
                of: text, characterOffset: window.characterOffset, maxCharacters: size)
            return ToolStandard.withNotices(
                arguments.notices + [part.notice].compactMap { $0 },
                heading + "\n\n"
                    + (part.text.isEmpty && text.isEmpty ? "Music exported no text for this playlist." : part.text))
        }
        return ToolReply(reply, objects: [object(playlist)])
    }

    private func saveExport(_ arguments: Arguments) async throws -> ToolReply {
        let id = try arguments.requiredString("id")
        let kind = try arguments.choice("format", from: PropertyTable.exportFormats)
        let playlist = try await requirePlaylist(id)
        concerning([object(playlist)])
        let text = try await store.exportPlaylist(persistentID: id, format: kind)
        let name = "\(playlist.name) export.\(Self.exportExtension(kind))"
        let path = try files.saveToDownloads(Data(text.utf8), name: name)
        return ToolReply(
            "Saved the export of \(nameLine(object(playlist))) (\(text.count) characters) to \(path).",
            objects: [object(playlist), TouchedObject(name: path)])
    }

    private func artworkList(_ arguments: Arguments) async throws -> ToolReply {
        let reference = try item(arguments)
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultArtworkLimit, limits: ToolCatalog.artworkLimitRange)
        let target = try await owner(of: reference)
        concerning([target])
        let read = try await store.artworks(of: reference, skip: page.offset, limit: page.limit)
        let text = ToolStandard.fitting(page.limit) { size in
            let shown = Array(read.rows.prefix(size))
            let position = Notice.page(
                offset: page.offset, count: shown.count, total: read.total, things: "artworks")
            return ToolStandard.withNotices(
                arguments.notices + [position].compactMap { $0 },
                format.artworks(shown, total: read.total, owner: nameLine(target)))
        }
        return ToolReply(text, objects: [target])
    }

    private func checkedArtworkIndex(_ index: Int, of reference: ItemReference) async throws -> Int {
        let count = try await store.artworks(of: reference, skip: 0, limit: 1).total
        guard index <= count else { throw ToolError.noSuchArtwork(index: index, count: count) }
        return index
    }

    private func saveArtwork(_ arguments: Arguments) async throws -> ToolReply {
        let reference = try item(arguments)
        let wanted = try arguments.identifier("index", default: 1, in: ToolCatalog.artworkIndexRange) ?? 1
        let target = try await owner(of: reference)
        concerning([target])
        let index = try await checkedArtworkIndex(wanted, of: reference)
        let data = try await store.artworkData(of: reference, index: index)
        guard !data.isEmpty else {
            throw ToolError.storeFailure("Music returned no image data for that artwork.")
        }
        let path = try files.saveToDownloads(
            data, name: "\(target.name) artwork \(index).\(Self.imageExtension(data))")
        return ToolReply(
            "Saved artwork \(index) of \(nameLine(target)) (\(data.count) bytes) to \(path).",
            objects: [target, TouchedObject(name: path)])
    }

    private func updateArtwork(_ arguments: Arguments) async throws -> ToolReply {
        let reference = try item(arguments)
        let path = try files.readableFile(try arguments.requiredString("path"), argument: "path")
        let index = try arguments.identifier("index", in: ToolCatalog.artworkIndexRange)
        let target = try await owner(of: reference)
        concerning([target])
        if let index {
            let count = try await store.artworks(of: reference, skip: 0, limit: 1).total
            guard index <= count else { throw ToolError.noSuchArtwork(index: index, count: count) }
        }
        let data = try files.contents(ofReadable: path, atMost: ToolCatalog.longestImageBytes)
        guard data.count <= ToolCatalog.longestImageBytes else {
            throw ToolError.badArgument(
                name: "path",
                reason: "at most \(ToolCatalog.longestImageBytes) bytes were expected, and the file has grown past that")
        }
        let written = try await store.setArtwork(of: reference, index: index, imageData: data)
        let asked = Self.pixelSize(of: data)
        let kept =
            written.pixelsWide > 0 && written.pixelsHigh > 0
            && (asked == nil
                || (asked?.wide == written.pixelsWide && asked?.high == written.pixelsHigh)
                || (asked?.wide == written.pixelsHigh && asked?.high == written.pixelsWide))
        return ToolReply(
            ToolStandard.withNotices(
                arguments.notices + (kept ? [] : Format.unkeptNotice(["artwork"], tool: ToolCatalog.updateArtworkName)),
                (index.map { "Replaced artwork \($0)" } ?? "Added one artwork") + " of \(nameLine(target))."
                    + " The item now holds \(Format.plural(written.count, "artwork")).")
            , objects: [target])
    }

    private func addFiles(_ arguments: Arguments) async throws -> ToolReply {
        let raw = try arguments.stringArray("paths")
        guard !raw.isEmpty else { throw ToolError.missingArgument("paths") }
        let most = ToolCatalog.addedFilesRange.upperBound
        guard raw.count <= most else {
            throw ToolError.tooManyIDs(argument: "paths", given: raw.count, most: most)
        }
        let playlistID = try arguments.optionalString("playlist_id")
        let resolved = try raw.map { try files.readableFile($0, argument: "paths") }
        var playlist: PlaylistInfo?
        if let playlistID {
            playlist = try await requirePlaylist(playlistID)
            concerning(playlist.map { [object($0)] } ?? [])
        }
        let outcome = try await store.addFiles(paths: resolved, toPlaylist: playlistID)
        let names = try await store.trackNames(persistentIDs: outcome.done)
        return ToolReply(
            format.addedFiles(outcome, asked: raw.count, names: names, playlist: playlist),
            objects: trackObjects(outcome.done, names: names) + (playlist.map { [object($0)] } ?? []))
    }

    private func trackBatch(_ arguments: Arguments, tool: String) async throws -> ToolReply {
        let ids = try arguments.stringArray("ids")
        guard !ids.isEmpty else { throw ToolError.missingArgument("ids") }
        let most = ToolCatalog.trackIDsRange.upperBound
        guard ids.count <= most else {
            throw ToolError.tooManyIDs(argument: "ids", given: ids.count, most: most)
        }
        let converting = tool == ToolCatalog.convertName
        concerning(trackObjects(ids, names: try await store.trackNames(persistentIDs: ids)))
        let outcome =
            converting
            ? try await store.convertTracks(persistentIDs: ids)
            : try await store.refreshTracks(persistentIDs: ids)
        let names = try await store.trackNames(persistentIDs: outcome.done + outcome.failed)
        return ToolReply(
            format.batch(outcome, verb: converting ? "Converted" : "Refreshed", converting: converting, names: names),
            objects: trackObjects(outcome.done, names: names))
    }

    private func reveal(_ arguments: Arguments, select: Bool) async throws -> ToolReply {
        let reference = try item(arguments)
        let target = try await owner(of: reference)
        concerning([target])
        try await store.reveal(reference, select: select)
        return ToolReply(
            (select ? "Asked Music to select " : "Asked Music to reveal ") + nameLine(target) + ".",
            objects: [target])
    }

    static func exportExtension(_ format: String?) -> String {
        switch format {
        case "XML": return "xml"
        case "M3U": return "m3u"
        case "M3U8": return "m3u8"
        default: return "txt"
        }
    }


    static func pixelSize(of data: Data) -> (wide: Int, high: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let wide = properties[kCGImagePropertyPixelWidth] as? Int,
            let high = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (wide, high)
    }

    static func imageExtension(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(8))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if bytes.starts(with: [0xFF, 0xD8]) { return "jpg" }
        if bytes.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "gif" }
        if bytes.starts(with: [0x49, 0x49, 0x2A, 0x00]) || bytes.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) {
            return "tiff"
        }
        if bytes.starts(with: [0x42, 0x4D]) { return "bmp" }
        return "bin"
    }


    static func quoted(_ text: String) -> String {
        "'\(ToolStandard.echo(text))'"
    }

    static func order(_ filter: TrackFilter) -> String {
        filter.playlistPersistentID == nil ? "library order" : "playlist order"
    }

    static func checkYears(_ filter: TrackFilter) throws {
        if let from = filter.yearFrom, let to = filter.yearTo, from > to {
            throw ToolError.badArgument(
                name: "year_to", reason: "it is before 'year_from' (\(from))")
        }
    }

    func describe(_ filter: TrackFilter) -> String {
        var parts: [String] = []
        if let genre = filter.genre { parts.append("genre \(ToolStandard.echo(genre))") }
        if let from = filter.yearFrom { parts.append("year ≥ \(from)") }
        if let to = filter.yearTo { parts.append("year ≤ \(to)") }
        if let from = filter.addedFrom { parts.append("added from \(format.stamp(from, withTime: true))") }
        if let to = filter.addedTo { parts.append("added to \(format.stamp(to, withTime: true))") }
        if let from = filter.playedCountFrom { parts.append("played ≥ \(from)") }
        if let to = filter.playedCountTo { parts.append("played ≤ \(to)") }
        if let rating = filter.ratingFrom { parts.append("rating ≥ \(rating)") }
        if let favorited = filter.favorited {
            parts.append(favorited ? "favourites" : "not favourited")
        }
        if filter.playlistPersistentID != nil { parts.append("in one playlist") }
        return parts.isEmpty ? "the whole library" : parts.joined(separator: " · ")
    }

    static func notEditableReason(_ playlist: PlaylistInfo) -> String {
        if !playlist.specialKind.isEmpty {
            return "it is the \(playlist.specialKind.lowercased()) playlist."
        }
        if !playlist.isUserPlaylist { return "it is not a playlist a person made." }
        if playlist.isGenius { return "it is a Genius playlist." }
        return "it is a smart playlist."
    }

    static func endOfPrecision(_ date: Date, unit: Calendar.Component, calendar: Calendar) -> Date {
        switch unit {
        case .day:
            return calendar.date(
                byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: date)) ?? date
        case .minute:
            return date.addingTimeInterval(59)
        default:
            return date
        }
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            ?? "(unknown)"
    }
}
