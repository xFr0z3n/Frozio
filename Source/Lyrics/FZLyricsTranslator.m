// See FZLyricsTranslator.h. The offline translator's loading is FrozenMusic's (YTMULyrics.m, GPL-3.0).
#import "Lyrics/FZLyricsTranslator.h"
#import "Lyrics/Retrine/RTTranslate.h"
#import "Prefs/FZSettings.h"
#import "Core/FZLog.h"
#import <NaturalLanguage/NaturalLanguage.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/message.h>

NSString *const FZKeyLyricsTranslator = @"fz.lyrics.translator";

BOOL FZAppleTranslateAvailable(void) {
    if (@available(iOS 18.0, *)) return NSClassFromString(@"FZAppleTranslate") != nil;
    return NO;
}

FZTranslator FZLyricsTranslatorChosen(void) {
    NSInteger chosen = [[FZSettings defaults] integerForKey:FZKeyLyricsTranslator];
    if (chosen == FZTranslatorApple && !FZAppleTranslateAvailable()) return FZTranslatorGoogle;
    return chosen >= 0 && chosen <= 2 ? (FZTranslator)chosen : FZTranslatorGoogle;
}

#pragma mark - offline (ML Kit)

static Class offlineClass(void) {
    static Class translator;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"FrozioMLTranslate.framework/FrozioMLTranslate"];
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) { FZLog("translate: no offline translator in the app"); return; }
        if (!dlopen(path.fileSystemRepresentation, RTLD_NOW)) { FZLogError("translate: offline translator didn't load: %s", dlerror()); return; }
        Class candidate = NSClassFromString(@"FZMLTranslator");
        if (candidate && [candidate respondsToSelector:NSSelectorFromString(@"translateTexts:source:target:completion:")]
            && [candidate respondsToSelector:NSSelectorFromString(@"downloadLanguage:progress:completion:")]) {
            translator = candidate;
            FZLog("translate: offline translator loaded");
        }
    });
    return translator;
}

BOOL FZOfflineTranslateAvailable(void) { return offlineClass() != nil; }

// ML Kit names languages plainly: "zh-Hans" / "zh-CN" → "zh", "pt-BR" → "pt", Google's "iw" → "he".
static NSString *baseLanguage(NSString *code) {
    NSString *base = [code componentsSeparatedByString:@"-"].firstObject.lowercaseString;
    if ([base isEqualToString:@"iw"]) return @"he";
    if ([base isEqualToString:@"jw"]) return @"jv";
    return base;
}

NSArray<NSString *> *FZOfflineLanguages(void) {
    Class c = offlineClass();
    return c ? ((NSArray *(*)(id, SEL))objc_msgSend)(c, NSSelectorFromString(@"allLanguages")) : @[];
}
BOOL FZOfflineLanguageReady(NSString *language) {
    Class c = offlineClass();
    return c && ((BOOL (*)(id, SEL, id))objc_msgSend)(c, NSSelectorFromString(@"isModelReady:"), language);
}
BOOL FZOfflineLanguageDownloading(NSString *language) {
    Class c = offlineClass();
    return c && ((BOOL (*)(id, SEL, id))objc_msgSend)(c, NSSelectorFromString(@"isDownloading:"), language);
}
void FZOfflineDownload(NSString *language, void (^progress)(double), void (^done)(NSString *)) {
    Class c = offlineClass();
    if (!c) { done(@"The offline translator isn't in this build."); return; }
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(c, NSSelectorFromString(@"downloadLanguage:progress:completion:"), language, progress, done);
}
void FZOfflineDelete(NSString *language, void (^done)(NSString *)) {
    Class c = offlineClass();
    if (!c) { done(nil); return; }
    ((void (*)(id, SEL, id, id))objc_msgSend)(c, NSSelectorFromString(@"deleteLanguage:completion:"), language, done);
}

NSString *FZLyricsLanguage(NSArray<NSString *> *texts) {
    NSString *joined = [texts componentsJoinedByString:@"\n"];
    if (joined.length < 8) return nil;
    NLLanguageRecognizer *recognizer = [NLLanguageRecognizer new];
    [recognizer processString:joined];
    NSString *language = recognizer.dominantLanguage;
    if (!language.length || [language isEqualToString:NLLanguageUndetermined]) return nil;
    return baseLanguage(language);
}

// The language to translate from: the song's most likely language other than the one asked for. Songs that mix
// languages (a Spanish song with English verses) are often "mostly English" to the recognizer, which would leave
// the Spanish untranslated. Lines already in the target come back unchanged and are dropped later.
static NSString *sourceLanguage(NSArray<NSString *> *texts, NSString *goal) {
    NSString *joined = [texts componentsJoinedByString:@"\n"];
    if (joined.length < 8 || !goal) return nil;
    NLLanguageRecognizer *recognizer = [NLLanguageRecognizer new];
    [recognizer processString:joined];
    NSDictionary<NLLanguage, NSNumber *> *guesses = [recognizer languageHypothesesWithMaximum:4];
    NSString *best = nil;
    double bestScore = 0;
    for (NLLanguage language in guesses) {
        NSString *base = baseLanguage(language);
        double score = guesses[language].doubleValue;
        if ([base isEqualToString:goal] || score < 0.08) continue;
        if (score > bestScore) { best = base; bestScore = score; }
    }
    FZLog("translate: guesses %@ → from %@", guesses, best ?: [NSString stringWithFormat:@"(none: already %@)", goal]);
    return best;
}

// The offline model, only with both languages on the phone (it never waits for a download). Within 20 s.
static void translateOffline(NSArray<NSString *> *texts, NSString *target, void (^done)(NSArray<NSString *> *)) {
    Class c = offlineClass();
    NSString *goal = baseLanguage(target), *source = sourceLanguage(texts, goal);
    if (!c || !goal) { FZLog("translate: offline translator missing"); done(nil); return; }
    if (!source) {
        NSMutableArray *none = [NSMutableArray array];
        for (NSUInteger i = 0; i < texts.count; i++) [none addObject:@""];
        done(none);
        return;
    }
    if (!FZOfflineLanguageReady(source) || !FZOfflineLanguageReady(goal)) {
        FZLog("translate: offline needs %@ and %@ downloaded", source, goal);
        done(nil);
        return;
    }
    NSMutableArray<NSNumber *> *indexes = [NSMutableArray array];
    NSMutableArray<NSString *> *asked = [NSMutableArray array];
    for (NSUInteger i = 0; i < texts.count; i++) {
        if (texts[i].length && ![texts[i] isEqualToString:@"♪"]) { [indexes addObject:@(i)]; [asked addObject:texts[i]]; }
    }
    if (!asked.count) { done(nil); return; }
    __block BOOL finished = NO;
    void (^finish)(NSArray *) = ^(NSArray *result) {
        if (finished) return;
        finished = YES;
        done(result);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!finished) FZLog("translate: offline took over 20 s");
        finish(nil);
    });
    void (^answer)(NSArray<NSString *> *, NSString *) = ^(NSArray<NSString *> *translated, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (translated.count != asked.count) { FZLog("translate: offline failed: %@", error ?: @"no answer"); finish(nil); return; }
            NSMutableArray *result = [NSMutableArray array];
            for (NSUInteger i = 0; i < texts.count; i++) [result addObject:@""];
            for (NSUInteger i = 0; i < indexes.count; i++) {
                NSString *text = translated[i];
                NSUInteger at = indexes[i].unsignedIntegerValue;
                result[at] = [text isEqualToString:texts[at]] ? @"" : text;
            }
            FZLog("translate: offline %@ → %@ done (%lu lines)", source, goal, (unsigned long)asked.count);
            finish(result);
        });
    };
    ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(c, NSSelectorFromString(@"translateTexts:source:target:completion:"), asked, source, goal, answer);
}

// Apple's Translate (Swift, FZAppleTranslate in Source/Probe), with both languages downloaded in Apple's Translate.
static void translateApple(NSArray<NSString *> *texts, NSString *target, void (^done)(NSArray<NSString *> *)) {
    Class c = NSClassFromString(@"FZAppleTranslate");
    NSString *goal = baseLanguage(target), *source = sourceLanguage(texts, goal);
    SEL sel = NSSelectorFromString(@"translate:source:target:completion:");
    if (!c || !source || !goal || ![c respondsToSelector:sel]) { done(nil); return; }
    void (^answer)(NSArray<NSString *> *) = ^(NSArray<NSString *> *translated) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(translated.count == texts.count ? translated : nil); });
    };
    ((void (*)(id, SEL, id, id, id, id))objc_msgSend)(c, sel, texts, source, goal, answer);
}

void FZTranslateTexts(NSArray<NSString *> *texts, NSString *language, void (^done)(NSArray<NSString *> *)) {
    FZTranslator chosen = FZLyricsTranslatorChosen();
    FZLog("translate: %lu lines into %@ with %@", (unsigned long)texts.count, language, @[@"Google", @"the offline translator", @"Apple"][chosen]);
    if (chosen == FZTranslatorOffline) { translateOffline(texts, language, done); return; }
    if (chosen == FZTranslatorApple) {
        translateApple(texts, language, ^(NSArray<NSString *> *translated) {
            if (translated) { done(translated); return; }
            FZLog("translate: Apple's had no answer (languages not downloaded?); Google instead");
            FZGoogleTranslate(texts, language, done);
        });
        return;
    }
    // Google; with no internet (or no answer), the offline model if its languages are on the phone.
    FZGoogleTranslate(texts, language, ^(NSArray<NSString *> *translated) {
        if (translated || !FZOfflineTranslateAvailable()) { done(translated); return; }
        FZLog("translate: Google had no answer; trying offline");
        translateOffline(texts, language, done);
    });
}
