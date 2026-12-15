// FZRLightAccentText (also any pill NaviMus draws white, whatever the accent): NaviMus fills its prominent pills with the accent and draws their label and icon in white: the
// selected Search filter ("Albums"), the artist page's Play. With a white or very light accent they vanish (the user's
// screenshots, builds 60/61: empty white pills). While the accent is light, whatever sits inside such a pill (a
// sibling of a capsule-shaped SwiftUI shape, within its frame) draws in difference blend: white on the light pill
// comes out dark. Nothing changes with a darker accent, and nothing outside a pill is touched.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/FZHook.h"
#import "Core/FZLog.h"
#import "Redesign/FZRAppLook.h"
#import "Redesign/Kit/FZRTokens.h"

static IMP fz_origLayout;
static char kMarkedKey, kLastScanKey;

static BOOL accentIsLight(void) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![FZRAccent() getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.75;
}

static BOOL isShape(UIView *view) { return [NSStringFromClass(view.class) containsString:@"ShapeHitTestingView"]; }
static BOOL isContent(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    return [name containsString:@"DrawingView"] || [name containsString:@"ShapeHitTestingView"] || [name containsString:@"GraphicsView"];
}

static BOOL isPill(UIView *view) {
    CGSize size = view.bounds.size;
    return isShape(view) && size.height >= 28 && size.height <= 64 && size.width >= size.height * 1.5 && !view.hidden && view.alpha > 0.5;
}

// The pill's own colour, read at its left end (where no label sits): NaviMus also draws some pills white whatever
// the accent (a playlist's Play, the user's screenshot, build 87: an empty white pill with a cyan accent).
static char kPillLightKey, kPillCheckedKey;
static BOOL pillIsLight(UIView *pill) {
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *checked = objc_getAssociatedObject(pill, &kPillCheckedKey);
    if (checked && now - checked.doubleValue < 1.0) return [objc_getAssociatedObject(pill, &kPillLightKey) boolValue];
    // SwiftUI draws the fill in one of the pill's containers (the hit-testing view itself draws nothing): the nearest
    // that draws anything there is rendered at one point near the pill's left end, where no label sits. On a
    // playlist's page it's the pill's own container; on the artist page's header one further up (device, build 91).
    BOOL light = NO, found = NO;
    UIView *host = pill.superview;
    for (NSUInteger level = 0; host && level < 4 && !found; level++, host = host.superview) {
        if (host.bounds.size.height > 2000 || [host isKindOfClass:UIWindow.class]) break;
        CGPoint point = [pill convertPoint:CGPointMake(MIN(8, pill.bounds.size.width / 4), pill.bounds.size.height / 2) toView:host];
        unsigned char pixel[4] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (!context) break;
        CGContextTranslateCTM(context, -point.x, -point.y);
        [host.layer renderInContext:context];
        CGContextRelease(context);
        CGFloat alpha = pixel[3] / 255.0;
        if (alpha <= 0.5) continue;
        found = YES;
        light = (0.2126 * pixel[0] + 0.7152 * pixel[1] + 0.0722 * pixel[2]) / 255.0 / alpha > 0.75;
#ifdef FROZIO_DEBUG
        if (!objc_getAssociatedObject(pill, &kPillCheckedKey)) FZLog("light accent pills: pill %@ is %@ (read %lu up)", NSStringFromCGRect([pill convertRect:pill.bounds toView:nil]), light ? @"light" : @"dark", (unsigned long)level + 1);
#endif
    }
#ifdef FROZIO_DEBUG
    if (!found && !objc_getAssociatedObject(pill, &kPillCheckedKey)) FZLog("light accent pills: pill %@ has no fill in its 4 nearest containers", NSStringFromCGRect([pill convertRect:pill.bounds toView:nil]));
#endif
    objc_setAssociatedObject(pill, &kPillCheckedKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(pill, &kPillLightKey, @(light), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return light;
}

// Whether what's drawn in a view (a label, an icon) is light: only a light label on a light pill is inverted. A dark
// label on a white pill is already readable, and difference blend would have turned it white.
static char kContentLightKey, kContentCheckedKey;
static BOOL contentIsLight(UIView *view) {
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *checked = objc_getAssociatedObject(view, &kContentCheckedKey);
    if (checked && now - checked.doubleValue < 1.0) return [objc_getAssociatedObject(view, &kContentLightKey) boolValue];
    size_t width = MAX(1, MIN(64, (size_t)ceil(view.bounds.size.width))), height = MAX(1, MIN(64, (size_t)ceil(view.bounds.size.height)));
    unsigned char *pixels = calloc(width * height * 4, 1);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = pixels ? CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast) : NULL;
    CGColorSpaceRelease(space);
    double sum = 0, weight = 0;
    if (context) {
        CGContextScaleCTM(context, width / MAX(1, view.bounds.size.width), height / MAX(1, view.bounds.size.height));
        [view.layer renderInContext:context];
        CGContextRelease(context);
        for (size_t i = 0; i < width * height; i++) {
            double a = pixels[i * 4 + 3] / 255.0;
            if (a < 0.3) continue;
            sum += (0.2126 * pixels[i * 4] + 0.7152 * pixels[i * 4 + 1] + 0.0722 * pixels[i * 4 + 2]) / 255.0 / a;
            weight += 1;
        }
    }
    free(pixels);
    BOOL light = weight > 0 && sum / weight > 0.7;
    objc_setAssociatedObject(view, &kContentCheckedKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kContentLightKey, @(light), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return light;
}

// A colour matrix that draws whatever the label draws in near black, its alpha kept. Difference blend (before build
// 92) blends with what's under the label in its own render group, and NaviMus's fill isn't always in it: the
// artist page's Play stayed an empty white pill (device, build 91).
typedef struct { float m[20]; } FZDarkMatrix;
static id darkFilter(void) {
    static id filter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = NSClassFromString(@"CAFilter");
        SEL make = NSSelectorFromString(@"filterWithType:");
        if (![cls respondsToSelector:make]) return;
        filter = ((id (*)(id, SEL, NSString *))objc_msgSend)(cls, make, @"colorMatrix");
        FZDarkMatrix dark = {{0, 0, 0, 0, 0.08,   0, 0, 0, 0, 0.08,   0, 0, 0, 0, 0.08,   0, 0, 0, 1, 0}};
        @try {
            [filter setValue:[NSValue valueWithBytes:&dark objCType:"{CAColorMatrix=ffffffffffffffffffff}"] forKey:@"inputColorMatrix"];
        } @catch (NSException *e) {
            FZLogError("light accent pills: the colour matrix was refused (%@)", e.name);
            filter = nil;
        }
    });
    return filter;
}

static void setMarked(UIView *view, BOOL on) {
    BOOL marked = objc_getAssociatedObject(view, &kMarkedKey) != nil;
    if (on == marked) return;
    id dark = darkFilter();
    if (dark) view.layer.filters = on ? @[dark] : nil;
    else view.layer.compositingFilter = on ? @"differenceBlendMode" : nil;
    objc_setAssociatedObject(view, &kMarkedKey, on ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FZLog("light accent pills: %@ %@ at %@", on ? @"darkened" : @"restored", NSStringFromClass(view.class), NSStringFromCGRect([view convertRect:view.bounds toView:nil]));
}

static void scan(UIView *view, BOOL light, NSInteger depth, NSUInteger *budget) {
    if (depth > 40 || *budget == 0) return;
    NSArray<UIView *> *subs = view.subviews;
    NSMutableArray<UIView *> *pills = nil;
    for (UIView *sub in subs) {
        if (!isPill(sub) || !(light || pillIsLight(sub))) continue;
        if (!pills) pills = [NSMutableArray array];
        [pills addObject:sub];
    }
    for (UIView *sub in subs) {
        (*budget)--;
        BOOL inside = NO;
        if (pills && !isPill(sub) && isContent(sub)) {
            for (UIView *pill in pills) {
                if (CGRectContainsRect(CGRectInset(pill.frame, -1, -1), sub.frame)) { inside = contentIsLight(sub); break; }
            }
        }
        setMarked(sub, inside);
        scan(sub, light, depth + 1, budget);
    }
}

static void fz_layout(UIScrollView *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origLayout)(self, _cmd);
    // At most a few times a second per list: lists lay out on every frame while scrolling.
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *last = objc_getAssociatedObject(self, &kLastScanKey);
    if (last && now - last.doubleValue < 0.25) return;
    objc_setAssociatedObject(self, &kLastScanKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSUInteger budget = 4000;
    scan(self, accentIsLight(), 0, &budget);
    // SwiftUI may draw the pill a moment after the layout: once more shortly after.
    __weak UIScrollView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIScrollView *list = weakSelf;
        if (!list) return;
        NSUInteger more = 4000;
        scan(list, accentIsLight(), 0, &more);
    });
}

void FZRInstallLightAccentText(void) {
    if (!FZRRedesignActive()) return;
    BOOL ok = FZHookInstanceMethodNamed(@"SwiftUI.HostingScrollView", @"layoutSubviews", "v@:", (IMP)fz_layout, &fz_origLayout, "redesign.lightAccentPills");
    FZLog("light accent pills: %@", ok ? @"installed" : @"NOT installed");
}
