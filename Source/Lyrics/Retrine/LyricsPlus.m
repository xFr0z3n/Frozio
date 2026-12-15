// LyricsPlus (lyricsplus.binimum.org, mirror lyricsplus.prjktla.my.id) gathers several catalogs behind one query, Apple
// Music's word-timed lyrics among them. From Retrine @ 44a5ff6 (GPL-3.0), tweak/Sources/Shared/LyricsSources/LyricsPlus.m:
// the reading of its answer is Retrine's; the request is simpler (the primary, then the mirror, no request contexts), and
// the answer names its song (metadata title, artist, totalDuration) for Frozio's right-song check. docs/LICENSES.md.
#import "Lyrics/Retrine/RTKit.h"
#import "Core/FZLog.h"

static SGKaraokeLine *wordsIn(NSArray *pieces, BOOL background, NSString *plain) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    BOOL separated = YES;
    NSUInteger cursor = 0;
    NSInteger previous = -1;
    for (id piece in pieces) {
        if (![piece isKindOfClass:NSDictionary.class]) return nil;
        id flag = piece[@"isBackground"];
        if (flag && ![flag isKindOfClass:NSNumber.class]) return nil;
        if ([flag boolValue] != background) continue;
        NSString *raw = RTString(piece[@"text"], 1024);
        NSString *text = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        double at, duration;
        if (!raw || !RTNumber(piece[@"time"], &at) || !RTNumber(piece[@"duration"], &duration) || at + duration > 86400000) return nil;
        if (!text.length) { separated = YES; continue; }
        if (at < previous) return nil;
        SGKaraokeWord *word = [SGKaraokeWord new];
        word.text = text;
        word.start = llround(at);
        word.end = MAX(word.start + 1, llround(at + duration));
        word.joined = words.count && !separated && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[raw characterAtIndex:0]];
        // Word syncs sometimes trim each word. The full line still tells where spaces belong.
        NSRange found = plain.length && cursor <= plain.length ? [plain rangeOfString:text options:0 range:NSMakeRange(cursor, plain.length - cursor)] : NSMakeRange(NSNotFound, 0);
        if (found.location != NSNotFound) {
            NSString *gap = [plain substringWithRange:NSMakeRange(cursor, found.location - cursor)];
            if (words.count) word.joined = [gap rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound;
            cursor = NSMaxRange(found);
        }
        [words addObject:word];
        separated = [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[raw characterAtIndex:raw.length - 1]];
        previous = word.start;
    }
    if (!words.count) return nil;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = words.firstObject.start;
    line.end = line.start + 1;
    for (SGKaraokeWord *word in words) line.end = MAX(line.end, word.end);
    line.timing = SGKaraokeTimingWords;
    return line;
}

// "2:15.182" or "135.182" as whole seconds; 0 for anything else.
static NSInteger secondsOf(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 16) return 0;
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@":"];
    double total = 0;
    for (NSString *part in parts) {
        double n;
        if (!RTNumber(part, &n)) return 0;
        total = total * 60 + n;
    }
    return (NSInteger)llround(total);
}

static SGLyricsResult *resultOf(id root) {
    NSString *type = RTString(RTField(root, @"type"), 32);
    BOOL wordTimed = [type isEqualToString:@"Word"] || [type isEqualToString:@"Syllable"];
    // Frozio shows timed lyrics only, so an untimed ("None") answer is no answer.
    if (!wordTimed && ![type isEqualToString:@"Line"]) return nil;
    id rows = RTField(root, @"lyrics");
    if (![rows isKindOfClass:NSArray.class] || [rows count] > 2000) return nil;
    NSMutableArray *lines = [NSMutableArray array], *starts = [NSMutableArray array], *texts = [NSMutableArray array];
    for (id row in rows) {
        double at, duration;
        NSString *text = RTString(RTField(row, @"text"), 4096);
        if (!text) return nil;
        if (!RTNumber(RTField(row, @"time"), &at) || !RTNumber(RTField(row, @"duration"), &duration) || at + duration > 86400000) return nil;
        if (!wordTimed) { [starts addObject:@(llround(at))]; [texts addObject:text]; continue; }
        id pieces = RTField(row, @"syllabus");
        if (![pieces isKindOfClass:NSArray.class] || [pieces count] > 1000) return nil;
        SGKaraokeLine *line = wordsIn(pieces, NO, text);
        SGKaraokeLine *backing = wordsIn(pieces, YES, nil);
        // A row sung only in the background still has words worth showing.
        if (!line) { line = backing; backing = nil; }
        if (!line) return nil;
        line.backing = backing;
        line.start = MIN(line.start, llround(at));
        line.end = MAX(line.end, llround(at + duration));
        id singer = RTField(RTField(row, @"element"), @"singer");
        line.voice = RTString(singer, 64) ?: RTDecimalID(singer);
        [lines addObject:line];
    }
    if (!wordTimed) {
        NSMutableArray *sorted = [NSMutableArray array];
        for (NSUInteger i = 0; i < starts.count; i++) [sorted addObject:@{@"at": starts[i], @"text": texts[i]}];
        [sorted sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"at"] compare:b[@"at"]]; }];
        [lines addObjectsFromArray:SGKaraokeEstimatedLines([sorted valueForKey:@"at"], [sorted valueForKey:@"text"]) ?: @[]];
    }
    SGKaraokeAlignVoices(lines);
    NSDictionary *metadata = RTField(root, @"metadata");
    NSString *source = RTString(RTField(metadata, @"source"), 128);
    SGLyricsResult *result = RTResultWithLines(lines, source.length ? [@"LyricsPlus · " stringByAppendingString:source] : @"LyricsPlus");
    result.title = RTString(RTField(metadata, @"title"), 512);
    result.artist = RTString(RTField(metadata, @"artist"), 512);
    result.album = RTString(RTField(metadata, @"album"), 512);
    result.seconds = secondsOf(RTField(metadata, @"totalDuration"));
    return result;
}

static void ask(NSDictionary *parameters, BOOL mirror, void (^done)(SGLyricsResult *)) {
    NSString *base = mirror ? @"https://lyricsplus.prjktla.my.id" : @"https://lyricsplus.binimum.org";
    NSURL *url = SGLyricsURL([base stringByAppendingString:@"/v2/lyrics/get"], parameters);
    RTRequest(url, @{@"Accept": @"application/json"}, nil, ^(NSData *data, NSInteger status) {
        RTTransform(^id {
            id root = status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            return root ? resultOf(root) : nil;
        }, ^(SGLyricsResult *result) {
            // The mirror only when the primary failed outright; a 404 is a real "none".
            if (!result && !mirror && status != 404) { ask(parameters, YES, done); return; }
            FZLog("lyricsplus: %lu lines (%@)", (unsigned long)result.karaokeLines.count, mirror ? @"mirror" : @"primary");
            done(result);
        });
    });
}

SGLyricsAsk SGLyricsPlusAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *)) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGLyricsPlusAsk(query, done); }); return; }
    if (!SGLyricsMatchKey(query.title).length || !SGLyricsMatchKey(query.artist).length) { done(nil); return; }
    NSDictionary *parameters = @{@"title": query.title, @"artist": SGLyricsLeadArtist(query.artist), @"album": query.album ?: @"",
                                 @"duration": [NSString stringWithFormat:@"%.3f", (double)MAX(0, query.seconds)]};
    ask(parameters, NO, done);
};
