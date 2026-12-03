#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const MusicBridgeErrorDomain;

/// The application every event goes to. Defined here and nowhere else.
extern NSString *const MusicBundleIdentifier;

/// The `userInfo` key of `MusicBridgeErrorPlaylistNotEditable` that holds the playlist's
/// name.
extern NSString *const MusicBridgePlaylistNameKey;

/// Typed because Swift imports an `NSError **` method as `throws`, which would otherwise
/// flatten "no track carries that persistent id" — an ordinary outcome, since a track can
/// be removed from the library between two calls — into the same channel as a real
/// failure.
typedef NS_ERROR_ENUM(MusicBridgeErrorDomain, MusicBridgeError){
    MusicBridgeErrorMusicNotRunning = 1,
    MusicBridgeErrorNotReachable,
    MusicBridgeErrorTrackNotFound,
    MusicBridgeErrorPlaylistNotFound,
    MusicBridgeErrorPlaylistNotEditable,
    MusicBridgeErrorPlaylistExists,
    MusicBridgeErrorCreateRefused,
    MusicBridgeErrorUnknownCommand,
    /// An Apple event failed: Music refused a command, or could not be driven at all
    /// (the permission was refused, Music quit or stopped answering). A property Music
    /// will not give for one track does not fail a call; that track's row shows it empty.
    MusicBridgeErrorEventFailed,
};

/// Everything this project sends to Music, in Objective-C.
///
/// Objective-C rather than Swift on purpose, and not for taste. Apple documents exactly
/// one way to create a scriptable object — ask the application for the class with
/// `classForScriptingClass:`, `alloc`/`initWithProperties:` it, then insert it in the
/// container's element array — and `createPlaylistNamed:` needs precisely that. The
/// pattern cannot be expressed from Swift: the class that comes back is an
/// `SBPseudoClass`, which does not inherit from `SBObject` and turns every class-level
/// message into an `__NSMessageBuilder`, so a Swift metatype cast against it aborts the
/// process. Underneath is a Swift limitation of long standing — the metadata symbols for
/// Scripting Bridge classes do not exist at link time because the classes are made at
/// runtime (swiftlang/swift#43407, open since 2016).
///
/// In Objective-C none of that arises. A cast to a protocol is a compile-time annotation,
/// the documented creation pattern compiles as written, and no `unsafeBitCast` is needed
/// anywhere. The alternative — driving Music through `NSAppleScript` — is the one thing
/// Apple's own guide tells you not to do: "You should not use NSAppleScript to execute a
/// script merely to result in sending an Apple event."
///
/// Everything crosses back to Swift as Foundation types, so no Scripting Bridge object
/// ever escapes this file. Policy — which filters to apply, how to page, where to stop,
/// how to format — stays in Swift, where the tests can reach it.
///
/// Caller strings are passed as typed parameters throughout. There is no script source to
/// splice them into, which is the injection guarantee this project has by construction.
@interface MusicBridge : NSObject

/// Whether Music is running. This server never launches it.
@property (class, readonly) BOOL isMusicRunning;

/// Transport state as `{state, volume, position, playlistName, track}`, where `track` is
/// a summary row or absent when nothing is loaded.
+ (nullable NSDictionary<NSString *, id> *)playerStateWithError:(NSError **)error;

/// Walks tracks and returns `{rows, scanned, stop, candidates}`, one row per track read,
/// with every summary property but the lyrics and the sort name.
///
/// `predicate` is pushed into Music as a `whose` clause rather than applied here:
/// filtering in Music is dramatically faster than shipping the whole library across the
/// Apple event boundary. It is built in Swift from typed values — there is no string
/// splicing on either side.
///
/// The tracks the predicate leaves are the candidates, in Music's own order. Music is
/// asked once how many there are, and each is then reached by its index: the first `skip`
/// are passed over without an Apple event, so a caller can page at the source. At most
/// `maxScan` are then read, and none once `deadline` has passed. `scanned` reports how many
/// were read and `stop` why the walk ended: `end` when every candidate was passed over or
/// read, `limit` when `maxScan` were read and at least one more follows, `deadline` when
/// the time ran out first. That is what lets the caller say what it did not look at.
/// `candidates` is how many there are in all: the position the walk reached when it
/// reached the end, and otherwise Music's own count.
///
/// A nil `playlistPersistentID` walks the whole library.
+ (nullable NSDictionary<NSString *, id> *)scanTracksInPlaylist:
                                               (nullable NSString *)playlistPersistentID
                                                       predicate:(nullable NSPredicate *)predicate
                                                            skip:(NSInteger)skip
                                                         maxScan:(NSInteger)maxScan
                                                        deadline:(nullable NSDate *)deadline
                                                           error:(NSError **)error;

/// One track with its lyrics and sort name, or nil with `MusicBridgeErrorTrackNotFound`
/// if the library no longer holds that persistent id.
+ (nullable NSDictionary<NSString *, id> *)trackWithPersistentID:(NSString *)persistentID
                                                           error:(NSError **)error;

/// Walks the playlists, or those whose name contains `text` ignoring case, matched by
/// Music as a `whose` clause, and returns `{rows, scanned, stop, candidates}` as the walk
/// of tracks does. A row is `{persistentID, name, trackCount, duration, specialKind, smart,
/// genius, userPlaylist}`.
+ (nullable NSDictionary<NSString *, id> *)scanPlaylistsNamedContaining:(nullable NSString *)text
                                                                   skip:(NSInteger)skip
                                                                maxScan:(NSInteger)maxScan
                                                               deadline:(nullable NSDate *)deadline
                                                                  error:(NSError **)error;

/// One playlist's row, found by Music, or nil with `MusicBridgeErrorPlaylistNotFound`.
+ (nullable NSDictionary<NSString *, id> *)playlistWithPersistentID:(NSString *)persistentID
                                                              error:(NSError **)error;

/// Creates an empty user playlist and returns its row.
///
/// Refuses with `MusicBridgeErrorPlaylistExists` when a playlist of that name, in any
/// case, is already there. Music is perfectly happy to hold two playlists with the same name, so nothing
/// would be overwritten — but a second "Road trip" is indistinguishable from the first in
/// every listing, and that is its own kind of damage.
+ (nullable NSDictionary<NSString *, id> *)createPlaylistNamed:(NSString *)name
                                                          error:(NSError **)error;

/// Appends tracks to a playlist and returns `{playlistName, added, missing:
/// [persistentID], failed: [persistentID], duplicates: [persistentID]}`: `missing` the ids
/// the library does not resolve, `failed` the ids Music did not confirm adding, which may
/// still have gone in when an event timed out.
///
/// Append only: `duplicate` copies a library track into the playlist and touches nothing
/// that is already in it. Refuses, with `MusicBridgeErrorPlaylistNotEditable` and the
/// playlist's name under `MusicBridgePlaylistNameKey`, every playlist Music maintains
/// itself: one with a special kind (the library, a folder, Genius, purchased), a smart or
/// Genius playlist, and one that is not a user playlist.
///
/// `skipDuplicates` leaves out ids the playlist already holds and reports them under
/// `duplicates` instead. Off by default, because Music itself allows the same track
/// twice and a caller may well mean it. Reading the playlist's ids to answer the
/// question costs one Apple event, so the default path is left paying nothing for it. A
/// read of them that fails fails the call, before anything is added.
+ (nullable NSDictionary<NSString *, id> *)addTracksWithPersistentIDs:
                                               (NSArray<NSString *> *)persistentIDs
                                            toPlaylistPersistentID:(NSString *)playlistPersistentID
                                                    skipDuplicates:(BOOL)skipDuplicates
                                                              error:(NSError **)error;

/// Runs one transport command and returns the resulting player state.
///
/// `command` is one of `play`, `pause`, `next`, `previous`, `volume`; `volume` is only
/// read for the last of those, and is set as given: the caller keeps it in range. The set is closed here as well as in the tool schema: the
/// bridge is the last place a command name can turn into an Apple event, so an unknown
/// one fails here rather than reaching Music. A command Music refuses fails with
/// `MusicBridgeErrorEventFailed`.
+ (nullable NSDictionary<NSString *, id> *)runCommand:(NSString *)command
                                                volume:(nullable NSNumber *)volume
                                                 error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
