import Foundation
import Testing

@testable import MusicMCPCore

/// The policy half of the real store: how a filter becomes the `whose` clause Music
/// evaluates, how a query matches, and how the bridge's dictionaries become rows. All of it
/// is pure, so it is tested here with invented values and no Apple event.
@Suite("Store policy")
struct ScriptingBridgeMusicStoreTests {

    /// A dictionary shaped as the bridge returns a track, with Foundation types.
    private static func track(
        genre: String = "Folk", year: Int = 2021, played: Int = 4, rating: Int = 60,
        favorited: Bool = false, added: Date = Date(timeIntervalSince1970: 1_786_492_800)
    ) -> NSDictionary {
        [
            "genre": genre, "year": NSNumber(value: year), "playedCount": NSNumber(value: played),
            "rating": NSNumber(value: rating), "favorited": NSNumber(value: favorited),
            "dateAdded": added,
        ]
    }

    private static func matching(_ filter: TrackFilter, _ track: NSDictionary) throws -> Bool {
        try #require(ScriptingBridgeMusicStore.predicate(for: filter)).evaluate(with: track)
    }

    @Test("No filter Music can evaluate gives no clause; the text query is never one")
    func noClause() {
        #expect(ScriptingBridgeMusicStore.predicate(for: TrackFilter()) == nil)
        var filter = TrackFilter()
        filter.text = "Tide"
        filter.playlistPersistentID = "PL1"
        #expect(ScriptingBridgeMusicStore.predicate(for: filter) == nil)
    }

    @Test("The genre filter matches the exact genre, ignoring case, and nothing longer")
    func genreFilter() throws {
        var filter = TrackFilter()
        filter.genre = "folk"
        #expect(try Self.matching(filter, Self.track(genre: "Folk")))
        #expect(try !Self.matching(filter, Self.track(genre: "Folk Rock")))
    }

    @Test("The favourite filter matches the flag both ways")
    func favoritedFilter() throws {
        var filter = TrackFilter()
        filter.favorited = true
        #expect(try Self.matching(filter, Self.track(favorited: true)))
        #expect(try !Self.matching(filter, Self.track(favorited: false)))
        filter.favorited = false
        #expect(try Self.matching(filter, Self.track(favorited: false)))
        #expect(try !Self.matching(filter, Self.track(favorited: true)))
    }

    @Test("The date added is bounded on both sides, both included")
    func dateAddedFilter() throws {
        let day = Date(timeIntervalSince1970: 1_786_492_800)
        var filter = TrackFilter()
        filter.addedFrom = day
        filter.addedTo = day.addingTimeInterval(86_399)
        #expect(try Self.matching(filter, Self.track(added: day)))
        #expect(try Self.matching(filter, Self.track(added: day.addingTimeInterval(86_399))))
        #expect(try !Self.matching(filter, Self.track(added: day.addingTimeInterval(-1))))
        #expect(try !Self.matching(filter, Self.track(added: day.addingTimeInterval(86_400))))
    }

    @Test("Year, play count and rating bounds combine with AND, each bound included")
    func numericFilters() throws {
        var filter = TrackFilter()
        filter.yearFrom = 2000
        filter.yearTo = 2021
        filter.playedCountFrom = 4
        filter.playedCountTo = 4
        filter.ratingFrom = 60
        #expect(try Self.matching(filter, Self.track()))
        #expect(try !Self.matching(filter, Self.track(year: 2022)))
        #expect(try !Self.matching(filter, Self.track(year: 1999)))
        #expect(try !Self.matching(filter, Self.track(played: 5)))
        #expect(try !Self.matching(filter, Self.track(played: 3)))
        #expect(try !Self.matching(filter, Self.track(rating: 40)))
    }

    @Test("A query matches name, artist, album artist, album and composer, ignoring case, and no other field")
    func queryMatching() {
        let row = TrackRow(
            persistentID: "T1", name: "Low Tide", artist: "Invented Band", albumArtist: "Invented Collective",
            album: "Example Album", genre: "Tango", composer: "Invented Composer", comment: "Zydeco")
        for query in ["tide", "INVENTED BAND", "collective", "example alb", "composer"] {
            #expect(ScriptingBridgeMusicStore.matches(row, text: query), "\(query)")
        }
        for query in ["tango", "zydeco", "T1"] {
            #expect(!ScriptingBridgeMusicStore.matches(row, text: query), "\(query)")
        }
    }

    @Test("A track dictionary becomes a row; a missing date or value is absent, not invented")
    func trackRow() {
        let played = Date(timeIntervalSince1970: 1_780_000_000)
        let row = ScriptingBridgeMusicStore.row([
            "persistentID": "T1", "name": "Low Tide", "year": NSNumber(value: 2021),
            "duration": NSNumber(value: 211.4), "favorited": NSNumber(value: true),
            "playedDate": played, "skippedDate": NSNull(),
        ])
        #expect(row.persistentID == "T1" && row.name == "Low Tide" && row.year == 2021)
        #expect(row.duration == 211.4 && row.favorited)
        #expect(row.playedDate == played && row.skippedDate == nil && row.dateAdded == nil)
        #expect(row.artist == "" && row.playedCount == 0 && !row.disliked)
    }

    @Test("A playlist with no userPlaylist key is not editable; a user playlist is")
    func playlistRow() {
        let base: [String: Any] = [
            "persistentID": "PL1", "name": "Driving", "trackCount": NSNumber(value: 2),
            "duration": NSNumber(value: 400), "specialKind": "",
        ]
        let unknown = ScriptingBridgeMusicStore.playlist(base)
        #expect(!unknown.isUserPlaylist && !unknown.isEditable)

        let user = ScriptingBridgeMusicStore.playlist(base.merging(["userPlaylist": NSNumber(value: true)]) { $1 })
        #expect(user.isEditable && user.trackCount == 2 && user.duration == 400)

        let smart = ScriptingBridgeMusicStore.playlist(
            base.merging(["userPlaylist": NSNumber(value: true), "smart": NSNumber(value: true)]) { $1 })
        #expect(smart.isSmart && !smart.isEditable)

        let library = ScriptingBridgeMusicStore.playlist(
            base.merging(["userPlaylist": NSNumber(value: true), "specialKind": "Library"]) { $1 })
        #expect(!library.isEditable)
    }

    @Test("The player state reads its track when there is one, and an unknown state as unknown")
    func playerStatus() {
        let idle = ScriptingBridgeMusicStore.status(["state": "stopped", "volume": NSNumber(value: 30)])
        #expect(idle.state == .stopped && idle.volume == 30 && idle.track == nil)

        let playing = ScriptingBridgeMusicStore.status([
            "state": "fast forwarding", "position": NSNumber(value: 12.5), "playlistName": "Driving",
            "track": ["persistentID": "T1", "name": "Low Tide"] as [String: Any],
        ])
        #expect(playing.state == .fastForwarding && playing.position == 12.5)
        #expect(playing.playlistName == "Driving" && playing.track?.persistentID == "T1")

        #expect(ScriptingBridgeMusicStore.status(["state": "warping"]).state == .unknown)
    }

    @Test("Why a walk ended is read from the bridge's name, and an unknown name claims the least")
    func walkStop() {
        #expect(ScriptingBridgeMusicStore.stop("end") == .end)
        #expect(ScriptingBridgeMusicStore.stop("deadline") == .deadline)
        #expect(ScriptingBridgeMusicStore.stop("limit") == .readLimit)
        #expect(ScriptingBridgeMusicStore.stop("something new") == .readLimit)
        #expect(ScriptingBridgeMusicStore.stop(nil) == .readLimit)
    }
}
