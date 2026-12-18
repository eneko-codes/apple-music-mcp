import Foundation

public enum MusicAvailability: Sendable, Equatable {
    case ready
    case notInstalled
    case notRunning
    case automationDenied
    case consentNotGranted

    public var blocksCalls: Bool {
        switch self {
        case .ready, .consentNotGranted: return false
        case .notInstalled, .notRunning, .automationDenied: return true
        }
    }
}

public protocol MusicStore: Sendable {
    func availability() -> MusicAvailability

    func playerStatus() async throws -> PlayerStatus

    func tracks(matching filter: TrackFilter, walk: Walk) async throws -> TrackPage

    func track(persistentID: String, includeExtras: Bool) async throws -> TrackDetail?

    func trackNames(persistentIDs: [String]) async throws -> [String: String]

    func playlists(walk: Walk) async throws -> PlaylistPage

    func playlist(persistentID: String) async throws -> PlaylistInfo?

    func createPlaylist(named name: String, folder: Bool) async throws -> PlaylistInfo

    func addTracks(persistentIDs: [String], toPlaylist playlistPersistentID: String) async throws
        -> AddOutcome

    func control(_ command: PlaybackCommand) async throws -> PlayerStatus

    func updatePlayer(_ changes: PlayerChanges) async throws -> PlayerStatus

    func play(trackPersistentID: String?, playlistPersistentID: String?, once: Bool) async throws
        -> PlayerStatus

    func search(query: String, area: String?, playlistPersistentID: String?, walk: Walk) async throws
        -> TrackPage

    func updateTrack(persistentID: String, changes: [String: PropertyValue]) async throws -> TrackUpdate

    func deleteTrack(persistentID: String, fromPlaylist playlistPersistentID: String) async throws
        -> RemovalOutcome

    func updatePlaylist(persistentID: String, changes: [String: PropertyValue]) async throws
        -> PlaylistUpdate

    func movePlaylist(persistentID: String, intoFolder folderPersistentID: String) async throws
        -> PlaylistInfo

    func deletePlaylist(persistentID: String) async throws -> PlaylistInfo

    func download(trackPersistentID: String?, playlistPersistentID: String?) async throws

    func airPlayDevices() async throws -> [AirPlayDeviceInfo]

    func updateAirPlayDevice(named name: String, selected: Bool?, soundVolume: Int?) async throws
        -> AirPlayDeviceInfo

    func eqPresets() async throws -> [EQPresetInfo]

    func updateEQPreset(named name: String, changes: EQPresetChanges) async throws -> EQPresetInfo

    func sources() async throws -> [SourceInfo]

    func addFiles(paths: [String], toPlaylist playlistPersistentID: String?) async throws -> IDOutcome

    func convertTracks(persistentIDs: [String]) async throws -> IDOutcome

    func refreshTracks(persistentIDs: [String]) async throws -> IDOutcome

    func exportPlaylist(persistentID: String, format: String?) async throws -> String

    func artworks(of item: ItemReference, skip: Int, limit: Int) async throws -> ArtworkPage

    func artworkData(of item: ItemReference, index: Int) async throws -> Data

    func setArtwork(of item: ItemReference, index: Int?, imageData: Data) async throws -> ArtworkWritten

    func reveal(_ item: ItemReference, select: Bool) async throws

    func deleteLibraryTrack(persistentID: String) async throws -> TrackRow
}
