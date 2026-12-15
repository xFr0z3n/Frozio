// A line in the Latin alphabet, offline, by Apple's own transforms: Retrine @ 44a5ff6 (GPL-3.0),
// tweak/Sources/Shared/Lyrics/Romanise.m, its Latin readings (Japanese through the tokenizer, so kanji read the
// Japanese way; pinyin keeps its tones; every other script plain ASCII). Its Hangul and hiragana readings aren't here.
#pragma once
#import <Foundation/Foundation.h>
@class SGKaraokeLine;

// Whether any line holds kana, so Han in all of them reads as Japanese.
BOOL FZLyricsLooksJapanese(NSArray<SGKaraokeLine *> *lines);
// `text` in Latin letters; nil when it is Latin already or reads the same.
NSString *FZLyricsRomanised(NSString *text, BOOL japanese);
