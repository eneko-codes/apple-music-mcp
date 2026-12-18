import Foundation

public enum PropertyKind: Sendable, Equatable {
    case text
    case integer(ClosedRange<Int>)
    case real(ClosedRange<Double>)
    case boolean
    case date
    case choice([String])
}

public enum PropertyValue: Sendable, Equatable {
    case text(String)
    case integer(Int)
    case real(Double)
    case boolean(Bool)
    case date(Date)
    case choice(String)

    public func agrees(with other: PropertyValue?) -> Bool {
        guard let other else { return false }
        switch (self, other) {
        case (.real(let asked), .real(let found)): return abs(asked - found) < 0.01
        case (.date(let asked), .date(let found)): return abs(asked.timeIntervalSince(found)) < 1
        default: return self == other
        }
    }

    public var shown: String {
        switch self {
        case .text(let value), .choice(let value): return value
        case .integer(let value): return String(value)
        case .real(let value): return String(format: "%g", value)
        case .boolean(let value): return value ? "yes" : "no"
        case .date(let value): return ISO8601DateFormatter().string(from: value)
        }
    }
}

public struct WritableProperty: Sendable, Equatable {
    public let argument: String
    public let key: String
    public let kind: PropertyKind
    public let summary: String
    public let examples: [String]

    public init(
        _ argument: String, _ key: String, _ kind: PropertyKind, _ summary: String,
        examples: [String] = []
    ) {
        self.argument = argument
        self.key = key
        self.kind = kind
        self.summary = summary
        self.examples = examples
    }
}

public enum PropertyTable {

    public static let mediaKinds = ["song", "music video", "movie", "TV show", "unknown"]
    public static let shuffleModes = ["songs", "albums", "groupings"]
    public static let songRepeats = ["off", "one", "all"]
    public static let searchAreas = ["albums", "all", "artists", "composers", "displayed", "names"]
    public static let exportFormats = ["plain text", "Unicode text", "XML", "M3U", "M3U8"]

    public static let track: [WritableProperty] = [
        .init("name", "name", .text, "Title."),
        .init("artist", "artist", .text, "Artist."),
        .init("album_artist", "albumArtist", .text, "Album artist."),
        .init("album", "album", .text, "Album."),
        .init("composer", "composer", .text, "Composer."),
        .init("genre", "genre", .text, "Genre."),
        .init("comment", "comment", .text, "Freeform notes."),
        .init("lyrics", "lyrics", .text, "Lyrics."),
        .init("category", "category", .text, "Category."),
        .init("description", "description", .text, "Description."),
        .init("long_description", "longDescription", .text, "Long description."),
        .init("grouping", "grouping", .text, "Grouping, generally a movement within a classical work."),
        .init("show", "show", .text, "Show name."),
        .init("work", "work", .text, "Work name."),
        .init("movement", "movement", .text, "Movement name."),
        .init("episode_id", "episodeID", .text, "Episode ID.", examples: ["S02E05"]),
        .init("eq", "EQ", .text, "Name of the equaliser preset used for the track."),
        .init("address", "address", .text, "URL of a URL track."),
        .init("sort_name", "sortName", .text, "Name used when sorting by name."),
        .init("sort_album", "sortAlbum", .text, "Name used when sorting by album."),
        .init("sort_artist", "sortArtist", .text, "Name used when sorting by artist."),
        .init("sort_album_artist", "sortAlbumArtist", .text, "Name used when sorting by album artist."),
        .init("sort_composer", "sortComposer", .text, "Name used when sorting by composer."),
        .init("sort_show", "sortShow", .text, "Name used when sorting by show."),
        .init("year", "year", .integer(0...3000), "Release year. 0 clears it."),
        .init("track_number", "trackNumber", .integer(0...10_000), "Index on the album."),
        .init("track_count", "trackCount", .integer(0...10_000), "Tracks on the album."),
        .init("disc_number", "discNumber", .integer(0...10_000), "Disc on the album."),
        .init("disc_count", "discCount", .integer(0...10_000), "Discs on the album."),
        .init("bpm", "bpm", .integer(0...10_000), "Beats per minute."),
        .init("rating", "rating", .integer(0...100), "Rating, 0 to 100 in steps of 20."),
        .init("album_rating", "albumRating", .integer(0...100), "Rating of the track's album, 0 to 100."),
        .init("played_count", "playedCount", .integer(0...1_000_000), "Number of plays."),
        .init("skipped_count", "skippedCount", .integer(0...1_000_000), "Number of skips."),
        .init("episode_number", "episodeNumber", .integer(0...100_000), "Episode number."),
        .init("season_number", "seasonNumber", .integer(0...100_000), "Season number."),
        .init("movement_count", "movementCount", .integer(0...10_000), "Movements in the work."),
        .init("movement_number", "movementNumber", .integer(0...10_000), "Index of the movement in the work."),
        .init("volume_adjustment", "volumeAdjustment", .integer(-100...100), "Relative volume adjustment, -100 to 100 percent."),
        .init("bookmark", "bookmark", .real(0...86_400), "Bookmark time in seconds."),
        .init("start_time", "start", .real(0...86_400), "Start time in seconds."),
        .init("finish_time", "finish", .real(0...86_400), "Stop time in seconds."),
        .init("favorited", "favorited", .boolean, "Whether the track is a favourite."),
        .init("disliked", "disliked", .boolean, "Whether the track is disliked."),
        .init("album_favorited", "albumFavorited", .boolean, "Whether the track's album is a favourite."),
        .init("album_disliked", "albumDisliked", .boolean, "Whether the track's album is disliked."),
        .init("compilation", "compilation", .boolean, "Whether the track is from a compilation."),
        .init("bookmarkable", "bookmarkable", .boolean, "Whether the playback position is remembered."),
        .init("enabled", "enabled", .boolean, "Whether the track is checked for playback."),
        .init("gapless", "gapless", .boolean, "Whether the track is from a gapless album."),
        .init("shufflable", "shufflable", .boolean, "Whether the track is included when shuffling."),
        .init("unplayed", "unplayed", .boolean, "Whether the track is unplayed."),
        .init("played_date", "playedDate", .date, "When the track was last played."),
        .init("skipped_date", "skippedDate", .date, "When the track was last skipped."),
        .init("media_kind", "mediaKind", .choice(mediaKinds), "Media kind."),
    ]

    public static let playlist: [WritableProperty] = [
        .init("name", "name", .text, "Name, at most 255 characters."),
        .init("description", "description", .text, "Description."),
        .init("favorited", "favorited", .boolean, "Whether the playlist is a favourite."),
        .init("disliked", "disliked", .boolean, "Whether the playlist is disliked."),
        .init("shared", "shared", .boolean, "Whether the playlist is shared."),
    ]

    public static func property(_ key: String, in table: [WritableProperty]) -> WritableProperty? {
        table.first { $0.key == key }
    }

    public static func unkept(
        asked: [String: PropertyValue], found: [String: PropertyValue], table: [WritableProperty]
    ) -> [String] {
        table.compactMap { property in
            guard let value = asked[property.key] else { return nil }
            return value.agrees(with: found[property.key]) ? nil : property.argument
        }
    }
}
