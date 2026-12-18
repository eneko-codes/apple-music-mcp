import Dispatch
import Foundation

@testable import MusicMCPCore

final class FakeMusicStore: MusicStore, @unchecked Sendable {

    var availabilityValue: MusicAvailability = .ready
    var tracksValue: [TrackRow] = []
    var lyricsValue: String = ""
    var lyricsByID: [String: String] = [:]
    var sortNamesByID: [String: String] = [:]
    var playlistsValue: [PlaylistInfo] = []
    var status = PlayerStatus(
        state: .stopped, volume: 50, position: 0, playlistName: "", track: nil)

    var failure: (any Error)?

    var deadlineAfter: Int?

    var answersCount = true
    var miscount: Int?

    var block: DispatchSemaphore?

    private(set) var lastFilter: TrackFilter?
    private(set) var lastWalk: Walk?
    private(set) var lastPlaylistWalk: Walk?
    private(set) var createdPlaylists: [String] = []
    private(set) var appended: [(ids: [String], playlist: String)] = []

    var playlistTracks: [String: [String]] = [:]
    var refusedByMusic: Set<String> = []
    private(set) var commands: [PlaybackCommand] = []
    private(set) var searches: [(query: String, area: String?, playlist: String?, walk: Walk)] = []
    private(set) var playerChanges: [PlayerChanges] = []
    private(set) var played: [(track: String?, playlist: String?, once: Bool)] = []
    private(set) var trackChanges: [(id: String, changes: [String: PropertyValue])] = []
    private(set) var removals: [(track: String, playlist: String)] = []
    private(set) var playlistChanges: [(id: String, changes: [String: PropertyValue])] = []
    private(set) var deletedPlaylists: [String] = []
    private(set) var downloads: [(track: String?, playlist: String?)] = []
    var devices: [AirPlayDeviceInfo] = []
    var presets: [EQPresetInfo] = []
    var keepsChanges = true
    var sourcesValue: [SourceInfo] = []
    var artworksValue: [ArtworkInfo] = []
    var artworkBytes = Data([0xFF, 0xD8, 0xFF])
    var exportText = ""
    var extrasByID: [String: [String: PropertyValue]] = [:]
    private(set) var artworkWalks: [(skip: Int, limit: Int)] = []
    var keptPixels = (wide: 10, high: 10)
    var playlistsInsideFolder: [String: Int] = [:]
    private(set) var artworkSets: [(index: Int?, bytes: Data)] = []
    private(set) var addedFiles: [(paths: [String], playlist: String?)] = []
    private(set) var converted: [[String]] = []
    private(set) var refreshed: [[String]] = []
    private(set) var exports: [(id: String, format: String?)] = []
    private(set) var revealed: [(item: ItemReference, select: Bool)] = []
    private(set) var movedPlaylists: [(id: String, folder: String)] = []
    private(set) var libraryDeletions: [String] = []
    private(set) var includedExtras: [Bool] = []
    private(set) var createdFolders: [Bool] = []

    func availability() -> MusicAvailability {
        block?.wait()
        return availabilityValue
    }

    func playerStatus() async throws -> PlayerStatus {
        if let failure { throw failure }
        return status
    }

    func tracks(matching filter: TrackFilter, walk: Walk) async throws -> TrackPage {
        if let failure { throw failure }
        lastFilter = filter
        lastWalk = walk

        var candidates = tracksValue
        if let id = filter.playlistPersistentID, let members = playlistTracks[id] {
            let byID = Dictionary(
                tracksValue.map { ($0.persistentID, $0) }, uniquingKeysWith: { first, _ in first })
            candidates = members.compactMap { byID[$0] }
        }
        if let genre = filter.genre?.lowercased(), !genre.isEmpty {
            candidates = candidates.filter { $0.genre.lowercased() == genre }
        }
        if let from = filter.yearFrom { candidates = candidates.filter { $0.year >= from } }
        if let to = filter.yearTo { candidates = candidates.filter { $0.year <= to } }
        if let favorited = filter.favorited {
            candidates = candidates.filter { $0.favorited == favorited }
        }

        var read = Array(candidates.dropFirst(walk.skip).prefix(walk.read))
        var stop: WalkStop = walk.skip + walk.read < candidates.count ? .readLimit : .end
        if let deadlineAfter, read.count > deadlineAfter {
            read = Array(read.prefix(deadlineAfter))
            stop = .deadline
        }

        let rows = read
        let counted = stop == .end ? candidates.count : (answersCount ? miscount ?? candidates.count : nil)
        return TrackPage(rows: rows, scanned: read.count, stop: stop, candidates: counted)
    }

    func track(persistentID: String, includeExtras: Bool) async throws -> TrackDetail? {
        if let failure { throw failure }
        includedExtras.append(includeExtras)
        guard let row = tracksValue.first(where: { $0.persistentID == persistentID }) else {
            return nil
        }
        return TrackDetail(
            row: row, lyrics: lyricsByID[persistentID] ?? lyricsValue,
            sortName: sortNamesByID[persistentID] ?? "",
            extras: includeExtras ? extrasByID[persistentID] ?? [:] : [:])
    }

    func trackNames(persistentIDs: [String]) async throws -> [String: String] {
        if let failure { throw failure }
        var names: [String: String] = [:]
        for row in tracksValue where persistentIDs.contains(row.persistentID) {
            names[row.persistentID] = Format.trackName(row)
        }
        return names
    }

    func playlists(walk: Walk) async throws -> PlaylistPage {
        if let failure { throw failure }
        lastPlaylistWalk = walk
        let candidates = playlistsValue
        var read = Array(candidates.dropFirst(walk.skip).prefix(walk.read))
        var stop: WalkStop = walk.skip + walk.read < candidates.count ? .readLimit : .end
        if let deadlineAfter, read.count > deadlineAfter {
            read = Array(read.prefix(deadlineAfter))
            stop = .deadline
        }
        return PlaylistPage(rows: read, scanned: read.count, stop: stop, candidates: candidates.count)
    }

    func playlist(persistentID: String) async throws -> PlaylistInfo? {
        if let failure { throw failure }
        return playlistsValue.first { $0.persistentID == persistentID }
    }

    func createPlaylist(named name: String, folder: Bool) async throws -> PlaylistInfo {
        if let failure { throw failure }
        createdPlaylists.append(name)
        createdFolders.append(folder)
        let created = PlaylistInfo(
            persistentID: "PL-\(createdPlaylists.count)", name: name, trackCount: 0, duration: 0,
            specialKind: folder ? "folder" : "")
        playlistsValue.append(created)
        return created
    }

    func addTracks(
        persistentIDs: [String], toPlaylist playlistPersistentID: String
    ) async throws -> AddOutcome {
        if let failure { throw failure }
        let playlist = playlistsValue.first { $0.persistentID == playlistPersistentID }
        appended.append((ids: persistentIDs, playlist: playlistPersistentID))

        let known = Set(tracksValue.map(\.persistentID))
        var missing: [String] = []
        var failed: [String] = []
        var added = 0

        for identifier in persistentIDs {
            guard known.contains(identifier) else {
                missing.append(identifier)
                continue
            }
            guard !refusedByMusic.contains(identifier) else {
                failed.append(identifier)
                continue
            }
            playlistTracks[playlistPersistentID, default: []].append(identifier)
            added += 1
        }

        return AddOutcome(
            playlistName: playlist?.name ?? playlistPersistentID,
            added: added, missing: missing, failed: failed)
    }

    func control(_ command: PlaybackCommand) async throws -> PlayerStatus {
        if let failure { throw failure }
        commands.append(command)
        status = PlayerStatus(
            state: command == .pause || command == .stop ? .paused : .playing,
            volume: status.volume, position: status.position, playlistName: status.playlistName,
            track: status.track)
        return status
    }

    func updatePlayer(_ changes: PlayerChanges) async throws -> PlayerStatus {
        if let failure { throw failure }
        playerChanges.append(changes)
        guard keepsChanges else { return status }
        status = PlayerStatus(
            state: status.state, volume: changes.soundVolume ?? status.volume,
            position: changes.playerPosition ?? status.position,
            playlistName: status.playlistName, track: status.track,
            mute: changes.mute ?? status.mute,
            shuffleEnabled: changes.shuffleEnabled ?? status.shuffleEnabled,
            eqEnabled: changes.eqEnabled ?? status.eqEnabled)
        return status
    }

    func play(trackPersistentID: String?, playlistPersistentID: String?, once: Bool) async throws
        -> PlayerStatus
    {
        if let failure { throw failure }
        played.append((trackPersistentID, playlistPersistentID, once))
        return status
    }

    func search(query: String, area: String?, playlistPersistentID: String?, walk: Walk) async throws
        -> TrackPage
    {
        if let failure { throw failure }
        searches.append((query, area, playlistPersistentID, walk))
        let matching = tracksValue.filter {
            [$0.name, $0.artist, $0.album].contains { $0.localizedCaseInsensitiveContains(query) }
        }
        var read = Array(matching.dropFirst(walk.skip).prefix(walk.read))
        var stop: WalkStop = walk.skip + walk.read < matching.count ? .readLimit : .end
        if let deadlineAfter, read.count > deadlineAfter {
            read = Array(read.prefix(deadlineAfter))
            stop = .deadline
        }
        return TrackPage(rows: read, scanned: read.count, stop: stop, candidates: matching.count)
    }

    func updateTrack(persistentID: String, changes: [String: PropertyValue]) async throws
        -> TrackUpdate
    {
        if let failure { throw failure }
        guard let index = tracksValue.firstIndex(where: { $0.persistentID == persistentID }) else {
            throw ToolError.notFound(ids: [persistentID])
        }
        trackChanges.append((persistentID, changes))
        var readBack: [String: PropertyValue] = [:]
        let old = tracksValue[index]
        var previous: [String: PropertyValue] = [:]
        for key in changes.keys {
            switch key {
            case "name": previous[key] = .text(old.name)
            case "artist": previous[key] = .text(old.artist)
            case "album": previous[key] = .text(old.album)
            case "genre": previous[key] = .text(old.genre)
            case "comment": previous[key] = .text(old.comment)
            case "year": previous[key] = .integer(old.year)
            case "rating": previous[key] = .integer(old.rating)
            case "favorited": previous[key] = .boolean(old.favorited)
            default: break
            }
        }
        func text(_ key: String, _ current: String) -> String {
            if case .text(let value)? = changes[key], keepsChanges { return value }
            return current
        }
        func number(_ key: String, _ current: Int) -> Int {
            if case .integer(let value)? = changes[key], keepsChanges { return value }
            return current
        }
        func flag(_ key: String, _ current: Bool) -> Bool {
            if case .boolean(let value)? = changes[key], keepsChanges { return value }
            return current
        }
        tracksValue[index] = TrackRow(
            persistentID: old.persistentID, name: text("name", old.name),
            artist: text("artist", old.artist), albumArtist: text("albumArtist", old.albumArtist),
            album: text("album", old.album), genre: text("genre", old.genre),
            composer: text("composer", old.composer), comment: text("comment", old.comment),
            year: number("year", old.year), bpm: number("bpm", old.bpm), duration: old.duration,
            trackNumber: number("trackNumber", old.trackNumber),
            discNumber: number("discNumber", old.discNumber),
            playedCount: number("playedCount", old.playedCount),
            skippedCount: number("skippedCount", old.skippedCount),
            rating: number("rating", old.rating), favorited: flag("favorited", old.favorited),
            disliked: flag("disliked", old.disliked), compilation: flag("compilation", old.compilation))
        if keepsChanges {
            readBack = changes
            extrasByID[persistentID, default: [:]].merge(changes) { $1 }
            if case .text(let lyrics)? = changes["lyrics"] { lyricsByID[persistentID] = lyrics }
        }
        return TrackUpdate(
            detail: TrackDetail(
                row: tracksValue[index], lyrics: lyricsByID[persistentID] ?? lyricsValue,
                sortName: text("sortName", "")),
            readBack: readBack, previous: previous)
    }

    func deleteTrack(persistentID: String, fromPlaylist playlistPersistentID: String) async throws
        -> RemovalOutcome
    {
        if let failure { throw failure }
        guard let playlist = playlistsValue.first(where: { $0.persistentID == playlistPersistentID })
        else { throw ToolError.playlistNotFound(id: playlistPersistentID) }
        guard playlist.isEditable else {
            throw ToolError.playlistNotEditable(name: playlist.name, reason: "Music maintains it itself.")
        }
        guard var members = playlistTracks[playlistPersistentID],
            let index = members.firstIndex(of: persistentID)
        else { throw ToolError.trackNotInPlaylist(id: persistentID, playlist: playlist.name) }
        removals.append((persistentID, playlistPersistentID))
        members.remove(at: index)
        playlistTracks[playlistPersistentID] = members
        return RemovalOutcome(
            playlistName: playlist.name, remaining: members.filter { $0 == persistentID }.count)
    }

    func updatePlaylist(persistentID: String, changes: [String: PropertyValue]) async throws
        -> PlaylistUpdate
    {
        if let failure { throw failure }
        guard let index = playlistsValue.firstIndex(where: { $0.persistentID == persistentID })
        else { throw ToolError.playlistNotFound(id: persistentID) }
        let old = playlistsValue[index]
        guard (old.specialKind.isEmpty || old.specialKind == "folder"), old.isUserPlaylist, !old.isGenius
        else {
            throw ToolError.playlistNotEditable(name: old.name, reason: "Music maintains it itself.")
        }
        playlistChanges.append((persistentID, changes))
        var name = old.name
        if keepsChanges, case .text(let value)? = changes["name"] { name = value }
        playlistsValue[index] = PlaylistInfo(
            persistentID: old.persistentID, name: name, trackCount: old.trackCount,
            duration: old.duration, specialKind: old.specialKind, isSmart: old.isSmart,
            isGenius: old.isGenius)
        return PlaylistUpdate(
            playlist: playlistsValue[index], readBack: keepsChanges ? changes : [:],
            previous: ["name": .text(old.name)])
    }

    func movePlaylist(persistentID: String, intoFolder folderPersistentID: String) async throws
        -> PlaylistInfo
    {
        if let failure { throw failure }
        guard let playlist = playlistsValue.first(where: { $0.persistentID == persistentID }),
            let folder = playlistsValue.first(where: { $0.persistentID == folderPersistentID })
        else { throw ToolError.playlistNotFound(id: persistentID) }
        guard folder.specialKind == "folder" else { throw ToolError.notAFolder(name: folder.name) }
        movedPlaylists.append((persistentID, folderPersistentID))
        return playlist
    }

    func deletePlaylist(persistentID: String) async throws -> PlaylistInfo {
        if let failure { throw failure }
        guard let index = playlistsValue.firstIndex(where: { $0.persistentID == persistentID })
        else { throw ToolError.playlistNotFound(id: persistentID) }
        let old = playlistsValue[index]
        guard old.specialKind.isEmpty || old.specialKind == "folder", old.isUserPlaylist, !old.isGenius
        else {
            throw ToolError.playlistNotEditable(name: old.name, reason: "Music maintains it itself.")
        }
        if let inside = playlistsInsideFolder[persistentID], inside > 0, old.specialKind == "folder" {
            throw ToolError.folderNotEmpty(name: old.name, playlists: inside)
        }
        deletedPlaylists.append(persistentID)
        playlistsValue.remove(at: index)
        return old
    }

    func download(trackPersistentID: String?, playlistPersistentID: String?) async throws {
        if let failure { throw failure }
        downloads.append((trackPersistentID, playlistPersistentID))
    }

    func airPlayDevices() async throws -> [AirPlayDeviceInfo] {
        if let failure { throw failure }
        return devices
    }

    func updateAirPlayDevice(named name: String, selected: Bool?, soundVolume: Int?) async throws
        -> AirPlayDeviceInfo
    {
        if let failure { throw failure }
        let matching = devices.indices.filter { devices[$0].name == name }
        guard matching.count == 1, let index = matching.first else {
            throw matching.isEmpty ? ToolError.nameNotFound(name: name) : ToolError.nameAmbiguous(name: name)
        }
        let old = devices[index]
        if keepsChanges {
            devices[index] = AirPlayDeviceInfo(
                name: old.name, active: old.active, available: old.available,
                networkAddress: old.networkAddress, selected: selected ?? old.selected,
                supportsAudio: old.supportsAudio, supportsVideo: old.supportsVideo,
                soundVolume: soundVolume ?? old.soundVolume)
        }
        return devices[index]
    }

    func eqPresets() async throws -> [EQPresetInfo] {
        if let failure { throw failure }
        return presets
    }

    func updateEQPreset(named name: String, changes: EQPresetChanges) async throws -> EQPresetInfo {
        if let failure { throw failure }
        let matching = presets.indices.filter { presets[$0].name == name }
        guard matching.count == 1, let index = matching.first else {
            throw matching.isEmpty ? ToolError.nameNotFound(name: name) : ToolError.nameAmbiguous(name: name)
        }
        let old = presets[index]
        guard old.modifiable else { throw ToolError.notModifiable(name: name) }
        var bands = old.bands
        for (band, level) in changes.bands where keepsChanges { bands[band - 1] = level }
        presets[index] = EQPresetInfo(
            name: old.name, modifiable: true,
            preamp: keepsChanges ? changes.preamp ?? old.preamp : old.preamp, bands: bands)
        return presets[index]
    }

    func sources() async throws -> [SourceInfo] {
        if let failure { throw failure }
        return sourcesValue
    }

    func addFiles(paths: [String], toPlaylist playlistPersistentID: String?) async throws -> IDOutcome {
        if let failure { throw failure }
        addedFiles.append((paths, playlistPersistentID))
        for (position, path) in paths.enumerated() {
            tracksValue.append(
                .fixture(
                    id: "NEW-\(position + 1)",
                    name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                    artist: "Invented Band"))
        }
        return IDOutcome(done: paths.indices.map { "NEW-\($0 + 1)" })
    }

    func convertTracks(persistentIDs: [String]) async throws -> IDOutcome {
        if let failure { throw failure }
        converted.append(persistentIDs)
        let known = Set(tracksValue.map(\.persistentID))
        for row in tracksValue where persistentIDs.contains(row.persistentID) {
            tracksValue.append(.fixture(id: "\(row.persistentID)-CONVERTED", name: row.name, artist: row.artist))
        }
        return IDOutcome(
            done: persistentIDs.filter(known.contains).map { "\($0)-CONVERTED" },
            missing: persistentIDs.filter { !known.contains($0) })
    }

    func refreshTracks(persistentIDs: [String]) async throws -> IDOutcome {
        if let failure { throw failure }
        refreshed.append(persistentIDs)
        let known = Set(tracksValue.map(\.persistentID))
        return IDOutcome(
            done: persistentIDs.filter(known.contains),
            missing: persistentIDs.filter { !known.contains($0) })
    }

    func exportPlaylist(persistentID: String, format: String?) async throws -> String {
        if let failure { throw failure }
        exports.append((persistentID, format))
        return exportText
    }

    func artworks(of item: ItemReference, skip: Int, limit: Int) async throws -> ArtworkPage {
        if let failure { throw failure }
        artworkWalks.append((skip, limit))
        return ArtworkPage(
            rows: Array(artworksValue.dropFirst(skip).prefix(limit)), total: artworksValue.count)
    }

    func artworkData(of item: ItemReference, index: Int) async throws -> Data {
        if let failure { throw failure }
        return artworkBytes
    }

    func setArtwork(of item: ItemReference, index: Int?, imageData: Data) async throws
        -> ArtworkWritten
    {
        if let failure { throw failure }
        artworkSets.append((index, imageData))
        return ArtworkWritten(
            count: artworksValue.count + (index == nil ? 1 : 0),
            pixelsWide: keptPixels.wide, pixelsHigh: keptPixels.high)
    }

    func reveal(_ item: ItemReference, select: Bool) async throws {
        if let failure { throw failure }
        revealed.append((item, select))
    }

    func deleteLibraryTrack(persistentID: String) async throws -> TrackRow {
        if let failure { throw failure }
        guard let index = tracksValue.firstIndex(where: { $0.persistentID == persistentID }) else {
            throw ToolError.notFound(ids: [persistentID])
        }
        libraryDeletions.append(persistentID)
        return tracksValue.remove(at: index)
    }
}

final class FakeFileAccess: FileAccess, @unchecked Sendable {
    var readableFolders: [String] = ["/Users/user/Downloads", "/Users/user/Music"]
    var files: [String: Data] = [:]
    private(set) var saved: [(name: String, data: Data)] = []

    func readableFile(_ raw: String, argument: String) throws -> String {
        guard readableFolders.contains(where: { raw == $0 || raw.hasPrefix($0 + "/") }) else {
            throw ToolError.outsideFolders(path: raw, folders: readableFolders)
        }
        guard files[raw] != nil else { throw ToolError.notAFile(path: raw) }
        return raw
    }

    func contents(ofReadable path: String, atMost limit: Int) throws -> Data {
        let data = files[path] ?? Data()
        guard data.count <= limit else {
            throw ToolError.badArgument(name: "path", reason: "at most \(limit) bytes were expected, and the file has \(data.count)")
        }
        return data
    }

    func saveToDownloads(_ data: Data, name: String) throws -> String {
        saved.append((name, data))
        return "/Users/user/Downloads/\(name)"
    }
}

struct ToolResult {
    var text: String
    var isError: Bool
    var objects: [TouchedObject]
    var failure: String?

    init(_ output: ToolOutput) {
        text = output.text
        isError = output.isError
        objects = output.objects
        failure = output.failure
    }
}

func call(
    _ tool: String, _ arguments: [String: Value] = [:], store: FakeMusicStore = FakeMusicStore(),
    timeout: Duration = MusicTools.defaultTimeout, files: FakeFileAccess = FakeFileAccess()
) async -> ToolResult {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    let tools = MusicTools(store: store, calendar: calendar, timeout: timeout, files: files)
    let result = await tools.handle(ToolCall(name: tool, arguments: arguments))
    return ToolResult(result)
}

extension TrackRow {
    static func fixture(
        id: String = "T1", name: String = "Low Tide", artist: String = "Invented Band",
        album: String = "Example Album", genre: String = "Folk", playedCount: Int = 0,
        favorited: Bool = false
    ) -> TrackRow {
        TrackRow(
            persistentID: id, name: name, artist: artist, albumArtist: artist, album: album,
            genre: genre, year: 2021, duration: 214, playedCount: playedCount,
            favorited: favorited)
    }
}
