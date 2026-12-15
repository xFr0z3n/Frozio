#import "FZRTabOrder.h"
#import "../Core/FZHook.h"
#import "../Core/FZLog.h"
#import "../Prefs/FZSettings.h"
#import "Player/FZRPlayer.h"

NSString *const FZRKeyTabOrder = @"fz.tabs.order";

static NSArray<NSString *> *storedOrder(void) {
    id order = [[FZSettings defaults] objectForKey:FZRKeyTabOrder];
    return [order isKindOfClass:NSArray.class] && [order count] ? order : nil;
}

// A tab button's title: its label's text (UITabBarButtonLabel), else what VoiceOver reads.
static NSString *buttonTitle(UIView *button) {
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.length) return ((UILabel *)sub).text;
    }
    return button.accessibilityLabel.length ? button.accessibilityLabel : nil;
}

static NSArray<UIView *> *tabButtons(UITabBar *bar) {
    NSMutableArray *buttons = [NSMutableArray array];
    for (UIView *sub in bar.subviews) {
        if ([NSStringFromClass(sub.class) isEqualToString:@"UITabBarButton"] && !sub.hidden) [buttons addObject:sub];
    }
    return buttons;
}

static void applyOrder(UITabBar *bar) {
    NSArray<NSString *> *order = storedOrder();
    if (!order) return;
    NSArray<UIView *> *buttons = tabButtons(bar);
    if (buttons.count < 2) return;
    // UIKit's places, left to right, and each button by its title; any button without a known title: no change.
    NSArray<NSValue *> *slots = [[buttons valueForKey:@"frame"] sortedArrayUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        return [@(CGRectGetMinX(a.CGRectValue)) compare:@(CGRectGetMinX(b.CGRectValue))];
    }];
    NSMutableDictionary<NSString *, UIView *> *byTitle = [NSMutableDictionary dictionary];
    for (UIView *button in buttons) {
        NSString *title = buttonTitle(button);
        if (!title || byTitle[title]) return;
        byTitle[title] = button;
    }
    // The stored order first; tabs it doesn't name keep UIKit's order after them.
    NSMutableArray<UIView *> *ordered = [NSMutableArray array];
    for (NSString *title in order) if (byTitle[title]) [ordered addObject:byTitle[title]];
    NSArray *byPlace = [buttons sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@(CGRectGetMinX(a.frame)) compare:@(CGRectGetMinX(b.frame))];
    }];
    for (UIView *button in byPlace) if (![ordered containsObject:button]) [ordered addObject:button];
    if (ordered.count != slots.count) return;
    for (NSUInteger i = 0; i < ordered.count; i++) {
        CGRect slot = slots[i].CGRectValue;
        if (!CGRectEqualToRect(ordered[i].frame, slot)) ordered[i].frame = slot;
    }
}

static IMP fz_origTabBarLayout;
static void fz_tabBarLayout(UITabBar *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origTabBarLayout)(self, _cmd);
    @try {
        [UIView performWithoutAnimation:^{ applyOrder(self); }];
    } @catch (NSException *e) {
        FZLogError("tab order: %@", e.name);
    }
}

static void relayoutTabBars(void) {
    UITabBar *bar = FZRPlayerTabs().tabBar;
    if (!bar) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                UIViewController *root = window.rootViewController;
                for (UIViewController *vc in root.childViewControllers) {
                    if ([vc isKindOfClass:UITabBarController.class]) bar = ((UITabBarController *)vc).tabBar;
                }
            }
        }
    }
    [bar setNeedsLayout];
    [bar layoutIfNeeded];
}

static UITabBar *currentTabBar(void) {
    UITabBar *bar = FZRPlayerTabs().tabBar;
    if (bar) return bar;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            NSMutableArray *queue = [NSMutableArray arrayWithObject:window];
            while (queue.count) {
                UIView *view = queue.firstObject;
                [queue removeObjectAtIndex:0];
                if ([view isKindOfClass:UITabBar.class]) return (UITabBar *)view;
                [queue addObjectsFromArray:view.subviews];
            }
        }
    }
    return nil;
}

#pragma mark - page

@interface FZRTabOrderController : UITableViewController
@end

@implementation FZRTabOrderController {
    NSMutableArray<NSString *> *_titles;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Tab order";
    return self;
}

// The tabs in their order now: the stored one, then any the store doesn't name, in NaviMus's order.
- (NSMutableArray<NSString *> *)currentTitles {
    NSMutableArray *naviMus = [NSMutableArray array];
    for (UITabBarItem *item in currentTabBar().items) if (item.title.length) [naviMus addObject:item.title];
    NSMutableArray *titles = [NSMutableArray array];
    for (NSString *title in storedOrder()) if ([naviMus containsObject:title]) [titles addObject:title];
    for (NSString *title in naviMus) if (![titles containsObject:title]) [titles addObject:title];
    return titles;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _titles = [self currentTitles];
    self.tableView.editing = YES;
    self.tableView.allowsSelectionDuringEditing = YES;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)_titles.count : 1;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 0) return _titles.count ? @"Drag the tabs into the order you want. Each tab keeps its page." : @"The tab bar wasn't found; open this page again from the app.";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (path.section == 0) {
        NSString *title = _titles[(NSUInteger)path.row];
        cell.textLabel.text = title;
        for (UITabBarItem *item in currentTabBar().items) {
            if ([item.title isEqualToString:title]) cell.imageView.image = item.image;
        }
        cell.imageView.tintColor = UIColor.labelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        cell.textLabel.text = @"NaviMus's order";
        cell.textLabel.textColor = storedOrder() ? self.view.tintColor : UIColor.tertiaryLabelColor;
    }
    return cell;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return UITableViewCellEditingStyleNone;
}
- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return NO; }
- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path { return path.section == 0; }
- (NSIndexPath *)tableView:(UITableView *)table targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    if (to.section == 0) return to;
    return [NSIndexPath indexPathForRow:(NSInteger)_titles.count - 1 inSection:0];
}

- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *title = _titles[(NSUInteger)from.row];
    [_titles removeObjectAtIndex:(NSUInteger)from.row];
    [_titles insertObject:title atIndex:(NSUInteger)to.row];
    [[FZSettings defaults] setObject:[_titles copy] forKey:FZRKeyTabOrder];
    FZLog("tab order: %@", [_titles componentsJoinedByString:@", "]);
    relayoutTabBars();
    dispatch_async(dispatch_get_main_queue(), ^{
        [table reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    });
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section != 1 || !storedOrder()) return;
    [[FZSettings defaults] removeObjectForKey:FZRKeyTabOrder];
    FZLog("tab order: NaviMus's order");
    // UIKit lays the buttons out again in its own order.
    relayoutTabBars();
    _titles = [self currentTitles];
    [table reloadData];
}
@end

UIViewController *FZRTabOrderPage(void) {
    return [FZRTabOrderController new];
}

void FZRInstallTabOrder(void) {
    BOOL ok = FZHookInstanceMethod(UITabBar.class, @selector(layoutSubviews), "v@:", (IMP)fz_tabBarLayout, &fz_origTabBarLayout, "tabs.order");
    FZLog("tab order: %@ (%@)", ok ? @"installed" : @"NOT installed", storedOrder() ? [storedOrder() componentsJoinedByString:@", "] : @"NaviMus's order");
}
