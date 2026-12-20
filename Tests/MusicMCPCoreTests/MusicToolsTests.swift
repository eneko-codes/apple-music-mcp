import Foundation
import Testing

@testable import MusicMCPCore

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
            ToolCatalog.statusName, ToolCatalog.playerGetName, ToolCatalog.searchName,
            ToolCatalog.tracksName, ToolCatalog.playlistsName, ToolCatalog.playlistGetName,
            ToolCatalog.trackGetName, ToolCatalog.airPlayListName, ToolCatalog.eqListName,
            ToolCatalog.sourcesName, ToolCatalog.artworkListName, ToolCatalog.exportName,
        ]
        let deletes = [
            ToolCatalog.deleteTrackName, ToolCatalog.deletePlaylistName,
            ToolCatalog.deleteLibraryTrackName, ToolCatalog.updateTrackName,
            ToolCatalog.updatePlaylistName, ToolCatalog.updateEQName, ToolCatalog.updateArtworkName,
            ToolCatalog.refreshName, ToolCatalog.renameTrackName, ToolCatalog.renamePlaylistName,
        ]
        for tool in ToolCatalog.all() {
            let expected = reads.contains(tool.name)
            #expect(
                tool.annotations.readOnlyHint == expected,
                "\(tool.name) has the wrong readOnlyHint")
            #expect(
                tool.annotations.destructiveHint == deletes.contains(tool.name),
                "\(tool.name) has the wrong destructiveHint")
        }
    }

    @Test("Catalogue and extension manifest agree")
    func manifestMatchesCatalogue() throws {
        let manifest = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "extension/manifest.json")
        let data = try Data(contentsOf: manifest)
        let parsed = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let listed = try #require(parsed["tools"] as? [[String: Any]]).compactMap {
            $0["name"] as? String
        }
        #expect(Set(listed) == Set(ToolCatalog.all().map(\.name)))
    }

    @Test("The package declares no third-party dependency")
    func noDependencies() throws {
        let package = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Package.swift"),
            encoding: .utf8)
        #expect(!package.contains(".package("), "Package.swift declares a dependency")
        #expect(!package.contains(".product("))
    }

    private static let enough: [String: [String: Value]] = [
        ToolCatalog.searchName: ["query": "Tide"],
        ToolCatalog.playlistGetName: ["id": "PL1"],
        ToolCatalog.trackGetName: ["ids": ["T1"]],
        ToolCatalog.createPlaylistName: ["name": "Invented"],
        ToolCatalog.addToPlaylistName: ["playlist_id": "PL1", "track_ids": ["T1"]],
        ToolCatalog.controlName: ["command": "pause"],
        ToolCatalog.updatePlayerName: ["mute": true],
        ToolCatalog.updateTrackName: ["id": "T1", "rating": 80],
        ToolCatalog.updatePlaylistName: ["id": "PL1", "description": "Renamed"],
        ToolCatalog.updateAirPlayName: ["name": "Kitchen", "selected": true],
        ToolCatalog.updateEQName: ["name": "Flat", "preamp": 1.0],
        ToolCatalog.downloadName: ["track_id": "T1"],
        ToolCatalog.deleteTrackName: [
            "id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band", "Driving"],
            "confirm": true,
        ],
        ToolCatalog.deletePlaylistName: ["id": "PL1", "expected_name": "Driving", "confirm": true],
        ToolCatalog.deleteLibraryTrackName: [
            "id": "T1", "expected_name": "Low Tide — Invented Band", "confirm": true,
        ],
        ToolCatalog.refreshName: ["ids": ["T1"], "confirm": true],
        ToolCatalog.updateArtworkName: ["track_id": "T1", "path": "/Users/user/Downloads/a.png", "confirm": true],
        ToolCatalog.movePlaylistName: ["id": "PL1", "folder_id": "PL2", "expected_name": "Driving"],
        ToolCatalog.renameTrackName: [
            "id": "T1", "expected_name": "Low Tide — Invented Band", "name": "Other",
        ],
        ToolCatalog.renamePlaylistName: ["id": "PL1", "expected_name": "Driving", "name": "Other"],
    ]

    @Test("Every tool but music_status is refused while Music is not running, and nothing is sent")
    func refusesWhenNotRunning() async {
        for tool in ToolCatalog.all() where tool.name != ToolCatalog.statusName {
            let store = stocked()
            store.availabilityValue = .notRunning
            let (text, isError) = await call(tool.name, Self.enough[tool.name] ?? [:], store: store)
            #expect(isError, "\(tool.name)")
            #expect(text.hasPrefix("Music is not running.\n\nThis server never launches it"), "\(tool.name)")
            #expect(store.commands.isEmpty && store.appended.isEmpty && store.createdPlaylists.isEmpty)
            #expect(store.lastWalk == nil && store.searches.isEmpty, "\(tool.name)")
            #expect(store.playerChanges.isEmpty && store.played.isEmpty, "\(tool.name)")
            #expect(store.trackChanges.isEmpty && store.removals.isEmpty, "\(tool.name)")
            #expect(store.playlistChanges.isEmpty && store.deletedPlaylists.isEmpty, "\(tool.name)")
            #expect(store.downloads.isEmpty, "\(tool.name)")
        }
    }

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

    @Test("music_get_player returns the track, the position, the state, the switches and the playlist")
    func playerReturnsTheTrack() async {
        let store = stocked()
        store.status = PlayerStatus(
            state: .playing, volume: 35, position: 75, playlistName: "Driving",
            track: store.tracksValue[0], mute: true, shuffleEnabled: true, eqEnabled: false,
            airPlayEnabled: true, streamTitle: "Invented Stream", version: "1.0")
        let (text, isError) = await call(ToolCatalog.playerGetName, store: store)
        #expect(!isError)
        #expect(text.hasPrefix("PLAYING · Low Tide — Invented Band\n\n"))
        #expect(text.contains("1:15 of 3:34"))
        #expect(text.contains("volume"))
        #expect(text.contains("mute") && text.contains("on"))
        #expect(text.contains("AirPlay") && text.contains("enabled"))
        #expect(text.contains("Invented Stream"))
        #expect(text.contains("playlist"))
        #expect(text.contains("id=T1 · genre=Folk · length=3:34 · played=12"))
        #expect(store.commands.isEmpty && store.playerChanges.isEmpty)
    }

    @Test("music_get_player says when nothing is loaded")
    func playerWithNothingLoaded() async {
        let (text, isError) = await call(ToolCatalog.playerGetName, store: stocked())
        #expect(!isError)
        #expect(text.hasPrefix("Nothing is loaded. Player state: stopped.\n\n"))
        #expect(!text.contains("position"))
    }

    @Test("music_search hands the query and the playlist to Music's own search and pages at the source")
    func searchUsesTheStore() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.searchName,
            ["query": .string("Tide"), "playlist_id": "PL1", "limit": .int(7), "offset": .int(0)],
            store: store)
        #expect(!isError)
        #expect(store.searches.count == 1)
        #expect(store.searches.first?.query == "Tide" && store.searches.first?.playlist == "PL1")
        #expect(store.searches.first?.walk.skip == 0 && store.searches.first?.walk.read == 7)
        #expect(store.searches.first?.walk.deadline != nil)
        #expect(store.lastWalk == nil)
        #expect(text.hasPrefix("1 track matches 'Tide' · in one playlist, in Music's search order in the playlist.\n\n1. Low Tide"))
        #expect(!text.contains("Night Song"))
    }

    @Test("What version 1 took and this one does not is refused, not ignored")
    func retiredArgumentsAreRefused() async {
        let store = stocked()
        let search = await call(
            ToolCatalog.searchName, ["query": "Tide", "genre": "Folk"], store: store)
        #expect(search.isError && search.text.hasPrefix("'genre' is not an argument of music_search."))
        let add = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": "PL1", "track_ids": ["T1"], "skip_duplicates": true], store: store)
        #expect(
            add.isError && add.text.hasPrefix("'skip_duplicates' is not an argument of music_add_to_playlist."))
        #expect(store.searches.isEmpty && store.appended.isEmpty)
        for retired in ["play", "volume", "next", "previous"] {
            let (text, isError) = await call(
                ToolCatalog.controlName, ["command": .string(retired)], store: store)
            #expect(isError && text.hasPrefix("'\(retired)' is not a playback command."), "\(retired)")
        }
        #expect(store.commands.isEmpty)
    }

    @Test("music_search needs a query that says something, and reads nothing without one")
    func searchNeedsAQuery() async {
        let store = stocked()
        let missing = await call(ToolCatalog.searchName, store: store)
        #expect(missing.isError && missing.text == "Missing required argument 'query'.")
        let blank = await call(ToolCatalog.searchName, ["query": "   "], store: store)
        #expect(blank.isError && blank.text == "Argument 'query' is not valid: it is empty")
        #expect(store.searches.isEmpty)
    }

    @Test("A search that ran out of time returns what it found, says it is partial and where to resume")
    func searchOutOfTime() async {
        let store = stocked()
        store.tracksValue += (4..<30).map { .fixture(id: "T\($0)", name: "Tide \($0)") }
        store.deadlineAfter = 2
        let (text, isError) = await call(ToolCatalog.searchName, ["query": "Tide"], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("Partial: the time limit was reached after 2 tracks. Narrow by limit.\nShowing 1–2 of "))
        #expect(text.contains("Pass offset=2 for the next page."))
    }

    @Test("music_search says so when nothing matches")
    func searchWithNoMatch() async {
        let (text, isError) = await call(ToolCatalog.searchName, ["query": "Absent"], store: stocked())
        #expect(!isError)
        #expect(text.hasPrefix("No tracks match 'Absent'. This searches tracks only"))
    }

    @Test("music_list_tracks returns raw rows including the play counts")
    func tracksListReturnsRawRows() async {
        let (text, isError) = await call(ToolCatalog.tracksName, store: stocked())
        #expect(!isError)
        #expect(text.contains("1. Low Tide — Invented Band\n   id=T1 · genre=Folk · length=3:34 · played=12 ·"))
        #expect(text.contains("2. Sandy Shore — Invented Band\n   id=T2 · genre=Folk · length=3:34 · played=0 ·"))
        #expect(text.contains("3. Night Song — Another Band\n   id=T3 · genre=Electronic · length=3:34 · played=5 · skipped=0 · rating=0 · favourite"))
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

    @Test("A listing reads only its page")
    func walksAreBounded() async {
        let store = stocked()
        _ = await call(ToolCatalog.tracksName, ["limit": .int(7), "offset": .int(3)], store: store)
        #expect(store.lastWalk?.skip == 3)
        #expect(store.lastWalk?.read == 7)
        #expect(store.lastWalk?.deadline != nil)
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

    @Test("music_get_track resolves several ids and says when it shortened their lyrics")
    func trackGetReturnsDetail() async {
        let store = stocked()
        store.lyricsValue = String(repeating: "la la la ", count: 100)
        let (text, isError) = await call(
            ToolCatalog.trackGetName,
            ["ids": .array([.string("T1"), .string("T3")])],
            store: store)
        #expect(!isError)
        #expect(text.contains("Low Tide — Invented Band\n\n  id "))
        #expect(text.contains("Night Song — Another Band\n\n  id "))
        #expect(text.hasPrefix("Lyrics is clipped to \(ToolCatalog.lyricsClipWidth) characters in each row."))
    }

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

    @Test("music_create_playlist makes exactly one playlist and returns its id")
    func createPlaylistCreatesOne() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.createPlaylistName, ["name": .string("ZZTest Fixture")], store: store)
        #expect(!isError)
        #expect(store.createdPlaylists == ["ZZTest Fixture"])
        #expect(text == "Created the playlist \"ZZTest Fixture\" (id=PL-1). It is empty.")
    }

    @Test("music_create_playlist does not refuse a name in use, because Music does not")
    func createPlaylistAllowsAnExistingName() async {
        let store = stocked()
        let (_, isError) = await call(
            ToolCatalog.createPlaylistName, ["name": "Driving"], store: store)
        #expect(!isError)
        #expect(store.createdPlaylists == ["Driving"])
    }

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
            #expect(text.hasPrefix("'\(playlist.name)' cannot be changed by this call: \(reason)\n\n"), "\(text)")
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
        #expect(
            text
                == "Added 2 tracks to \"Driving\" (id=PL1). Nothing already in it was changed.\n\nTracks:\n  Low Tide — Invented Band · id=T1\n  Sandy Shore — Invented Band · id=T2")
        #expect(store.playlistTracks["PL1"] == ["T3", "T1", "T2"])
    }

    @Test("music_add_to_playlist names every id that did not go in, apart from those it added")
    func addToPlaylistNamesWhatDidNotGoIn() async {
        let store = stocked()
        store.refusedByMusic = ["T2"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": "PL1", "track_ids": ["T1", "GONE", "T2"]], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("Added 1 track to \"Driving\" (id=PL1)."))
        #expect(text.contains("1 id did not resolve and was skipped:\n  GONE\n"))
        #expect(
            text.hasSuffix(
                "Music did not confirm adding 1 track:\n  Sandy Shore — Invented Band · id=T2\n\nIt may still have gone in. Read the playlist "
                    + "with music_get_playlist before adding it again, or it goes in twice."))
        #expect(store.playlistTracks["PL1"] == ["T1"])
    }

    @Test("music_add_to_playlist appends a second copy of a track already there")
    func addToPlaylistDuplicates() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T1"]
        let (text, isError) = await call(
            ToolCatalog.addToPlaylistName,
            ["playlist_id": .string("PL1"), "track_ids": .array([.string("T1")])],
            store: store)
        #expect(!isError)
        #expect(store.playlistTracks["PL1"] == ["T1", "T1"])
        #expect(
            text
                == "Added 1 track to \"Driving\" (id=PL1). Nothing already in it was changed.\n\nTracks:\n  Low Tide — Invented Band · id=T1")
    }

    @Test("music_control sends the command it was given and reports the player after")
    func controlPassesTheCommand() async {
        let store = stocked()
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 3, playlistName: "Driving", track: store.tracksValue[1])
        let (text, isError) = await call(
            ToolCatalog.controlName, ["command": .string("pause")], store: store)
        #expect(!isError)
        #expect(store.commands == [.pause])
        #expect(text.hasPrefix("Sent pause.\n\nPAUSED · Sandy Shore — Invented Band"))
    }

    @Test("music_control takes every transport command")
    func controlCommands() async {
        let store = stocked()
        for command in PlaybackCommand.allCases {
            let (_, isError) = await call(
                ToolCatalog.controlName, ["command": .string(command.rawValue)], store: store)
            #expect(!isError, "\(command)")
        }
        #expect(store.commands == PlaybackCommand.allCases)
    }

    @Test("A command Music refuses is reported as an error, not as the state it left")
    func controlFailureIsReported() async {
        let store = stocked()
        store.failure = ToolError.storeFailure("Music did not confirm an Apple event (error -1712): timed out")
        let (text, isError) = await call(ToolCatalog.controlName, ["command": "next_track"], store: store)
        #expect(isError)
        #expect(text == "Music returned an error: Music did not confirm an Apple event (error -1712): timed out")
        #expect(store.commands.isEmpty)
    }

    @Test("music_update_player sets only what it is given, moves a volume into range and says so")
    func updatePlayerSetsWhatIsGiven() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.updatePlayerName,
            ["sound_volume": 150, "mute": true, "player_position": 12.5], store: store)
        #expect(!isError)
        #expect(store.playerChanges.count == 1)
        #expect(store.playerChanges.first?.soundVolume == 100)
        #expect(store.playerChanges.first?.mute == true)
        #expect(store.playerChanges.first?.playerPosition == 12.5)
        #expect(store.playerChanges.first?.shuffleEnabled == nil)
        #expect(text.hasPrefix("sound_volume=150 is outside 0–100; 100 was used.\n\nPlayer settings changed."))
    }

    @Test("music_update_player refuses an empty call and says which settings Music did not keep")
    func updatePlayerRefusalsAndVerification() async {
        let store = stocked()
        let empty = await call(ToolCatalog.updatePlayerName, store: store)
        #expect(empty.isError && empty.text.hasPrefix("music_update_player was given nothing to change."))
        #expect(store.playerChanges.isEmpty)

        store.keepsChanges = false
        let (text, isError) = await call(
            ToolCatalog.updatePlayerName,
            ["sound_volume": 80, "mute": true, "shuffle_enabled": true, "eq_enabled": true], store: store)
        #expect(!isError)
        #expect(
            text.contains("Music did not keep sound_volume, mute, shuffle_enabled, eq_enabled after music_update_player."))
    }

    @Test("music_play plays what it is given and refuses two things at once")
    func playRoutes() async {
        let store = stocked()
        _ = await call(ToolCatalog.playName, ["track_id": "T1", "once": true], store: store)
        _ = await call(ToolCatalog.playName, ["playlist_id": "PL1"], store: store)
        _ = await call(ToolCatalog.playName, store: store)
        #expect(store.played.count == 3)
        #expect(store.played[0].track == "T1" && store.played[0].playlist == nil && store.played[0].once)
        #expect(store.played[1].playlist == "PL1" && !store.played[1].once)
        #expect(store.played[2].track == nil && store.played[2].playlist == nil)

        let both = await call(
            ToolCatalog.playName, ["track_id": "T1", "playlist_id": "PL1"], store: store)
        #expect(both.isError && both.text == "Pass exactly one of: track_id, playlist_id.")
        #expect(store.played.count == 3)
    }

    @Test("music_update_track sets the properties given, answers with the record and names what was not kept")
    func updateTrackWrites() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.updateTrackName,
            ["id": "T1", "rating": 80, "favorited": true, "lyrics": "la la"],
            store: store)
        #expect(!isError)
        #expect(store.trackChanges.count == 1)
        #expect(store.trackChanges.first?.changes["rating"] == .integer(80))
        #expect(store.trackChanges.first?.changes["name"] == nil)
        #expect(store.trackChanges.first?.changes["artist"] == nil)
        #expect(text.hasPrefix("Low Tide — Invented Band"))
        #expect(text.contains("la la"))
        #expect(!text.contains("did not keep"))

        store.keepsChanges = false
        let unkept = await call(
            ToolCatalog.updateTrackName, ["id": "T2", "genre": "Jazz", "year": 1999], store: store)
        #expect(unkept.text.contains("Music did not keep genre, year after music_update_track."))
    }

    @Test("music_update_track clears a text property with an empty text, refuses an empty call and an unknown id")
    func updateTrackEdges() async {
        let store = stocked()
        let cleared = await call(ToolCatalog.updateTrackName, ["id": "T1", "comment": ""], store: store)
        #expect(!cleared.isError)
        #expect(store.trackChanges.first?.changes["comment"] == .text(""))

        let empty = await call(ToolCatalog.updateTrackName, ["id": "T1"], store: store)
        #expect(empty.isError && empty.text.hasPrefix("music_update_track was given nothing to change."))

        let unknown = await call(ToolCatalog.updateTrackName, ["id": "NOPE", "rating": 20], store: store)
        #expect(unknown.isError && unknown.text.hasPrefix("The library holds no track with id 'NOPE'."))

        let long = await call(
            ToolCatalog.updateTrackName,
            ["id": "T1", "comment": .string(String(repeating: "x", count: ToolCatalog.longestText + 1))],
            store: store)
        #expect(long.isError && long.text.hasPrefix("Argument 'comment' is not valid: at most"))
    }

    @Test("music_rename_track changes the title only when the name matches, and music_update_track refuses a title")
    func renameTrack() async {
        let store = stocked()
        let renamed = await call(
            ToolCatalog.renameTrackName,
            ["id": "T1", "expected_name": "low tide — invented band", "name": "High Tide"], store: store)
        #expect(!renamed.isError)
        #expect(store.trackChanges.count == 1)
        #expect(store.trackChanges.first?.changes == ["name": .text("High Tide")])
        #expect(renamed.text.hasSuffix("Previous values, before this change:\n  name: \"Low Tide\""))

        let mismatch = await call(
            ToolCatalog.renameTrackName,
            ["id": "T2", "expected_name": "Low Tide — Invented Band", "name": "Other"], store: store)
        #expect(mismatch.isError && mismatch.text.contains("Nothing was changed."))
        #expect(mismatch.text.contains("'Sandy Shore — Invented Band'") && mismatch.text.contains("Nothing was changed."))
        #expect(store.trackChanges.count == 1)

        let empty = await call(
            ToolCatalog.renameTrackName,
            ["id": "T1", "expected_name": "High Tide — Invented Band", "name": ""], store: store)
        #expect(empty.isError && empty.text == "Argument 'name' is not valid: it is empty")
        #expect(store.trackChanges.count == 1)

        let viaUpdate = await call(ToolCatalog.updateTrackName, ["id": "T1", "name": "Sneaky"], store: store)
        #expect(viaUpdate.isError && viaUpdate.text.contains("does not rename"))
        #expect(viaUpdate.text.contains(ToolCatalog.renameTrackName) && viaUpdate.text.contains("Nothing was changed."))
        #expect(store.trackChanges.count == 1)
    }

    @Test("music_rename_playlist changes the name only when it matches, and music_update_playlist refuses a name")
    func renamePlaylist() async {
        let store = stocked()
        store.playlistsValue.append(
            PlaylistInfo(persistentID: "PL3", name: "Library", trackCount: 3, duration: 0, specialKind: "Library"))
        let renamed = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL1", "expected_name": " driving ", "name": "Road"], store: store)
        #expect(!renamed.isError)
        #expect(store.playlistChanges.first?.changes == ["name": .text("Road")])

        let mismatch = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL2", "expected_name": "Driving", "name": "Other"], store: store)
        #expect(mismatch.isError && mismatch.text.contains("Nothing was changed."))
        #expect(store.playlistChanges.count == 1)

        let library = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL3", "expected_name": "Library", "name": "Mine"], store: store)
        #expect(library.isError && library.text.hasPrefix("'Library' cannot be changed by this call"))
        #expect(store.playlistChanges.count == 1)

        let viaUpdate = await call(ToolCatalog.updatePlaylistName, ["id": "PL1", "name": "Sneaky"], store: store)
        #expect(viaUpdate.isError && viaUpdate.text.contains("does not rename"))
        #expect(viaUpdate.text.contains(ToolCatalog.renamePlaylistName))
        #expect(store.playlistChanges.count == 1)

        store.keepsChanges = false
        let unkept = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL1", "expected_name": "Road", "name": "Again"], store: store)
        #expect(unkept.text.contains("Music did not keep name after music_rename_playlist."))
    }

    @Test("music_update_playlist refuses a playlist Music maintains")
    func updatePlaylistRefusals() async {
        let store = stocked()
        store.playlistsValue.append(
            PlaylistInfo(persistentID: "PL3", name: "Library", trackCount: 3, duration: 0, specialKind: "Library"))
        let library = await call(
            ToolCatalog.updatePlaylistName, ["id": "PL3", "description": "Mine"], store: store)
        #expect(library.isError && library.text.hasPrefix("'Library' cannot be changed by this call"))
        store.playlistsValue.append(
            PlaylistInfo(persistentID: "PL4", name: "Mix", trackCount: 3, duration: 0, isGenius: true))
        let genius = await call(
            ToolCatalog.updatePlaylistName, ["id": "PL4", "description": "Mine"], store: store)
        #expect(genius.isError && genius.text.hasPrefix("'Mix' cannot be changed by this call"))
        let smart = await call(
            ToolCatalog.updatePlaylistName, ["id": "PL2", "description": "Rules"], store: store)
        #expect(!smart.isError)
        #expect(store.playlistChanges.count == 1)

        store.keepsChanges = false
        let unkept = await call(
            ToolCatalog.updatePlaylistName, ["id": "PL1", "description": "Again"], store: store)
        #expect(unkept.text.contains("Music did not keep description after music_update_playlist."))
    }

    @Test("music_list_airplay_devices and music_list_eq_presets list and page what Music holds")
    func devicesAndPresets() async {
        let store = stocked()
        store.devices = [
            AirPlayDeviceInfo(name: "Kitchen", selected: true, soundVolume: 40),
            AirPlayDeviceInfo(name: "Study", available: false),
        ]
        store.presets = [
            EQPresetInfo(name: "Flat", modifiable: false),
            EQPresetInfo(name: "Mine", preamp: 1.5, bands: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        ]
        let devices = await call(ToolCatalog.airPlayListName, ["limit": 1], store: store)
        #expect(!devices.isError)
        #expect(devices.text.hasPrefix("Showing 1–1 of 2 devices. Pass offset=1 for the next page."))
        #expect(devices.text.contains("Kitchen · selected · available · audio · volume=40"))
        #expect(!devices.text.contains("Study"))
        let second = await call(ToolCatalog.airPlayListName, ["limit": 1, "offset": 1], store: store)
        #expect(second.text.contains("Study · not selected · unavailable"))

        let presets = await call(ToolCatalog.eqListName, store: store)
        #expect(presets.text.contains("Flat · built in"))
        #expect(presets.text.contains("Mine · modifiable · preamp=1.5 · bands(dB)=1 2 3 4 5 6 7 8 9 10"))
    }

    @Test("music_update_airplay_device selects, sets a volume, and refuses an unknown or ambiguous name")
    func updateAirPlay() async {
        let store = stocked()
        store.devices = [
            AirPlayDeviceInfo(name: "Kitchen"), AirPlayDeviceInfo(name: "Twin"),
            AirPlayDeviceInfo(name: "Twin"),
        ]
        let (text, isError) = await call(
            ToolCatalog.updateAirPlayName,
            ["name": "Kitchen", "selected": true, "sound_volume": 30], store: store)
        #expect(!isError)
        #expect(text.contains("Kitchen · selected") && text.contains("volume=30"))

        let unknown = await call(ToolCatalog.updateAirPlayName, ["name": "Nope", "selected": true], store: store)
        #expect(unknown.isError && unknown.text.hasPrefix("Nothing is called 'Nope'."))
        let ambiguous = await call(ToolCatalog.updateAirPlayName, ["name": "Twin", "selected": true], store: store)
        #expect(ambiguous.isError && ambiguous.text.hasPrefix("More than one is called 'Twin'"))
        let empty = await call(ToolCatalog.updateAirPlayName, ["name": "Kitchen"], store: store)
        #expect(empty.isError && empty.text.hasPrefix("music_update_airplay_device was given nothing"))
    }

    @Test("music_update_eq_preset changes the levels given, moves them into range and refuses a built-in preset")
    func updateEQ() async {
        let store = stocked()
        store.presets = [
            EQPresetInfo(name: "Flat", modifiable: false), EQPresetInfo(name: "Mine"),
        ]
        let (text, isError) = await call(
            ToolCatalog.updateEQName,
            ["name": "Mine", "preamp": 20.0, "band_3": -4.5, "band_10": 6], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("preamp=20.0 is outside -12.0–12.0; 12.0 was used.\n\n"))
        #expect(text.contains("preamp=12"))
        #expect(text.contains("bands(dB)=0 0 -4.5 0 0 0 0 0 0 6"))

        let builtIn = await call(ToolCatalog.updateEQName, ["name": "Flat", "preamp": 1.0], store: store)
        #expect(builtIn.isError && builtIn.text.contains("built-in preset"))
        let empty = await call(ToolCatalog.updateEQName, ["name": "Mine"], store: store)
        #expect(empty.isError && empty.text.hasPrefix("music_update_eq_preset was given nothing"))

        store.keepsChanges = false
        let unkept = await call(ToolCatalog.updateEQName, ["name": "Mine", "band_1": 3], store: store)
        #expect(unkept.text.contains("Music did not keep band_1 after music_update_eq_preset."))
    }

    @Test("A long record returned by music_update_track points at music_get_track for the rest")
    func updateTrackLongRecord() async {
        let store = stocked()
        store.lyricsValue = ""
        let long = String(repeating: "la ", count: 3_333)
        let (text, isError) = await call(
            ToolCatalog.updateTrackName, ["id": "T1", "lyrics": .string(long)], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("Characters 1–\(ToolCatalog.defaultMaxCharacters) of "))
        #expect(text.contains("Read the rest with music_get_track (ids=[\"T1\"], character_offset=\(ToolCatalog.defaultMaxCharacters))."))
        #expect(!text.contains("Pass character_offset"))
    }

    @Test("music_get_track refuses an empty list of ids")
    func emptyIDListIsRefused() async {
        let (text, isError) = await call(ToolCatalog.trackGetName, ["ids": []], store: stocked())
        #expect(isError && text == "Missing required argument 'ids'.")
    }

    @Test("music_update_eq_preset has ten bands and no eleventh")
    func equaliserStopsAtTenBands() async {
        let store = stocked()
        store.presets = [EQPresetInfo(name: "Mine")]
        let (text, isError) = await call(
            ToolCatalog.updateEQName, ["name": "Mine", "band_11": 1.0], store: store)
        #expect(isError && text.hasPrefix("'band_11' is not an argument of music_update_eq_preset."))
        #expect(store.presets[0].bands.count == 10)
    }

    @Test("music_update_airplay_device moves a volume into range and says so")
    func airPlayVolumeIsMoved() async {
        let store = stocked()
        store.devices = [AirPlayDeviceInfo(name: "Kitchen")]
        let (text, isError) = await call(
            ToolCatalog.updateAirPlayName, ["name": "Kitchen", "sound_volume": 101], store: store)
        #expect(!isError)
        #expect(text.hasPrefix("sound_volume=101 is outside 0–100; 100 was used.\n\n"))
        #expect(text.contains("volume=100"))
    }

    @Test("music_download needs exactly one id")
    func downloadNeedsOneID() async {
        let store = stocked()
        let ok = await call(ToolCatalog.downloadName, ["playlist_id": "PL1"], store: store)
        #expect(!ok.isError && store.downloads.count == 1)
        for arguments: [String: Value] in [[:], ["track_id": "T1", "playlist_id": "PL1"]] {
            let (text, isError) = await call(ToolCatalog.downloadName, arguments, store: store)
            #expect(isError && text == "Pass exactly one of: track_id, playlist_id.")
        }
        #expect(store.downloads.count == 1)
    }

    @Test("music_delete_track removes one entry of a track from a playlist, with confirm=true, and nothing else")
    func deleteTrackNeedsConfirmation() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T1", "T1", "T2"]
        for confirm: [String: Value] in [[:], ["confirm": false]] {
            var arguments: [String: Value] = [
                "id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band", "Driving"],
            ]
            arguments.merge(confirm) { $1 }
            let (text, isError) = await call(ToolCatalog.deleteTrackName, arguments, store: store)
            #expect(isError)
            #expect(text.hasPrefix("music_delete_playlist_track permanently removes one entry"))
        }
        #expect(store.removals.isEmpty)

        let (text, isError) = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band", "Driving"], "confirm": true], store: store)
        #expect(!isError)
        #expect(store.removals.count == 1)
        #expect(store.playlistTracks["PL1"] == ["T1", "T2"])
        #expect(text.contains("1 entry of it remains") && text.contains("stays in the library"))
        #expect(store.tracksValue.count == 3)
    }

    @Test("music_delete_track refuses a playlist Music maintains, so it never removes a track from the library")
    func deleteTrackRefusesLibrary() async {
        let store = stocked()
        store.playlistsValue.append(
            PlaylistInfo(persistentID: "PL3", name: "Library", trackCount: 3, duration: 0, specialKind: "Library"))
        let (text, isError) = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T1", "playlist_id": "PL3", "expected_names": ["Low Tide — Invented Band", "Library"], "confirm": true], store: store)
        #expect(isError && text.hasPrefix("'Library' cannot be changed by this call"))
        #expect(store.removals.isEmpty)
    }

    @Test("The deletes name what they could not find and remove nothing")
    func deletesRefuseUnknownThings() async {
        let store = stocked()
        store.playlistTracks["PL1"] = ["T1"]
        let playlist = await call(
            ToolCatalog.deletePlaylistName, ["id": "PL9", "expected_name": "Nothing", "confirm": true], store: store)
        #expect(playlist.isError && playlist.text.hasPrefix("No playlist carries id 'PL9'."))
        let inUnknown = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T1", "playlist_id": "PL9", "expected_names": ["Low Tide — Invented Band", "Nothing"], "confirm": true],
            store: store)
        #expect(inUnknown.isError && inUnknown.text.hasPrefix("No playlist carries id 'PL9'."))
        let notThere = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T2", "playlist_id": "PL1", "expected_names": ["Sandy Shore — Invented Band", "Driving"], "confirm": true],
            store: store)
        #expect(notThere.isError && notThere.text.hasPrefix("The playlist 'Driving' holds no entry of the track 'T2'."))
        #expect(!notThere.text.contains("library holds no track"))
        #expect(store.removals.isEmpty && store.deletedPlaylists.isEmpty)
        #expect(store.playlistTracks["PL1"] == ["T1"])
    }

    @Test("music_delete_playlist needs confirm=true and refuses what Music maintains, a smart playlist excepted")
    func deletePlaylistNeedsConfirmation() async {
        let store = stocked()
        store.playlistsValue += [
            PlaylistInfo(persistentID: "PL3", name: "Library", trackCount: 3, duration: 0, specialKind: "Library"),
            PlaylistInfo(persistentID: "PL4", name: "Mix", trackCount: 3, duration: 0, isGenius: true),
        ]
        let refused = await call(
            ToolCatalog.deletePlaylistName, ["id": "PL1", "expected_name": "Driving"], store: store)
        #expect(refused.isError && refused.text.hasPrefix("music_delete_playlist permanently removes"))
        #expect(store.deletedPlaylists.isEmpty)

        for (maintained, name) in [("PL3", "Library"), ("PL4", "Mix")] {
            let result = await call(
                ToolCatalog.deletePlaylistName,
                ["id": .string(maintained), "expected_name": .string(name), "confirm": true], store: store)
            #expect(result.isError && result.text.contains("cannot be changed by this call"), "\(maintained)")
        }
        #expect(store.deletedPlaylists.isEmpty)

        let smart = await call(
            ToolCatalog.deletePlaylistName, ["id": "PL2", "expected_name": "Top Rated", "confirm": true],
            store: store)
        #expect(!smart.isError && store.deletedPlaylists == ["PL2"])

        let (text, isError) = await call(
            ToolCatalog.deletePlaylistName,
            ["id": "PL1", "expected_name": "  driving ", "confirm": true], store: store)
        #expect(!isError)
        #expect(store.deletedPlaylists == ["PL2", "PL1"])
        #expect(text == "Deleted the playlist \"Driving\" (id=PL1), which held 2 tracks. The tracks stay in the library.")
    }

    @Test("A store failure is reported rather than swallowed")
    func storeFailureIsReported() async {
        let store = stocked()
        store.failure = ToolError.storeFailure("Music stopped responding")
        let (text, isError) = await call(ToolCatalog.tracksName, store: store)
        #expect(isError)
        #expect(text == "Music returned an error: Music stopped responding")
    }

    @Test("music_search passes the text area, and refuses one Music does not have")
    func searchArea() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.searchName, ["query": "Tide", "only": "Names"], store: store)
        #expect(!isError)
        #expect(store.searches.first?.area == "names")
        #expect(text.contains("names only"))
        let bad = await call(ToolCatalog.searchName, ["query": "x", "only": "lyrics"], store: store)
        #expect(bad.isError && bad.text.contains("expected one of: albums, all, artists, composers, displayed, names"))
    }

    @Test("music_update_player sets shuffle mode and repeat and refuses unknown ones")
    func shuffleAndRepeat() async {
        let store = stocked()
        let (_, isError) = await call(
            ToolCatalog.updatePlayerName, ["shuffle_mode": "albums", "song_repeat": "one"], store: store)
        #expect(!isError)
        #expect(store.playerChanges.first?.shuffleMode == "albums")
        #expect(store.playerChanges.first?.songRepeat == "one")
        let bad = await call(ToolCatalog.updatePlayerName, ["song_repeat": "twice"], store: store)
        #expect(bad.isError && bad.text.contains("expected one of: off, one, all"))
    }

    @Test("music_update_track writes every kind of property through one table and checks the read-back")
    func updateTrackEveryKind() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.updateTrackName,
            [
                "id": "T1", "grouping": "Act I", "media_kind": "TV show", "start_time": 12.5,
                "gapless": true, "volume_adjustment": -20, "played_date": "2026-08-12T09:00:00Z",
                "sort_composer": "Zed", "episode_number": 4,
            ], store: store)
        #expect(!isError)
        let changes = store.trackChanges.first?.changes ?? [:]
        #expect(changes["grouping"] == .text("Act I"))
        #expect(changes["mediaKind"] == .choice("TV show"))
        #expect(changes["start"] == .real(12.5))
        #expect(changes["gapless"] == .boolean(true))
        #expect(changes["volumeAdjustment"] == .integer(-20))
        #expect(changes["sortComposer"] == .text("Zed"))
        #expect(changes["episodeNumber"] == .integer(4))
        #expect(changes["playedDate"] == .date(Date(timeIntervalSince1970: 1_786_525_200)))
        #expect(!text.contains("did not keep"))

        store.keepsChanges = false
        let unkept = await call(
            ToolCatalog.updateTrackName,
            ["id": "T1", "media_kind": "movie", "finish_time": 3.0], store: store)
        #expect(unkept.text.contains("Music did not keep finish_time, media_kind after music_update_track."))

        let wrong = await call(ToolCatalog.updateTrackName, ["id": "T1", "media_kind": "podcast"], store: store)
        #expect(wrong.isError && wrong.text.contains("expected one of: song, music video, movie, TV show, unknown"))
    }

    @Test("music_get_track reads every property for one id and none of the extras for several")
    func trackExtras() async {
        let store = stocked()
        store.extrasByID["T1"] = [
            "grouping": .text("Act I"), "mediaKind": .choice("movie"), "gapless": .boolean(false),
            "start": .real(0), "work": .text(""),
        ]
        let one = await call(ToolCatalog.trackGetName, ["ids": ["T1"]], store: store)
        #expect(one.text.contains("grouping") && one.text.contains("Act I"))
        #expect(one.text.contains("media_kind") && one.text.contains("movie"))
        #expect(!one.text.contains("gapless") && !one.text.contains("work"))
        let several = await call(ToolCatalog.trackGetName, ["ids": ["T1", "T2"]], store: store)
        #expect(!several.text.contains("Act I"))
        #expect(store.includedExtras == [true, false, false])
    }

    @Test("music_create_playlist makes folder playlists, and music_move_playlist moves only into one")
    func folders() async {
        let store = stocked()
        let created = await call(
            ToolCatalog.createPlaylistName, ["name": "Genres", "folder": true], store: store)
        #expect(!created.isError && created.text == "Created the folder playlist \"Genres\" (id=PL-1). It is empty.")
        #expect(store.createdFolders == [true])

        let moved = await MusicMCPCoreTests.call(
            ToolCatalog.movePlaylistName,
            ["id": "PL1", "folder_id": "PL-1", "expected_name": "Driving"], store: store)
        #expect(
            !moved.isError
                && moved.text
                    == "Moved the playlist \"Driving\" (id=PL1) into the folder \"Genres\" (id=PL-1), out of the top level.")
        #expect(moved.objects.map(\.name) == ["Driving", "Genres"])
        #expect(store.movedPlaylists.first?.folder == "PL-1")

        let plain = await call(
            ToolCatalog.movePlaylistName,
            ["id": "PL1", "folder_id": "PL2", "expected_name": "Driving"], store: store)
        #expect(plain.isError && plain.text.contains("is not a folder playlist"))

        let mismatch = await MusicMCPCoreTests.call(
            ToolCatalog.movePlaylistName,
            ["id": "PL1", "folder_id": "PL-1", "expected_name": "Road Trip"], store: store)
        #expect(mismatch.isError && mismatch.text.hasPrefix("The playlist is named 'Driving', not 'Road Trip'. Nothing was changed."))
        #expect(mismatch.objects.map(\.name) == ["Driving"])
        #expect(store.movedPlaylists.count == 1)
    }

    @Test("music_update_playlist writes the description and flags, and checks the read-back")
    func playlistProperties() async {
        let store = stocked()
        let (text, isError) = await call(
            ToolCatalog.updatePlaylistName,
            ["id": "PL1", "description": "Road songs", "favorited": true, "shared": false], store: store)
        #expect(!isError)
        #expect(store.playlistChanges.first?.changes["description"] == .text("Road songs"))
        #expect(text.contains("description") && text.contains("Road songs"))
        let empty = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL1", "expected_name": "Driving", "name": ""], store: store)
        #expect(empty.isError && empty.text == "Argument 'name' is not valid: it is empty")
    }

    @Test("music_list_sources lists what Music reports")
    func sources() async {
        let store = stocked()
        store.sourcesValue = [
            SourceInfo(persistentID: "S1", name: "Library"),
            SourceInfo(persistentID: "S2", name: "Disc", kind: "audio CD", capacity: 700 * 1_048_576, freeSpace: 0),
        ]
        let (text, isError) = await call(ToolCatalog.sourcesName, store: store)
        #expect(!isError)
        #expect(text.contains("Library · library · id=S1"))
        #expect(text.contains("Disc · audio CD · capacity=700.0 MB"))
    }

    @Test("Artwork is listed, saved straight to Downloads with its real type, and set from the chosen folders")
    func artwork() async {
        let store = stocked()
        store.artworksValue = [ArtworkInfo(index: 1, description: "Front", kind: 1, bytes: 3)]
        let files = FakeFileAccess()
        files.files["/Users/user/Downloads/cover.png"] = Data([0x89, 0x50, 0x4E, 0x47, 1])

        let listed = await MusicMCPCoreTests.call(
            ToolCatalog.artworkListName, ["track_id": "T1"], store: store, files: files)
        #expect(listed.text.contains("1. kind=1 · 3 bytes · description=Front"))
        #expect(listed.text.hasPrefix("1 artwork of \"Low Tide — Invented Band\" (id=T1), in Music's order."))
        #expect(listed.objects.map(\.name) == ["Low Tide — Invented Band"])

        let saved = await MusicMCPCoreTests.call(
            ToolCatalog.saveArtworkName, ["track_id": "T1"], store: store, files: files)
        #expect(!saved.isError)
        #expect(files.saved.first?.name == "Low Tide — Invented Band artwork 1.jpg")
        #expect(
            saved.text
                == "Saved artwork 1 of \"Low Tide — Invented Band\" (id=T1) (3 bytes) to /Users/user/Downloads/Low Tide — Invented Band artwork 1.jpg."
        )

        let beyond = await MusicMCPCoreTests.call(
            ToolCatalog.saveArtworkName, ["track_id": "T1", "index": 2], store: store, files: files)
        #expect(beyond.isError && beyond.text.hasPrefix("The item holds 1 artwork, so index 2 does not exist."))

        let set = await MusicMCPCoreTests.call(
            ToolCatalog.updateArtworkName,
            ["track_id": "T1", "path": "/Users/user/Downloads/cover.png", "confirm": true], store: store,
            files: files)
        #expect(
            !set.isError
                && set.text == "Added one artwork of \"Low Tide — Invented Band\" (id=T1). The item now holds 2 artworks.")
        #expect(store.artworkSets.first?.index == nil)
        #expect(store.artworkSets.first?.bytes.count == 5)

        let replace = await MusicMCPCoreTests.call(
            ToolCatalog.updateArtworkName,
            ["playlist_id": "PL1", "path": "/Users/user/Downloads/cover.png", "index": 1, "confirm": true],
            store: store, files: files)
        #expect(replace.text.hasPrefix("Replaced artwork 1 of \"Driving\" (id=PL1)."))

        let outside = await MusicMCPCoreTests.call(
            ToolCatalog.updateArtworkName,
            ["track_id": "T1", "path": "/etc/hosts", "confirm": true], store: store, files: files)
        #expect(outside.isError && outside.text.contains("is outside the folders this server may read"))
        #expect(outside.text.contains("/Users/user/Downloads and /Users/user/Music"))

        let unconfirmed = await MusicMCPCoreTests.call(
            ToolCatalog.updateArtworkName,
            ["track_id": "T1", "path": "/Users/user/Downloads/cover.png"], store: store, files: files)
        #expect(unconfirmed.isError && unconfirmed.text.hasPrefix("music_update_artwork replaces an artwork piece"))
        #expect(store.artworkSets.count == 2)

        let neither = await MusicMCPCoreTests.call(ToolCatalog.artworkListName, store: store, files: files)
        #expect(neither.isError && neither.text == "Pass exactly one of: track_id, playlist_id.")
    }

    @Test("A playlist export is returned as text in a window, or saved as a new file in Downloads")
    func exports() async {
        let store = stocked()
        store.exportText = String(repeating: "#EXTINF ", count: 2_000)
        let files = FakeFileAccess()
        let text = await MusicMCPCoreTests.call(
            ToolCatalog.exportName, ["id": "PL1", "format": "m3u8"], store: store, files: files)
        #expect(text.text.hasPrefix("Characters 1–\(ToolCatalog.defaultMaxCharacters) of 16000. Pass character_offset=\(ToolCatalog.defaultMaxCharacters) for the rest."))
        #expect(store.exports.first?.format == "M3U8")
        #expect(files.saved.isEmpty)

        let saved = await MusicMCPCoreTests.call(
            ToolCatalog.saveExportName, ["id": "PL1", "format": "XML"], store: store, files: files)
        #expect(!saved.isError)
        #expect(files.saved.first?.name == "Driving export.xml")
        #expect(files.saved.first?.data.count == 16_000)
        #expect(saved.text.contains("/Users/user/Downloads/Driving export.xml"))

        let unknown = await MusicMCPCoreTests.call(
            ToolCatalog.saveExportName, ["id": "PL9"], store: store, files: files)
        #expect(unknown.isError && unknown.text.hasPrefix("No playlist carries id 'PL9'."))
    }

    @Test("music_add_files reads only from the chosen folders and passes the resolved paths")
    func addFiles() async {
        let store = stocked()
        let files = FakeFileAccess()
        files.files["/Users/user/Downloads/a.m4a"] = Data([1])
        files.files["/Users/user/Downloads/b.m4a"] = Data([2])
        let (text, isError) = await {
            let result = await MusicMCPCoreTests.call(
                ToolCatalog.addFilesName,
                ["paths": ["/Users/user/Downloads/a.m4a", "/Users/user/Downloads/b.m4a"], "playlist_id": "PL1"],
                store: store, files: files)
            return (result.text, result.isError)
        }()
        #expect(!isError)
        #expect(store.addedFiles.first?.paths.count == 2 && store.addedFiles.first?.playlist == "PL1")
        #expect(text.hasPrefix("Music imported 2 tracks from 2 files. They went into the playlist \"Driving\" (id=PL1)."))
        #expect(text.contains("New tracks:\n  a — Invented Band · id=NEW-1\n  b — Invented Band · id=NEW-2"))

        let outside = await MusicMCPCoreTests.call(
            ToolCatalog.addFilesName, ["paths": ["/Users/user/Other/a.m4a"]], store: store, files: files)
        #expect(outside.isError)
        let missing = await MusicMCPCoreTests.call(
            ToolCatalog.addFilesName, ["paths": ["/Users/user/Downloads/none.m4a"]], store: store, files: files)
        #expect(missing.isError && missing.text.contains("is not a file that exists"))
        let many = await MusicMCPCoreTests.call(
            ToolCatalog.addFilesName,
            ["paths": .array((0...ToolCatalog.addedFilesRange.upperBound).map { .string("/Users/user/Downloads/\($0)") })],
            store: store, files: files)
        #expect(many.isError && many.text.contains("one call takes at most 100"))
        #expect(store.addedFiles.count == 1)
    }

    @Test("music_convert_tracks and music_refresh_tracks name what they did and what was missing")
    func convertAndRefresh() async {
        let store = stocked()
        let convert = await call(ToolCatalog.convertName, ["ids": ["T1", "GONE"]], store: store)
        #expect(convert.text.hasPrefix("Converted 1 track.\n\nNew tracks:\n  Low Tide — Invented Band · id=T1-CONVERTED"))
        #expect(convert.text.contains("The library holds no track with:\n  GONE"))
        let refresh = await call(ToolCatalog.refreshName, ["ids": ["T2"], "confirm": true], store: store)
        #expect(refresh.text == "Refreshed 1 track.\n\nTracks:\n  Sandy Shore — Invented Band · id=T2")
        let none = await call(ToolCatalog.convertName, ["ids": []], store: store)
        #expect(none.isError)
    }

    @Test("music_reveal and music_select take one track or one playlist")
    func revealAndSelect() async {
        let store = stocked()
        _ = await call(ToolCatalog.revealName, ["track_id": "T1"], store: store)
        _ = await call(ToolCatalog.selectName, ["playlist_id": "PL1"], store: store)
        #expect(store.revealed.map(\.select) == [false, true])
        #expect(store.revealed[0].item.trackPersistentID == "T1")
        let both = await call(ToolCatalog.revealName, ["track_id": "T1", "playlist_id": "PL1"], store: store)
        #expect(both.isError && store.revealed.count == 2)
    }

    @Test("music_delete_library_track needs confirm=true and removes the track from the library")
    func deleteLibraryTrack() async {
        let store = stocked()
        let refused = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Invented Band"], store: store)
        #expect(refused.isError && refused.text.hasPrefix("music_delete_library_track permanently removes"))
        #expect(store.libraryDeletions.isEmpty)
        let mismatch = await MusicMCPCoreTests.call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Another Band", "confirm": true], store: store)
        #expect(
            mismatch.isError
                && mismatch.text.hasPrefix(
                    "The track is named 'Low Tide — Invented Band', not 'Low Tide — Another Band'. Nothing was changed."))
        #expect(mismatch.objects.map(\.name) == ["Low Tide — Invented Band"])
        #expect(store.libraryDeletions.isEmpty)
        let (text, isError) = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": " LOW TIDE — invented band ", "confirm": true], store: store)
        #expect(!isError && store.libraryDeletions == ["T1"])
        #expect(text == "Removed \"Low Tide — Invented Band\" (id=T1) from the library. It is gone from every playlist.")
        let unknown = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Invented Band", "confirm": true], store: store)
        #expect(unknown.isError && unknown.text.hasPrefix("The library holds no track with id 'T1'."))
    }

    @Test("Every writable property of the table has its dictionary term, and its own argument")
    func tableMatchesTheDictionary() throws {
        for property in PropertyTable.track {
            let term = try #require(MusicTerms.trackProperty(property.key), "track.\(property.key)")
            #expect(term.writable, "track.\(property.key) is read-only in the dictionary terms")
        }
        for property in PropertyTable.playlist {
            let term = try #require(
                (MusicTerms.playlistProperties + MusicTerms.userPlaylistProperties).first { $0.key == property.key },
                "playlist.\(property.key)")
            #expect(term.writable, "playlist.\(property.key) is read-only in the dictionary terms")
        }
        for table in [PropertyTable.track, PropertyTable.playlist] {
            #expect(Set(table.map(\.argument)).count == table.count)
            #expect(Set(table.map(\.key)).count == table.count)
        }
        let update = try #require(ToolCatalog.all().first { $0.name == ToolCatalog.updateTrackName })
        let arguments = Set(ToolCatalog.argumentNames(of: update))
        #expect(arguments == Set(PropertyTable.track.map(\.argument)).subtracting(["name"]).union(["id"]))
    }

    @Test("An empty identifier, date, path or choice is refused, never read as not given")
    func emptyValuesAreRefused() async {
        let store = stocked()
        let cases: [(tool: String, name: String, arguments: [String: Value])] = [
            (ToolCatalog.playName, "playlist_id", ["playlist_id": ""]),
            (ToolCatalog.playName, "track_id", ["track_id": "  "]),
            (ToolCatalog.tracksName, "from_date", ["from_date": ""]),
            (ToolCatalog.tracksName, "to_date", ["to_date": " "]),
            (ToolCatalog.tracksName, "playlist_id", ["playlist_id": ""]),
            (ToolCatalog.tracksName, "genre", ["genre": ""]),
            (ToolCatalog.searchName, "playlist_id", ["query": "x", "playlist_id": ""]),
            (ToolCatalog.searchName, "only", ["query": "x", "only": ""]),
            (ToolCatalog.updateArtworkName, "path", ["track_id": "T1", "path": "", "confirm": true]),
            (ToolCatalog.addFilesName, "playlist_id", ["paths": ["/Users/user/Downloads/a"], "playlist_id": ""]),
            (ToolCatalog.downloadName, "track_id", ["track_id": ""]),
            (ToolCatalog.updateTrackName, "played_date", ["id": "T1", "played_date": ""]),
            (ToolCatalog.updateTrackName, "media_kind", ["id": "T1", "media_kind": ""]),
            (ToolCatalog.updatePlayerName, "shuffle_mode", ["shuffle_mode": ""]),
            (ToolCatalog.revealName, "track_id", ["track_id": ""]),
            (ToolCatalog.exportName, "format", ["id": "PL1", "format": ""]),
        ]
        for (tool, name, arguments) in cases {
            let result = await call(tool, arguments, store: store)
            #expect(result.isError, "\(tool).\(name)")
            #expect(result.text == "Argument '\(name)' is not valid: it is empty", "\(tool).\(name): \(result.text)")
        }
        #expect(store.played.isEmpty && store.lastWalk == nil && store.downloads.isEmpty)
        #expect(store.revealed.isEmpty && store.playerChanges.isEmpty && store.trackChanges.isEmpty)
        #expect(store.addedFiles.isEmpty && store.artworkSets.isEmpty)
    }

    @Test("An empty text is a value where it has a meaning: it clears a text property")
    func emptyTextClears() async {
        let store = stocked()
        let result = await call(ToolCatalog.updateTrackName, ["id": "T1", "lyrics": ""], store: store)
        #expect(!result.isError)
        #expect(store.trackChanges.first?.changes["lyrics"] == .text(""))
    }
}
