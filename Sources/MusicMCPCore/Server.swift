import Foundation

public enum MusicMCPServer {

    public static let name = "apple-music-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Access to the macOS Music app through Apple events, with the names of its scripting dictionary. Music must be running: this server never launches it.

        Tracks and playlists are addressed by the id a listing gives, shown beside the name a person knows (a track is "title — artist"). Deleting and moving need expected_name, the present name, and deleting needs confirm=true. Playback tools are audible at once.

        Lists come in pages and long texts in windows; each result says in its first lines what it left out and what to pass for the rest. Reading a listing of tracks or playlists stops after \(MusicTools.defaultReadBudget.components.seconds) seconds with a partial result; any call that has not finished after \(MusicTools.defaultTimeout.components.seconds) seconds is abandoned and a write may still have been made.

        Files are read only from ~/Downloads and ~/Music, and written only into ~/Downloads, never over an existing file.
        """

    public static func run(store: any MusicStore = EventMusicStore()) async {
        Diagnostics.started(version: version)
        let tools = MusicTools(store: store)
        await serveStandardStreams(handler: handler(tools: tools, log: CallLog(server: name).append))
    }

    public static func handler(tools: MusicTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
