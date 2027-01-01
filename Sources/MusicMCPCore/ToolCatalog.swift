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
    public static let renameTrackName = "music_rename_track"
    public static let renamePlaylistName = "music_rename_playlist"

    public static func all() -> [Tool] {
        [
            ChosenFolders.tool(prefix: "music"),
            status, playerGet, search, tracks, playlists, playlistGet, trackGet, sources, airPlayList,
            eqList, artworkList, exportPlaylist, updatePlayer, play, control, updateTrack,
            createPlaylist, updatePlaylist, renameTrack, renamePlaylist, movePlaylist, addToPlaylist, addFiles, convertTracks,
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
        integer("Number of \(things) to list.", range: range, default: def)
    }

    private static let offset = integer("Rows to skip.", range: offsetRange, default: 0)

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
            return string(property.summary, longest: longestText)
        case .integer(let range): return integer(property.summary, range: range)
        case .real(let range):
            return .object([
                "type": .string("number"), "minimum": .double(range.lowerBound),
                "maximum": .double(range.upperBound), "description": .string(property.summary),
            ])
        case .boolean: return boolean(property.summary)
        case .date: return string(property.summary)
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
        "track_id": string("Track to act on."),
        "playlist_id": string("Playlist to act on."),
    ]

    private static let confirm: Value = .object([
        "type": .string("boolean"),
        "description": .string("true acknowledges that the change is permanent."),
    ])

    private static let confirmReplacement: Value = .object([
        "type": .string("boolean"),
        "description": .string("true acknowledges that what is replaced is not kept."),
    ])

    private static func expectedName(_ kind: String) -> Value {
        string("Present name of the \(kind), as a listing shows it.")
    }

    private static let renameHints = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)

    private static let editableTrackProperties = PropertyTable.track.filter { $0.argument != "name" }
    private static let editablePlaylistProperties = PropertyTable.playlist.filter { $0.argument != "name" }

    static let status = Tool(
        name: statusName,
        title: "Music availability and settings",
        description: "Checks whether Music is installed, running and reachable by this server.",
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "application")

    static let playerGet = Tool(
        name: playerGetName,
        title: "Player state",
        description: "Reads the state of Music's player and its current track.",
        inputSchema: object(properties: [
            "text_width": integer(
                "Characters of the stream title and of the stream URL to show.",
                range: textWidthRange, default: longTextClipWidth)
        ]),
        annotations: readOnly, effect: .read, on: "player")

    static let search = Tool(
        name: searchName,
        title: "Search tracks",
        description: "Searches the library, or one playlist, for tracks matching text.",
        inputSchema: object(
            properties: [
                "query": string("Text to search for."),
                "playlist_id": string("Playlist to search; omitted, the whole library."),
                "only": choice(
                    "Text fields to search; omitted, all.",
                    PropertyTable.searchAreas),
                "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["query"]),
        annotations: readOnly, effect: .read, on: "track")

    static let tracks = Tool(
        name: tracksName,
        title: "List raw track rows",
        description: "Lists tracks of the library or one playlist, filtered by genre, year, date added, play count, rating or favourite.",
        inputSchema: object(properties: [
            "genre": string("Genre to match."),
            "year_from": integer("Earliest release year.", range: yearRange),
            "year_to": integer("Latest release year.", range: yearRange),
            "from_date": string("Earliest date a track was added to the library."),
            "to_date": string("Latest date a track was added to the library; a day alone covers the whole day."),
            "played_count_from": integer("Fewest plays.", range: playedCountRange),
            "played_count_to": integer("Most plays; 0 finds unplayed tracks.", range: playedCountRange),
            "rating_from": integer("Lowest rating; one star is 20.", range: ratingRange),
            "favorited": boolean("true for favourites only, false for the rest; omitted, either."),
            "playlist_id": string("Playlist to list; omitted, the whole library."),
            "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "track")

    static let playlists = Tool(
        name: playlistsName,
        title: "List playlists",
        description: "Lists the playlists, folder playlists included.",
        inputSchema: object(properties: [
            "limit": limit("playlists", range: playlistLimitRange, default: defaultPlaylistLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let playlistGet = Tool(
        name: playlistGetName,
        title: "Read one playlist",
        description: "Reads one playlist and its tracks.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to read."),
                "text_width": integer(
                    "Characters of the description to show.",
                    range: textWidthRange, default: longTextClipWidth),
                "limit": limit("tracks", range: trackLimitRange, default: defaultTrackLimit),
                "offset": offset,
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let trackGet = Tool(
        name: trackGetName,
        title: "Full track record",
        description: "Reads the full records of one or several tracks.",
        inputSchema: object(
            properties: [
                "ids": stringArray("Tracks to read.", count: trackIDsRange),
                "character_offset": integer(
                    "Characters of the record to skip.",
                    range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters of the record to return.",
                    range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["ids"]),
        annotations: readOnly, effect: .read, on: "track")

    static let airPlayList = Tool(
        name: airPlayListName,
        title: "List AirPlay devices",
        description: "Lists the AirPlay devices Music knows.",
        inputSchema: object(properties: [
            "limit": limit("devices", range: deviceLimitRange, default: defaultDeviceLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "AirPlay device")

    static let eqList = Tool(
        name: eqListName,
        title: "List equaliser presets",
        description: "Lists Music's equaliser presets and their levels.",
        inputSchema: object(properties: [
            "limit": limit("presets", range: presetLimitRange, default: defaultPresetLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "equaliser preset")

    static let sources = Tool(
        name: sourcesName,
        title: "List sources",
        description: "Lists Music's sources: the library, discs and shared libraries.",
        inputSchema: object(properties: [
            "limit": limit("sources", range: sourceLimitRange, default: defaultSourceLimit),
            "offset": offset,
        ]),
        annotations: readOnly, effect: .read, on: "source")

    static let artworkList = Tool(
        name: artworkListName,
        title: "List artwork",
        description: "Lists the artwork of one track or playlist.",
        inputSchema: object(
            properties: itemArguments.merging([
                "limit": limit("pieces of artwork", range: artworkLimitRange, default: defaultArtworkLimit),
                "offset": offset,
            ]) { first, _ in first }),
        annotations: readOnly, effect: .read, on: "artwork")

    static let exportPlaylist = Tool(
        name: exportName,
        title: "Export a playlist as text",
        description: "Reads one playlist as exported text in a chosen format.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to export."),
                "format": choice(
                    "Export format; omitted, the one Music picks.",
                    PropertyTable.exportFormats),
                "character_offset": integer(
                    "Characters of the export to skip.", range: offsetRange, default: 0),
                "max_characters": integer(
                    "Characters of the export to return.",
                    range: maxCharactersRange, default: defaultMaxCharacters),
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "playlist")

    static let updatePlayer = Tool(
        name: updatePlayerName,
        title: "Change player settings",
        description: "Sets Music's player: position, volume, mute, shuffle, repeat and the equaliser switch.",
        inputSchema: object(properties: [
            "player_position": .object([
                "type": .string("number"),
                "minimum": .double(positionRange.lowerBound),
                "maximum": .double(positionRange.upperBound),
                "description": .string("Seconds into the current track."),
            ]),
            "sound_volume": integer("Output volume.", range: volumeRange),
            "mute": boolean("true mutes the sound output, false unmutes."),
            "shuffle_enabled": boolean("true plays songs in random order."),
            "shuffle_mode": choice("What shuffle shuffles.", PropertyTable.shuffleModes),
            "song_repeat": choice("Repeat mode.", PropertyTable.songRepeats),
            "eq_enabled": boolean("true switches the equaliser on."),
        ]),
        annotations: settingChange, effect: .update, on: "player")

    static let play = Tool(
        name: playName,
        title: "Play",
        description: "Starts playback of the current track, a track or a playlist.",
        inputSchema: object(properties: [
            "track_id": string("Track to play."),
            "playlist_id": string("Playlist to play."),
            "once": boolean("true plays the track once and then stops.", default: false),
        ]),
        annotations: playback, effect: .update, on: "player",
        unconfirmedBecause:
            "Plays what the person asked for from their own library; the sound is the point of the call, stopping it is music_control with stop, and nothing in the library changes.")

    static let control = Tool(
        name: controlName,
        title: "Control playback",
        description: "Sends a transport command (pause, resume, stop, next, previous, rewind, fast forward) to Music.",
        inputSchema: object(
            properties: [
                "command": .object([
                    "type": .string("string"),
                    "enum": .array(PlaybackCommand.allCases.map { .string($0.rawValue) }),
                    "description": .string("Transport command to send."),
                ])
            ],
            required: ["command"]),
        annotations: write, effect: .update, on: "player")

    static let updateTrack = Tool(
        name: updateTrackName,
        title: "Edit a track's properties",
        description: "Edits the properties of one library track, other than its title.",
        inputSchema: object(
            properties: properties(of: editableTrackProperties).merging([
                "id": string("Track to edit.")
            ]) { first, _ in first },
            required: ["id"]),
        annotations: replacement, effect: .update, on: "track",
        unconfirmedBecause:
            "An ordinary edit of tags the person asked for in words: the receipt gives each previous value, so it can be undone, and the audio file is untouched.")

    static let createPlaylist = Tool(
        name: createPlaylistName,
        title: "Create an empty playlist",
        description: "Creates an empty playlist or folder playlist.",
        inputSchema: object(
            properties: [
                "name": string("Name for the new playlist.", longest: longestPlaylistName),
                "folder": boolean(
                    "true creates a folder playlist; false, a playlist of tracks.", default: false),
            ],
            required: ["name"]),
        annotations: write, effect: .create, on: "playlist")

    static let updatePlaylist = Tool(
        name: updatePlaylistName,
        title: "Edit a playlist's properties",
        description: "Edits the description and flags of one playlist, other than its name.",
        inputSchema: object(
            properties: properties(of: editablePlaylistProperties).merging([
                "id": string("Playlist to edit.")
            ]) { first, _ in first },
            required: ["id"]),
        annotations: replacement, effect: .update, on: "playlist",
        unconfirmedBecause:
            "An ordinary edit of a playlist's name or description the person asked for in words: the receipt gives each previous value, so it can be undone.")

    static let renameTrack = Tool(
        name: renameTrackName,
        title: "Rename a track",
        description: "Renames one library track by changing its title.",
        inputSchema: object(
            properties: [
                "id": string("Track to rename."),
                "expected_name": expectedName("track"),
                "name": string("New title for the track.", longest: longestText),
            ],
            required: ["id", "expected_name", "name"]),
        annotations: renameHints, effect: .update, on: "track",
        unconfirmedBecause:
            "A rename the person asked for in words: the receipt gives the previous title, so it can be undone, and the audio file is untouched.")

    static let renamePlaylist = Tool(
        name: renamePlaylistName,
        title: "Rename a playlist",
        description: "Renames one playlist.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to rename."),
                "expected_name": expectedName("playlist"),
                "name": string("New name for the playlist.", longest: longestPlaylistName),
            ],
            required: ["id", "expected_name", "name"]),
        annotations: renameHints, effect: .update, on: "playlist",
        unconfirmedBecause:
            "A rename the person asked for in words: the receipt gives the previous name, so it can be undone.")

    static let movePlaylist = Tool(
        name: movePlaylistName,
        title: "Move a playlist into a folder",
        description: "Moves one playlist into a folder playlist.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to move."),
                "folder_id": string("Folder playlist to move it into."),
                "expected_name": expectedName("playlist"),
            ],
            required: ["id", "folder_id", "expected_name"]),
        annotations: organise, effect: .update, on: "playlist")

    static let addToPlaylist = Tool(
        name: addToPlaylistName,
        title: "Add tracks to a playlist",
        description: "Appends tracks to one playlist.",
        inputSchema: object(
            properties: [
                "playlist_id": string("Playlist to append to."),
                "track_ids": stringArray("Tracks to append, in order.", count: addedTracksRange),
            ],
            required: ["playlist_id", "track_ids"]),
        annotations: write, effect: .update, on: "playlist")

    static let addFiles = Tool(
        name: addFilesName,
        title: "Add audio files to the library",
        description: "Imports audio files into the library, and into a playlist when one is given.",
        inputSchema: object(
            properties: [
                "paths": stringArray(
                    "Absolute paths of the audio files, in a chosen folder, or paths starting with ~.",
                    count: addedFilesRange),
                "playlist_id": string("Playlist to add the new tracks to."),
            ],
            required: ["paths"]),
        annotations: write, effect: .create, on: "track")

    static let convertTracks = Tool(
        name: convertName,
        title: "Convert tracks",
        description: "Converts library tracks with Music's current encoder into new tracks.",
        inputSchema: object(
            properties: [
                "ids": stringArray(
                    "Tracks to convert.", count: trackIDsRange)
            ],
            required: ["ids"]),
        annotations: write, effect: .create, on: "track")

    static let refreshTracks = Tool(
        name: refreshName,
        title: "Refresh tracks from their files",
        description: "Re-reads the tags of file tracks from their files, replacing the library's values.",
        inputSchema: object(
            properties: [
                "ids": stringArray("Tracks to refresh.", count: trackIDsRange),
                "confirm": confirmReplacement,
            ],
            required: ["ids", "confirm"]),
        annotations: replacementConfirmed(idempotent: true), effect: .update, on: "track")

    static let updateAirPlay = Tool(
        name: updateAirPlayName,
        title: "Change an AirPlay device",
        description: "Selects or deselects an AirPlay device and sets its volume.",
        inputSchema: object(
            properties: [
                "name": string("Name of the device."),
                "selected": boolean("true plays to the device, false stops."),
                "sound_volume": integer("The device's output volume.", range: volumeRange),
            ],
            required: ["name"]),
        annotations: settingChange, effect: .update, on: "AirPlay device")

    static let updateEQ = Tool(
        name: updateEQName,
        title: "Edit an equaliser preset",
        description: "Edits the preamp and band levels of one equaliser preset.",
        inputSchema: object(
            properties: [
                "name": string("Name of the preset."),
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
        description: "Downloads a cloud track, or the cloud tracks of a playlist, to this Mac.",
        inputSchema: object(properties: [
            "track_id": string("Track to download."),
            "playlist_id": string("Playlist whose cloud tracks to download."),
        ]),
        annotations: downloading, effect: .create, on: "track",
        unconfirmedBecause:
            "Downloads only tracks of the person's own library, which they already own or subscribe to; the request adds files and removes nothing.")

    static let updateArtwork = Tool(
        name: updateArtworkName,
        title: "Set artwork from an image file",
        description: "Sets an image file as the artwork of a track or playlist, replacing a piece or adding one.",
        inputSchema: object(
            properties: itemArguments.merging([
                "path": string("Absolute path of the image file, in a chosen folder, or one starting with ~."),
                "index": integer(
                    "Artwork piece to replace, counted from 1; omitted, a new piece is added.",
                    range: artworkIndexRange),
                "confirm": confirmReplacement,
            ]) { first, _ in first },
            required: ["path", "confirm"]),
        annotations: replacementConfirmed(idempotent: false), effect: .update, on: "artwork")

    static let saveArtwork = Tool(
        name: saveArtworkName,
        title: "Save artwork to a file",
        description: "Saves one piece of artwork of a track or playlist as a file in the folder the person chose last.",
        inputSchema: object(
            properties: itemArguments.merging([
                "index": integer(
                    "Artwork piece to save, counted from 1.",
                    range: artworkIndexRange, default: 1)
            ]) { first, _ in first }),
        annotations: write, effect: .create, on: "file")

    static let saveExport = Tool(
        name: saveExportName,
        title: "Save a playlist export to a file",
        description: "Saves one playlist's export as a text file in the folder the person chose last.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to export."),
                "format": choice(
                    "Export format; omitted, the one Music picks.",
                    PropertyTable.exportFormats),
            ],
            required: ["id"]),
        annotations: write, effect: .create, on: "file")

    static let reveal = Tool(
        name: revealName,
        title: "Reveal in Music",
        description: "Shows a track or playlist in Music's window.",
        inputSchema: object(properties: itemArguments),
        annotations: onScreen, effect: .update, on: "Music window")

    static let select = Tool(
        name: selectName,
        title: "Select in Music",
        description: "Selects a track or playlist in Music's front window.",
        inputSchema: object(properties: itemArguments),
        annotations: onScreen, effect: .update, on: "Music window")

    static let deleteTrack = Tool(
        name: deleteTrackName,
        title: "Remove a track from a playlist",
        description: "Removes one entry of a track from one playlist, leaving the track in the library.",
        inputSchema: object(
            properties: [
                "id": string("Track to remove from the playlist."),
                "playlist_id": string("Playlist to remove the track from."),
                "expected_names": .object([
                    "type": .string("array"),
                    "items": .object(["type": .string("string"), "minLength": .int(1)]),
                    "minItems": .int(2), "maxItems": .int(2),
                    "description": .string(
                        "Present name of the track (title — artist), then of the playlist."),
                ]),
                "confirm": confirm,
            ],
            required: ["id", "playlist_id", "expected_names", "confirm"]),
        annotations: deletion(idempotent: false), effect: .delete, on: "playlist entry")

    static let deleteLibraryTrack = Tool(
        name: deleteLibraryTrackName,
        title: "Delete a track from the library",
        description: "Deletes one track from the library and from every playlist.",
        inputSchema: object(
            properties: [
                "id": string("Track to delete."),
                "expected_name": expectedName("track"),
                "confirm": confirm,
            ],
            required: ["id", "expected_name", "confirm"]),
        annotations: deletion(idempotent: true), effect: .delete, on: "track")

    static let deletePlaylist = Tool(
        name: deletePlaylistName,
        title: "Delete a playlist",
        description: "Deletes one playlist, leaving its tracks in the library.",
        inputSchema: object(
            properties: [
                "id": string("Playlist to delete."),
                "expected_name": expectedName("playlist"),
                "confirm": confirm,
            ],
            required: ["id", "expected_name", "confirm"]),
        annotations: deletion(idempotent: true), effect: .delete, on: "playlist")
}
