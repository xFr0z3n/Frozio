// Tab order (Frozio settings → Appearance → Tab order): the tab bar's buttons in the user's order.
// NaviMus has no order of its own to set, so each of UIKit's tab buttons is moved to its place after UIKit lays the
// bar out. A button keeps its own tab, so a tap still opens that tab; nothing of NaviMus's changes.
#pragma once
#import <UIKit/UIKit.h>

extern NSString *const FZRKeyTabOrder;   // "fz.tabs.order": the tabs' titles in order; unset = NaviMus's order

/// The order page: the tabs, dragged into place; "NaviMus's order" puts them back.
UIViewController *FZRTabOrderPage(void);

void FZRInstallTabOrder(void);
