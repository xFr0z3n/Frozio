// See FZRExplicit.h.
#import "Redesign/Data/FZRExplicit.h"
#import "Prefs/FZSettings.h"
#import "Core/FZLog.h"

static NSString *const kKnownKey = @"fz.explicit.songs";   // {songID: YES/NO}

static NSMutableDictionary<NSString *, NSNumber *> *known(void) {
    static NSMutableDictionary *dict;
    if (!dict) dict = [[[FZSettings defaults] dictionaryForKey:kKnownKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    return dict;
}

static void remember(NSString *songID, BOOL explicit) {
    if (!songID.length) return;
    known()[songID] = @(explicit);
    // Written now and then: an album's worth at a time.
    static BOOL pending;
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        NSMutableDictionary *dict = known();
        if (dict.count > 20000) [dict removeAllObjects];
        [[FZSettings defaults] setObject:dict forKey:kKnownKey];
    });
}

NSNumber *FZRExplicitKnown(NSString *songID) { return songID ? known()[songID] : nil; }

// Letters and digits only, lowercased, without "(feat. …)", "[…]" or " - Remix" style tails.
static NSString *key(NSString *text) {
    if (!text.length) return @"";
    NSString *s = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil].lowercaseString;
    s = [s stringByReplacingOccurrencesOfString:@"\\([^)]*\\)|\\[[^\\]]*\\]" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    s = [s stringByReplacingOccurrencesOfString:@"\\s(feat\\.?|ft\\.?|featuring)\\s.*$" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, s.length)];
    NSMutableString *kept = [NSMutableString string];
    [s enumerateSubstringsInRange:NSMakeRange(0, s.length) options:NSStringEnumerationByComposedCharacterSequences
                       usingBlock:^(NSString *ch, NSRange r, NSRange e, BOOL *stop) {
        if ([NSCharacterSet.alphanumericCharacterSet characterIsMember:[ch characterAtIndex:0]]) [kept appendString:ch];
    }];
    return kept;
}

static BOOL sameArtist(NSString *a, NSString *b) {
    NSString *x = key([[a componentsSeparatedByString:@","] firstObject]), *y = key([[b componentsSeparatedByString:@","] firstObject]);
    return x.length && y.length && ([x containsString:y] || [y containsString:x]);
}

// "cleaned" is the clean edition of an explicit song (the public search lists those first, device region and US alike;
// AftërLyfe: every track "cleaned"): the original is explicit, which is when Spotify shows its E.
static BOOL explicitIn(NSDictionary *track) {
    NSString *status = track[@"trackExplicitness"];
    return [status isEqual:@"explicit"] || [status isEqual:@"cleaned"];
}

static void catalogue(NSDictionary<NSString *, NSString *> *query, void (^done)(NSArray<NSDictionary *> *results)) {
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
    NSMutableArray *items = [NSMutableArray array];
    [query enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) { [items addObject:[NSURLQueryItem queryItemWithName:k value:v]]; }];
    url.queryItems = items;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    request.timeoutInterval = 10;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *results = [root isKindOfClass:NSDictionary.class] && [root[@"results"] isKindOfClass:NSArray.class] ? root[@"results"] : @[];
        dispatch_async(dispatch_get_main_queue(), ^{ done(results); });
    }] resume];
}

// Deezer's public search (only the artist and title are sent): it knows far more of the user's rap catalogue than
// Apple's public search (device: PUT IT ONG, Cmon, Lying 4 fun by Yeat were "not in the catalogue" at Apple, all found
// and explicit at Deezer). nil when it has no such song.
static void deezer(NSString *title, NSString *artist, void (^done)(NSNumber *explicit)) {
    NSString *plain = [title stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[][^\\)\\]]*[\\)\\]]" withString:@""
                                                          options:NSRegularExpressionSearch range:NSMakeRange(0, title.length)];
    NSString *lead = [[artist componentsSeparatedByString:@","] firstObject] ?: artist;
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://api.deezer.com/search"];
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"q" value:[NSString stringWithFormat:@"%@ %@", lead, plain.length ? plain : title]],
                       [NSURLQueryItem queryItemWithName:@"limit" value:@"15"]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    request.timeoutInterval = 10;
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *results = [root isKindOfClass:NSDictionary.class] && [root[@"data"] isKindOfClass:NSArray.class] ? root[@"data"] : @[];
        NSNumber *answer = nil;
        for (NSDictionary *track in results) {
            if (![track isKindOfClass:NSDictionary.class] || ![track[@"title"] isKindOfClass:NSString.class]) continue;
            NSDictionary *who = [track[@"artist"] isKindOfClass:NSDictionary.class] ? track[@"artist"] : nil;
            if (![key(track[@"title"]) isEqualToString:key(title)] || !sameArtist(who[@"name"], artist)) continue;
            BOOL e = [track[@"explicit_lyrics"] boolValue] || [track[@"explicit_content_lyrics"] integerValue] == 1;
            answer = @(answer.boolValue || e);
            if (e) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(answer); });
    }] resume];
}

static NSNumber *serverAnswer(NSString *status) {
    if ([status isEqualToString:@"explicit"]) return @YES;
    if ([status isEqualToString:@"clean"]) return @NO;
    return nil;   // "" or missing: the server doesn't know
}

void FZRExplicitForSong(NSString *songID, NSString *title, NSString *artist, NSString *serverStatus, void (^completion)(BOOL)) {
    NSNumber *answer = FZRExplicitKnown(songID) ?: serverAnswer(serverStatus);
    if (answer) { remember(songID, answer.boolValue); completion(answer.boolValue); return; }
    if (!title.length || !artist.length) { completion(NO); return; }
    static NSMutableSet *asking;
    if (!asking) asking = [NSMutableSet set];
    if ([asking containsObject:songID]) { completion(NO); return; }
    [asking addObject:songID];
    catalogue(@{@"term": [NSString stringWithFormat:@"%@ %@", artist, title], @"entity": @"song", @"limit": @"10"}, ^(NSArray *results) {
        [asking removeObject:songID];
        BOOL explicit = NO, found = NO;
        for (NSDictionary *track in results) {
            if (![track isKindOfClass:NSDictionary.class]) continue;
            if (![key(track[@"trackName"]) isEqualToString:key(title)] || !sameArtist(track[@"artistName"], artist)) continue;
            found = YES;
            if (explicitIn(track)) { explicit = YES; break; }
        }
        if (found && explicit) {
            remember(songID, YES);
            FZLog("explicit: %@ by %@ → explicit (Apple)", title, artist);
            completion(YES);
            return;
        }
        // Apple's search misses much (and lists only some editions): Deezer is asked next.
        deezer(title, artist, ^(NSNumber *answer) {
            [asking removeObject:songID];
            BOOL e = answer.boolValue || explicit;
            if (answer || found) remember(songID, e);
            FZLog("explicit: %@ by %@ → %@", title, artist, (answer || found) ? (e ? @"explicit" : @"clean") : @"not in either catalogue");
            completion(e);
        });
        [asking addObject:songID];
    });
}

void FZRExplicitForSongs(NSArray<NSDictionary *> *songs, NSString *albumTitle, NSString *albumArtist, void (^completion)(NSSet<NSString *> *)) {
    NSMutableSet *explicitIDs = [NSMutableSet set];
    NSMutableArray *unknown = [NSMutableArray array];
    for (NSDictionary *song in songs) {
        NSString *songID = [song[@"id"] isKindOfClass:NSString.class] ? song[@"id"] : nil;
        if (!songID) continue;
        NSNumber *answer = FZRExplicitKnown(songID) ?: serverAnswer(song[@"explicitStatus"]);
        if (answer) { remember(songID, answer.boolValue); if (answer.boolValue) [explicitIDs addObject:songID]; }
        else [unknown addObject:song];
    }
    if (!unknown.count || !albumTitle.length) { completion(explicitIDs); return; }
    // One search for the album's tracks by its name and artist.
    catalogue(@{@"term": [NSString stringWithFormat:@"%@ %@", albumArtist ?: @"", albumTitle], @"entity": @"song", @"limit": @"200"}, ^(NSArray *results) {
        NSMutableDictionary<NSString *, NSNumber *> *byTitle = [NSMutableDictionary dictionary];
        for (NSDictionary *track in results) {
            if (![track isKindOfClass:NSDictionary.class] || !track[@"trackName"]) continue;
            if (albumArtist.length && !sameArtist(track[@"artistName"], albumArtist)) continue;
            NSString *k = key(track[@"trackName"]);
            BOOL e = explicitIn(track);
            byTitle[k] = @(byTitle[k].boolValue || e);
        }
        NSUInteger matched = 0;
        for (NSDictionary *song in unknown) {
            NSNumber *answer = byTitle[key(song[@"title"])];
            if (!answer) continue;
            matched++;
            remember(song[@"id"], answer.boolValue);
            if (answer.boolValue) [explicitIDs addObject:song[@"id"]];
        }
        FZLog("explicit: %@ — %lu of %lu songs matched in the catalogue, %lu explicit", albumTitle, (unsigned long)matched,
              (unsigned long)unknown.count, (unsigned long)explicitIDs.count);
        completion([explicitIDs copy]);
        // The songs Apple didn't list (or listed only clean): one by one, Deezer next. Each new E calls back again.
        for (NSDictionary *song in unknown) {
            NSString *songID = song[@"id"];
            if ([explicitIDs containsObject:songID] || FZRExplicitKnown(songID).boolValue) continue;
            NSString *title = [song[@"title"] isKindOfClass:NSString.class] ? song[@"title"] : nil;
            NSString *artist = [song[@"artist"] isKindOfClass:NSString.class] ? song[@"artist"] : albumArtist;
            if (!title.length || !artist.length) continue;
            [known() removeObjectForKey:songID];   // a NO from the album search alone is asked again
            FZRExplicitForSong(songID, title, artist, nil, ^(BOOL explicit) {
                if (!explicit) return;
                [explicitIDs addObject:songID];
                completion([explicitIDs copy]);
            });
        }
    });
}
