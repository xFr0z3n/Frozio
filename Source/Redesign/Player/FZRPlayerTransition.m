// FZRPlayerTransition: the player grows out of the mini player and shrinks back into it (the user's request, build 73,
// with YouTube Music's player as the example of "lightweight and clean"): the player is revealed through a rounded
// window that grows from the mini bar to the screen as it fades in, while the mini player's cover flies to the player's
// cover. Closing (the ⌄ or a swipe down) runs the same backwards, from wherever the swipe left the player.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Core/FZLog.h"

@interface FZRPlayerAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic) BOOL presenting;
@end

@interface FZRPlayerTransitionDelegate : NSObject <UIViewControllerTransitioningDelegate>
@end

// What the mini player and the player show, without knowing their classes here.
static UIImageView *imageViewFor(id owner, NSString *selector) {
    SEL sel = NSSelectorFromString(selector);
    if (![owner respondsToSelector:sel]) return nil;
    UIImageView *(*fn)(id, SEL) = (void *)[owner methodForSelector:sel];
    return fn(owner, sel);
}

@implementation FZRPlayerAnimator

- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    return self.presenting ? 0.5 : 0.4;
}

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *container = context.containerView;
    UIViewController *player = [context viewControllerForKey:self.presenting ? UITransitionContextToViewControllerKey : UITransitionContextFromViewControllerKey];
    UIView *view = player.view;
    UIView *swiped = !self.presenting && view.superview.tag == FZRPlayerClipTag ? view.superview : nil;
    CGRect full = self.presenting ? [context finalFrameForViewController:player] : swiped ? swiped.superview.bounds : view.frame;
    if (self.presenting) {
        view.frame = full;
        [view layoutIfNeeded];
    }
    UIView *mini = FZRPlayerMiniBar();
    BOOL miniShown = mini.window && !mini.hidden && mini.alpha > 0.01;
    CGFloat width = container.bounds.size.width, height = container.bounds.size.height;
    CGRect small = miniShown ? [mini convertRect:mini.bounds toView:container] : CGRectMake(8, height - 150, width - 16, 56);
    CGFloat miniRadius = miniShown ? mini.layer.cornerRadius ?: 18 : 18;
    CGFloat screenRadius = 44;

    // The reveal: a rounded clip in the container that holds the player, growing from the mini bar to the screen
    // while the player inside stays put. It was a mask view, and UIKit ended a mask's animations after ~60 ms of
    // 500 (device trace, build 86): the player just appeared, and closed like a page (the user, builds 75 to 85).
    // Closing after a swipe goes on from the window the swipe left (FZRPlayer's shrinkTowardMini:).
    CGRect start = self.presenting ? small : full;
    CGFloat startRadius = self.presenting ? miniRadius : 0;
    UIView *clip = swiped;
    if (clip) {
        start = clip.frame;
        startRadius = clip.layer.cornerRadius;
        if (clip.superview != container) [container addSubview:clip];
    } else {
        clip = [UIView new];
        clip.tag = FZRPlayerClipTag;
        clip.clipsToBounds = YES;
        clip.autoresizesSubviews = NO;   // the player keeps its size while the clip changes
        clip.layer.cornerCurve = kCACornerCurveContinuous;
        clip.frame = start;
        clip.layer.cornerRadius = startRadius;
        [container addSubview:clip];
        [clip addSubview:view];
    }
    view.transform = CGAffineTransformIdentity;
    view.frame = CGRectOffset(full, -start.origin.x, -start.origin.y);
    CGRect end = self.presenting ? full : small;
    CGFloat endRadius = self.presenting ? screenRadius : miniRadius;

    // The flying cover: the mini player's picture to the player's, or back.
    UIImageView *miniArt = imageViewFor(mini, @"artworkView");
    UIImageView *playerArt = imageViewFor(player, @"coverView");
    UIImageView *flyer = nil;
    BOOL playerArtShown = playerArt.window && !playerArt.hidden && playerArt.alpha > 0.01 && playerArt.superview.alpha > 0.01;
    CGRect flyerEnd = CGRectZero;
    CGFloat flyerRadius = 0;
    if (miniShown && miniArt.image && playerArtShown) {
        CGRect from = [miniArt convertRect:miniArt.bounds toView:container];
        // Where the player's cover is once the player fills the screen (the clip moves it while it runs).
        CGRect to = CGRectOffset([playerArt convertRect:playerArt.bounds toView:view], full.origin.x, full.origin.y);
        flyer = [[UIImageView alloc] initWithImage:playerArt.image ?: miniArt.image];
        flyer.contentMode = UIViewContentModeScaleAspectFill;
        flyer.clipsToBounds = YES;
        flyer.layer.cornerCurve = kCACornerCurveContinuous;
        flyer.frame = self.presenting ? from : to;
        flyer.layer.cornerRadius = self.presenting ? miniArt.layer.cornerRadius : playerArt.layer.cornerRadius;
        [container addSubview:flyer];
        playerArt.alpha = 0;
        miniArt.alpha = 0;
        flyerEnd = self.presenting ? to : from;
        flyerRadius = self.presenting ? playerArt.layer.cornerRadius : miniArt.layer.cornerRadius;
    }

    view.alpha = self.presenting ? 0 : 1;
    if (miniShown) mini.alpha = self.presenting ? 1 : 0;
    BOOL presenting = self.presenting;
    NSTimeInterval duration = [self transitionDuration:context];
    CFTimeInterval began = CACurrentMediaTime();
    FZLog("player transition: %@ mini %d flyer %d, window speed %.1f", presenting ? @"open" : @"close", miniShown, flyer != nil,
          container.window.layer.speed);
    // Core Animation, not UIKit: every UIKit animation of this transition (property animator, plain or with a
    // spring) was finished by UIKit after ~65 ms of 400-500 on the user's phone (device logs, builds 86 and 87), so
    // the player just appeared and vanished. Explicit layer animations run their full length.
    __block BOOL finished = NO;
    void (^finish)(void) = ^{
        if (finished) return;
        finished = YES;
        BOOL cancelled = context.transitionWasCancelled;
        FZLog("player transition: %@ done after %.0f ms", presenting ? @"open" : @"close", (CACurrentMediaTime() - began) * 1000);
        [flyer removeFromSuperview];
        playerArt.alpha = 1;
        miniArt.alpha = 1;
        view.alpha = 1;
        [view.layer removeAnimationForKey:@"fz.fade"];
        [mini.layer removeAnimationForKey:@"fz.fade"];
        BOOL stays = presenting != cancelled;   // the player is on screen afterwards
        if (stays) {
            [container addSubview:view];
            view.frame = full;
        } else {
            [view removeFromSuperview];
        }
        [clip removeFromSuperview];
        if (miniShown) mini.alpha = 1;   // behind the open player it isn't seen; back once the player has gone
        [context completeTransition:!cancelled];
    };
    CAMediaTimingFunction *curve = presenting ? [CAMediaTimingFunction functionWithControlPoints:0.2 :0.9 :0.25 :1]
                                              : [CAMediaTimingFunction functionWithControlPoints:0.4 :0 :0.2 :1];
    void (^move)(CALayer *, NSString *, id, id) = ^(CALayer *layer, NSString *key, id from, id to) {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:key];
        animation.fromValue = from;
        animation.toValue = to;
        animation.duration = duration;
        animation.timingFunction = curve;
        [layer addAnimation:animation forKey:[@"fz." stringByAppendingString:key]];
    };
    void (^frame)(UIView *, CGRect, CGRect) = ^(UIView *v, CGRect from, CGRect to) {
        v.frame = to;
        move(v.layer, @"position", [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(from), CGRectGetMidY(from))],
             [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(to), CGRectGetMidY(to))]);
        if (!CGSizeEqualToSize(from.size, to.size)) {
            move(v.layer, @"bounds.size", [NSValue valueWithCGSize:from.size], [NSValue valueWithCGSize:to.size]);
        }
    };
    void (^fade)(CALayer *, CGFloat, CGFloat, double, double) = ^(CALayer *layer, CGFloat from, CGFloat to, double start, double length) {
        CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        animation.values = @[@(from), @(from), @(to), @(to)];
        animation.keyTimes = @[@0, @(start), @(start + length), @1];
        animation.duration = duration;
        [layer addAnimation:animation forKey:@"fz.fade"];
    };
    CGRect flyerStart = flyer.frame;
    CGFloat flyerStartRadius = flyer.layer.cornerRadius;
    void (^run)(void) = ^{
        if (finished) return;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [CATransaction setCompletionBlock:finish];
        frame(clip, start, end);
        clip.layer.cornerRadius = endRadius;
        move(clip.layer, @"cornerRadius", @(startRadius), @(endRadius));
        frame(view, CGRectOffset(full, -start.origin.x, -start.origin.y), CGRectOffset(full, -end.origin.x, -end.origin.y));
        if (flyer) {
            frame(flyer, flyerStart, flyerEnd);
            flyer.layer.cornerRadius = flyerRadius;
            move(flyer.layer, @"cornerRadius", @(flyerStartRadius), @(flyerRadius));
        }
        // The player fades in over the first part of opening and out over the last part of closing.
        view.alpha = presenting ? 1 : 0;
        fade(view.layer, presenting ? 0 : 1, presenting ? 1 : 0, presenting ? 0 : 0.45, 0.55);
        if (miniShown) {
            mini.alpha = presenting ? 0 : 1;
            fade(mini.layer, presenting ? 1 : 0, presenting ? 0 : 1, presenting ? 0 : 0.5, 0.5);
        }
        [CATransaction commit];
        // Should the completion never come (the layers taken away), the transition still ends.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((duration + 0.5) * NSEC_PER_SEC)), dispatch_get_main_queue(), finish);
    };
    // Started a frame later: the player's first frame (its field, the cover video, the lyrics) is heavy, and started in
    // the same commit the grow could run while that frame was still being drawn. The first frame goes out showing the
    // mini bar's shape, and the grow follows.
    [CATransaction flush];
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_main_queue(), run);
    });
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
