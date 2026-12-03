import Foundation

/// The catalogue is the authorisation surface: a tool that is not listed here cannot be
/// called, and the name it is listed under is the label on the permission switch in
/// Claude Desktop. Names follow one rule across the owner's servers: the app, then the
/// verb, then the object when it is not the app's own thing, so a write is never spelled
/// like a read.
public enum ToolCatalog {

    /// Names are constants rather than being read back off a `Tool`, because `Dispatch`
    /// has to compare a call's name against them without building the whole catalogue
    /// first.
    public static let statusName = "music_status"
    public static let nowPlayingName = "music_get_now_playing"
    public static let searchName = "music_search"
    public static let tracksName = "music_list_tracks"
    public static let playlistsName = "music_list_playlists"
    public static let playlistGetName = "music_get_playlist"
    public static let trackGetName = "music_get_track"
    public static let createPlaylistName = "music_create_playlist"
    public static let addToPlaylistName = "music_add_to_playlist"
    public static let controlName = "music_control"

    public static func all() -> [Tool] {
        [
            status, nowPlaying, search, tracks, playlists,
            playlistGet, trackGet, createPlaylist, addToPlaylist, control,
        ]
    }

    /// The names of the arguments a tool advertises. A call that carries any other is
    /// refused, as `additionalProperties: false` in every schema says it will be.
    public static func argumentNames(of tool: Tool) -> [String] {
        guard case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"]
        else { return [] }
        return Array(properties.keys)
    }

    // MARK: Bounds

    // Every size a tool enforces is here, and the schemas, the descriptions and the server
    // instructions quote these constants, so what is advertised cannot drift from what is
    // enforced. `BoundsTests` holds each one to the tool standard.

    /// How many tracks one `music_search` call reads before it stops. The text of a query
    /// is matched here, not by Music, so a search has to read rows to match them: one
    /// round trip per property per track. A listing does not: `music_list_tracks` and
    /// `music_get_playlist` read only the page they return.
    public static let scanCeiling = 2_000

    // Pages. Each maximum is a number of rows of ordinary width that fits
    // `ToolStandard.longestResult`, and each default makes a call with no argument about
    // `ToolStandard.usualPage` or less. A track row is three lines of labelled fields,
    // which is why its page is the smallest.
    public static let offsetRange = 0...10_000_000
    public static let trackLimitRange = 1...60
    public static let defaultTrackLimit = 15
    public static let playlistLimitRange = 1...200
    public static let defaultPlaylistLimit = 50

    /// How much of a comment a row shows. `music_get_track` shows the whole.
    public static let commentClipWidth = 80

    /// How much of each track's lyrics `music_get_track` shows when it is given several ids.
    /// One id reads them whole, through the window below.
    public static let lyricsClipWidth = 500

    /// The most ids one call takes. Each costs round trips to Music, and each is repeated
    /// in the result, so the count bounds both the time and the size of an answer.
    public static let trackIDsRange = 1...20
    public static let addedTracksRange = 1...100

    /// The window on one track's record. The maximum is half the longest result, so a
    /// window of ordinary text fits with room to spare; `ToolStandard.fitting` shrinks one
    /// whose characters take more UTF-16 units than that.
    public static let maxCharactersRange = 1...(ToolStandard.longestResult / 2)
    public static let defaultMaxCharacters = ToolStandard.usualPage

    // Filters and levels.
    public static let yearRange = 0...3000
    public static let playedCountRange = 0...1_000_000
    public static let ratingRange = 0...100
    public static let volumeRange = 0...100
    public static let longestPlaylistName = 255

    /// What narrows a search whose scan stopped early, as the notice names it.
    public static let searchNarrowing = "genre, year_from and year_to, or playlist_id"

    // MARK: Schema helpers

    private static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        schema["additionalProperties"] = .bool(false)
        return .object(schema)
    }

    /// `type` is always a single string, never `["string", "null"]`. Claude Desktop's
    /// schema sanitiser drops a property whose type is a union and hands the model a bare
    /// `{}` in its place; an array argument is then serialised to a string and rejected
    /// on arrival. Omitting a filter is how it is left unset — there is no null here.
    private static func string(_ description: String, longest: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": .string("string"), "description": .string(description)]
        if let longest { schema["maxLength"] = .int(longest) }
        return .object(schema)
    }

    /// A `default` is advertised only where omitting the argument really means that value.
    /// A filter has none: leaving it out means "either", and a default would read as a
    /// filter being applied.
    private static func boolean(_ description: String, default def: Bool? = nil) -> Value {
        var schema: [String: Value] = ["type": .string("boolean"), "description": .string(description)]
        if let def { schema["default"] = .bool(def) }
        return .object(schema)
    }

    private static func integer(
        _ description: String, range: ClosedRange<Int>, default def: Int? = nil
    ) -> Value {
        var schema: [String: Value] = [
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
        ]
        if let def { schema["default"] = .int(def) }
        return .object(schema)
    }

    private static func stringArray(_ description: String, count: ClosedRange<Int>) -> Value {
        .object([
            "type": .string("array"),
            "items": .object(["type": .string("string"), "minLength": .int(1)]),
            "minItems": .int(count.lowerBound), "maxItems": .int(count.upperBound),
            "description": .string(description),
        ])
    }

    private static func limit(_ things: String, range: ClosedRange<Int>, default def: Int) -> Value {
        integer("Maximum number of \(things) in one page.", range: range, default: def)
    }

    private static let offset = integer(
        """
        Number of rows to skip. A result that does not hold every row says, in its first \
        lines, the offset to pass for the next page.
        """, range: offsetRange, default: 0)

    private static let dateHelp = """
        Accepts 2026-08-12 (whole day), 2026-08-12T09:00 (local time), or \
        2026-08-12T09:00:00+02:00 (explicit offset).
        """

    private static let ratingHelp = """
        Music's own \(ratingRange.lowerBound)–\(ratingRange.upperBound) scale in steps of \
        \(ratingRange.upperBound / 5): one star is \(ratingRange.upperBound / 5), five stars \
        is \(ratingRange.upperBound). Unrated is \(ratingRange.lowerBound).
        """

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let write = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    // MARK: Reads

    static let status = Tool(
        name: statusName,
        title: "Music availability and settings",
        description: """
            Checks whether Music is running and whether this server may drive it. It reads \
            no tracks and never launches Music.

            Returns both states, exactly what to enable and where when control is missing, \
            and the bounds in force: how far a search scans, how many rows a page holds and \
            how long a call may take.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly)

    static let nowPlaying = Tool(
        name: nowPlayingName,
        title: "What is playing now",
        description: """
            Reads what Music is playing, without changing it.

            Returns the current track with its library row, how far into it playback has \
            reached, the player state, the volume and the playlist it comes from, or that \
            nothing is loaded. A comment is cut to \(commentClipWidth) characters.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly)

    static let search = Tool(
        name: searchName,
        title: "Search the library",
        description: """
            Finds tracks, albums, artists or playlists whose text matches a query, ignoring \
            case, in name, artist, album artist, album and composer. For tracks, albums and \
            artists it reads the first \(scanCeiling) tracks of the library, or of what \
            \(searchNarrowing) leave, which Music applies before the scan, and then stops. \
            Albums and artists are not objects in Music's dictionary: those two modes group \
            the matching track rows. Playlists are matched by name without reading any \
            track.

            Returns \(defaultTrackLimit) results to a page, with their ids. Tracks come as \
            full rows in library order, or in playlist order with 'playlist_id', with a \
            comment cut to \(commentClipWidth) characters. Albums and artists come with the \
            most tracks first, each with the count of the tracks this search read and \
            matched, not of the whole library, and matching tracks with no album or no \
            artist are counted apart. Playlists come in Music's own order.
            """,
        inputSchema: object(
            properties: [
                "query": string("Text to match. Case-insensitive, matched anywhere."),
                "type": .object([
                    "type": .string("string"),
                    "enum": .array(SearchType.allCases.map { .string($0.rawValue) }),
                    "default": .string(SearchType.tracks.rawValue),
                    "description": .string(
                        "What to look for. Defaults to tracks."),
                ]),
                "genre": string(
                    "Scan only tracks of this exact genre, as Music spells it. Case-insensitive. "
                        + "Not for type playlists."),
                "year_from": integer(
                    "Scan only tracks released in this year or later. Not for type playlists.",
                    range: yearRange),
                "year_to": integer(
                    "Scan only tracks released in this year or earlier. 0 finds tracks with no "
                        + "year. Not for type playlists.",
                    range: yearRange),
                "playlist_id": string(
                    "Scan only the tracks of one playlist, by the id music_list_playlists returned. "
                        + "Not for type playlists."),
                "limit": limit("rows", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["query"]),
        annotations: readOnly)

    static let tracks = Tool(
        name: tracksName,
        title: "List raw track rows",
        description: """
            Lists the tracks of the library, or of one playlist with 'playlist_id', as raw \
            rows with no analysis. Every filter mirrors a field Music stores, and they \
            combine with AND; 'from_date' and 'to_date' bound the date a track was added, \
            both included. Music applies the filters before anything is read, and there is \
            no sort argument. Only the rows of the page are read, one Apple event per field, \
            and each call reads the library again, so a track added or removed between two \
            calls shifts the pages.

            Returns \(defaultTrackLimit) rows to a page, in library order or playlist \
            order, each with play count and last played, skip count and last skipped, \
            rating, favourite and dislike flags, date added, genre, year, composer, \
            duration, album, artist, kind, size and cloud status, and a comment cut to \
            \(commentClipWidth) characters, without lyrics or sort name.
            """,
        inputSchema: object(properties: [
            "genre": string("Exact genre, as Music spells it. Case-insensitive."),
            "year_from": integer("Earliest release year, inclusive.", range: yearRange),
            "year_to": integer("Latest release year, inclusive.", range: yearRange),
            "from_date": string(
                "Only tracks added to the library on or after this date. Not with playlist_id. "
                    + dateHelp),
            "to_date": string(
                "Only tracks added to the library on or before this date; a day alone covers "
                    + "the whole of that day. Not with playlist_id. \(dateHelp)"),
            "played_count_from": integer("Played at least this many times.", range: playedCountRange),
            "played_count_to": integer(
                "Played at most this many times. 0 finds what was never played.",
                range: playedCountRange),
            "rating_from": integer("Rated at least this. \(ratingHelp)", range: ratingRange),
            "favorited": boolean(
                "true for favourites only, false for everything not favourited. Omit "
                    + "to ignore the flag."),
            "playlist_id": string(
                "Restrict to one playlist, by the id music_list_playlists returned. Omit to "
                    + "list the whole library. Not with from_date or to_date: inside a playlist "
                    + "Music's date added is the date added to that playlist."),
            "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
            "offset": offset,
        ]),
        annotations: readOnly)

    static let playlists = Tool(
        name: playlistsName,
        title: "List playlists",
        description: """
            Lists the playlists.

            Returns \(defaultPlaylistLimit) playlists to a page, in Music's own order, each \
            with its id, track count, total time and whether tracks can be appended to it: \
            smart, Genius, folder and library playlists are maintained by Music itself and \
            take none.
            """,
        inputSchema: object(properties: [
            "limit": limit("playlists", range: playlistLimitRange, default: defaultPlaylistLimit),
            "offset": offset,
        ]),
        annotations: readOnly)

    static let playlistGet = Tool(
        name: playlistGetName,
        title: "Read one playlist",
        description: """
            Reads one playlist by its id. Only the rows of the page are read.

            Returns its details and \(defaultTrackLimit) of its tracks to a page, in \
            playlist order, as the rows music_list_tracks returns, with a comment cut to \
            \(commentClipWidth) characters.
            """,
        inputSchema: object(
            properties: [
                "id": string("Playlist id returned by music_list_playlists."),
                "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["id"]),
        annotations: readOnly)

    static let trackGet = Tool(
        name: trackGetName,
        title: "Full track record",
        description: """
            Reads one track, or several, by their ids, which are Music's persistent ids and \
            cannot be typed by hand.

            Returns everything Music stores about each track, comment and lyrics included: \
            for one id in a window of \(defaultMaxCharacters) characters, for several with \
            the lyrics cut to \(lyricsClipWidth) characters and the comment to \
            \(commentClipWidth). An id the library no longer holds is named.

            Refuses more than \(trackIDsRange.upperBound) ids in one call.
            """,
        inputSchema: object(
            properties: [
                "ids": stringArray(
                    "Track ids. One returns the whole record; several return shortened lyrics.",
                    count: trackIDsRange),
                "character_offset": integer(
                    """
                    With one id: number of characters of the record to skip. A result that \
                    does not hold all of it says, in its first line, the value to pass for \
                    the rest.
                    """, range: offsetRange, default: 0),
                "max_characters": integer(
                    "With one id: the most characters of the record to return.",
                    range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["ids"]),
        annotations: readOnly)

    // MARK: Writes

    static let createPlaylist = Tool(
        name: createPlaylistName,
        title: "Create an empty playlist",
        description: """
            Creates one new, empty playlist in Music. It never replaces or empties an \
            existing playlist.

            Returns its id.

            Refuses a name that is already in use.
            """,
        inputSchema: object(
            properties: [
                "name": string(
                    "Name for the new playlist, at most \(longestPlaylistName) characters.",
                    longest: longestPlaylistName)
            ],
            required: ["name"]),
        annotations: write)

    static let addToPlaylist = Tool(
        name: addToPlaylistName,
        title: "Add tracks to a playlist",
        description: """
            Appends up to \(addedTracksRange.upperBound) tracks to one existing playlist. It \
            only adds: nothing in the playlist is removed, replaced or reordered, and a \
            track already there gains a second entry unless 'skip_duplicates' is true. \
            Nothing here can undo an addition, and a call that timed out may still have \
            gone through.

            Returns how many tracks went in and every id that did not, an id the library \
            does not resolve included.

            Refuses, before anything is added, every playlist Music maintains itself \
            (smart, Genius, folder, library and purchased) and more than \
            \(addedTracksRange.upperBound) ids in one call.
            """,
        inputSchema: object(
            properties: [
                "playlist_id": string("Playlist id returned by music_list_playlists."),
                "track_ids": stringArray(
                    "Track ids to append, in the order they should go in.", count: addedTracksRange),
                "skip_duplicates": boolean(
                    "true to leave out ids the playlist already holds, reporting them "
                        + "instead of appending them again. Also applies within one call, so "
                        + "the same id twice is added once. false appends everything given.",
                    default: false),
            ],
            required: ["playlist_id", "track_ids"]),
        annotations: write)

    static let control = Tool(
        name: controlName,
        title: "Control playback",
        description: """
            Changes what is playing on this Mac, at once and audibly to whoever is at the \
            machine: starts or pauses playback, skips to the next or the previous track, or \
            sets the system music volume. Calling it again does not undo it: "previous" \
            goes to the previous track of the playlist, not to what was playing before. It \
            changes nothing in the library and deletes nothing. A volume outside \
            \(volumeRange.lowerBound)–\(volumeRange.upperBound) is moved to the nearest \
            level.

            Returns the player state afterwards, and the level that was set when a volume \
            was moved.

            Refuses when Music is not running: this server does not launch it.
            """,
        inputSchema: object(
            properties: [
                "command": .object([
                    "type": .string("string"),
                    "enum": .array(PlaybackCommand.allCases.map { .string($0.rawValue) }),
                    "description": .string(
                        """
                        play resumes or starts the current track; pause stops it where it \
                        is; next and previous move within the current playlist; volume \
                        sets the level and needs the 'volume' argument.
                        """),
                ]),
                "volume": integer(
                    "Volume level. Only read when command is \"volume\".", range: volumeRange),
            ],
            required: ["command"]),
        annotations: write)
}
