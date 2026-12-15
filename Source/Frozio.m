// Frozio entry point. The constructor evaluates the version gate; every module installs itself
// only when the gate passes, and each checks its own setting and preconditions.
#import "Extras/FZOLEDKeyboard.h"
#import "Extras/VolumeBoost/FZVolumeBoost.h"
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "Redesign/Player/FZRAudioLevels.h"
#import "Core/FZLog.h"
#import "Core/FZVersionGate.h"
#import "Prefs/FZSettings.h"
#import "Fixes/FZCloudKitGuard.h"
#import "Fixes/FZPausedStatus.h"
#import "Fixes/FZFreshStart.h"
#import "Diagnostics/FZScreenCensus.h"
#import "Diagnostics/FZDebugRemote.h"
#import "Settings/FZSettingsEntry.h"
#import "Settings/Kit/FZPage.h"
#import "Redesign/FZNaviMusTint.h"
#import "Redesign/FZRAppLook.h"
#import "Redesign/FZRTabOrder.h"
void FZRInstallArtistChevrons(void);
#import "Redesign/FZRNaviMusControls.h"
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/FZRLibrarySorts.h"
void FZInstallCoverReuseFix(void);
extern NSString *const FZKeyCoverReuseFix;
#import "Redesign/Data/FZServer.h"
#import "Lyrics/FZLockScreenLyrics.h"
#import "ArtistBlock/FZArtistBlock.h"
#import "Core/FZRemote.h"
#import "Redesign/FZRSnappy.h"

__attribute__((constructor)) static void FrozioInit(void) {
    @autoreleasepool {
        FZLog("loaded v%s", FROZIO_VERSION);
        if (!FZVersionGatePassed()) return; // unknown NaviMus build: stay completely inert
        [FZSettings registerDefaults];
        FZApplyFreshStart();   // before NaviMus reads its last tab and pages
        // Crash-loop guard: a launch that ends within 8 s twice running (build 84: AftërLyfe's page threw at every
        // start, and the user could only delete the app) starts the next one without the rebuilt pages, so the app
        // always opens. Normal again once a launch lasts.
        NSUserDefaults *settings = [FZSettings defaults];
        NSInteger earlyEnds = [settings boolForKey:@"fz.safety.launching"] ? [settings integerForKey:@"fz.safety.earlyEnds"] + 1 : 0;
        BOOL safeLaunch = earlyEnds >= 2;
        [settings setInteger:safeLaunch ? 0 : earlyEnds forKey:@"fz.safety.earlyEnds"];
        [settings setBool:YES forKey:@"fz.safety.launching"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [settings setBool:NO forKey:@"fz.safety.launching"];
            [settings setInteger:0 forKey:@"fz.safety.earlyEnds"];
        });
        if (safeLaunch) FZLogError("safety: the last launches ended early; this one starts without the rebuilt pages");
        // Runs before NaviMus's main(): SwiftData builds its ModelContainer later, after login.
        if ([[FZSettings defaults] boolForKey:FZSettingsKeyCloudKitGuard]) FZInstallCloudKitGuard();
        // Before NaviMus reads its settings.json: apply (or undo) the accent as NaviMus's own tint.
        FZSyncNaviMusTint();
        // Again whenever the app leaves the screen, so an accent picked now (or a settings file NaviMus only wrote on
        // this first run) is NaviMus's tint from the next launch.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { FZSyncNaviMusTint(); }];
        // The redesigned look: before any window or bar exists.
        FZRInstallAppLook();
        if (FZRRedesignActive()) {
            FZInstallServer();     // NaviMus's server and login, from its own requests
            if (!safeLaunch) FZRInstallPages();     // rebuilt pages laid over NaviMus's
            FZRInstallPlayer();    // the rebuilt mini player and player over NaviMus's
            FZRInstallTabReset();  // a tab tap opens its first page; a stray NaviMus player is closed
            FZRInstallLightAccentText();   // NaviMus's selected chips stay readable on a white accent
        }
        if (!safeLaunch) FZRInstallTabOrder();   // the tab bar's buttons in the user's order
        if (!safeLaunch) FZRInstallArtistChevrons();   // no ">" on artist rows
        // Frozio settings: always available (it's how every other toggle is reached).
        FZRegisterPages();
        FZInstallSettingsEntry();
#ifdef FROZIO_DEBUG
        FZInstallScreenCensus(); // debug-only diagnostics for picking verified hook targets
        FZInstallDebugRemote();  // scripts/fzr control port, only with -FZRemoteToken
#endif
        // Feature modules install here, each checking FZSettings and its own preconditions.
        // Lock screen lyrics: a pass-through hook that reads its switch live, so it installs either way.
        FZInstallLockScreenLyrics();
        // Blocked artists: after lyrics, so it sees NaviMus's own Now Playing info; before main(), so
        // NaviMus's next-track handler is seen as it registers.
        FZInstallRemote();          // NaviMus's command handlers and Now Playing (after lyrics)
        FZInstallArtistBlock();
        FZInstallLibrarySorts();    // Year and Favourites in NaviMus's album sort menu (reads its switch live)
        FZInstallAudioLevels();     // the music's levels for the visualizer and lyrics shaders
        FZInstallCoverReuseFix();   // NaviMus's grids keep a reused cell's old cover (reads its switch live)
        FZInstallSnappy();          // "Snappy": what opens and closes is done at once (reads its switch live)
        FZInstallPausedStatus();    // "stopped" to the server after a while paused (reads its choice live)
        FZInstallOLEDKeyboard();    // black keyboard (on until switched off; reads its switch live)
        FZInstallVolumeBoost();     // VolumeBoostYT's boost above 100% (off until switched on; reads its settings live)
    }
}
