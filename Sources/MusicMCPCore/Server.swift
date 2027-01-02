import Foundation

public enum MusicMCPServer {

    public static let name = "apple-music-mcp"
    public static let version = "3.0.0"

    public static func run(store: any MusicStore = EventMusicStore()) async {
        Diagnostics.started(version: version)
        let tools = MusicTools(store: store)
        await serveStandardStreams(handler: handler(tools: tools, log: CallLog(server: name).append))
    }

    public static func handler(tools: MusicTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: FolderChoosing(tools, server: name), log: log)
    }
}
