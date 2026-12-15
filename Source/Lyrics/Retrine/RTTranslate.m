// See RTTranslate.h.
#import "Lyrics/Retrine/RTTranslate.h"
#import "Lyrics/Retrine/RTKit.h"
#import "Prefs/FZSettings.h"
#import "Core/FZLog.h"

NSString *const FZKeyLyricsGoogleTranslate = @"fz.lyrics.googleTranslate";
NSString *const FZKeyLyricsTranslateInto = @"fz.lyrics.translateInto";

NSArray<NSString *> *FZLyricsTranslateTags(void) {
    return @[@"", @"en", @"de", @"es", @"fr", @"it", @"pt", @"nl", @"pl", @"tr", @"ru", @"uk", @"ja", @"ko", @"zh-CN", @"ar"];
}

NSArray<NSString *> *FZLyricsTranslateNames(void) {
    return @[@"Phone's language", @"English", @"German", @"Spanish", @"French", @"Italian", @"Portuguese", @"Dutch", @"Polish",
             @"Turkish", @"Russian", @"Ukrainian", @"Japanese", @"Korean", @"Chinese (Simplified)", @"Arabic"];
}

// Retrine's SGGoogleTargetLanguage: a language tag as Google names it.
static NSString *googleTag(NSString *tag) {
    if (![tag isKindOfClass:NSString.class] || !tag.length || tag.length > 64) return nil;
    NSString *clean = [tag stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    NSArray<NSString *> *parts = [clean.lowercaseString componentsSeparatedByString:@"-"];
    NSString *base = parts.firstObject;
    if ([base isEqualToString:@"zh"]) return [parts containsObject:@"hant"] || [parts containsObject:@"tw"] ? @"zh-TW" : @"zh-CN";
    if ([base isEqualToString:@"he"]) return @"iw";
    if ([base isEqualToString:@"nb"]) return @"no";
    return base;
}

NSString *FZLyricsTranslateTarget(void) {
    NSString *chosen = [[FZSettings defaults] stringForKey:FZKeyLyricsTranslateInto];
    if (chosen.length) return googleTag(chosen);
    return googleTag(NSLocale.preferredLanguages.firstObject ?: @"en") ?: @"en";
}

// Retrine's SGGoogleTranslationForm: only unreserved bytes stay literal, so &, +, = and line breaks can't become fields.
static NSData *form(NSString *text, NSString *language) {
    NSCharacterSet *safe = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    NSString *encoded = [text stringByAddingPercentEncodingWithAllowedCharacters:safe];
    NSString *target = [language stringByAddingPercentEncodingWithAllowedCharacters:safe];
    if (!encoded || !target) return nil;
    return [[NSString stringWithFormat:@"client=gtx&sl=auto&tl=%@&dt=t&q=%@", target, encoded] dataUsingEncoding:NSUTF8StringEncoding];
}

// Retrine's SGGoogleTranslationTextIn: the answer's segments joined; and the language Google found (root[2]).
static NSString *textIn(id root, NSString **detected) {
    if (![root isKindOfClass:NSArray.class] || ![root count] || ![root[0] isKindOfClass:NSArray.class]) return nil;
    NSMutableString *text = [NSMutableString string];
    for (id segment in root[0]) {
        if (![segment isKindOfClass:NSArray.class] || ![segment count] || ![segment[0] isKindOfClass:NSString.class]) return nil;
        [text appendString:segment[0]];
    }
    if (detected && [root count] > 2 && [root[2] isKindOfClass:NSString.class]) *detected = root[2];
    return text;
}

// Lines joined by line breaks, at most 3500 characters a request (Retrine's limit), each batch read back by its breaks.
static NSArray<NSArray<NSNumber *> *> *batchesOf(NSArray<NSString *> *texts) {
    NSMutableArray *batches = [NSMutableArray array], *batch = [NSMutableArray array];
    NSUInteger size = 0;
    for (NSUInteger i = 0; i < texts.count; i++) {
        NSUInteger length = texts[i].length + 1;
        if (batch.count && size + length > 3500) { [batches addObject:batch]; batch = [NSMutableArray array]; size = 0; }
        [batch addObject:@(i)];
        size += length;
    }
    if (batch.count) [batches addObject:batch];
    return batches;
}

static void runBatch(NSArray<NSString *> *texts, NSArray<NSArray<NSNumber *> *> *batches, NSUInteger next, NSString *language,
                     NSMutableArray<NSString *> *out, void (^done)(NSArray<NSString *> *)) {
    if (next >= batches.count) { done(out); return; }
    NSArray<NSNumber *> *indices = batches[next];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSNumber *index in indices) [lines addObject:[texts[index.unsignedIntegerValue] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
    NSData *body = form([lines componentsJoinedByString:@"\n"], language);
    if (!body) { done(nil); return; }
    RTRequest([NSURL URLWithString:@"https://translate.googleapis.com/translate_a/single"],
              @{@"Content-Type": @"application/x-www-form-urlencoded; charset=UTF-8"}, body, ^(NSData *data, NSInteger status) {
        id root = status == 200 && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *detected = nil;
        NSString *text = textIn(root, &detected);
        if (!text) { FZLog("google translate: status %ld, unreadable", (long)status); done(nil); return; }
        text = [[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        NSArray<NSString *> *translated = [text componentsSeparatedByString:@"\n"];
        if (translated.count != indices.count) {
            // Lines merged or split: each line on its own instead.
            if (indices.count > 1) {
                NSMutableArray *singles = [NSMutableArray arrayWithArray:[batches subarrayWithRange:NSMakeRange(0, next)]];
                for (NSNumber *index in indices) [singles addObject:@[index]];
                [singles addObjectsFromArray:[batches subarrayWithRange:NSMakeRange(next + 1, batches.count - next - 1)]];
                runBatch(texts, singles, next, language, out, done);
            } else done(nil);
            return;
        }
        // Already in that language: nothing to show under the lines.
        BOOL same = [googleTag(detected) isEqualToString:language];
        for (NSUInteger i = 0; i < indices.count; i++) {
            NSString *line = [translated[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            BOOL unchanged = [SGLyricsBareText(line) isEqualToString:SGLyricsBareText(texts[indices[i].unsignedIntegerValue])];
            out[indices[i].unsignedIntegerValue] = same || unchanged ? @"" : line;
        }
        runBatch(texts, batches, next + 1, language, out, done);
    });
}

void FZGoogleTranslate(NSArray<NSString *> *texts, NSString *language, void (^done)(NSArray<NSString *> *)) {
    if (!texts.count || !language.length || texts.count > 2000) { dispatch_async(dispatch_get_main_queue(), ^{ done(nil); }); return; }
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSUInteger i = 0; i < texts.count; i++) [out addObject:@""];
    runBatch(texts, batchesOf(texts), 0, language, out, ^(NSArray<NSString *> *translated) {
        FZLog("google translate: %lu lines into %@ %@", (unsigned long)texts.count, language, translated ? @"done" : @"failed");
        done(translated);
    });
}
