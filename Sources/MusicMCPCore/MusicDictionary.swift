import Foundation

public struct Enumeration: Sendable {
    public let sdefName: String
    public let cases: [(name: String, code: Code)]

    public var names: [String] { cases.map(\.name) }

    public func code(for name: String) -> Code? {
        cases.first { $0.name == name }?.code
    }

    public func name(for code: Code) -> String? {
        cases.first { $0.code == code }?.name
    }

    public func code(named name: String) -> Code {
        guard let code = code(for: name) else {
            preconditionFailure("the enumeration '\(sdefName)' has no case '\(name)'")
        }
        return code
    }
}

public enum Kind: Sendable {
    case text
    case integer
    case wideInteger
    case real
    case boolean
    case date
    case reference
    case typeCode
    case anyData
    case choice(Enumeration)
}

public struct PropertyDefinition: Sendable {
    public let key: String
    public let name: String
    public let code: Code
    public let kind: Kind
    public let writable: Bool

    init(_ key: String, _ name: String, _ code: Code, _ kind: Kind, writable: Bool = true) {
        self.key = key
        self.name = name
        self.code = code
        self.kind = kind
        self.writable = writable
    }
}

public struct CommandTerm: Sendable {
    public let name: String
    public let eventClass: Code
    public let eventID: Code
    public let parameters: [String: Code]

    init(_ name: String, _ eventClass: Code, _ eventID: Code, parameters: [String: Code] = [:]) {
        self.name = name
        self.eventClass = eventClass
        self.eventID = eventID
        self.parameters = parameters
    }

    public func parameter(_ parameterName: String) -> Code {
        guard let code = parameters[parameterName] else {
            preconditionFailure("the command '\(name)' has no parameter '\(parameterName)'")
        }
        return code
    }

    public func event(
        direct: EventValue? = nil, _ fields: [(String, EventValue)] = [], subject: Specifier? = nil
    ) -> ScriptEvent {
        ScriptEvent(
            eventClass, eventID, direct: direct, fields.map { RecordField(parameter($0.0), $0.1) }, subject: subject)
    }
}

public enum MusicTerms {

    static let application = Code("capp")
    static let source = Code("cSrc")
    static let playlist = Code("cPly")
    static let libraryPlaylist = Code("cLiP")
    static let userPlaylist = Code("cUsP")
    static let folderPlaylist = Code("cFoP")
    static let urlTrack = Code("cURT")
    static let track = Code("cTrk")
    static let artwork = Code("cArt")
    static let airPlayDevice = Code("cAPD")
    static let eqPreset = Code("cEQP")

    static let classes: [(name: String, code: Code)] = [
        ("application", application), ("source", source), ("playlist", playlist),
        ("library playlist", libraryPlaylist), ("user playlist", userPlaylist),
        ("folder playlist", folderPlaylist), ("URL track", urlTrack), ("track", track),
        ("artwork", artwork), ("AirPlay device", airPlayDevice), ("EQ preset", eqPreset),
    ]

    static let userPlaylistClasses: Set<Code> = [userPlaylist, folderPlaylist]

    static let coreSuite = Code("core")
    static let musicSuite = Code("hook")
    static let miscSuite = Code("misc")
    static let unicodeText = Code("utxt")
    static let endOfContainer = Code("end ")

    enum Commands {
        static let get = CommandTerm("get", coreSuite, "getd", parameters: ["as": "rtyp"])
        static let set = CommandTerm("set", coreSuite, "setd", parameters: ["to": "data"])
        static let delete = CommandTerm("delete", coreSuite, "delo")
        static let count = CommandTerm("count", coreSuite, "cnte", parameters: ["each": "kocl"])
        static let make = CommandTerm(
            "make", coreSuite, "crel", parameters: ["new": "kocl", "at": "insh", "with properties": "prdt"])
        static let move = CommandTerm("move", coreSuite, "move", parameters: ["to": "insh"])
        static let duplicate = CommandTerm("duplicate", coreSuite, "clon", parameters: ["to": "insh"])
        static let add = CommandTerm("add", musicSuite, "Add ", parameters: ["to": "insh"])
        static let backTrack = CommandTerm("back track", musicSuite, "Back")
        static let convert = CommandTerm("convert", musicSuite, "Conv")
        static let download = CommandTerm("download", musicSuite, "Dwnl")
        static let export = CommandTerm("export", musicSuite, "Expt", parameters: ["as": "pExF", "to": "insh"])
        static let fastForward = CommandTerm("fast forward", musicSuite, "Fast")
        static let nextTrack = CommandTerm("next track", musicSuite, "Next")
        static let pause = CommandTerm("pause", musicSuite, "Paus")
        static let play = CommandTerm("play", musicSuite, "Play", parameters: ["once": "POne"])
        static let playpause = CommandTerm("playpause", musicSuite, "PlPs")
        static let previousTrack = CommandTerm("previous track", musicSuite, "Prev")
        static let refresh = CommandTerm("refresh", musicSuite, "Rfrs")
        static let resume = CommandTerm("resume", musicSuite, "Resu")
        static let reveal = CommandTerm("reveal", musicSuite, "Revl")
        static let rewind = CommandTerm("rewind", musicSuite, "Rwnd")
        static let search = CommandTerm("search", musicSuite, "Srch", parameters: ["for": "pTrm", "only": "pAre"])
        static let select = CommandTerm("select", miscSuite, "slct")
        static let stop = CommandTerm("stop", musicSuite, "Stop")

        static let all = [
            get, set, delete, count, make, move, duplicate, add, backTrack, convert, download, export, fastForward,
            nextTrack, pause, play, playpause, previousTrack, refresh, resume, reveal, rewind, search,
            select, stop,
        ]

        static func command(for playback: PlaybackCommand) -> CommandTerm {
            switch playback {
            case .pause: return pause
            case .playpause: return playpause
            case .stop: return stop
            case .resume: return resume
            case .nextTrack: return nextTrack
            case .previousTrack: return previousTrack
            case .backTrack: return backTrack
            case .fastForward: return fastForward
            case .rewind: return rewind
            }
        }
    }

    static func enumeration(_ sdef: String, _ cases: [(String, Code)]) -> Enumeration {
        Enumeration(sdefName: sdef, cases: cases.map { (name: $0.0, code: $0.1) })
    }

    static let playerStates = enumeration(
        "ePlS",
        [
            ("stopped", "kPSS"), ("playing", "kPSP"), ("paused", "kPSp"), ("fast forwarding", "kPSF"),
            ("rewinding", "kPSR"),
        ])
    static let songRepeats = enumeration("eRpt", [("off", "kRpO"), ("one", "kRp1"), ("all", "kAll")])
    static let shuffleModes = enumeration(
        "eShM", [("songs", "kShS"), ("albums", "kShA"), ("groupings", "kShG")])
    static let sourceKinds = enumeration(
        "eSrc",
        [
            ("library", "kLib"), ("audio CD", "kACD"), ("MP3 CD", "kMCD"), ("radio tuner", "kTun"),
            ("shared library", "kShd"), ("iTunes Store", "kITS"), ("unknown", "kUnk"),
        ])
    static let searchAreas = enumeration(
        "eSrA",
        [
            ("albums", "kSrL"), ("all", "kAll"), ("artists", "kSrR"), ("composers", "kSrC"),
            ("displayed", "kSrV"), ("names", "kSrS"),
        ])
    static let specialKinds = enumeration(
        "eSpK",
        [
            ("none", "kNon"), ("folder", "kSpF"), ("Genius", "kSpG"), ("Library", "kSpL"),
            ("Music", "kSpZ"), ("Purchased Music", "kSpM"),
        ])
    static let mediaKinds = enumeration(
        "eMdK",
        [
            ("song", "kMdS"), ("music video", "kVdV"), ("movie", "kVdM"), ("TV show", "kVdT"),
            ("unknown", "kUnk"),
        ])
    static let airPlayKinds = enumeration(
        "eAPD",
        [
            ("computer", "kAPC"), ("AirPort Express", "kAPX"), ("Apple TV", "kAPT"),
            ("AirPlay device", "kAPO"), ("Bluetooth device", "kAPB"), ("HomePod", "kAPH"),
            ("TV", "kAPV"), ("unknown", "kAPU"),
        ])
    static let cloudStatuses = enumeration(
        "eClS",
        [
            ("unknown", "kUnk"), ("purchased", "kPur"), ("matched", "kMat"), ("uploaded", "kUpl"),
            ("ineligible", "kRej"), ("removed", "kRem"), ("error", "kErr"), ("duplicate", "kDup"),
            ("subscription", "kSub"), ("prerelease", "kPrR"), ("no longer available", "kRev"),
            ("not uploaded", "kUpP"),
        ])
    static let exportFormats = enumeration(
        "eExF",
        [("plain text", "kTXT"), ("Unicode text", "kUCT"), ("XML", "kXML"), ("M3U", "kM3U"), ("M3U8", "kM38")])

    static let enumerations = [
        playerStates, songRepeats, shuffleModes, sourceKinds, searchAreas, specialKinds, mediaKinds,
        airPlayKinds, cloudStatuses, exportFormats,
    ]

    static let identifier = PropertyDefinition("id", "id", "ID  ", .integer, writable: false)
    static let index = PropertyDefinition("index", "index", "pidx", .integer, writable: false)
    static let className = PropertyDefinition("class", "class", "pcls", .typeCode, writable: false)
    static let persistentID = PropertyDefinition("persistentID", "persistent ID", "pPIS", .text, writable: false)
    static let name = PropertyDefinition("name", "name", "pnam", .text)

    static let rowProperties: [PropertyDefinition] = [
        persistentID, name,
        PropertyDefinition("artist", "artist", "pArt", .text),
        PropertyDefinition("albumArtist", "album artist", "pAlA", .text),
        PropertyDefinition("album", "album", "pAlb", .text),
        PropertyDefinition("genre", "genre", "pGen", .text),
        PropertyDefinition("composer", "composer", "pCmp", .text),
        PropertyDefinition("comment", "comment", "pCmt", .text),
        PropertyDefinition("kind", "kind", "pKnd", .text, writable: false),
        PropertyDefinition("cloudStatus", "cloud status", "pClS", .choice(cloudStatuses), writable: false),
        PropertyDefinition("year", "year", "pYr ", .integer),
        PropertyDefinition("bpm", "bpm", "pBPM", .integer),
        PropertyDefinition("duration", "duration", "pDur", .real, writable: false),
        PropertyDefinition("trackNumber", "track number", "pTrN", .integer),
        PropertyDefinition("discNumber", "disc number", "pDsN", .integer),
        PropertyDefinition("playedCount", "played count", "pPlC", .integer),
        PropertyDefinition("skippedCount", "skipped count", "pSkC", .integer),
        PropertyDefinition("rating", "rating", "pRte", .integer),
        PropertyDefinition("size", "size", "pSiz", .wideInteger, writable: false),
        PropertyDefinition("favorited", "favorited", "pLov", .boolean),
        PropertyDefinition("disliked", "disliked", "pHat", .boolean),
        PropertyDefinition("compilation", "compilation", "pAnt", .boolean),
        PropertyDefinition("playedDate", "played date", "pPlD", .date),
        PropertyDefinition("skippedDate", "skipped date", "pSkD", .date),
        PropertyDefinition("dateAdded", "date added", "pAdd", .date, writable: false),
    ]

    static let lyrics = PropertyDefinition("lyrics", "lyrics", "pLyr", .text)
    static let sortName = PropertyDefinition("sortName", "sort name", "pSNm", .text)

    static let otherTrackProperties: [PropertyDefinition] = [
        lyrics,
        PropertyDefinition("category", "category", "pCat", .text),
        PropertyDefinition("description", "description", "pDes", .text),
        PropertyDefinition("longDescription", "long description", "pLds", .text),
        PropertyDefinition("grouping", "grouping", "pGrp", .text),
        PropertyDefinition("show", "show", "pShw", .text),
        PropertyDefinition("work", "work", "pWrk", .text),
        PropertyDefinition("movement", "movement", "pMNm", .text),
        PropertyDefinition("episodeID", "episode ID", "pEpD", .text),
        PropertyDefinition("EQ", "EQ", "pEQp", .text),
        sortName,
        PropertyDefinition("sortAlbum", "sort album", "pSAl", .text),
        PropertyDefinition("sortArtist", "sort artist", "pSAr", .text),
        PropertyDefinition("sortAlbumArtist", "sort album artist", "pSAA", .text),
        PropertyDefinition("sortComposer", "sort composer", "pSCm", .text),
        PropertyDefinition("sortShow", "sort show", "pSSN", .text),
        PropertyDefinition("trackCount", "track count", "pTrC", .integer),
        PropertyDefinition("discCount", "disc count", "pDsC", .integer),
        PropertyDefinition("albumRating", "album rating", "pAlR", .integer),
        PropertyDefinition("episodeNumber", "episode number", "pEpN", .integer),
        PropertyDefinition("seasonNumber", "season number", "pSeN", .integer),
        PropertyDefinition("movementCount", "movement count", "pMvC", .integer),
        PropertyDefinition("movementNumber", "movement number", "pMvN", .integer),
        PropertyDefinition("volumeAdjustment", "volume adjustment", "pAdj", .integer),
        PropertyDefinition("bookmark", "bookmark", "pBkt", .real),
        PropertyDefinition("start", "start", "pStr", .real),
        PropertyDefinition("finish", "finish", "pStp", .real),
        PropertyDefinition("albumFavorited", "album favorited", "pALv", .boolean),
        PropertyDefinition("albumDisliked", "album disliked", "pAHt", .boolean),
        PropertyDefinition("bookmarkable", "bookmarkable", "pBkm", .boolean),
        PropertyDefinition("enabled", "enabled", "enbl", .boolean),
        PropertyDefinition("gapless", "gapless", "pGpl", .boolean),
        PropertyDefinition("shufflable", "shufflable", "pSfa", .boolean),
        PropertyDefinition("unplayed", "unplayed", "pUnp", .boolean),
        PropertyDefinition("mediaKind", "media kind", "pMdK", .choice(mediaKinds)),
    ]

    static let trackProperties: [PropertyDefinition] = rowProperties + otherTrackProperties + [identifier, index]
    static let urlTrackProperties: [PropertyDefinition] = [PropertyDefinition("address", "address", "pURL", .text)]
    static let address = urlTrackProperties[0]

    static func trackProperty(_ key: String) -> PropertyDefinition? {
        (trackProperties + urlTrackProperties).first { $0.key == key }
    }

    static let playlistProperties: [PropertyDefinition] = [
        persistentID, name, identifier,
        PropertyDefinition("description", "description", "pDes", .text),
        PropertyDefinition("favorited", "favorited", "pLov", .boolean),
        PropertyDefinition("disliked", "disliked", "pHat", .boolean),
        PropertyDefinition("duration", "duration", "pDur", .integer, writable: false),
        PropertyDefinition("size", "size", "pSiz", .integer, writable: false),
        PropertyDefinition("specialKind", "special kind", "pSpK", .choice(specialKinds), writable: false),
        PropertyDefinition("time", "time", "pTim", .text, writable: false),
        PropertyDefinition("visible", "visible", "pvis", .boolean, writable: false),
        PropertyDefinition("parent", "parent", "pPlP", .reference, writable: false),
    ]
    static let userPlaylistProperties: [PropertyDefinition] = [
        PropertyDefinition("shared", "shared", "pShr", .boolean),
        PropertyDefinition("smart", "smart", "pSmt", .boolean, writable: false),
        PropertyDefinition("genius", "genius", "pGns", .boolean, writable: false),
    ]

    static func playlistProperty(_ key: String) -> PropertyDefinition {
        guard let found = (playlistProperties + userPlaylistProperties).first(where: { $0.key == key }) else {
            preconditionFailure("a playlist has no property '\(key)'")
        }
        return found
    }

    static let sourceProperties: [PropertyDefinition] = [
        persistentID, name,
        PropertyDefinition("kind", "kind", "pKnd", .choice(sourceKinds), writable: false),
        PropertyDefinition("capacity", "capacity", "capa", .wideInteger, writable: false),
        PropertyDefinition("freeSpace", "free space", "frsp", .wideInteger, writable: false),
    ]

    static let airPlayProperties: [PropertyDefinition] = [
        name,
        PropertyDefinition("kind", "kind", "pKnd", .choice(airPlayKinds), writable: false),
        PropertyDefinition("active", "active", "pAct", .boolean, writable: false),
        PropertyDefinition("available", "available", "pAva", .boolean, writable: false),
        PropertyDefinition("networkAddress", "network address", "pMAC", .text, writable: false),
        PropertyDefinition("selected", "selected", "selc", .boolean),
        PropertyDefinition("supportsAudio", "supports audio", "pAud", .boolean, writable: false),
        PropertyDefinition("supportsVideo", "supports video", "pVid", .boolean, writable: false),
        PropertyDefinition("protected", "protected", "pPro", .boolean, writable: false),
        PropertyDefinition("soundVolume", "sound volume", "pVol", .integer),
    ]

    static let equalizerBands: [PropertyDefinition] = [
        PropertyDefinition("band1", "band 1", "pEQ1", .real), PropertyDefinition("band2", "band 2", "pEQ2", .real),
        PropertyDefinition("band3", "band 3", "pEQ3", .real), PropertyDefinition("band4", "band 4", "pEQ4", .real),
        PropertyDefinition("band5", "band 5", "pEQ5", .real), PropertyDefinition("band6", "band 6", "pEQ6", .real),
        PropertyDefinition("band7", "band 7", "pEQ7", .real), PropertyDefinition("band8", "band 8", "pEQ8", .real),
        PropertyDefinition("band9", "band 9", "pEQ9", .real), PropertyDefinition("band10", "band 10", "pEQ0", .real),
    ]
    static let preamp = PropertyDefinition("preamp", "preamp", "pEQA", .real)
    static let modifiable = PropertyDefinition("modifiable", "modifiable", "pMod", .boolean, writable: false)
    static let eqProperties: [PropertyDefinition] = [name, modifiable, preamp] + equalizerBands

    static let playerState = PropertyDefinition("playerState", "player state", "pPlS", .choice(playerStates), writable: false)
    static let soundVolume = PropertyDefinition("soundVolume", "sound volume", "pVol", .integer)
    static let playerPosition = PropertyDefinition("playerPosition", "player position", "pPos", .real)
    static let mute = PropertyDefinition("mute", "mute", "pMut", .boolean)
    static let shuffleEnabled = PropertyDefinition("shuffleEnabled", "shuffle enabled", "pShE", .boolean)
    static let equalizerEnabled = PropertyDefinition("EQEnabled", "EQ enabled", "pEQ ", .boolean)
    static let shuffleMode = PropertyDefinition("shuffleMode", "shuffle mode", "pShM", .choice(shuffleModes))
    static let songRepeat = PropertyDefinition("songRepeat", "song repeat", "pRpt", .choice(songRepeats))
    static let airPlayEnabled = PropertyDefinition("AirPlayEnabled", "AirPlay enabled", "pAPE", .boolean, writable: false)
    static let currentTrack = PropertyDefinition("currentTrack", "current track", "pTrk", .reference, writable: false)
    static let currentPlaylist = PropertyDefinition("currentPlaylist", "current playlist", "pPla", .reference, writable: false)
    static let currentStreamTitle = PropertyDefinition("currentStreamTitle", "current stream title", "pStT", .text, writable: false)
    static let currentStreamURL = PropertyDefinition("currentStreamURL", "current stream URL", "pStU", .text, writable: false)
    static let version = PropertyDefinition("version", "version", "vers", .text, writable: false)

    static let applicationProperties: [PropertyDefinition] = [
        playerState, soundVolume, playerPosition, mute, shuffleEnabled, equalizerEnabled, shuffleMode,
        songRepeat, airPlayEnabled, currentTrack, currentPlaylist, currentStreamTitle, currentStreamURL, version,
    ]

    static let artworkProperties: [PropertyDefinition] = [
        PropertyDefinition("description", "description", "pDes", .text),
        PropertyDefinition("downloaded", "downloaded", "pDlA", .boolean, writable: false),
        PropertyDefinition("kind", "kind", "pKnd", .integer),
        PropertyDefinition("rawData", "raw data", "pRaw", .anyData),
        PropertyDefinition("data", "data", "pPCT", .anyData),
    ]
    static let artworkRawData = artworkProperties[3]
    static let artworkData = artworkProperties[4]

    static let propertyTerms: [(owner: String, definitions: [PropertyDefinition])] = [
        ("application", applicationProperties),
        ("track", trackProperties),
        ("URL track", urlTrackProperties),
        ("playlist", playlistProperties),
        ("user playlist", userPlaylistProperties),
        ("source", sourceProperties),
        ("AirPlay device", airPlayProperties),
        ("EQ preset", eqProperties),
        ("artwork", artworkProperties),
    ]

    static let elementTerms: [(owner: String, element: String)] = [
        ("application", "AirPlay device"), ("application", "EQ preset"), ("application", "playlist"),
        ("application", "source"), ("application", "track"), ("playlist", "track"), ("playlist", "artwork"),
        ("track", "artwork"),
    ]
}
