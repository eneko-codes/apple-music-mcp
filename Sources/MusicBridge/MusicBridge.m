#import "MusicBridge.h"

#import <AppKit/AppKit.h>
#import <ScriptingBridge/ScriptingBridge.h>

// Hand-declared bindings for Music, covering only the members this server sends.
//
// `sdef /System/Applications/Music.app | sdp -fh` generates a header of well over a
// thousand lines; declaring the members actually used is smaller and auditable. Every
// selector here was checked against Music's scripting dictionary — confirm before adding
// one:
//
//     sdef /System/Applications/Music.app | grep 'name="played count"'
//
// Scripting Bridge camel-cases dictionary names: `played count` becomes `playedCount`,
// `persistent ID` becomes `persistentID`, and the `next track` command becomes
// `nextTrack`.
//
// Music's dictionary also has `delete`, `move`, `convert`, `export`, `refresh` and `quit`.
// What keeps them from Music is that no code in this file sends them; a protocol only
// declares, and Scripting Bridge would answer an undeclared selector all the same. They are
// left out so that a call to one would stand out in review. No member is declared "in case
// it is useful later": every one is a member this server sends.

@protocol MusicItem <NSObject>
@property (copy, readonly) NSString *persistentID;
@property (copy) NSString *name;
@end

@protocol MusicTrack <MusicItem>
@property (copy) NSString *album;
@property (copy) NSString *albumArtist;
@property (copy) NSString *artist;
@property NSInteger bpm;
/// `cloud status` is an `eClS` enumeration; Scripting Bridge hands back the four-char
/// code, which `cloudStatusName` turns into text.
@property (readonly) FourCharCode cloudStatus;
@property (copy) NSString *comment;
@property BOOL compilation;
@property (copy) NSString *composer;
@property (copy, readonly) NSDate *dateAdded;
@property NSInteger discNumber;
@property BOOL disliked;
@property (readonly) double duration;
@property BOOL favorited;
@property (copy) NSString *genre;
@property (copy, readonly) NSString *kind;
@property (copy) NSString *lyrics;
@property NSInteger playedCount;
@property (copy) NSDate *playedDate;
@property NSInteger rating;
@property (readonly) long long size;
@property NSInteger skippedCount;
@property (copy) NSDate *skippedDate;
@property (copy) NSString *sortName;
@property NSInteger trackNumber;
@property NSInteger year;
/// `duplicate` — the only way to put an existing library track into a playlist. It
/// copies; nothing already in the target is touched.
- (SBObject *)duplicateTo:(SBObject *)to;
@end

@protocol MusicPlaylist <MusicItem>
@property (readonly) NSInteger duration;
/// `special kind` is an `eSpK` enumeration. It is how a playlist Music maintains itself —
/// the library, a folder, Genius — is told apart from one a person made.
@property (readonly) FourCharCode specialKind;
@property (readonly) SBElementArray<id<MusicTrack>> *tracks;
@end

/// `smart` and `genius` live on `user playlist`, not on `playlist`, so they are asked for
/// separately and only of a playlist whose `special kind` is `none`. See
/// `rowForPlaylist:observedBy:` for what an error in answer to them means.
@protocol MusicUserPlaylist <MusicPlaylist>
@property (readonly) BOOL smart;
@property (readonly) BOOL genius;
@end

@protocol MusicApplication <NSObject>
@property (readonly) SBElementArray<id<MusicTrack>> *tracks;
@property (readonly) SBElementArray<id<MusicPlaylist>> *playlists;
@property (readonly) FourCharCode playerState;
@property double playerPosition;
@property NSInteger soundVolume;
@property (readonly) id<MusicTrack> currentTrack;
@property (readonly) id<MusicPlaylist> currentPlaylist;
- (void)playOnce:(BOOL)once;
- (void)pause;
- (void)nextTrack;
- (void)previousTrack;
@end

NSString *const MusicBridgeErrorDomain = @"codes.eneko.apple-music-mcp";
NSString *const MusicBridgePlaylistNameKey = @"playlistName";
NSString *const MusicBundleIdentifier = @"com.apple.Music";

/// Four-char codes from Music's own enumerations, verified against the dictionary.
static const FourCharCode MusicSpecialKindNone = 'kNon';
static const FourCharCode MusicSpecialKindLibrary = 'kSpL';

/// Keeps the failures of Apple events, one observer per call.
///
/// Scripting Bridge raises an exception for a failed event unless a delegate takes it, and
/// what the delegate returns becomes the event's result: nil here, so a failed event
/// evaluates to nil or zero and every caller has to check its result rather than trust it.
/// That is why `createPlaylistNamed:` looks the playlist up again afterwards.
///
/// The failure itself is kept rather than dropped. `lastError` is the most recent one, for
/// a caller that asks about one event. `lostError` is the first that means Music itself
/// could not be driven: the permission was refused, Music quit, or it stopped answering.
/// Every call checks it before it returns, so such a failure is reported as one and never
/// read as a library of empty rows.
@interface MusicBridgeEventObserver : NSObject <SBApplicationDelegate>
@property (nonatomic, strong, nullable) NSError *lastError;
@property (nonatomic, strong, nullable) NSError *lostError;
@end

@implementation MusicBridgeEventObserver
- (id)eventDidFail:(const AppleEvent *)event withError:(NSError *)error {
    self.lastError = error;
    NSNumber *number = error.userInfo[@"ErrorNumber"];
    NSInteger code = number ? number.integerValue : error.code;
    BOOL lost = code == errAEEventNotPermitted || code == errAEEventWouldRequireUserConsent
                || code == procNotFound || code == connectionInvalid || code == errAETimeout;
    if (lost && !self.lostError) self.lostError = error;
    return nil;
}
@end

@implementation MusicBridge

#pragma mark - Plumbing

+ (BOOL)isMusicRunning {
    return [NSRunningApplication
               runningApplicationsWithBundleIdentifier:MusicBundleIdentifier].count > 0;
}

+ (NSError *)errorWithCode:(MusicBridgeError)code message:(NSString *)message {
    return [NSError errorWithDomain:MusicBridgeErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

/// The application object, reporting to `observer`, or nil with `error` set. Casting to
/// the protocol is a compile-time annotation in Objective-C: no runtime check, no metadata
/// symbol, and so none of the trouble the same line causes in Swift.
+ (nullable SBApplication<MusicApplication> *)applicationObservedBy:
                                                  (MusicBridgeEventObserver *)observer
                                                              error:(NSError **)error {
    if (!self.isMusicRunning) {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorMusicNotRunning
                                 message:@"Music is not running."];
        }
        return nil;
    }
    SBApplication *application =
        [SBApplication applicationWithBundleIdentifier:MusicBundleIdentifier];
    if (!application) {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorNotReachable
                                 message:@"Music could not be reached."];
        }
        return nil;
    }
    // No launch flag is set to keep Music from starting, because none exists: the guard
    // is the isMusicRunning check above. Launching an app on the owner's behalf is a side
    // effect they did not ask for, and Scripting Bridge offers no way to forbid it.
    application.delegate = observer;
    return (SBApplication<MusicApplication> *)application;
}

/// A failed Apple event as this bridge reports it, with Music's own error number and text.
+ (NSError *)eventFailure:(NSError *)failure {
    NSNumber *number = failure.userInfo[@"ErrorNumber"];
    NSString *detail = failure.userInfo[@"ErrorString"] ?: failure.localizedDescription;
    return [self errorWithCode:MusicBridgeErrorEventFailed
                       message:[NSString stringWithFormat:@"Music did not confirm an Apple "
                                                           "event (error %ld): %@",
                                                          number ? number.longValue
                                                                 : (long)failure.code,
                                                          detail]];
}

/// YES, with `error` set, when an event of the call lost Music. Asked before a call
/// reports that something was not found, since a lookup that failed finds nothing too.
+ (BOOL)lostMusic:(MusicBridgeEventObserver *)observer error:(NSError **)error {
    if (!observer.lostError) return NO;
    if (error) *error = [self eventFailure:observer.lostError];
    return YES;
}

/// Returns `result`, or nil with `error` set when an event of the call lost Music.
+ (nullable id)result:(id)result observedBy:(MusicBridgeEventObserver *)observer
                error:(NSError **)error {
    return [self lostMusic:observer error:error] ? nil : result;
}

+ (NSString *)cloudStatusName:(FourCharCode)code {
    switch (code) {
        case 'kUnk': return @"unknown";
        case 'kPur': return @"purchased";
        case 'kMat': return @"matched";
        case 'kUpl': return @"uploaded";
        case 'kRej': return @"ineligible";
        case 'kRem': return @"removed";
        case 'kErr': return @"error";
        case 'kDup': return @"duplicate";
        case 'kSub': return @"subscription";
        case 'kPrR': return @"prerelease";
        case 'kRev': return @"no longer available";
        case 'kUpP': return @"not uploaded";
        default: return @"";
    }
}

+ (NSString *)playerStateName:(FourCharCode)code {
    switch (code) {
        case 'kPSS': return @"stopped";
        case 'kPSP': return @"playing";
        case 'kPSp': return @"paused";
        case 'kPSF': return @"fast forwarding";
        case 'kPSR': return @"rewinding";
        default: return @"unknown";
    }
}

+ (NSString *)specialKindName:(FourCharCode)code {
    switch (code) {
        case 'kNon': return @"";
        case 'kSpF': return @"folder";
        case 'kSpG': return @"Genius";
        case 'kSpL': return @"Library";
        case 'kSpZ': return @"Music";
        case 'kSpM': return @"Purchased Music";
        default: return @"";
    }
}

/// A date Music has never set comes back as nil or as a placeholder far in the past;
/// both mean "never", and NSNull is how that reaches Swift as an absent value rather
/// than as a date in 1904.
+ (id)dateValue:(nullable NSDate *)date {
    if (!date) return NSNull.null;
    if ([date compare:[NSDate dateWithTimeIntervalSince1970:0]] == NSOrderedAscending) {
        return NSNull.null;
    }
    return date;
}

#pragma mark - Rows

+ (NSDictionary<NSString *, id> *)rowForTrack:(id<MusicTrack>)track {
    return @{
        @"persistentID": track.persistentID ?: @"",
        @"name": track.name ?: @"",
        @"artist": track.artist ?: @"",
        @"albumArtist": track.albumArtist ?: @"",
        @"album": track.album ?: @"",
        @"genre": track.genre ?: @"",
        @"composer": track.composer ?: @"",
        @"comment": track.comment ?: @"",
        @"kind": track.kind ?: @"",
        @"cloudStatus": [self cloudStatusName:track.cloudStatus],
        @"year": @(track.year),
        @"bpm": @(track.bpm),
        @"duration": @(track.duration),
        @"trackNumber": @(track.trackNumber),
        @"discNumber": @(track.discNumber),
        @"playedCount": @(track.playedCount),
        @"skippedCount": @(track.skippedCount),
        @"rating": @(track.rating),
        @"size": @(track.size),
        @"favorited": @(track.favorited),
        @"disliked": @(track.disliked),
        @"compilation": @(track.compilation),
        @"playedDate": [self dateValue:track.playedDate],
        @"skippedDate": [self dateValue:track.skippedDate],
        @"dateAdded": [self dateValue:track.dateAdded],
    };
}

/// `userPlaylist` is YES only for a playlist that answered as a `user playlist`.
+ (NSDictionary<NSString *, id> *)rowForPlaylist:(id<MusicPlaylist>)playlist
                                      observedBy:(MusicBridgeEventObserver *)observer {
    FourCharCode kind = playlist.specialKind;
    BOOL smart = NO;
    BOOL genius = NO;
    BOOL userPlaylist = NO;
    if (kind == MusicSpecialKindNone) {
        // `smart` and `genius` are members of `user playlist` alone. A playlist with no
        // special kind that is not a user playlist, such as one added from Apple Music,
        // answers them with an error, and is then marked as not a user playlist: one this
        // server cannot classify is one it does not append to.
        observer.lastError = nil;
        id<MusicUserPlaylist> asUserPlaylist = (id<MusicUserPlaylist>)playlist;
        smart = asUserPlaylist.smart;
        genius = asUserPlaylist.genius;
        userPlaylist = observer.lastError == nil;
    }
    return @{
        @"persistentID": playlist.persistentID ?: @"",
        @"name": playlist.name ?: @"",
        @"trackCount": @(playlist.tracks.count),
        @"duration": @(playlist.duration),
        @"specialKind": [self specialKindName:kind],
        @"smart": @(smart),
        @"genius": @(genius),
        @"userPlaylist": @(userPlaylist),
    };
}

#pragma mark - Lookup

+ (nullable id<MusicPlaylist>)playlistWithPersistentID:(NSString *)persistentID
                                        inApplication:
                                            (SBApplication<MusicApplication> *)application {
    NSArray *matching = [application.playlists
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"persistentID == %@",
                                                                     persistentID]];
    return matching.firstObject;
}

/// The playlist a library-wide scan walks.
///
/// `tracks of application` is ambiguous — it has meant the current playlist in some
/// versions — so the library playlist is located explicitly by its `special kind` and the
/// application's own track list is only a fallback.
+ (SBElementArray<id<MusicTrack>> *)libraryTracksOf:
    (SBApplication<MusicApplication> *)application {
    for (id<MusicPlaylist> playlist in application.playlists) {
        if (playlist.specialKind == MusicSpecialKindLibrary) return playlist.tracks;
    }
    return application.tracks;
}

/// Walks `candidates` by index and returns `{rows, scanned, stop, candidates}`.
///
/// Music is asked once how many candidates there are. Each is then reached by its index,
/// which makes a reference and sends nothing, so the first `skip` cost no Apple event and
/// only the rows read cross the boundary. At most `maxScan` are read, and none once
/// `deadline` has passed; `stop` says which ended the walk. A list can shrink between the
/// count and the read: an index past its new end answers with an error and an empty id,
/// and the walk ends there, with the position it reached as the count.
+ (NSDictionary<NSString *, id> *)walk:(SBElementArray *)candidates
                                  skip:(NSInteger)skip
                               maxScan:(NSInteger)maxScan
                              deadline:(nullable NSDate *)deadline
                            observedBy:(MusicBridgeEventObserver *)observer
                                   row:(NSDictionary<NSString *, id> * (^)(id element))row {
    NSInteger count = (NSInteger)candidates.count;
    NSInteger index = MIN(MAX(skip, 0), count);
    NSInteger scanned = 0;
    NSString *stop = @"end";
    NSMutableArray<NSDictionary<NSString *, id> *> *rows = [NSMutableArray array];
    while (index < count && !observer.lostError) {
        // Checked with a candidate in hand, so "limit" always means one more exists.
        if (scanned >= maxScan) {
            stop = @"limit";
            break;
        }
        if (deadline && deadline.timeIntervalSinceNow <= 0) {
            stop = @"deadline";
            break;
        }
        observer.lastError = nil;
        // One round trip per property. SBElementArray's -arrayByApplyingSelector: fetches
        // one property for every element in a single event, but for the whole list, not
        // for the page.
        NSDictionary<NSString *, id> *read = row([candidates objectAtIndex:(NSUInteger)index]);
        if (observer.lastError && [read[@"persistentID"] length] == 0) {
            count = index;
            break;
        }
        [rows addObject:read];
        index += 1;
        scanned += 1;
    }
    return @{
        @"rows": rows,
        @"scanned": @(scanned),
        @"stop": stop,
        @"candidates": @([stop isEqualToString:@"end"] ? index : count)
    };
}

#pragma mark - Reads

+ (nullable NSDictionary<NSString *, id> *)playerStateWithError:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;
    return [self result:[self playerStateOf:application] observedBy:observer error:error];
}

/// With nothing loaded, Music answers the current track and playlist with an error; the
/// observer keeps it as an ordinary failure, not as Music being lost.
+ (NSDictionary<NSString *, id> *)playerStateOf:(SBApplication<MusicApplication> *)application {
    NSMutableDictionary<NSString *, id> *result = [NSMutableDictionary dictionary];
    result[@"state"] = [self playerStateName:application.playerState];
    result[@"volume"] = @(application.soundVolume);
    result[@"position"] = @(application.playerPosition);

    id<MusicPlaylist> playlist = application.currentPlaylist;
    result[@"playlistName"] = playlist.name ?: @"";

    id<MusicTrack> track = application.currentTrack;
    // Nothing loaded is an ordinary state, not a failure: the key is simply absent.
    if (track && track.persistentID.length > 0) {
        result[@"track"] = [self rowForTrack:track];
    }
    return result;
}

+ (nullable NSDictionary<NSString *, id> *)scanTracksInPlaylist:
                                              (nullable NSString *)playlistPersistentID
                                                      predicate:(nullable NSPredicate *)predicate
                                                           skip:(NSInteger)skip
                                                        maxScan:(NSInteger)maxScan
                                                       deadline:(nullable NSDate *)deadline
                                                          error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    SBElementArray<id<MusicTrack>> *source;
    if (playlistPersistentID.length > 0) {
        id<MusicPlaylist> playlist = [self playlistWithPersistentID:playlistPersistentID
                                                     inApplication:application];
        if (!playlist) {
            if ([self lostMusic:observer error:error]) return nil;
            if (error) {
                *error = [self errorWithCode:MusicBridgeErrorPlaylistNotFound
                                     message:@"No playlist carries that id."];
            }
            return nil;
        }
        source = playlist.tracks;
    } else {
        source = [self libraryTracksOf:application];
    }

    // The filter is pushed into Music as a `whose` clause, which Music evaluates itself.
    SBElementArray<id<MusicTrack>> *candidates =
        predicate ? (SBElementArray *)[source filteredArrayUsingPredicate:predicate] : source;
    NSDictionary *page = [self walk:candidates
                               skip:skip
                            maxScan:maxScan
                           deadline:deadline
                         observedBy:observer
                                row:^NSDictionary *(id element) {
                                    return [self rowForTrack:element];
                                }];
    return [self result:page observedBy:observer error:error];
}

+ (nullable NSDictionary<NSString *, id> *)trackWithPersistentID:(NSString *)persistentID
                                                           error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    // Matched inside Music rather than by walking the library here.
    NSArray *matching = [[self libraryTracksOf:application]
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"persistentID == %@",
                                                                     persistentID]];
    id<MusicTrack> track = matching.firstObject;
    if (!track) {
        if ([self lostMusic:observer error:error]) return nil;
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorTrackNotFound
                                 message:@"The library no longer holds a track with that id."];
        }
        return nil;
    }

    NSMutableDictionary<NSString *, id> *row = [[self rowForTrack:track] mutableCopy];
    row[@"lyrics"] = track.lyrics ?: @"";
    row[@"sortName"] = track.sortName ?: @"";
    return [self result:row observedBy:observer error:error];
}

+ (nullable NSDictionary<NSString *, id> *)scanPlaylistsNamedContaining:(nullable NSString *)text
                                                                   skip:(NSInteger)skip
                                                                maxScan:(NSInteger)maxScan
                                                               deadline:(nullable NSDate *)deadline
                                                                  error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    SBElementArray<id<MusicPlaylist>> *candidates =
        text.length > 0
            ? (SBElementArray *)[application.playlists
                  filteredArrayUsingPredicate:[NSPredicate
                                                  predicateWithFormat:@"name CONTAINS[c] %@", text]]
            : application.playlists;
    NSDictionary *page = [self walk:candidates
                               skip:skip
                            maxScan:maxScan
                           deadline:deadline
                         observedBy:observer
                                row:^NSDictionary *(id element) {
                                    return [self rowForPlaylist:element observedBy:observer];
                                }];
    return [self result:page observedBy:observer error:error];
}

+ (nullable NSDictionary<NSString *, id> *)playlistWithPersistentID:(NSString *)persistentID
                                                              error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    id<MusicPlaylist> playlist = [self playlistWithPersistentID:persistentID
                                                 inApplication:application];
    if (!playlist) {
        if ([self lostMusic:observer error:error]) return nil;
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorPlaylistNotFound
                                 message:@"No playlist carries that id."];
        }
        return nil;
    }
    return [self result:[self rowForPlaylist:playlist observedBy:observer]
             observedBy:observer
                  error:error];
}

#pragma mark - Writes

+ (nullable NSDictionary<NSString *, id> *)createPlaylistNamed:(NSString *)name
                                                          error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    // Asked of Music for this one name, ignoring case, rather than by reading every
    // playlist here.
    NSArray *existing = [application.playlists
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name ==[c] %@", name]];
    if ([self lostMusic:observer error:error]) return nil;
    if (existing.count > 0) {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorPlaylistExists
                                 message:[NSString stringWithFormat:
                                                       @"A playlist named '%@' already exists.",
                                                       name]];
        }
        return nil;
    }

    // Apple's documented creation pattern, and the reason this file is Objective-C.
    Class playlistClass = [application classForScriptingClass:@"user playlist"]
                              ?: [application classForScriptingClass:@"playlist"];
    if (!playlistClass) {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorCreateRefused
                                 message:@"Music did not offer its playlist class."];
        }
        return nil;
    }

    id playlist = [[playlistClass alloc] initWithProperties:@{@"name": name}];
    if (!playlist) {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorCreateRefused
                                 message:@"Music would not create the playlist."];
        }
        return nil;
    }
    // Scripting Bridge: an object "is not viable in the application until it has been
    // added to its container. Consequently, you cannot set or access its properties until
    // it's been added."
    observer.lastError = nil;
    [application.playlists addObject:playlist];
    if (observer.lastError) {
        if (error) *error = [self eventFailure:observer.lastError];
        return nil;
    }

    // Looked up again rather than read back off the object just inserted. A failed event
    // evaluates to nil under the observer above, so a persistent id read straight from
    // the new object would be an empty string on exactly the path that needs reporting.
    NSArray *created = [application.playlists
        filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name == %@", name]];
    id<MusicPlaylist> inserted = created.lastObject;
    if (!inserted) {
        if ([self lostMusic:observer error:error]) return nil;
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorCreateRefused
                                 message:@"Music accepted the playlist but it did not appear."];
        }
        return nil;
    }
    return [self result:[self rowForPlaylist:inserted observedBy:observer]
             observedBy:observer
                  error:error];
}

+ (nullable NSDictionary<NSString *, id> *)addTracksWithPersistentIDs:
                                              (NSArray<NSString *> *)persistentIDs
                                           toPlaylistPersistentID:(NSString *)playlistPersistentID
                                                   skipDuplicates:(BOOL)skipDuplicates
                                                             error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    id<MusicPlaylist> playlist = [self playlistWithPersistentID:playlistPersistentID
                                                 inApplication:application];
    if (!playlist) {
        if ([self lostMusic:observer error:error]) return nil;
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorPlaylistNotFound
                                 message:@"No playlist carries that id."];
        }
        return nil;
    }

    // The last line of defence, duplicated from the Swift side on purpose: a playlist
    // Music maintains itself cannot take an appended track, and asking it to is how a
    // smart playlist's rules get quietly overwritten.
    NSDictionary *playlistRow = [self rowForPlaylist:playlist observedBy:observer];
    if ([self lostMusic:observer error:error]) return nil;
    BOOL editable = [playlistRow[@"specialKind"] length] == 0
                    && [playlistRow[@"userPlaylist"] boolValue]
                    && ![playlistRow[@"smart"] boolValue] && ![playlistRow[@"genius"] boolValue];
    if (!editable) {
        if (error) {
            *error = [NSError
                errorWithDomain:MusicBridgeErrorDomain
                           code:MusicBridgeErrorPlaylistNotEditable
                       userInfo:@{
                           NSLocalizedDescriptionKey: @"Music maintains it itself.",
                           MusicBridgePlaylistNameKey: playlistRow[@"name"] ?: @""
                       }];
        }
        return nil;
    }

    // Read only when asked. -arrayByApplyingSelector: fetches the one property for every
    // track in a single Apple event, so the cost is one round trip rather than one per
    // track — but it is still a cost the default path should not pay.
    //
    // A read that failed is not an empty playlist: reading it as one would add again
    // exactly what the caller asked to keep out.
    NSMutableSet<NSString *> *alreadyPresent = nil;
    if (skipDuplicates) {
        observer.lastError = nil;
        NSArray<NSString *> *existing =
            [playlist.tracks arrayByApplyingSelector:@selector(persistentID)];
        if (observer.lastError) {
            if (error) *error = [self eventFailure:observer.lastError];
            return nil;
        }
        alreadyPresent = [NSMutableSet setWithArray:existing ?: @[]];
    }

    SBElementArray<id<MusicTrack>> *library = [self libraryTracksOf:application];
    NSInteger added = 0;
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    NSMutableArray<NSString *> *failed = [NSMutableArray array];
    NSMutableArray<NSString *> *duplicates = [NSMutableArray array];
    for (NSString *identifier in persistentIDs) {
        // Once Music is lost nothing more can go in. What did go in stays reported, so the
        // rest are named as not added rather than the whole call read as failed.
        if (observer.lostError) {
            [failed addObject:identifier];
            continue;
        }
        // Checked before the library lookup: a duplicate is skipped whether or not the
        // predicate would have resolved it, and this way it costs nothing to find out.
        if (alreadyPresent && [alreadyPresent containsObject:identifier]) {
            [duplicates addObject:identifier];
            continue;
        }
        NSArray *matching = [library
            filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"persistentID == %@",
                                                                         identifier]];
        id<MusicTrack> track = matching.firstObject;
        if (!track) {
            [(observer.lostError ? failed : missing) addObject:identifier];
            continue;
        }
        // `duplicate` appends a copy; it cannot remove or reorder what is already there.
        if ([track duplicateTo:(SBObject *)playlist]) {
            added += 1;
            // Also guards the batch against itself. The same id twice in one call is a
            // duplicate the second time round, which is the shape a retried call takes.
            [alreadyPresent addObject:identifier];
        } else {
            [failed addObject:identifier];
        }
    }
    return @{
        @"added": @(added),
        @"missing": missing,
        @"failed": failed,
        @"duplicates": duplicates,
        @"playlistName": playlistRow[@"name"]
    };
}

+ (nullable NSDictionary<NSString *, id> *)runCommand:(NSString *)command
                                                volume:(nullable NSNumber *)volume
                                                 error:(NSError **)error {
    MusicBridgeEventObserver *observer = [MusicBridgeEventObserver new];
    SBApplication<MusicApplication> *application = [self applicationObservedBy:observer
                                                                         error:error];
    if (!application) return nil;

    observer.lastError = nil;
    if ([command isEqualToString:@"play"]) {
        // `once` is "If true, play this track once and then stop" in the dictionary. NO
        // lets playback go on past the current track, as pressing Play does.
        [application playOnce:NO];
    } else if ([command isEqualToString:@"pause"]) {
        [application pause];
    } else if ([command isEqualToString:@"next"]) {
        [application nextTrack];
    } else if ([command isEqualToString:@"previous"]) {
        [application previousTrack];
    } else if ([command isEqualToString:@"volume"]) {
        // The tool layer has already moved the level into range and said so.
        application.soundVolume = volume.integerValue;
    } else {
        if (error) {
            *error = [self errorWithCode:MusicBridgeErrorUnknownCommand
                                 message:[NSString stringWithFormat:@"'%@' is not a playback "
                                                                     "command.",
                                                                    command]];
        }
        return nil;
    }
    // A command Music refused is reported as refused, never as the state it left behind.
    if (observer.lastError) {
        if (error) *error = [self eventFailure:observer.lastError];
        return nil;
    }
    return [self result:[self playerStateOf:application] observedBy:observer error:error];
}

@end
