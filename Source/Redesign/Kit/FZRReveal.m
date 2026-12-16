// See FZRReveal.h. From taurus 2 (github.com/xFr0z3n/taurus, GPL-3.0): Redesigned/Kit/SGRReveal.m, its timings, fades and
// curve as they are. Changed for Frozio: the page is Frozio's own (no "claimed by nothing" wait), a switch, and Snappy.
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import "Redesign/Kit/FZRReveal.h"
#import "Redesign/Kit/FZRField.h"
#import "Redesign/FZRSnappy.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZLog.h"

NSString *const FZRKeyReveal = @"fz.redesign.reveal";
const NSTimeInterval FZRRevealCap = 1.2;
// The page fading in: the field's colour first, the rest a beat behind it.
static const NSTimeInterval kFieldFade = 0.4, kContentFade = 0.5, kContentDelay = 0.06;
static const CGFloat kCurtainZ = 10000;

static char kRevealKey;

@interface FZRRevealState : NSObject
@property (nonatomic, weak) UIView *curtain;
@property (nonatomic) FZRRevealPart awaited, arrived;
@property (nonatomic) CFTimeInterval raised;
@property (nonatomic) BOOL lifted;
@end
@implementation FZRRevealState
@end

static FZRRevealState *stateOf(UIView *page, BOOL create) {
    if (!page) return nil;
    FZRRevealState *state = objc_getAssociatedObject(page, &kRevealKey);
    if (!state && create) {
        state = [FZRRevealState new];
        objc_setAssociatedObject(page, &kRevealKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static NSString *partNames(FZRRevealPart parts) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    if (parts & FZRRevealPicture) [names addObject:@"picture"];
    if (parts & FZRRevealColor) [names addObject:@"colour"];
    if (parts & FZRRevealHeader) [names addObject:@"header"];
    if (parts & FZRRevealList) [names addObject:@"list"];
    return names.count ? [names componentsJoinedByString:@", "] : @"nothing";
}

static void fadeIn(CALayer *layer, NSTimeInterval duration, NSTimeInterval delay) {
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.additive = YES;
    fade.fromValue = @(-layer.opacity);
    fade.toValue = @0;
    fade.duration = duration;
    fade.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
    fade.fillMode = kCAFillModeBackwards;
    fade.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.16 :1 :0.3 :1];
    [layer addAnimation:fade forKey:@"frozio.reveal.fade"];
}

static void lift(UIView *page, FZRRevealState *state, NSString *why) {
    if (state.lifted) return;
    state.lifted = YES;
    UIView *curtain = state.curtain;
    FZLog("redesign reveal: page shown %.2f s after it opened, %@", CACurrentMediaTime() - state.raised, why);
    if (!curtain) return;
    if (curtain.window && !FZEnabled(FZKeySnappy)) {
        for (UIView *view in page.subviews) {
            if (view == curtain || view.hidden || CGRectIsEmpty(view.bounds)) continue;
            BOOL field = [view isKindOfClass:FZRArtworkField.class];
            fadeIn(view.layer, field ? kFieldFade : kContentFade, field ? 0 : kContentDelay);
        }
    }
    [curtain removeFromSuperview];
}

static void liftIfComplete(UIView *page, FZRRevealState *state) {
    if (state.lifted || !state.curtain || !state.awaited) return;
    if ((state.arrived & state.awaited) == state.awaited) lift(page, state, @"everything in");
}

void FZRRevealHold(UIView *page, FZRRevealPart parts) {
    if (!page || !FZEnabled(FZRKeyReveal)) return;
    FZRRevealState *state = stateOf(page, YES);
    if (state.lifted) return;
    state.awaited |= parts;
    UIView *curtain = state.curtain;
    if (!curtain) {
        curtain = [[UIView alloc] initWithFrame:page.bounds];
        curtain.backgroundColor = UIColor.blackColor;
        // Snappy has no slide to hide the wait behind: the screen as it was (the page tapped on) stays until the new
        // page is complete, so it just appears; no black frame (the user's recording, build 106).
        if (FZEnabled(FZKeySnappy)) {
            UIView *was = [UIScreen.mainScreen snapshotViewAfterScreenUpdates:NO];
            if (was) {
                was.frame = UIScreen.mainScreen.bounds;
                curtain.clipsToBounds = YES;
                [curtain addSubview:was];
            }
        }
        curtain.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        curtain.layer.zPosition = kCurtainZ;
        curtain.userInteractionEnabled = NO;   // the back button stays usable under it
        curtain.accessibilityElementsHidden = YES;
        [page addSubview:curtain];
        state.curtain = curtain;
        state.raised = CACurrentMediaTime();
        __weak UIView *weakPage = page;
        __weak FZRRevealState *weakState = state;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(FZRRevealCap * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            FZRRevealState *late = weakState;
            if (!weakPage || !late || late.lifted) return;
            lift(weakPage, late, [@"still without " stringByAppendingString:partNames(late.awaited & ~late.arrived)]);
        });
    }
    FZRRevealBringCurtainToFront(page);
    liftIfComplete(page, state);
}

void FZRRevealMark(UIView *page, FZRRevealPart part) {
    FZRRevealState *state = stateOf(page, NO);
    if (!state || state.lifted || (state.arrived & part) == part) return;
    state.arrived |= part;
    liftIfComplete(page, state);
}

void FZRRevealLift(UIView *page) {
    FZRRevealState *state = stateOf(page, NO);
    if (state && !state.lifted) lift(page, state, @"asked to");
}

void FZRRevealBringCurtainToFront(UIView *page) {
    UIView *curtain = stateOf(page, NO).curtain;
    if (!curtain) return;
    if (curtain.superview != page) [page addSubview:curtain];
    else if (page.subviews.lastObject != curtain) [page bringSubviewToFront:curtain];
    if (!CGRectEqualToRect(curtain.frame, page.bounds)) curtain.frame = page.bounds;
}
