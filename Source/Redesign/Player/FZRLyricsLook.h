// How the player's lyrics are set: the size of the words, the room between lines, how strongly the lines away from
// the one sung blur, and how strongly the sung line glows. Retrine's lyrics look (github.com/oneulddu/Retrine
// @ 44a5ff6, GPL-3.0, tweak/Sources/Redesigned/Lyrics/LyricsLook.h): its presets and ranges, rebuilt on Frozio's
// lyrics view. Retrine's fifth value, the letters of a held word waving, isn't here: Frozio draws a line as one label.
#pragma once
#import <UIKit/UIKit.h>

// size and spacing in points; blur and glow as shares of the standard, 1 being it and 0 none.
typedef struct {
    CGFloat size, spacing, blur, glow;
} FZRLyricsLook;

extern NSString *const FZRKeyLyricsLook;   // a dictionary; unset is the first preset, Frozio's own look

FZRLyricsLook FZRLyricsLookNow(void);
/// The glow at a look's strength (0…2): brighter as well as wider, so each step shows. `base` is the style's own
/// radius (6 for a white glow); `full` its opacity at 100 %.
CGFloat FZRGlowRadius(CGFloat base, CGFloat glow);
float FZRGlowOpacity(float full, CGFloat glow);
void FZRSetLyricsLook(FZRLyricsLook look);
// The presets by name, Frozio's own first, and the one the look is (-1: a look of the sliders' own).
NSArray<NSString *> *FZRLyricsLookPresetNames(void);
FZRLyricsLook FZRLyricsLookPreset(NSUInteger index);
NSInteger FZRLyricsLookPresetIndex(FZRLyricsLook look);
// The look as text, so a view built with an older look can tell it changed.
NSString *FZRLyricsLookKey(void);

// Settings → Lyrics → Look: a preview of a few lines at the top, the presets, then the four sliders.
UIViewController *FZRLyricsLookPage(void);
