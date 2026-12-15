// See FZRHaptics.h. From taurus 2 (github.com/xFr0z3n/taurus, GPL-3.0): Shared/Haptics/SGFeedback.m (the taps) and
// Shared/Haptics/ControlHaptics.x (the scrubber's tenths, edges and hysteresis). Changed for Frozio: no strength slider
// (full strength), Frozio's switch, called from Frozio's player instead of hooks on Spotify's.
#import "Redesign/Kit/FZRHaptics.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZRemote.h"

NSString *const FZRKeyHaptics = @"fz.haptics.controls";

typedef struct {
    NSInteger style;      // a UIImpactFeedbackStyle, or kSelection
    CGFloat intensity;
} Tap;

static const NSInteger kSelection = -1;

static Tap tapFor(FZRFeedback feedback) {
    switch (feedback) {
        case FZRFeedbackPlay: return (Tap){UIImpactFeedbackStyleRigid, 0.8};
        case FZRFeedbackPause: return (Tap){UIImpactFeedbackStyleSoft, 1};
        case FZRFeedbackSkip: return (Tap){UIImpactFeedbackStyleLight, 1};
        case FZRFeedbackToggle: return (Tap){kSelection, 1};
        case FZRFeedbackAdd: return (Tap){UIImpactFeedbackStyleMedium, 0.8};
        case FZRFeedbackGrab: return (Tap){UIImpactFeedbackStyleLight, 0.7};
        case FZRFeedbackDetent: return (Tap){kSelection, 1};
        case FZRFeedbackEdge: return (Tap){UIImpactFeedbackStyleRigid, 0.6};
        case FZRFeedbackRelease: return (Tap){UIImpactFeedbackStyleSoft, 0.8};
    }
    return (Tap){kSelection, 1};
}

static UIFeedbackGenerator *generatorFor(NSInteger style) {
    static NSMutableDictionary<NSNumber *, UIFeedbackGenerator *> *generators;
    if (!generators) generators = [NSMutableDictionary dictionary];
    UIFeedbackGenerator *generator = generators[@(style)];
    if (!generator) {
        generator = style == kSelection ? [UISelectionFeedbackGenerator new] : [[UIImpactFeedbackGenerator alloc] initWithStyle:(UIImpactFeedbackStyle)style];
        generators[@(style)] = generator;
    }
    return generator;
}

void FZRPlayFeedback(FZRFeedback feedback) {
    if (!FZEnabled(FZRKeyHaptics)) return;
    Tap tap = tapFor(feedback);
    UIFeedbackGenerator *generator = generatorFor(tap.style);
    if (tap.style == kSelection) [(UISelectionFeedbackGenerator *)generator selectionChanged];
    else [(UIImpactFeedbackGenerator *)generator impactOccurredWithIntensity:tap.intensity];
}

void FZRPrepareFeedback(FZRFeedback feedback) {
    if (!FZEnabled(FZRKeyHaptics)) return;
    [generatorFor(tapFor(feedback).style) prepare];
}

void FZRPlayPauseFeedback(void) { FZRPlayFeedback(FZNowPlayingIsPlaying() ? FZRFeedbackPause : FZRFeedbackPlay); }

#pragma mark the scrubber

static const float kScrubEdge = 0.005f;        // this close to either end is the end
static const float kScrubHysteresis = 0.004f;  // past a tenth by this much before it ticks
static int sTenth;
static BOOL sAtEdge;

static BOOL atEdge(float position) { return position <= kScrubEdge || position >= 1 - kScrubEdge; }

void FZRScrubFeedbackBegan(float position) {
    sTenth = (int)floor(MIN(position, 0.9999f) * 10);
    sAtEdge = atEdge(position);
    FZRPlayFeedback(FZRFeedbackGrab);
    FZRPrepareFeedback(FZRFeedbackDetent);
}

void FZRScrubFeedbackMoved(float position) {
    position = MAX(0, MIN(1, position));
    if (atEdge(position)) {
        if (!sAtEdge) FZRPlayFeedback(FZRFeedbackEdge);
        sAtEdge = YES;
        sTenth = (int)floor(MIN(position, 0.9999f) * 10);
        return;
    }
    sAtEdge = NO;
    int tenth = (int)floor(position * 10);
    if (tenth == sTenth) return;
    float boundary = (tenth > sTenth ? tenth : sTenth) / 10.0f;
    if (fabsf(position - boundary) < kScrubHysteresis) return;
    sTenth = tenth;
    FZRPlayFeedback(FZRFeedbackDetent);
}

void FZRScrubFeedbackEnded(void) { FZRPlayFeedback(FZRFeedbackRelease); }
