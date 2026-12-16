// NaviMus's artist page (from Library → Artists) with the album page's header (the user, build 103): the picture
// square across the top instead of NaviMus's circle, the name, NaviMus's albums · songs · time line under it, and
// shuffle / Play / heart as the album page has them. Everything under the header (the albums grid or list, its ⋯
// and filters) stays NaviMus's own. The header lies over NaviMus's first row in its list, the list given room above
// that row for the taller picture; the buttons work NaviMus's own (still there under it, reached through
// accessibility), so playing, shuffling and loving are NaviMus's. Redesigned pages → Album → Artist pages like albums.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Redesign/Album/FZRAlbumPage.h"
#import "Redesign/FZRNaviMusControls.h"
#import "Redesign/Data/FZServer.h"
#import "Prefs/FZSettings.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZLog.h"
#import "Core/FZHook.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

NSString *const FZRKeyArtistHeader = @"fz.redesign.artist.header";

static char kHeaderKey, kLoadedKey, kLovedKey, kHeartReadKey, kNameKey, kInfoKey, kPictureKey, kTriedKey, kBarKey;

// The artist page showing our header: its name is hidden from the bar (FZRBarButtons asks), and a new scroll view
// on it (NaviMus's list/grid switch) gets the header before it's ever drawn.
static __weak UIViewController *sShownPage;
void FZRArtistHeaderUpdate(UIViewController *vc);
NSString *FZRArtistHeaderBarTitle(void) {
    UIViewController *page = sShownPage;
    return page.view.window && objc_getAssociatedObject(page, &kHeaderKey) ? objc_getAssociatedObject(page, &kNameKey) : nil;
}

static NSString *pageString(UIViewController *vc, NSString *path) {
    Class bridge = NSClassFromString(@"FZNaviMus");
    SEL sel = NSSelectorFromString(@"pageString:path:");
    return [bridge respondsToSelector:sel] ? ((NSString *(*)(id, SEL, id, id))objc_msgSend)(bridge, sel, vc, path) : nil;
}

// NaviMus's header block: the round picture (a square view 100–220 pt across) and, under it, the Play button
// (130–200 × 40–60, centred). Returned in the scroll view's own coordinates, with NaviMus's 16 pt above and below.
static BOOL headerBlock(UIScrollView *scroll, CGRect *block) {
    UIView *picture = nil;
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithArray:scroll.subviews];
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    NSUInteger seen = 0;
    while (walk.count && seen < 400) {
        UIView *view = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        if (view.hidden || [view isKindOfClass:UIScrollView.class]) continue;
        CGRect frame = [view convertRect:view.bounds toView:scroll];
        if (CGRectGetMinY(frame) > 900) continue;
        [all addObject:view];
        CGSize size = view.bounds.size;
        if (!picture && size.width >= 100 && size.width <= 220 && fabs(size.width - size.height) < 1
            && fabs(CGRectGetMidX(frame) - scroll.bounds.size.width / 2) < 10) picture = view;
        [walk addObjectsFromArray:view.subviews];
    }
    if (!picture) return NO;
    CGRect pic = [picture convertRect:picture.bounds toView:scroll];
    CGFloat bottom = 0;
    for (UIView *view in all) {
        CGRect frame = [view convertRect:view.bounds toView:scroll];
        if (frame.size.width < 130 || frame.size.width > 200 || frame.size.height < 40 || frame.size.height > 60) continue;
        if (CGRectGetMinY(frame) < CGRectGetMaxY(pic) + 40 || CGRectGetMinY(frame) > CGRectGetMaxY(pic) + 160) continue;
        if (fabs(CGRectGetMidX(frame) - CGRectGetMidX(pic)) > 10) continue;
        bottom = MAX(bottom, CGRectGetMaxY(frame));
    }
    if (bottom <= 0) return NO;
    *block = CGRectMake(0, CGRectGetMinY(pic) - 16, scroll.bounds.size.width, bottom + 16 - (CGRectGetMinY(pic) - 16));
    return YES;
}

// The page's scroll view holding the header: NaviMus's list (a collection view) or its grid (a SwiftUI scroll view).
static UIScrollView *scrollOf(UIView *root, CGRect *block) {
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithObject:root];
    NSUInteger seen = 0;
    while (walk.count && seen < 300) {
        UIView *view = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        if (view.hidden || !view.window) continue;
        if ([view isKindOfClass:UIScrollView.class] && view.bounds.size.height > 300 && headerBlock((UIScrollView *)view, block)) return (UIScrollView *)view;
        [walk addObjectsFromArray:view.subviews];
    }
    return nil;
}

static NSString *countText(NSInteger count, NSString *one, NSString *many) {
    NSNumberFormatter *number = [NSNumberFormatter new];
    number.numberStyle = NSNumberFormatterDecimalStyle;
    return [NSString stringWithFormat:@"%@ %@", [number stringFromNumber:@(count)], count == 1 ? one : many];
}

// NaviMus's own line under the name ("192 Albums • 1.070 Songs • 45 hrs, 19 min", "1 Song • 2 min"): the same
// words as before, counted NaviMus's way (songs it's only featured on too).
static NSString *naviMusInfo(UIViewController *vc) {
    for (id element in FZRAccessibilityElementsIn(vc.view)) {
        NSString *label = [element accessibilityLabel];
        // A count first ("192 Albums…", "1 Song…"), short, naming songs or albums.
        if (!label.length || label.length > 60 || ![NSCharacterSet.decimalDigitCharacterSet characterIsMember:[label characterAtIndex:0]]) continue;
        BOOL counts = [label rangeOfString:@"Song" options:NSCaseInsensitiveSearch].location != NSNotFound
                      || [label rangeOfString:@"Album" options:NSCaseInsensitiveSearch].location != NSNotFound;
        if (!counts) continue;
        if ([element accessibilityTraits] & UIAccessibilityTraitButton) continue;
        if ([label hasPrefix:@"0 "]) continue;   // NaviMus's line before its data came (the user's screenshot, build 104)
        return label;
    }
    return nil;
}

static void refresh(UIViewController *vc, UIImage *picture) {
    UIView *header = objc_getAssociatedObject(vc, &kHeaderKey);
    NSDictionary *data = objc_getAssociatedObject(vc, &kLoadedKey);
    NSString *name = objc_getAssociatedObject(vc, &kNameKey);
    if (!header) return;
    if (picture) objc_setAssociatedObject(vc, &kPictureKey, picture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    picture = objc_getAssociatedObject(vc, &kPictureKey);
    NSString *info = naviMusInfo(vc);
    objc_setAssociatedObject(vc, &kInfoKey, info, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!info && data) {
        NSArray *albums = [data[@"album"] isKindOfClass:NSArray.class] ? data[@"album"] : @[];
        NSInteger songs = 0, seconds = 0;
        for (NSDictionary *album in albums) {
            if (![album isKindOfClass:NSDictionary.class]) continue;
            songs += [album[@"songCount"] integerValue];
            seconds += [album[@"duration"] integerValue];
        }
        NSInteger albumCount = [data[@"albumCount"] integerValue] ?: (NSInteger)albums.count;
        NSDateComponentsFormatter *time = [NSDateComponentsFormatter new];
        time.allowedUnits = seconds >= 3600 ? NSCalendarUnitHour | NSCalendarUnitMinute : NSCalendarUnitMinute;
        time.unitsStyle = NSDateComponentsFormatterUnitsStyleShort;
        NSMutableArray *parts = [NSMutableArray arrayWithObject:countText(albumCount, @"Album", @"Albums")];
        if (songs) [parts addObject:countText(songs, @"Song", @"Songs")];
        if (seconds) [parts addObject:[time stringFromTimeInterval:seconds] ?: @""];
        info = [parts componentsJoinedByString:@" • "];
    }
    FZRArtistHeaderSet(header, picture, name, info, [objc_getAssociatedObject(vc, &kLovedKey) boolValue]);
}

// NaviMus's own heart, read from its accessibility: whether the artist is loved as NaviMus has it now. -1 when it
// can't tell (no such element, or one that reads the same either way).
static NSInteger naviMusLoved(UIViewController *vc) {
    UIView *header = objc_getAssociatedObject(vc, &kHeaderKey);
    for (id element in FZRAccessibilityElementsIn(vc.view)) {
        if ([element isKindOfClass:UIView.class] && header && [(UIView *)element isDescendantOfView:header]) continue;
        NSString *label = [element accessibilityLabel];
        if (![@[@"Love", @"Unlove", @"Favourite", @"Unfavourite", @"Favorite", @"Unfavorite", @"Loved", @"Favourited", @"Favorited"] containsObject:label ?: @""]) continue;
        if ([label hasPrefix:@"Un"] || [label hasSuffix:@"d"]) return [label hasSuffix:@"d"];
        if ([element accessibilityTraits] & UIAccessibilityTraitSelected) return 1;
        NSString *value = [[element accessibilityValue] lowercaseString];
        if (value.length) return [@[@"1", @"on", @"loved", @"favourite", @"favorite", @"selected"] containsObject:value];
        return -1;
    }
    return -1;
}

static void load(UIViewController *vc) {
    objc_setAssociatedObject(vc, &kTriedKey, NSDate.date, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *artistID = pageString(vc, @"artistId") ?: pageString(vc, @"artist.id");
    NSString *name = pageString(vc, @"artist.name");
    objc_setAssociatedObject(vc, &kNameKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    refresh(vc, nil);
    if (!artistID.length) { FZLog("artist header: no artist id"); return; }
    __weak UIViewController *weak = vc;
    FZServerGet(@"getArtist", @{@"id": artistID}, ^(NSDictionary *response, NSError *error) {
        UIViewController *page = weak;
        NSDictionary *artist = [response[@"artist"] isKindOfClass:NSDictionary.class] ? response[@"artist"] : nil;
        if (!page || !artist) { if (error) FZLog("artist header: %@", error.localizedDescription); return; }
        objc_setAssociatedObject(page, &kLoadedKey, artist, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSInteger shown = naviMusLoved(page);
        objc_setAssociatedObject(page, &kLovedKey, @(shown >= 0 ? shown == 1 : artist[@"starred"] != nil), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!objc_getAssociatedObject(page, &kNameKey) && [artist[@"name"] isKindOfClass:NSString.class])
            objc_setAssociatedObject(page, &kNameKey, artist[@"name"], OBJC_ASSOCIATION_COPY_NONATOMIC);
        refresh(page, nil);
        NSString *cover = [artist[@"coverArt"] isKindOfClass:NSString.class] ? artist[@"coverArt"] : nil;
        NSURL *url = cover.length ? FZServerCoverURL(cover, 1200) : nil;
        if (!url && [artist[@"artistImageUrl"] isKindOfClass:NSString.class]) url = [NSURL URLWithString:artist[@"artistImageUrl"]];
        if (!url) return;
        FZServerImage(url, ^(UIImage *image) {
            UIViewController *again = weak;
            if (again && image) refresh(again, image);
        });
    });
}

@interface FZRArtistTap : NSObject
@property (nonatomic, copy) void (^run)(void);
@end
@implementation FZRArtistTap
- (void)tapped { if (self.run) self.run(); }
@end

// NaviMus's own control, pressed with Frozio's header out of the way: its buttons carry the same names ("Love"), and
// one tap was found and pressed on Frozio's own heart first, so it counted twice and undid itself (device log, build 107).
static BOOL pressNaviMus(UIViewController *page, NSArray<NSString *> *labels) {
    // Only Frozio's three buttons go nameless for the search: hiding the whole header (build 108) left NaviMus's own
    // heart unfound too ("no love", device log).
    UIView *header = objc_getAssociatedObject(page, &kHeaderKey);
    NSMutableArray<UIControl *> *mine = [NSMutableArray array];
    NSMutableArray *names = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
        UIControl *control = header ? FZRArtistHeaderControl(header, i) : nil;
        if (!control) continue;
        [mine addObject:control];
        [names addObject:control.accessibilityLabel ?: NSNull.null];
        control.accessibilityLabel = nil;
        control.isAccessibilityElement = NO;   // a titled button (Play) would still read its title
    }
    BOOL ok = NO;
    @try {
        ok = FZRActivateNaviMusControl(page, nil, labels);
    } @finally {
        for (NSUInteger i = 0; i < mine.count; i++) {
            mine[i].accessibilityLabel = names[i] == NSNull.null ? nil : names[i];
            mine[i].isAccessibilityElement = YES;
        }
    }
    return ok;
}

static void wire(UIViewController *vc, UIView *header) {
    __weak UIViewController *weak = vc;
    [FZRArtistHeaderControl(header, 0) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!pressNaviMus(weak, @[@"Shuffle", @"Repeat"])) FZLog("artist header: no shuffle");
    }] forControlEvents:UIControlEventTouchUpInside];
    [FZRArtistHeaderControl(header, 1) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!pressNaviMus(weak, @[@"Play"])) FZLog("artist header: no play");
    }] forControlEvents:UIControlEventTouchUpInside];
    [FZRArtistHeaderControl(header, 2) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        UIViewController *page = weak;
        if (!page) return;
        NSInteger before = naviMusLoved(page);
        if (!pressNaviMus(page, @[@"Love", @"Unlove", @"Favourite", @"Unfavourite", @"Favorite", @"Unfavorite"])) {
            FZLog("artist header: no love");
            return;
        }
        BOOL loved = before >= 0 ? !before : ![objc_getAssociatedObject(page, &kLovedKey) boolValue];
        objc_setAssociatedObject(page, &kLovedKey, @(loved), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        refresh(page, nil);
        FZLog("artist header: heart tapped, NaviMus's was %ld, now %d", (long)before, loved);
        // Then as NaviMus has it once its own heart has changed (and the server, a moment later).
        __weak UIViewController *weakPage = page;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *p = weakPage;
            NSInteger now = p ? naviMusLoved(p) : -1;
            if (now < 0) {
                // NaviMus's heart reads the same loved or not: the server says, once NaviMus has told it.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    UIViewController *again = weakPage;
                    NSString *artistID = again ? (pageString(again, @"artistId") ?: pageString(again, @"artist.id")) : nil;
                    if (!artistID.length) return;
                    FZServerGet(@"getArtist", @{@"id": artistID}, ^(NSDictionary *response, NSError *error) {
                        UIViewController *q = weakPage;
                        NSDictionary *artist = [response[@"artist"] isKindOfClass:NSDictionary.class] ? response[@"artist"] : nil;
                        if (!q || !artist) return;
                        objc_setAssociatedObject(q, &kLovedKey, @(artist[@"starred"] != nil), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        refresh(q, nil);
                        FZLog("artist header: server says loved %d", artist[@"starred"] != nil);
                    });
                });
                return;
            }
            objc_setAssociatedObject(p, &kLovedKey, @(now == 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            refresh(p, nil);
            FZLog("artist header: NaviMus's heart now %ld", (long)now);
        });
    }] forControlEvents:UIControlEventTouchUpInside];
    // The name opens what NaviMus's name opens (the artist's details).
    UILabel *title = FZRArtistHeaderTitle(header);
    title.userInteractionEnabled = YES;
    FZRArtistTap *target = [FZRArtistTap new];
    target.run = ^{
        UIViewController *page = weak;
        NSString *name = page ? objc_getAssociatedObject(page, &kNameKey) : nil;
        if (name.length) FZRActivateNaviMusControl(page, nil, @[name]);
    };
    objc_setAssociatedObject(title, &kHeaderKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [title addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:target action:@selector(tapped)]];
}

// The header sits inside NaviMus's scroll view, and SwiftUI's own tap recognizers there still saw a touch on our
// heart and opened the album under it (device, fix/lyrics-polish: the heart opened ADL (Deluxe)). This recognizer
// claims every touch on the header at once, so SwiftUI's taps fail; scrolling (pans) still works through it.
@interface FZRHeaderShield : UIGestureRecognizer
@end

@implementation FZRHeaderShield
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.state = UIGestureRecognizerStateRecognized;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    return ![other isKindOfClass:UIPanGestureRecognizer.class] && other.view != self.view && ![other.view isDescendantOfView:self.view];
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}
@end

// The room above NaviMus's header for the taller picture: given as the page's own extra safe area, so SwiftUI lays
// its list out lower itself and its taps land where they look. A content inset added from outside (builds 103-104)
// moved the list without SwiftUI knowing, and a tap opened the album a row further down (the user, build 104).
static BOOL sPlacing;
static void giveRoom(UIViewController *vc, UIScrollView *scroll, CGFloat room) {
    UIEdgeInsets extra = vc.additionalSafeAreaInsets;
    if (fabs(extra.top - room) < 0.5) return;
    BOOL atTop = scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 1;
    extra.top = room;
    vc.additionalSafeAreaInsets = extra;
    BOOL was = sPlacing;
    sPlacing = YES;
    [vc.view layoutIfNeeded];
    sPlacing = was;
    if (atTop) scroll.contentOffset = CGPointMake(0, -scroll.adjustedContentInset.top);
}

// No bar behind the page's top while it scrolls: the picture runs up under the buttons, as on the album page
// (the user, build 104: "remove the bar at top when scrolling down").
static void hideBar(UIViewController *vc) {
    if (objc_getAssociatedObject(vc, &kBarKey)) return;
    UINavigationBarAppearance *clear = [UINavigationBarAppearance new];
    [clear configureWithTransparentBackground];
    UINavigationItem *item = vc.navigationItem;
    item.standardAppearance = clear;
    item.scrollEdgeAppearance = clear;
    item.compactAppearance = clear;
    item.compactScrollEdgeAppearance = clear;
    objc_setAssociatedObject(vc, &kBarKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// NaviMus's list/grid switch puts a new scroll view on the page: it gets the header just before the frame is drawn,
// so NaviMus's own round picture never shows (the user, build 104: "the old navimus artist page for a split second").
static IMP fz_origMoveToWindow, fz_origWillMoveToWindow, fz_origScrollLayout;
static char kStandInKey, kVeiledKey, kSettledKey;

// The page as last drawn, frozen over it while NaviMus swaps or rebuilds its list: taken before the new frame is
// drawn, so it still shows Frozio's header. It goes once the header has sat still in the new list for a quarter of
// a second (the user's screenshots, build 105: NaviMus's round picture, then both headers, for a moment).
// Only a page fully on screen can be frozen: one still appearing (back from an album) isn't drawn yet, and iOS handed
// over the leaving album page instead (the user's screenshot, build 105). UIKit's own appear state: 2 = appeared.
static BOOL onScreen(UIViewController *page) {
    @try {
        return [[page valueForKey:@"_appearState"] intValue] == 2;
    } @catch (NSException *e) {
        return NO;
    }
}

static void freeze(UIViewController *page) {
    if (!page.view.window || objc_getAssociatedObject(page, &kStandInKey) || !onScreen(page)) return;
    UIView *still = [page.view snapshotViewAfterScreenUpdates:NO];
    if (!still) return;
    still.frame = page.view.bounds;
    still.layer.zPosition = 1000;
    still.userInteractionEnabled = NO;
    [page.view addSubview:still];
    FZLog("artist header: page frozen while NaviMus swaps its list");
    objc_setAssociatedObject(page, &kStandInKey, still, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(page, &kSettledKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakStill = still;
    __weak UIViewController *weakPage = page;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *left = weakStill;   // never left behind
        if (!left) return;
        [left removeFromSuperview];
        UIViewController *p = weakPage;
        if (p && objc_getAssociatedObject(p, &kStandInKey) == left) objc_setAssociatedObject(p, &kStandInKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}

static void thawWhenSettled(UIViewController *page, BOOL moved) {
    UIView *still = objc_getAssociatedObject(page, &kStandInKey);
    if (!still) return;
    if (moved) objc_setAssociatedObject(page, &kSettledKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakPage = page;
    __weak UIView *weakStill = still;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.26 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *p = weakPage;
        UIView *s = weakStill;
        if (!p || !s || objc_getAssociatedObject(p, &kStandInKey) != s) return;
        FZRArtistHeaderUpdate(p);
        if (CACurrentMediaTime() - [objc_getAssociatedObject(p, &kSettledKey) doubleValue] < 0.25) return;
        [s removeFromSuperview];
        objc_setAssociatedObject(p, &kStandInKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}

// In the scroll view's own layout, which runs just before a frame is drawn: a list that hasn't got the header yet
// (new after the list/grid switch, or rebuilt coming back from an album) gets it in the same frame, so NaviMus's own
// header is never on screen (the user, build 104: "make nothing seep through ever again").
static void fz_scrollLayout(UIScrollView *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origScrollLayout)(self, _cmd);
    UIViewController *page = sShownPage;
    if (sPlacing || !page || !self.window || self.bounds.size.height < 300) return;
    UIView *header = objc_getAssociatedObject(page, &kHeaderKey);
    if (header.superview == self || ![self isDescendantOfView:page.view]) return;
    freeze(page);
    sPlacing = YES;
    FZRArtistHeaderUpdate(page);
    sPlacing = NO;
}

// Until the new list has the header, a still copy of ours stands where it was, over the page: SwiftUI lays the new
// list out over a few frames, and NaviMus's round picture showed meanwhile (the user, build 104).
static void fz_willMoveToWindow(UIScrollView *self, SEL _cmd, UIWindow *window) {
    UIViewController *page = sShownPage;
    UIView *header = page ? objc_getAssociatedObject(page, &kHeaderKey) : nil;
    if (!window && header && header.superview == self) freeze(page);
    ((void (*)(id, SEL, id))fz_origWillMoveToWindow)(self, _cmd, window);
}
static void fz_moveToWindow(UIScrollView *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origMoveToWindow)(self, _cmd);
    UIViewController *page = sShownPage;
    if (!self.window || !page || ![self isDescendantOfView:page.view]) return;
    // The page's own list (no scroll view around it) stays invisible from its first frame until it has the header:
    // NaviMus's round picture can't show in it meanwhile (the user, build 104: "still for a split second").
    BOOL topLevel = YES;
    for (UIView *up = self.superview; up && up != page.view; up = up.superview) if ([up isKindOfClass:UIScrollView.class]) { topLevel = NO; break; }
    UIView *header = objc_getAssociatedObject(page, &kHeaderKey);
    // List → grid: NaviMus fades the old list out as the new one comes; the page is frozen as last drawn before the
    // fade is (the user's screenshot, build 105: the page dimmed for a moment).
    if (header && header.superview != self) freeze(page);
    if (topLevel && header && header.superview != self) {
        self.alpha = 0;
        objc_setAssociatedObject(self, &kVeiledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIScrollView *weakScroll = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIScrollView *scroll = weakScroll;   // never left invisible
            if (scroll && objc_getAssociatedObject(scroll, &kVeiledKey)) { scroll.alpha = 1; objc_setAssociatedObject(scroll, &kVeiledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        });
    }
    __weak UIViewController *weak = page;
    CFRunLoopObserverRef observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting, NO, 1999000, ^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
        UIViewController *again = weak;
        if (again.view.window) { [again.view layoutIfNeeded]; FZRArtistHeaderUpdate(again); }
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    CFRelease(observer);
    // Also on the next frames, while SwiftUI fills the new list in.
    for (NSNumber *delay in @[@0.016, @0.05, @0.12]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *again = weak;
            if (again.view.window) FZRArtistHeaderUpdate(again);
        });
    }
}

void FZRArtistHeaderUpdate(UIViewController *vc) {
    if (!FZEnabled(FZRKeyArtistHeader) || !vc.view.window) return;
    UIView *header = objc_getAssociatedObject(vc, &kHeaderKey);
    CGRect block = CGRectZero;
    // Our header covers NaviMus's picture, so it is looked for with ours out of the way.
    BOOL wasHidden = header.hidden;
    header.hidden = YES;
    UIScrollView *scroll = scrollOf(vc.view, &block);
    header.hidden = wasHidden;
    if (!header) {
        if (!scroll) return;   // not (yet) the artist page with the round picture
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            FZHookInstanceMethod(UIScrollView.class, @selector(didMoveToWindow), "v@:", (IMP)fz_moveToWindow, &fz_origMoveToWindow, "artist.header.window");
            FZHookInstanceMethod(UIScrollView.class, @selector(willMoveToWindow:), "v@:@", (IMP)fz_willMoveToWindow, &fz_origWillMoveToWindow, "artist.header.willWindow");
            FZHookInstanceMethod(UIScrollView.class, @selector(layoutSubviews), "v@:", (IMP)fz_scrollLayout, &fz_origScrollLayout, "artist.header.layout");
        });
        header = FZRArtistHeaderMake();
        header.layer.zPosition = 100;
        objc_setAssociatedObject(vc, &kHeaderKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [scroll addSubview:header];
        FZRHeaderShield *shield = [[FZRHeaderShield alloc] initWithTarget:nil action:nil];
        shield.cancelsTouchesInView = NO;
        shield.delaysTouchesEnded = NO;
        [header addGestureRecognizer:shield];
        wire(vc, header);
        load(vc);
        FZLog("artist header: on %@ (%@)", objc_getAssociatedObject(vc, &kNameKey) ?: @"?", NSStringFromClass(scroll.class));
    }
    sShownPage = vc;
    NSString *info = naviMusInfo(vc);
    if (info && ![info isEqualToString:objc_getAssociatedObject(vc, &kInfoKey)]) refresh(vc, nil);
    // The server out of reach when the page opened (the user's screenshot, build 104: a star and "0 Songs"): asked
    // again every 4 s until the picture is there.
    NSDate *tried = objc_getAssociatedObject(vc, &kTriedKey);
    if (!objc_getAssociatedObject(vc, &kPictureKey) && (!tried || -tried.timeIntervalSinceNow > 4)) load(vc);
    hideBar(vc);
    // The heart as NaviMus has it, read again at most once a second (coming back to the page, or loved elsewhere).
    CFTimeInterval now = CACurrentMediaTime();
    if (now - [objc_getAssociatedObject(vc, &kHeartReadKey) doubleValue] > 1) {
        objc_setAssociatedObject(vc, &kHeartReadKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSInteger loved = naviMusLoved(vc);
        if (loved >= 0 && loved != [objc_getAssociatedObject(vc, &kLovedKey) boolValue]) {
            objc_setAssociatedObject(vc, &kLovedKey, @(loved == 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            refresh(vc, nil);
        }
    }
    if (!scroll) return;   // scrolled away (a list's row reused): the header stays where it was put
    if (header.superview != scroll) [scroll addSubview:header];
    CGFloat width = scroll.bounds.size.width;
    CGFloat room = vc.additionalSafeAreaInsets.top;
    CGFloat navTop = scroll.adjustedContentInset.top - room;
    CGFloat needed = FZRArtistHeaderHeight(header, width);
    CGFloat blockBelowTop = CGRectGetMaxY(block);   // NaviMus's header ends here, in content coordinates
    CGFloat wanted = MAX(0, round(needed - navTop - blockBelowTop));
    BOOL moved = fabs(vc.additionalSafeAreaInsets.top - wanted) >= 0.5;
    giveRoom(vc, scroll, wanted);
    CGFloat top = scroll.adjustedContentInset.top;
    CGRect frame = CGRectMake(0, -top, width, top + blockBelowTop);
    if (!CGRectEqualToRect(header.frame, frame)) { header.frame = frame; moved = YES; }
    if (scroll.subviews.lastObject != header) [scroll bringSubviewToFront:header];
    if (objc_getAssociatedObject(scroll, &kVeiledKey)) {
        scroll.alpha = 1;
        objc_setAssociatedObject(scroll, &kVeiledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (header.window) thawWhenSettled(vc, moved);
}
