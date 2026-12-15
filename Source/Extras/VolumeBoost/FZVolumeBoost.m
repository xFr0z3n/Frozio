// From VolumeBoostYT 1.3.3 (github.com/xFr0z3n/VolumeBoostYT @ 2915530, fork of irum0320/VolumeBoostYT), MIT License,
// Copyright (c) 2024 vasirakcalgux; see docs/LICENSES.md. Tweak.x and PlaybackPersistence.x, changed for Frozio:
// - Logos hooks written as Frozio's runtime hooks (FZHook), installed by FZInstallVolumeBoost.
// - YouTube's settings screen left out; the settings live in Frozio's (Extras → Volume Boost), read from FZSettings.
// - Off until switched on in Frozio (VolumeBoostYT is on as installed).
// - The volume a player was asked for is kept and boosted, instead of every player being set to 1 first: NaviMus may
//   set its players' volume itself (its crossfade has two players), and that must survive the boost.
// - The edge hint in Frozio's accent.
#import <AVFoundation/AVFoundation.h>
#import <CoreMotion/CoreMotion.h>
#import <UIKit/UIKit.h>
#import <math.h>
#import <objc/runtime.h>
#import "Extras/VolumeBoost/FZVolumeBoost.h"
#import "Extras/VolumeBoost/FZVolumeBoostHUD.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Prefs/FZSettings.h"
#import "Core/FZHook.h"
#import "Core/FZLog.h"

NSString *const FZKeyVolumeBoost = @"fz.volumeBoost";
NSString *const FZKeyVolumeBoostGesture = @"fz.volumeBoost.gesture";
NSString *const FZKeyVolumeBoostShake = @"fz.volumeBoost.shakeSensitivity";
NSString *const FZKeyVolumeBoostRemember = @"fz.volumeBoost.remember";
NSString *const FZKeyVolumeBoostHaptics = @"fz.volumeBoost.haptics";
NSString *const FZKeyVolumeBoostLevel = @"fz.volumeBoost.level";
static NSString *const kRightSideTipSeenKey = @"fz.volumeBoost.tipSeen";

typedef NS_ENUM(NSInteger, VBGestureMethod) {
  VBGestureMethodRightSide = 0,
  VBGestureMethodShake = 1,
};

static BOOL cachedVolumeBoostEnabled = NO;
static BOOL cachedRememberVolumeEnabled = YES;
static BOOL cachedHapticFeedbackEnabled = YES;
static VBGestureMethod cachedGestureMethod = VBGestureMethodRightSide;
static float cachedShakeSensitivity = 0.5f;
static float currentVolumeMultiplier = 1.0f;
static float cachedAudioMultiplier = 1.0f;

static NSHashTable *activeRenderers = nil;
static dispatch_once_t activeRenderersOnce;
static char kRendererRegisteredKey;
static char kRequestedVolumeKey;
static char kVolumeGestureRecognizerKey;
static char kVolumeGestureHandlerKey;
static char kRightSideHintKey;

static CMMotionManager *shakeMotionManager = nil;
static NSTimeInterval shakeLastPeakTime = 0.0;
static NSTimeInterval shakeLastTriggerTime = 0.0;
static CMAcceleration shakeLastPeakAcceleration = {0.0, 0.0, 0.0};

// The volume the app last asked this player for (1 until it asks).
static float VBRequestedVolume(id renderer) {
  NSNumber *asked = objc_getAssociatedObject(renderer, &kRequestedVolumeKey);
  return asked ? asked.floatValue : 1.0f;
}

static inline float ClampVolumeMultiplier(float multiplier) {
  if (multiplier < 0.0f)
    return 0.0f;
  if (multiplier > 20.0f)
    return 20.0f;
  return multiplier;
}

static inline float CalculateAudioMultiplier(float multiplier) {
  if (multiplier <= 1.0f)
    return multiplier;
  return powf(200.0f, (multiplier - 1.0f) / 19.0f);
}

static BOOL VBGestureMethodAllowsRightSide(void) {
  return cachedGestureMethod == VBGestureMethodRightSide;
}

static BOOL VBGestureMethodAllowsShake(void) {
  return cachedGestureMethod == VBGestureMethodShake;
}



static void LoadPreferences(void) {
  NSUserDefaults *defaults = [FZSettings defaults];
  cachedVolumeBoostEnabled = [defaults boolForKey:FZKeyVolumeBoost];
  cachedRememberVolumeEnabled = [defaults objectForKey:FZKeyVolumeBoostRemember] ? [defaults boolForKey:FZKeyVolumeBoostRemember] : YES;
  cachedHapticFeedbackEnabled = [defaults objectForKey:FZKeyVolumeBoostHaptics] ? [defaults boolForKey:FZKeyVolumeBoostHaptics] : YES;
  cachedGestureMethod = [defaults integerForKey:FZKeyVolumeBoostGesture] == VBGestureMethodShake ? VBGestureMethodShake : VBGestureMethodRightSide;
  cachedShakeSensitivity = [defaults objectForKey:FZKeyVolumeBoostShake] ? fminf(1.0f, fmaxf(0.0f, [defaults floatForKey:FZKeyVolumeBoostShake])) : 0.5f;
  float level = 1.0f;
  if (cachedVolumeBoostEnabled && cachedRememberVolumeEnabled && [defaults objectForKey:FZKeyVolumeBoostLevel])
    level = ClampVolumeMultiplier([defaults floatForKey:FZKeyVolumeBoostLevel]);
  currentVolumeMultiplier = cachedVolumeBoostEnabled ? level : 1.0f;
  cachedAudioMultiplier = CalculateAudioMultiplier(currentVolumeMultiplier);
}

BOOL VBIsEnabled(void) {
  return cachedVolumeBoostEnabled;
}

static inline BOOL IsVolumeBoostYTEnabled(void) {
  return cachedVolumeBoostEnabled;
}

static void VBPerformHapticFeedback(void) {
  if (!cachedHapticFeedbackEnabled)
    return;

  UIImpactFeedbackGenerator *generator =
      [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
  [generator prepare];
  [generator impactOccurred];
}

static inline NSHashTable *RendererTable(void) {
  dispatch_once(&activeRenderersOnce, ^{
    activeRenderers = [NSHashTable weakObjectsHashTable];
  });
  return activeRenderers;
}

void VBRegisterRenderer(id renderer) {
  if (!renderer)
    return;

  if (objc_getAssociatedObject(renderer, &kRendererRegisteredKey))
    return;

  objc_setAssociatedObject(renderer, &kRendererRegisteredKey, @YES,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);

  NSHashTable *table = RendererTable();
  @synchronized(table) {
    [table addObject:renderer];
  }
}

void VBApplyBaseVolume(id renderer) {
  if (!renderer || ![renderer respondsToSelector:@selector(setVolume:)])
    return;

  VBRegisterRenderer(renderer);
  [renderer setVolume:VBRequestedVolume(renderer)];
}

void VBReapplyTrackedRenderers(void) {
  NSHashTable *table = RendererTable();
  NSArray *snapshot = nil;

  @synchronized(table) {
    if (table.count == 0)
      return;
    snapshot = [table allObjects];
  }

  for (id renderer in snapshot) {
    if ([renderer respondsToSelector:@selector(setVolume:)])
      [renderer setVolume:VBRequestedVolume(renderer)];
  }
}

static inline float GetCustomVolumeMultiplier(void) {
  return currentVolumeMultiplier;
}

static inline float GetLogarithmicAudioMultiplier(void) {
  return cachedAudioMultiplier;
}

static void PersistCurrentVolumeIfNeeded(void) {
  if (!cachedRememberVolumeEnabled)
    return;

  [[FZSettings defaults] setFloat:currentVolumeMultiplier forKey:FZKeyVolumeBoostLevel];
}

static BOOL SetCustomVolumeMultiplier(float multiplier) {
  multiplier = ClampVolumeMultiplier(multiplier);

  if (fabsf(multiplier - currentVolumeMultiplier) < 0.0001f)
    return NO;

  currentVolumeMultiplier = multiplier;
  cachedAudioMultiplier = CalculateAudioMultiplier(multiplier);
  VBReapplyTrackedRenderers();
  return YES;
}





static void VBShowShakeControl(void) {
  if (!IsVolumeBoostYTEnabled() || !VBGestureMethodAllowsShake())
    return;

  if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive)
    return;

  dispatch_async(dispatch_get_main_queue(), ^{
    if (!IsVolumeBoostYTEnabled() || !VBGestureMethodAllowsShake())
      return;

    FZVolumeBoostHUD *hud = [FZVolumeBoostHUD sharedHUD];
    if ([hud isPresentedOrTransitioning])
      return;

    [hud showInteractiveWithValue:GetCustomVolumeMultiplier()
                      changeBlock:^(float value) {
                        if (SetCustomVolumeMultiplier(value))
                          PersistCurrentVolumeIfNeeded();
                      }];
  });
}

static void VBStopShakeDetector(void) {
  if (shakeMotionManager.deviceMotionActive)
    [shakeMotionManager stopDeviceMotionUpdates];

  shakeLastPeakTime = 0.0;
  shakeLastTriggerTime = 0.0;
  shakeLastPeakAcceleration = (CMAcceleration){0.0, 0.0, 0.0};
}

static void VBConfigureShakeDetector(void) {
  if (!IsVolumeBoostYTEnabled() || !VBGestureMethodAllowsShake()) {
    VBStopShakeDetector();
    return;
  }

  if (!shakeMotionManager)
    shakeMotionManager = [[CMMotionManager alloc] init];

  if (!shakeMotionManager.deviceMotionAvailable ||
      shakeMotionManager.deviceMotionActive) {
    return;
  }

  shakeMotionManager.deviceMotionUpdateInterval = 1.0 / 25.0;
  shakeLastPeakTime = 0.0;
  shakeLastTriggerTime = 0.0;
  shakeLastPeakAcceleration = (CMAcceleration){0.0, 0.0, 0.0};

  [shakeMotionManager
      startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue]
                          withHandler:^(CMDeviceMotion *motion, NSError *error) {
                            (void)error;

                            if (!motion || !IsVolumeBoostYTEnabled() ||
                                !VBGestureMethodAllowsShake())
                              return;

                            CMAcceleration a = motion.userAcceleration;
                            double magnitude =
                                sqrt(a.x * a.x + a.y * a.y + a.z * a.z);
                            double sensitivity = cachedShakeSensitivity;
                            double threshold = 2.35 - sensitivity * 1.30;

                            if (magnitude < threshold)
                              return;

                            NSTimeInterval now =
                                [NSProcessInfo processInfo].systemUptime;

                            if (now - shakeLastTriggerTime < 1.20)
                              return;

                            if (shakeLastPeakTime > 0.0) {
                              NSTimeInterval gap = now - shakeLastPeakTime;
                              double dot =
                                  a.x * shakeLastPeakAcceleration.x +
                                  a.y * shakeLastPeakAcceleration.y +
                                  a.z * shakeLastPeakAcceleration.z;
                              double reversalGate =
                                  -0.18 * threshold * threshold;

                              if (gap >= 0.055 && gap <= 0.46 &&
                                  dot <= reversalGate) {
                                shakeLastTriggerTime = now;
                                shakeLastPeakTime = 0.0;
                                shakeLastPeakAcceleration =
                                    (CMAcceleration){0.0, 0.0, 0.0};
                                VBPerformHapticFeedback();
                                VBShowShakeControl();
                                return;
                              }
                            }

                            shakeLastPeakTime = now;
                            shakeLastPeakAcceleration = a;
                          }];
}

static CGRect VBRightSideActivationRect(UIWindow *window) {
  if (!window)
    return CGRectZero;

  CGFloat width = CGRectGetWidth(window.bounds);
  CGFloat height = CGRectGetHeight(window.bounds);
  CGFloat bandHeight = MIN(320.0f, MAX(220.0f, height * 0.34f));

  if (width > height)
    bandHeight = MIN(220.0f, MAX(150.0f, height * 0.50f));

  CGFloat centerY = height * 0.52f;
  CGFloat y = centerY - bandHeight * 0.5f;
  y = MAX(window.safeAreaInsets.top + 8.0f, y);
  y = MIN(y, height - window.safeAreaInsets.bottom - bandHeight - 8.0f);

  return CGRectMake(MAX(0.0f, width - 34.0f), y, 34.0f, bandHeight);
}

static void VBHideRightSideHint(UIWindow *window) {
  if (!window)
    return;

  UIView *hint = objc_getAssociatedObject(window, &kRightSideHintKey);
  if (!hint)
    return;

  objc_setAssociatedObject(window, &kRightSideHintKey, nil,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);

  [UIView animateWithDuration:0.20
                   animations:^{
                     hint.alpha = 0.0f;
                   }
                   completion:^(BOOL finished) {
                     (void)finished;
                     [hint removeFromSuperview];
                   }];
}

static void VBJumpRightSideHint(UIWindow *window, UIView *hint) {
  if (!window || !hint || hint.superview != window)
    return;

  [UIView animateWithDuration:0.20
                        delay:0.0
       usingSpringWithDamping:0.58
        initialSpringVelocity:0.2
                      options:UIViewAnimationOptionBeginFromCurrentState |
                              UIViewAnimationOptionAllowUserInteraction
                   animations:^{
                     hint.transform =
                         CGAffineTransformMakeTranslation(-11.0f, 0.0f);
                   }
                   completion:^(BOOL finished) {
                     if (!finished || hint.superview != window)
                       return;

                     [UIView animateWithDuration:0.24
                                           delay:0.03
                          usingSpringWithDamping:0.72
                           initialSpringVelocity:0.1
                                         options:UIViewAnimationOptionBeginFromCurrentState |
                                                 UIViewAnimationOptionAllowUserInteraction
                                      animations:^{
                                        hint.transform =
                                            CGAffineTransformIdentity;
                                      }
                                      completion:nil];
                   }];
}

static void VBShowRightSideHintIfNeeded(UIWindow *window) {
  if (!window || window.screen != [UIScreen mainScreen] ||
      window.windowLevel != UIWindowLevelNormal || !window.isKeyWindow ||
      !IsVolumeBoostYTEnabled() || !VBGestureMethodAllowsRightSide()) {
    return;
  }

  NSUserDefaults *defaults = [FZSettings defaults];
  if ([defaults boolForKey:kRightSideTipSeenKey])
    return;

  [defaults setBool:YES forKey:kRightSideTipSeenKey];

  CGRect activationRect = VBRightSideActivationRect(window);
  CGFloat pillHeight = 58.0f;
  UIView *hint = [[UIView alloc]
      initWithFrame:CGRectMake(CGRectGetWidth(window.bounds) - 7.0f,
                               CGRectGetMidY(activationRect) -
                                   pillHeight * 0.5f,
                               5.0f, pillHeight)];
  hint.userInteractionEnabled = NO;
  hint.backgroundColor = FZRAccent();
  hint.layer.cornerRadius = 2.5f;
  hint.layer.shadowColor = FZRAccent().CGColor;
  hint.layer.shadowOpacity = 0.38f;
  hint.layer.shadowRadius = 7.0f;
  hint.layer.shadowOffset = CGSizeZero;
  hint.alpha = 0.0f;

  objc_setAssociatedObject(window, &kRightSideHintKey, hint,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [window addSubview:hint];
  [window bringSubviewToFront:hint];

  [UIView animateWithDuration:0.25
                   animations:^{
                     hint.alpha = 0.92f;
                   }];

  NSArray<NSNumber *> *delays = @[ @0.7, @2.8, @5.1, @7.5 ];
  for (NSNumber *delay in delays) {
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{
          if (objc_getAssociatedObject(window, &kRightSideHintKey) == hint)
            VBJumpRightSideHint(window, hint);
        });
  }

  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                               (int64_t)(10.0 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
                   if (objc_getAssociatedObject(window, &kRightSideHintKey) ==
                       hint) {
                     VBHideRightSideHint(window);
                   }
                 });
}

@interface VBVolumeGestureHandler : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIWindow *window;
@end

@implementation VBVolumeGestureHandler

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
       shouldReceiveTouch:(UITouch *)touch {
  (void)gestureRecognizer;

  UIWindow *window = self.window;
  if (!window || !IsVolumeBoostYTEnabled() ||
      !VBGestureMethodAllowsRightSide()) {
    return NO;
  }

  if (window.screen != [UIScreen mainScreen] ||
      window.windowLevel != UIWindowLevelNormal) {
    return NO;
  }

  CGPoint location = [touch locationInView:window];
  if (!CGRectContainsPoint(VBRightSideActivationRect(window), location))
    return NO;

  UIView *view = touch.view;
  for (UIView *candidate = view; candidate && candidate != window;
       candidate = candidate.superview) {
    if ([candidate isKindOfClass:[UITextField class]] ||
        [candidate isKindOfClass:[UITextView class]] ||
        [candidate isKindOfClass:[UISlider class]]) {
      return NO;
    }
    // Never steal touches from seek bars (NaviMus's and Frozio's scrubbers)
    NSString *name = NSStringFromClass([candidate class]);
    for (NSString *key in @[ @"Scrubber", @"Slider", @"ProgressBar", @"Seek" ]) {
      if ([name rangeOfString:key options:NSCaseInsensitiveSearch].location !=
          NSNotFound)
        return NO;
    }
  }

  return YES;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
  if (![gestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]])
    return YES;

  UIPanGestureRecognizer *pan =
      (UIPanGestureRecognizer *)gestureRecognizer;
  CGPoint velocity = [pan velocityInView:self.window];

  if (velocity.x >= -35.0f)
    return NO;

  return fabs(velocity.x) > fabs(velocity.y) * 1.10f;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:
        (UIGestureRecognizer *)otherGestureRecognizer {
  (void)gestureRecognizer;
  (void)otherGestureRecognizer;
  return NO;
}

- (void)handleRightSidePan:(UIPanGestureRecognizer *)pan {
  if (pan.state != UIGestureRecognizerStateBegan)
    return;

  UIWindow *window = self.window;
  if (!window)
    return;

  VBHideRightSideHint(window);
  VBPerformHapticFeedback();

  [[FZVolumeBoostHUD sharedHUD]
      toggleInteractiveWithValue:GetCustomVolumeMultiplier()
                     changeBlock:^(float value) {
                       if (SetCustomVolumeMultiplier(value))
                         PersistCurrentVolumeIfNeeded();
                     }];
}

@end

static void VBEnsureVolumeGestureRecognizer(UIWindow *window) {
  if (!window || window.screen != [UIScreen mainScreen])
    return;

  if (objc_getAssociatedObject(window, &kVolumeGestureRecognizerKey))
    return;

  VBVolumeGestureHandler *handler = [[VBVolumeGestureHandler alloc] init];
  handler.window = window;

  UIPanGestureRecognizer *pan =
      [[UIPanGestureRecognizer alloc] initWithTarget:handler
                                             action:@selector(handleRightSidePan:)];
  pan.delegate = handler;
  pan.cancelsTouchesInView = YES;
  pan.delaysTouchesBegan = NO;
  pan.delaysTouchesEnded = NO;
  pan.minimumNumberOfTouches = 1;
  pan.maximumNumberOfTouches = 1;

  objc_setAssociatedObject(window, &kVolumeGestureHandlerKey, handler,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(window, &kVolumeGestureRecognizerKey, pan,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [window addGestureRecognizer:pan];
}

static void VBScheduleRightSideHint(UIWindow *window) {
  if (!window)
    return;

  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                               (int64_t)(0.65 * NSEC_PER_SEC)),
                 dispatch_get_main_queue(), ^{
                   VBShowRightSideHintIfNeeded(window);
                 });
}

static BOOL repairBurstActive = NO;
static BOOL repairBurstNeedsTail = NO;
static CFAbsoluteTime repairBurstStartTime = 0.0;

static const NSTimeInterval kEarlyRepairDelay = 0.06;
static const NSTimeInterval kMidRepairDelay = 0.22;
static const NSTimeInterval kFinalRepairDelay = 0.60;

static void StartRepairBurstOnMain(void);

static inline void ResetRepairBurstState(void) {
  repairBurstActive = NO;
  repairBurstNeedsTail = NO;
  repairBurstStartTime = 0.0;
}

static inline void ScheduleTrackedReapply(NSTimeInterval delay) {
  dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
      dispatch_get_main_queue(), ^{
        if (VBIsEnabled()) {
          VBReapplyTrackedRenderers();
        }
      });
}

static void FinishRepairBurstOnMain(void) {
  if (VBIsEnabled()) {
    VBReapplyTrackedRenderers();
  }

  BOOL needsTail = repairBurstNeedsTail && VBIsEnabled();
  ResetRepairBurstState();

  if (needsTail) {
    StartRepairBurstOnMain();
  }
}

static void StartRepairBurstOnMain(void) {
  if (!VBIsEnabled()) {
    ResetRepairBurstState();
    return;
  }

  if (repairBurstActive) {
    if ((CFAbsoluteTimeGetCurrent() - repairBurstStartTime) >=
        kMidRepairDelay) {
      repairBurstNeedsTail = YES;
    }
    return;
  }

  repairBurstActive = YES;
  repairBurstNeedsTail = NO;
  repairBurstStartTime = CFAbsoluteTimeGetCurrent();

  ScheduleTrackedReapply(kEarlyRepairDelay);
  ScheduleTrackedReapply(kMidRepairDelay);
  dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW,
                    (int64_t)(kFinalRepairDelay * NSEC_PER_SEC)),
      dispatch_get_main_queue(), ^{
        FinishRepairBurstOnMain();
      });
}

static void RequestRepair(id renderer) {
  if (!VBIsEnabled())
    return;

  __weak id weakRenderer = renderer;

  void (^work)(void) = ^{
    if (!VBIsEnabled())
      return;

    id strongRenderer = weakRenderer;
    if (strongRenderer) {
      VBApplyBaseVolume(strongRenderer);
    }
    StartRepairBurstOnMain();
  };

  if ([NSThread isMainThread]) {
    work();
  } else {
    dispatch_async(dispatch_get_main_queue(), work);
  }
}

static inline id TrackRenderer(id renderer) {
  if (renderer) {
    VBRegisterRenderer(renderer);
    RequestRepair(renderer);
  }
  return renderer;
}

#pragma mark - hooks (Tweak.x's and PlaybackPersistence.x's)

static IMP o_playerSetVolume, o_nodeSetVolume, o_audioSetVolume, o_rendererSetVolume;
static void boosted(IMP orig, id self, SEL _cmd, float volume) {
  objc_setAssociatedObject(self, &kRequestedVolumeKey, @(volume), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if (IsVolumeBoostYTEnabled())
    volume *= GetLogarithmicAudioMultiplier();
  ((void (*)(id, SEL, float))orig)(self, _cmd, volume);
}
static void h_playerSetVolume(id self, SEL _cmd, float v) { boosted(o_playerSetVolume, self, _cmd, v); }
static void h_nodeSetVolume(id self, SEL _cmd, float v) { boosted(o_nodeSetVolume, self, _cmd, v); }
static void h_audioSetVolume(id self, SEL _cmd, float v) { boosted(o_audioSetVolume, self, _cmd, v); }
static void h_rendererSetVolume(id self, SEL _cmd, float v) { boosted(o_rendererSetVolume, self, _cmd, v); }

static IMP o_playerInit, o_playerInitItem, o_playerInitURL, o_playerPlay, o_playerSetRate, o_playerPlayAtRate, o_playerReplace;
static IMP o_itemInitURL, o_itemInitAsset, o_itemInitAssetKeys, o_rendererInit, o_nodeInit, o_audioInitURL, o_audioInitData;

static id h_playerInit(id self, SEL _cmd) { return TrackRenderer(((id (*)(id, SEL))o_playerInit)(self, _cmd)); }
static id h_playerInitItem(id self, SEL _cmd, id item) { return TrackRenderer(((id (*)(id, SEL, id))o_playerInitItem)(self, _cmd, item)); }
static id h_playerInitURL(id self, SEL _cmd, id url) { return TrackRenderer(((id (*)(id, SEL, id))o_playerInitURL)(self, _cmd, url)); }
static void h_playerPlay(id self, SEL _cmd) { ((void (*)(id, SEL))o_playerPlay)(self, _cmd); RequestRepair(self); }
static void h_playerSetRate(id self, SEL _cmd, float rate) {
  ((void (*)(id, SEL, float))o_playerSetRate)(self, _cmd, rate);
  if (rate > 0.0f) RequestRepair(self);
}
static void h_playerPlayAtRate(id self, SEL _cmd, float rate) { ((void (*)(id, SEL, float))o_playerPlayAtRate)(self, _cmd, rate); RequestRepair(self); }
static void h_playerReplace(id self, SEL _cmd, id item) { ((void (*)(id, SEL, id))o_playerReplace)(self, _cmd, item); RequestRepair(self); }
static id h_itemInitURL(id self, SEL _cmd, id url) { id o = ((id (*)(id, SEL, id))o_itemInitURL)(self, _cmd, url); RequestRepair(nil); return o; }
static id h_itemInitAsset(id self, SEL _cmd, id asset) { id o = ((id (*)(id, SEL, id))o_itemInitAsset)(self, _cmd, asset); RequestRepair(nil); return o; }
static id h_itemInitAssetKeys(id self, SEL _cmd, id asset, id keys) { id o = ((id (*)(id, SEL, id, id))o_itemInitAssetKeys)(self, _cmd, asset, keys); RequestRepair(nil); return o; }
static id h_rendererInit(id self, SEL _cmd) { return TrackRenderer(((id (*)(id, SEL))o_rendererInit)(self, _cmd)); }
static id h_nodeInit(id self, SEL _cmd) { return TrackRenderer(((id (*)(id, SEL))o_nodeInit)(self, _cmd)); }
static id h_audioInitURL(id self, SEL _cmd, id url, NSError **error) { return TrackRenderer(((id (*)(id, SEL, id, NSError **))o_audioInitURL)(self, _cmd, url, error)); }
static id h_audioInitData(id self, SEL _cmd, id data, NSError **error) { return TrackRenderer(((id (*)(id, SEL, id, NSError **))o_audioInitData)(self, _cmd, data, error)); }

static IMP o_windowSendEvent, o_windowMakeKey, o_windowBecomeKey;
static void h_windowSendEvent(UIWindow *self, SEL _cmd, UIEvent *event) {
  if (IsVolumeBoostYTEnabled() && self.screen == [UIScreen mainScreen]) {
    VBEnsureVolumeGestureRecognizer(self);
    VBShowRightSideHintIfNeeded(self);
  }
  ((void (*)(id, SEL, id))o_windowSendEvent)(self, _cmd, event);
}
static void h_windowMakeKey(UIWindow *self, SEL _cmd) {
  ((void (*)(id, SEL))o_windowMakeKey)(self, _cmd);
  if (!IsVolumeBoostYTEnabled()) return;
  VBEnsureVolumeGestureRecognizer(self);
  VBScheduleRightSideHint(self);
}
static void h_windowBecomeKey(UIWindow *self, SEL _cmd) {
  ((void (*)(id, SEL))o_windowBecomeKey)(self, _cmd);
  if (!IsVolumeBoostYTEnabled()) return;
  VBEnsureVolumeGestureRecognizer(self);
  VBScheduleRightSideHint(self);
}

#pragma mark - Frozio

void FZVolumeBoostSettingsChanged(void) {
  BOOL was = cachedVolumeBoostEnabled;
  LoadPreferences();
  // Back to the volume each player was asked for, boosted or not.
  NSHashTable *table = RendererTable();
  NSArray *snapshot;
  @synchronized(table) { snapshot = table.allObjects; }
  for (id renderer in snapshot)
    if ([renderer respondsToSelector:@selector(setVolume:)]) [renderer setVolume:VBRequestedVolume(renderer)];
  VBConfigureShakeDetector();
  if (was && !cachedVolumeBoostEnabled) [[FZVolumeBoostHUD sharedHUD] hide];
  FZLog("volume boost: %@, %.0f%%, %@", cachedVolumeBoostEnabled ? @"on" : @"off", currentVolumeMultiplier * 100,
        cachedGestureMethod == VBGestureMethodShake ? @"shake" : @"right side");
}

void FZVolumeBoostShowControl(void) {
  if (!IsVolumeBoostYTEnabled()) return;
  [[FZVolumeBoostHUD sharedHUD] showInteractiveWithValue:GetCustomVolumeMultiplier()
                                             changeBlock:^(float value) {
                                               if (SetCustomVolumeMultiplier(value)) PersistCurrentVolumeIfNeeded();
                                             }];
}

float FZVolumeBoostLevel(void) { return currentVolumeMultiplier; }
void FZVolumeBoostSetLevel(float level) {
  if (SetCustomVolumeMultiplier(level)) PersistCurrentVolumeIfNeeded();
}

void FZInstallVolumeBoost(void) {
  LoadPreferences();
  // Installed either way, each checks the switch: turning it on needs no restart. Off, they pass every call through.
  FZHookInstanceMethod(AVPlayer.class, @selector(setVolume:), "v@:f", (IMP)h_playerSetVolume, &o_playerSetVolume, "vb.playerVolume");
  FZHookInstanceMethod(AVAudioPlayerNode.class, @selector(setVolume:), "v@:f", (IMP)h_nodeSetVolume, &o_nodeSetVolume, "vb.nodeVolume");
  FZHookInstanceMethod(AVAudioPlayer.class, @selector(setVolume:), "v@:f", (IMP)h_audioSetVolume, &o_audioSetVolume, "vb.audioVolume");
  FZHookInstanceMethod(AVSampleBufferAudioRenderer.class, @selector(setVolume:), "v@:f", (IMP)h_rendererSetVolume, &o_rendererSetVolume, "vb.rendererVolume");
  FZHookInstanceMethod(AVPlayer.class, @selector(init), "@@:", (IMP)h_playerInit, &o_playerInit, "vb.playerInit");
  FZHookInstanceMethod(AVPlayer.class, @selector(initWithPlayerItem:), "@@:@", (IMP)h_playerInitItem, &o_playerInitItem, "vb.playerInitItem");
  FZHookInstanceMethod(AVPlayer.class, @selector(initWithURL:), "@@:@", (IMP)h_playerInitURL, &o_playerInitURL, "vb.playerInitURL");
  FZHookInstanceMethod(AVPlayer.class, @selector(play), "v@:", (IMP)h_playerPlay, &o_playerPlay, "vb.play");
  FZHookInstanceMethod(AVPlayer.class, @selector(setRate:), "v@:f", (IMP)h_playerSetRate, &o_playerSetRate, "vb.rate");
  FZHookInstanceMethod(AVPlayer.class, @selector(playImmediatelyAtRate:), "v@:f", (IMP)h_playerPlayAtRate, &o_playerPlayAtRate, "vb.playAtRate");
  FZHookInstanceMethod(AVPlayer.class, @selector(replaceCurrentItemWithPlayerItem:), "v@:@", (IMP)h_playerReplace, &o_playerReplace, "vb.replace");
  FZHookInstanceMethod(AVPlayerItem.class, @selector(initWithURL:), "@@:@", (IMP)h_itemInitURL, &o_itemInitURL, "vb.itemURL");
  FZHookInstanceMethod(AVPlayerItem.class, @selector(initWithAsset:), "@@:@", (IMP)h_itemInitAsset, &o_itemInitAsset, "vb.itemAsset");
  FZHookInstanceMethod(AVPlayerItem.class, @selector(initWithAsset:automaticallyLoadedAssetKeys:), "@@:@@", (IMP)h_itemInitAssetKeys, &o_itemInitAssetKeys, "vb.itemAssetKeys");
  FZHookInstanceMethod(AVSampleBufferAudioRenderer.class, @selector(init), "@@:", (IMP)h_rendererInit, &o_rendererInit, "vb.rendererInit");
  FZHookInstanceMethod(AVAudioPlayerNode.class, @selector(init), "@@:", (IMP)h_nodeInit, &o_nodeInit, "vb.nodeInit");
  FZHookInstanceMethod(AVAudioPlayer.class, @selector(initWithContentsOfURL:error:), "@@:@^@", (IMP)h_audioInitURL, &o_audioInitURL, "vb.audioURL");
  FZHookInstanceMethod(AVAudioPlayer.class, @selector(initWithData:error:), "@@:@^@", (IMP)h_audioInitData, &o_audioInitData, "vb.audioData");
  FZHookInstanceMethod(UIWindow.class, @selector(sendEvent:), "v@:@", (IMP)h_windowSendEvent, &o_windowSendEvent, "vb.sendEvent");
  FZHookInstanceMethod(UIWindow.class, @selector(makeKeyAndVisible), "v@:", (IMP)h_windowMakeKey, &o_windowMakeKey, "vb.makeKey");
  FZHookInstanceMethod(UIWindow.class, @selector(becomeKeyWindow), "v@:", (IMP)h_windowBecomeKey, &o_windowBecomeKey, "vb.becomeKey");
  VBConfigureShakeDetector();
  // Its settings, changed on Frozio's page: applied when one of them (not the level the control itself keeps) changes.
  [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
    static NSString *last;
    NSUserDefaults *d = [FZSettings defaults];
    NSString *now = [NSString stringWithFormat:@"%d %ld %.3f %@ %@", [d boolForKey:FZKeyVolumeBoost], (long)[d integerForKey:FZKeyVolumeBoostGesture],
                     [d floatForKey:FZKeyVolumeBoostShake], [d objectForKey:FZKeyVolumeBoostRemember], [d objectForKey:FZKeyVolumeBoostHaptics]];
    if (!last) { last = now; return; }
    if ([now isEqualToString:last]) return;
    last = now;
    FZVolumeBoostSettingsChanged();
  }];
  FZLog("volume boost: %@ (%.0f%%)", cachedVolumeBoostEnabled ? @"on" : @"off", currentVolumeMultiplier * 100);
}
