// See FZRThermal.h.
#import "Redesign/Kit/FZRThermal.h"
#import "Core/FZLog.h"
#import "Settings/Kit/FZKitCore.h"

NSNotificationName const FZRThermalDidChangeNotification = @"FZRThermalDidChangeNotification";

NSString *const FZRKeyThermal = @"fz.redesign.thermal";

NSInteger FZRThermalFrames(NSInteger normal) {
    if (!FZEnabled(FZRKeyThermal)) return normal;   // the user's switch: always full rate
    switch (NSProcessInfo.processInfo.thermalState) {
        case NSProcessInfoThermalStateCritical: return 0;
        case NSProcessInfoThermalStateSerious: return MAX(10, normal / 3);
        default: return normal;
    }
}

__attribute__((constructor)) static void watchThermal(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        dispatch_async(dispatch_get_main_queue(), ^{
            FZLog("thermal: state %ld", (long)NSProcessInfo.processInfo.thermalState);
            [NSNotificationCenter.defaultCenter postNotificationName:FZRThermalDidChangeNotification object:nil];
        });
    }];
    // The switch flipped: the views take their rate again.
    __block BOOL last = YES, known = NO;
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        BOOL on = FZEnabled(FZRKeyThermal);
        if (known && on == last) return;
        known = YES;
        last = on;
        [NSNotificationCenter.defaultCenter postNotificationName:FZRThermalDidChangeNotification object:nil];
    }];
}
