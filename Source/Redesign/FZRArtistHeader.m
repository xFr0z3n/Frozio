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

NSString *const FZRKeyArtistHeader = @"fz.redesign.artist.header";

static char kHeaderKey, kExtraKey, kLoadedKey, kLovedKey, kNameKey, kInfoKey;

static NSString *pageString(UIViewController *vc, NSString *path) {
    Class bridge = NSClassFromString(@"FZNaviMus");
    SEL sel = NSSelectorFromString(@"pageString:path:");
    return [bridge respondsToSelector:sel] ? ((NSString *(*)(id, SEL, id, id))objc_msgSend)(bridge, sel, vc, path) : nil;
}

static UICollectionView *listOf(UIView *root) {
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithObject:root];
    NSUInteger seen = 0;
    while (walk.count && seen < 200) {
        UIView *view = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        if ([view isKindOfClass:UICollectionView.class] && view.bounds.size.height > 300) return (UICollectionView *)view;
        [walk addObjectsFromArray:view.subviews];
    }
    return nil;
}

// NaviMus's header row: the list's first row, holding the round picture (a square view 100–220 pt across).
static BOOL holdsPicture(UIView *cell) {
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithArray:cell.subviews];
    NSUInteger seen = 0;
    while (walk.count && seen < 40) {
        UIView *view = walk.firstObject;
        [walk removeObjectAtIndex:0];
        seen++;
        CGSize size = view.bounds.size;
        if (size.width >= 100 && size.width <= 220 && fabs(size.width - size.height) < 1) return YES;
        [walk addObjectsFromArray:view.subviews];
    }
    return NO;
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
        return label;
    }
    return nil;
}

static void refresh(UIViewController *vc, UIImage *picture) {
    UIView *header = objc_getAssociatedObject(vc, &kHeaderKey);
    NSDictionary *data = objc_getAssociatedObject(vc, &kLoadedKey);
    NSString *name = objc_getAssociatedObject(vc, &kNameKey);
    if (!header) return;
    objc_setAssociatedObject(vc, &kInfoKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *info = naviMusInfo(vc);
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

static void load(UIViewController *vc) {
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
        objc_setAssociatedObject(page, &kLovedKey, @(artist[@"starred"] != nil), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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

static void wire(UIViewController *vc, UIView *header) {
    __weak UIViewController *weak = vc;
    [FZRArtistHeaderControl(header, 0) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!FZRActivateNaviMusControl(weak, nil, @[@"Shuffle", @"Repeat"])) FZLog("artist header: no shuffle");
    }] forControlEvents:UIControlEventTouchUpInside];
    [FZRArtistHeaderControl(header, 1) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        if (!FZRActivateNaviMusControl(weak, nil, @[@"Play"])) FZLog("artist header: no play");
    }] forControlEvents:UIControlEventTouchUpInside];
    [FZRArtistHeaderControl(header, 2) addAction:[UIAction actionWithHandler:^(UIAction *a) {
        UIViewController *page = weak;
        if (!page) return;
        if (!FZRActivateNaviMusControl(page, nil, @[@"Love", @"Unlove", @"Favourite", @"Unfavourite", @"Favorite", @"Unfavorite"])) {
            FZLog("artist header: no love");
            return;
        }
        BOOL loved = ![objc_getAssociatedObject(page, &kLovedKey) boolValue];
        objc_setAssociatedObject(page, &kLovedKey, @(loved), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        refresh(page, nil);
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

void FZRArtistHeaderUpdate(UIViewController *vc) {
    if (!FZEnabled(FZRKeyArtistHeader) || !vc.view.window) return;
    UICollectionView *list = listOf(vc.view);
    if (!list) return;
    UIView *header = objc_getAssociatedObject(vc, &kHeaderKey);
    UICollectionViewCell *cell = nil;
    if ([list numberOfSections] > 0 && [list numberOfItemsInSection:0] > 0) cell = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    if (!header) {
        if (!cell || !holdsPicture(cell)) return;   // not the artist page with the round picture
        header = FZRArtistHeaderMake();
        header.layer.zPosition = 100;
        objc_setAssociatedObject(vc, &kHeaderKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list addSubview:header];
        wire(vc, header);
        load(vc);
        FZLog("artist header: on %@", objc_getAssociatedObject(vc, &kNameKey) ?: @"?");
    }
    if (header.superview != list) [list addSubview:header];
    if (!objc_getAssociatedObject(vc, &kInfoKey) && naviMusInfo(vc)) {
        objc_setAssociatedObject(vc, &kInfoKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        refresh(vc, nil);
        objc_setAssociatedObject(vc, &kInfoKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!cell) return;   // scrolled away: the header stays where it was put
    CGFloat width = list.bounds.size.width;
    CGFloat extra = [objc_getAssociatedObject(vc, &kExtraKey) doubleValue];
    BOOL applied = fabs(list.contentInset.top - extra) < 0.5;
    CGFloat navTop = list.adjustedContentInset.top - (applied ? extra : list.contentInset.top);
    CGFloat needed = FZRArtistHeaderHeight(header, width);
    CGFloat wanted = MAX(0, round(needed - navTop - cell.frame.size.height));
    if (!applied || fabs(wanted - extra) > 0.5) {
        BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
        UIEdgeInsets inset = list.contentInset;
        inset.top = wanted;
        list.contentInset = inset;
        objc_setAssociatedObject(vc, &kExtraKey, @(wanted), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (atTop) list.contentOffset = CGPointMake(0, -list.adjustedContentInset.top);
    }
    CGFloat top = navTop + wanted;
    CGRect frame = CGRectMake(0, CGRectGetMinY(cell.frame) - top, width, top + cell.frame.size.height);
    if (!CGRectEqualToRect(header.frame, frame)) header.frame = frame;
    [list bringSubviewToFront:header];
}
