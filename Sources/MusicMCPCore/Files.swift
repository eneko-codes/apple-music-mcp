import Foundation

public protocol FileAccess: Sendable {
    var folders: ChosenFolders { get }
    func readableFile(_ raw: String, argument: String) throws -> String
    func contents(ofReadable path: String, atMost limit: Int) throws -> Data
    func saveToChosenFolder(_ data: Data, name: String) throws -> String
}

public struct SystemFileAccess: FileAccess {
    public let folders: ChosenFolders

    public init(folders: ChosenFolders = .shared) {
        self.folders = folders
    }

    private func refusal(_ path: String) -> String {
        folders.refusal(path: URL(fileURLWithPath: path).resolvingSymlinksInPath().path, prefix: "music")
    }

    static func canonical(_ path: String) -> String {
        let resolved = URL(fileURLWithPath: UserHome.expandingTilde(in: path)).standardizedFileURL
            .resolvingSymlinksInPath().path
        let descriptor = open(resolved, O_RDONLY | O_NONBLOCK)
        guard descriptor >= 0 else { return resolved }
        defer { close(descriptor) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) != -1 else { return resolved }
        return Self.path(in: buffer)
    }

    static func path(in buffer: [CChar]) -> String {
        buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    static func contains(folder: String, path: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    func isInChosenFolder(_ path: String) -> Bool {
        folders.contains(path) || folders.paths.contains { Self.contains(folder: Self.canonical($0), path: path) }
    }

    private func followed(_ path: String) throws -> String {
        do {
            return try FinderAlias.following(path) {
                FinderAlias.processCanRead($0) && isInChosenFolder(Self.canonical($0))
            }
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    public func readableFile(_ raw: String, argument: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ToolError.badArgument(name: argument, reason: "it is empty")
        }
        let expanded = UserHome.expandingTilde(in: trimmed)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: argument,
                reason: "'\(ToolStandard.echo(trimmed))' is not absolute. Give a full path, or one starting with ~")
        }
        let path = Self.canonical(try followed(expanded))
        guard isInChosenFolder(path) else { throw ToolError.outsideFolders(reason: refusal(path)) }
        var information = stat()
        guard stat(path, &information) == 0 else {
            if errno == EPERM || errno == EACCES { throw ToolError.accessRefused(reason: refusal(path)) }
            throw ToolError.notAFile(path: trimmed)
        }
        guard information.st_mode & S_IFMT == S_IFREG else { throw ToolError.notAFile(path: trimmed) }
        return path
    }

    public func contents(ofReadable path: String, atMost limit: Int) throws -> Data {
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if errno == EPERM || errno == EACCES { throw ToolError.accessRefused(reason: refusal(path)) }
            throw ToolError.fileFailure(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        var information = stat()
        guard fcntl(descriptor, F_GETPATH, &buffer) != -1, fstat(descriptor, &information) == 0,
            information.st_mode & S_IFMT == S_IFREG,
            isInChosenFolder(Self.path(in: buffer))
        else { throw ToolError.notAFile(path: path) }
        guard information.st_size <= limit else {
            throw ToolError.badArgument(
                name: "path",
                reason: "at most \(limit) bytes were expected, and the file has \(information.st_size)")
        }
        do {
            return try handle.read(upToCount: limit + 1) ?? Data()
        } catch {
            throw failure(error, path: path)
        }
    }

    public func saveToChosenFolder(_ data: Data, name: String) throws -> String {
        guard let folder = folders.destination else { throw ToolError.noFolderChosen }
        let clean = Self.fileName(name)
        let base = (clean as NSString).deletingPathExtension
        let ext = (clean as NSString).pathExtension
        let staging = folder.appendingPathComponent(
            ".apple-music-mcp-\(UUID().uuidString)", isDirectory: false)
        do {
            try data.write(to: staging, options: .withoutOverwriting)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw failure(error, path: folder.path)
        }
        defer { try? FileManager.default.removeItem(at: staging) }
        let written = try? FileManager.default.attributesOfItem(atPath: staging.path)[.size] as? Int
        guard written == data.count else {
            throw ToolError.fileFailure(
                domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue)
        }
        for attempt in 1...10_000 {
            let candidate =
                attempt == 1 ? clean : (ext.isEmpty ? "\(base) \(attempt)" : "\(base) \(attempt).\(ext)")
            let target = folder.appendingPathComponent(candidate)
            do {
                try FileManager.default.moveItem(at: staging, to: target)
                return target.path
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            } catch {
                throw failure(error, path: folder.path)
            }
        }
        throw ToolError.fileFailure(domain: NSCocoaErrorDomain, code: NSFileWriteFileExistsError)
    }

    private func failure(_ error: any Error, path: String) -> ToolError {
        let nsError = error as NSError
        let refused =
            (nsError.domain == NSCocoaErrorDomain
                && [CocoaError.fileReadNoPermission.rawValue, CocoaError.fileWriteNoPermission.rawValue]
                    .contains(nsError.code))
            || (nsError.domain == NSPOSIXErrorDomain && [Int(EPERM), Int(EACCES)].contains(nsError.code))
        if refused { return .accessRefused(reason: refusal(path)) }
        return .fileFailure(domain: nsError.domain, code: nsError.code)
    }

    static func fileName(_ raw: String) -> String {
        let cleaned = raw.map { "/:\\".contains($0) || $0.isNewline ? "-" : $0 }
        let text = String(cleaned).trimmingCharacters(in: .whitespaces).drop { $0 == "." }
        let name = String(text) as NSString
        let ext = name.pathExtension.count <= 8 ? name.pathExtension : ""
        var stem = String((ext.isEmpty ? name as String : name.deletingPathExtension).prefix(120))
        while stem.utf8.count > 200 { stem.removeLast() }
        guard !stem.isEmpty else { return ext.isEmpty ? "music" : "music.\(ext)" }
        return ext.isEmpty ? stem : "\(stem).\(ext)"
    }
}
