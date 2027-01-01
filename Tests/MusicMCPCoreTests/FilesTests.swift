import Foundation
import Testing

@testable import MusicMCPCore

@Suite("Files")
struct FilesTests {

    private func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("music-mcp-files-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test("A file inside a chosen folder is readable, and nothing else is, links included")
    func scope() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let allowed = root.appendingPathComponent("allowed", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: allowed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let inside = allowed.appendingPathComponent("a.txt")
        let secret = outside.appendingPathComponent("b.txt")
        try Data([1]).write(to: inside)
        try Data([2]).write(to: secret)
        try FileManager.default.createSymbolicLink(
            at: allowed.appendingPathComponent("link.txt"), withDestinationURL: secret)

        let access = SystemFileAccess(folders: ChosenFolders(paths: [allowed.path], canWrite: true))
        #expect(try access.readableFile(inside.path, argument: "path").hasSuffix("allowed/a.txt"))
        #expect(throws: ToolError.self) { try access.readableFile(secret.path, argument: "path") }
        #expect(throws: ToolError.self) {
            try access.readableFile(allowed.appendingPathComponent("link.txt").path, argument: "path")
        }
        #expect(throws: ToolError.self) {
            try access.readableFile(allowed.path + "/../outside/b.txt", argument: "path")
        }
        #expect(throws: ToolError.self) { try access.readableFile(allowed.path, argument: "path") }
        #expect(throws: ToolError.self) { try access.readableFile("relative.txt", argument: "path") }
        #expect(throws: ToolError.self) {
            try SystemFileAccess(folders: ChosenFolders(paths: [], canWrite: true)).readableFile(inside.path, argument: "path")
        }
    }

    @Test("A file name taken from an item is one safe name")
    func names() {
        #expect(SystemFileAccess.fileName("AC/DC: Live") == "AC-DC- Live")
        #expect(SystemFileAccess.fileName("..hidden") == "hidden")
        #expect(SystemFileAccess.fileName("   ") == "music")
        #expect(SystemFileAccess.fileName(String(repeating: "n", count: 500)).count == 120)
    }

    @Test("Images are told apart by their first bytes")
    func imageTypes() {
        #expect(MusicTools.imageExtension(Data([0x89, 0x50, 0x4E, 0x47])) == "png")
        #expect(MusicTools.imageExtension(Data([0xFF, 0xD8, 0xFF])) == "jpg")
        #expect(MusicTools.imageExtension(Data([0x47, 0x49, 0x46, 0x38])) == "gif")
        #expect(MusicTools.imageExtension(Data([0x49, 0x49, 0x2A, 0x00])) == "tiff")
        #expect(MusicTools.imageExtension(Data([0x42, 0x4D])) == "bmp")
        #expect(MusicTools.imageExtension(Data([1, 2, 3])) == "bin")
    }

    private func folderTree(_ root: URL) throws -> (allowed: URL, lookalike: URL, outside: URL) {
        let allowed = root.appendingPathComponent("Allowed", isDirectory: true)
        let lookalike = root.appendingPathComponent("Allowed2", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        for directory in [allowed, lookalike, outside] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data([1]).write(to: allowed.appendingPathComponent("a.txt"))
        try Data([2]).write(to: lookalike.appendingPathComponent("b.txt"))
        try Data([3]).write(to: outside.appendingPathComponent("c.txt"))
        return (allowed, lookalike, outside)
    }

    @Test("A folder whose name only starts like a chosen one is outside it")
    func lookAlikePrefixes() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [tree.allowed.path], canWrite: true))
        #expect(throws: ToolError.self) {
            try access.readableFile(tree.lookalike.appendingPathComponent("b.txt").path, argument: "path")
        }
        #expect(throws: ToolError.self) {
            try access.readableFile(tree.allowed.path + "2/b.txt", argument: "path")
        }
        let withSlash = SystemFileAccess(folders: ChosenFolders(paths: [tree.allowed.path + "/"], canWrite: true))
        #expect(throws: ToolError.self) {
            try withSlash.readableFile(tree.lookalike.appendingPathComponent("b.txt").path, argument: "path")
        }
        #expect(try withSlash.readableFile(tree.allowed.appendingPathComponent("a.txt").path, argument: "path").hasSuffix("Allowed/a.txt"))
    }

    @Test("Dot-dot segments and links cannot leave the chosen folder, however they are combined")
    func escapes() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let link = tree.allowed.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tree.outside)
        let chained = tree.allowed.appendingPathComponent("hop", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: chained, withDestinationURL: link)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [tree.allowed.path], canWrite: true))
        let attempts = [
            link.path + "/c.txt",
            chained.path + "/c.txt",
            link.path + "/../Allowed/a.txt/../../outside/c.txt",
            tree.allowed.path + "/../outside/c.txt",
            tree.allowed.path + "/./../outside/c.txt",
            tree.allowed.path + "/a.txt/../../outside/c.txt",
            tree.outside.path + "/../Allowed2/b.txt",
            "~/../../../../../../etc/hosts",
            "/etc/hosts",
            "/",
        ]
        for attempt in attempts {
            #expect(throws: ToolError.self, "\(attempt)") { try access.readableFile(attempt, argument: "path") }
        }
        let inside = try access.readableFile(link.path + "/../a.txt", argument: "path")
        #expect(!inside.contains("outside"))
        let resolved = try access.readableFile(tree.allowed.path + "/../Allowed/a.txt", argument: "path")
        #expect(resolved.hasSuffix("Allowed/a.txt"))
    }

    @Test("A chosen folder that is itself a link is judged by where it leads, and a link out of it is refused")
    func linkedFolders() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: tree.allowed)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [alias.path], canWrite: true))
        #expect(try access.readableFile(alias.appendingPathComponent("a.txt").path, argument: "path").hasSuffix("Allowed/a.txt"))
        #expect(try access.readableFile(tree.allowed.appendingPathComponent("a.txt").path, argument: "path").hasSuffix("Allowed/a.txt"))
        #expect(throws: ToolError.self) {
            try access.readableFile(tree.outside.appendingPathComponent("c.txt").path, argument: "path")
        }
        try FileManager.default.createSymbolicLink(
            at: tree.allowed.appendingPathComponent("out.txt"),
            withDestinationURL: tree.outside.appendingPathComponent("c.txt"))
        #expect(throws: ToolError.self) {
            try access.readableFile(alias.appendingPathComponent("out.txt").path, argument: "path")
        }
    }

    @Test("A path in another letter case is the same file or no file, and never one outside the folder")
    func letterCase() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let shouting = root.appendingPathComponent("ALLOWED/a.txt").path
        let caseInsensitive = FileManager.default.fileExists(atPath: shouting)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [tree.allowed.path], canWrite: true))
        if caseInsensitive {
            #expect(try access.readableFile(shouting, argument: "path").hasSuffix("Allowed/a.txt"))
            let lowered = SystemFileAccess(folders: ChosenFolders(paths: [root.appendingPathComponent("allowed").path], canWrite: true))
            #expect(try lowered.readableFile(tree.allowed.appendingPathComponent("a.txt").path, argument: "path").hasSuffix("Allowed/a.txt"))
            #expect(throws: ToolError.self) {
                try access.readableFile(root.appendingPathComponent("ALLOWED2/b.txt").path, argument: "path")
            }
            #expect(throws: ToolError.self) {
                try access.readableFile(root.appendingPathComponent("ALLOWED/../OUTSIDE/c.txt").path, argument: "path")
            }
        } else {
            #expect(throws: ToolError.self) { try access.readableFile(shouting, argument: "path") }
        }
    }

    private func chosen() throws -> (root: URL, access: SystemFileAccess) {
        let root = try scratch()
        return (root, SystemFileAccess(folders: ChosenFolders(paths: [root.path], canWrite: true)))
    }

    @Test("A saved file is made under a hidden name and moved to its final name, and nothing visible is left over")
    func savedFile() throws {
        let (root, access) = try chosen()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try access.saveToChosenFolder(Data("one".utf8), name: "Mix export.txt")
        #expect(first == root.appendingPathComponent("Mix export.txt").path)
        #expect(try Data(contentsOf: URL(fileURLWithPath: first)) == Data("one".utf8))
        let contents = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(contents == ["Mix export.txt"])
    }

    @Test("A file that exists is never overwritten, moved or removed: the new one takes the next number")
    func existingFilesSurvive() throws {
        let (root, access) = try chosen()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("mine".utf8).write(to: root.appendingPathComponent("cover.png"))
        try Data("also mine".utf8).write(to: root.appendingPathComponent("cover 2.png"))
        let saved = try access.saveToChosenFolder(Data("new".utf8), name: "cover.png")
        #expect(saved == root.appendingPathComponent("cover 3.png").path)
        #expect(try Data(contentsOf: root.appendingPathComponent("cover.png")) == Data("mine".utf8))
        #expect(try Data(contentsOf: root.appendingPathComponent("cover 2.png")) == Data("also mine".utf8))
        #expect(try Data(contentsOf: URL(fileURLWithPath: saved)) == Data("new".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["cover 2.png", "cover 3.png", "cover.png"])
    }

    @Test("A name that looks like the hidden working name is still an ordinary visible file")
    func hiddenNamesAreNotFinalNames() throws {
        let (root, access) = try chosen()
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = try access.saveToChosenFolder(Data([1]), name: ".apple-music-mcp-ABC.txt")
        #expect(URL(fileURLWithPath: saved).lastPathComponent == "apple-music-mcp-ABC.txt")
    }

    @Test("A write that fails leaves nothing behind under any name")
    func failedWrite() throws {
        let (root, access) = try chosen()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.path)
        #expect(throws: ToolError.self) { try access.saveToChosenFolder(Data([1, 2, 3]), name: "a.txt") }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)

        let missing = SystemFileAccess(folders: ChosenFolders(paths: [root.appendingPathComponent("nowhere").path], canWrite: true))
        #expect(throws: ToolError.self) { try missing.saveToChosenFolder(Data([1]), name: "a.txt") }
    }

    @Test("A file is read through the descriptor it was checked on, only up to the limit, and only when regular")
    func boundedRead() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let access = SystemFileAccess(folders: ChosenFolders(paths: [tree.allowed.path], canWrite: true))
        let big = tree.allowed.appendingPathComponent("big.bin")
        try Data(repeating: 7, count: 100).write(to: big)
        let path = try access.readableFile(big.path, argument: "path")
        #expect(try access.contents(ofReadable: path, atMost: 100).count == 100)
        #expect(throws: ToolError.self) { try access.contents(ofReadable: path, atMost: 99) }

        let pipe = tree.allowed.appendingPathComponent("pipe")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        #expect(throws: ToolError.self) { try access.readableFile(pipe.path, argument: "path") }

        let outside = tree.outside.appendingPathComponent("c.txt").path
        #expect(throws: ToolError.self) { try access.contents(ofReadable: outside, atMost: 100) }
        let swapped = tree.allowed.appendingPathComponent("swapped.txt")
        try Data([1]).write(to: swapped)
        let checked = try access.readableFile(swapped.path, argument: "path")
        try FileManager.default.removeItem(at: swapped)
        try FileManager.default.createSymbolicLink(
            at: swapped, withDestinationURL: tree.outside.appendingPathComponent("c.txt"))
        #expect(throws: ToolError.self) { try access.contents(ofReadable: checked, atMost: 100) }
    }

    @Test("Files are saved in the folder chosen last, and with none chosen nothing is saved and the error names the tool")
    func destination() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = try folderTree(root)
        let two = SystemFileAccess(folders: ChosenFolders(paths: [tree.outside.path, tree.allowed.path], canWrite: true))
        #expect(try two.saveToChosenFolder(Data([1]), name: "new.txt") == tree.allowed.path + "/new.txt")
        let none = SystemFileAccess(folders: ChosenFolders(paths: [], canWrite: true))
        #expect(throws: ToolError.noFolderChosen) { try none.saveToChosenFolder(Data([1]), name: "new.txt") }
        #expect(ToolError.noFolderChosen.message.contains("music_choose_folder"))
    }

    @Test("A long name in a script that takes several bytes a character stays within a file name")
    func longMultibyteNames() {
        let name = SystemFileAccess.fileName(String(repeating: "音", count: 200) + ".txt")
        #expect(name.utf8.count <= 255 - 10)
        #expect(name.hasSuffix(".txt"))
    }
}
