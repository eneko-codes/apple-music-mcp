# CLAUDE.md

## Data rule

Do not modify the library, and do not call `music_play`, `music_control` or `music_update_player` (audible immediately in the room) unless asked.

Tests run against fakes: in-memory doubles, fixtures, data invented for the test. Never the owner's real library.

Debugging against live data is the owner's call, not yours. Ask in chat as an explicit choice, saying exactly what you will run, which live data it touches, and what it would create, change or delete and whether that is undoable. A yes covers that run only.

Then take the gentlest route that answers it: read without writing; failing that, create your own playlist named `TESTING: ...` and remove it in the same session with `music_delete_playlist`; failing that, work on a copy. Touching what the owner made is the last resort, has to have been named in the ask, and has to be undoable.

## What this is

A local MCP server (Swift 6, stdio) for the Music app, driven by Apple events built in this process. Music must already be running; the server never launches it. There is no third-party dependency and no Scripting Bridge: `scripts/check-no-scripting-bridge.sh` fails `pack.sh` and `NoScriptingBridgeTests` when a source names it.

## Apple technology

`Descriptors` (`AppleEventDescriptors.swift`) turns a `ScriptEvent` into an `NSAppleEventDescriptor` and a reply back into an `EventValue`, `SystemMusicConnection` sends it, and `MusicSession` and `EventMusicStore` build and read the events. `AEDeterminePermissionToAutomateTarget` with `askUserIfNeeded: false` checks consent without sending an event, and `music_status` uses only that.

`sdef /System/Applications/Music.app` is the authority on what is possible. Every class, property, enumerator, command and code this server sends is in `MusicDictionary.swift` as `MusicTerms`, and `SdefTests` fails on any that differs from the installed dictionary. A new property or command is one entry in `MusicTerms`.

Used: every command of the Music Suite except `quit`, `open location`, `print`, `close`, `run`, `count`, `exists`, `open` and `save`, plus `delete`, `duplicate`, `make` and `move`. Not used: window classes, `visual`, `encoder` and `current encoder`, `fixed indexing`, `full screen`, `file track.location`, and subscription and radio tuner playlists.

Writable track and playlist properties are one table, `PropertyTable` in `Properties.swift`, which builds the schemas and the argument parsing; `tableMatchesTheDictionary` fails when a key is missing or read-only there.

Access groups of the dictionary do not cover AirPlay devices and equaliser presets, so the entitlement is the `temporary-exception.apple-events` entry for `com.apple.Music`.

## Files

`FileAccess` is the only code that touches the file system. It reads inside the folders the person chose: `ChosenFolders` opens the panel, keeps the bookmarks and reopens them, and no code or entitlement names one. It resolves them when a call asks and never at launch, with Finder aliases (`FinderAlias.swift`), `..`, links and letter case resolved, and refuses any other path before an Apple event is sent, because Music opens the file with this process's access.

It writes only straight into the folder chosen last, under a hidden `.apple-music-mcp-<UUID>` name first, checks the size, and moves it to its name or the next number, which `moveItem` refuses to overwrite. A file is read through one descriptor opened with `O_NOFOLLOW` whose `F_GETPATH` is checked again, and must be a regular file no larger than the limit.

A refusal by macOS (`EPERM`, `EACCES`) becomes `ToolError.accessRefused` and a path outside the chosen folders `ToolError.outsideFolders`; `ChosenFolders.refusal` words both.

## Names and confirmation

A track is named `title — artist` (`Format.trackName`), a playlist by its name, and `trackNames` on the store reads only those two properties for many ids. `ToolReply` carries the objects a call touched, and `MusicTools.concerning` records them as soon as they are known, so a failure names its object too.

`MusicTools.confirmations` is the one list of tools that need `confirm=true`, checked right after the argument names and before Music is asked anything. `expected_name` (`expected_names` for `music_delete_playlist_track`) is compared with the present name read just before the change.

`music_update_track`, `music_update_playlist` and `music_update_eq_preset` keep no earlier value in Music, so their receipts give each previous value (`TrackUpdate.previous`, read before every `set`), which is why they declare `unconfirmedBecause` instead of requiring `confirm`. `applyEdits` reads every previous value before the first write, refuses the edit when they exceed `ToolCatalog.previousValueWidth` each or `previousValuesTotal` together, and names what was already changed (`ToolError.partlyChanged`) when a later write fails.

## Architecture

Sizes are constants in `ToolCatalog`, and the schemas and `music_status` quote them by interpolation. `BoundsTests` holds every bound, notice and length.

Listings page at the source: the store asks Music once for the count (or, with a filter, for the `id` of every match of a `whose` clause that Music evaluates), passes over `skip` candidates without reading them and reads the rest in chunks of `EventMusicStore.readChunk`. Only the library gives a range specifier (`tracks 26 thru 50`); for another playlist the chunk is a `whose` of its ids. `WalkPage.stop` decides whether more rows exist, never a count.

A track record is one long text windowed with `ToolStandard.window`; several records clip lyrics and comment. A listing page is rendered through `ToolStandard.fitting` or `ToolStandard.page`, which halve what would not fit, and the objects returned are those of the last rendering.

Reads that fail are never empty: `MusicSession.read` throws `ToolError.readFailed` with the property and the error number, and only `missing value` reads as empty. The detail of a track or playlist lists what Music refused as `unreadable`.

Writes are read back and name any property Music did not keep (`ToolError.didNotTake`). Deletes verify in the store that the entry or playlist is gone, reading again for at most `EventMusicStore.defaultSettleLimit`, and refuse playlists Music maintains itself.

`MusicTools.handle` abandons a call at `defaultTimeout`. A walk carries a deadline (`defaultReadBudget`) and a walk cut short returns what it read under `Notice.partial`.

## What the tests cannot show

`FakeMusicConnection` answers descriptors the way the tests script them, so no test shows how Music answers a `whose`, a `make` or an `export`; it refuses the ranges the real Music was seen to refuse. Those shapes are the owner's to verify against a real library, asked for as the data rule says.
