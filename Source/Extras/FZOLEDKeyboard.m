// See FZOLEDKeyboard.h. Each hook reads the switch live; a keyboard already on screen changes the next time it shows.
#import <UIKit/UIKit.h>
#import "Extras/FZOLEDKeyboard.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZHook.h"
#import "Core/FZLog.h"

NSString *const FZKeyOLEDKeyboard = @"fz.oledKeyboard";

static BOOL oled(void) { return FZEnabled(FZKeyOLEDKeyboard); }

static void blacken(UIView *view) {
    if (oled()) view.backgroundColor = UIColor.blackColor;
}

// Views that paint the keyboard's backdrop: black once in a window.
static IMP o_layoutMove, o_dockMove, o_emojiMove;
static void h_layoutMove(UIView *self, SEL _cmd) { ((void (*)(id, SEL))o_layoutMove)(self, _cmd); blacken(self); }
static void h_dockMove(UIView *self, SEL _cmd) { ((void (*)(id, SEL))o_dockMove)(self, _cmd); blacken(self); }
static void h_emojiMove(UIView *self, SEL _cmd) { ((void (*)(id, SEL))o_emojiMove)(self, _cmd); blacken(self); }

// The prediction bar (and the candidate bar of keyboards with one).
static IMP o_predictionLoad, o_candidateLoad;
static void h_predictionLoad(UIViewController *self, SEL _cmd) { ((void (*)(id, SEL))o_predictionLoad)(self, _cmd); blacken(self.view); }
static void h_candidateLoad(UIViewController *self, SEL _cmd) { ((void (*)(id, SEL))o_candidateLoad)(self, _cmd); blacken(self.view); }

// The dark keyboard's key colours and prediction text, whatever the field asked for.
static IMP o_setLight;
static void h_setLight(id self, SEL _cmd, BOOL light) { ((void (*)(id, SEL, BOOL))o_setLight)(self, _cmd, oled() ? NO : light); }

void FZInstallOLEDKeyboard(void) {
    FZHookInstanceMethodNamed(@"UIKeyboardLayoutStar", @"didMoveToWindow", "v@:", (IMP)h_layoutMove, &o_layoutMove, "oledkb.layout");
    FZHookInstanceMethodNamed(@"UIKeyboardDockView", @"didMoveToWindow", "v@:", (IMP)h_dockMove, &o_dockMove, "oledkb.dock");
    FZHookInstanceMethodNamed(@"TUIEmojiSearchView", @"didMoveToWindow", "v@:", (IMP)h_emojiMove, &o_emojiMove, "oledkb.emoji");
    FZHookInstanceMethodNamed(@"UIPredictionViewController", @"loadView", "v@:", (IMP)h_predictionLoad, &o_predictionLoad, "oledkb.prediction");
    FZHookInstanceMethodNamed(@"UICandidateViewController", @"loadView", "v@:", (IMP)h_candidateLoad, &o_candidateLoad, "oledkb.candidate");
    FZHookInstanceMethodNamed(@"UIKBRenderConfig", @"setLightKeyboard:", "v@:B", (IMP)h_setLight, &o_setLight, "oledkb.light");
    FZLog("oled keyboard: %@", oled() ? @"on" : @"off");
}
