// Haptics on the player's controls (Frozio settings → Player, on): taurus 2's Shared/Haptics/SGFeedback.m and
// ControlHaptics.x (GPL-3.0), the taps and their strengths as they are, on Frozio's own player and mini player.
#pragma once
#import <UIKit/UIKit.h>

extern NSString *const FZRKeyHaptics;   // "fz.haptics.controls" (on)

typedef NS_ENUM(NSInteger, FZRFeedback) {
    FZRFeedbackPlay,      // rigid 0.8
    FZRFeedbackPause,     // soft 1
    FZRFeedbackSkip,      // light 1
    FZRFeedbackToggle,    // selection tick (shuffle, repeat, lyrics, queue)
    FZRFeedbackAdd,       // medium 0.8
    FZRFeedbackGrab,      // light 0.7, the scrubber taken
    FZRFeedbackDetent,    // selection tick, each tenth of the song while scrubbing; a lyric line tapped
    FZRFeedbackEdge,      // rigid 0.6, the scrubber at either end
    FZRFeedbackRelease,   // soft 0.8, the scrubber let go
};

void FZRPlayFeedback(FZRFeedback feedback);
void FZRPrepareFeedback(FZRFeedback feedback);
/// Play or pause, by what is playing now (call before sending the command).
void FZRPlayPauseFeedback(void);

/// The scrubber's ticks (ControlHaptics.x): position 0…1.
void FZRScrubFeedbackBegan(float position);
void FZRScrubFeedbackMoved(float position);
void FZRScrubFeedbackEnded(void);
