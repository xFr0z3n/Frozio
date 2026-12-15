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
    UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:duration dampingRatio:presenting ? 0.86 : 1 animations:^{
        clip.frame = end;
        clip.layer.cornerRadius = endRadius;
        view.frame = CGRectOffset(full, -end.origin.x, -end.origin.y);
        if (flyer) {
            flyer.frame = flyerEnd;
            flyer.layer.cornerRadius = flyerRadius;
        }
    }];
    // The player fades in over the first part of opening and out over the last part of closing.
    [animator addAnimations:^{
        [UIView animateKeyframesWithDuration:duration delay:0 options:0 animations:^{
            [UIView addKeyframeWithRelativeStartTime:presenting ? 0 : 0.45 relativeDuration:0.55 animations:^{ view.alpha = presenting ? 1 : 0; }];
            if (miniShown) [UIView addKeyframeWithRelativeStartTime:presenting ? 0 : 0.5 relativeDuration:0.5 animations:^{ mini.alpha = presenting ? 0 : 1; }];
        } completion:nil];
    }];
    [animator addCompletion:^(UIViewAnimatingPosition position) {
        BOOL cancelled = context.transitionWasCancelled;
        FZLog("player transition: %@ done after %.0f ms", presenting ? @"open" : @"close", (CACurrentMediaTime() - began) * 1000);
        [flyer removeFromSuperview];
        playerArt.alpha = 1;
        miniArt.alpha = 1;
        view.alpha = 1;
        BOOL stays = presenting != cancelled;   // the player is on screen afterwards
        if (stays) {
            [container addSubview:view];
            view.frame = full;
        } else {
            [view removeFromSuperview];
        }
        [clip removeFromSuperview];
        if (miniShown) mini.alpha = stays ? 0 : 1;
        [context completeTransition:!cancelled];
        // Behind the open player the mini player isn't needed; it's back once the player has gone.
        if (presenting && miniShown) mini.alpha = 1;
    }];
    // Started a frame later: the player's first frame (its field, the cover video, the lyrics) is heavy, and started in
    // the same commit the grow could run while that frame was still being drawn. The first frame goes out showing the
    // mini bar's shape, and the grow follows.
    [CATransaction flush];
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_main_queue(), ^{ [animator startAnimation]; });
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
