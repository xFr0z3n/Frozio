// "Snappy" (Frozio settings → Appearance): what opens and closes happens at once; see FZRSnappy.m.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZKeySnappy;   // "fz.snappy" (off)
void FZInstallSnappy(void);
/// Call as a Frozio view starts opening or closing something (the player's lyrics and queue): done at once when Snappy is on.
void FZSnappyBurst(void);

// Sets back any view of a window left dimmed (grey tint) once nothing is presented over it; shortly after the call.
void FZUndimIfNothingPresented(void);
