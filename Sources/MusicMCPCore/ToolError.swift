import Foundation

public struct ChangedProperty: Sendable, Equatable {
    public let argument: String
    public let previous: String
}

public enum ToolError: Error, Equatable {
    case notAvailable(MusicAvailability)
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case badDate(argument: String, value: String)
    case unknownArgument(name: String, tool: String, allowed: [String])
    case unknownTool(String)
    case notFound(ids: [String])
    case tooManyIDs(argument: String, given: Int, most: Int)
    case playlistNotFound(id: String)
    case nameNotFound(name: String)
    case nameAmbiguous(name: String)
    case notModifiable(name: String)
    case notAFolder(name: String)
    case folderNotEmpty(name: String, playlists: Int)
    case trackNotInPlaylist(id: String, playlist: String)
    case outsideFolders(path: String, folders: [String])
    case accessRefused(folder: String)
    case nameMismatch(kind: String, expected: String, present: String)
    case notAFile(path: String)
    case fileFailure(domain: String, code: Int)
    case noSuchArtwork(index: Int, count: Int)
    case confirmationRequired(tool: String, what: String)
    case nothingToChange(tool: String, arguments: [String])
    case renameElsewhere(tool: String, use: String)
    case exactlyOne(of: [String])
    case didNotTake(tool: String, fields: [String])
    case previousTooLong(property: String, characters: Int, limit: Int)
    case partlyChanged(changed: [ChangedProperty], cause: String)
    case playlistNotEditable(name: String, reason: String)
    case noTracksGiven
    case unknownCommand(String)
    case storeFailure(String)
    case aliasNotFollowed(FinderAlias.Problem)
    case readFailed(property: String, number: Int, detail: String?)
    case eventTimedOut(seconds: Int)
    case timedOut(seconds: Int, tool: String)

    static let idsListed = 3

    static let storeDetailWidth = 500

    public var message: String {
        switch self {
        case .notAvailable(let state):
            return Self.availabilityMessage(state)

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .badDate(let argument, let value):
            return """
                Argument '\(argument)' is not a date this server accepts: '\(ToolStandard.echo(value))'

                Use 2026-08-12, 2026-08-12T09:00, or 2026-08-12T09:00:00+02:00, and a day \
                and time that exist.
                """

        case .unknownArgument(let name, let tool, let allowed):
            return """
                '\(ToolStandard.echo(name))' is not an argument of \(tool).

                \(allowed.isEmpty ? "It takes none." : "It takes: " + allowed.joined(separator: ", ") + ".")
                """

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .notFound(let ids):
            let listed = ids.prefix(Self.idsListed).map { "'\(ToolStandard.echo($0))'" }
                .joined(separator: ", ")
            let others = ids.count - Self.idsListed
            return """
                The library holds no track with id \(listed)\(others > 0 ? " or the \(others) other ids given" : "").

                Track ids are Music's persistent ids. They survive a restart but not the
                removal of the track, and they cannot be typed by hand. Run music_search
                or music_list_tracks again rather than reusing an id from an earlier
                conversation.
                """

        case .tooManyIDs(let argument, let given, let most):
            return """
                '\(argument)' holds \(given) ids and one call takes at most \(most). Nothing \
                was read or changed.

                Split the ids across several calls of at most \(most) each.
                """

        case .playlistNotFound(let id):
            return """
                No playlist carries id '\(ToolStandard.echo(id))'.

                Playlist ids come from music_list_playlists. Call it again — a playlist deleted
                in Music takes its id with it.
                """

        case .nameNotFound(let name):
            return """
                Nothing is called '\(ToolStandard.echo(name))'.

                Names come from music_list_airplay_devices and music_list_eq_presets. Call \
                the listing again: they follow what Music and the network offer now.
                """

        case .nameAmbiguous(let name):
            return """
                More than one is called '\(ToolStandard.echo(name))', so nothing was changed.

                Music addresses these by name alone. Rename one in Music, then try again.
                """

        case .notModifiable(let name):
            return """
                '\(ToolStandard.echo(name))' is one of Music's built-in presets and cannot be \
                modified. Nothing was changed.
                """

        case .notAFolder(let name):
            return """
                '\(ToolStandard.echo(name))' is not a folder playlist, so nothing can be moved \
                into it. Create one with music_create_playlist(folder=true).
                """

        case .folderNotEmpty(let name, let playlists):
            return """
                The folder '\(ToolStandard.echo(name))' holds \(playlists) playlist\(playlists == 1 ? "" : "s") \
                and was not deleted. Music's dictionary does not say what deleting a folder \
                does to the playlists inside it, so only an empty folder is deleted.

                Take the playlists out first (music_move_playlist into another folder, or \
                music_delete_playlist), then delete the folder.
                """

        case .trackNotInPlaylist(let id, let playlist):
            return """
                The playlist '\(ToolStandard.echo(playlist))' holds no entry of the track \
                '\(ToolStandard.echo(id))'. Nothing was removed from it, and the library was not \
                touched.

                Read the playlist with music_get_playlist for the tracks it holds.
                """

        case .outsideFolders(let path, let folders):
            return """
                '\(ToolStandard.echo(path))' is outside the folders this server may read: \
                \(folders.joined(separator: " and ")).

                Nothing was read or sent to Music. Put the file in one of them first.
                """

        case .accessRefused(let folder):
            return """
                macOS refused access to \(folder), and it does not ask. Nothing was read or changed.

                Open System Settings → Privacy & Security → Files & Folders, find apple-music-mcp, \
                and switch on \(folder). It works at once, without a restart; then repeat the call.
                """

        case .nameMismatch(let kind, let expected, let present):
            return """
                The \(kind) is named '\(ToolStandard.echo(present))', not '\(ToolStandard.echo(expected))'. \
                Nothing was changed.

                expected_name is compared ignoring letter case and surrounding spaces, and is the \
                full name. If the id is the one meant, pass the name shown here; if not, look for \
                the right object again.
                """

        case .notAFile(let path):
            return "'\(ToolStandard.echo(path))' is not a file that exists."

        case .fileFailure(let domain, let code):
            return "A file operation failed: \(domain) \(code)."

        case .noSuchArtwork(let index, let count):
            return """
                The item holds \(count) artwork\(count == 1 ? "" : "s"), so index \(index) does not exist.

                Call music_list_artwork for the indexes.
                """

        case .confirmationRequired(let tool, let what):
            return """
                \(tool) \(what) and needs confirm=true. Nothing was changed.
                """

        case .nothingToChange(let tool, let arguments):
            return """
                \(tool) was given nothing to change.

                Pass at least one of: \(arguments.joined(separator: ", ")).
                """

        case .renameElsewhere(let tool, let use):
            return """
                \(tool) does not rename. Nothing was changed.

                Use \(use) with the id, the present name as expected_name and the new name as name.
                """

        case .exactlyOne(let arguments):
            return "Pass exactly one of: \(arguments.joined(separator: ", "))."

        case .didNotTake(let tool, let fields):
            return """
                Music did not keep \(fields.joined(separator: ", ")) after \(tool). Its \
                answer differs from what was written.
                """

        case .previousTooLong(let property, let characters, let limit):
            return """
                Nothing was changed. The current value of \(property) holds \(characters) characters, more than the \(limit) that the receipt of an edit can give back, so the edit could not be undone.

                Read the current value with music_get_track or music_get_playlist and keep it, or change it in Music itself.
                """

        case .partlyChanged(let changed, let cause):
            let lines = changed.map { "  \($0.argument): \"\(ToolStandard.echo($0.previous))\"" }
                .joined(separator: "\n")
            return """
                The call failed after \(Format.plural(changed.count, "property")) had been changed; the others were not. Previous values of the changed ones (cut to \(ToolStandard.echoWidth) characters):
                \(lines)

                The failure: \(String(cause.prefix(Self.storeDetailWidth)))
                """

        case .playlistNotEditable(let name, let reason):
            return """
                '\(ToolStandard.echo(name))' cannot be changed by this call: \(ToolStandard.echo(reason))

                Music maintains this playlist itself. A smart playlist's contents are the \
                output of its rules, and the library, folders, Genius and purchased playlists \
                are Music's own. Call music_list_playlists to see which playlists a person \
                made.
                """

        case .noTracksGiven:
            return "music_add_to_playlist needs at least one id in 'track_ids'."

        case .unknownCommand(let raw):
            return """
                '\(ToolStandard.echo(raw))' is not a playback command.

                Use one of: \(PlaybackCommand.allCases.map(\.rawValue).joined(separator: ", ")).
                """

        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .storeFailure(let detail):
            return "Music returned an error: \(String(detail.prefix(Self.storeDetailWidth)))"

        case .eventTimedOut(let seconds):
            return ToolError.timedOut(seconds: seconds, tool: "").message

        case .readFailed(let property, let number, let detail):
            let reason = detail.map { ": \(String($0.prefix(Self.storeDetailWidth)))" } ?? ""
            return """
                Music could not read '\(ToolStandard.echo(property))' (error \(number))\(reason).

                The read failed; the value is not empty and not missing. A read changes nothing, \
                but if this followed a change, the change may have been made: read the item \
                again before repeating it.
                """

        case .timedOut(let seconds, let tool):
            return """
                The call did not finish within \(seconds) seconds and was abandoned. Music \
                does the work, one Apple event at a time, and it may be busy or showing a \
                dialog.

                \(Self.afterTimeout(tool))
                """
        }
    }

    static func afterTimeout(_ tool: String) -> String {
        switch tool {
        case ToolCatalog.addToPlaylistName:
            return """
                The add may still be going on or may have finished: nothing here can stop \
                it. Read the playlist with music_get_playlist before adding again, or the \
                tracks go in twice.
                """
        case ToolCatalog.createPlaylistName:
            return """
                The playlist may have been created all the same. Call music_list_playlists \
                before trying again, or a second one is made under the same name.
                """
        case ToolCatalog.controlName, ToolCatalog.playName, ToolCatalog.updatePlayerName:
            return """
                The command may have reached Music all the same. Call music_get_player to see \
                what it is doing before sending it again.
                """
        case ToolCatalog.updateTrackName, ToolCatalog.renameTrackName:
            return """
                The change may still have been made. Read the track with music_get_track \
                before changing it again.
                """
        case ToolCatalog.updatePlaylistName, ToolCatalog.renamePlaylistName, ToolCatalog.deletePlaylistName:
            return """
                The change may still have been made. Call music_list_playlists to see the \
                playlist before trying again.
                """
        case ToolCatalog.deleteTrackName:
            return """
                The entry may already have been removed. Read the playlist with \
                music_get_playlist before trying again, or a second entry of the track is \
                removed.
                """
        case ToolCatalog.updateAirPlayName:
            return """
                The change may still have been made. Call music_list_airplay_devices to see \
                the device before trying again.
                """
        case ToolCatalog.updateEQName:
            return """
                The change may still have been made. Call music_list_eq_presets to see the \
                preset before trying again.
                """
        case ToolCatalog.addFilesName, ToolCatalog.convertName:
            return """
                Music may still be importing or converting, and may have finished. Look with \
                music_list_tracks (from_date bounds the date added) before sending it again, \
                or the tracks are made twice.
                """
        case ToolCatalog.refreshName:
            return """
                The refresh may still be going on. Refreshing again is safe: it only re-reads \
                the files.
                """
        case ToolCatalog.saveExportName, ToolCatalog.saveArtworkName:
            return """
                The file may have been written. Look in Downloads before saving again: a \
                second save makes a second file with a number.
                """
        case ToolCatalog.updateArtworkName:
            return """
                The artwork may have been changed. Call music_list_artwork before trying \
                again, or a second piece is added.
                """
        case ToolCatalog.movePlaylistName:
            return """
                The move may have happened. Call music_get_playlist to see the folder it is \
                in before trying again.
                """
        case ToolCatalog.deleteLibraryTrackName:
            return """
                The track may already be gone. Call music_get_track before trying again.
                """
        case ToolCatalog.downloadName:
            return """
                Music may have accepted the request all the same. Asking again only repeats \
                it; the download goes on in Music.
                """
        default:
            let readsOnly =
                ToolCatalog.all().first { $0.name == tool }?.annotations.readOnlyHint == true
            return readsOnly
                ? """
                Nothing was changed. Ask for less: a lower limit, a narrower filter or \
                fewer ids. music_status says whether Music can be reached at all.
                """
                : """
                The change may still be going on or may have finished: nothing here can \
                stop it. Look before trying again.
                """
        }
    }

    static func availabilityMessage(_ state: MusicAvailability) -> String {
        switch state {
        case .ready:
            return "Music is running and automation is permitted."

        case .notInstalled:
            return """
                Music.app was not found on this Mac.

                This server drives the Music app through Apple events; without it there is
                nothing to talk to.
                """

        case .notRunning:
            return """
                Music is not running.

                This server never launches it, because Music can begin playing out loud as it opens. If the tool workspace_open_application is available, call it with bundleIdentifier com.apple.Music and repeat this call; otherwise ask the person to open Music.
                """

        case .consentNotGranted:
            return """
                Automation permission for Music has not been granted yet.

                macOS raises the dialog the first time this server sends an Apple event to Music. Call a Music tool other than music_status and ask the person to approve "apple-music-mcp wants to control Music".
                """

        case .automationDenied:
            return """
                Automation permission for Music is denied.

                Grant it in:
                  System Settings → Privacy & Security → Automation → apple-music-mcp → enable Music

                Then repeat the call. If Music is still refused, restart Claude. The grant is per target app: allowing Music says nothing about any other app.
                """
        }
    }
}
