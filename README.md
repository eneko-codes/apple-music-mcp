# apple-music-mcp

A local MCP server, written in Swift, that gives Claude the macOS Music app through Apple events it builds, sends and decodes itself, with no Scripting Bridge and no Objective-C. It ships as a Claude extension.

Music has no framework a separate process can use for the local library, so this server drives Music.app itself. Music must already be running: the server never launches it, because Music can start playing out loud the moment it opens.

Not affiliated with or endorsed by Apple Inc.

## Tools

Names follow Music's own scripting dictionary. Each tool is one switch in Claude, and each switch is one kind of effect. A track is named by its title and artist and a playlist by its name beside every id, in results and receipts.

| Tool | What it does |
|---|---|
| `music_choose_folder` | Opens the macOS folder panel, where you choose the folders the server may use. |
| `music_status` | Reports whether Music is running and whether this server may drive it, says exactly what to enable and where if it may not, and shows the page sizes, the time limit and the folders files are read from. |
| `music_get_player` | Reads the player: state, position, volume, mute, shuffle and its mode, repeat, equaliser and AirPlay switches, the current track, its playlist and any stream title and URL, cut to 300 characters unless text_width asks for more. |
| `music_search` | Searches the library, or one playlist, with Music's own search, optionally in one text area, one page of tracks at a time; limit and offset reach the rest. |
| `music_list_tracks` | Returns library rows one page at a time, with the fields Music stores about a track: play count and last played, skip count, rating, favourite flag, date added and more. limit and offset reach every row, however large the library; from_date and to_date bound the date added. |
| `music_list_playlists` | Lists the playlists one page at a time, each with its id, track count, total time, and whether music_add_to_playlist can append to it; limit and offset reach the rest. |
| `music_get_playlist` | Returns a playlist's details, its description cut to 300 characters unless text_width asks for more, and one page of its tracks as raw rows, the same shape music_list_tracks returns; limit and offset reach every track. |
| `music_get_track` | Given one id, returns everything Music stores about that track, every property and the lyrics included, one window at a time when it is long. Given several (up to 20), returns each record with its lyrics shortened to 500 characters. |
| `music_list_sources` | Lists Music's sources: the library, discs, shared libraries, with capacity and free space where they have a fixed size. |
| `music_list_airplay_devices` | Lists the AirPlay devices Music knows, with their kind, selection, availability, capabilities, password protection and volume. |
| `music_list_eq_presets` | Lists the equaliser presets with their preamp and ten band levels. |
| `music_list_artwork` | Lists the artwork of one track or one playlist, 25 pieces to a page, with each piece's index, kind, size and description; limit and offset reach the rest. |
| `music_export_playlist` | Asks Music to export one playlist and returns the text in a window; nothing is written to disk. |
| `music_update_player` | Changes the position, the sound volume, mute, shuffle and its mode, repeat and the equaliser switch at once, audibly to whoever is at the machine. |
| `music_play` | Starts playback at once: the current track, or a track or playlist by id, optionally once. |
| `music_control` | Sends one transport command at once: pause, playpause, stop, resume, next_track, previous_track, back_track, fast_forward or rewind. |
| `music_update_track` | Changes any writable property of one library track except its title: tags, sort names, ratings, counts, flags, dates, media kind and more. The receipt gives each previous value. A title is refused with the name of `music_rename_track`. |
| `music_rename_track` | Changes the title of one library track. Needs the track's expected name; the receipt gives the previous title. |
| `music_create_playlist` | Creates a new, empty playlist, or folder playlist, in Music. A name already in use is not refused. |
| `music_update_playlist` | Changes the description, favourite, disliked and shared properties of a playlist a person made. The receipt gives each previous value. A name is refused with the name of `music_rename_playlist`. |
| `music_rename_playlist` | Changes the name of a playlist a person made. Needs the playlist's expected name; the receipt gives the previous name. |
| `music_move_playlist` | Moves a playlist a person made into a folder playlist, and says which folder. Needs the playlist's expected name. |
| `music_add_to_playlist` | Appends up to 100 tracks to an existing playlist and names each. It only ever adds: nothing already in the playlist is removed, replaced or reordered, and a track already there gains a second entry. |
| `music_add_files` | Asks Music to import up to 100 audio files, which must lie in a chosen folder, into the library and optionally a playlist, and names each new track. |
| `music_convert_tracks` | Asks Music to convert up to 20 library tracks with its current encoder, adding new tracks and files, and names each new track. |
| `music_refresh_tracks` | Asks Music to re-read the tags of up to 20 file tracks from their files, replacing what the library held. Needs confirm=true. |
| `music_update_airplay_device` | Selects or deselects one AirPlay device for output and sets its own volume, audibly. |
| `music_update_eq_preset` | Changes the preamp and band levels of one modifiable equaliser preset. The receipt gives each previous level. |
| `music_download` | Asks Music to download a cloud track, or the cloud tracks of a playlist, to this Mac. |
| `music_update_artwork` | Sets an image file from a chosen folder as the artwork of a track or playlist, replacing a piece or adding one, and reads the piece back to check Music kept it. Needs confirm=true. |
| `music_save_artwork` | Writes one piece of artwork as a new file in the folder chosen last, never overwriting. |
| `music_save_playlist_export` | Writes the export of a playlist as a new file in the folder chosen last, never overwriting. |
| `music_reveal` | Shows a track or a playlist in Music's window, which changes what is on screen. |
| `music_select` | Selects a track or a playlist in Music's front window, which changes what is on screen. |
| `music_delete_playlist_track` | Removes one entry of a track from one playlist a person made, and nothing else: the track is never removed from the library. Permanent; needs the expected names of the track and the playlist, and confirm=true. |
| `music_delete_library_track` | Removes a track from the library itself, and so from every playlist it is in. Permanent; needs the track's expected name and confirm=true. |
| `music_delete_playlist` | Deletes a playlist a person made; its tracks stay in the library. A folder playlist that holds playlists is refused. Permanent; needs the playlist's expected name and confirm=true. |

## What it can reach

| What | Why | Where macOS asks |
|---|---|---|
| Music, by Apple events | every tool but `music_status` | System Settings → Privacy & Security → Automation → apple-music-mcp → Music, asked on the first call that sends an event |
| The folders you choose, read and write | files read by `music_add_files` and `music_update_artwork`, files written by `music_save_artwork` and `music_save_playlist_export` into the one chosen last | the macOS folder panel that `music_choose_folder` opens |
| `~/Library/Logs/codes.eneko.mcp/` | the call log | none |

No folder of yours is written into the code or the entitlements. A path outside the chosen folders is refused before any event is sent, and the error says to call `music_choose_folder`, which opens the panel at that file's folder. Your Music folder is no exception: to import from it, choose it or the folder inside it that holds the files. The sandbox has no network access. `music_status` asks macOS for the Automation state without sending an event, and nothing is opened or asked for when the server starts.

- A chosen folder is open to the server with everything inside it, for reading and for new files. Choose the narrowest folder that holds what you need.
- The choice is kept in the server's own sandbox container as a security-scoped bookmark and holds after a restart. To withdraw every choice, delete `chosen-folders.plist` from `~/Library/Containers/codes.eneko.apple-music-mcp/Data/Library/Application Support` and restart Claude.

Music opens a file with the access of this server, which is why the folder of an imported file must be chosen although Music, not the server, reads its content. A Finder alias given as a file is followed to its original, which has to be in a chosen folder too, and the result says so.

## Log

Every call is written to `~/Library/Logs/codes.eneko.mcp/apple-music-mcp-<date>.jsonl`, readable by the account only and kept for 90 days. A line holds the time, the tool, its effect, the kind and names and ids of the objects touched, how many, the outcome, the kind of error and the duration. A call that deletes is written before it acts and after. It never holds a search text, a result or the value of an argument other than the names. stderr holds only the event, the tool, the kind of error and the duration.

## Install

Requirements: macOS 27.0 or later, Swift 6.0 or later (Xcode 27) and a code signing identity, because an ad-hoc signature makes macOS ask for every permission again after each rebuild.

Run `./scripts/pack.sh` from the repository folder, with `MCPB_SIGN_IDENTITY` set to the name or hash of your certificate. It builds the release binary for Apple silicon, signs it, checks the sandbox and the tools, takes the icon from the Music app installed on this Mac and writes `dist/apple-music-mcp.mcpb`. Open that file with Claude to install it.

The Swift build leaves a linker signature that macOS treats as signed by nobody, so the script always signs again.

## Known limits

- What was run against the real Music (1.7.3 on macOS 27.3, invented playlist and folder): listing and reading tracks, playlists and sources, creating, renaming, describing, moving and deleting playlists, adding and removing entries, export in M3U8, XML and the default format, artwork listing and saving, AirPlay devices and equaliser presets, and playback with volume, position, shuffle and repeat.
- Not run against the real Music: the reads that name tracks for receipts, the reads of previous values before an edit, filtered listings with several conditions, writing artwork or track properties, adding, converting, refreshing, downloading or deleting library tracks, changing an AirPlay device or a preset, `music_reveal` and `music_select`, and every tool through the installed extension with macOS permissions.
- Music gives a range of objects only for the tracks of its library; for another playlist, for playlists and for artwork it refuses one, so those are read through every element or one by one.
- Music changes some values on its own: a description and a favourite mark written to a new playlist read back correctly and were empty a little later, and a repeat mode set while nothing is loaded is ignored, which the result says.
- A property Music refuses to read is named with its error number and never shown as empty; a value Music reports as missing reads as empty or zero.
- The player state after `music_play` and `music_control` is read once Music has settled, for at most three seconds, and the result says when it had not.
- Not available: a play queue, the current encoder and visuals, windows, fixed indexing, full screen, the location of a file track, subscription and radio playlists, `quit`, `print` and `open location`. What Music does with the audio file of a deleted library track is Music's own setting.
- Playlists Music maintains itself refuse changes: smart, Genius, folder, library and purchased playlists take no added or removed tracks, and library, Genius and purchased playlists cannot be renamed, moved or deleted. A folder playlist is deleted only while it holds no playlist, because the dictionary does not say what deleting a folder does to them.
- AirPlay devices and equaliser presets are addressed by name, and a name carried by more than one is refused. Their properties are in no access group of the dictionary, so the entitlement is the Apple events exception for Music.
- Each page is a new reading: a track added or removed between two calls shifts the pages that follow.
- One call takes at most 20 ids in `music_get_track`, `music_convert_tracks` and `music_refresh_tracks`, and 100 in `music_add_to_playlist` and `music_add_files`.
- An edit of a track or playlist whose previous values exceed 10000 characters each, or 20000 together, is refused before anything changes, because its receipt could not give them back. A failure partway through an edit names the properties already changed with their previous values.
- Rows are raw: there is no aggregation or ranking, and play counts are shared by every device synced to the library.

## Development

`swift build --build-tests` and `swift test` run entirely against in-memory fakes, with Music closed and no permission. `SdefTests` reads Music's scripting dictionary when it is installed and fails when a term this server uses differs from it.

## Licence

MIT.
