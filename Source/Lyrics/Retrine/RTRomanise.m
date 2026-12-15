// See RTRomanise.h. Retrine's code, its Hangul/hiragana modes and long-text segmenting left out (a lyric line is short).
#import "Lyrics/Retrine/RTRomanise.h"
#import "Lyrics/Taurus/Lyrics.h"

typedef NS_ENUM(NSUInteger, RTScript) { RTScriptKana, RTScriptNotLatin, RTScriptHan };

static BOOL has(NSString *text, RTScript script) {
    static NSRegularExpression *patterns[3];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSString *> *sources = @[@"[\\p{Hiragana}\\p{Katakana}]", @"[\\p{L}&&[^\\p{Latin}]]", @"\\p{Han}"];
        for (NSUInteger i = 0; i < 3; i++) patterns[i] = [NSRegularExpression regularExpressionWithPattern:sources[i] options:0 error:NULL];
    });
    return text.length && [patterns[script] rangeOfFirstMatchInString:text options:0 range:NSMakeRange(0, text.length)].location != NSNotFound;
}

BOOL FZLyricsLooksJapanese(NSArray<SGKaraokeLine *> *lines) {
    for (SGKaraokeLine *line in lines) if (has(SGKaraokeLineText(line), RTScriptKana)) return YES;
    return NO;
}

// The tokenizer's reading of each word, a space between words; what it has no reading for is kept for the transform.
static NSString *readJapanese(NSString *text) {
    NSMutableString *read = [NSMutableString string];
    CFLocaleRef japanese = CFLocaleCreate(NULL, CFSTR("ja"));
    CFStringTokenizerRef words = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)text, CFRangeMake(0, text.length), kCFStringTokenizerUnitWord, japanese);
    NSUInteger from = 0;
    while (CFStringTokenizerAdvanceToNextToken(words) != kCFStringTokenizerTokenNone) {
        CFRange range = CFStringTokenizerGetCurrentTokenRange(words);
        NSString *between = [text substringWithRange:NSMakeRange(from, range.location - from)];
        NSString *word = [text substringWithRange:NSMakeRange(range.location, range.length)];
        NSString *latin = CFBridgingRelease(CFStringTokenizerCopyCurrentTokenAttribute(words, kCFStringTokenizerAttributeLatinTranscription));
        word = latin ?: word;
        if (read.length && !between.length) [read appendString:@" "];
        [read appendString:between];
        [read appendString:word];
        from = range.location + range.length;
    }
    [read appendString:[text substringFromIndex:from]];
    CFRelease(words);
    CFRelease(japanese);
    return read;
}

NSString *FZLyricsRomanised(NSString *text, BOOL japanese) {
    if (!text.length || text.length > 4000 || !has(text, RTScriptNotLatin)) return nil;
    static NSCache<NSString *, NSString *> *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ kept = [NSCache new]; kept.countLimit = 1000; });
    BOOL kana = japanese || has(text, RTScriptKana);
    NSString *key = [NSString stringWithFormat:@"%d:%@", kana, text];
    NSString *romanised = [kept objectForKey:key];
    if (romanised) return romanised.length ? romanised : nil;
    NSString *source = kana ? readJapanese(text) : text;
    // Han left over is Chinese: its pinyin keeps the tones, and only its punctuation is made ASCII.
    NSString *transform = !kana && has(text, RTScriptHan) ? @"Any-Latin; [[:P:][:Zs:]] Latin-ASCII" : @"Any-Latin; Latin-ASCII";
    romanised = [[source stringByApplyingTransform:transform reverse:NO] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] ?: @"";
    if ([romanised caseInsensitiveCompare:text] == NSOrderedSame) romanised = @"";
    [kept setObject:romanised forKey:key];
    return romanised.length ? romanised : nil;
}
