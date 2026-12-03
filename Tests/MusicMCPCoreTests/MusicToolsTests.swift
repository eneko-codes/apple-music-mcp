import Foundation
import Testing

@testable import MusicMCPCore

/// Drives the tool layer end to end against `FakeMusicStore`. No test in this file sends
/// an Apple event, so the suite runs with Music closed, no Automation consent and the
/// owner's library untouched — which is the point.
@Suite("Tool dispatch")
struct MusicToolsTests {

    private func call(
        _ name: String, _ arguments: [String: Value] = [:],
        store: FakeMusicStore = FakeMusicStore()
    ) async -> (text: String, isError: Bool) {
        let result = await MusicMCPCoreTests.call(name, arguments, store: store)
        return (result.text, result.isError)
    }

    private func stocked() -> FakeMusicStore {
        let store = FakeMusicStore()
        store.tracksValue = [
            .fixture(id: "T1", name: "Low Tide", artist: "Invented Band", playedCount: 12),
            .fixture(id: "T2", name: "Sandy Shore", artist: "Invented Band", playedCount: 0),
            .fixture(
                id: "T3", name: "Night Song", artist: "Another Band", genre: "Electronic",
                playedCount: 5, favorited: true),
        ]
        store.playlistsValue = [
            PlaylistInfo(persistentID: "PL1", name: "Driving", trackCount: 2, duration: 400),
            PlaylistInfo(
                persistentID: "PL2", name: "Top Rated", trackCount: 9, duration: 1800,
                isSmart: true),
        ]
        return store
    }

    // MARK: Catalogue

    @Test("Every tool has a unique name, title and description")
    func catalogueIsWellFormed() {
        let tools = ToolCatalog.all()
        let names = tools.map(\.name)
        #expect(names.count == Set(names).count)
        for tool in tools {
            #expect(tool.description?.isEmpty == false, "\(tool.name) has no description")
            #expect(tool.title?.isEmpty == false, "\(tool.name) has no title")
        }
    }

    /// Claude Desktop's schema sanitiser drops a property whose `type` is a union such as
    /// `["string", "null"]` and hands the model a bare `{}` in its place. An untyped array
    /// is then serialised to a string before it leaves the client and rejected on arrival.
    /// The fault is invisible until a caller happens to use that field, so the whole
    /// catalogue is walked here rather than trusting review.
    @Test("No property declares a union type")
    func noUnionTypesInSchemas() {
        for tool in ToolCatalog.all() {
            guard case .object(let schema) = tool.inputSchema,
                case .object(let properties)? = schema["properties"]
            else { continue }
            for (property, definition) in properties {
                guard case .object(let fields) = definition else { continue }
                if case .array = fields["type"] {
                    Issue.record("\(tool.name).\(property) declares a union type")
                }
            }
        }
    }

    @Test("Annotations match what each tool actually does")
    func annotationsAreHonest() {
        let reads = [
            ToolCatalog.statusName, ToolCatalog.nowPlayingName, ToolCatalog.searchName,
            ToolCatalog.tracksName, ToolCatalog.playlistsName, ToolCatalog.playlistGetName,
            ToolCatalog.trackGetName,
        ]
        for tool in ToolCatalog.all() {
            let expected = reads.contains(tool.name)
            #expect(
                tool.annotations.readOnlyHint == expected,
                "\(tool.name) has the wrong readOnlyHint")
        }
    }

    /// The manifest's `tools` array is what creates the per-tool switches in Claude
    /// Desktop, and it is read before the server has ever run. A tool missing from it has
    /// no switch at all.
    @Test("Catalogue and extension manifest agree")
    func manifestMatchesCatalogue() throws {
        let manifest = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // MusicMCPCoreTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // repo root
            .appending(path: "extension/manifest.json")
        let data = try Data(contentsOf: manifest)
        let parsed = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let listed = try #require(parsed["tools"] as? [[String: Any]]).compactMap {
            $0["name"] as? String
        }
        #expect(Set(listed) == Set(ToolCatalog.all().map(\.name)))
    }

    /// The server is built from the system's own frameworks and nothing else. A dependency
    /// is a decision for the owner, so adding one has to break this test first.
    @Test("The package declares no third-party dependency")
    func noDependencies() throws {
        let package = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()  // MusicMCPCoreTests
                .deletingLastPathComponent()  // Tests
                .deletingLastPathComponent()  // repo root
                .appending(path: "Package.swift"),
            encoding: .utf8)
        #expect(!package.contains(".package("), "Package.swift declares a dependency")
        #expect(!package.contains(".product("))
    }

    // MARK: Availability

    /// The arguments each tool needs to get past its own checks, so a refusal seen below
    /// is the one under test and not a missing argument.
    private static let enough: [String: [String: Value]] = [
        ToolCatalog.searchName: ["query": "Tide"],
        ToolCatalog.playlistGetName: ["id": "PL1"],
        ToolCatalog.trackGetName: ["ids": ["T1"]],
        ToolCatalog.createPlaylistName: ["name": "Invented"],
        ToolCatalog.addToPlaylistName: ["playlist_id": "PL1", "track_ids": ["T1"]],
        ToolCatalog.controlName: ["command": "pause"],
    ]

    @Test("Every tool but music_status is refused while Music is not running, and nothing is sent")
    func refusesWhenNotRunning() async {
        for tool in ToolCatalog.all() where tool.name != ToolCatalog.statusName {
            let store = stocked()
            store.availabilityValue = .notRunning
            let (text, isError) = await call(tool.name, Self.enough[tool.name] ?? [:], store: store)
            #expect(isError, "\(tool.name)")
            #expect(text.hasPrefix("Music is not running.\n\nThis server does not launch it"), "\(tool.name)")
            #expect(store.commands.isEmpty && store.appended.isEmpty && store.createdPlaylists.isEmpty)
            #expect(store.lastWalk == nil, "\(tool.name)")
        }
    }

    /// macOS only raises the Automation dialog when a real Apple event is sent, so
    /// refusing this state would mean the dialog never appears and consent could never be
    /// granted at all.
    @Test("Ungranted consent does not block the call that would trigger the prompt")
    func consentNotGrantedStillProceeds() async {
        let store = stocked()
        store.availabilityValue = .consentNotGranted
        let (text, isError) = await call(ToolCatalog.tracksName, store: store)
        #expect(!isError)
        #expect(text.contains("1. Low Tide"))
    }

    @Test("music_status reads nothing, works while unavailable and says what to enable")
    func statusWorksWhenUnavailable() async {
        let store = stocked()
        store.availabilityValue = .automationDenied
        let (text, isError) = await call(ToolCatalog.statusName, store: store)
        #expect(!isError)
        #expect(text.hasPrefix("Music automation: DENIED.\n\n"))
        #expect(text.contains("System Settings → Privacy & Security → Automation → apple-music-mcp → enable Music"))
        #expect(store.lastWalk == nil)

        store.availabilityValue = .ready
        let ready = await call(ToolCatalog.statusName, store: store)
        #expect(ready.text.hasPrefix("Music: RUNNING, automation permitted.\n\n"))
        #expect(!ready.text.contains("System Settings"))
    }

    // MARK: Reads

    @Test("music_get_now_playing returns the track, the position, the state, the volume and the playlist")
    func nowPlayingReturnsTheTrack() async {
        let store = stocked()
        store.status = PlayerStatus(
            state: .playing, volume: 35, position: 75, playlistName: "Driving",
            track: store.tracksValue[0])
        let (text, isError) = await call(ToolCatalog.nowPlayingName, store: store)
        #expect(!isError)
        #expect(text.hasPrefix("PLAYING · Low Tide — Invented Band · Example Album (2021)\n\n"))
        #expect(text.contains("position 1:15 of 3:34"))
        #expect(text.contains("volume   35"))
        #expect(text.contains("playlist Driving"))
        #expect(text.contains("id=T1 · genre=Folk · length=3:34 · played=12"))
        #expect(store.commands.isEmpty)
    }

    @Test("music_get_now_playing says when nothing is loaded")
    func nowPlayingWithNothingLoaded() async {
        let (text, isError) = await call(ToolCatalog.nowPlayingName, store: stocked())
        #expect(!isError)
        #expect(text == "Nothing is loaded. Player state: stopped.\n\n  volume 50")
    }

    @Test("music_search passes the query through to the store")
    func searchFiltersByText() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.searchName, ["query": .string("Tide")], store: store)
        #expect(!isError)
        #expect(store.lastFilter?.text == "Tide")
        #expect(text.hasPrefix("1 track matches 'Tide', in library order.\n\n1. Low Tide"))
        #expect(!text.contains("Night Song"))
    }

    /// Pins "no aggregation, ever": the raw `playedCount` for each fixture must reach the
    /// response unchanged, not folded into a most-played ranking or a total.
    @Test("music_list_tracks returns raw rows including the play counts")
    func tracksListReturnsRawRows() async {
        let (text, isError) = await call(ToolCatalog.tracksName, store: stocked())
        #expect(!isError)
        #expect(text.contains("1. Low Tide — Invented Band · Example Album (2021)\n   id=T1 · genre=Folk · length=3:34 · played=12 ·"))
        #expect(text.contains("2. Sandy Shore — Invented Band · Example Album (2021)\n   id=T2 · genre=Folk · length=3:34 · played=0 ·"))
        #expect(text.contains("3. Night Song — Another Band · Example Album (2021)\n   id=T3 · genre=Electronic · length=3:34 · played=5 · skipped=0 · rating=0 · favourite"))
    }

    @Test("music_list_tracks hands every filter to the store")
    func tracksListPassesTheFilters() async {
        let store = stocked()
        let (_, isError) = await call(
            ToolCatalog.tracksName,
            [
                "genre": "Folk", "year_from": 2000, "year_to": 2030, "played_count_from": 1,
                "played_count_to": 20, "rating_from": 40, "favorited": false, "playlist_id": "PL1",
            ],
            store: store)
        #expect(!isError)
        let filter = store.lastFilter
        #expect(filter?.genre == "Folk" && filter?.yearFrom == 2000 && filter?.yearTo == 2030)
        #expect(filter?.playedCountFrom == 1 && filter?.playedCountTo == 20)
        #expect(filter?.ratingFrom == 40 && filter?.favorited == false)
        #expect(filter?.playlistPersistentID == "PL1")
    }

    @Test("music_list_tracks refuses a date range inside a playlist, where Music's date added means something else")
    func datesRefusedWithPlaylist() async {
        let store = stocked()
        for name in ["from_date", "to_date"] {
            let (text, isError) = await call(
                ToolCatalog.tracksName, ["playlist_id": "PL1", .init(name): "2026-08-12"], store: store)
            #expect(isError, "\(name)")
            #expect(
                text == "Argument '\(name)' is not valid: it bounds the date a track was added to the "
                    + "library, and inside 'playlist_id' Music reports the date it was added to that "
                    + "playlist; leave out one or the other", "\(name)")
        }
        #expect(store.lastWalk == nil)

        let tool = ToolCatalog.all().first { $0.name == ToolCatalog.tracksName }
        let properties = tool?.inputSchema.objectValue?["properties"]?.objectValue
        for name in ["from_date", "to_date"] {
            #expect(properties?[name]?.objectValue?["description"]?.stringValue?.contains("Not with playlist_id.") == true)
        }
    }

    @Test("A row leaves out the sort name, and music_get_track shows it")
    func sortNameOnlyInTheRecord() async {
        let store = stocked()
        store.sortNamesByID["T1"] = "Tide, Low"
        let listed = await call(ToolCatalog.tracksName, store: store)
        #expect(!listed.text.contains("Tide, Low") && !listed.text.contains("sort"))
        let record = await call(ToolCatalog.trackGetName, ["ids": ["T1"]], store: store)
        #expect(record.text.contains("  sort name    Tide, Low\n"))
    }

    @Test("A search for playlists reads no track, and Music matches the name")
    func playlistSearchReadsNoTrack() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.searchName, ["query": "drIV", "type": "playlists"], store: store)
        #expect(!isError)
        #expect(store.lastWalk == nil)
        #expect(store.lastPlaylistWalk?.read == ToolCatalog.defaultTrackLimit)
        #expect(text.hasPrefix("1 playlist matches 'drIV', in Music's own order.\n\n  Driving"))
    }

    @Test("A search reads no further than the fixed scan ceiling, and a listing only its page")
    func walksAreBounded() async {
        let store = stocked()
        _ = await call(ToolCatalog.searchName, ["query": .string("Tide")], store: store)
        #expect(store.lastWalk?.skip == 0)
        #expect(store.lastWalk?.read == ToolCatalog.scanCeiling)
        #expect(store.lastWalk?.deadline != nil)

        _ = await call(ToolCatalog.tracksName, ["limit": .int(7), "offset": .int(3)], store: store)
        #expect(store.lastWalk?.skip == 3)
        #expect(store.lastWalk?.read == 7)
    }

    @Test("music_list_playlists reports every playlist and whether it accepts tracks")
    func playlistsAreListed() async {
        let store = stocked()
        store.playlistsValue += [
            PlaylistInfo(persistentID: "PL3", name: "Library", trackCount: 3, duration: 0, specialKind: "Library"),
            PlaylistInfo(persistentID: "PL4", name: "From Apple Music", trackCount: 4, duration: 0, isUserPlaylist: false),
        ]
        let (text, isError) = await call(ToolCatalog.playlistsName, store: store)
        #expect(!isError)
        #expect(text.hasPrefix("4 playlists, in Music's own order.\n\n"))
        #expect(text.contains("  Driving           2 tracks · 6:40 · accepts tracks · id=PL1"))
        #expect(text.contains("  Top Rated         9 tracks · 30:00 · smart · id=PL2"))
        #expect(text.contains("  Library           3 tracks · library · id=PL3"))
        #expect(text.contains("  From Apple Music  4 tracks · maintained by Music · id=PL4"))
    }

    @Test("music_get_playlist refuses an id no playlist carries, and reads no track")
    func playlistGetRefusesUnknownID() async {
        let store = stocked()
        let (text, isError) = await call(ToolCatalog.playlistGetName, ["id": "PL9"], store: store)
        #expect(isError)
        #expect(text.hasPrefix("No playlist carries id 'PL9'."))
        #expect(store.lastWalk == nil)
    }

    /// Covers bulk resolution (several ids in one call) and the shortened lyrics together:
    /// a caller who reads a lyric sheet must be told when it was cut short, or a shortened
    /// sheet reads as the whole song.
    @Test("music_get_track resolves several ids and says when it shortened their lyrics")
    func trackGetReturnsDetail() async {
        let store = stocked()
        store.lyricsValue = String(repeating: "la la la ", count: 100)
        let (text, isError) = await call(
            ToolCatalog.trackGetName,
            ["ids": .array([.string("T1"), .string("T3")])],
            store: store)
        #expect(!isError)
        #expect(text.contains("Low Tide — Invented Band · Example Album (2021)\n\n  id "))
        #expect(text.contains("Night Song — Another Band · Example Album (2021)\n\n  id "))
        #expect(text.hasPrefix("Lyrics is clipped to \(ToolCatalog.lyricsClipWidth) characters in each row."))
    }

    /// A track can be removed from the library between two calls, so an unresolved id is
    /// an ordinary outcome and has to read as one rather than as a failure.
    @Test("music_get_track names an id the library no longer holds")
    func trackGetHandlesMissingID() async {
        let (text, isError) = await call(
            ToolCatalog.trackGetName, ["ids": .array([.string("NOPE")])], store: stocked())
        #expect(isError)
        #expect(text.hasPrefix("The library holds no track with id 'NOPE'.\n\n"))
    }

    @Test("A list of ids with an empty entry is refused rather than read without it")
    func emptyIDIsRefused() async {
        let store = stocked()
        for (tool, arguments): (String, [String: Value]) in [
            (ToolCatalog.trackGetName, ["ids": ["T1", " "]]),
            (ToolCatalog.addToPlaylistName, ["playlist_id": "PL1", "track_ids": ["T1", ""]]),
        ] {
            let (text, isError) = await call(tool, arguments, store: store)
            #expect(isError, "\(tool)")
            #expect(text.hasSuffix("is not valid: an id in the list is empty"), "\(tool)")
        }
        #expect(store.appended.isEmpty)
    }

    @Test("A missing required argument is named in the error")
    func missingArgumentIsNamed() async {
        let (text, isError) = await call(ToolCatalog.trackGetName, store: stocked())
        #expect(isError)
        #expect(text == "Missing required argument 'ids'.")
    }

    @Test("An unknown tool name is refused")
    func unknownToolIsRefused() async {
        let (text, isError) = await call("music_delete_everything", store: stocked())
        #expect(isError)
        #expect(text == "'music_delete_everything' is not a tool of this server.")
    }

    // MARK: Writes

    @Test("music_create_playlist makes exactly one playlist and returns its id")
    func createPlaylistCreatesOne() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.createPlaylistName, ["name": .string("ZZTest Fixture")], store: store)
        #expect(!isError)
        #expect(store.createdPlaylists == ["ZZTest Fixture"])
        #expect(text.hasPrefix("Created the playlist \"ZZTest Fixture\". It is empty.\n\n  id PL-1\n"))
    }

    /// Overwriting a name in use would silently replace whatever the owner already built
    /// under it. `music_create_playlist` must refuse instead of ever standing in for an edit.
    @Test("music_create_playlist refuses a name already taken, whatever its case")
    func createPlaylistRefusesExistingName() async {
        let store = stocked()
        for name in ["Driving", "driving"] {
            let (text, isError) = await call(
                ToolCatalog.createPlaylistName, ["name": .string(name)], store: store)
            #expect(isError, "\(name)")
            #expect(text.hasPrefix("A playlist named '\(name)' already exists, so nothing was created."), "\(name)")
        }
        #expect(store.createdPlaylists.isEmpty)
    }

    /// A smart playlist's contents are the output of its rules. A track appended by hand
    /// either vanishes on the next evaluation or corrupts what the rules meant to express.
    @Test("music_add_to_playlist refuses every playlist Music maintains itself, before adding anything")
    func addToPlaylistRefusesMaintainedPlaylists() async {
        let cases: [(PlaylistInfo, String)] = [
            (PlaylistInfo(persistentID: "PLX", name: "Rules", trackCount: 1, duration: 1, isSmart: true), "it is a smart playlist."),
            (PlaylistInfo(persistentID: "PLX", name: "Mix", trackCount: 1, duration: 1, isGenius: true), "it is a Genius playlist."),
            (PlaylistInfo(persistentID: "PLX", name: "Box", trackCount: 1, duration: 1, specialKind: "folder"), "it is the folder playlist."),
            (PlaylistInfo(persistentID: "PLX", name: "Library", trackCount: 1, duration: 1, specialKind: "Library"), "it is the library playlist."),
            (
                PlaylistInfo(persistentID: "PLX", name: "Bought", trackCount: 1, duration: 1, specialKind: "Purchased Music"),
                "it is the purchased music playlist."
            ),
            (
                PlaylistInfo(persistentID: "PLX", name: "Shared", trackCount: 1, duration: 1, isUserPlaylist: false),
                "it is not a playlist a person made."
            ),
        ]
        for (playlist, reason) in cases {
            let store = stocked()
            store.playlistsValue = [playlist]
            let (text, isError) = await call(
                ToolCatalog.addToPlaylistName,
                ["playlist_id": "PLX", "track_ids": .array([.string("T1")])],
                store: store)
            #expect(isError, "\(playlist.name)")
            #expect(text.hasPrefix("Tracks cannot be added to '\(playlist.name)': \(reason)\n\n"), "\(text)")
            #expect(store.appended.isEmpty, "\(playlist.name)")
        }
    }

    @Test("music_add_to_playlist refuses a playlist id no playlist carries, and an empty list")
    func addToPlaylistRefusals() async {
        let store = stocked()
        let unknown = await call(
            ToolCatalog.addToPlaylistName, ["playlist_id": "PL9", "track_ids": ["T1"]], store: store)
        #expect(unknown.isError && unknown.text.hasPrefix("No playlist carries id 'PL9'."))

        let none = await call(
            ToolCatalog.addToPlaylistName, ["playlist_id": "PL1", "track_ids": []], store: store)
        #expect(none.isError && none.text == "music_add_to_playlist needs at least one id in 'track_ids'.")
        #expect(store.appended.isEmpty)
    }

    @Test("music_add_to_playlist appends and never removes")
    func addToPlaylistAppends() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T3"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": .string("PL1"), "track_ids": .array([.string("T1"), .string("T2")])],
            store: store)
        #expect(!isError)
        #expect(text == "Added 2 tracks to \"Driving\". Nothing already in it was changed.")
        #expect(store.playlistTracks["PL1"] == ["T3", "T1", "T2"])
        // The guard is opt-in, so an unadorned call must not quietly acquire it.
        #expect(store.appended.first?.skipDuplicates == false)
    }

    @Test("music_add_to_playlist names every id that did not go in, apart from those it added")
    func addToPlaylistNamesWhatDidNotGoIn() async {
        let store = stocked()
        store.refusedByMusic = ["T2"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": "PL1", "track_ids": ["T1", "GONE", "T2"]], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("Added 1 track to \"Driving\"."))
        #expect(text.contains("1 id did not resolve and was skipped:\n  GONE\n"))
        #expect(
            text.hasSuffix(
                "Music did not confirm adding 1 id:\n  T2\n\nIt may still have gone in. Read the playlist "
                    + "with music_get_playlist before adding it again with skip_duplicates=true."))
        #expect(store.playlistTracks["PL1"] == ["T1"])
    }

    @Test("music_add_to_playlist appends a second copy when skip_duplicates is not asked for")
    func addToPlaylistDuplicatesByDefault() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T1"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": .string("PL1"), "track_ids": .array([.string("T1")])],
            store: store)
        #expect(!isError)
        #expect(store.playlistTracks["PL1"] == ["T1", "T1"])
        // Silence about duplicates, because none was ever checked for.
        #expect(text == "Added 1 track to \"Driving\". Nothing already in it was changed.")
    }

    @Test("skip_duplicates leaves out what the playlist already holds")
    func skipDuplicatesLeavesOutWhatIsThere() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T1"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            [
                "playlist_id": .string("PL1"),
                "track_ids": .array([.string("T1"), .string("T2")]),
                "skip_duplicates": .bool(true),
            ],
            store: store)
        #expect(!isError)
        #expect(store.appended.first?.skipDuplicates == true)
        #expect(store.playlistTracks["PL1"] == ["T1", "T2"])
        #expect(
            text == """
                Added 1 track to "Driving". Nothing already in it was changed.

                1 id was already in the playlist and was not added again:
                  T1
                """)
    }

    /// The failure that prompted the flag: a client timeout on a call the server had
    /// already completed, retried as one batch.
    @Test("skip_duplicates guards a call against its own repeated ids")
    func skipDuplicatesGuardsWithinOneCall() async {
        let store = stocked()
        let (_, isError) = await call(
            ToolCatalog.addToPlaylistName,
            [
                "playlist_id": .string("PL1"),
                "track_ids": .array([.string("T1"), .string("T1"), .string("T1")]),
                "skip_duplicates": .bool(true),
            ],
            store: store)
        #expect(!isError)
        #expect(store.playlistTracks["PL1"] == ["T1"])
    }

    @Test("skip_duplicates says so when nothing was already there")
    func skipDuplicatesReportsACleanRun() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            [
                "playlist_id": .string("PL1"),
                "track_ids": .array([.string("T1")]),
                "skip_duplicates": .bool(true),
            ],
            store: store)
        #expect(!isError)
        // Distinguishes "checked, found none" from "never looked", which an empty
        // duplicates list on its own cannot.
        #expect(text.hasSuffix(" None of the ids given were already in the playlist."))
    }

    @Test("music_control reaches the store with the command it was given and reports the state after")
    func controlPassesTheCommand() async {
        let store = stocked()
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 3, playlistName: "Driving", track: store.tracksValue[1])
        let (text, isError) = await call(
            ToolCatalog.controlName, ["command": .string("pause")], store: store)
        #expect(!isError)
        #expect(store.commands.map(\.command) == [.pause])
        #expect(text == "Playback paused.\n\nNow paused: Sandy Shore — Invented Band · Example Album (2021)\n\n  volume 50")
    }

    @Test("music_control refuses a volume command with no level, and an unknown command")
    func controlRefusals() async {
        let store = stocked()
        let noLevel = await call(ToolCatalog.controlName, ["command": "volume"], store: store)
        #expect(noLevel.isError && noLevel.text.hasPrefix("music_control(command=\"volume\") needs a 'volume' between 0 and 100."))
        let unknown = await call(ToolCatalog.controlName, ["command": "stop"], store: store)
        #expect(unknown.isError && unknown.text.hasPrefix("'stop' is not a playback command."))
        #expect(store.commands.isEmpty)
    }

    @Test("A command Music refuses is reported as an error, not as the state it left")
    func controlFailureIsReported() async {
        let store = stocked()
        store.failure = ToolError.storeFailure("Music did not confirm an Apple event (error -1712): timed out")
        let (text, isError) = await call(ToolCatalog.controlName, ["command": "next"], store: store)
        #expect(isError)
        #expect(text == "Music returned an error: Music did not confirm an Apple event (error -1712): timed out")
        #expect(store.commands.isEmpty)
    }

    @Test("A store failure is reported rather than swallowed")
    func storeFailureIsReported() async {
        let store = stocked()
        store.failure = ToolError.storeFailure("Music stopped responding")
        let (text, isError) = await call(ToolCatalog.tracksName, store: store)
        #expect(isError)
        #expect(text == "Music returned an error: Music stopped responding")
    }
}
