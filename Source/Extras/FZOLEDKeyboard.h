// OLED keyboard (Frozio settings → Extras, on until switched off): the keyboard, its prediction bar, dock and emoji
// search on pure black, with the dark keyboard's keys. The technique YTLitePlus and uYouEnhanced inject (ichitaso's,
// gist.github.com/ichitaso/935100fd53a26f18a9060f7195a1be0e), written for Frozio; docs/LICENSES.md.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZKeyOLEDKeyboard;   // "fz.oledKeyboard" (on)

void FZInstallOLEDKeyboard(void);
