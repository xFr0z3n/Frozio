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
// Only for what keeps its animation (menus, Frozio's player): 20× for a fifth of a second, so a menu's 0.4 s opening
// is over in 20 ms. Everything else isn't animated at all with Snappy.
static const float kFast = 20;
static const NSTimeInterval kBurst = 0.2;

static NSInteger sBursts;
static BOOL snappy(void);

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
    if (!snappy()) return;
    sBursts++;
    setSpeed(kFast);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBurst * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (--sBursts <= 0) { sBursts = 0; setSpeed(1); }
    });
}

// A window left dimmed with nothing over it: grey bars and a grey tab icon after a menu or sheet closed (the user,
// build 101). UIKit dims the window's views while something is presented and should undim them when it goes; when
// nothing is presented any more and a view is still dimmed, it is set back. Logged, to find what left it so.
static BOOL presentsSomething(UIWindow *window) {
    UIViewController *root = window.rootViewController;
    return root.presentedViewController != nil;
}
static void undimView(UIView *view, NSString *window, NSUInteger depth) {
    if (view.tintAdjustmentMode == UIViewTintAdjustmentModeDimmed) {
        view.tintAdjustmentMode = UIViewTintAdjustmentModeAutomatic;
        FZLog("snappy: undimmed %@ left dimmed in %@ with nothing presented", NSStringFromClass(view.class), window);
    }
    if (depth >= 6) return;
    for (UIView *sub in view.subviews) undimView(sub, window, depth + 1);
}
void FZUndimIfNothingPresented(void) {
    static BOOL scheduled;   // many calls in a moment are one check
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (window.hidden || presentsSomething(window)) continue;
                undimView(window, NSStringFromClass(window.class), 0);
            }
        }
        scheduled = NO;
    });
}

static IMP fz_origPresent, fz_origDismiss, fz_origPush, fz_origPop, fz_origSetVCs, fz_origPopToRoot;

static BOOL snappy(void) { return [[FZSettings defaults] boolForKey:FZKeySnappy]; }

// Snappy is "zero animation" (the user, build 98: albums still slid in): pages, sheets and alerts are shown and taken
// away without animating. Two keep theirs, sped up instead: Frozio's player (it is instant with Snappy itself, and
// sets its views up around its own transition), and UIKit's menus, whose animation UIKit drives.
static BOOL keepsAnimation(UIViewController *vc) {
    NSString *name = NSStringFromClass(vc.class);
    return [name hasPrefix:@"FZR"] || [name containsString:@"ContextMenu"] || [name containsString:@"_UIMenu"];
}

static void fz_present(UIViewController *self, SEL _cmd, UIViewController *vc, BOOL animated, id completion) {
    if (animated && snappy()) {
        if (keepsAnimation(vc)) FZSnappyBurst(); else animated = NO;
    }
    ((void (*)(id, SEL, id, BOOL, id))fz_origPresent)(self, _cmd, vc, animated, completion);
}
static void fz_dismiss(UIViewController *self, SEL _cmd, BOOL animated, id completion) {
    if (animated && snappy()) {
        UIViewController *leaving = self.presentedViewController ?: self;
        if (keepsAnimation(leaving)) FZSnappyBurst(); else animated = NO;
    }
    ((void (*)(id, SEL, BOOL, id))fz_origDismiss)(self, _cmd, animated, completion);
    FZUndimIfNothingPresented();
}
static void fz_push(UINavigationController *self, SEL _cmd, UIViewController *vc, BOOL animated) {
    if (snappy()) animated = NO;
    ((void (*)(id, SEL, id, BOOL))fz_origPush)(self, _cmd, vc, animated);
}
static UIViewController *fz_pop(UINavigationController *self, SEL _cmd, BOOL animated) {
    if (snappy()) animated = NO;
    return ((UIViewController *(*)(id, SEL, BOOL))fz_origPop)(self, _cmd, animated);
}
static NSArray *fz_popToRoot(UINavigationController *self, SEL _cmd, BOOL animated) {
    if (snappy()) animated = NO;
    return ((NSArray *(*)(id, SEL, BOOL))fz_origPopToRoot)(self, _cmd, animated);
}
// SwiftUI's NavigationStack sets its whole stack on every push and pop.
static void fz_setVCs(UINavigationController *self, SEL _cmd, NSArray *controllers, BOOL animated) {
    if (snappy()) animated = NO;
    ((void (*)(id, SEL, id, BOOL))fz_origSetVCs)(self, _cmd, controllers, animated);
}

// UIKit's menus open and close inside UIContextMenuInteraction, not through presenting.
static IMP fz_origMenuBegin, fz_origMenuDismiss, fz_origMenuEnded;
static void fz_menuBegin(id self, SEL _cmd, id configuration) {
    FZSnappyBurst();
    ((void (*)(id, SEL, id))fz_origMenuBegin)(self, _cmd, configuration);
}
static void fz_menuDismiss(id self, SEL _cmd) {
    FZSnappyBurst();
    ((void (*)(id, SEL))fz_origMenuDismiss)(self, _cmd);
}
static void fz_menuEnded(id self, SEL _cmd, id interaction, id presentation, NSUInteger reason) {
    FZSnappyBurst();
    ((void (*)(id, SEL, id, id, NSUInteger))fz_origMenuEnded)(self, _cmd, interaction, presentation, reason);
    FZUndimIfNothingPresented();
}

void FZInstallSnappy(void) {
    FZHookInstanceMethod(UIContextMenuInteraction.class, NSSelectorFromString(@"_willBeginWithConfiguration:"), "v@:@", (IMP)fz_menuBegin, &fz_origMenuBegin, "snappy.menuBegin");
    FZHookInstanceMethod(UIContextMenuInteraction.class, @selector(dismissMenu), "v@:", (IMP)fz_menuDismiss, &fz_origMenuDismiss, "snappy.menuDismiss");
    FZHookInstanceMethod(UIContextMenuInteraction.class, NSSelectorFromString(@"_clickPresentationInteractionEnded:forPresentation:reason:"), "v@:@@Q", (IMP)fz_menuEnded, &fz_origMenuEnded, "snappy.menuEnded");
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
                                                    usingBlock:^(NSNotification *n) { if (sBursts == 0) setSpeed(1); FZUndimIfNothingPresented(); }];
    }
    FZLog("snappy: %@ (pages and sheets unanimated, menus sped up)", [[FZSettings defaults] boolForKey:FZKeySnappy] ? @"on" : @"off");
}
