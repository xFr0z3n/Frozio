// No ">" on NaviMus's artist rows and beside the name on its artist page (the user, build 101): the small chevron SwiftUI draws at the right end of each row
// of Library → Artists (and Favorite Artists, and their search) is made invisible. The row is still the whole tap
// target, so tapping anywhere on it, where the chevron was too, opens the artist as before. Only rows that show NaviMus's
// ArtistRowView are touched; every other list keeps its chevrons.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Redesign/FZRAppLook.h"
#import "Core/FZHook.h"
#import "Core/FZLog.h"
#import "Redesign/Kit/FZRAccent.h"

static IMP fz_origCellLayout, fz_origTableCellLayout, fz_origSectionLayout;

// The letters over each group of a list (Library → Artists, Songs…) in the accent colour, not grey (the user,
// build 105). Only the plain one-line section titles iOS draws itself; anything else in a header is left alone.
static void fz_sectionLayout(UITableViewHeaderFooterView *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origSectionLayout)(self, _cmd);
    if (!FZRRedesignActive()) return;
    UIColor *accent = FZRAccentColor();
    for (UIView *content in self.subviews) {
        for (UIView *sub in content.subviews) {
            if (![sub isKindOfClass:UILabel.class]) continue;
            UILabel *label = (UILabel *)sub;
            if (label.text.length && label.text.length <= 2 && ![label.textColor isEqual:accent]) label.textColor = accent;
        }
    }
}

// An artist row: its content is NaviMus's ArtistRowView (Library → Artists, Favorite Artists, searches).
static UIView *artistRowContent(UIView *cell) {
    for (UIView *sub in cell.subviews) {
        if ([NSStringFromClass(sub.class) containsString:@"ArtistRowView"]) return sub;
        for (UIView *inner in sub.subviews) if ([NSStringFromClass(inner.class) containsString:@"ArtistRowView"]) return inner;
    }
    return nil;
}

// The chevron: a small SwiftUI shape (6 × 10 pt on the user's phone) near the row's right end.
static void hideChevrons(UIView *cell, UIView *content) {
    CGFloat width = cell.bounds.size.width;
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithArray:content.subviews];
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

static void styleRow(UIView *cell) {
    if (!cell.window) return;
    UIView *content = artistRowContent(cell);
    if (!content) return;
    hideChevrons(cell, content);
    // SwiftUI fills a row in after its layout pass.
    __weak UIView *weak = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *row = weak;
        UIView *again = row ? artistRowContent(row) : nil;
        if (again) hideChevrons(row, again);
    });
}

static void fz_cellLayout(UICollectionViewCell *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origCellLayout)(self, _cmd);
    styleRow(self);
}

static void fz_tableCellLayout(UITableViewCell *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origTableCellLayout)(self, _cmd);
    styleRow(self);
}

#pragma mark - the artist page's name

// NaviMus's artist page (ArtistWrapper from Library, ArtistDetailView from a song): the name and its ">" are centred
// together under the picture. The ">" (a small shape just right of the name, level with it) is made invisible and the
// name moved right by half the room it took, so the name is centred alone. The name stays NaviMus's button.
static char kArtistTimerKey, kShiftKey;

static NSString *pageTypeOf(UIViewController *vc) {
    Class bridge = NSClassFromString(@"FZNaviMus");
    SEL sel = NSSelectorFromString(@"pageType:");
    return [bridge respondsToSelector:sel] ? ((NSString *(*)(id, SEL, id))objc_msgSend)(bridge, sel, vc) : nil;
}

static BOOL isArtistPage(UIViewController *vc) {
    NSString *type = pageTypeOf(vc);
    return [type hasSuffix:@".ArtistWrapper"] || [type hasSuffix:@".ArtistDetailView"];
}

static void fixNameChevron(UIViewController *vc) {
    UIView *root = vc.view;
    if (!root.window) return;
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithObject:root];
    NSUInteger seen = 0;
    while (walk.count && seen < 400) {
        UIView *container = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        for (UIView *shape in container.subviews) {
            CGSize size = shape.bounds.size;
            if (![NSStringFromClass(shape.class) containsString:@"ShapeHitTestingView"] || size.width < 6 || size.width > 16
                || size.height < 12 || size.height > 24) continue;
            // The name: a drawn text just left of it (within 20 pt), level with it.
            CGRect chevron = shape.frame;
            for (UIView *name in container.subviews) {
                if (name == shape || ![NSStringFromClass(name.class) containsString:@"CGDrawingView"]) continue;
                CGRect text = name.layer.frame;
                NSNumber *shifted = objc_getAssociatedObject(name, &kShiftKey);
                if (shifted) text = CGRectOffset(text, -shifted.doubleValue, 0);
                CGFloat gap = CGRectGetMinX(chevron) - CGRectGetMaxX(text);
                if (gap < 0 || gap > 20 || fabs(CGRectGetMidY(text) - CGRectGetMidY(chevron)) > 8) continue;
                if (shape.alpha > 0) shape.alpha = 0;
                CGFloat shift = round((CGRectGetMaxX(chevron) - CGRectGetMaxX(text)) / 2);
                if (!shifted || shifted.doubleValue != shift) {
                    objc_setAssociatedObject(name, &kShiftKey, @(shift), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    name.transform = CGAffineTransformMakeTranslation(shift, 0);
                }
                return;
            }
        }
        // The header is near the top of the page: only views that reach into its first 500 pt.
        for (UIView *sub in container.subviews) {
            if (CGRectGetMinY([sub convertRect:sub.bounds toView:root]) < 500) [walk addObject:sub];
        }
    }
}

void FZRArtistHeaderUpdate(UIViewController *vc);
static BOOL isLibraryArtistPage(UIViewController *vc) { return [pageTypeOf(vc) hasSuffix:@".ArtistWrapper"]; }

static IMP fz_origAppear, fz_origDisappear;
static void fz_appear(UIViewController *self, SEL _cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))fz_origAppear)(self, _cmd, animated);
    if (!isArtistPage(self)) return;
    fixNameChevron(self);
    BOOL library = isLibraryArtistPage(self);
    if (library) FZRArtistHeaderUpdate(self);
    // SwiftUI redraws the header as it loads and scrolls: checked again while the page is on screen.
    NSTimer *old = objc_getAssociatedObject(self, &kArtistTimerKey);
    [old invalidate];
    __weak UIViewController *weak = self;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
        UIViewController *vc = weak;
        if (!vc || !vc.view.window) { [t invalidate]; return; }
        fixNameChevron(vc);
        if (library) FZRArtistHeaderUpdate(vc);
    }];
    objc_setAssociatedObject(self, &kArtistTimerKey, timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void fz_disappear(UIViewController *self, SEL _cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))fz_origDisappear)(self, _cmd, animated);
    NSTimer *timer = objc_getAssociatedObject(self, &kArtistTimerKey);
    if (!timer) return;
    [timer invalidate];
    objc_setAssociatedObject(self, &kArtistTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static IMP fz_origPageLayout;
static void fz_pageLayout(UIViewController *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origPageLayout)(self, _cmd);
    if (!objc_getAssociatedObject(self, &kArtistTimerKey)) return;
    fixNameChevron(self);
    if (isLibraryArtistPage(self)) FZRArtistHeaderUpdate(self);
}

void FZRInstallArtistChevrons(void) {
    BOOL appear = FZHookInstanceMethod(UIViewController.class, @selector(viewDidAppear:), "v@:B", (IMP)fz_appear, &fz_origAppear, "artists.name.appear");
    BOOL gone = FZHookInstanceMethod(UIViewController.class, @selector(viewDidDisappear:), "v@:B", (IMP)fz_disappear, &fz_origDisappear, "artists.name.disappear");
    BOOL layout = FZHookInstanceMethod(UIViewController.class, @selector(viewDidLayoutSubviews), "v@:", (IMP)fz_pageLayout, &fz_origPageLayout, "artists.name.layout");
    FZLog("artist name chevron: %d/%d/%d", appear, gone, layout);
    if (!FZRRedesignActive()) return;
    BOOL ok = FZHookInstanceMethod(UICollectionViewCell.class, @selector(layoutSubviews), "v@:", (IMP)fz_cellLayout, &fz_origCellLayout, "artists.chevrons");
    FZHookInstanceMethod(UITableViewHeaderFooterView.class, @selector(layoutSubviews), "v@:", (IMP)fz_sectionLayout, &fz_origSectionLayout, "lists.sectionLetters");
    BOOL table = FZHookInstanceMethod(UITableViewCell.class, @selector(layoutSubviews), "v@:", (IMP)fz_tableCellLayout, &fz_origTableCellLayout, "artists.chevrons.table");
    FZLog("artist chevrons: %@", ok && table ? @"installed" : @"NOT installed");
}
