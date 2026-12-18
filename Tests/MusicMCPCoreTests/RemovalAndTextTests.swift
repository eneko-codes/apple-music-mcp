import Foundation
import Testing

@testable import MusicMCPCore

@Suite("Removals, artwork and long texts")
struct RemovalAndTextTests {

    private func stocked() -> FakeMusicStore {
        let store = FakeMusicStore()
        store.tracksValue = [.fixture(id: "T1"), .fixture(id: "T2", name: "Sandy Shore")]
        store.playlistsValue = [
            PlaylistInfo(persistentID: "PL1", name: "Driving", trackCount: 2, duration: 400),
            PlaylistInfo(persistentID: "LIB", name: "Library", trackCount: 2, duration: 0, specialKind: "Library"),
            PlaylistInfo(persistentID: "FD", name: "Folder", trackCount: 0, duration: 0, specialKind: "folder"),
        ]
        store.playlistTracks["PL1"] = ["T1", "T1"]
        store.playlistTracks["LIB"] = ["T1", "T2"]
        return store
    }

    @Test("A folder holding playlists is refused and nothing is deleted; an empty folder is deleted")
    func folderPlaylists() async {
        let store = stocked()
        store.playlistsInsideFolder["FD"] = 2
        let refused = await call(
            ToolCatalog.deletePlaylistName, ["id": "FD", "expected_name": "Folder", "confirm": true], store: store)
        #expect(refused.isError)
        #expect(refused.text.hasPrefix("The folder 'Folder' holds 2 playlists and was not deleted."))
        #expect(refused.text.contains("does not say what deleting a folder does to the playlists inside it"))
        #expect(store.deletedPlaylists.isEmpty)

        store.playlistsInsideFolder["FD"] = 0
        let deleted = await call(
            ToolCatalog.deletePlaylistName, ["id": "FD", "expected_name": "Folder", "confirm": true], store: store)
        #expect(!deleted.isError && deleted.text.hasPrefix("Deleted the playlist \"Folder\""))
        #expect(store.deletedPlaylists == ["FD"])
    }

    @Test("Removing from a playlist and removing from the library are different in name, wording and effect")
    func theTwoRemovalsAreNotMistaken() async {
        let tools = ToolCatalog.all()
        let fromPlaylist = tools.first { $0.name == ToolCatalog.deleteTrackName }
        let fromLibrary = tools.first { $0.name == ToolCatalog.deleteLibraryTrackName }
        #expect(fromPlaylist?.description?.contains("never removed from the library") == true)
        #expect(fromLibrary?.description?.contains("library itself") == true)
        #expect(fromLibrary?.description?.contains("every playlist") == true)

        let store = stocked()
        let needsConfirmation = await call(
            ToolCatalog.deleteTrackName,
            ["id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band", "Driving"]],
            store: store)
        #expect(needsConfirmation.text.contains("one playlist (the track stays in the library)"))
        let libraryNeedsConfirmation = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Invented Band"], store: store)
        #expect(libraryNeedsConfirmation.text.contains("from the library itself, and so from every playlist"))

        let removed = await call(
            ToolCatalog.deleteTrackName,
            [
                "id": "T1", "playlist_id": "PL1", "expected_names": ["Low Tide — Invented Band", "Driving"],
                "confirm": true,
            ], store: store)
        #expect(removed.text.contains("The track stays in the library."))
        #expect(store.removals.count == 1 && store.libraryDeletions.isEmpty)
        #expect(store.tracksValue.count == 2)
        #expect(store.playlistTracks["PL1"] == ["T1"])

        let throughTheLibraryPlaylist = await call(
            ToolCatalog.deleteTrackName,
            [
                "id": "T2", "playlist_id": "LIB", "expected_names": ["Sandy Shore — Invented Band", "Library"],
                "confirm": true,
            ], store: store)
        #expect(throughTheLibraryPlaylist.isError)
        #expect(throughTheLibraryPlaylist.text.hasPrefix("'Library' cannot be changed by this call"))
        #expect(store.tracksValue.count == 2 && store.playlistTracks["LIB"] == ["T1", "T2"])

        let elsewhere = await call(
            ToolCatalog.deleteTrackName,
            [
                "id": "T2", "playlist_id": "PL1", "expected_names": ["Sandy Shore — Invented Band", "Driving"],
                "confirm": true,
            ], store: store)
        #expect(elsewhere.text.hasPrefix("The playlist 'Driving' holds no entry of the track 'T2'."))
        #expect(elsewhere.text.contains("the library was not touched"))
        #expect(!elsewhere.text.contains("The library holds no track"))

        let gone = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Invented Band", "confirm": true], store: store)
        #expect(gone.text.hasSuffix("It is gone from every playlist."))
        #expect(store.libraryDeletions == ["T1"] && store.removals.count == 1)
        let missing = await call(
            ToolCatalog.deleteLibraryTrackName,
            ["id": "T1", "expected_name": "Low Tide — Invented Band", "confirm": true], store: store)
        #expect(missing.text.hasPrefix("The library holds no track with id 'T1'."))
    }

    @Test("Artwork is listed one page at a time, and the second page starts where the first ended")
    func artworkPages() async {
        let store = stocked()
        store.artworksValue = (1...30).map { ArtworkInfo(index: $0, description: "Piece \($0)", bytes: $0) }
        let first = await call(ToolCatalog.artworkListName, ["track_id": "T1", "limit": 10], store: store)
        #expect(first.text.hasPrefix("Showing 1–10 of 30 artworks. Pass offset=10 for the next page."))
        #expect(store.artworkWalks.last?.skip == 0 && store.artworkWalks.last?.limit == 10)
        let second = await call(
            ToolCatalog.artworkListName, ["track_id": "T1", "limit": 10, "offset": 10], store: store)
        #expect(second.text.hasPrefix("Showing 11–20 of 30 artworks."))
        #expect(second.text.contains("  11. kind=0 · 11 bytes") && !second.text.contains("  10. "))
        let beyond = await call(
            ToolCatalog.artworkListName, ["track_id": "T1", "offset": 40], store: store)
        #expect(beyond.text.hasPrefix("Showing 0 of 30 artworks: offset=40 is past the end."))
        let clamped = await call(ToolCatalog.artworkListName, ["track_id": "T1", "limit": 500], store: store)
        #expect(clamped.text.hasPrefix("limit=500 is outside 1–100; 100 was used."))
    }

    @Test("Replacing or adding artwork is read back, and a piece Music did not keep is named")
    func artworkReadBack() async throws {
        let store = stocked()
        store.artworksValue = [ArtworkInfo(index: 1)]
        let files = FakeFileAccess()
        let png = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAAC0lEQVR4nGNgYAAAAAMAASsJTYQAAAAASUVORK5CYII="))
        files.files["/Users/user/Downloads/c.png"] = png
        let arguments: [String: Value] = [
            "track_id": "T1", "path": "/Users/user/Downloads/c.png", "index": 1, "confirm": true,
        ]

        store.keptPixels = (wide: 2, high: 1)
        let kept = await call(ToolCatalog.updateArtworkName, arguments, store: store, files: files)
        #expect(!kept.isError && kept.text == "Replaced artwork 1 of \"Low Tide — Invented Band\" (id=T1). The item now holds 1 artwork.")

        store.keptPixels = (wide: 1, high: 1)
        let changed = await call(ToolCatalog.updateArtworkName, arguments, store: store, files: files)
        #expect(!changed.isError)
        #expect(changed.text.hasPrefix("Music did not keep artwork after music_update_artwork."))
        #expect(changed.text.hasSuffix("Replaced artwork 1 of \"Low Tide — Invented Band\" (id=T1). The item now holds 1 artwork."))

        store.keptPixels = (wide: 0, high: 0)
        var added = arguments
        added["index"] = nil
        let unreadable = await call(ToolCatalog.updateArtworkName, added, store: store, files: files)
        #expect(unreadable.text.hasPrefix("Music did not keep artwork after music_update_artwork."))
        #expect(unreadable.text.contains("Added one artwork of"))
    }

    @Test("A stream title or URL and a playlist description are clipped, and the notice says how to read them whole")
    func longTexts() async {
        let store = stocked()
        let long = String(repeating: "long ", count: 200)
        let line = long.trimmingCharacters(in: .whitespaces)
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 0, playlistName: "", track: nil,
            streamTitle: long, streamURL: "https://example.com/" + line)
        let width = ToolCatalog.longTextClipWidth
        let player = await call(ToolCatalog.playerGetName, store: store)
        #expect(player.text.hasPrefix("Stream title is clipped to \(width) characters in each row."))
        #expect(player.text.contains("Read one in full with music_get_player with text_width=\(line.count)."))
        #expect(player.text.contains("Stream URL is clipped to \(width) characters"))
        #expect(!player.text.contains(line))

        let whole = await call(
            ToolCatalog.playerGetName, ["text_width": .int(line.count + 100)], store: store)
        #expect(!whole.text.contains("is clipped"))
        #expect(whole.text.contains(line))
        let moved = await call(ToolCatalog.playerGetName, ["text_width": 0], store: store)
        #expect(moved.text.hasPrefix("text_width=0 is outside 1–20000; 1 was used."))

        store.playlistsValue[0] = PlaylistInfo(
            persistentID: "PL1", name: "Driving", trackCount: 2, duration: 400,
            detail: PlaylistDetail(description: long))
        let playlist = await call(ToolCatalog.playlistGetName, ["id": "PL1"], store: store)
        #expect(playlist.text.hasPrefix("Description is clipped to \(width) characters"))
        #expect(playlist.text.contains("music_get_playlist with text_width=\(line.count)"))
        let wholePlaylist = await call(
            ToolCatalog.playlistGetName, ["id": "PL1", "text_width": .int(line.count)], store: store)
        #expect(!wholePlaylist.text.contains("is clipped") && wholePlaylist.text.contains(line))

        let updated = await call(
            ToolCatalog.updatePlaylistName, ["id": "PL1", "description": .string(long)], store: store)
        #expect(updated.text.hasPrefix("Description is clipped to \(width) characters"))
        #expect(!updated.text.contains(line))
    }

    @Test("An AirPlay device says whether a password protects it")
    func protectedDevice() async {
        let store = stocked()
        store.devices = [
            AirPlayDeviceInfo(name: "Invented Speaker", isProtected: true),
            AirPlayDeviceInfo(name: "Invented TV"),
        ]
        let listed = await call(ToolCatalog.airPlayListName, store: store)
        let lines = listed.text.split(separator: "\n")
        #expect(lines.first { $0.contains("Invented Speaker") }?.contains("protected") == true)
        #expect(lines.first { $0.contains("Invented TV") }?.contains("protected") == false)
    }

    @Test("A text of exactly the width is whole; one character more is clipped")
    func widthEdge() async {
        let store = stocked()
        let width = ToolCatalog.longTextClipWidth
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 0, playlistName: "", track: nil,
            streamTitle: String(repeating: "t", count: width), streamURL: String(repeating: "u", count: width + 1))
        let result = await call(ToolCatalog.playerGetName, store: store)
        #expect(!result.text.contains("Stream title is clipped"))
        #expect(result.text.hasPrefix("Stream URL is clipped to \(width) characters"))
        #expect(result.text.contains("text_width=\(width + 1)."))
    }

    @Test("text_width is used at its maximum, moved and reported one past it, and past it the text is cut for good")
    func widthBounds() async {
        let store = stocked()
        let widest = ToolCatalog.textWidthRange.upperBound
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 0, playlistName: "", track: nil,
            streamTitle: String(repeating: "t", count: widest + 5))
        let atMaximum = await call(ToolCatalog.playerGetName, ["text_width": .int(widest)], store: store)
        #expect(atMaximum.text.hasPrefix("Stream title: Cut at \(widest) of \(widest + 5) characters; the rest cannot be read again."))
        #expect(atMaximum.text.utf16.count <= ToolStandard.longestResult)
        let over = await call(ToolCatalog.playerGetName, ["text_width": .int(widest + 1)], store: store)
        #expect(over.text.hasPrefix("text_width=\(widest + 1) is outside 1–\(widest); \(widest) was used."))
    }

    @Test("A player with two very long texts still fits one result, and its notice names the width shown")
    func longestPlayer() async {
        let store = stocked()
        let widest = ToolCatalog.textWidthRange.upperBound
        store.status = PlayerStatus(
            state: .playing, volume: 50, position: 0, playlistName: "", track: nil,
            streamTitle: String(repeating: "t", count: widest), streamURL: String(repeating: "u", count: widest))
        let result = await call(ToolCatalog.playerGetName, ["text_width": .int(widest)], store: store)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.hasPrefix("Cut at"))
        #expect(result.text.contains("is clipped to"))
    }

    @Test("The schemas of the two tools state the range and default of text_width that the code enforces")
    func widthSchema() throws {
        for name in [ToolCatalog.playerGetName, ToolCatalog.playlistGetName] {
            let tool = try #require(ToolCatalog.all().first { $0.name == name })
            guard case .object(let schema) = tool.inputSchema, case .object(let properties)? = schema["properties"],
                case .object(let width)? = properties["text_width"]
            else {
                Issue.record("\(name) has no text_width")
                continue
            }
            #expect(width["minimum"]?.intValue == ToolCatalog.textWidthRange.lowerBound)
            #expect(width["maximum"]?.intValue == ToolCatalog.textWidthRange.upperBound)
            #expect(width["default"]?.intValue == ToolCatalog.longTextClipWidth)
            #expect(tool.description?.contains("\(ToolCatalog.longTextClipWidth) characters") == true)
        }
    }
}
