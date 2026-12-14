// FZRSnappy: "Snappy" in Frozio settings → Appearance (the user's request, build 73: "do everything instantly").
// Only what opens and closes is sped up: pushes and pops, sheets, menus, the player. While one of those starts, every
// window's layer runs twice as fast for a moment, then normal speed again. The whole window used to stay fast, which
// also raced what should keep its pace: the playing bars, the text cursor in a search field (the user, build 74).
// The layer's own clock is carried across each change of speed, so nothing running jumps.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "Redesign/FZRSnappy.h"
#import "Core/FZLog.h"
#import "Core/FZHook.h"
#import "Prefs/FZSettings.h"

NSString *const FZKeySnappy = @"fz.snappy";
// Twice as fast: quick, but the animation still shows (at 1000× the player's growing out of the mini bar was gone;
// the user, build 75).
static const float kFast = 2;
static const NSTimeInterval kBurst = 0.6;    // wall-clock time a transition runs fast (1.2 s of animation time)

static NSInteger sBursts;

static void setSpeed(float speed) {
    CFTimeInterval now = CACurrentMediaTime();
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            CALayer *layer = window.layer;
            if (layer.speed == speed) continue;
            // Continue the layer's local time from where it is, at the new rate.
            CFTimeInterval local = [layer convertTime:now fromLayer:nil];
            layer.beginTime = now;
            layer.timeOffset = local;
            layer.speed = speed;
        }
    }
}

// A transition is starting: fast now, normal again shortly after (a later one extends it).
void FZSnappyBurst(void) {
    if (![[FZSettings defaults] boolForKey:FZKeySnappy]) return;
    sBursts++;
    setSpeed(kFast);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBurst * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (--sBursts <= 0) { sBursts = 0; setSpeed(1); }
    });
}

static IMP fz_origPresent, fz_origDismiss, fz_origPush, fz_origPop, fz_origSetVCs, fz_origPopToRoot;

static void fz_present(UIViewController *self, SEL _cmd, UIViewController *vc, BOOL animated, id completion) {
    if (animated) FZSnappyBurst();
    ((void (*)(id, SEL, id, BOOL, id))fz_origPresent)(self, _cmd, vc, animated, completion);
}
static void fz_dismiss(UIViewController *self, SEL _cmd, BOOL animated, id completion) {
    if (animated) FZSnappyBurst();
    ((void (*)(id, SEL, BOOL, id))fz_origDismiss)(self, _cmd, animated, completion);
}
static void fz_push(UINavigationController *self, SEL _cmd, UIViewController *vc, BOOL animated) {
    if (animated) FZSnappyBurst();
    ((void (*)(id, SEL, id, BOOL))fz_origPush)(self, _cmd, vc, animated);
}
static UIViewController *fz_pop(UINavigationController *self, SEL _cmd, BOOL animated) {
    if (animated) FZSnappyBurst();
    return ((UIViewController *(*)(id, SEL, BOOL))fz_origPop)(self, _cmd, animated);
}
static NSArray *fz_popToRoot(UINavigationController *self, SEL _cmd, BOOL animated) {
    if (animated) FZSnappyBurst();
    return ((NSArray *(*)(id, SEL, BOOL))fz_origPopToRoot)(self, _cmd, animated);
}
// SwiftUI's NavigationStack sets its whole stack on every push and pop.
static void fz_setVCs(UINavigationController *self, SEL _cmd, NSArray *controllers, BOOL animated) {
    if (animated) FZSnappyBurst();
    ((void (*)(id, SEL, id, BOOL))fz_origSetVCs)(self, _cmd, controllers, animated);
}

void FZInstallSnappy(void) {
    // Menus, sheets and the player are presented; pages are pushed (or set, by SwiftUI).
    FZHookInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:), "v@:@B@?", (IMP)fz_present, &fz_origPresent, "snappy.present");
    FZHookInstanceMethod(UIViewController.class, @selector(dismissViewControllerAnimated:completion:), "v@:B@?", (IMP)fz_dismiss, &fz_origDismiss, "snappy.dismiss");
    FZHookInstanceMethod(UINavigationController.class, @selector(pushViewController:animated:), "v@:@B", (IMP)fz_push, &fz_origPush, "snappy.push");
    FZHookInstanceMethod(UINavigationController.class, @selector(popViewControllerAnimated:), "@@:B", (IMP)fz_pop, &fz_origPop, "snappy.pop");
    FZHookInstanceMethod(UINavigationController.class, @selector(popToRootViewControllerAnimated:), "@@:B", (IMP)fz_popToRoot, &fz_origPopToRoot, "snappy.popToRoot");
    FZHookInstanceMethod(UINavigationController.class, @selector(setViewControllers:animated:), "v@:@B", (IMP)fz_setVCs, &fz_origSetVCs, "snappy.setVCs");
    // A window left fast by an older build is put back to normal speed.
    for (NSNotificationName name in @[UIWindowDidBecomeVisibleNotification, UISceneDidActivateNotification, UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *n) { if (sBursts == 0) setSpeed(1); }];
    }
    FZLog("snappy: %@ (transitions only)", [[FZSettings defaults] boolForKey:FZKeySnappy] ? @"on" : @"off");
}
