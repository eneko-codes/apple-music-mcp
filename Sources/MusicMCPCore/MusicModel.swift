import Foundation

public enum PlaybackState: String, Sendable, Equatable {
    case stopped
    case playing
    case paused
    case fastForwarding = "fast forwarding"
    case rewinding
    case unknown

    public init(dictionaryName: String) {
        self = PlaybackState(rawValue: dictionaryName) ?? .unknown
    }
}

public struct TrackRow: Sendable, Equatable {
    public let persistentID: String
    public let name: String
    public let artist: String
    public let albumArtist: String
    public let album: String
    public let genre: String
    public let composer: String
    public let comment: String
    public let kind: String
    public let cloudStatus: String
    public let year: Int
    public let bpm: Int
    public let duration: Double
    public let trackNumber: Int
    public let discNumber: Int
    public let playedCount: Int
    public let skippedCount: Int
    public let rating: Int
    public let size: Int
    public let favorited: Bool
    public let disliked: Bool
    public let compilation: Bool
    public let playedDate: Date?
    public let skippedDate: Date?
    public let dateAdded: Date?

    public init(
        persistentID: String, name: String, artist: String = "", albumArtist: String = "",
        album: String = "", genre: String = "", composer: String = "", comment: String = "",
        kind: String = "", cloudStatus: String = "", year: Int = 0,
        bpm: Int = 0, duration: Double = 0, trackNumber: Int = 0, discNumber: Int = 0,
        playedCount: Int = 0, skippedCount: Int = 0, rating: Int = 0, size: Int = 0,
        favorited: Bool = false, disliked: Bool = false, compilation: Bool = false,
        playedDate: Date? = nil, skippedDate: Date? = nil, dateAdded: Date? = nil
    ) {
        self.persistentID = persistentID
        self.name = name
        self.artist = artist
        self.albumArtist = albumArtist
        self.album = album
        self.genre = genre
        self.composer = composer
        self.comment = comment
        self.kind = kind
        self.cloudStatus = cloudStatus
        self.year = year
        self.bpm = bpm
        self.duration = duration
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.playedCount = playedCount
        self.skippedCount = skippedCount
        self.rating = rating
        self.size = size
        self.favorited = favorited
        self.disliked = disliked
        self.compilation = compilation
        self.playedDate = playedDate
        self.skippedDate = skippedDate
        self.dateAdded = dateAdded
    }
}

public struct TrackDetail: Sendable, Equatable {
    public let row: TrackRow
    public let lyrics: String
    public let sortName: String
    public let extras: [String: PropertyValue]
    public let unreadable: [String: String]

    public init(
        row: TrackRow, lyrics: String, sortName: String = "", extras: [String: PropertyValue] = [:],
        unreadable: [String: String] = [:]
    ) {
        self.row = row
        self.lyrics = lyrics
        self.sortName = sortName
        self.extras = extras
        self.unreadable = unreadable
    }
}

public struct Walk: Sendable, Equatable {
    public var skip: Int
    public var read: Int
    public var deadline: Date?

    public init(skip: Int = 0, read: Int, deadline: Date? = nil) {
        self.skip = skip
        self.read = read
        self.deadline = deadline
    }
}

public enum WalkStop: Sendable, Equatable {
    case end
    case readLimit
    case deadline
}

public struct WalkPage<Row: Sendable & Equatable>: Sendable, Equatable {

    public let rows: [Row]
    public let scanned: Int
    public let stop: WalkStop
    public let candidates: Int?

    public init(rows: [Row], scanned: Int, stop: WalkStop, candidates: Int?) {
        self.rows = rows
        self.scanned = scanned
        self.stop = stop
        self.candidates = candidates
    }

    public func total(after offset: Int, shown: Int) -> Int? {
        switch stop {
        case .end: return candidates ?? offset + shown
        case .readLimit, .deadline:
            guard let candidates, candidates > offset + shown else { return nil }
            return candidates
        }
    }
}

public typealias TrackPage = WalkPage<TrackRow>
public typealias PlaylistPage = WalkPage<PlaylistInfo>

public struct PlaylistInfo: Sendable, Equatable {
    public let persistentID: String
    public let name: String
    public let trackCount: Int
    public let duration: Int
    public let specialKind: String
    public let isSmart: Bool
    public let isGenius: Bool
    public let isUserPlaylist: Bool
    public let detail: PlaylistDetail?

    public init(
        persistentID: String, name: String, trackCount: Int, duration: Int,
        specialKind: String = "", isSmart: Bool = false, isGenius: Bool = false,
        isUserPlaylist: Bool = true, detail: PlaylistDetail? = nil
    ) {
        self.detail = detail
        self.persistentID = persistentID
        self.name = name
        self.trackCount = trackCount
        self.duration = duration
        self.specialKind = specialKind
        self.isSmart = isSmart
        self.isGenius = isGenius
        self.isUserPlaylist = isUserPlaylist
    }

    public var isEditable: Bool {
        specialKind.isEmpty && isUserPlaylist && !isSmart && !isGenius
    }
}

public struct PlayerStatus: Sendable, Equatable {
    public let state: PlaybackState
    public let volume: Int
    public let position: Double
    public let playlistName: String
    public let track: TrackRow?
    public let mute: Bool
    public let shuffleEnabled: Bool
    public let eqEnabled: Bool
    public let airPlayEnabled: Bool
    public let streamTitle: String
    public let streamURL: String
    public let version: String
    public let shuffleMode: String
    public let songRepeat: String
    public let settled: Bool

    public init(
        state: PlaybackState, volume: Int, position: Double, playlistName: String,
        track: TrackRow?, mute: Bool = false, shuffleEnabled: Bool = false,
        eqEnabled: Bool = false, airPlayEnabled: Bool = false, streamTitle: String = "",
        streamURL: String = "", version: String = "", shuffleMode: String = "",
        songRepeat: String = "", settled: Bool = true
    ) {
        self.settled = settled
        self.state = state
        self.volume = volume
        self.position = position
        self.playlistName = playlistName
        self.track = track
        self.mute = mute
        self.shuffleEnabled = shuffleEnabled
        self.eqEnabled = eqEnabled
        self.airPlayEnabled = airPlayEnabled
        self.streamTitle = streamTitle
        self.streamURL = streamURL
        self.version = version
        self.shuffleMode = shuffleMode
        self.songRepeat = songRepeat
    }
}

public struct PlayerChanges: Sendable, Equatable {
    public var playerPosition: Double?
    public var soundVolume: Int?
    public var mute: Bool?
    public var shuffleEnabled: Bool?
    public var eqEnabled: Bool?
    public var shuffleMode: String?
    public var songRepeat: String?

    public init() {}

    public var isEmpty: Bool {
        playerPosition == nil && soundVolume == nil && mute == nil && shuffleEnabled == nil
            && eqEnabled == nil && shuffleMode == nil && songRepeat == nil
    }
}

public struct TrackUpdate: Sendable, Equatable {
    public let detail: TrackDetail
    public let readBack: [String: PropertyValue]
    public let previous: [String: PropertyValue]

    public init(
        detail: TrackDetail, readBack: [String: PropertyValue], previous: [String: PropertyValue] = [:]
    ) {
        self.detail = detail
        self.readBack = readBack
        self.previous = previous
    }
}

public struct PlaylistUpdate: Sendable, Equatable {
    public let playlist: PlaylistInfo
    public let readBack: [String: PropertyValue]
    public let previous: [String: PropertyValue]

    public init(
        playlist: PlaylistInfo, readBack: [String: PropertyValue],
        previous: [String: PropertyValue] = [:]
    ) {
        self.playlist = playlist
        self.readBack = readBack
        self.previous = previous
    }
}

public struct PlaylistDetail: Sendable, Equatable {
    public let description: String
    public let favorited: Bool
    public let disliked: Bool
    public let shared: Bool
    public let parentName: String
    public let parentID: String
    public let size: Int
    public let time: String
    public let visible: Bool
    public let unreadable: [String: String]

    public init(
        description: String = "", favorited: Bool = false, disliked: Bool = false,
        shared: Bool = false, parentName: String = "", parentID: String = "", size: Int = 0,
        time: String = "", visible: Bool = true, unreadable: [String: String] = [:]
    ) {
        self.unreadable = unreadable
        self.description = description
        self.favorited = favorited
        self.disliked = disliked
        self.shared = shared
        self.parentName = parentName
        self.parentID = parentID
        self.size = size
        self.time = time
        self.visible = visible
    }
}

public struct SourceInfo: Sendable, Equatable {
    public let persistentID: String
    public let name: String
    public let kind: String
    public let capacity: Int
    public let freeSpace: Int

    public init(persistentID: String, name: String, kind: String = "library", capacity: Int = 0, freeSpace: Int = 0) {
        self.persistentID = persistentID
        self.name = name
        self.kind = kind
        self.capacity = capacity
        self.freeSpace = freeSpace
    }
}

public struct ArtworkInfo: Sendable, Equatable {
    public let index: Int
    public let description: String
    public let kind: Int
    public let downloaded: Bool
    public let bytes: Int

    public init(index: Int, description: String = "", kind: Int = 0, downloaded: Bool = false, bytes: Int = 0) {
        self.index = index
        self.description = description
        self.kind = kind
        self.downloaded = downloaded
        self.bytes = bytes
    }
}

public struct ArtworkPage: Sendable, Equatable {
    public let rows: [ArtworkInfo]
    public let total: Int

    public init(rows: [ArtworkInfo], total: Int) {
        self.rows = rows
        self.total = total
    }
}

public struct ArtworkWritten: Sendable, Equatable {
    public let count: Int
    public let pixelsWide: Int
    public let pixelsHigh: Int

    public init(count: Int, pixelsWide: Int, pixelsHigh: Int) {
        self.count = count
        self.pixelsWide = pixelsWide
        self.pixelsHigh = pixelsHigh
    }
}

public struct ItemReference: Sendable, Equatable {
    public var trackPersistentID: String?
    public var playlistPersistentID: String?

    public init(trackPersistentID: String? = nil, playlistPersistentID: String? = nil) {
        self.trackPersistentID = trackPersistentID
        self.playlistPersistentID = playlistPersistentID
    }
}

public struct IDOutcome: Sendable, Equatable {
    public let done: [String]
    public let missing: [String]
    public let failed: [String]

    public init(done: [String], missing: [String] = [], failed: [String] = []) {
        self.done = done
        self.missing = missing
        self.failed = failed
    }
}

public struct AirPlayDeviceInfo: Sendable, Equatable {
    public let name: String
    public let active: Bool
    public let available: Bool
    public let networkAddress: String
    public let selected: Bool
    public let supportsAudio: Bool
    public let supportsVideo: Bool
    public let isProtected: Bool
    public let soundVolume: Int
    public let kind: String

    public init(
        name: String, active: Bool = false, available: Bool = true, networkAddress: String = "",
        selected: Bool = false, supportsAudio: Bool = true, supportsVideo: Bool = false,
        soundVolume: Int = 0, kind: String = "", isProtected: Bool = false
    ) {
        self.isProtected = isProtected
        self.kind = kind
        self.name = name
        self.active = active
        self.available = available
        self.networkAddress = networkAddress
        self.selected = selected
        self.supportsAudio = supportsAudio
        self.supportsVideo = supportsVideo
        self.soundVolume = soundVolume
    }
}

public struct EQPresetInfo: Sendable, Equatable {
    public let name: String
    public let modifiable: Bool
    public let preamp: Double
    public let bands: [Double]

    public init(name: String, modifiable: Bool = true, preamp: Double = 0, bands: [Double] = Array(repeating: 0, count: 10)) {
        self.name = name
        self.modifiable = modifiable
        self.preamp = preamp
        self.bands = bands
    }
}

public struct EQPresetChanges: Sendable, Equatable {
    public var bands: [Int: Double] = [:]
    public var preamp: Double?

    public init() {}

    public var isEmpty: Bool { bands.isEmpty && preamp == nil }
}

public struct RemovalOutcome: Sendable, Equatable {
    public let playlistName: String
    public let remaining: Int

    public init(playlistName: String, remaining: Int) {
        self.playlistName = playlistName
        self.remaining = remaining
    }
}

public struct AddOutcome: Sendable, Equatable {
    public let playlistName: String
    public let added: Int
    public let missing: [String]
    public let failed: [String]

    public init(playlistName: String, added: Int, missing: [String], failed: [String] = []) {
        self.playlistName = playlistName
        self.added = added
        self.missing = missing
        self.failed = failed
    }
}

public enum PlaybackCommand: String, Sendable, Equatable, CaseIterable {
    case pause
    case playpause
    case stop
    case resume
    case nextTrack = "next_track"
    case previousTrack = "previous_track"
    case backTrack = "back_track"
    case fastForward = "fast_forward"
    case rewind

    public func expectedState(after previous: PlaybackState) -> PlaybackState? {
        switch self {
        case .pause: return .paused
        case .stop: return .stopped
        case .resume: return .playing
        case .playpause: return previous == .playing ? .paused : .playing
        case .fastForward: return .fastForwarding
        case .rewind: return .rewinding
        case .nextTrack, .previousTrack, .backTrack: return nil
        }
    }
}

public struct TrackFilter: Sendable, Equatable {
    public var genre: String?
    public var yearFrom: Int?
    public var yearTo: Int?
    public var addedFrom: Date?
    public var addedTo: Date?
    public var playedCountFrom: Int?
    public var playedCountTo: Int?
    public var ratingFrom: Int?
    public var favorited: Bool?
    public var playlistPersistentID: String?

    public init() {}
}
