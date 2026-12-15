// Volume Boost (Frozio settings → Extras, off until switched on): VolumeBoostYT's volume above 100% (up to 2000%),
// opened by a swipe in from the middle of the right edge or by shaking the phone.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZKeyVolumeBoost;          // "fz.volumeBoost": the feature (off)
extern NSString *const FZKeyVolumeBoostGesture;   // 0 right side swipe, 1 shake
extern NSString *const FZKeyVolumeBoostShake;     // shake sensitivity 0…1 (0.5)
extern NSString *const FZKeyVolumeBoostRemember;  // keep the level between launches (on)
extern NSString *const FZKeyVolumeBoostHaptics;   // a tap when a gesture opens it (on)
extern NSString *const FZKeyVolumeBoostLevel;     // the level, 0…20 (1 = 100%)

void FZInstallVolumeBoost(void);
/// Settings changed: read them again and apply (level, gestures, shake detector).
void FZVolumeBoostSettingsChanged(void);
/// Opens the boost control, as the gesture does.
void FZVolumeBoostShowControl(void);
/// The level now, 1 = 100%.
float FZVolumeBoostLevel(void);
void FZVolumeBoostSetLevel(float level);
