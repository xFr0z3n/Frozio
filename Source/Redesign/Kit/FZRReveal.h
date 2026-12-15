// Pages fade in at once (Frozio settings → Album, on): taurus 2's Redesigned/Kit/SGRReveal (GPL-3.0). A black curtain holds
// an album or playlist page until its picture, its colour, its header and its songs are in (or 1.2 s, whichever is first),
// then the page fades in whole instead of piece by piece. With Snappy on it is shown at once, without the fade.
#pragma once
#import <UIKit/UIKit.h>

extern NSString *const FZRKeyReveal;   // "fz.redesign.reveal" (on)

typedef NS_OPTIONS(NSUInteger, FZRRevealPart) {
    FZRRevealPicture = 1 << 0,   // the hero has its picture
    FZRRevealColor   = 1 << 1,   // the field has the page's colour
    FZRRevealHeader  = 1 << 2,   // the header has its text
    FZRRevealList    = 1 << 3,   // the list has its songs
    FZRRevealPage    = FZRRevealPicture | FZRRevealColor | FZRRevealHeader | FZRRevealList,
};

extern const NSTimeInterval FZRRevealCap;   // 1.2

/// Puts the curtain over `page` (once) and says what it waits for. Does nothing when the setting is off.
void FZRRevealHold(UIView *page, FZRRevealPart parts);
void FZRRevealMark(UIView *page, FZRRevealPart part);
/// Shows the page now, whatever is still missing (a load that failed).
void FZRRevealLift(UIView *page);
/// The curtain stays on top of views added later.
void FZRRevealBringCurtainToFront(UIView *page);
