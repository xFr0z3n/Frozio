// Which translator turns lyrics into the chosen language (Frozio settings → Lyrics → Translator):
// - Google (default): Google Translate online; with no internet, the offline translator when its languages are on the phone.
// - Offline: Google's ML Kit models on the phone (FrozioMLTranslate.framework, from FrozenMusic; about 30 MB a
//   language, downloaded in Offline languages). Nothing leaves the phone.
// - Apple: Apple's Translate (iOS 18 and later, with the languages downloaded in Apple's Translate app); greyed out
//   below iOS 18.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZKeyLyricsTranslator;   // "fz.lyrics.translator": 0 Google, 1 offline, 2 Apple

typedef NS_ENUM(NSInteger, FZTranslator) { FZTranslatorGoogle = 0, FZTranslatorOffline = 1, FZTranslatorApple = 2 };

FZTranslator FZLyricsTranslatorChosen(void);
BOOL FZAppleTranslateAvailable(void);     // iOS 18 or later
BOOL FZOfflineTranslateAvailable(void);   // the framework is in the app and loads

// The texts' language, as a plain code ("ja"), from Apple's language recogniser; nil when unsure.
NSString *FZLyricsLanguage(NSArray<NSString *> *texts);

// Each text in `language` with the chosen translator, in order, on the main queue: "" for a text that needs none,
// nil when it failed.
void FZTranslateTexts(NSArray<NSString *> *texts, NSString *language, void (^done)(NSArray<NSString *> *translated));

// The offline translator's languages, for its page: every one it has, and each one's state.
NSArray<NSString *> *FZOfflineLanguages(void);
BOOL FZOfflineLanguageReady(NSString *language);
BOOL FZOfflineLanguageDownloading(NSString *language);
void FZOfflineDownload(NSString *language, void (^progress)(double fraction), void (^done)(NSString *error));
void FZOfflineDelete(NSString *language, void (^done)(NSString *error));
