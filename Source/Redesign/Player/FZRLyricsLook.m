// See FZRLyricsLook.h.
#import "Redesign/Player/FZRLyricsLook.h"
#import "Redesign/Player/FZRLyricsStyle.h"
#import <objc/message.h>
#import "Settings/Kit/FZModPage.h"
#import "Prefs/FZSettings.h"

NSString *const FZRKeyLyricsLook = @"fz.lyrics.look";

// The sliders' ranges, which a stored look is held to as well (Retrine's).
static const FZRLyricsLook kLeast = {22, 12, 0, 0}, kMost = {40, 40, 2, 2};

static const FZRLyricsLook kPresets[] = {
    {30, 24, 1, 1},        // Frozio: the player's lyrics' size and spacing, with Retrine's soft glow on the sung line
    {34, 24, 1, 1},        // Apple Music: its 34 pt lines, 24 pt apart (Retrine)
    {36, 28, 1, 1},        // Large
    {25, 16, 1, 1},        // Compact
    {30, 24, 0, 0},        // Calm: every line sharp, nothing glows
    {32, 26, 1.4, 1.6},    // Vivid
};

NSArray<NSString *> *FZRLyricsLookPresetNames(void) {
    return @[@"Frozio", @"Apple Music", @"Large", @"Compact", @"Calm", @"Vivid"];
}

FZRLyricsLook FZRLyricsLookPreset(NSUInteger index) {
    return kPresets[MIN(index, sizeof(kPresets) / sizeof(*kPresets) - 1)];
}

static CGFloat held(CGFloat value, CGFloat least, CGFloat most) {
    return isfinite(value) ? MAX(least, MIN(most, value)) : least;
}

static CGFloat stored(NSDictionary *look, NSString *name, CGFloat fallback, CGFloat least, CGFloat most) {
    id value = look[name];
    return [value isKindOfClass:NSNumber.class] ? held([value doubleValue], least, most) : fallback;
}

// Only the radius grew with the setting (6 → 12 pt at the same 45 %): a wider glow spread thinner, and 100, 150 and
// 200 % looked nearly alike (the user, build 108). Now the brightness grows with it too: 45 → 68 → 90 % for a white
// glow, its radius 6 → 7.5 → 9 pt.
CGFloat FZRGlowRadius(CGFloat base, CGFloat glow) { return base * (0.5 + 0.5 * glow); }
float FZRGlowOpacity(float full, CGFloat glow) { return (float)MIN(1.0, full * glow); }

FZRLyricsLook FZRLyricsLookNow(void) {
    FZRLyricsLook look = kPresets[1];   // Apple Music until another is picked (the user, build 104)
    NSDictionary *saved = [[FZSettings defaults] dictionaryForKey:FZRKeyLyricsLook];
    if (![saved isKindOfClass:NSDictionary.class]) return look;
    look.size = stored(saved, @"size", look.size, kLeast.size, kMost.size);
    look.spacing = stored(saved, @"spacing", look.spacing, kLeast.spacing, kMost.spacing);
    look.blur = stored(saved, @"blur", look.blur, kLeast.blur, kMost.blur);
    look.glow = stored(saved, @"glow", look.glow, kLeast.glow, kMost.glow);
    return look;
}

void FZRSetLyricsLook(FZRLyricsLook look) {
    [[FZSettings defaults] setObject:@{
        @"size": @(round(held(look.size, kLeast.size, kMost.size))),
        @"spacing": @(round(held(look.spacing, kLeast.spacing, kMost.spacing))),
        @"blur": @(held(look.blur, kLeast.blur, kMost.blur)),
        @"glow": @(held(look.glow, kLeast.glow, kMost.glow)),
    } forKey:FZRKeyLyricsLook];
}

static BOOL same(CGFloat a, CGFloat b) { return fabs(a - b) < 0.01; }

NSInteger FZRLyricsLookPresetIndex(FZRLyricsLook look) {
    for (NSUInteger i = 0; i < sizeof(kPresets) / sizeof(*kPresets); i++) {
        FZRLyricsLook p = kPresets[i];
        if (same(look.size, p.size) && same(look.spacing, p.spacing) && same(look.blur, p.blur) && same(look.glow, p.glow)) return (NSInteger)i;
    }
    return -1;
}

NSString *FZRLyricsLookKey(void) {
    FZRLyricsLook look = FZRLyricsLookNow();
    return [NSString stringWithFormat:@"%.0f/%.0f/%.2f/%.2f", look.size, look.spacing, look.blur, look.glow];
}

#pragma mark - the page

// A few lines drawn the way the player draws them: the middle one sung (bright, glowing), the others dimmed and
// blurred by how far they are from it. Redrawn whenever a slider or preset changes the look.
@interface FZRLyricsLookPreview : UIView
- (void)refresh;
@end

@implementation FZRLyricsLookPreview {
    NSArray<UILabel *> *_labels;
    NSArray<UIView *> *_holders;
}

static NSArray<NSString *> *sampleLines(void) {
    return @[@"I been up for days", @"Every word is lit as it's sung", @"And the rest wait their turn", @"Softly out of focus"];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.blackColor;
    self.layer.cornerRadius = 18;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    NSMutableArray *labels = [NSMutableArray array], *holders = [NSMutableArray array];
    for (NSString *text in sampleLines()) {
        UIView *holder = [UIView new];
        UILabel *label = [UILabel new];
        label.text = text;
        label.numberOfLines = 0;
        [holder addSubview:label];
        [self addSubview:holder];
        Class cls = NSClassFromString(@"CAFilter");
        SEL make = NSSelectorFromString(@"filterWithType:");
        if ([cls respondsToSelector:make]) holder.layer.filters = @[((id (*)(id, SEL, NSString *))objc_msgSend)(cls, make, @"gaussianBlur")];
        [labels addObject:label];
        [holders addObject:holder];
    }
    _labels = labels;
    _holders = holders;
    [self refresh];
    return self;
}

- (void)refresh {
    FZRLyricsLook look = FZRLyricsLookNow();
    FZRLyricsStyle *style = FZRLyricsStyle.current;
    UIFont *font = [style fontOfSize:look.size] ?: [UIFont systemFontOfSize:look.size weight:UIFontWeightBold];
    for (NSUInteger i = 0; i < _labels.count; i++) {
        UILabel *label = _labels[i];
        BOOL sung = i == 1;
        label.font = font;
        label.textColor = sung ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:style.dim > 0 ? style.dim : 0.3];
        label.layer.shadowColor = (style.glow ?: UIColor.whiteColor).CGColor;
        label.layer.shadowOffset = CGSizeZero;
        label.layer.shadowRadius = FZRGlowRadius(style.glow ? style.glowRadius : 6, look.glow);
        label.layer.shadowOpacity = sung && look.glow > 0 ? FZRGlowOpacity(style.glow ? 1 : 0.45f, look.glow) : 0;
        NSInteger distance = labs((NSInteger)i - 1);
        [_holders[i].layer setValue:@(MIN(6 * MAX(1, look.blur), 1.4 * look.blur * style.blur * distance)) forKeyPath:@"filters.gaussianBlur.inputRadius"];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    FZRLyricsLook look = FZRLyricsLookNow();
    CGFloat width = self.bounds.size.width - 48, y = 24;
    for (NSUInteger i = 0; i < _labels.count; i++) {
        CGFloat height = ceil([_labels[i] sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
        _holders[i].frame = CGRectMake(12, y - 12, width + 24, height + 24);
        _labels[i].frame = CGRectMake(12, 12, width, height);
        y += height + look.spacing;
    }
}

- (CGSize)sizeThatFits:(CGSize)size {
    FZRLyricsLook look = FZRLyricsLookNow();
    CGFloat width = size.width - 48, y = 24;
    for (UILabel *label in _labels) y += ceil([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) + look.spacing;
    return CGSizeMake(size.width, y - look.spacing + 24);
}
@end

@interface FZRLyricsLookSettingsPage : FZModPage
@property (nonatomic) BOOL presetPicked;
@end

@implementation FZRLyricsLookSettingsPage {
    FZRLyricsLookPreview *_preview;
    UIView *_header;
    NSString *_shown;
}
@synthesize presetPicked = _presetPicked;

- (void)viewDidLoad {
    [super viewDidLoad];
    _shown = FZRLyricsLookKey();
    _header = [UIView new];
    _preview = [FZRLyricsLookPreview new];
    [_header addSubview:_preview];
    [self sizeHeader];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(lookChanged) name:NSUserDefaultsDidChangeNotification object:nil];
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

// Only the preview and the Preset row's value: the table isn't reloaded, so a slider isn't rebuilt under the finger.
- (void)lookChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *now = FZRLyricsLookKey();
        if ([now isEqualToString:self->_shown]) return;
        self->_shown = now;
        [self->_preview refresh];
        [self sizeHeader];
        NSIndexPath *preset = [NSIndexPath indexPathForRow:0 inSection:0];
        if ([self.tableView numberOfSections] && [self.tableView numberOfRowsInSection:0])
            [self.tableView reloadRowsAtIndexPaths:@[preset] withRowAnimation:UITableViewRowAnimationNone];
        // A preset picked: the sliders show its values.
        if (self->_presetPicked) {
            self->_presetPicked = NO;
            [self.tableView reloadData];
        }
    });
}

- (void)sizeHeader {
    CGFloat width = self.tableView.bounds.size.width ?: UIScreen.mainScreen.bounds.size.width;
    CGFloat inset = 20;
    CGSize fit = [_preview sizeThatFits:CGSizeMake(width - 2 * inset, CGFLOAT_MAX)];
    _preview.frame = CGRectMake(inset, 12, width - 2 * inset, fit.height);
    CGRect frame = CGRectMake(0, 0, width, fit.height + 24);
    if (self.tableView.tableHeaderView == _header && CGRectEqualToRect(_header.frame, frame)) return;
    _header.frame = frame;
    self.tableView.tableHeaderView = _header;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (fabs(_header.bounds.size.width - self.tableView.bounds.size.width) > 0.5) [self sizeHeader];
}
@end

UIViewController *FZRLyricsLookPage(void) {
    __block __weak FZRLyricsLookSettingsPage *weakPage = nil;
    FZModRow *preset = FZMenuRow(@"Preset", FZRLyricsLookPresetNames(), ^NSString *{
        NSInteger index = FZRLyricsLookPresetIndex(FZRLyricsLookNow());
        return index >= 0 ? FZRLyricsLookPresetNames()[index] : @"Custom";
    }, ^(NSInteger index) {
        weakPage.presetPicked = YES;
        FZRSetLyricsLook(FZRLyricsLookPreset(index));
    });
    FZModRow *size = FZSliderRow(@"Text size", nil, kLeast.size, kMost.size, 1,
        ^double { return FZRLyricsLookNow().size; },
        ^(double value) { FZRLyricsLook look = FZRLyricsLookNow(); look.size = value; FZRSetLyricsLook(look); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f pt", value]; });
    FZModRow *spacing = FZSliderRow(@"Line spacing", nil, kLeast.spacing, kMost.spacing, 1,
        ^double { return FZRLyricsLookNow().spacing; },
        ^(double value) { FZRLyricsLook look = FZRLyricsLookNow(); look.spacing = value; FZRSetLyricsLook(look); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f pt", value]; });
    FZModRow *blur = FZSliderRow(@"Blur", @"How out of focus the lines away from the sung one are.", kLeast.blur, kMost.blur, 0.1,
        ^double { return FZRLyricsLookNow().blur; },
        ^(double value) { FZRLyricsLook look = FZRLyricsLookNow(); look.blur = value; FZRSetLyricsLook(look); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value * 100]; });
    FZModRow *glow = FZSliderRow(@"Glow", @"How strongly the sung line glows.", kLeast.glow, kMost.glow, 0.1,
        ^double { return FZRLyricsLookNow().glow; },
        ^(double value) { FZRLyricsLook look = FZRLyricsLookNow(); look.glow = value; FZRSetLyricsLook(look); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value * 100]; });
    FZRLyricsLookSettingsPage *page = [[FZRLyricsLookSettingsPage alloc] initWithTitle:@"Lyrics look" intro:nil
        sections:@[FZNotedSection(@"Look", @[preset, size, spacing, blur, glow], @"The player's lyrics change at once. Presets after Retrine's.")] footer:nil];
    weakPage = page;
    return page;
}
