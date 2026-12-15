// Lyrics translated by Google Translate's free web endpoint (no key), from Retrine @ 44a5ff6 (GPL-3.0),
// tweak/Sources/Shared/LyricsTranslation/GoogleTranslate.m: its request form, batching and reading of the answer.
// Apple's on-device translator, Retrine's first choice, needs iOS 18. Off until switched on: it sends the song's
// lyrics (and nothing else) to Google. docs/LICENSES.md.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZKeyLyricsGoogleTranslate;     // fz.lyrics.googleTranslate, off until switched on
extern NSString *const FZKeyLyricsTranslateInto;       // fz.lyrics.translateInto, a language tag; unset: the phone's

// The language chosen, as a tag ("de"), and the choices: their tags and names, the phone's language first ("").
NSString *FZLyricsTranslateTarget(void);
NSArray<NSString *> *FZLyricsTranslateTags(void);
NSArray<NSString *> *FZLyricsTranslateNames(void);

// Each text in `texts` in `language`, in order, on the main queue; nil when it failed. A text Google gives back as
// it was (the same language already) comes back as "".
void FZGoogleTranslate(NSArray<NSString *> *texts, NSString *language, void (^done)(NSArray<NSString *> *translated));
