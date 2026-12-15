// FZRPlayerTransition: the player comes up out of the mini player and goes back into it, as YouTube Music's does (the
// user's example of "lightweight, clean and professional", builds 73 and 87): the player slides up from the mini bar
// while its contents fade in, and the cover lifts out of the mini player into its place. Closing, with the ⌄ or a
// swipe down, is the same backwards; a swipe drives it with the finger and the close goes on from where it was let go.
//
// Driven frame by frame (FZRPlayerMorph, a display link setting one progress value): UIKit's animations of this
// transition were cut to ~65 ms on the user's phone (device logs, builds 86 and 87), and a swipe needs the same
// states as the animation anyway. A rounded window growing from the bar (builds 75 to 87) looked too heavy.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/FZRSnappy.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Prefs/FZSettings.h"
#import "Core/FZLog.h"

// What the mini player and the player show, without knowing their classes here.
static UIImageView *imageViewFor(id owner, NSString *selector) {
    SEL sel = NSSelectorFromString(selector);
    if (![owner respondsToSelector:sel]) return nil;
    UIImageView *(*fn)(id, SEL) = (void *)[owner methodForSelector:sel];
    return fn(owner, sel);
}

static CGFloat clamp01(CGFloat x) { return MAX(0, MIN(1, x)); }
static CGFloat smooth(CGFloat from, CGFloat to, CGFloat x) {
    CGFloat t = clamp01((x - from) / (to - from));
    return t * t * (3 - 2 * t);
}
static CGFloat mix(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }
static CGRect mixRect(CGRect a, CGRect b, CGFloat t) {
    return CGRectMake(mix(a.origin.x, b.origin.x, t), mix(a.origin.y, b.origin.y, t), mix(a.size.width, b.size.width, t), mix(a.size.height, b.size.height, t));
}

static char kMorphKey;

@interface FZRPlayerMorph ()
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *mini;
@property (nonatomic, weak) UIImageView *miniArt, *playerArt;
@property (nonatomic, strong) UIImageView *flyer;
@property (nonatomic) CGFloat travel;          // how far down the player goes: its top to the mini bar's top
@property (nonatomic) CGRect artOpen, artClosed;
@property (nonatomic) CGFloat radiusOpen, radiusClosed;
@end

@implementation FZRPlayerMorph {
    CADisplayLink *_link;
    CFTimeInterval _start, _duration;
    CGFloat _from, _to;
    BOOL _easeOut;
    void (^_done)(void);
}

+ (instancetype)morphFor:(UIViewController *)player {
    FZRPlayerMorph *morph = objc_getAssociatedObject(player, &kMorphKey);
    if (morph) return morph;
    morph = [FZRPlayerMorph new];
    UIView *view = player.view;
    UIView *container = view.superview ?: view;
    morph.view = view;
    UIView *mini = FZRPlayerMiniBar();
    BOOL miniShown = mini.window && !mini.hidden;
    morph.mini = miniShown ? mini : nil;
    CGFloat height = container.bounds.size.height;
    CGRect miniFrame = miniShown ? [mini convertRect:mini.bounds toView:container] : CGRectMake(8, height - 150, container.bounds.size.width - 16, 56);
    CGRect full = CGRectMake(0, 0, container.bounds.size.width, height);
    morph.travel = MAX(80, CGRectGetMinY(miniFrame) - CGRectGetMinY(full));
    UIImageView *miniArt = miniShown ? imageViewFor(mini, @"artworkView") : nil;
    UIImageView *playerArt = imageViewFor(player, @"coverView");
    BOOL artShown = playerArt.window && !playerArt.hidden && playerArt.alpha > 0.01 && playerArt.superview.alpha > 0.01;
    if (miniArt.image && artShown) {
        // The player's cover where it is with the player in place (whatever the swipe has done to the view).
        CGAffineTransform transform = view.transform;
        view.transform = CGAffineTransformIdentity;
        morph.artOpen = [playerArt convertRect:playerArt.bounds toView:container];
        view.transform = transform;
        morph.artClosed = [miniArt convertRect:miniArt.bounds toView:container];
        morph.radiusOpen = playerArt.layer.cornerRadius;
        morph.radiusClosed = miniArt.layer.cornerRadius;
        UIImageView *flyer = [[UIImageView alloc] initWithImage:playerArt.image ?: miniArt.image];
        flyer.contentMode = UIViewContentModeScaleAspectFill;
        flyer.clipsToBounds = YES;
        flyer.layer.cornerCurve = kCACornerCurveContinuous;
        [container addSubview:flyer];
        morph.flyer = flyer;
        morph.miniArt = miniArt;
        morph.playerArt = playerArt;
        playerArt.alpha = 0;
        miniArt.alpha = 0;
    }
    objc_setAssociatedObject(player, &kMorphKey, morph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return morph;
}

// 0: the player in place. 1: gone into the mini bar.
- (void)setProgress:(CGFloat)p {
    _progress = p;
    UIView *view = self.view;
    // Opening, the player's background is up well before the cover lands (it trailed behind; the user, build 88).
    // A swipe keeps the player under the finger.
    CGFloat lift = _link && _easeOut ? pow(MAX(0, p), 1.8) : MAX(0, p);
    view.transform = CGAffineTransformMakeTranslation(0, lift * self.travel);
    // The player's contents are gone well before it reaches the bar, and back early when it comes up.
    view.alpha = 1 - smooth(0.05, 0.75, p);
    self.mini.alpha = smooth(0.55, 1, p);
    if (self.flyer) {
        CGFloat t = smooth(0, 1, p);
        self.flyer.frame = mixRect(self.artOpen, self.artClosed, t);
        self.flyer.layer.cornerRadius = mix(self.radiusOpen, self.radiusClosed, t);
    }
}

- (void)animateTo:(CGFloat)target duration:(NSTimeInterval)duration completion:(void (^)(void))done {
    [_link invalidate];
    _link = nil;
    // Snappy: no animation at all, the player is simply there or gone (the user, build 88).
    if ([[FZSettings defaults] boolForKey:FZKeySnappy]) {
        [self setProgress:target];
        if (done) done();
        return;
    }
    _from = _progress;
    _to = target;
    _easeOut = target < _from;
    _duration = MAX(0.05, duration * MAX(0.35, fabs(target - _from)));
    _start = CACurrentMediaTime();
    _done = [done copy];
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    if (@available(iOS 15.0, *)) _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self tick:_link];
}

- (void)tick:(CADisplayLink *)link {
    CGFloat t = clamp01((CACurrentMediaTime() - _start) / _duration);
    // Opening decelerates into place; closing eases in and out.
    CGFloat eased = _easeOut ? 1 - pow(1 - t, 4) : (t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2);
    [self setProgress:mix(_from, _to, eased)];
    if (t < 1) return;
    [_link invalidate];
    _link = nil;
    void (^done)(void) = _done;
    _done = nil;
    if (done) done();
}

- (void)end {
    [_link invalidate];
    _link = nil;
    [self.flyer removeFromSuperview];
    self.playerArt.alpha = 1;
    self.miniArt.alpha = 1;
    self.mini.alpha = 1;
    self.view.alpha = 1;
    self.view.transform = CGAffineTransformIdentity;
}

+ (void)forget:(UIViewController *)player {
    objc_setAssociatedObject(player, &kMorphKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@interface FZRPlayerAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic) BOOL presenting;
@end

@interface FZRPlayerTransitionDelegate : NSObject <UIViewControllerTransitioningDelegate>
@end

@implementation FZRPlayerAnimator

- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    return self.presenting ? 0.32 : 0.26;
}

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *container = context.containerView;
    UIViewController *player = [context viewControllerForKey:self.presenting ? UITransitionContextToViewControllerKey : UITransitionContextFromViewControllerKey];
    UIView *view = player.view;
    BOOL presenting = self.presenting;
    if (presenting) {
        view.frame = [context finalFrameForViewController:player];
        [container addSubview:view];
        [view layoutIfNeeded];
        [FZRPlayerMorph forget:player];
    }
    FZRPlayerMorph *morph = [FZRPlayerMorph morphFor:player];   // a swipe's, when closing after one
    if (presenting) [morph setProgress:1];
    CFTimeInterval began = CACurrentMediaTime();
    FZLog("player transition: %@ from %.2f, cover %d", presenting ? @"open" : @"close", morph.progress, morph.flyer != nil);
    void (^run)(void) = ^{
        [morph animateTo:presenting ? 0 : 1 duration:[self transitionDuration:context] completion:^{
            BOOL cancelled = context.transitionWasCancelled;
            [morph end];
            [FZRPlayerMorph forget:player];
            if (!presenting && !cancelled) [view removeFromSuperview];
            FZLog("player transition: %@ done after %.0f ms", presenting ? @"open" : @"close", (CACurrentMediaTime() - began) * 1000);
            [context completeTransition:!cancelled];
        }];
    };
    if (!presenting || [[FZSettings defaults] boolForKey:FZKeySnappy]) { run(); return; }
    // Opening starts a frame later: the player's first frame (its field, the cover video, the lyrics) is heavy, and
    // the movement would otherwise run while it's still being drawn.
    [CATransaction flush];
    dispatch_async(dispatch_get_main_queue(), ^{ dispatch_async(dispatch_get_main_queue(), run); });
}
@end

@implementation FZRPlayerTransitionDelegate
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented
                                                                  presentingController:(UIViewController *)presenting
                                                                      sourceController:(UIViewController *)source {
    FZRPlayerAnimator *animator = [FZRPlayerAnimator new];
    animator.presenting = YES;
    return animator;
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    return [FZRPlayerAnimator new];
}
@end

id<UIViewControllerTransitioningDelegate> FZRPlayerTransitioning(void) {
    static FZRPlayerTransitionDelegate *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [FZRPlayerTransitionDelegate new]; });
    return shared;
}
