// From VolumeBoostYT 1.3.3 (github.com/xFr0z3n/VolumeBoostYT @ 2915530, fork of irum0320/VolumeBoostYT), MIT License,
// Copyright (c) 2024 vasirakcalgux; see docs/LICENSES.md. Changed for Frozio: renamed (YTVolumeHUD → FZVolumeBoostHUD),
// Frozio's accent instead of system blue.
#import <UIKit/UIKit.h>

typedef void (^FZVolumeBoostHUDChangeBlock)(float value);

@interface FZVolumeBoostHUD : UIView
+ (instancetype)sharedHUD;
- (BOOL)isPresentedOrTransitioning;
- (void)showWithValue:(float)value;
- (void)showInteractiveWithValue:(float)value
                     changeBlock:(FZVolumeBoostHUDChangeBlock)changeBlock;
- (void)toggleInteractiveWithValue:(float)value
                       changeBlock:(FZVolumeBoostHUDChangeBlock)changeBlock;
- (void)scheduleHideAfterDelay:(NSTimeInterval)delay;
- (void)hide;
@end
