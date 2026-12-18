import Foundation

public struct Format: Sendable {
    let calendar: Calendar

    public init(calendar: Calendar) {
        self.calendar = calendar
    }

    static func pad(_ text: String, to width: Int) -> String {
        let shortfall = width - text.count
        return shortfall > 0 ? text + String(repeating: " ", count: shortfall) : text
    }

    static func block(_ rows: [(String, String?)]) -> String {
        let present = rows.compactMap { label, value -> (String, String)? in
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return (label, value)
        }
        guard let width = present.map(\.0.count).max() else { return "" }
        let indent = String(repeating: " ", count: width + 3)
        return present.map { label, value in
            let wrapped = value.split(separator: "\n", omittingEmptySubsequences: false)
                .joined(separator: "\n" + indent)
            return "  \(pad(label, to: width)) \(wrapped)"
        }.joined(separator: "\n")
    }

    func stamp(_ date: Date, withTime: Bool = false) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = String(
            format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        guard withTime else { return day }
        return day + String(format: "T%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, remainder) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%d:%02d", minutes, remainder)
    }

    static func megabytes(_ bytes: Int) -> String {
        guard bytes > 0 else { return "" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func longText(
        _ text: String, field: String, width: Int, tool: String
    ) -> (text: String, notice: String?) {
        let line = oneLine(text)
        guard line.count > width else { return (line, nil) }
        let widest = ToolCatalog.textWidthRange.upperBound
        guard width < widest else {
            return (
                clip(line, to: width),
                "\(field): " + Notice.cutForGood(limit: width, total: line.count)
            )
        }
        return (
            clip(line, to: width),
            Notice.clipped(
                field: field, width: width, tool: "\(tool) with text_width=\(min(line.count, widest))")
        )
    }

    static func clip(_ text: String, to width: Int) -> String {
        text.count > width ? String(text.prefix(width)) + "…" : text
    }

    static func plural(_ count: Int, _ noun: String) -> String {
        if count == 1 { return "1 \(noun)" }
        return noun.hasSuffix("y") ? "\(count) \(noun.dropLast())ies" : "\(count) \(noun)s"
    }

    public static func trackName(title: String, artist: String) -> String {
        var text = title.isEmpty ? "(untitled)" : oneLine(title)
        if !artist.isEmpty { text += " — \(oneLine(artist))" }
        return text
    }

    public static func trackName(_ row: TrackRow) -> String {
        trackName(title: row.name, artist: row.artist)
    }

    static func rowComment(_ row: TrackRow) -> String {
        clip(oneLine(row.comment), to: ToolCatalog.commentClipWidth)
    }

    static func commentNotice(_ rows: [TrackRow]) -> [String] {
        guard rows.contains(where: { oneLine($0.comment).count > ToolCatalog.commentClipWidth })
        else { return [] }
        return [
            Notice.clipped(
                field: "Comment", width: ToolCatalog.commentClipWidth, tool: ToolCatalog.trackGetName)
        ]
    }

    static func nothing(_ none: String, skipped offset: Int) -> String {
        offset > 0 ? "(nothing at this offset)" : none
    }

    static func position<Row>(
        shown: Int, offset: Int, read: WalkPage<Row>, expected: Int? = nil, things: String
    ) -> [String] {
        var notices: [String] = []
        if case .deadline = read.stop {
            notices.append(Notice.partial(after: read.rows.count, things: things, narrowBy: "limit"))
        }
        let atEnd = read.stop == .end
        guard atEnd || shown > 0 else { return notices }
        var total = read.total(after: offset, shown: shown)
        if total == nil, let expected, expected > offset + shown { total = expected }
        notices += [Notice.page(offset: offset, count: shown, total: total, things: things)].compactMap { $0 }
        return notices
    }

    func rowLines(_ row: TrackRow) -> [String] {
        var facts: [String] = ["id=\(row.persistentID)"]
        if !row.genre.isEmpty { facts.append("genre=\(Self.oneLine(row.genre))") }
        if row.duration > 0 { facts.append("length=\(Self.clock(row.duration))") }
        facts.append("played=\(row.playedCount)")
        if let played = row.playedDate { facts.append("last_played=\(stamp(played))") }
        facts.append("skipped=\(row.skippedCount)")
        if let skipped = row.skippedDate { facts.append("last_skipped=\(stamp(skipped))") }
        facts.append("rating=\(row.rating)")
        if row.favorited { facts.append("favourite") }
        if row.disliked { facts.append("disliked") }

        var extra: [String] = []
        if !row.album.isEmpty { extra.append("album=\(Self.oneLine(row.album))") }
        if row.year > 0 { extra.append("year=\(row.year)") }
        if let added = row.dateAdded { extra.append("added=\(stamp(added))") }
        if !row.albumArtist.isEmpty, row.albumArtist != row.artist {
            extra.append("album_artist=\(Self.oneLine(row.albumArtist))")
        }
        if row.trackNumber > 0 { extra.append("track=\(row.trackNumber)") }
        if row.discNumber > 1 { extra.append("disc=\(row.discNumber)") }
        if !row.composer.isEmpty { extra.append("composer=\(Self.oneLine(row.composer))") }
        if row.bpm > 0 { extra.append("bpm=\(row.bpm)") }
        if row.compilation { extra.append("compilation") }
        if !row.kind.isEmpty { extra.append("kind=\(row.kind)") }
        let size = Self.megabytes(row.size)
        if !size.isEmpty { extra.append("size=\(size)") }
        if !row.cloudStatus.isEmpty { extra.append("cloud=\(row.cloudStatus)") }
        let comment = Self.rowComment(row)
        if !comment.isEmpty { extra.append("comment=\(comment)") }

        var lines = ["   " + facts.joined(separator: " · ")]
        if !extra.isEmpty { lines.append("   " + extra.joined(separator: " · ")) }
        return lines
    }

    func rows(_ rows: [TrackRow], startingAt offset: Int) -> [String] {
        rows.enumerated().flatMap { index, row in
            ["\(offset + index + 1). \(Self.trackName(row))"] + rowLines(row)
        }
    }

    public func status(
        _ state: MusicAvailability, binaryPath: String, timeout: Duration, readableFolders: [String]
    ) -> String {
        let headline: String
        switch state {
        case .ready: headline = "Music: RUNNING, automation permitted."
        case .notInstalled: headline = "Music: NOT INSTALLED."
        case .notRunning: headline = "Music: NOT RUNNING."
        case .automationDenied: headline = "Music automation: DENIED."
        case .consentNotGranted: headline = "Music automation: not requested yet."
        }

        var text = headline + "\n\n"
        text += Self.block([
            ("binary", binaryPath),
            ("target", SystemMusicConnection.bundleIdentifier),
            ("process", "pid \(ProcessInfo.processInfo.processIdentifier)"),
            (
                "track rows",
                "\(ToolCatalog.defaultTrackLimit) to a page, \(ToolCatalog.trackLimitRange.upperBound) at most"
            ),
            (
                "playlists",
                "\(ToolCatalog.defaultPlaylistLimit) to a page, \(ToolCatalog.playlistLimitRange.upperBound) at most"
            ),
            ("time limit", "\(timeout.components.seconds) seconds per call"),
            (
                "files read from",
                readableFolders.map(Self.oneLine).joined(separator: " and ")
                    + ", by music_add_files and music_update_artwork"
            ),
            ("saved files", "directly in ~/Downloads, never overwriting"),
        ])
        if state != .ready {
            text += "\n\n" + ToolError.availabilityMessage(state)
        }
        return text
    }

    public func player(
        _ status: PlayerStatus, heading: String? = nil, notices: [String] = [],
        unkept: [String] = [], tool: String = ToolCatalog.playerGetName,
        textWidth: Int = ToolCatalog.longTextClipWidth
    ) -> String {
        let title = Self.longText(
            status.streamTitle, field: "Stream title", width: textWidth, tool: ToolCatalog.playerGetName)
        let address = Self.longText(
            status.streamURL, field: "Stream URL", width: textWidth, tool: ToolCatalog.playerGetName)
        var lines: [String] = []
        if let heading { lines += [heading, ""] }
        if !status.settled {
            lines.append(
                status.track.map { "State not settled · \(Self.trackName($0))" } ?? "State not settled.")
        } else if let track = status.track {
            lines.append("\(status.state.rawValue.uppercased()) · \(Self.trackName(track))")
        } else {
            lines.append("Nothing is loaded. Player state: \(status.state.rawValue).")
        }
        lines.append("")
        lines.append(
            Self.block([
                (
                    "position",
                    status.track.map {
                        $0.duration > 0
                            ? "\(Self.clock(status.position)) of \(Self.clock($0.duration))"
                            : Self.clock(status.position)
                    }
                ),
                ("volume", "\(status.volume)"),
                ("mute", status.mute ? "on" : "off"),
                (
                    "shuffle",
                    (status.shuffleEnabled ? "on" : "off")
                        + (status.shuffleMode.isEmpty ? "" : ", by \(status.shuffleMode)")
                ),
                ("repeat", status.songRepeat),
                ("equalizer", status.eqEnabled ? "on" : "off"),
                ("AirPlay", status.airPlayEnabled ? "enabled" : "disabled"),
                ("playlist", Self.oneLine(status.playlistName)),
                ("stream title", title.text),
                ("stream URL", address.text),
                ("Music version", status.version),
                ("play queue", "not available: Music's scripting dictionary has none"),
            ]))
        if let track = status.track {
            lines.append("")
            lines.append(contentsOf: rowLines(track))
        }
        return ToolStandard.withNotices(
            notices + (status.settled ? [] : [Self.unsettledNotice])
                + [title.notice, address.notice].compactMap { $0 }
                + Self.commentNotice([status.track].compactMap { $0 })
                + Self.unkeptNotice(unkept, tool: tool),
            lines.joined(separator: "\n"))
    }

    static func restNotice(of record: String, shown: Int, id: String) -> String {
        "Characters 1–\(shown) of \(record.count). Read the rest with \(ToolCatalog.trackGetName) "
            + "(ids=[\"\(ToolStandard.echo(id))\"], character_offset=\(shown))."
    }

    static func unkeptNotice(_ fields: [String], tool: String) -> [String] {
        guard !fields.isEmpty else { return [] }
        return [ToolError.didNotTake(tool: tool, fields: fields).message]
    }

    public func airPlayDevices(_ devices: [AirPlayDeviceInfo], total: Int) -> String {
        guard !devices.isEmpty else {
            return total == 0 ? "Music knows no AirPlay devices." : "(nothing at this offset)"
        }
        let rows = devices.map { device -> String in
            var flags: [String] = []
            if !device.kind.isEmpty { flags.append(device.kind) }
            flags.append(device.selected ? "selected" : "not selected")
            if device.active { flags.append("active") }
            flags.append(device.available ? "available" : "unavailable")
            if device.supportsAudio { flags.append("audio") }
            if device.supportsVideo { flags.append("video") }
            if device.isProtected { flags.append("protected") }
            flags.append("volume=\(device.soundVolume)")
            if !device.networkAddress.isEmpty { flags.append("address=\(device.networkAddress)") }
            return "  \(Self.oneLine(device.name)) · " + flags.joined(separator: " · ")
        }
        return "AirPlay devices, in Music's own order.\n\n" + rows.joined(separator: "\n")
    }

    public func eqPresets(_ presets: [EQPresetInfo], total: Int) -> String {
        guard !presets.isEmpty else {
            return total == 0 ? "Music has no equaliser presets." : "(nothing at this offset)"
        }
        let rows = presets.map { preset -> String in
            let levels = preset.bands.map { String(format: "%g", $0) }.joined(separator: " ")
            return "  \(Self.oneLine(preset.name)) · "
                + (preset.modifiable ? "modifiable" : "built in")
                + " · preamp=\(String(format: "%g", preset.preamp)) · bands(dB)=\(levels)"
        }
        return "Equaliser presets, in Music's own order. Bands run 32 Hz to 16 kHz.\n\n"
            + rows.joined(separator: "\n")
    }

    public func updatedPlaylist(
        _ playlist: PlaylistInfo, readBack: [String: PropertyValue],
        textWidth: Int = ToolCatalog.longTextClipWidth, notices: [String] = []
    ) -> String {
        var clipped: [String] = []
        let shown = PropertyTable.playlist.compactMap { property -> (String, String?)? in
            guard let value = readBack[property.key] else { return nil }
            guard property.key == "description" else { return (property.argument, value.shown) }
            let text = Self.longText(
                value.shown, field: "Description", width: textWidth, tool: ToolCatalog.playlistGetName)
            if let notice = text.notice { clipped.append(notice) }
            return (property.argument, text.text)
        }
        return ToolStandard.withNotices(
            notices + clipped,
            "Playlist \"\(Self.oneLine(playlist.name))\" now holds:\n\n"
                + Self.block(shown + [("id", playlist.persistentID)]))
    }

    static func level(_ value: Double) -> String {
        String(format: "%g", value)
    }

    func changeLines(
        table: [WritableProperty], asked: [String: PropertyValue], previous: [String: PropertyValue]
    ) -> (text: String, notices: [String]) {
        func shown(_ value: PropertyValue?) -> String {
            guard let value else { return "(not read)" }
            if case .text = value { return "\"\(value.shown)\"" }
            return value.shown
        }
        let lines = table.compactMap { property -> String? in
            guard asked[property.key] != nil else { return nil }
            return "  \(property.argument): \(shown(previous[property.key]))"
        }
        return ("Previous values, before this change:\n" + lines.joined(separator: "\n"), [])
    }

    public func sources(_ sources: [SourceInfo], total: Int) -> String {
        guard !sources.isEmpty else {
            return total == 0 ? "Music reports no sources." : "(nothing at this offset)"
        }
        let rows = sources.map { source -> String in
            var facts = [source.kind]
            if source.capacity > 0 {
                facts.append("capacity=\(Self.megabytes(source.capacity))")
                facts.append("free=\(Self.megabytes(source.freeSpace))")
            }
            facts.append("id=\(source.persistentID)")
            return "  \(Self.oneLine(source.name)) · " + facts.joined(separator: " · ")
        }
        return "Sources, in Music's own order.\n\n" + rows.joined(separator: "\n")
    }

    public func artworks(_ artworks: [ArtworkInfo], total: Int, owner: String) -> String {
        guard !artworks.isEmpty else {
            return total == 0
                ? "\(owner) holds no artwork that Music has stored; it does not look inside the audio file."
                : "(nothing at this offset)"
        }
        let rows = artworks.map { artwork -> String in
            var facts = ["kind=\(artwork.kind)", "\(artwork.bytes) bytes"]
            if artwork.downloaded { facts.append("downloaded by Music") }
            if !artwork.description.isEmpty {
                facts.append("description=\(Self.oneLine(artwork.description))")
            }
            return "  \(artwork.index). " + facts.joined(separator: " · ")
        }
        return "\(Self.plural(total, "artwork")) of \(owner), in Music's order.\n\n" + rows.joined(separator: "\n")
    }

    static func namedID(_ name: String, _ identifier: String) -> String {
        "\"\(oneLine(name))\" (id=\(identifier))"
    }

    func trackLines(_ ids: [String], names: [String: String]) -> String {
        ids.map { identifier in
            "  \(names[identifier].map(Self.oneLine) ?? "(name not read)") · id=\(ToolStandard.echo(identifier))"
        }.joined(separator: "\n")
    }

    public func addedFiles(
        _ outcome: IDOutcome, asked: Int, names: [String: String], playlist: PlaylistInfo?
    ) -> String {
        var text = "Music imported \(Self.plural(outcome.done.count, "track")) from "
            + "\(Self.plural(asked, "file"))."
        if let playlist {
            text += " They went into the playlist \(Self.namedID(playlist.name, playlist.persistentID))."
        }
        if !outcome.done.isEmpty { text += "\n\nNew tracks:\n" + trackLines(outcome.done, names: names) }
        if outcome.done.count != asked {
            text += "\n\nMusic returned fewer tracks than files: a file it could not import "
                + "is not named, so check the library before adding it again."
        }
        return text
    }

    public func batch(
        _ outcome: IDOutcome, verb: String, converting: Bool, names: [String: String]
    ) -> String {
        var text = "\(verb) \(Self.plural(outcome.done.count, "track"))."
        if !outcome.done.isEmpty {
            text += (converting ? "\n\nNew tracks:\n" : "\n\nTracks:\n")
                + trackLines(outcome.done, names: names)
        }
        if !outcome.missing.isEmpty {
            text += "\n\nThe library holds no track with:\n" + Self.idList(outcome.missing)
        }
        if !outcome.failed.isEmpty {
            text += "\n\nMusic did not confirm:\n" + trackLines(outcome.failed, names: names)
        }
        return text
    }

    public func removedTrack(_ outcome: RemovalOutcome, track: String, playlistID: String) -> String {
        "Removed one entry of \(track) from \(Self.namedID(outcome.playlistName, playlistID)). "
            + "\(Self.plural(outcome.remaining, "entry")) of it "
            + "\(outcome.remaining == 1 ? "remains" : "remain") in that playlist. The track stays "
            + "in the library."
    }

    public func deletedPlaylist(_ playlist: PlaylistInfo) -> String {
        "Deleted the playlist \(Self.namedID(playlist.name, playlist.persistentID)), which held "
            + "\(Self.plural(playlist.trackCount, "track")). The tracks stay in the library."
    }

    public func movedPlaylist(
        _ playlist: PlaylistInfo, folder: PlaylistInfo, previousFolder: String?
    ) -> String {
        "Moved the playlist \(Self.namedID(playlist.name, playlist.persistentID)) into the folder "
            + "\(Self.namedID(folder.name, folder.persistentID))"
            + (previousFolder.map { ", out of the folder \"\(Self.oneLine($0))\"" } ?? ", out of the top level")
            + "."
    }

    public func trackListing(
        _ tracks: [TrackRow], offset: Int, read: TrackPage, scope: String, order: String,
        notices: [String], whenEmpty: String? = nil
    ) -> String {
        let notices =
            notices + Self.position(shown: tracks.count, offset: offset, read: read, things: "tracks")
            + Self.commentNotice(tracks)
        var text: String
        if let total = read.total(after: offset, shown: tracks.count) {
            guard total > 0 else {
                return ToolStandard.withNotices(
                    notices, "No tracks match \(scope)." + (whenEmpty.map { " " + $0 } ?? ""))
            }
            text = "\(Self.plural(total, "track")) \(total == 1 ? "matches" : "match") \(scope), in \(order)."
        } else {
            text = "Tracks matching \(scope), in \(order)."
        }
        text += "\n\n"
        text += tracks.isEmpty
            ? "  " + Self.nothing("(none read)", skipped: offset)
            : rows(tracks, startingAt: offset).joined(separator: "\n")
        return ToolStandard.withNotices(notices, text)
    }

    public func playlistListing(
        _ playlists: [PlaylistInfo], offset: Int, read: PlaylistPage, notices: [String]
    ) -> String {
        let notices =
            notices + Self.position(shown: playlists.count, offset: offset, read: read, things: "playlists")
        let total = read.total(after: offset, shown: playlists.count)
        if total == 0 {
            return ToolStandard.withNotices(notices, "No playlists.")
        }
        let head = total.map { Self.plural($0, "playlist") } ?? "Playlists"
        var lines = [head + ", in Music's own order."]
        lines.append("")
        if playlists.isEmpty {
            lines.append("  " + Self.nothing("(none read)", skipped: offset))
        }
        let width = playlists.map { Self.oneLine($0.name).count }.max() ?? 0
        for playlist in playlists {
            var line = "  " + Self.pad(Self.oneLine(playlist.name), to: width)
            line += "  \(Self.plural(playlist.trackCount, "track"))"
            if playlist.duration > 0 { line += " · \(Self.clock(Double(playlist.duration)))" }
            line += " · \(describe(playlist))"
            line += " · id=\(playlist.persistentID)"
            lines.append(line)
        }
        lines.append("")
        lines.append(
            "Only playlists marked \"accepts tracks\" can take a music_add_to_playlist call.")
        return ToolStandard.withNotices(notices, lines.joined(separator: "\n"))
    }

    func describe(_ playlist: PlaylistInfo) -> String {
        if !playlist.specialKind.isEmpty { return playlist.specialKind.lowercased() }
        if !playlist.isUserPlaylist { return "maintained by Music" }
        if playlist.isGenius { return "Genius" }
        if playlist.isSmart { return "smart" }
        return "accepts tracks"
    }

    public func playlistDetail(
        _ playlist: PlaylistInfo, tracks: [TrackRow], offset: Int, read: TrackPage,
        notices: [String], textWidth: Int = ToolCatalog.longTextClipWidth
    ) -> String {
        let description = playlist.detail.map {
            Self.longText(
                $0.description, field: "Description", width: textWidth, tool: ToolCatalog.playlistGetName)
        }
        let notices =
            notices + [description?.notice].compactMap { $0 }
            + Self.position(
                shown: tracks.count, offset: offset, read: read, expected: playlist.trackCount,
                things: "tracks")
            + Self.commentNotice(tracks)
        var lines = [Self.oneLine(playlist.name)]
        lines.append("")
        lines.append(
            Self.block([
                ("id", playlist.persistentID),
                ("tracks", "\(playlist.trackCount)"),
                (
                    "total time",
                    playlist.duration > 0 ? Self.clock(Double(playlist.duration)) : nil
                ),
                ("kind", describe(playlist)),
                ("description", description?.text),
                ("parent folder", playlist.detail.flatMap { $0.parentName.isEmpty ? nil : Self.oneLine($0.parentName) }),
                (
                    "flags",
                    playlist.detail.map { detail in
                        [
                            detail.favorited ? "favourite" : nil, detail.disliked ? "disliked" : nil,
                            detail.shared ? "shared" : nil, detail.visible ? nil : "hidden",
                        ].compactMap { $0 }.joined(separator: ", ")
                    }
                ),
                ("size", playlist.detail.map { Self.megabytes($0.size) }),
                ("not read", playlist.detail.flatMap { Self.unreadableText($0.unreadable) }),
                (
                    "music_add_to_playlist",
                    playlist.isEditable
                        ? "accepted"
                        : "refused — Music maintains this playlist itself"
                ),
            ]))
        lines.append("")
        if tracks.isEmpty {
            lines.append(Self.nothing("The playlist is empty.", skipped: offset))
        } else {
            lines.append("Tracks, in playlist order:")
            lines.append(contentsOf: rows(tracks, startingAt: offset))
        }
        return ToolStandard.withNotices(notices, lines.joined(separator: "\n"))
    }

    func trackFields(_ detail: TrackDetail, comment: String) -> String {
        let row = detail.row
        return Self.block([
            ("id", row.persistentID),
            ("artist", row.artist),
            ("album artist", row.albumArtist),
            ("album", row.album),
            ("composer", row.composer),
            ("genre", row.genre),
            ("year", row.year > 0 ? "\(row.year)" : nil),
            ("length", row.duration > 0 ? Self.clock(row.duration) : nil),
            ("bpm", row.bpm > 0 ? "\(row.bpm)" : nil),
            (
                "track",
                row.trackNumber > 0
                    ? "\(row.trackNumber)\(row.discNumber > 1 ? " (disc \(row.discNumber))" : "")"
                    : nil
            ),
            (
                "played",
                "\(row.playedCount)"
                    + (row.playedDate.map { ", last \(stamp($0, withTime: true))" } ?? "")
            ),
            (
                "skipped",
                "\(row.skippedCount)"
                    + (row.skippedDate.map { ", last \(stamp($0, withTime: true))" } ?? "")
            ),
            ("rating", "\(row.rating) of 100"),
            ("favourite", row.favorited ? "yes" : nil),
            ("disliked", row.disliked ? "yes" : nil),
            ("compilation", row.compilation ? "yes" : nil),
            ("added", row.dateAdded.map { stamp($0, withTime: true) }),
            ("kind", row.kind),
            ("size", Self.megabytes(row.size)),
            ("cloud", row.cloudStatus),
            ("sort name", detail.sortName == row.name ? nil : detail.sortName),
            ("comment", comment),
        ])
    }

    static func lyricsLines(_ lyrics: String, read: Bool = true) -> String {
        guard read else { return "  lyrics   (not read)" }
        guard !lyrics.isEmpty else { return "  lyrics   (none stored)" }
        return "  lyrics\n"
            + lyrics.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { "    \($0)" }.joined(separator: "\n")
    }

    static let shownElsewhere: Set<String> = [
        "name", "artist", "albumArtist", "album", "composer", "genre", "comment", "lyrics",
        "sortName", "year", "trackNumber", "discNumber", "bpm", "rating", "playedCount",
        "skippedCount", "favorited", "disliked", "compilation", "playedDate", "skippedDate",
    ]

    func extraFields(_ detail: TrackDetail) -> String {
        let rows = PropertyTable.track.compactMap { property -> (String, String?)? in
            guard !Self.shownElsewhere.contains(property.key),
                let value = detail.extras[property.key]
            else { return nil }
            switch value {
            case .text(let text) where text.isEmpty: return nil
            case .integer(0), .real(0), .boolean(false): return nil
            case .choice("unknown"): return nil
            default: return (property.argument, Self.oneLine(value.shown))
            }
        }
        return Self.block(rows)
    }

    public func trackRecord(_ detail: TrackDetail) -> String {
        var parts = [
            Self.trackName(detail.row), "", trackFields(detail, comment: detail.row.comment),
        ]
        let extra = extraFields(detail)
        if !extra.isEmpty { parts += ["", extra] }
        if let unreadable = Self.unreadableText(detail.unreadable) { parts += ["", "Not read: \(unreadable)"] }
        parts += ["", Self.lyricsLines(detail.lyrics, read: detail.unreadable["lyrics"] == nil)]
        return parts.joined(separator: "\n")
    }

    static func unreadableText(_ unreadable: [String: String]) -> String? {
        guard !unreadable.isEmpty else { return nil }
        return unreadable.keys.sorted().map { "\($0) (\(unreadable[$0] ?? ""))" }.joined(separator: ", ")
            + ", which Music refused to read; they are not empty"
    }

    static let unsettledNotice =
        "Music had not settled when its state was read, so the player state below may no longer be true. Call music_get_player for the state once Music has settled."

    public func trackRecords(
        _ details: [TrackDetail], heldIDs: [String], missing: [String], lyricsWidth: Int,
        notices: [String]
    ) -> String {
        var notices = notices
        let single = "\(ToolCatalog.trackGetName) and a single id"
        if !heldIDs.isEmpty {
            let named = heldIDs.map(ToolStandard.echo).joined(separator: ", ")
            notices.append(
                Notice.notShown(
                    count: heldIDs.count, things: "track(s) asked for",
                    pass: "these ids in another call (\(named))"))
        }
        if details.contains(where: { $0.lyrics.count > lyricsWidth }) {
            notices.append(Notice.clipped(field: "Lyrics", width: lyricsWidth, tool: single))
        }
        if details.contains(where: { $0.row.comment.count > ToolCatalog.commentClipWidth }) {
            notices.append(
                Notice.clipped(field: "Comment", width: ToolCatalog.commentClipWidth, tool: single))
        }
        var blocks: [String] = []
        if !missing.isEmpty {
            blocks.append(
                "Not found: \(missing.map(ToolStandard.echo).joined(separator: ", ")) — run "
                    + "music_search again, a persistent id does not survive the track leaving "
                    + "the library.")
        }
        for detail in details {
            var block = [
                Self.trackName(detail.row), "",
                trackFields(detail, comment: Self.clip(detail.row.comment, to: ToolCatalog.commentClipWidth)),
            ]
            if let unreadable = Self.unreadableText(detail.unreadable) { block += ["", "Not read: \(unreadable)"] }
            block += [
                "",
                Self.lyricsLines(
                    Self.clip(detail.lyrics, to: lyricsWidth), read: detail.unreadable["lyrics"] == nil),
            ]
            blocks.append(block.joined(separator: "\n"))
        }
        return ToolStandard.withNotices(notices, blocks.joined(separator: "\n\n"))
    }

    public func createdPlaylist(_ playlist: PlaylistInfo, folder: Bool) -> String {
        """
        Created the \(folder ? "folder playlist" : "playlist") \(Self.namedID(playlist.name, playlist.persistentID)). It is empty.
        """
    }

    static func idList(_ ids: [String]) -> String {
        ids.map { "  " + ToolStandard.echo($0) }.joined(separator: "\n")
    }

    public func added(
        _ outcome: AddOutcome, playlistID: String, requested: [String], names: [String: String]
    ) -> String {
        var text =
            "Added \(Self.plural(outcome.added, "track")) "
            + "to \(Self.namedID(outcome.playlistName, playlistID)). Nothing already in it was changed."
        let skipped = Set(outcome.missing + outcome.failed)
        var seen: Set<String> = []
        let went = requested.filter { !skipped.contains($0) && seen.insert($0).inserted }
        if !went.isEmpty { text += "\n\nTracks:\n" + trackLines(went, names: names) }
        if !outcome.missing.isEmpty {
            let one = outcome.missing.count == 1
            text += "\n\n\(Self.plural(outcome.missing.count, "id")) did not resolve and "
            text += "\(one ? "was" : "were") skipped:\n"
            text += Self.idList(outcome.missing)
            text += "\n\nA persistent id stops resolving once the track leaves the library. Look "
            text += "them up again with music_search."
        }
        if !outcome.failed.isEmpty {
            let one = outcome.failed.count == 1
            text += "\n\nMusic did not confirm adding \(Self.plural(outcome.failed.count, "track")):\n"
            text += trackLines(outcome.failed, names: names)
            text += "\n\n\(one ? "It" : "They") may still have gone in. Read the playlist with "
            text += "music_get_playlist before adding \(one ? "it" : "them") again, or "
            text += "\(one ? "it goes" : "they go") in twice."
        }
        return text
    }
}
