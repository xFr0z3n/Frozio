// The pieces of Retrine's lyrics engine (github.com/oneulddu/Retrine @ 44a5ff6, GPL-3.0) that its sources lean on,
// for the ones Frozio takes (Lyricsfile, LyricsPlus, Bugs, Genie, PetitLyrics, ALSong). From
// tweak/Sources/Shared/LyricsSources/LyricsSources.h and Shared/Lyrics/KaraokeTiming.m. Retrine's request contexts,
// rate limits and cancellation are left out: Frozio asks one source at a time and keeps what the walk returns.
// Helpers whose names Frozio's taurus engine already uses differently are prefixed RT.
#import <Foundation/Foundation.h>
#import "Lyrics/Taurus/LyricsSources.h"

// A run of text a source times as one unit (a syllable, a word), and whether a space stood around it.
@interface SGKaraokePiece : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger start, end;
@property (nonatomic) BOOL spaceBefore, spaceAfter;
@end
// A line timed by the word from its pieces; nil when no piece has text.
SGKaraokeLine *SGKaraokePieceLine(NSArray<SGKaraokePiece *> *pieces, NSInteger start, NSInteger end);

static inline id RTField(id object, NSString *key) {
    return [object isKindOfClass:NSDictionary.class] ? object[key] : nil;
}
static inline NSString *RTString(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] <= limit ? value : nil;
}
// A finite time or number from JSON or XML text, within a day in ms; NO for anything else.
static inline BOOL RTNumber(id value, double *number) {
    if ([value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) {
        *number = [value doubleValue];
    } else if ([value isKindOfClass:NSString.class] && [value length] && [value length] <= 32) {
        NSScanner *scanner = [NSScanner scannerWithString:value];
        scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        scanner.charactersToBeSkipped = nil;
        if (![scanner scanDouble:number] || !scanner.isAtEnd) return NO;
    } else return NO;
    return isfinite(*number) && *number >= 0 && *number <= 86400000;
}
static inline NSString *RTDecimalID(id value) {
    NSString *text = [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()
        ? [value stringValue] : RTString(value, 20);
    return text.length && text.length <= 20 &&
        [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound ? text : nil;
}
static inline SGLyricsResult *RTResultWithLines(NSArray<SGKaraokeLine *> *lines, NSString *provider) {
    if (!lines.count) return nil;
    SGLyricsResult *result = [SGLyricsResult new];
    result.provider = provider;
    result.karaokeLines = SGKaraokeInTimeOrder(lines);
    result.synced = SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    result.wordTimed = SGKaraokeLinesTiming(lines) == SGKaraokeTimingWords;
    NSArray *starts, *texts;
    SGLyricsPageLines(result.karaokeLines, &starts, &texts);
    result.starts = starts;
    result.texts = texts;
    return result;
}
// Work off the main queue, its answer delivered on main.
static inline void RTTransform(id (^work)(void), void (^done)(id)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        id result = work();
        dispatch_async(dispatch_get_main_queue(), ^{ done(result); });
    });
}
// One request: GET, or POST when body is given. The body is read whatever the status, cut off at 2 MiB, no
// redirect carries the headers on. Answers once on main; data nil and status 0 when nothing came back.
void RTRequest(NSURL *url, NSDictionary<NSString *, NSString *> *headers, NSData *body, void (^done)(NSData *data, NSInteger status));

// LRC stamps: [mm:ss], [mm:ss.x], [mm:ss.xx], [mm:ss.xxx], [mm:ss:xx].
NSRegularExpression *RTLRCStamp(void);
NSInteger RTLRCStampMs(NSString *row, NSTextCheckingResult *match);

// Lyricsfile.m: LRCLIB's word-timed Lyricsfile YAML as lines; nil when it times no word or doesn't read.
NSArray<SGKaraokeLine *> *SGLyricsfileLines(NSString *yaml);

// The sources (each in its own file).
extern SGLyricsAsk SGLyricsPlusAsk;
extern SGLyricsAsk SGBugsAsk;
extern SGLyricsAsk SGGenieAsk;
extern SGLyricsAsk SGPetitLyricsAsk;
extern SGLyricsAsk SGAlsongAsk;
