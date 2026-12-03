<p align="center">
  <img src="extension/icon.png" width="128" height="128" alt="apple-music-mcp icon">
</p>

# apple-music-mcp

A local MCP server, written in Swift, exposing the macOS **Music** app to Claude through
Apple events (`ScriptingBridge`). It ships as a Claude extension.

Music has no framework a separate process can use for the local library, so this server
drives Music.app itself through Apple events. Music must already be
running — this server never launches it, because Music can start playing audio out loud
the moment it opens.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | What it does |
|---|---|
| `music_status` | Checks whether Music is running and whether this server may drive it. It reads no tracks and never launches Music. |
| `music_get_now_playing` | Reads what Music is playing, without changing it. |
| `music_search` | Finds tracks, albums, artists or playlists whose text matches a query, ignoring case, in name, artist, album artist, album and composer. For tracks, albums and artists it reads the first 2000 tracks of the library, or of what genre, year_from and year_to, or playlist_id leave, which Music applies before the scan, and then stops. Albums and artists are not objects in Music's dictionary: those two modes group the matching track rows. Playlists are matched by name without reading any track. |
| `music_list_tracks` | Lists the tracks of the library, or of one playlist with 'playlist_id', as raw rows with no analysis. Every filter mirrors a field Music stores, and they combine with AND; 'from_date' and 'to_date' bound the date a track was added, both included. Music applies the filters before anything is read, and there is no sort argument. Only the rows of the page are read, one Apple event per field, and each call reads the library again, so a track added or removed between two calls shifts the pages. |
| `music_list_playlists` | Lists the playlists. |
| `music_get_playlist` | Reads one playlist by its id. Only the rows of the page are read. |
| `music_get_track` | Reads one track, or several, by their ids, which are Music's persistent ids and cannot be typed by hand. |
| `music_create_playlist` | Creates one new, empty playlist in Music. It never replaces or empties an existing playlist. |
| `music_add_to_playlist` | Appends up to 100 tracks to one existing playlist. It only adds: nothing in the playlist is removed, replaced or reordered, and a track already there gains a second entry unless 'skip_duplicates' is true. Nothing here can undo an addition, and a call that timed out may still have gone through. |
| `music_control` | Changes what is playing on this Mac, at once and audibly to whoever is at the machine: starts or pauses playback, skips to the next or the previous track, or sets the system music volume. Calling it again does not undo it: "previous" goes to the previous track of the playlist, not to what was playing before. It changes nothing in the library and deletes nothing. A volume outside 0–100 is moved to the nearest level. |

## Install

### Requirements

- macOS 15 or later
- Swift 6.0 or later (Xcode 26 ships it)
- A code signing identity. Ad-hoc works, but every rebuild then asks for permission
  again — see Signing.

### Build and install

Releases on GitHub carry the source only, with no package, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it and writes `dist/apple-music-mcp.mcpb`. Then open `dist/apple-music-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

### Signing

The Swift build leaves a signature made by the linker. macOS treats a binary signed that way as signed by nobody and never shows it a permission dialog, so the packaging script always signs the binary again.

Unless told otherwise, it signs ad hoc: a signature with no certificate behind it. That is enough for macOS to run the server and to ask for the permissions it needs. But an ad-hoc signature carries no designated requirement, so macOS ties each permission to the hash of that one binary and asks again after every rebuild.

To keep permissions across rebuilds, sign with a certificate of your own: set `MCPB_SIGN_IDENTITY` to its name or its hash before running the script. Moving from ad hoc to a certificate, or from one certificate to another, costs one fresh round of permission dialogs.

### Set up

#### Grant the permission

Open Music first; the server will not launch it for you.

Call `music_status`. It reports the permission state **without sending an Apple event**
— it asks the system directly via `AEDeterminePermissionToAutomateTarget` with
`askUserIfNeeded: false`, so it is always safe to call first when something is failing.

Then call a tool that actually reads the library, such as `music_search`. macOS raises
*"apple-music-mcp wants to control Music"*. Approve it, and the grant appears under:

```
System Settings → Privacy & Security → Automation → apple-music-mcp → Music
```

The binary is **its own privacy subject**: Claude Desktop launches MCP servers through
`Contents/Helpers/disclaimer`, which calls `responsibility_spawnattrs_setdisclaim`.
Sending Apple events needs `NSAppleEventsUsageDescription`, embedded at link time. Note
that this is `Automation` permission — not the
separate `NSAppleMusicUsageDescription`/MusicKit grant, which this server never asks
for, because it never touches the media library through that framework.

If no dialog ever appears:

```bash
otool -P extension/server/apple-music-mcp | grep NSAppleEventsUsageDescription
```

## Known limits

- **No delete tool, deliberately.** A playlist created by mistake, or a duplicate
  `music_add_to_playlist` entry, has to be cleaned up in Music itself. `skip_duplicates`
  prevents the common case; it cannot repair one that already happened.
- **Every playlist Music maintains itself refuses added tracks**: smart, Genius, folder,
  library and purchased playlists, and any playlist that is not one a person made. Their
  contents are the output of Music's own rules or Music's own aggregation;
  `music_add_to_playlist` refuses them before adding anything, and `music_create_playlist`
  only ever makes a new, empty playlist.
- **A search scans at most 2,000 tracks.** Music does the reading, one round trip per
  property per track across the Apple event boundary, and a query is matched here, so
  `music_search` has to read tracks to search them. The ceiling is fixed, a search that
  stopped at it says so, and its narrowing arguments are the way past it. A track's name
  cannot be searched for in a part of the library no narrowing reaches.
- **A total short of the last page is Music's own count.** `music_list_tracks` reads just the
  page and asks Music how many tracks the filters leave. If Music gives no count, or one
  that contradicts the rows read, the result says that more exist, not how many.
- **Each page is a new reading.** A track added or removed between two calls shifts the
  pages that follow.
- **One call takes at most 20 ids in `music_get_track` and 100 in `music_add_to_playlist`.** More are
  refused whole, before anything is read or added: split them across calls.
- **No aggregation or ranking.** `music_list_tracks` and `music_get_playlist` return raw rows; there
  is no "most played" or "never played" tool, and there will not be one.
- **Play counts are shared across every device synced to the library**, not scoped to
  this Mac.
- **`music_search`'s album and artist modes are a group-by, not a lookup of real Music
  objects.** The count beside each result is how many matching track rows were scanned,
  not a total for the whole library.

## Development

```bash
swift build
swift test
```

The tests run entirely against an in-memory fake (`FakeMusicStore`) with Music closed. They need
no permissions and never touch the real library, playlists or playback — see
`CLAUDE.md`, whose first section is the rule that makes that non-negotiable: this
server's tests may never call `music_control`, launch Music, or read the library store
directly.

Manual verification against a real library, including the checks that make audible
noise, is the owner's job by hand.

## Licence

MIT.
