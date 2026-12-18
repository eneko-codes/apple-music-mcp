import Foundation

public enum ToolCatalog {

    public static let statusName = "music_status"
    public static let playerGetName = "music_get_player"
    public static let searchName = "music_search"
    public static let tracksName = "music_list_tracks"
    public static let playlistsName = "music_list_playlists"
    public static let playlistGetName = "music_get_playlist"
    public static let trackGetName = "music_get_track"
    public static let airPlayListName = "music_list_airplay_devices"
    public static let eqListName = "music_list_eq_presets"
    public static let updatePlayerName = "music_update_player"
    public static let playName = "music_play"
    public static let controlName = "music_control"
    public static let updateTrackName = "music_update_track"
    public static let createPlaylistName = "music_create_playlist"
    public static let updatePlaylistName = "music_update_playlist"
    public static let addToPlaylistName = "music_add_to_playlist"
    public static let updateAirPlayName = "music_update_airplay_device"
    public static let updateEQName = "music_update_eq_preset"
    public static let downloadName = "music_download"
    public static let deleteTrackName = "music_delete_playlist_track"
    public static let deletePlaylistName = "music_delete_playlist"
    public static let sourcesName = "music_list_sources"
    public static let exportName = "music_export_playlist"
    public static let artworkListName = "music_list_artwork"
    public static let movePlaylistName = "music_move_playlist"
    public static let addFilesName = "music_add_files"
    public static let convertName = "music_convert_tracks"
    public static let refreshName = "music_refresh_tracks"
    public static let saveExportName = "music_save_playlist_export"
    public static let saveArtworkName = "music_save_artwork"
    public static let updateArtworkName = "music_update_artwork"
    public static let revealName = "music_reveal"
    public static let selectName = "music_select"
    public static let deleteLibraryTrackName = "music_delete_library_track"

    public static func all() -> [Tool] {
        [
            status, playerGet, search, tracks, playlists, playlistGet, trackGet, sources, airPlayList,
            eqList, artworkList, exportPlaylist, updatePlayer, play, control, updateTrack,
            createPlaylist, updatePlaylist, movePlaylist, addToPlaylist, addFiles, convertTracks,
            refreshTracks, updateAirPlay, updateEQ, download, updateArtwork, saveArtwork,
            saveExport, reveal, select, deleteTrack, deleteLibraryTrack, deletePlaylist,
        ]
    }

    public static func argumentNames(of tool: Tool) -> [String] {
        guard case .object(let schema) = tool.inputSchema,
            case .object(let properties)? = schema["properties"]
        else { return [] }
        return Array(properties.keys)
    }

    public static let offsetRange = 0...10_000_000
    public static let trackLimitRange = 1...60
    public static let defaultTrackLimit = 15
    public static let playlistLimitRange = 1...200
    public static let defaultPlaylistLimit = 50

    public static let commentClipWidth = 80

    public static let lyricsClipWidth = 500

    public static let trackIDsRange = 1...20
    public static let addedTracksRange = 1...100

    public static let maxCharactersRange = 1...(ToolStandard.longestResult / 2)
    public static let defaultMaxCharacters = ToolStandard.usualPage

    public static let yearRange = 0...3000
    public static let playedCountRange = 0...1_000_000
    public static let ratingRange = 0...100
    public static let volumeRange = 0...100
    public static let longestPlaylistName = 255
    public static let longestText = 10_000
    public static let previousValueWidth = longestText
    public static let previousValuesTotal = 2 * longestText
    public static let positionRange = 0.0...86_400.0
    public static let equalizerLevelRange = -12.0...12.0
    public static let equalizerBandRange = 1...10
    public static let deviceLimitRange = 1...100
    public static let defaultDeviceLimit = 50
    public static let presetLimitRange = 1...100
    public static let defaultPresetLimit = 20
    public static let sourceLimitRange = 1...100
    public static let defaultSourceLimit = 50
    public static let artworkIndexRange = 1...1000
    public static let artworkLimitRange = 1...100
    public static let defaultArtworkLimit = 25

    public static let longTextClipWidth = 300
    public static let textWidthRange = 1...(ToolStandard.longestResult / 2)
    public static let longestImageBytes = 50_000_000
    public static let addedFilesRange = 1...100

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

    private static func string(_ description: String, longest: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": .string("string"), "description": .string(description)]
        if let longest { schema["maxLength"] = .int(longest) }
        return .object(schema)
    }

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

    private static func hints(
        readOnly: Bool = false, destructive: Bool = false, idempotent: Bool, openWorld: Bool = false
    ) -> Tool.Annotations {
        Tool.Annotations(
            readOnlyHint: readOnly, destructiveHint: destructive, idempotentHint: idempotent,
            openWorldHint: openWorld)
    }

    private static let readOnly = hints(readOnly: true, idempotent: true)
    private static let write = hints(idempotent: false)
    private static let settingChange = hints(idempotent: true)
    private static let organise = hints(idempotent: true)
    private static let onScreen = hints(idempotent: true)
    private static let playback = hints(idempotent: false, openWorld: true)
    private static let downloading = hints(idempotent: true, openWorld: true)
    private static let replacement = hints(destructive: true, idempotent: true)

    private static func replacementConfirmed(idempotent: Bool) -> Tool.Annotations {
        hints(destructive: true, idempotent: idempotent)
    }

    private static func deletion(idempotent: Bool) -> Tool.Annotations {
        hints(destructive: true, idempotent: idempotent)
    }

    private static func schema(for property: WritableProperty) -> Value {
        switch property.kind {
        case .text:
            var schema = string(property.summary, longest: longestText).objectValue ?? [:]
            if !property.examples.isEmpty { schema["examples"] = .array(property.examples.map { .string($0) }) }
            return .object(schema)
        case .integer(let range): return integer(property.summary, range: range)
        case .real(let range):
            return .object([
                "type": .string("number"), "minimum": .double(range.lowerBound),
                "maximum": .double(range.upperBound), "description": .string(property.summary),
            ])
        case .boolean: return boolean(property.summary)
        case .date: return string(property.summary + " " + dateHelp)
        case .choice(let names):
            return .object([
                "type": .string("string"), "enum": .array(names.map { .string($0) }),
                "description": .string(property.summary),
            ])
        }
    }

    private static func properties(of table: [WritableProperty]) -> [String: Value] {
        Dictionary(uniqueKeysWithValues: table.map { ($0.argument, schema(for: $0)) })
    }

    private static func choice(_ description: String, _ names: [String]) -> Value {
        .object([
            "type": .string("string"), "enum": .array(names.map { .string($0) }),
            "description": .string(description),
        ])
    }

    private static let itemArguments: [String: Value] = [
        "track_id": string("Track id returned by music_search or music_list_tracks."),
        "playlist_id": string("Playlist id returned by music_list_playlists."),
    ]

    private static let playerFields = """
        the state (playing, paused, stopped, fast forwarding or rewinding) with the current track's name (title — artist), then position and length (m:ss), volume (\(volumeRange.lowerBound)–\(volumeRange.upperBound)), mute, shuffle with its mode, repeat, equaliser and AirPlay switches, the current playlist's name, the stream title and URL, Music's version, a line saying Music offers no play queue, and the current track as a row (id, genre, length, played and last played, skipped and last skipped, rating, flags, album, year and more)
        """

    private static let trackRowFields = """
        each as a numbered line with the track's name (title — artist) followed by labelled fields: id, genre, length (m:ss), played (count) and last_played, skipped (count) and last_skipped, rating (\(ratingRange.lowerBound)–\(ratingRange.upperBound)), favourite and disliked flags, album, year, added (date added), album_artist, track and disc numbers, composer, bpm, compilation flag, kind, size in MB, cloud status, and comment cut to \(commentClipWidth) characters. Dates are YYYY-MM-DD in this Mac's time zone
        """

    private static func confirm(_ what: String) -> Value {
        .object([
            "type": .string("boolean"),
            "description": .string(
                "Must be true. Permanently removes \(what); nothing here can bring it back."),
        ])
    }

    private static func confirmReplacement(_ what: String) -> Value {
        .object([
            "type": .string("boolean"),
            "description": .string("Must be true. This call \(what); what is replaced is not kept."),
        ])
    }

    private static func expectedName(_ kind: String, example: String, tool: String) -> Value {
        string(
            "The name the caller believes the \(kind) has, as \(tool) shows it, for example '\(example)'. The call reads the present name first and changes nothing when it differs; letter case and surrounding spaces are ignored.")
    }

    static let status = Tool(
        name: statusName,
        title: "Music availability and settings",
        description: """
            Checks whether Music is installed and running and whether this server may send it Apple events. It sends no Apple event, asks macOS for no permission and never launches Music.

            Returns the state of Music (RUNNING with automation permitted, NOT INSTALLED, NOT RUNNING, DENIED or not requested yet), then labelled lines: the binary's path, the target application's bundle identifier, the process id, the page sizes and the time limit of a call in force, the folders files are read from and where files are saved, and, when something is missing, exactly what to enable and where.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "application")

    static let playerGet = Tool(
        name: playerGetName,
        title: "Player state",
        description: """
            Reads Music's player: nothing changes.

            Returns \(playerFields), cut to \(longTextClipWidth) characters by default; when nothing is loaded, it says so and gives the player state.
            """,
        inputSchema: object(properties: [
            "text_width": integer(
                "The most characters of the stream title and of the stream URL to show.",
                range: textWidthRange, default: longTextClipWidth)
        ]),
        annotations: readOnly, effect: .read, on: "player")

    static let search = Tool(
        name: searchName,
        title: "Search tracks",
        description: """
            Searches the tracks of the library, or of one playlist, with Music's own search, the same as typing the text into Music's search field. Nothing changes.

            Returns \(defaultTrackLimit) tracks to a page, in the order Music found them, \(trackRowFields).
            """,
        inputSchema: object(
            properties: [
                "query": string("Text to search for, as typed into Music's search field."),
                "playlist_id": string(
                    "Search only this playlist, by the id music_list_playlists returned. "
                        + "Omit to search the whole library."),
                "only": choice(
                    "The text fields to search; all text fields when omitted.",
                    PropertyTable.searchAreas),
                "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["query"]),
        annotations: readOnly, effect: .read, on: "track")

    static let tracks = Tool(
        name: tracksName,
        title: "List raw track rows",
        description: """
            Lists the tracks of the library, or of one playlist, as raw rows with no analysis. Every filter mirrors a field Music stores, and they combine with AND; Music applies them before anything is read. There is no sort argument. Nothing changes.

            Returns \(defaultTrackLimit) rows to a page, in library order or playlist order, \(trackRowFields).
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
        annotations: readOnly, effect: .read, on: "track")

    static let playlists = Tool(
        name: playlistsName,
        title: "List playlists",
        description: """
            Lists the playlists, folder playlists included. Nothing changes.

            Returns \(defaultPlaylistLimit) playlists to a page, in Music's own order, each as its name, then its track count, total time (m:ss), what it is (smart, Genius, folder, library or accepts tracks) and its id. Smart, Genius, folder and library playlists are maintained by Music itself and take no added tracks.
            """,
        inputSchema: object(properties: [
            "limit": limit("playlists", range: playlistLimitRange, default: defaultPlaylistLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let playlistGet = Tool(
        name: playlistGetName,
        title: "Read one playlist",
        description: """
            Reads one playlist and a page of its tracks. Nothing changes.

            Returns the playlist's name, then labelled lines: id, track count, total time, kind, description (cut to \(longTextClipWidth) characters by default), parent folder's name, flags (favourite, disliked, shared, hidden), size, any property Music refused to read, and whether music_add_to_playlist accepts it; then \(defaultTrackLimit) of its tracks to a page, in playlist order, \(trackRowFields).
            """,
        inputSchema: object(
            properties: [
                "id": string("Playlist id returned by music_list_playlists."),
                "text_width": integer(
                    "The most characters of the description to show.",
                    range: textWidthRange, default: longTextClipWidth),
                "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let trackGet = Tool(
        name: trackGetName,
        title: "Full track record",
        description: """
            Reads one track, or several, by their ids. Nothing changes.

            Returns for each track its name (title — artist), then labelled lines: id, artist, album artist, album, composer, genre, year, length, bpm, track and disc numbers, played count and last played, skipped count and last skipped, rating (0–100), favourite, disliked and compilation flags, date added, kind, size, cloud status, sort name, comment, every other property Music stores that has a value, any property Music refused to read, and the lyrics. For one id the record comes in a window of \(defaultMaxCharacters) characters; for several the lyrics are cut to \(lyricsClipWidth) characters and the comment to \(commentClipWidth). An id the library no longer holds is named.
            """,
        inputSchema: object(
            properties: [
                "ids": stringArray(
                    "Track ids returned by music_search or music_list_tracks. One returns the whole record; several return shortened lyrics.",
                    count: trackIDsRange),
                "character_offset": integer(
                    "With one id: number of characters of the record to skip.",
                    range: offsetRange, default: 0),
                "max_characters": integer(
                    "With one id: the most characters of the record to return.",
                    range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["ids"]),
        annotations: readOnly, effect: .read, on: "track")

    static let airPlayList = Tool(
        name: airPlayListName,
        title: "List AirPlay devices",
        description: """
            Lists the AirPlay devices Music knows. Nothing changes.

            Returns \(defaultDeviceLimit) devices to a page, in Music's own order, each as its name, then its kind, whether it is selected, active (being played to) and available, whether it supports audio and video, whether it is password protected, its sound volume (\(volumeRange.lowerBound)–\(volumeRange.upperBound)) and its network address.
            """,
        inputSchema: object(properties: [
            "limit": limit("devices", range: deviceLimitRange, default: defaultDeviceLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "AirPlay device")

    static let eqList = Tool(
        name: eqListName,
        title: "List equaliser presets",
        description: """
            Lists Music's equaliser presets. Nothing changes.

            Returns \(defaultPresetLimit) presets to a page, in Music's own order, each as its name, then whether it is modifiable or built in, its preamp and its ten band levels in dB (32 Hz to 16 kHz), each \(equalizerLevelRange.lowerBound) to \(equalizerLevelRange.upperBound).
            """,
        inputSchema: object(properties: [
            "limit": limit("presets", range: presetLimitRange, default: defaultPresetLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "equaliser preset")

    static let sources = Tool(
        name: sourcesName,
        title: "List sources",
        description: """
            Lists Music's sources: the library, discs, shared libraries and other places tracks live. Nothing changes.

            Returns \(defaultSourceLimit) sources to a page, in Music's own order, each as its name, then its kind, its capacity and free space in MB when it has a fixed size, and its id.
            """,
        inputSchema: object(properties: [
            "limit": limit("sources", range: sourceLimitRange, default: defaultSourceLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "source")

    static let artworkList = Tool(
        name: artworkListName,
        title: "List artwork",
        description: """
            Lists the artwork of one track or one playlist. Nothing changes.

            Returns the name of the track or playlist, then \(defaultArtworkLimit) pieces to a page, in Music's order, each as its index (counted from 1), kind code, size in bytes, whether Music downloaded it and its description.
            """,
        inputSchema: object(
            properties: itemArguments.merging([
                "limit": limit("pieces of artwork", range: artworkLimitRange, default: defaultArtworkLimit),
                "offset": offset,
            ]) { first, _ in first }),
        annotations: readOnly, effect: .read, on: "artwork")

    static let exportPlaylist = Tool(
        name: exportName,
        title: "Export a playlist as text",
        description: """
            Asks Music to export one playlist and returns the exported text, as the file Music would write. Nothing is written to disk and nothing in Music changes.

            Returns the playlist's name and the text in a window of \(defaultMaxCharacters) characters.
            """,
        inputSchema: object(
            properties: [
                "id": string("Playlist id returned by music_list_playlists."),
                "format": choice(
                    "The export format; Music's own default when omitted.",
                    PropertyTable.exportFormats),
                "character_offset": integer(
                    "Number of characters of the export to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "The most characters of the export to return.",
                    range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let updatePlayer = Tool(
        name: updatePlayerName,
        title: "Change player settings",
        description: """
            Sets the player settings given, at once and audibly to whoever is at the Mac: the position within the current track, the sound volume, mute, shuffle and its mode, repeat and the equaliser switch. Settings not given are untouched and nothing in the library changes.

            Returns \(playerFields), as it is after the change, and names any setting Music did not keep.

            Refuses a call with no setting.
            """,
        inputSchema: object(properties: [
            "player_position": .object([
                "type": .string("number"),
                "minimum": .double(positionRange.lowerBound),
                "maximum": .double(positionRange.upperBound),
                "description": .string(
                    "Seconds into the current track to move to."),
            ]),
            "sound_volume": integer("Output volume.", range: volumeRange),
            "mute": boolean("true to mute the sound output, false to unmute."),
            "shuffle_enabled": boolean("true to play songs in random order."),
            "shuffle_mode": choice("What shuffle shuffles.", PropertyTable.shuffleModes),
            "song_repeat": choice("The repeat mode. Music ignores a new one while nothing is loaded.", PropertyTable.songRepeats),
            "eq_enabled": boolean("true to switch the equaliser on."),
        ]),
        annotations: settingChange, effect: .update, on: "player")

    static let play = Tool(
        name: playName,
        title: "Play",
        description: """
            Starts playback at once, audibly to whoever is at the Mac: the current track when no id is given, otherwise the track or the playlist given, from its start. With once=true the track plays once and then stops. Music fetches a cloud or stream track from Apple's servers. Nothing in the library changes.

            Returns \(playerFields), read once Music has settled, or says that it had not.

            Refuses both ids together.
            """,
        inputSchema: object(properties: [
            "track_id": string("Track id returned by music_search or music_list_tracks."),
            "playlist_id": string("Playlist id returned by music_list_playlists."),
            "once": boolean(
                "true to play the track once and then stop; false lets playback go on.",
                default: false),
        ]),
        annotations: playback, effect: .update, on: "player",
        unconfirmedBecause:
            "Plays what the person asked for from their own library; the sound is the point of the call, stopping it is music_control with stop, and nothing in the library changes.")

    static let control = Tool(
        name: controlName,
        title: "Control playback",
        description: """
            Sends one transport command to Music at once, audibly to whoever is at the Mac. pause, playpause, stop and resume change the state; next_track and previous_track move within the current playlist; back_track goes to the start of the current track, or to the previous one when already at the start; fast_forward and rewind skip within the playing track until resume. Calling it again does not undo it. Nothing in the library changes.

            Returns \(playerFields), read once Music has settled, or says that it had not.
            """,
        inputSchema: object(
            properties: [
                "command": .object([
                    "type": .string("string"),
                    "enum": .array(PlaybackCommand.allCases.map { .string($0.rawValue) }),
                    "description": .string("The transport command to send."),
                ])
            ],
            required: ["command"]),
        annotations: write, effect: .update, on: "player")

    static let updateTrack = Tool(
        name: updateTrackName,
        title: "Edit a track's properties",
        description: """
            Sets the properties given on one library track, in Music's library only: the audio file is not modified. Each value replaces the old one, an empty text clears a text property, and a URL track's address can point it at any URL. Properties not given are untouched. The receipt gives each previous value, which is the way back; an edit whose previous values would exceed \(previousValueWidth) characters each or \(previousValuesTotal) together is refused before anything changes.

            Returns the track's name and record as now stored (in a window of \(defaultMaxCharacters) characters), then each property changed with its previous value, and names any property Music did not keep after reading it back.

            Refuses a call with no property, and an id the library no longer holds.
            """,
        inputSchema: object(
            properties: properties(of: PropertyTable.track).merging([
                "id": string("Track id returned by music_search or music_list_tracks.")
            ]) { first, _ in first },
            required: ["id"]),
        annotations: replacement, effect: .update, on: "track",
        unconfirmedBecause:
            "An ordinary edit of tags the person asked for in words: the receipt gives each previous value, so it can be undone, and the audio file is untouched.")

    static let createPlaylist = Tool(
        name: createPlaylistName,
        title: "Create an empty playlist",
        description: """
            Creates one new, empty playlist of tracks, or folder playlist, in Music. A name already in use is not refused: Music then holds two playlists of that name. Deleting the playlist undoes it.

            Returns the new playlist's name and id.
            """,
        inputSchema: object(
            properties: [
                "name": string(
                    "Name for the new playlist, at most \(longestPlaylistName) characters.",
                    longest: longestPlaylistName),
                "folder": boolean(
                    "true to create a folder playlist, which holds other playlists; false for "
                        + "a playlist of tracks.", default: false),
            ],
            required: ["name"]),
        annotations: write, effect: .create, on: "playlist")

    static let updatePlaylist = Tool(
        name: updatePlaylistName,
        title: "Edit a playlist's properties",
        description: """
            Sets the properties given on one playlist a person made, a smart playlist or a folder playlist included. Each value replaces the old one and the receipt gives each previous value, which is the way back; an edit whose previous values would exceed \(previousValueWidth) characters each or \(previousValuesTotal) together is refused before anything changes.

            Returns the playlist's name and the properties as now stored, then each property changed with its previous value, and names any property Music did not keep after reading it back.

            Refuses the library, Genius and purchased playlists and the other playlists Music maintains itself, and a call with no property.
            """,
        inputSchema: object(
            properties: properties(of: PropertyTable.playlist).merging([
                "id": string("Playlist id returned by music_list_playlists."),
                "name": string(
                    "New name, at most \(longestPlaylistName) characters.",
                    longest: longestPlaylistName),
            ]) { _, override in override },
            required: ["id"]),
        annotations: replacement, effect: .update, on: "playlist",
        unconfirmedBecause:
            "An ordinary edit of a playlist's name or description the person asked for in words: the receipt gives each previous value, so it can be undone.")

    static let movePlaylist = Tool(
        name: movePlaylistName,
        title: "Move a playlist into a folder",
        description: """
            Moves one playlist a person made into a folder playlist, out of wherever it was. Moving it back is moving it into another folder.

            Returns the playlist's name and id, the folder's name and id it now sits in, and the folder it was in.

            Refuses a destination that is not a folder playlist, and playlists Music maintains itself.
            """,
        inputSchema: object(
            properties: [
                "id": string("Id of the playlist to move, returned by music_list_playlists."),
                "folder_id": string(
                    "Id of the folder playlist to move it into, returned by music_list_playlists."),
                "expected_name": expectedName(
                    "playlist to move", example: "Road Trip", tool: "music_list_playlists"),
            ],
            required: ["id", "folder_id", "expected_name"]),
        annotations: organise, effect: .update, on: "playlist")

    static let addToPlaylist = Tool(
        name: addToPlaylistName,
        title: "Add tracks to a playlist",
        description: """
            Appends up to \(addedTracksRange.upperBound) tracks to one existing playlist. It only adds: nothing in the playlist is removed, replaced or reordered, and a track already there gains a second entry, and an entry added can be removed again one at a time. A call that timed out may still have gone through.

            Returns the playlist's name and id, how many tracks went in with each track's name and id, and every id that did not go in (one the library does not resolve, or one Music did not confirm).

            Refuses, before anything is added, every playlist Music maintains itself (smart, Genius, folder, library and purchased).
            """,
        inputSchema: object(
            properties: [
                "playlist_id": string("Playlist id returned by music_list_playlists."),
                "track_ids": stringArray(
                    "Track ids returned by music_search or music_list_tracks, to append in the order given.",
                    count: addedTracksRange),
            ],
            required: ["playlist_id", "track_ids"]),
        annotations: write, effect: .update, on: "playlist")

    static let addFiles = Tool(
        name: addFilesName,
        title: "Add audio files to the library",
        description: """
            Asks Music to import up to \(addedFilesRange.upperBound) audio files, which must lie in ~/Downloads or ~/Music, into the library, and into a playlist when one is given. Music may copy the files into its own folder, depending on its settings. A file already in the library is imported again. Nothing here removes an import.

            Returns how many tracks Music created, each with its name (title — artist) and id, and the playlist's name and id when one was given.

            Refuses a path outside ~/Downloads and ~/Music before sending anything to Music, and a playlist Music maintains itself.
            """,
        inputSchema: object(
            properties: [
                "paths": stringArray(
                    "Absolute paths of the audio files, or paths starting with ~, such as ~/Downloads/example.m4a.",
                    count: addedFilesRange),
                "playlist_id": string(
                    "Playlist to add the new tracks to, by the id music_list_playlists returned."),
            ],
            required: ["paths"]),
        annotations: write, effect: .create, on: "track")

    static let convertTracks = Tool(
        name: convertName,
        title: "Convert tracks",
        description: """
            Asks Music to convert up to \(trackIDsRange.upperBound) library tracks with its current encoder. It adds new tracks, and new files on disk, to the library; the originals stay. Nothing here removes the converted copies.

            Returns how many tracks Music created, each with its name (title — artist) and id, and every id the library does not hold.
            """,
        inputSchema: object(
            properties: [
                "ids": stringArray(
                    "Track ids returned by music_search or music_list_tracks.", count: trackIDsRange)
            ],
            required: ["ids"]),
        annotations: write, effect: .create, on: "track")

    static let refreshTracks = Tool(
        name: refreshName,
        title: "Refresh tracks from their files",
        description: """
            Asks Music to re-read the tags of up to \(trackIDsRange.upperBound) file tracks from their files. The values the library held for them, edits made with music_update_track included, are replaced by what the files hold and are not kept.

            Returns the tracks refreshed, each with its name (title — artist) and id, the ids Music did not confirm and every id the library does not hold.
            """,
        inputSchema: object(
            properties: [
                "ids": stringArray(
                    "Track ids returned by music_search or music_list_tracks.", count: trackIDsRange),
                "confirm": confirmReplacement("replaces the library's tags of these tracks with those of their files"),
            ],
            required: ["ids", "confirm"]),
        annotations: replacementConfirmed(idempotent: true), effect: .update, on: "track")

    static let updateAirPlay = Tool(
        name: updateAirPlayName,
        title: "Change an AirPlay device",
        description: """
            Selects or deselects one AirPlay device for output and sets its own volume, at once and audibly. It sets only the arguments given.

            Returns the device as it is after the change: its name, kind, whether it is selected, active and available, audio and video support, password protection, sound volume and network address, and names any setting Music did not keep.

            Refuses a name that no device or more than one device carries, and a call with nothing to set.
            """,
        inputSchema: object(
            properties: [
                "name": string("Name of the device, as music_list_airplay_devices lists it."),
                "selected": boolean("true to play to the device, false to stop."),
                "sound_volume": integer("The device's output volume.", range: volumeRange),
            ],
            required: ["name"]),
        annotations: settingChange, effect: .update, on: "AirPlay device")

    static let updateEQ = Tool(
        name: updateEQName,
        title: "Edit an equaliser preset",
        description: """
            Sets the preamp and the band levels given on one modifiable equaliser preset. Levels not given are untouched, and the receipt gives each previous level, which is the way back.

            Returns the preset as it is after the change: its name, preamp and ten band levels in dB, then each level changed with its previous value, and names any level Music did not keep.

            Refuses a built-in preset, a name that no preset or more than one carries, and a call with no level.
            """,
        inputSchema: object(
            properties: [
                "name": string("Name of the preset, as music_list_eq_presets lists it."),
                "preamp": equalizerLevel("Preamp level in dB."),
                "band_1": equalizerLevel("32 Hz band level in dB."),
                "band_2": equalizerLevel("64 Hz band level in dB."),
                "band_3": equalizerLevel("125 Hz band level in dB."),
                "band_4": equalizerLevel("250 Hz band level in dB."),
                "band_5": equalizerLevel("500 Hz band level in dB."),
                "band_6": equalizerLevel("1 kHz band level in dB."),
                "band_7": equalizerLevel("2 kHz band level in dB."),
                "band_8": equalizerLevel("4 kHz band level in dB."),
                "band_9": equalizerLevel("8 kHz band level in dB."),
                "band_10": equalizerLevel("16 kHz band level in dB."),
            ],
            required: ["name"]),
        annotations: replacement, effect: .update, on: "equaliser preset",
        unconfirmedBecause:
            "An ordinary edit of equaliser levels the person asked for in words: the receipt gives each previous level, so it can be undone.")

    private static func equalizerLevel(_ description: String) -> Value {
        .object([
            "type": .string("number"),
            "minimum": .double(equalizerLevelRange.lowerBound),
            "maximum": .double(equalizerLevelRange.upperBound),
            "description": .string(description),
        ])
    }

    static let download = Tool(
        name: downloadName,
        title: "Download a cloud track or playlist",
        description: """
            Asks Music to download a cloud track, or the cloud tracks of a playlist, from Apple's servers to this Mac. It adds files to the library on disk and returns once Music has accepted the request; the download goes on in Music. Nothing here removes a downloaded file.

            Returns the name (title — artist, or the playlist's name) and id of what was asked for, and that Music accepted the request.

            Refuses both ids together, or neither.
            """,
        inputSchema: object(properties: [
            "track_id": string("Track id returned by music_search or music_list_tracks."),
            "playlist_id": string("Playlist id returned by music_list_playlists."),
        ]),
        annotations: downloading, effect: .create, on: "track",
        unconfirmedBecause:
            "Downloads only tracks of the person's own library, which they already own or subscribe to; the request adds files and removes nothing.")

    static let updateArtwork = Tool(
        name: updateArtworkName,
        title: "Set artwork from an image file",
        description: """
            Reads one image file, which must lie in ~/Downloads or ~/Music, and sets it as the artwork of a track or a playlist: it replaces the piece at 'index', or is added as a new piece when no index is given. A replaced image is not kept.

            Returns the name and id of the track or playlist, whether a piece was replaced or added, and how many pieces it holds afterwards, and names the artwork if Music did not keep it.

            Refuses a file outside ~/Downloads and ~/Music before sending anything to Music, a file larger than \(longestImageBytes) bytes, both ids together or neither, and an index the item does not hold.
            """,
        inputSchema: object(
            properties: itemArguments.merging([
                "path": string(
                    "Absolute path of the image file, or one starting with ~, such as ~/Downloads/cover.png."),
                "index": integer(
                    "Index of the artwork to replace, counted from 1 as music_list_artwork shows it. Omit to add a new piece.",
                    range: artworkIndexRange),
                "confirm": confirmReplacement("replaces an artwork piece, or adds one, with the image file"),
            ]) { first, _ in first },
            required: ["path", "confirm"]),
        annotations: replacementConfirmed(idempotent: false), effect: .update, on: "artwork")

    static let saveArtwork = Tool(
        name: saveArtworkName,
        title: "Save artwork to Downloads",
        description: """
            Writes one piece of artwork of a track or a playlist as a new file directly in ~/Downloads, named after the item and the index. A name already taken gets a number, and no file is ever overwritten. Nothing in Music changes.

            Returns the name and id of the track or playlist, the path written and its size in bytes.

            Refuses both ids together or neither, and an index the item does not hold.
            """,
        inputSchema: object(
            properties: itemArguments.merging([
                "index": integer(
                    "Index of the artwork, counted from 1 as music_list_artwork shows it.",
                    range: artworkIndexRange, default: 1)
            ]) { first, _ in first }),
        annotations: write, effect: .create, on: "file")

    static let saveExport = Tool(
        name: saveExportName,
        title: "Save a playlist export to Downloads",
        description: """
            Asks Music to export one playlist and writes the text as a new file directly in ~/Downloads, named after the playlist. A name already taken gets a number, and no file is ever overwritten. Nothing in Music changes.

            Returns the playlist's name and id, the path written and the number of characters saved.
            """,
        inputSchema: object(
            properties: [
                "id": string("Playlist id returned by music_list_playlists."),
                "format": choice(
                    "The export format; Music's own default when omitted.",
                    PropertyTable.exportFormats),
            ],
            required: ["id"]),
        annotations: write, effect: .create, on: "file")

    static let reveal = Tool(
        name: revealName,
        title: "Reveal in Music",
        description: """
            Shows a track or a playlist in Music's window, bringing it into view and selecting it, which changes what is on the person's screen. Nothing in the library changes.

            Returns the name and id of what was revealed.

            Refuses both ids together or neither.
            """,
        inputSchema: object(properties: itemArguments),
        annotations: onScreen, effect: .update, on: "Music window")

    static let select = Tool(
        name: selectName,
        title: "Select in Music",
        description: """
            Selects a track or a playlist in Music's front window, which changes what is on the person's screen. Nothing in the library changes.

            Returns the name and id of what was selected.

            Refuses both ids together or neither.
            """,
        inputSchema: object(properties: itemArguments),
        annotations: onScreen, effect: .update, on: "Music window")

    static let deleteTrack = Tool(
        name: deleteTrackName,
        title: "Remove a track from a playlist",
        description: """
            Removes one entry of a track from one playlist a person made, and nothing else: the track is never removed from the library, and it stays in every other playlist. A track entered twice loses one entry. Nothing here can put the entry back.

            Returns the track's name and id, the playlist's name and id and how many entries of that track remain in it.

            Refuses a name that differs from the present one, without confirm=true, and every playlist Music maintains itself, the library among them.
            """,
        inputSchema: object(
            properties: [
                "id": string("Track id returned by music_get_playlist."),
                "playlist_id": string("Playlist id returned by music_list_playlists."),
                "expected_names": .object([
                    "type": .string("array"),
                    "items": .object(["type": .string("string"), "minLength": .int(1)]),
                    "minItems": .int(2), "maxItems": .int(2),
                    "description": .string(
                        "Exactly two names, in this order: the track's name as every result shows it (title, then ' — ' and the artist), then the playlist's name; for example [\"Low Tide — Invented Band\", \"Road Trip\"]. The call reads both present names first and changes nothing when either differs; letter case and surrounding spaces are ignored."
                    ),
                ]),
                "confirm": confirm("one entry of the track from the playlist"),
            ],
            required: ["id", "playlist_id", "expected_names", "confirm"]),
        annotations: deletion(idempotent: false), effect: .delete, on: "playlist entry")

    static let deleteLibraryTrack = Tool(
        name: deleteLibraryTrackName,
        title: "Delete a track from the library",
        description: """
            Removes one track from Music's library itself, and so from every playlist it is in, which removing one entry from a single playlist never does. What Music does with the audio file depends on its own settings and the kind of track. Nothing here can bring it back.

            Returns the name (title — artist) and id of what was removed.

            Refuses a name that differs from the present one and a call without confirm=true.
            """,
        inputSchema: object(
            properties: [
                "id": string("Track id returned by music_search or music_list_tracks."),
                "expected_name": expectedName(
                    "track to delete", example: "Low Tide — Invented Band", tool: "music_search"),
                "confirm": confirm("the track from the library"),
            ],
            required: ["id", "expected_name", "confirm"]),
        annotations: deletion(idempotent: true), effect: .delete, on: "track")

    static let deletePlaylist = Tool(
        name: deletePlaylistName,
        title: "Delete a playlist",
        description: """
            Deletes one playlist a person made, with its order. The tracks stay in the library. Nothing here can bring it back.

            Returns the name and id of what was deleted and how many tracks it held.

            Refuses a name that differs from the present one, a call without confirm=true, the library, Genius, purchased and the other playlists Music maintains itself, and a folder playlist that holds playlists: only an empty folder is deleted.
            """,
        inputSchema: object(
            properties: [
                "id": string("Playlist id returned by music_list_playlists."),
                "expected_name": expectedName(
                    "playlist to delete", example: "Road Trip", tool: "music_list_playlists"),
                "confirm": confirm("the playlist"),
            ],
            required: ["id", "expected_name", "confirm"]),
        annotations: deletion(idempotent: true), effect: .delete, on: "playlist")
}
