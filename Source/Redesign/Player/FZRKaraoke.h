// Word-by-word lyrics for Frozio's player, after taurus's Apple Music style lyrics (github.com/xFr0z3n/taurus @ fe3211c,
// Redesigned/Lyrics/SGRKaraokeView.m, GPL-3.0; docs/LICENSES.md): each word lit by a soft-edged sweep while it is sung,
// three dots that breathe and fill through an instrumental break of 7 s or more, a second voice on the other side,
// backing vocals under their line, and Apple's translation and pronunciation of a line where the source has them.
#pragma once
#import <UIKit/UIKit.h>
#import "Lyrics/FZNaviMusLyrics.h"
#import "Lyrics/Taurus/Lyrics.h"

extern NSString *const FZRKeyLyricsAlone;          // "fz.lyrics.alone": controls fade after 4 s of lyrics untouched (on)
extern NSString *const FZRKeyLyricsWords;          // "fz.lyrics.words": word by word where the source times words (on)
extern NSString *const FZRKeyLyricsSimulate;       // "fz.lyrics.simulateWords": estimate words for line-synced lyrics (off)
extern NSString *const FZRKeyLyricsTranslation;    // "fz.lyrics.translation": show a line's translation (off)
extern NSString *const FZRKeyLyricsPronunciation;  // "fz.lyrics.pronunciation": show a line's pronunciation (off)

/// One row of the lyrics: a sung line, or the dots of an instrumental break (line nil).
@interface FZRLyricRow : NSObject
@property (nonatomic, strong) SGKaraokeLine *line;
@property (nonatomic) NSInteger start, end;   // ms into the track, before the lyrics' offset; end = when it is sung out
@property (nonatomic) BOOL wordTimed;         // the words are timed (by the source, or estimated when that's chosen)
@end

/// The rows for `lyrics`: the source's own timed lines where it gave them, NaviMus's line-synced ones otherwise,
/// with a break row wherever nothing is sung for 7 s or more.
NSArray<FZRLyricRow *> *FZRLyricRowsFor(FZSyncedLyrics *lyrics);
/// YES when any line has a translation / a pronunciation.
BOOL FZRLyricRowsHaveTranslation(NSArray<FZRLyricRow *> *rows);
BOOL FZRLyricRowsHavePronunciation(NSArray<FZRLyricRow *> *rows);

/// A line's words in two layers: the unsung paint underneath, and the sung paint over it, shown up to where the song is.
@interface FZRKaraokeText : UIView
- (instancetype)initWithLine:(SGKaraokeLine *)line uppercase:(BOOL)uppercase;
@property (nonatomic, readonly, copy) NSString *text;
@property (nonatomic, readonly) UILabel *base, *lit;
@property (nonatomic, readonly) UIView *litGlow;   // holds lit; give it the lit text's glow, not lit itself
/// Both layers' attributes (font, paragraph, colour …); the text stays the line's.
- (void)paintBase:(NSDictionary *)base lit:(NSDictionary *)lit;
- (CGFloat)heightForWidth:(CGFloat)width;
- (CGFloat)textWidthForWidth:(CGFloat)width;
/// Nothing lit / all of it lit / lit up to `ms` (track time, the lyrics' offset already taken off).
- (void)showUnlit;
- (void)showLit;
- (void)fillTo:(double)ms;
@end

/// Three dots holding an instrumental break's place: in, breathing and filling one after another, then out.
@interface FZRKaraokeDots : UIView
- (instancetype)initWithSide:(CGFloat)side color:(UIColor *)color;
@property (nonatomic) NSTextAlignment alignment;   // where the dots sit: the next line's side
- (void)showMs:(double)ms from:(NSInteger)start to:(NSInteger)end;
@end
