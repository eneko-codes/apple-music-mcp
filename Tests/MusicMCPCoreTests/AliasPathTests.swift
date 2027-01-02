import Foundation
import Testing

@testable import MusicMCPCore

@Suite("A Finder alias given as a path")
struct AliasPathTests {
    private let home: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        for folder in ["Music", "Elsewhere"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    private func alias(_ name: String, of original: String) throws {
        try Data("invented".utf8).write(to: home.appendingPathComponent(original))
        let data = try home.appendingPathComponent(original).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: home.appendingPathComponent(name))
    }

    private func adding(_ name: String, to store: FakeMusicStore) async -> ToolOutput {
        let files = SystemFileAccess(folders: ChosenFolders(paths: [SystemFileAccess.canonical(home.appendingPathComponent("Music").path)], canWrite: true))
        let tools = MusicTools(store: store, files: files)
        return await tools.handle(
            ToolCall(name: "music_add_files", arguments: ["paths": [.string(home.appendingPathComponent(name).path)]]))
    }

    @Test("Music is handed the original, and the result says so")
    func followsToTheOriginal() async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try alias("Music/Song alias", of: "Music/Song.m4a")
        let store = FakeMusicStore()
        let output = await adding("Music/Song alias", to: store)
        #expect(output.text.contains("is a Finder alias of"), "\(output.text)")
        let handed = store.addedFiles.flatMap(\.paths)
        #expect(handed.count == 1 && handed.allSatisfy { $0.hasSuffix("/Music/Song.m4a") }, "\(handed)")
    }

    @Test("An original outside the folders Music may be handed is refused without its path")
    func refusesAnOriginalOutside() async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try alias("Music/Song alias", of: "Elsewhere/Hidden.m4a")
        let store = FakeMusicStore()
        let output = await adding("Music/Song alias", to: store)
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Elsewhere") && !output.text.contains("Hidden"))
        #expect(store.addedFiles.isEmpty)
    }
}
