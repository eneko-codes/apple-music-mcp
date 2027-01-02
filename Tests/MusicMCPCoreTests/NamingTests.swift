import Foundation
import Testing

@testable import MusicMCPCore

@Suite("Names beside ids, expected names, receipts and what the server may reach")
struct NamingTests {

    private func stocked() -> FakeMusicStore {
        let store = FakeMusicStore()
        store.tracksValue = [
            .fixture(id: "T1", name: "Low Tide", artist: "Invented Band"),
            .fixture(id: "T2", name: "Sandy Shore", artist: "Invented Band"),
            .fixture(id: "T3", name: "Night Song", artist: "Another Band", genre: "Electronic"),
        ]
        store.playlistsValue = [
            PlaylistInfo(persistentID: "PL1", name: "Driving", trackCount: 2, duration: 400),
            PlaylistInfo(persistentID: "FD", name: "Seasons", trackCount: 0, duration: 0, specialKind: "folder"),
        ]
        store.playlistTracks["PL1"] = ["T1", "T2"]
        store.presets = [EQPresetInfo(name: "My mix", modifiable: true, preamp: 1.5, bands: Array(repeating: 2, count: 10))]
        return store
    }

    private static func root(_ file: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: file)
    }

    @Test("A track is named by its title and artist, and the name stands beside every id")
    func trackNames() async {
        let store = stocked()
        let listed = await call(ToolCatalog.tracksName, ["limit": 2], store: store)
        #expect(listed.objects == [
            TouchedObject(name: "Low Tide — Invented Band", identifier: "T1"),
            TouchedObject(name: "Sandy Shore — Invented Band", identifier: "T2"),
        ])
        #expect(listed.text.contains("1. Low Tide — Invented Band\n   id=T1"))
        let playlists = await call(ToolCatalog.playlistsName, store: store)
        #expect(playlists.objects.map(\.name) == ["Driving", "Seasons"])
        #expect(playlists.text.contains("Driving") && playlists.text.contains("id=PL1"))
        #expect(Format.trackName(title: "", artist: "") == "(untitled)")
        #expect(Format.trackName(title: "Low\nTide", artist: "") == "Low Tide")
    }

    @Test("Deleting a track from a playlist refuses either name that differs, and changes nothing")
    func deleteTrackNames() async {
        let store = stocked()
        for (names, wrong) in [
            (["Low Tide — Another Band", "Driving"], "The track is named 'Low Tide — Invented Band', not 'Low Tide — Another Band'."),
            (["Low Tide — Invented Band", "Parties"], "The playlist is named 'Driving', not 'Parties'."),
        ] {
            let result = await call(
                ToolCatalog.deleteTrackName,
                ["id": "T1", "playlist_id": "PL1", "expected_names": .array(names.map { .string($0) }), "confirm": true],
                store: store)
            #expect(result.isError && result.text.hasPrefix(wrong + " Nothing was changed."), "\(result.text)")
            #expect(result.objects.map(\.name) == ["Low Tide — Invented Band", "Driving"])
            #expect(result.failure == "ToolError.nameMismatch")
        }
        #expect(store.removals.isEmpty && store.playlistTracks["PL1"] == ["T1", "T2"])

        let one = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band"], "confirm": true],
            store: store)
        #expect(one.isError && one.text.contains("exactly two names were expected"))
        #expect(store.removals.isEmpty)

        let removed = await call(
            ToolCatalog.deleteTrackName,
            [
                "id": "T1", "playlist_id": "PL1", "expected_names": ["  low tide — INVENTED band", "driving "],
                "confirm": true,
            ], store: store)
        #expect(!removed.isError)
        #expect(
            removed.text.hasPrefix(
                "Removed one entry of \"Low Tide — Invented Band\" (id=T1) from \"Driving\" (id=PL1). 0 entries of it remain"))
        #expect(removed.objects.map(\.name) == ["Low Tide — Invented Band", "Driving"])
    }

    @Test("Deleting or moving a playlist refuses a name that differs, and changes nothing")
    func playlistNames() async {
        let store = stocked()
        let delete = await call(
            ToolCatalog.deletePlaylistName,
            ["id": "PL1", "expected_name": "Road Trip", "confirm": true], store: store)
        #expect(delete.isError && delete.text.hasPrefix("The playlist is named 'Driving', not 'Road Trip'. Nothing was changed."))
        #expect(delete.objects.map(\.name) == ["Driving"])
        let move = await call(
            ToolCatalog.movePlaylistName,
            ["id": "PL1", "folder_id": "FD", "expected_name": "Road Trip"], store: store)
        #expect(move.isError && move.text.hasPrefix("The playlist is named 'Driving', not 'Road Trip'."))
        #expect(store.deletedPlaylists.isEmpty && store.movedPlaylists.isEmpty)

        let missing = await call(
            ToolCatalog.movePlaylistName, ["id": "PL1", "folder_id": "FD"], store: store)
        #expect(missing.isError && missing.text == "Missing required argument 'expected_name'.")
    }

    @Test("A missing confirmation or a wrong argument is refused before Music is looked at")
    func refusedBeforeAnythingIsRead() async {
        let store = stocked()
        store.availabilityValue = .notRunning
        let unconfirmed = await call(
            ToolCatalog.deletePlaylistName, ["id": "PL1", "expected_name": "Driving"], store: store)
        #expect(unconfirmed.failure == "ToolError.confirmationRequired")
        let stray = await call(ToolCatalog.tracksName, ["name_contains": "x"], store: store)
        #expect(stray.failure == "ToolError.unknownArgument")
        let notRunning = await call(ToolCatalog.tracksName, store: store)
        #expect(notRunning.failure == "ToolError.notAvailable")
        #expect(notRunning.text.contains("workspace_open_application") && notRunning.text.contains("com.apple.Music"))
        #expect(store.lastWalk == nil && store.deletedPlaylists.isEmpty)
    }

    @Test("An edit gives each previous value, and a replaced value is named once")
    func previousValues() async {
        let store = stocked()
        let track = await call(
            ToolCatalog.updateTrackName, ["id": "T1", "rating": 80, "comment": "Seen live"], store: store)
        #expect(!track.isError)
        #expect(track.text.hasSuffix("Previous values, before this change:\n  comment: \"\"\n  rating: 0"))
        #expect(track.objects == [TouchedObject(name: "Low Tide — Invented Band", identifier: "T1")])

        let playlist = await call(
            ToolCatalog.renamePlaylistName, ["id": "PL1", "expected_name": "Driving", "name": "Commute"], store: store)
        #expect(playlist.text.hasSuffix("Previous values, before this change:\n  name: \"Driving\""))
        #expect(playlist.objects.map(\.name) == ["Commute"])

        let preset = await call(
            ToolCatalog.updateEQName, ["name": "My mix", "preamp": 3, "band_2": -4], store: store)
        #expect(preset.text.hasSuffix("Previous levels in dB, before this change:\n  preamp: 1.5\n  band_2: 2"))
        #expect(preset.objects.map(\.name) == ["My mix"])
    }

    @Test("Playlists made, files imported and tracks added come back with their names")
    func receiptsName() async {
        let store = stocked()
        let created = await call(ToolCatalog.createPlaylistName, ["name": "Rainy Days"], store: store)
        #expect(created.objects == [TouchedObject(name: "Rainy Days", identifier: "PL-1")])

        let added = await call(
            ToolCatalog.addToPlaylistName, ["playlist_id": "PL1", "track_ids": ["T3", "GONE"]], store: store)
        #expect(added.objects.map(\.name) == ["Driving", "Night Song — Another Band"])
        #expect(added.text.contains("Night Song — Another Band · id=T3"))

        let files = FakeFileAccess()
        files.files["/Users/user/Work/harbour.m4a"] = Data([1])
        let imported = await call(
            ToolCatalog.addFilesName, ["paths": ["/Users/user/Work/harbour.m4a"]], store: store, files: files)
        #expect(imported.objects == [TouchedObject(name: "harbour — Invented Band", identifier: "NEW-1")])

        let converted = await call(ToolCatalog.convertName, ["ids": ["T1"]], store: store)
        #expect(converted.objects.map(\.identifier) == ["T1-CONVERTED"])

        let refreshed = await call(ToolCatalog.refreshName, ["ids": ["T1"], "confirm": true], store: store)
        #expect(refreshed.objects.map(\.name) == ["Low Tide — Invented Band"])

        let download = await call(ToolCatalog.downloadName, ["track_id": "T2"], store: store)
        #expect(download.text.hasPrefix("Music accepted the download request for \"Sandy Shore — Invented Band\" (id=T2)."))
        let reveal = await call(ToolCatalog.revealName, ["playlist_id": "PL1"], store: store)
        #expect(reveal.text == "Asked Music to reveal \"Driving\" (id=PL1).")
    }

    @Test("A count is worded as a person says it")
    func plurals() {
        #expect(Format.plural(0, "entry") == "0 entries")
        #expect(Format.plural(1, "entry") == "1 entry")
        #expect(Format.plural(2, "track") == "2 tracks")
    }

    @Test("Files are read from the chosen folders alone, found when asked and never at launch")
    func foldersAreResolvedWhenAsked() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("music-mcp-lazy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let access = SystemFileAccess(folders: ChosenFolders(paths: [root.path], canWrite: true))
        #expect(!FileManager.default.fileExists(atPath: root.path))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("a.m4a")
        try Data([1]).write(to: file)
        #expect(try access.readableFile(file.path, argument: "paths").hasSuffix("/a.m4a"))
        let none = SystemFileAccess(folders: ChosenFolders(paths: [], canWrite: true))
        #expect(throws: ToolError.self) { try none.readableFile(file.path, argument: "paths") }
    }

    @Test("A refusal by macOS inside a chosen folder names its path and the place in System Settings")
    func accessRefusedMessage() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("music-mcp-refused-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("closed.png")
        try Data([1]).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [root.resolvingSymlinksInPath().path], canWrite: true))
        let path = try access.readableFile(file.path, argument: "path")
        let error = #expect(throws: ToolError.self) { try access.contents(ofReadable: path, atMost: 10) }
        let message = try #require(error?.message)
        #expect(message.contains("System Settings → Privacy & Security → Files & Folders"))
        #expect(message.contains("music-mcp-refused") && message.contains("although the person chose its folder"))
    }

    @Test("The entitlements open the folders the person chooses and nothing wider")
    func entitlements() throws {
        let data = try Data(contentsOf: Self.root("Resources/entitlements.plist"))
        let granted = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(granted["com.apple.security.files.user-selected.read-write"] as? Bool == true)
        #expect(granted["com.apple.security.files.bookmarks.app-scope"] as? Bool == true)
        #expect(granted["com.apple.security.temporary-exception.apple-events"] as? [String] == ["com.apple.Music"])
        #expect(granted.keys.filter { $0.contains("absolute-path") }.isEmpty)
        #expect(granted["com.apple.security.files.user-selected.read-only"] == nil)
    }

    @Test("The extension asks for no setting and passes the server no folder")
    func manifestHasNoFolderSetting() throws {
        let data = try Data(contentsOf: Self.root("extension/manifest.json"))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect((configuration["args"] as? [String])?.isEmpty == true)
    }
}
