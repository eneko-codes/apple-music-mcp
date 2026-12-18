import Foundation
import Testing

@testable import MusicMCPCore

private func callOn(_ store: any MusicStore, _ tool: String, _ arguments: [String: Value] = [:]) async -> ToolResult {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    let output = await MusicTools(store: store, calendar: calendar).handle(ToolCall(name: tool, arguments: arguments))
    return ToolResult(output)
}

func storeOf(
    _ connection: FakeMusicConnection, settleLimit: Duration = .seconds(3),
    settlePoll: Duration = .milliseconds(5)
) -> EventMusicStore {
    EventMusicStore(
        connection: connection, eventTimeout: .seconds(1), settleLimit: settleLimit, settlePoll: settlePoll)
}

@Suite("The store that sends Apple events")
struct EventMusicStoreTests {

    private func tracksInLibrary(_ connection: FakeMusicConnection, count: Int) {
        Music.prepareLibrary(connection)
        connection.answer("count \(Music.libraryName)", .integer(count))
    }

    @Test("A page reads one event per property for all its rows, never one per cell")
    func pagesAreBatched() async throws {
        let connection = FakeMusicConnection()
        tracksInLibrary(connection, count: 60)
        let rows = (31...35).map { Music.rowValues(id: "ID\($0)", name: "Song \($0)") }
        Music.prepareTrackRows(
            connection, elements: Music.library.range(MusicTerms.track, from: 31, through: 35), rows: rows)
        let page = try await storeOf(connection).tracks(
            matching: TrackFilter(), walk: Walk(skip: 30, read: 5))
        #expect(page.rows.map(\.persistentID) == ["ID31", "ID32", "ID33", "ID34", "ID35"])
        #expect(page.stop == .readLimit && page.candidates == 60)
        let reads = connection.sent(prefix: "get \(Music.libraryName).cTrk[31:35]")
        #expect(reads.count == MusicTerms.rowProperties.count)
        #expect(page.rows[0].size == 5_000_000_000)
        #expect(page.rows[0].cloudStatus == "purchased")
    }

    @Test("A page longer than one chunk is read in chunks that end where the next begins")
    func chunks() async throws {
        let connection = FakeMusicConnection()
        tracksInLibrary(connection, count: 30)
        let chunk = EventMusicStore.readChunk
        Music.prepareTrackRows(
            connection, elements: Music.library.range(MusicTerms.track, from: 1, through: chunk),
            rows: (1...chunk).map { Music.rowValues(id: "A\($0)", name: "A\($0)") })
        Music.prepareTrackRows(
            connection, elements: Music.library.range(MusicTerms.track, from: chunk + 1, through: 30),
            rows: ((chunk + 1)...30).map { Music.rowValues(id: "A\($0)", name: "A\($0)") })
        let page = try await storeOf(connection).tracks(matching: TrackFilter(), walk: Walk(skip: 0, read: 100))
        #expect(page.rows.count == 30 && page.stop == .end && page.candidates == 30)
    }

    @Test("A value Music leaves out keeps its position among the rows that have one")
    func absentValuesStayAligned() async throws {
        let connection = FakeMusicConnection()
        tracksInLibrary(connection, count: 3)
        var rows = (1...3).map { Music.rowValues(id: "ID\($0)", name: "Song \($0)") }
        rows[1]["playedDate"] = .date(Date(timeIntervalSince1970: 1_700_000_000))
        Music.prepareTrackRows(
            connection, elements: Music.library.range(MusicTerms.track, from: 1, through: 3), rows: rows)
        let page = try await storeOf(connection).tracks(matching: TrackFilter(), walk: Walk(skip: 0, read: 3))
        #expect(page.rows.map { $0.playedDate != nil } == [false, true, false])
    }

    @Test("A filter is evaluated by Music, and only the rows of the page are read")
    func filtersAreMusics() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        var filter = TrackFilter()
        filter.genre = "Pop"
        filter.yearFrom = 1990
        let whose = Music.library.whose(
            MusicTerms.track,
            .allOf([
                .equals(property: Code("pGen"), value: .text("Pop")),
                .compare(property: Code("pYr "), comparison: .atLeast, value: .integer(1990)),
            ]))
        connection.answer("get \(describe(whose)).ID  ", .list([.integer(10), .integer(20), .integer(30)]))
        let page = Music.library.whose(
            MusicTerms.track,
            .anyOf([
                .equals(property: Code("ID  "), value: .integer(20)),
                .equals(property: Code("ID  "), value: .integer(30)),
            ]))
        var rows = [Music.rowValues(id: "B", name: "B"), Music.rowValues(id: "C", name: "C")]
        rows[0]["id"] = .integer(20)
        rows[1]["id"] = .integer(30)
        Music.prepareTrackRows(connection, elements: page, rows: rows)
        connection.answer("get \(describe(page)).ID  ", .list([.integer(20), .integer(30)]))
        let result = try await storeOf(connection).tracks(matching: filter, walk: Walk(skip: 1, read: 5))
        #expect(result.rows.map(\.persistentID) == ["B", "C"])
        #expect(result.stop == .end && result.candidates == 3)
    }

    @Test("A playlist's tracks are read by the ids of every entry, so a track held twice fills two rows")
    func playlistTracks() async throws {
        let connection = FakeMusicConnection()
        let list = Music.preparePlaylist(connection, id: "LIST", number: 7, name: "Invented", tracks: 3)
        let every = describe(list.every(MusicTerms.track))
        connection.answer("get \(every).ID  ", .list([.integer(10), .integer(20), .integer(30)]))
        let page = list.whose(
            MusicTerms.track,
            .anyOf([
                .equals(property: Code("ID  "), value: .integer(20)),
                .equals(property: Code("ID  "), value: .integer(30)),
            ]))
        Music.prepareTrackRows(
            connection, elements: page,
            rows: [Music.rowValues(id: "SAME", name: "Song"), Music.rowValues(id: "SAME", name: "Song")])
        connection.answer("get \(describe(page)).ID  ", .list([.integer(20), .integer(30)]))
        var filter = TrackFilter()
        filter.playlistPersistentID = "LIST"
        let result = try await storeOf(connection).tracks(matching: filter, walk: Walk(skip: 1, read: 5))
        #expect(result.rows.map(\.persistentID) == ["SAME", "SAME"])
        #expect(result.stop == .end && result.candidates == 3)
    }

    @Test("Playlists are listed from one reading of every playlist, and a page holds only its own")
    func playlistPage() async throws {
        let connection = FakeMusicConnection()
        let every = Specifier.application.every(MusicTerms.playlist)
        let lists = (1...3).map {
            Music.preparePlaylist(connection, id: "P\($0)", number: $0 + 10, name: "List \($0)", tracks: $0)
        }
        connection.answer("get \(describe(every))", .list(lists.map(EventValue.specifier)))
        connection.answer("get \(describe(every)).pPIS", .list((1...3).map { .text("P\($0)") }))
        connection.answer("get \(describe(every)).pnam", .list((1...3).map { .text("List \($0)") }))
        connection.answer("get \(describe(every)).pDur", .list((1...3).map { .integer($0 * 200) }))
        connection.answer("get \(describe(every)).pSpK", .list((1...3).map { _ in .enumerated("kNon") }))
        connection.answer("get \(describe(every)).pcls", .list((1...3).map { _ in .type("cUsP") }))
        let page = try await storeOf(connection).playlists(walk: Walk(skip: 1, read: 1))
        #expect(page.rows.map(\.persistentID) == ["P2"])
        #expect(page.rows.map(\.trackCount) == [2])
        #expect(page.stop == .readLimit && page.candidates == 3)
    }

    @Test("A version resource and UTF-16 text read as the text Music means")
    func textTypes() throws {
        let version = Data([0x00, 0x80, 0x73, 0x01, 0x00, 0x00, 0x05] + Array("1.7.3".utf8) + [UInt8](repeating: 0, count: 20))
        let resource = try #require(NSAppleEventDescriptor(descriptorType: Code("vers").raw, data: version))
        #expect(Descriptors.value(of: resource) == .text("1.7.3"))
        let exported = Data([0xFF, 0xFE]) + "Name\tArtíst".data(using: .utf16LittleEndian)!
        let text = try #require(NSAppleEventDescriptor(descriptorType: Code("ut16").raw, data: exported))
        #expect(Descriptors.value(of: text) == .text("Name\tArtíst"))
        let broken = try #require(NSAppleEventDescriptor(descriptorType: Code("vers").raw, data: Data([0, 0, 0, 0, 0, 0, 9, 1])))
        #expect(Descriptors.value(of: broken).typeName == "8 bytes of type 'vers'")
    }

    @Test("A time limit stops a walk between chunks and says so")
    func deadline() async throws {
        let connection = FakeMusicConnection()
        tracksInLibrary(connection, count: 100)
        let page = try await storeOf(connection).tracks(
            matching: TrackFilter(), walk: Walk(skip: 0, read: 100, deadline: Date(timeIntervalSinceNow: -1)))
        #expect(page.rows.isEmpty && page.stop == .deadline && page.candidates == 100)
    }

    @Test("Nothing is sent while Music is not running")
    func nothingLaunchesMusic() async {
        let connection = FakeMusicConnection()
        connection.setAvailability(.notRunning)
        await #expect(throws: ToolError.notAvailable(.notRunning)) {
            _ = try await storeOf(connection).playerStatus()
        }
        await #expect(throws: ToolError.notAvailable(.notRunning)) {
            _ = try await storeOf(connection).createPlaylist(named: "x", folder: false)
        }
        #expect(connection.events.isEmpty)
    }

    @Test("An unknown playlist id is not found, and Music is not asked for its tracks")
    func unknownPlaylist() async {
        let connection = FakeMusicConnection()
        connection.answer(Music.whosePlaylist("NOPE"), .list([]))
        var filter = TrackFilter()
        filter.playlistPersistentID = "NOPE"
        await #expect(throws: ToolError.playlistNotFound(id: "NOPE")) {
            _ = try await storeOf(connection).tracks(matching: filter, walk: Walk(read: 5))
        }
    }

    @Test("A playlist is made with a make event whose subject is the application, then read from the reply")
    func createPlaylist() async throws {
        let connection = FakeMusicConnection()
        let made = Music.playlist(42)
        connection.answer("coreMake", .missing)
        let path = describe(made)
        connection.answer("corecrel", .specifier(made))
        connection.answer("get \(path).pPIS", .text("NEWID"))
        connection.answer("get \(path).pnam", .text("Prueba MCP «ñ»"))
        connection.answer("count \(path)", .integer(0))
        connection.answer("get \(path).pcls", .type("cUsP"))
        let info = try await storeOf(connection).createPlaylist(named: "Prueba MCP «ñ»", folder: false)
        #expect(info.persistentID == "NEWID" && info.name == "Prueba MCP «ñ»" && info.isEditable)
        let make = try #require(connection.events.first { $0.eventID == "crel" })
        #expect(make.subject == .application)
        #expect(make.parameter(Code("kocl")) == .type(MusicTerms.userPlaylist))
        #expect(make.parameter(Code("prdt")) == .record([RecordField(Code("pnam"), .text("Prueba MCP «ñ»"))]))
    }

    @Test("A track that does not resolve is reported as missing, and one that Music refuses as failed")
    func addTracks() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 5, name: "Mine", tracks: 0)
        let goodTrack = Music.track(100)
        let refusedTrack = Music.track(101)
        let both = Music.library.whose(
            MusicTerms.track, .anyOf([Music.byPersistentID("GOOD"), Music.byPersistentID("GONE"), Music.byPersistentID("REFUSED")]))
        connection.answer("get \(describe(both))", .list([.specifier(goodTrack), .specifier(refusedTrack)]))
        connection.answer("get \(describe(both)).pPIS", .list([.text("GOOD"), .text("REFUSED")]))
        connection.fail("coreclon \(describe(refusedTrack))", EventFailure(number: -10000, message: "refused"))
        let outcome = try await storeOf(connection).addTracks(
            persistentIDs: ["GOOD", "GONE", "REFUSED"], toPlaylist: "PL")
        #expect(outcome.added == 1 && outcome.missing == ["GONE"] && outcome.failed == ["REFUSED"])
        #expect(outcome.playlistName == "Mine")
        let duplicate = try #require(connection.events.first { $0.eventID == "clon" })
        #expect(duplicate.parameter(Code("insh")) == .specifier(playlist))
    }

    @Test("A playlist Music maintains itself is refused before anything is sent to it")
    func smartPlaylistRefused() async {
        let connection = FakeMusicConnection()
        _ = Music.preparePlaylist(connection, id: "SM", number: 6, name: "Smart", smart: true)
        await #expect(throws: ToolError.playlistNotEditable(name: "Smart", reason: "Music maintains it itself.")) {
            _ = try await storeOf(connection).addTracks(persistentIDs: ["X"], toPlaylist: "SM")
        }
        #expect(connection.sent(prefix: "coreclon").isEmpty)
    }

    @Test("A folder that holds a playlist is not deleted, and one that is empty is")
    func folders() async throws {
        let connection = FakeMusicConnection()
        let folder = Music.preparePlaylist(connection, id: "FO", number: 8, name: "Folder", kind: "kSpF", classCode: "cFoP")
        let child = Music.playlist(9)
        connection.answer("get \(describe(Specifier.application.every(MusicTerms.playlist)))", .list([.specifier(folder), .specifier(child)]))
        connection.answer("get \(describe(child)).pPlP", .specifier(folder))
        await #expect(throws: ToolError.folderNotEmpty(name: "Folder", playlists: 1)) {
            _ = try await storeOf(connection).deletePlaylist(persistentID: "FO")
        }
        #expect(connection.sent(prefix: "coredelo").isEmpty)
        connection.answer("get \(describe(child)).pPlP", .missing)
        connection.answers(Music.whosePlaylist("FO"), [.list([.specifier(folder)]), .list([.specifier(folder)]), .list([])])
        let removed = try await storeOf(connection).deletePlaylist(persistentID: "FO")
        #expect(removed.name == "Folder" && connection.sent(prefix: "coredelo").count == 1)
    }

    @Test("A write that names a property this server does not write is refused")
    func unknownWriteKey() async {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        let track = Music.track(1)
        connection.answer(
            "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T"))))", .list([.specifier(track)]))
        await #expect(throws: ToolError.badArgument(name: "persistentID", reason: "it is not a track property this server writes")) {
            _ = try await storeOf(connection).updateTrack(persistentID: "T", changes: ["persistentID": .text("x")])
        }
        #expect(connection.sent(prefix: "coresetd").isEmpty)
    }

    @Test("A property Music refuses to read is reported by name, never as an empty value")
    func refusedReads() async {
        let connection = FakeMusicConnection()
        tracksInLibrary(connection, count: 1)
        let elements = Music.library.range(MusicTerms.track, from: 1, through: 1)
        Music.prepareTrackRows(connection, elements: elements, rows: [Music.rowValues(id: "A", name: "A")])
        connection.fail("get \(describe(elements)).pAdd", EventFailure(number: -10000, message: "no date"))
        await #expect(throws: ToolError.readFailed(property: "date added", number: -10000, detail: "no date")) {
            _ = try await storeOf(connection).tracks(matching: TrackFilter(), walk: Walk(read: 1))
        }
    }

    @Test("A track is read through dictionary properties only, and an extra Music refuses is listed as unreadable")
    func trackDetail() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        let track = Music.track(77)
        connection.answer(
            "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T77"))))", .list([.specifier(track)]))
        Music.prepareTrackRows(connection, elements: track, rows: [Music.rowValues(id: "T77", name: "Low Tide")], single: true)
        let path = describe(track)
        connection.answer("get \(path).pLyr", .text("la la"))
        connection.answer("get \(path).pcls", .type("cFlT"))
        connection.fail("get \(path).pSSN", EventFailure(number: -1728, message: nil))
        let detail = try #require(try await storeOf(connection).track(persistentID: "T77", includeExtras: true))
        #expect(detail.lyrics == "la la" && detail.row.name == "Low Tide")
        #expect(detail.unreadable == ["sortShow": "error -1728"])
        #expect(detail.extras["sortShow"] == nil)
        let known = Set((MusicTerms.trackProperties + MusicTerms.urlTrackProperties + [MusicTerms.className]).map { $0.code.description })
        for event in connection.events where event.eventID == "getd" {
            guard case .specifier(.property(let code, _))? = event.directObject else { continue }
            #expect(known.contains(code.description), "\(code) is not a track property")
        }
        #expect(connection.sent("get \(path).pURL").isEmpty)
    }

    @Test("A track that the library does not hold is nil, not an error")
    func missingTrack() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        let none = try await storeOf(connection).track(persistentID: "GONE", includeExtras: false)
        #expect(none == nil)
    }

    @Test("A track entry is removed by counting entries by their own index, so a track held twice counts as two")
    func duplicateEntries() async throws {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Twice", tracks: 2)
        let entries = playlist.whose(MusicTerms.track, Music.byPersistentID("T"))
        let entry = Music.track(9, in: playlist)
        connection.answer("get \(describe(entries))", .list([.specifier(entry), .specifier(entry)]))
        connection.answers("get \(describe(entries)).pidx", [.list([.integer(2), .integer(5)]), .list([.integer(5)])])
        Music.prepareLibrary(connection)
        connection.answer(
            "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T"))))", .list([.specifier(Music.track(9))]))
        let outcome = try await storeOf(connection).deleteTrack(persistentID: "T", fromPlaylist: "PL")
        #expect(outcome == RemovalOutcome(playlistName: "Twice", remaining: 1))
        #expect(connection.sent("coredelo \(describe(entry))").count == 1)
    }

    @Test("The count after a removal is read again until Music settles, within a short limit")
    func removalSettles() async throws {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Twice", tracks: 2)
        let entries = playlist.whose(MusicTerms.track, Music.byPersistentID("T"))
        let entry = Music.track(9, in: playlist)
        connection.answer("get \(describe(entries))", .list([.specifier(entry), .specifier(entry)]))
        connection.answers(
            "get \(describe(entries)).pidx",
            [.list([.integer(2), .integer(5)]), .list([.integer(2), .integer(5)]), .list([.integer(2), .integer(5)]), .list([.integer(5)])])
        Music.prepareLibrary(connection)
        connection.answer(
            "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T"))))", .list([.specifier(Music.track(9))]))
        let outcome = try await storeOf(connection).deleteTrack(persistentID: "T", fromPlaylist: "PL")
        #expect(outcome.remaining == 1)
    }

    @Test("A removal that Music does not carry out says how many entries it removed of how many there were")
    func removalNeverSettles() async {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Twice", tracks: 2)
        let entries = playlist.whose(MusicTerms.track, Music.byPersistentID("T"))
        let entry = Music.track(9, in: playlist)
        connection.answer("get \(describe(entries))", .list([.specifier(entry), .specifier(entry)]))
        connection.answer("get \(describe(entries)).pidx", .list([.integer(2), .integer(5)]))
        await #expect(
            throws: ToolError.storeFailure("Music removed 0 of the 2 entries of the track from the playlist instead of one.")
        ) {
            _ = try await storeOf(connection, settleLimit: .milliseconds(100)).deleteTrack(persistentID: "T", fromPlaylist: "PL")
        }
    }

    @Test("A track a playlist does not hold is named as not in it, and nothing is deleted")
    func notInPlaylist() async {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine", tracks: 1)
        let entries = playlist.whose(MusicTerms.track, Music.byPersistentID("T"))
        connection.fail("get \(describe(entries)).pidx", EventFailure(number: -1728, message: nil))
        await #expect(throws: ToolError.trackNotInPlaylist(id: "T", playlist: "Mine")) {
            _ = try await storeOf(connection).deleteTrack(persistentID: "T", fromPlaylist: "PL")
        }
        #expect(connection.sent(prefix: "coredelo").isEmpty)
    }

    @Test("A source's kind is the name of its enumerator, and a size beyond 32 bits keeps its value")
    func sources() async throws {
        let connection = FakeMusicConnection()
        let all = describe(Specifier.application.every(MusicTerms.source))
        connection.answer("count app", .integer(2))
        connection.answer("count \(describe(Specifier.application))", .integer(2))
        connection.answer("get \(all).pPIS", .list([.text("S1"), .text("S2")]))
        connection.answer("get \(all).pnam", .list([.text("Library"), .text("Shared")]))
        connection.answer("get \(all).pKnd", .list([.enumerated("kLib"), .enumerated("kShd")]))
        connection.answer("get \(all).capa", .list([.integer(480_000_000_000), .missing]))
        connection.answer("get \(all).frsp", .list([.integer(120_000_000_000), .missing]))
        let sources = try await storeOf(connection).sources()
        #expect(sources.map(\.kind) == ["library", "shared library"])
        #expect(sources[0].capacity == 480_000_000_000 && sources[1].capacity == 0)
    }

    @Test("An artwork's kind is an integer, and its bytes come from the raw data")
    func artworks() async throws {
        let connection = FakeMusicConnection()
        let owner = Music.track(5)
        Music.prepareLibrary(connection)
        connection.answer(
            "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T"))))", .list([.specifier(owner)]))
        connection.answer("count \(describe(owner))", .integer(1))
        let pieces = describe(owner.element(MusicTerms.artwork, 1))
        connection.answer("get \(pieces).pDes", .list([.text("front")]))
        connection.answer("get \(pieces).pDlA", .list([.boolean(true)]))
        connection.answer("get \(pieces).pKnd", .list([.integer(7)]))
        connection.answer("get \(pieces).pRaw", .list([.data("JPEG", Data(repeating: 1, count: 12))]))
        let page = try await storeOf(connection).artworks(
            of: ItemReference(trackPersistentID: "T"), skip: 0, limit: 5)
        #expect(page.rows == [ArtworkInfo(index: 1, description: "front", kind: 7, downloaded: true, bytes: 12)])
    }

    @Test("Song repeat is shown by its enumerator name and written as an enumerator")
    func songRepeat() async throws {
        let connection = FakeMusicConnection()
        connection.answer("get app.pPlS", .enumerated("kPSS"))
        connection.answer("get app.pRpt", .enumerated("kRp1"))
        connection.answer("get app.pShM", .enumerated("kShA"))
        let status = try await storeOf(connection).playerStatus()
        #expect(status.songRepeat == "one" && status.shuffleMode == "albums" && status.state == .stopped)
        var changes = PlayerChanges()
        changes.songRepeat = "off"
        connection.answer("get app.pRpt", .enumerated("kRpO"))
        let changed = try await storeOf(connection).updatePlayer(changes)
        #expect(changed.songRepeat == "off")
        let set = try #require(connection.events.first { $0.eventID == "setd" })
        #expect(set.parameter(Code("data")) == .enumerated("kRpO"))
    }

    @Test("A property written and read back is in the later read of the playlist too")
    func playlistProperties() async throws {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        let path = describe(playlist)
        connection.answer("get \(path).pDes", .text("an invented description"))
        connection.answer("get \(path).pLov", .boolean(true))
        var changes: [String: PropertyValue] = [:]
        changes["description"] = .text("an invented description")
        changes["favorited"] = .boolean(true)
        let update = try await storeOf(connection).updatePlaylist(persistentID: "PL", changes: changes)
        #expect(update.readBack == changes)
        let later = try #require(try await storeOf(connection).playlist(persistentID: "PL"))
        #expect(later.detail?.description == "an invented description" && later.detail?.favorited == true)
        #expect(later.detail?.unreadable.isEmpty == true)
    }

    @Test("A value the receipt could not give back is refused before anything is written")
    func previousTooLong() async {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        let size = ToolCatalog.previousValueWidth + 1
        connection.answer("get \(describe(playlist)).pDes", .text(String(repeating: "x", count: size)))
        await #expect(
            throws: ToolError.previousTooLong(
                property: "description", characters: size, limit: ToolCatalog.previousValueWidth)
        ) {
            _ = try await storeOf(connection).updatePlaylist(
                persistentID: "PL", changes: ["description": .text("short")])
        }
        #expect(connection.sent(prefix: "coresetd").isEmpty)
    }

    @Test("A failure partway through an edit names what was changed and its previous values")
    func partlyChanged() async {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        let path = describe(playlist)
        connection.answer("get \(path).pDes", .text("an invented description"))
        connection.fail("coresetd \(path).pLov", EventFailure(number: -10000, message: "refused"))
        do {
            _ = try await storeOf(connection).updatePlaylist(
                persistentID: "PL", changes: ["description": .text("new"), "favorited": .boolean(true)])
            Issue.record("the edit should have failed")
        } catch ToolError.partlyChanged(let changed, let cause) {
            #expect(changed == [ChangedProperty(argument: "description", previous: "an invented description")])
            #expect(cause.contains("-10000"))
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test("A playlist property that is a missing value reads as empty, and one that fails is listed as not read")
    func missingIsNotAnError() async throws {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        let path = describe(playlist)
        connection.answer("get \(path).pDes", .missing)
        connection.fail("get \(path).pLov", EventFailure(number: -10000, message: nil))
        let found = try #require(try await storeOf(connection).playlist(persistentID: "PL"))
        #expect(found.detail?.description == "")
        #expect(found.detail?.unreadable == ["favorited": "error -10000"])
        let text = await callOn(storeOf(connection), ToolCatalog.playlistGetName, ["id": "PL"])
        #expect(text.text.contains("favorited (error -10000)"))
    }

    @Test("The export event is sent to the playlist by its object specifier with the format as an enumerator")
    func exportShape() async throws {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        connection.answer("hookExpt \(describe(playlist))", .text("#EXTM3U\n"))
        let text = try await storeOf(connection).exportPlaylist(persistentID: "PL", format: "M3U8")
        #expect(text == "#EXTM3U\n")
        let event = try #require(connection.events.first { $0.eventID == "Expt" })
        #expect(event.directObject == .specifier(playlist))
        #expect(event.parameter(Code("pExF")) == .enumerated("kM38") && event.parameter(Code("insh")) == nil)
    }

    @Test("An export Music refuses is reported with its error number, and an answer that is not text is refused")
    func exportFailures() async {
        let connection = FakeMusicConnection()
        let playlist = Music.preparePlaylist(connection, id: "PL", number: 3, name: "Mine")
        connection.fail("hookExpt \(describe(playlist))", EventFailure(number: -50, message: "parameter error"))
        await #expect(
            throws: ToolError.storeFailure("Music did not carry out an Apple event (error -50): parameter error")
        ) {
            _ = try await storeOf(connection).exportPlaylist(persistentID: "PL", format: "XML")
        }
        connection.answer("hookExpt \(describe(playlist))", .integer(3))
        await #expect(throws: ToolError.storeFailure("Music answered the export with an integer where text was expected.")) {
            _ = try await storeOf(connection).exportPlaylist(persistentID: "PL", format: nil)
        }
    }

    @Test("Play reports the state once Music has started, not the state it had when the event was sent")
    func playSettles() async throws {
        let connection = FakeMusicConnection()
        connection.answers("get app.pPlS", [.enumerated("kPSS"), .enumerated("kPSS"), .enumerated("kPSP")])
        let status = try await storeOf(connection).play(trackPersistentID: nil, playlistPersistentID: nil, once: false)
        #expect(status.state == .playing && status.settled)
    }

    @Test("A stop is reported as stopped once Music has stopped, not as the paused state it left")
    func stopSettles() async throws {
        let connection = FakeMusicConnection()
        connection.answers(
            "get app.pPlS", [.enumerated("kPSp"), .enumerated("kPSp"), .enumerated("kPSS")])
        let status = try await storeOf(connection).control(.stop)
        #expect(status.state == .stopped && status.settled)
        #expect(connection.sent("hookStop").count == 1)
    }

    @Test("A player that has not settled within the limit is said not to have, and no state is claimed")
    func unsettled() async throws {
        let connection = FakeMusicConnection()
        connection.answer("get app.pPlS", .enumerated("kPSS"))
        let store = storeOf(connection, settleLimit: .milliseconds(100))
        let status = try await store.play(trackPersistentID: nil, playlistPersistentID: nil, once: false)
        #expect(!status.settled)
        let text = await callOn(store, ToolCatalog.playName)
        #expect(text.text.contains("had not settled") && !text.text.contains("STOPPED"))
        #expect(!text.text.contains("Player state: stopped"))
    }

    @Test("A track is deleted from the library only after the library is found to hold it, and is checked gone")
    func deleteLibraryTrack() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        let track = Music.track(4)
        let lookup = "get \(describe(Music.library.whose(MusicTerms.track, Music.byPersistentID("T"))))"
        connection.answers(lookup, [.list([.specifier(track)]), .list([.specifier(track)]), .list([])])
        Music.prepareTrackRows(connection, elements: track, rows: [Music.rowValues(id: "T", name: "Low Tide")], single: true)
        let row = try await storeOf(connection).deleteLibraryTrack(persistentID: "T")
        #expect(row.name == "Low Tide" && connection.sent("coredelo \(describe(track))").count == 1)
    }

    @Test("A search sends Music's own search event and pages through what it found")
    func search() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        connection.answer(
            "hookSrch \(Music.libraryName)", .list([.specifier(Music.track(20)), .specifier(Music.track(10))]))
        let page = Music.library.whose(
            MusicTerms.track,
            .anyOf([
                .equals(property: Code("ID  "), value: .integer(20)),
                .equals(property: Code("ID  "), value: .integer(10)),
            ]))
        var rows = [Music.rowValues(id: "TEN", name: "Ten"), Music.rowValues(id: "TWENTY", name: "Twenty")]
        rows[0]["id"] = .integer(10)
        rows[1]["id"] = .integer(20)
        Music.prepareTrackRows(connection, elements: page, rows: rows)
        connection.answer("get \(describe(page)).ID  ", .list([.integer(10), .integer(20)]))
        let result = try await storeOf(connection).search(
            query: "tide", area: "names", playlistPersistentID: nil, walk: Walk(read: 10))
        #expect(result.rows.map(\.persistentID) == ["TWENTY", "TEN"])
        let event = try #require(connection.events.first { $0.eventID == "Srch" })
        #expect(event.parameter(Code("pTrm")) == .text("tide") && event.parameter(Code("pAre")) == .enumerated("kSrS"))
    }

    @Test("A search that finds nothing says it searched tracks and where playlists are listed")
    func emptySearch() async {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        connection.fail("hookSrch \(Music.libraryName)", EventFailure(number: -1728, message: nil))
        let result = await callOn(storeOf(connection), ToolCatalog.searchName, ["query": "prueba mcp"])
        #expect(!result.isError)
        #expect(result.text.contains("music_list_playlists"))
    }

    @Test("An unsettled player says so before anything else, in words that name the next call")
    func unsettledNoticeComesFirst() async {
        let connection = FakeMusicConnection()
        connection.answer("get app.pPlS", .enumerated("kPSS"))
        let result = await callOn(storeOf(connection, settleLimit: .milliseconds(50)), ToolCatalog.controlName, ["command": "resume"])
        #expect(!result.isError)
        #expect(result.text.hasPrefix(Format.unsettledNotice))
        #expect(result.text.contains("music_get_player"))
    }

    @Test("An Apple event that times out reads as the tool's own time-out, with the advice for a read or a write")
    func eventTimeouts() async {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        connection.fail("count \(Music.libraryName)", EventFailure(number: -1712, message: nil))
        let read = await callOn(storeOf(connection), ToolCatalog.tracksName)
        #expect(read.isError && read.text.contains("Nothing was changed. Ask for less"))
        connection.fail("hookStop", EventFailure(number: -1712, message: nil))
        let write = await callOn(storeOf(connection), ToolCatalog.controlName, ["command": "stop"])
        #expect(write.isError && write.text.contains("may have reached Music all the same"))
    }

    @Test("A track that leaves the library between the ids and the read is left out, and the page says how many it shows")
    func vanishedTrack() async throws {
        let connection = FakeMusicConnection()
        Music.prepareLibrary(connection)
        var filter = TrackFilter()
        filter.genre = "Pop"
        let whose = Music.library.whose(MusicTerms.track, .equals(property: Code("pGen"), value: .text("Pop")))
        connection.answer("get \(describe(whose)).ID  ", .list([.integer(1), .integer(2), .integer(3)]))
        let chunk = Music.library.whose(
            MusicTerms.track,
            .anyOf([1, 2, 3].map { .equals(property: Code("ID  "), value: .integer($0)) }))
        var rows = [Music.rowValues(id: "A", name: "A"), Music.rowValues(id: "C", name: "C")]
        rows[0]["id"] = .integer(1)
        rows[1]["id"] = .integer(3)
        Music.prepareTrackRows(connection, elements: chunk, rows: rows)
        connection.answer("get \(describe(chunk)).ID  ", .list([.integer(1), .integer(3)]))
        let page = try await storeOf(connection).tracks(matching: filter, walk: Walk(read: 3))
        #expect(page.rows.map(\.persistentID) == ["A", "C"] && page.scanned == 2)
    }

    @Test("Several tracks list what Music refused to read, and say the lyrics were not read instead of none stored")
    func severalTracksUnreadable() {
        let row = TrackRow(persistentID: "T1", name: "Low Tide", artist: "Invented Band")
        let detail = TrackDetail(row: row, lyrics: "", unreadable: ["lyrics": "error -10000"])
        let format = Format(calendar: Calendar(identifier: .gregorian))
        let several = format.trackRecords([detail, detail], heldIDs: [], missing: [], lyricsWidth: 500, notices: [])
        #expect(several.contains("Not read: lyrics (error -10000)"))
        #expect(several.contains("lyrics   (not read)") && !several.contains("none stored"))
        let one = format.trackRecord(detail)
        #expect(one.contains("Not read: lyrics (error -10000)") && one.contains("lyrics   (not read)"))
        #expect(format.trackRecord(TrackDetail(row: row, lyrics: "")).contains("(none stored)"))
    }
}
