// No ">" on NaviMus's artist rows (the user, build 101): the small chevron SwiftUI draws at the right end of each row
// of Library → Artists (and Favorite Artists, and their search) is made invisible. The row is still the whole tap
// target, so tapping anywhere on it, where the chevron was too, opens the artist as before. Only pages titled
// "…Artists" are touched; every other list keeps its chevrons.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Redesign/FZRAppLook.h"
#import "Core/FZHook.h"
#import "Core/FZLog.h"

static IMP fz_origCellLayout;

static UIViewController *pageOf(UIView *view) {
    for (UIResponder *r = view.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)r;
            // SwiftUI's own child controllers: the navigation page that holds them names the list.
            while (vc.parentViewController && !vc.navigationItem.title.length && ![vc.parentViewController isKindOfClass:UINavigationController.class]) {
                vc = vc.parentViewController;
            }
            return vc;
        }
    }
    return nil;
}

static BOOL isArtistsList(UIView *cell) {
    UIViewController *page = pageOf(cell);
    NSString *title = page.navigationItem.title ?: page.title;
    return [title hasSuffix:@"Artists"];
}

// The chevron: a small SwiftUI shape (6 × 10 pt on the user's phone) near the row's right end.
static void hideChevrons(UICollectionViewCell *cell) {
    CGFloat width = cell.bounds.size.width;
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithArray:cell.contentView.subviews];
    NSUInteger seen = 0;
    while (walk.count && seen < 60) {
        UIView *view = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        CGSize size = view.bounds.size;
        if ([NSStringFromClass(view.class) containsString:@"ShapeHitTestingView"] && size.width <= 10 && size.height <= 16
            && size.height >= size.width && CGRectGetMinX([view convertRect:view.bounds toView:cell]) > width - 56) {
            if (view.alpha > 0) view.alpha = 0;
            continue;
        }
        [walk addObjectsFromArray:view.subviews];
    }
}

static void fz_cellLayout(UICollectionViewCell *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origCellLayout)(self, _cmd);
    if (!self.window || !isArtistsList(self)) return;
    hideChevrons(self);
    // SwiftUI fills a row in after its layout pass.
    __weak UICollectionViewCell *weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ if (weak) hideChevrons(weak); });
}

void FZRInstallArtistChevrons(void) {
    if (!FZRRedesignActive()) return;
    BOOL ok = FZHookInstanceMethod(UICollectionViewCell.class, @selector(layoutSubviews), "v@:", (IMP)fz_cellLayout, &fz_origCellLayout, "artists.chevrons");
    FZLog("artist chevrons: %@", ok ? @"installed" : @"NOT installed");
}
