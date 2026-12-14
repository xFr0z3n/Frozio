// How fast Frozio's moving backgrounds (Fluid artwork, the Visualizer) draw as the phone warms up, after taurus-3's
// "respond to thermal pressure" (rebuilt, not copied): full rate while nominal or fair, a third when serious, stopped
// when critical. Frozio's own views ask for their rate and listen for changes.
#pragma once
#import <Foundation/Foundation.h>

extern NSString *const FZRKeyThermal;   // "fz.redesign.thermal": slow down when the phone is warm (on)

/// The frame rate to use for a view that normally draws at `normal` fps; 0 means don't draw.
NSInteger FZRThermalFrames(NSInteger normal);
/// Posted on the main queue when the phone's thermal state changes.
extern NSNotificationName const FZRThermalDidChangeNotification;
