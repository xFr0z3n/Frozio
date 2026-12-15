// See FZRLyricsFetch.h.
#import <MediaPlayer/MediaPlayer.h>
#import "Redesign/Player/FZRLyricsFetch.h"
#import "Redesign/Data/FZServer.h"
#import "Redesign/Player/FZRQueue.h"
#import "Settings/Kit/FZKitCore.h"
#import "Prefs/FZSettings.h"
#import "Lyrics/Taurus/TLShim.h"
#import "Lyrics/Taurus/LyricsSources.h"
#import "Core/FZLog.h"

NSString *const FZKeyLyricsLRCLIB = @"fz.lyrics.lrclib";
NSString *const FZRLyricsAutomatic = @"automatic";
NSString *const FZRLyricsImported = @"imported";
NSNotificationName const FZRLyricsSourceDidChangeNotification = @"FZRLyricsSourceDidChangeNotification";
static NSString *const kSongSourcesKey = @"fz.lyrics.songSources";   // {songID: source key}, kept for good

static NSMutableDictionary<NSString *, FZSyncedLyrics *> *sFetched;   // "songID|source", main thread
static NSMutableSet<NSString *> *sMissing;                             // "songID|source" asked, none

NSArray<NSArray<NSString *> *> *FZRLyricsSources(void) {
    return @[@[FZRLyricsAutomatic, @"Automatic"], @[@"navimus", @"NaviMus"], @[@"server", @"Your server"],
             @[@"binilyrics", @"BiniLyrics"], @[@"musixmatch", @"Musixmatch"], @[@"unison", @"Unison"], @[@"netease", @"NetEase"],
             @[@"lrclib", @"LRCLIB"], @[@"qqmusic", @"QQ Music"], @[@"kugou", @"KuGou"], @[FZRLyricsImported, @"Imported LRC"]];
}

static NSDictionary<NSString *, SGLyricsAsk> *taurusAsks(void) {
    return @{@"binilyrics": SGBiniLyricsAsk, @"musixmatch": SGMusixmatchAsk, @"unison": SGUnisonAsk, @"netease": SGNetEaseAsk,
             @"lrclib": SGLrcLibAsk, @"qqmusic": SGQQMusicAsk, @"kugou": SGKuGouAsk};
}
static NSArray<NSString *> *taurusOrder(void) {
    return @[@"binilyrics", @"musixmatch", @"unison", @"netease", @"lrclib", @"qqmusic", @"kugou"];
}

NSString *FZRLyricsSourceForSong(NSString *songID) {
    NSDictionary *chosen = [[FZSettings defaults] dictionaryForKey:kSongSourcesKey];
    NSString *key = songID ? chosen[songID] : nil;
    return [key isKindOfClass:NSString.class] ? key : FZRLyricsAutomatic;
}

static NSString *cacheKey(NSString *songID) { return [NSString stringWithFormat:@"%@|%@", songID, FZRLyricsSourceForSong(songID)]; }

void FZRSetLyricsSourceForSong(NSString *songID, NSString *key) {
    if (!songID.length) return;
    NSMutableDictionary *chosen = [[[FZSettings defaults] dictionaryForKey:kSongSourcesKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!key.length || [key isEqualToString:FZRLyricsAutomatic]) [chosen removeObjectForKey:songID];
    else chosen[songID] = key;
    [[FZSettings defaults] setObject:chosen forKey:kSongSourcesKey];
    NSString *ck = cacheKey(songID);
    [sFetched removeObjectForKey:ck];
    [sMissing removeObject:ck];
    FZLog("lyrics: %@ chosen for %@", key ?: FZRLyricsAutomatic, songID);
    [NSNotificationCenter.defaultCenter postNotificationName:FZRLyricsSourceDidChangeNotification object:songID];
}

// Lyrics in NaviMus's CachedLyrics shape, parsed by the same reader as NaviMus's saved files.
static FZSyncedLyrics *lyricsFromLines(NSArray<NSDictionary *> *lines, NSString *songID, NSInteger offset, NSString *source) {
    if (!lines.count) return nil;
    NSDictionary *file = @{@"songID": songID, @"synced": @YES, @"offset": @(offset), @"source": source, @"syncedLines": lines};
    return FZSyncedLyricsFromJSON([NSJSONSerialization dataWithJSONObject:file options:0 error:nil], NULL);
}

FZSyncedLyrics *FZRLyricsFromLRC(NSString *lrc, NSString *songID, NSString *source) {
    NSRegularExpression *stamp = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]" options:0 error:nil];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *row in [lrc componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSArray<NSTextCheckingResult *> *stamps = [stamp matchesInString:row options:0 range:NSMakeRange(0, row.length)];
        if (!stamps.count) continue;
        NSString *text = [row substringFromIndex:NSMaxRange(stamps.lastObject.range)];
        for (NSTextCheckingResult *match in stamps) {
            double minutes = [[row substringWithRange:[match rangeAtIndex:1]] doubleValue];
            double seconds = [[row substringWithRange:[match rangeAtIndex:2]] doubleValue];
            [lines addObject:@{@"start": @((NSInteger)llround((minutes * 60 + seconds) * 1000)), @"value": text}];
        }
    }
    [lines sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"start"] compare:b[@"start"]]; }];
    return lyricsFromLines(lines, songID, 0, source);
}

// A taurus source's answer as timed lines: its own starts and texts, or those of its karaoke lines.
static FZSyncedLyrics *lyricsFromResult(SGLyricsResult *result, NSString *songID, NSString *source) {
    if (!result) return nil;
    NSArray<NSNumber *> *starts = result.starts;
    NSArray<NSString *> *texts = result.texts;
    if ((!starts.count || !result.synced) && result.karaokeLines.count && SGKaraokeLinesTiming(result.karaokeLines) != SGKaraokeTimingNone) {
        SGLyricsPageLines(result.karaokeLines, &starts, &texts);
    } else if (!result.synced) {
        return nil;
    }
    NSMutableArray *lines = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN(starts.count, texts.count); i++) {
        if (i + 1 == starts.count && !texts[i].length) continue;   // taurus's empty last line
        [lines addObject:@{@"start": starts[i], @"value": texts[i]}];
    }
    FZSyncedLyrics *lyrics = lyricsFromLines(lines, songID, 0, source);
    if (result.karaokeLines.count && SGKaraokeLinesTiming(result.karaokeLines) != SGKaraokeTimingNone) lyrics.karaokeLines = result.karaokeLines;
    return lyrics;
}

#pragma mark imported .lrc files

static NSString *importedPath(NSString *songID) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *dir = [support.path stringByAppendingPathComponent:@"Frozio/Lyrics"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:"];
    NSString *name = [[songID componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    return [dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"lrc"]];
}

BOOL FZRImportLRC(NSString *songID, NSString *lrc) {
    if (!songID.length || !FZRLyricsFromLRC(lrc, songID, @"imported")) return NO;
    if (![lrc writeToFile:importedPath(songID) atomically:YES encoding:NSUTF8StringEncoding error:nil]) return NO;
    [sFetched removeObjectForKey:[songID stringByAppendingString:@"|imported"]];
    [sMissing removeObject:[songID stringByAppendingString:@"|imported"]];
    FZRSetLyricsSourceForSong(songID, FZRLyricsImported);
    return YES;
}

static FZSyncedLyrics *importedLyrics(NSString *songID) {
    NSString *lrc = [NSString stringWithContentsOfFile:importedPath(songID) encoding:NSUTF8StringEncoding error:nil];
    return lrc ? FZRLyricsFromLRC(lrc, songID, @"imported") : nil;
}

#pragma mark fetching

FZSyncedLyrics *FZRKnownLyrics(NSString *songID) {
    if (!songID.length) return nil;
    NSString *source = FZRLyricsSourceForSong(songID);
    if ([source isEqualToString:FZRLyricsImported]) return importedLyrics(songID);
    if ([source isEqualToString:FZRLyricsAutomatic] || [source isEqualToString:@"navimus"]) {
        FZSyncedLyrics *saved = FZNaviMusSyncedLyrics(songID);
        if (saved) return saved;
    }
    return sFetched[cacheKey(songID)];
}

static void askServer(NSString *songID, void (^done)(FZSyncedLyrics *)) {
    if (!FZServerReady()) { done(nil); return; }
    FZServerGet(@"getLyricsBySongId", @{@"id": songID}, ^(NSDictionary *response, NSError *error) {
        NSArray *structured = response[@"lyricsList"][@"structuredLyrics"];
        for (NSDictionary *entry in [structured isKindOfClass:NSArray.class] ? structured : @[]) {
            if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"synced"] boolValue]) continue;
            FZSyncedLyrics *lyrics = lyricsFromLines(entry[@"line"], songID, [entry[@"offset"] integerValue], @"navidrome");
            if (lyrics) { done(lyrics); return; }
        }
        done(nil);
    });
}

// Right lyrics or none (the user, build 97: "either no lyrics at all or right ones"). Every source's answer must name
// the playing song: its title (accents, brackets and "feat." aside), its artist, a length within 4 s, and no timed line
// after the song ends. Sources that say nothing of what they matched are turned down. nil when it is the song.
static NSString *wrongSong(SGLyricsResult *result, NSString *title, NSString *artist, NSInteger seconds) {
    if (!result.title.length) return @"it doesn't say which song it is";
    if (!SGLyricsSameTitle(result.title, title)) return [NSString stringWithFormat:@"it is \"%@\", not \"%@\"", result.title, title];
    if (result.artist.length && artist.length && !SGLyricsSameArtist(result.artist, artist) && !SGLyricsSameArtist(artist, result.artist))
        return [NSString stringWithFormat:@"it is by %@, not %@", result.artist, artist];
    if (seconds > 0 && result.seconds > 0 && labs(result.seconds - seconds) > 4)
        return [NSString stringWithFormat:@"its recording is %lds, the song %lds", (long)result.seconds, (long)seconds];
    if (seconds > 0) {
        NSInteger last = 0;
        for (NSUInteger i = 0; i < MIN(result.starts.count, result.texts.count); i++)
            if (result.texts[i].length && ![result.texts[i] isEqualToString:@"♪"]) last = MAX(last, result.starts[i].integerValue);
        for (SGKaraokeLine *line in result.karaokeLines) last = MAX(last, line.start);
        if (last > (seconds + 2) * 1000) return [NSString stringWithFormat:@"a line at %lds, after the song's end at %lds", (long)(last / 1000), (long)seconds];
    }
    return nil;
}

static void askTaurus(NSString *key, NSString *songID, NSDictionary *info, NSDictionary *songInfo, void (^done)(FZSyncedLyrics *)) {
    SGLyricsAsk ask = taurusAsks()[key];
    NSString *title = info[MPMediaItemPropertyTitle], *artist = info[MPMediaItemPropertyArtist];
    if (!ask || !title.length) { done(nil); return; }
    SGLyricsQuery *query = [SGLyricsQuery new];
    query.trackID = songID;
    query.title = title;
    query.artist = artist;
    query.album = info[MPMediaItemPropertyAlbumTitle];
    query.seconds = (NSInteger)llround([info[MPMediaItemPropertyPlaybackDuration] doubleValue]);
    TLNoteSong(songID, query.title, query.artist, query.album, query.seconds);
    NSString *songTitle = songInfo[MPMediaItemPropertyTitle] ?: title, *songArtist = songInfo[MPMediaItemPropertyArtist] ?: artist;
    NSInteger songSeconds = (NSInteger)llround([songInfo[MPMediaItemPropertyPlaybackDuration] doubleValue]);
    @try {
        ask(query, ^(SGLyricsResult *result) {
            NSString *wrong = result ? wrongSong(result, songTitle, songArtist, songSeconds) : nil;
            if (wrong) FZLog("lyrics: %@ answer turned down: %@", key, wrong);
            FZSyncedLyrics *lyrics = wrong ? nil : lyricsFromResult(result, songID, key);
            dispatch_async(dispatch_get_main_queue(), ^{ done(lyrics); });
        });
    } @catch (NSException *e) {
        FZLogError("lyrics: %@ threw %@", key, e.name);
        done(nil);
    }
}

// The server's tags often name a song in ways the sources don't: "Sleep monëy (feat. Lil Uzi Vert)" by "Yeat, Lil Uzi
// Vert" on "AftërLyfe (Unreleased)" found nothing anywhere (LRCLIB's search with that album: 0 results; without it: 5,
// synced). So when the song as tagged finds nothing, it is asked again as the sources list it: the title without
// "(feat. …)", "[…]" or " - Remix"-style tails, the lead artist, no album; and last without the length too (an
// unreleased cut is seldom the released one's length).
static NSString *plainTitle(NSString *title) {
    if (!title.length) return title;
    NSString *s = [title stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[][^\\)\\]]*[\\)\\]]" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, title.length)];
    s = [s stringByReplacingOccurrencesOfString:@"\\s+(feat\\.?|ft\\.?|featuring|with)\\s.*$" withString:@"" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    s = [s stringByReplacingOccurrencesOfString:@"\\s+-\\s+.*$" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return s.length ? s : title;
}

static NSString *leadArtist(NSString *artist) {
    if (!artist.length) return artist;
    NSRange cut = [artist rangeOfString:@"\\s*(,|&|;| x | feat\\.? | ft\\.? | with )\\s*" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
    NSString *lead = cut.location != NSNotFound && cut.location > 0 ? [artist substringToIndex:cut.location] : artist;
    return lead.length ? lead : artist;
}

static NSDictionary *relaxedInfo(NSDictionary *info, NSUInteger level) {
    if (level == 0) return info;
    NSMutableDictionary *relaxed = [info mutableCopy];
    NSString *title = info[MPMediaItemPropertyTitle], *artist = info[MPMediaItemPropertyArtist];
    if ([title isKindOfClass:NSString.class]) relaxed[MPMediaItemPropertyTitle] = plainTitle(title);
    if ([artist isKindOfClass:NSString.class]) relaxed[MPMediaItemPropertyArtist] = leadArtist(artist);
    [relaxed removeObjectForKey:MPMediaItemPropertyAlbumTitle];
    return relaxed;
}

// Automatic: the server, then taurus's sources one after another until one has timed lines.
static void askInTurn(NSArray<NSString *> *keys, NSUInteger index, NSString *songID, NSDictionary *info, NSDictionary *songInfo,
                      void (^done)(FZSyncedLyrics *, NSString *)) {
    if (index >= keys.count) { done(nil, @"nowhere"); return; }
    NSString *key = keys[index];
    void (^next)(FZSyncedLyrics *) = ^(FZSyncedLyrics *lyrics) {
        if (lyrics) done(lyrics, key);
        else askInTurn(keys, index + 1, songID, info, songInfo, done);
    };
    if ([key isEqualToString:@"server"]) askServer(songID, next);
    else askTaurus(key, songID, info, songInfo, next);
}

static void runPasses(NSArray<NSArray *> *passes, NSUInteger pass, NSString *songID, NSDictionary *songInfo, void (^finish)(FZSyncedLyrics *, NSString *)) {
    if (pass >= passes.count) { finish(nil, @"nowhere"); return; }
    askInTurn(passes[pass][0], 0, songID, passes[pass][1], songInfo, ^(FZSyncedLyrics *lyrics, NSString *from) {
        if (lyrics) finish(lyrics, pass ? [NSString stringWithFormat:@"%@ (pass %lu)", from, (unsigned long)pass + 1] : from);
        else runPasses(passes, pass + 1, songID, songInfo, finish);
    });
}

// The info searched with must be the song's own: Now Playing's info names its song, and info for another song (one
// left over from before a skip) would fetch that song's lyrics and keep them for this one. Then it is taken from
// NaviMus's queue, where the song is listed with its title, artist and length; nil when it is nowhere.
static NSDictionary *infoForSong(NSString *songID, NSDictionary *info) {
    id named = info[MPNowPlayingInfoPropertyExternalContentIdentifier];
    if (![named isKindOfClass:NSString.class] || [named isEqualToString:songID]) return info;
    NSDictionary *queue = FZRNaviMusQueue();
    NSMutableArray *entries = [NSMutableArray array];
    if ([queue[@"current"] isKindOfClass:NSDictionary.class]) [entries addObject:queue[@"current"]];
    for (NSString *list in @[@"next", @"context", @"autoplay", @"history"])
        if ([queue[list] isKindOfClass:NSArray.class]) [entries addObjectsFromArray:queue[list]];
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"id"] isEqual:songID] || ![entry[@"title"] isKindOfClass:NSString.class]) continue;
        NSMutableDictionary *own = [NSMutableDictionary dictionaryWithObject:entry[@"title"] forKey:MPMediaItemPropertyTitle];
        if ([entry[@"artist"] isKindOfClass:NSString.class]) own[MPMediaItemPropertyArtist] = entry[@"artist"];
        if ([entry[@"album"] isKindOfClass:NSString.class]) own[MPMediaItemPropertyAlbumTitle] = entry[@"album"];
        if ([entry[@"duration"] respondsToSelector:@selector(doubleValue)]) own[MPMediaItemPropertyPlaybackDuration] = @([entry[@"duration"] doubleValue]);
        own[MPNowPlayingInfoPropertyExternalContentIdentifier] = songID;
        return own;
    }
    return nil;
}

void FZRFetchLyrics(NSString *songID, NSDictionary *info, void (^completion)(FZSyncedLyrics *)) {
    FZSyncedLyrics *known = FZRKnownLyrics(songID);
    if (known || !songID.length) { completion(known); return; }
    NSDictionary *own = infoForSong(songID, info);
    if (!own) {
        // Not searched, and not noted as missing: asked again once the song's info is there.
        FZLog("lyrics: info given for %@ is another song's (%@), not searched", songID, info[MPMediaItemPropertyTitle]);
        completion(nil);
        return;
    }
    info = own;
    NSString *source = FZRLyricsSourceForSong(songID), *ck = cacheKey(songID);
    if ([sMissing containsObject:ck] || [source isEqualToString:FZRLyricsImported] || [source isEqualToString:@"navimus"]) {
        completion(nil);
        return;
    }
    // One search per song at a time: the player, the lock screen and the mini player may all ask at once.
    static NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
    if (!waiting) waiting = [NSMutableDictionary dictionary];
    if (waiting[ck]) { [waiting[ck] addObject:[completion copy]]; return; }
    waiting[ck] = [NSMutableArray arrayWithObject:[completion copy]];
    void (^finish)(FZSyncedLyrics *, NSString *) = ^(FZSyncedLyrics *lyrics, NSString *from) {
        NSArray *callbacks = waiting[ck] ?: @[];
        [waiting removeObjectForKey:ck];
        if (!sFetched) sFetched = [NSMutableDictionary dictionary];
        if (!sMissing) sMissing = [NSMutableSet set];
        if (lyrics) sFetched[ck] = lyrics;
        else [sMissing addObject:ck];
        FZLog("lyrics: %@ for %@ from %@ (%@)", lyrics ? @"synced lines" : @"none", songID, from, source);
        // Only if the song's choice hasn't changed meanwhile.
        if (![FZRLyricsSourceForSong(songID) isEqualToString:source]) return;
        for (void (^callback)(FZSyncedLyrics *) in callbacks) callback(lyrics);
    };
    NSArray<NSString *> *keys;
    if ([source isEqualToString:FZRLyricsAutomatic]) {
        keys = FZEnabled(FZKeyLyricsLRCLIB) ? [@[@"server"] arrayByAddingObjectsFromArray:taurusOrder()] : @[@"server"];
    } else {
        keys = @[source];
    }
    // The song as tagged, then (online sources only) as the sources name it, then without its length.
    NSMutableArray<NSArray *> *passes = [NSMutableArray arrayWithObject:@[keys, info ?: @{}]];
    NSMutableArray<NSString *> *online = [keys mutableCopy];
    [online removeObject:@"server"];
    if (online.count) {
        NSDictionary *plain = relaxedInfo(info ?: @{}, 1);
        if (![plain isEqualToDictionary:info ?: @{}]) [passes addObject:@[online, plain]];
        // No pass without the length: lines timed to a recording of another length are out of step with this one
        // (the user, build 97: lyfëstyle [V1]'s songs "dont fully work").
    }
    runPasses(passes, 0, songID, info ?: @{}, finish);
}
