// Adapted from taurus/tweak/Sources/Redesigned/Album/AlbumHeader.x, AlbumField.x, AlbumRows.x and Kit/SGRHeaderInfo.m,
// SGRActionRow.m @ fe3211c (GPL-3.0). See FZRAlbumPage.h.
#import <MediaPlayer/MediaPlayer.h>
#import <objc/message.h>
#import "Redesign/Player/FZRAnimatedCovers.h"
#import "Prefs/FZSettings.h"
#import "Redesign/Player/FZRQueue.h"
#import "Redesign/Data/FZRExplicit.h"
#import "Redesign/Album/FZRAlbumPage.h"
#import "Redesign/Data/FZServer.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Redesign/Kit/FZRField.h"
#import "Redesign/Kit/FZRReveal.h"
#import "Redesign/Kit/FZGlass.h"
#import "Redesign/Kit/FZRGlass.h"
#import "Redesign/Kit/FZRRoundButton.h"
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/FZRBarButtons.h"
#import "Redesign/FZRNaviMusControls.h"
#import "Redesign/FZRTap.h"
#import "Settings/Kit/FZModPage.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZRemote.h"
#import "Core/FZLog.h"

NSString *const FZRKeyCircleBack = @"fz.redesign.circle.back";
NSString *const FZRKeyCircleMore = @"fz.redesign.circle.more";
NSString *const FZRKeyCircleActions = @"fz.redesign.circle.actions";
NSString *const FZRKeyAlbumShuffle = @"fz.redesign.album.shuffle";
NSString *const FZRKeyAlbumDownload = @"fz.redesign.album.download";
NSString *const FZRKeyAlbumButton = @"fz.redesign.album.button";

static NSInteger albumButton(void) {
    NSInteger choice = [[FZSettings defaults] integerForKey:FZRKeyAlbumButton];
    return choice >= 0 && choice <= 2 ? choice : 0;
}
NSString *const FZRKeyAlbumMeta = @"fz.redesign.album.meta";
NSString *const FZRKeyPlaylistPage = @"fz.redesign.playlist.page";

// SGRHeaderInfo.m / AlbumHeader.x / AlbumField.x / SGRActionRow.m values.
static const CGFloat kSide = 20, kPlayWidth = 148, kRowSpacing = 16, kRowAbove = 16, kInfoBottom = 14;
static const CGFloat kTitleRise = 56, kDissolve = 0.46, kTopScrim = 140, kTopScrimAlpha = 0.28;
static const CGFloat kCorner = 16, kCapsuleLead = 4, kGlyphSide = 44, kCapsuleTrail = 20;
static const UIEdgeInsets kBleed = {600, 0, 600, 0};
// The hero's height over the page's width: the cover fills the top down to 56 pt under the title's top
// (measured on chroma.pw's album page at 390 pt: 472 pt).
static const CGFloat kHeroAspect = 1.21;
static const CGFloat kHairline = 0.5;
static const CGFloat kScrollBlur = 24;   // the cover's blur once half the hero has scrolled by

#pragma mark - pieces

// SGRPlayCapsule: white, the glyph in a 44 pt box 4 pt in, the word 20 pt from the end, both in the field's
// colour; Subheadline semibold up to Large.
@interface FZRPlayCapsule : UIControl
@property (nonatomic, copy) UIColor *contentColor;
@property (nonatomic) BOOL playing;
@end

@implementation FZRPlayCapsule {
    UILabel *_title;
    UIImageView *_glyph;
}
- (instancetype)init {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.backgroundColor = UIColor.whiteColor;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _glyph = [UIImageView new];
    _glyph.contentMode = UIViewContentModeCenter;
    _title = [UILabel new];
    _title.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightSemibold, UIContentSizeCategoryLarge);
    [self addSubview:_glyph];
    [self addSubview:_title];
    _contentColor = UIColor.blackColor;
    self.playing = NO;
    return self;
}
- (void)setPlaying:(BOOL)playing {
    _playing = playing;
    _glyph.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightBold]];
    _title.text = playing ? @"Pause" : @"Play";
    self.accessibilityLabel = _title.text;
    [self setNeedsLayout];
}
- (void)setContentColor:(UIColor *)contentColor {
    _contentColor = [contentColor copy];
    _glyph.tintColor = contentColor;
    _title.textColor = contentColor;
}
- (CGFloat)naturalWidth {
    return kCapsuleLead + kGlyphSide + ceil([_title sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width) + kCapsuleTrail;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    self.layer.cornerRadius = b.size.height / 2;
    CGFloat lead = kCapsuleLead + MAX(0, round((b.size.width - [self naturalWidth]) / 2));
    _glyph.frame = CGRectMake(lead, round((b.size.height - kGlyphSide) / 2), kGlyphSide, kGlyphSide);
    CGSize text = [_title sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    _title.frame = CGRectMake(CGRectGetMaxX(_glyph.frame), round((b.size.height - text.height) / 2),
                              MAX(0, b.size.width - kCapsuleTrail - CGRectGetMaxX(_glyph.frame)), text.height);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    FZRAnimate(FZRMotionPress, ^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity; }, nil);
}
@end

// Three bars in the accent beside the playing row's title, moving while the sound plays.
@interface FZRPlayingBars : UIView
@property (nonatomic) BOOL moving;
@end

@implementation FZRPlayingBars {
    NSArray<CALayer *> *_bars;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    NSMutableArray *bars = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        CALayer *bar = [CALayer layer];
        bar.anchorPoint = CGPointMake(0.5, 1);
        bar.cornerRadius = 1;
        [self.layer addSublayer:bar];
        [bars addObject:bar];
    }
    _bars = bars;
    // Never the greyed tint UIKit gives while a menu or sheet is up: it could stay grey after (the user, build 101's
    // screenshot: grey bars beside a blue title).
    self.tintAdjustmentMode = UIViewTintAdjustmentModeNormal;
    // UIKit drops a view's animations when the app goes to the background; start them again on return (device,
    // build 46: the bars stood still after leaving the app and coming back).
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(restartMoving) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(restartMoving) name:UIApplicationWillEnterForegroundNotification object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)restartMoving {
    if (!_moving) return;
    _moving = NO;
    self.moving = YES;
}
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(14, 13); }
- (void)tintColorDidChange {
    [super tintColorDidChange];
    for (CALayer *bar in _bars) bar.backgroundColor = self.tintColor.CGColor;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = 3, gap = 2.5, h = self.bounds.size.height;
    static const CGFloat rest[3] = {0.55, 1.0, 0.4};
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < _bars.count; i++) {
        _bars[i].bounds = CGRectMake(0, 0, w, h);
        _bars[i].position = CGPointMake(w / 2 + i * (w + gap), h);
        _bars[i].backgroundColor = self.tintColor.CGColor;
        if (!_moving) _bars[i].transform = CATransform3DMakeScale(1, rest[i], 1);
    }
    [CATransaction commit];
}
- (void)setMoving:(BOOL)moving {
    if (_moving == moving && (moving == ([_bars.firstObject animationForKey:@"bounce"] != nil))) return;
    _moving = moving;
    static const CGFloat periods[3] = {0.47, 0.39, 0.53};
    for (NSUInteger i = 0; i < _bars.count; i++) {
        [_bars[i] removeAnimationForKey:@"bounce"];
        // Moving even with Reduce Motion on, as chroma.pw's do (three small bars).
        if (!moving) continue;
        CAKeyframeAnimation *bounce = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale.y"];
        bounce.values = @[@0.3, @1.0, @0.5, @0.85, @0.3];
        bounce.duration = periods[i] * 4;
        bounce.repeatCount = HUGE_VALF;
        bounce.calculationMode = kCAAnimationCubic;
        bounce.removedOnCompletion = NO;
        [_bars[i] addAnimation:bounce forKey:@"bounce"];
    }
    [self setNeedsLayout];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && _moving) { _moving = NO; self.moving = YES; }   // animations are dropped off-window
}
@end

#pragma mark - header

@interface FZRAlbumHeader : UIView
@property (nonatomic, readonly) UIImageView *picture;
@property (nonatomic, readonly) FZRAnimatedCoverView *motion;   // the album's animated cover over the picture, when found
@property (nonatomic, readonly) UILabel *title, *artist, *meta;
@property (nonatomic, readonly) FZRRoundButton *shuffle, *download;
@property (nonatomic, readonly) FZRPlayCapsule *play;
@property (nonatomic, strong) UIColor *fieldColor;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation FZRAlbumHeader {
    CAGradientLayer *_scrim, *_dissolve;
    UIView *_fades;   // the scrim and the dissolve, over the picture and never blurred with it
}

static UILabel *infoLabel(UIFont *font, UIColor *color, NSInteger lines) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = lines;
    return label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _picture = [UIImageView new];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.clipsToBounds = YES;
    [self addSubview:_picture];
    // Under the scrim and the dissolve (the picture's own sublayers), so the video fades into the field as the cover does.
    _motion = [[FZRAnimatedCoverView alloc] initWithFrame:_picture.bounds];
    _motion.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_picture insertSubview:_motion atIndex:0];
    [_motion.layer removeFromSuperlayer];
    [_picture.layer insertSublayer:_motion.layer atIndex:0];
    // The scrim and the dissolve into the field lie over the picture in a view of their own: blurred along with the
    // picture (scrolling), the dissolve's last rows took the cover's light and ended in a straight line above the
    // field (the user, build 62). Only the cover and its video are blurred; the fade always ends in the field.
    _fades = [UIView new];
    _fades.userInteractionEnabled = NO;
    [self addSubview:_fades];
    _scrim = [CAGradientLayer layer];
    NSMutableArray *scrimColors = [NSMutableArray array], *scrimLocations = [NSMutableArray array];
    for (int i = 0; i <= 12; i++) {   // eased too, for the same reason
        CGFloat t = i / 12.0, eased = t * t * (3 - 2 * t);
        [scrimColors addObject:(id)[UIColor colorWithWhite:0 alpha:kTopScrimAlpha * (1 - eased)].CGColor];
        [scrimLocations addObject:@(t)];
    }
    _scrim.colors = scrimColors;
    _scrim.locations = scrimLocations;
    [_fades.layer addSublayer:_scrim];
    _dissolve = [CAGradientLayer layer];
    [_fades.layer addSublayer:_dissolve];
    _title = infoLabel(FZRFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryExtraLarge), FZRPrimary(), 2);
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    _artist = infoLabel(FZRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryExtraLarge), FZRSecondary(), 1);
    _artist.userInteractionEnabled = YES;
    _artist.accessibilityTraits = UIAccessibilityTraitButton;
    // chroma.pw draws the genre · type · year line semibold at about 90 % white (measured on its album page),
    // not taurus's tertiary regular.
    _meta = infoLabel(FZRFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryExtraLarge),
                      [UIColor colorWithWhite:1 alpha:0.9], 1);
    for (UIView *v in @[_title, _artist, _meta]) [self addSubview:v];
    _shuffle = [[FZRRoundButton alloc] initWithSymbol:@"shuffle" pointSize:19 weight:UIImageSymbolWeightSemibold label:@"Shuffle"];
    _download = [[FZRRoundButton alloc] initWithSymbol:@"arrow.down" pointSize:19 weight:UIImageSymbolWeightSemibold label:@"Download"];
    _play = [FZRPlayCapsule new];
    for (UIView *v in @[_shuffle, _play, _download]) [self addSubview:v];
    self.fieldColor = FZRNeutralField();
    return self;
}

- (void)setFieldColor:(UIColor *)fieldColor {
    _fieldColor = fieldColor;
    // Eased (smoothstep), not linear: a linear fade stops changing abruptly where it meets the field, and the eye
    // reads that kink as a faint line (measured in the user's screenshot, build 70). Smoothstep's slope is zero at both
    // ends, so the fade starts and settles without an edge.
    NSMutableArray *colors = [NSMutableArray array], *locations = [NSMutableArray array];
    for (int i = 0; i <= 16; i++) {
        CGFloat t = i / 16.0, eased = t * t * (3 - 2 * t);
        [colors addObject:(id)[fieldColor colorWithAlphaComponent:eased].CGColor];
        [locations addObject:@(t)];
    }
    _dissolve.colors = colors;
    _dissolve.locations = locations;
    _play.contentColor = fieldColor;
}

- (NSArray<UILabel *> *)shownLabels {
    NSMutableArray *shown = [NSMutableArray array];
    for (UILabel *label in @[_title, _artist, _meta]) if (label.text.length && !label.hidden) [shown addObject:label];
    return shown;
}

- (CGFloat)gapAfter:(UILabel *)label {
    return label == _artist ? 4 : 2;
}

- (CGFloat)infoHeightForWidth:(CGFloat)width {
    CGFloat text = width - 2 * kSide, height = 0;
    UILabel *previous = nil;
    for (UILabel *label in [self shownLabels]) {
        if (previous) height += [self gapAfter:previous];
        height += ceil([label sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
        previous = label;
    }
    if (previous) height += kRowAbove;
    return height + FZRActionHeight;
}

- (CGFloat)heroHeightForWidth:(CGFloat)width {
    return round(width * kHeroAspect);
}

// The title's top sits 56 pt above the hero's bottom (SGRHeaderInfoTitleRise).
- (CGFloat)heightForWidth:(CGFloat)width {
    return [self heroHeightForWidth:width] - kTitleRise + [self infoHeightForWidth:width] + kInfoBottom;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, text = width - 2 * kSide;
    CGFloat hero = [self heroHeightForWidth:width];
    if (!_picture.layer.animationKeys.count && CGRectGetMinY(_picture.frame) >= 0) _picture.frame = CGRectMake(0, 0, width, hero);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fades.frame = _picture.frame;
    _scrim.frame = CGRectMake(0, 0, _picture.bounds.size.width, MIN(kTopScrim, hero));
    CGFloat fade = round(_picture.bounds.size.height * kDissolve);
    _dissolve.frame = CGRectMake(0, _picture.bounds.size.height - fade, _picture.bounds.size.width, fade);
    [CATransaction commit];

    CGFloat y = hero - kTitleRise;
    UILabel *previous = nil;
    for (UILabel *label in @[_title, _artist, _meta]) {
        if (![[self shownLabels] containsObject:label]) { label.frame = CGRectZero; continue; }
        if (previous) y += [self gapAfter:previous];
        CGFloat h = ceil([label sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
        label.frame = CGRectMake(kSide, y, text, h);
        y += h;
        previous = label;
    }
    if (previous) y += kRowAbove;
    CGFloat side = FZRActionHeight;
    BOOL shuffle = !_shuffle.hidden, download = !_download.hidden;
    CGFloat play = MIN(MAX(kPlayWidth, [_play naturalWidth]), MAX(0, text - 2 * (side + kRowSpacing)));
    CGFloat x = round((width - play) / 2);
    _play.frame = CGRectMake(x, y, play, side);
    if (shuffle) _shuffle.frame = CGRectMake(x - kRowSpacing - side, y, side, side);
    if (download) _download.frame = CGRectMake(x + play + kRowSpacing, y, side, side);
}

// Pulled down, the cover stretches from its top, as the redesign's hero does.
- (void)stretchBy:(CGFloat)pull {
    CGFloat width = self.bounds.size.width, hero = [self heroHeightForWidth:width];
    _picture.frame = pull > 0 ? CGRectMake(-pull / 2, -pull, width + pull, hero + pull) : CGRectMake(0, 0, width, hero);
    // chroma.pw's album page blurs the cover as the list scrolls over it (the user, build 42): none at the top, up to
    // kScrollBlur once half the hero has gone by.
    CGFloat progress = pull < 0 ? MIN(1, -pull / (hero * 0.5)) : 0;
    [self blurPicture:progress * kScrollBlur];
    [self setNeedsLayout];
}

- (void)blurPicture:(CGFloat)radius {
    CALayer *layer = _picture.layer;
    if (radius < 0.25) {
        if (layer.filters.count) layer.filters = nil;
        return;
    }
    if (!layer.filters.count) {
        Class cls = NSClassFromString(@"CAFilter");
        SEL make = NSSelectorFromString(@"filterWithType:");
        if (![cls respondsToSelector:make]) return;
        id filter = ((id (*)(id, SEL, NSString *))objc_msgSend)(cls, make, @"gaussianBlur");
        [filter setValue:@YES forKey:@"inputNormalizeEdges"];
        layer.filters = @[filter];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [layer setValue:@(radius) forKeyPath:@"filters.gaussianBlur.inputRadius"];
    [CATransaction commit];
}
@end

#pragma mark - track row

@interface FZRTrackCell : UITableViewCell
@property (nonatomic, readonly) UILabel *name, *artists;
@property (nonatomic, readonly) UIImageView *explicitBadge;
@property (nonatomic, readonly) UIButton *more;
@property (nonatomic, readonly) FZRPlayingBars *bars;
@property (nonatomic, readonly) UIImageView *cover;   // playlists: each song's cover at the row's start
@property (nonatomic, copy) NSString *coverID;
- (void)showPlaying:(BOOL)current moving:(BOOL)moving;
@end

@implementation FZRTrackCell {
    UIView *_hairline;
    BOOL _current;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    UIView *pressed = [UIView new];
    pressed.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.selectedBackgroundView = pressed;
    _name = [UILabel new];
    _name.font = FZRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    _name.textColor = FZRPrimary();
    _artists = [UILabel new];
    _artists.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    _artists.textColor = FZRSecondary();
    _explicitBadge = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"e.square.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightRegular]]];
    _explicitBadge.tintColor = FZRSecondary();
    _more = [UIButton buttonWithType:UIButtonTypeSystem];
    [_more setImage:[UIImage systemImageNamed:@"ellipsis"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    _more.tintColor = FZRPrimary();
    _more.accessibilityLabel = @"More";
    _bars = [[FZRPlayingBars alloc] initWithFrame:CGRectZero];
    _bars.hidden = YES;
    _hairline = [UIView new];
    _hairline.backgroundColor = FZRHairline();
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 4;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _cover.hidden = YES;
    [self.contentView addSubview:_cover];
    for (UIView *v in @[_bars, _name, _artists, _explicitBadge, _more, _hairline]) [self.contentView addSubview:v];
    return self;
}
- (void)tintColorDidChange {
    [super tintColorDidChange];
    if (_current) _name.textColor = FZRAccent();
}
- (void)prepareForReuse {
    [super prepareForReuse];
    _cover.image = nil;
    _coverID = nil;
}
- (void)showPlaying:(BOOL)current moving:(BOOL)moving {
    _current = current;
    _name.textColor = current ? FZRAccent() : FZRPrimary();
    _bars.tintColor = FZRAccent();
    _bars.hidden = !current;
    _bars.moving = current && moving;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.contentView.bounds;
    CGFloat right = b.size.width - FZRSideMargin;
    _more.frame = CGRectMake(right - 36, 0, 44, b.size.height);
    CGFloat textRight = CGRectGetMinX(_more.frame) - 8;
    CGFloat nameH = ceil(_name.font.lineHeight), artistsH = ceil(_artists.font.lineHeight);
    CGFloat top = round((b.size.height - nameH - 2 - artistsH) / 2);
    CGFloat lead = FZRSideMargin;
    if (!_cover.hidden) {
        CGFloat side = b.size.height - 16;
        _cover.frame = CGRectMake(FZRSideMargin, 8, side, side);
        lead = CGRectGetMaxX(_cover.frame) + 12;
    }
    CGFloat x = lead;
    if (!_bars.hidden) {
        CGSize s = [_bars sizeThatFits:CGSizeZero];
        _bars.frame = CGRectMake(x, top + round((nameH - s.height) / 2), s.width, s.height);
        x = CGRectGetMaxX(_bars.frame) + 6;
    }
    _name.frame = CGRectMake(x, top, MAX(0, textRight - x), nameH);
    x = lead;
    if (!_explicitBadge.hidden) {
        CGSize s = _explicitBadge.image.size;
        _explicitBadge.frame = CGRectMake(x, top + nameH + 2 + round((artistsH - s.height) / 2), s.width, s.height);
        x = CGRectGetMaxX(_explicitBadge.frame) + 6;
    }
    _artists.frame = CGRectMake(x, top + nameH + 2, MAX(0, textRight - x), artistsH);
    // Playlists show no lines between songs: each row's cover already sets them apart (the user, build 85).
    _hairline.hidden = !_cover.hidden;
    _hairline.frame = CGRectMake(lead, b.size.height - kHairline, b.size.width - 2 * FZRSideMargin, kHairline);
}
@end

#pragma mark - page

@interface FZRAlbumPage () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation FZRAlbumPage {
    NSString *_shownCover;   // the coverArt whose picture the hero shows
    NSSet<NSString *> *_explicitIDs;   // songs with spoti.pw's E (server, or Apple's catalogue)
    NSString *_albumID;    // the album's, or the playlist's
    BOOL _playlist;
    __weak UIViewController *_naviMusPage;
    FZRArtworkField *_field;
    UITableView *_table;
    FZRAlbumHeader *_header;
    FZRRoundButton *_back, *_more;
    NSDictionary *_album;
    NSArray<NSDictionary *> *_songs;
    NSSet<NSString *> *_songIDs;
    id _nowPlayingObserver;
    BOOL _shuffleOn;
    NSTimer *_watch;            // edit mode and closed sheets, while the page is on screen
    BOOL _steppedAside;         // NaviMus's own page is showing (its Edit)
    BOOL _sheetWasUp;
}

- (instancetype)initWithAlbumID:(NSString *)albumID naviMusPage:(UIViewController *)naviMusPage {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _albumID = [albumID copy];
    _naviMusPage = naviMusPage;
    return self;
}

- (instancetype)initWithPlaylistID:(NSString *)playlistID naviMusPage:(UIViewController *)naviMusPage {
    if (!(self = [self initWithAlbumID:playlistID naviMusPage:naviMusPage])) return nil;
    _playlist = YES;
    return self;
}

- (NSString *)kind { return _playlist ? @"Playlist" : @"Album"; }

- (void)dealloc {
    if (_nowPlayingObserver) [NSNotificationCenter.defaultCenter removeObserver:_nowPlayingObserver];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.view.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

    _field = [[FZRArtworkField alloc] initWithFrame:self.view.bounds];
    _field.bleed = kBleed;
    _field.flat = YES;   // chroma.pw's album field keeps the cover's colour down the whole page
    _field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_field];
    __weak typeof(self) weakSelf = self;
    [_field whenColored:^{ [weakSelf fieldColored]; }];

    _table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _table.rowHeight = _playlist ? 72 : 64;
    _table.dataSource = self;
    _table.delegate = self;
    _table.showsVerticalScrollIndicator = NO;
    [_table registerClass:FZRTrackCell.class forCellReuseIdentifier:@"track"];
    [self.view addSubview:_table];

    _header = [[FZRAlbumHeader alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 500)];
    [_header.play addTarget:self action:@selector(play) forControlEvents:UIControlEventTouchUpInside];
    [_header.shuffle addTarget:self action:@selector(shuffle) forControlEvents:UIControlEventTouchUpInside];
    [_header.download addTarget:self action:@selector(download) forControlEvents:UIControlEventTouchUpInside];
    [_header.artist addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openArtist)]];
    _table.tableHeaderView = _header;

    _back = [[FZRRoundButton alloc] initWithSymbol:@"chevron.left" pointSize:20 weight:UIImageSymbolWeightSemibold label:@"Back"];
    _more = [[FZRRoundButton alloc] initWithSymbol:@"ellipsis" pointSize:17 weight:UIImageSymbolWeightBold label:@"More"];
    [_back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_more addTarget:self action:@selector(showMore) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_back];
    [self.view addSubview:_more];
    // taurus 2's reveal: the page fades in whole once its picture, colour, header and songs are in.
    FZRRevealHold(self.view, FZRRevealPage);

    _nowPlayingObserver = [NSNotificationCenter.defaultCenter addObserverForName:FZNowPlayingDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [weakSelf showPlayback]; }];
    [self applyOptions];
    // The cover NaviMus already has on disk, at once: the page slides in with its picture rather than a black hero
    // that fills a moment later (the user's recording, build 73).
    NSString *instantCover = _playlist ? nil : FZRNaviMusPageCoverArt(_naviMusPage);
    UIImage *cached = FZRNaviMusCachedCover(instantCover);
    if (cached) {
        _header.picture.image = cached;
        _shownCover = instantCover;
        [_field setArtwork:cached identity:instantCover animated:NO];
        FZRRevealMark(self.view, FZRRevealPicture);
    }
    FZLog("redesign album: instant cover %@ (%@)", cached ? @"from NaviMus's cache" : @"none", instantCover ?: @"no coverArt on the page");
    [self load];
    FZLog("redesign album: %@ page for %@", self.kind, _albumID);
    FZLog("redesign album: page for %@ (Reduce Motion %d, Reduce Transparency %d)", _albumID, FZRReduceMotion(), FZRReduceTransparency());
}

- (void)applyOptions {
    _back.circled = FZEnabled(FZRKeyCircleBack);
    _more.circled = FZEnabled(FZRKeyCircleMore);
    _header.shuffle.circled = _header.download.circled = FZEnabled(FZRKeyCircleActions);
    _header.shuffle.hidden = !FZEnabled(FZRKeyAlbumShuffle);
    _header.download.hidden = !FZEnabled(FZRKeyAlbumDownload);
    NSInteger button = albumButton();
    [_header.download setSymbol:button == 1 ? @"plus" : button == 2 ? @"heart" : @"arrow.down"];
    _header.download.accessibilityLabel = button == 1 ? @"Add to Playlist" : button == 2 ? @"Love" : @"Download";
    _header.meta.hidden = !FZEnabled(FZRKeyAlbumMeta);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Pinned under the status bar (the window's inset): the page's own inset includes NaviMus's bar, which
    // stays in place (hidden) under the rebuilt page.
    CGFloat width = self.view.bounds.size.width;
    CGFloat top = self.view.window ? self.view.window.safeAreaInsets.top : self.view.safeAreaInsets.top;
    CGFloat height = [_header heightForWidth:width];
    if (fabs(_header.frame.size.height - height) > 0.5 || fabs(_header.frame.size.width - width) > 0.5) {
        _header.frame = CGRectMake(0, 0, width, height);
        _table.tableHeaderView = _header;
    }
    _table.contentInset = UIEdgeInsetsMake(0, 0, self.view.safeAreaInsets.bottom + 80, 0);
    CGFloat side = FZRGlassCircleSize;
    _back.frame = CGRectMake(kCorner, top, side, side);
    _more.frame = CGRectMake(width - kCorner - side, top, side, side);
}

// NaviMus's navigation bar stays where it is (its back gesture and SwiftUI path keep working); its drawing
// gives way to the page's own buttons while the page is on top (FZRSetNaviMusBarHidden keeps it hidden).
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self applyOptions];
    FZRSetNaviMusBarHidden(_naviMusPage, YES, self.transitionCoordinator);
    [self showPlayback];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_watch invalidate];
    __weak typeof(self) weakSelf = self;
    _watch = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { [weakSelf watchNaviMus]; }];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_watch invalidate];
    _watch = nil;
    if (_steppedAside) [self stepAside:NO];
    FZRSetNaviMusBarHidden(_naviMusPage, NO, self.transitionCoordinator);
}

// What NaviMus's ⋯ menu does to its own page has to be seen: Edit (a playlist's reorder and delete) puts NaviMus's list
// in edit mode under the rebuilt page, where nobody could reach it (the user: "make edit work in playlist"). NaviMus
// hides its tab bar for that; the rebuilt page then gives way to NaviMus's page and its bar (Done), and comes back,
// reloaded, when the tab bar does. Anything NaviMus presents (Rename, Add Songs, a song's menu: Remove from Playlist)
// reloads the page once it closes, so the change shows.
- (void)watchNaviMus {
    UIViewController *naviMus = _naviMusPage;
    if (!naviMus || !self.view.window) return;
    UITabBar *tabBar = naviMus.tabBarController.tabBar;
    BOOL tabBarShown = !tabBar || (tabBar.window && !tabBar.hidden && tabBar.alpha > 0.01
        && CGRectGetMinY([tabBar convertRect:tabBar.bounds toView:nil]) < tabBar.window.bounds.size.height - 1);
    BOOL editing = !tabBarShown || naviMus.editing;
    if (editing != _steppedAside) [self stepAside:editing];
    UIViewController *root = self.view.window.rootViewController;
    UIViewController *shown = root.presentedViewController;
    // Frozio's own player isn't NaviMus changing the page.
    BOOL sheetUp = shown != nil && !shown.isBeingDismissed && ![NSStringFromClass(shown.class) hasPrefix:@"FZRPlayer"];
    if (_sheetWasUp && !sheetUp && !_steppedAside) {
        FZLog("redesign album: something NaviMus showed closed; %@ reloaded", self.kind.lowercaseString);
        [self load];
    }
    _sheetWasUp = sheetUp;
}

- (void)stepAside:(BOOL)aside {
    _steppedAside = aside;
    FZLog("redesign album: %@ (edit mode %@)", aside ? @"NaviMus's own page shown" : @"rebuilt page back", aside ? @"on" : @"off");
    self.view.userInteractionEnabled = !aside;
    FZRSetNaviMusBarHidden(_naviMusPage, aside ? NO : YES, nil);
    FZRAnimate(FZRMotionFade, ^{ self.view.alpha = aside ? 0 : 1; }, nil);
    if (!aside) [self load];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark data

static char kLoadTriesKey;

- (void)load {
    __weak typeof(self) weakSelf = self;
    NSString *endpoint = _playlist ? @"getPlaylist" : @"getAlbum", *key = _playlist ? @"playlist" : @"album";
    FZServerGet(endpoint, @{@"id": _albumID}, ^(NSDictionary *response, NSError *error) {
        typeof(self) page = weakSelf;
        if (!page) return;
        NSDictionary *album = [response[key] isKindOfClass:NSDictionary.class] ? response[key] : nil;
        if (!album) {
            FZLogError("redesign album: %@ failed (%@)", endpoint, error.localizedDescription ?: @"nothing");
            if (!page->_album) [page showProblem:error.localizedDescription ?: [NSString stringWithFormat:@"The %@ couldn't be loaded.", key]];
            // A moment without the server (the user's screenshot, build 104: "Could not reach the server" and the
            // page stayed empty): tried again on its own, sooner first, while the page is open.
            NSUInteger tries = [objc_getAssociatedObject(page, &kLoadTriesKey) unsignedIntegerValue] + 1;
            objc_setAssociatedObject(page, &kLoadTriesKey, @(tries), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (tries <= 8 && !page->_album) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MIN(8.0, 1.0 * tries) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    typeof(self) again = weakSelf;
                    if (again && !again->_album && again.view.window) [again load];
                });
            }
            return;
        }
        objc_setAssociatedObject(page, &kLoadTriesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [page showAlbum:album];
    });
}

static NSString *string(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

- (void)showAlbum:(NSDictionary *)album {
    _album = album;
    id songs = album[_playlist ? @"entry" : @"song"];
    _songs = [songs isKindOfClass:NSArray.class] ? songs : @[];
    NSMutableSet *ids = [NSMutableSet set];
    for (NSDictionary *song in _songs) if (string(song[@"id"])) [ids addObject:string(song[@"id"])];
    _songIDs = ids;
    _header.title.text = string(album[@"name"]);
    if (_playlist) {
        // A playlist: its owner, then "12 songs · 4 h 5 min" (chroma.pw's playlist header).
        _header.artist.text = string(album[@"owner"]);
        _header.artist.accessibilityTraits = UIAccessibilityTraitStaticText;
        NSInteger count = [album[@"songCount"] respondsToSelector:@selector(integerValue)] ? [album[@"songCount"] integerValue] : (NSInteger)_songs.count;
        NSInteger seconds = [album[@"duration"] respondsToSelector:@selector(integerValue)] ? [album[@"duration"] integerValue] : 0;
        NSMutableArray *meta = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%ld %@", (long)count, count == 1 ? @"song" : @"songs"]];
        if (seconds >= 3600) [meta addObject:[NSString stringWithFormat:@"%ld h %ld min", (long)(seconds / 3600), (long)(seconds % 3600 / 60)]];
        else if (seconds > 0) [meta addObject:[NSString stringWithFormat:@"%ld min", (long)MAX(1, seconds / 60)]];
        _header.meta.text = [meta componentsJoinedByString:@" · "];
        [self finishShowing:album];
        return;
    }
    _header.artist.text = string(album[@"displayArtist"]) ?: string(album[@"artist"]);
    NSMutableArray *meta = [NSMutableArray array];
    NSString *genre = string(album[@"genre"]);
    if (genre.length) [meta addObject:genre];
    NSArray *types = [album[@"releaseTypes"] isKindOfClass:NSArray.class] ? album[@"releaseTypes"] : nil;
    NSString *type = [types.firstObject isKindOfClass:NSString.class] && [types.firstObject length] ? [types.firstObject capitalizedString] : @"Album";
    [meta addObject:type];
    // The album's animated cover, when the user's covers folder has one.
    NSString *albumName = string(album[@"name"]), *albumArtist = string(album[@"artist"]) ?: string(album[@"displayArtist"]);
    __weak typeof(self) weakPage = self;
    FZRAnimatedCoverFor(albumArtist, albumName, ^(NSURL *file) {
        typeof(self) page = weakPage;
        if (page && file) [page->_header.motion playFile:file];
    });
    NSString *year = string(album[@"year"]);
    if (year.length && ![year isEqualToString:@"0"]) [meta addObject:year];
    _header.meta.text = [meta componentsJoinedByString:@" · "];
    [self finishShowing:album];
}

- (void)finishShowing:(NSDictionary *)album {
    // Which songs get the E: the server's answer, else Apple's catalogue for the album (one search).
    if (FZEnabled(FZRKeyExplicitBadge)) {
        NSString *albumTitle = _playlist ? nil : string(album[@"name"]);
        NSString *albumArtist = string(album[@"artist"]) ?: string(album[@"displayArtist"]);
        __weak typeof(self) weakSelf = self;
        void (^show)(NSSet *) = ^(NSSet *ids) {
            typeof(self) page = weakSelf;
            if (!page || [ids isEqualToSet:page->_explicitIDs ?: [NSSet set]]) return;
            page->_explicitIDs = ids;
            // The badges of the cells on screen, set in place: reloadRows threw (and killed the app at every launch
            // that reopened AftërLyfe) when the answer came before the table had taken the album's songs.
            [page refreshExplicitBadges];
        };
        if (albumTitle) {
            FZRExplicitForSongs(_songs, albumTitle, albumArtist, show);
        } else {
            // A playlist mixes albums: song by song, from what's known or the catalogue.
            NSMutableSet *ids = [NSMutableSet set];
            for (NSDictionary *song in _songs) {
                NSString *songID = string(song[@"id"]);
                if (!songID) continue;
                FZRExplicitForSong(songID, string(song[@"title"]), string(song[@"artist"]), string(song[@"explicitStatus"]), ^(BOOL explicit) {
                    if (!explicit) return;
                    [ids addObject:songID];
                    show([ids copy]);
                });
            }
        }
    }
    [_header setNeedsLayout];
    [self.view setNeedsLayout];
    [_table reloadData];
    [self showPlayback];
    FZRRevealMark(self.view, FZRRevealHeader | FZRRevealList);

    NSString *cover = string(album[@"coverArt"]) ?: _albumID;
    CGFloat pixels = self.view.bounds.size.width * kHeroAspect * UIScreen.mainScreen.scale;
    if (![cover isEqualToString:_shownCover]) {
        UIImage *cached = FZRNaviMusCachedCover(cover);
        if (cached) {
            _header.picture.image = cached;
            _shownCover = cover;
            [_field setArtwork:cached identity:cover animated:NO];
            FZRRevealMark(self.view, FZRRevealPicture);
        }
    }
    __weak typeof(self) weakSelf = self;
    FZServerImage(FZServerCoverURL(cover, (NSInteger)MIN(pixels, 1500)), ^(UIImage *image) {
        typeof(self) page = weakSelf;
        if (!page) return;
        // No picture (none on the server): the page doesn't wait for one, nor for its colour.
        if (!image) { FZRRevealMark(page.view, FZRRevealPicture | FZRRevealColor); return; }
        FZRRevealMark(page.view, FZRRevealPicture);
        if ([cover isEqualToString:page->_shownCover]) {
            page->_header.picture.image = image;   // the same picture, sharper: no crossfade
        } else {
            [UIView transitionWithView:page->_header.picture duration:FZRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ page->_header.picture.image = image; } completion:nil];
            [page->_field setArtwork:image identity:cover animated:YES];
        }
        page->_shownCover = cover;
    });
}

- (void)fieldColored {
    FZRRevealMark(self.view, FZRRevealColor);
    UIColor *field = _field.fieldColor;
    FZRAnimate(FZRMotionFade, ^{ self->_header.fieldColor = field; }, nil);
}

- (void)showProblem:(NSString *)message {
    FZRRevealLift(self.view);
    _header.title.text = _playlist ? @"Couldn't load the playlist" : @"Couldn't load the album";
    _header.meta.text = message;
    [_header setNeedsLayout];
    [self.view setNeedsLayout];
}

#pragma mark playback

- (BOOL)albumIsCurrent {
    NSString *song = FZNowPlayingSongID();
    return song && [_songIDs containsObject:song];
}

- (void)showPlayback {
    BOOL current = [self albumIsCurrent], playing = current && FZNowPlayingIsPlaying();
    _header.play.playing = playing;
    if (!current && FZNowPlayingSongID()) _shuffleOn = NO;   // another album took over
    MPChangeShuffleModeCommand *shuffle = MPRemoteCommandCenter.sharedCommandCenter.changeShuffleModeCommand;
    BOOL shuffled = _shuffleOn || (current && shuffle.currentShuffleType != MPShuffleTypeOff);
    _header.shuffle.glyph.tintColor = shuffled ? FZRAccent() : FZRPrimary();
    NSString *song = FZNowPlayingSongID();
    for (FZRTrackCell *cell in _table.visibleCells) {
        NSIndexPath *path = [_table indexPathForCell:cell];
        if (!path) continue;
        BOOL here = song && [string(_songs[(NSUInteger)path.row][@"id"]) isEqualToString:song];
        [cell showPlaying:here moving:here && FZNowPlayingIsPlaying()];
    }
}

#pragma mark actions

- (void)report:(NSString *)what ok:(BOOL)ok why:(NSString *)why {
    if (ok) return;
    FZLogError("redesign album: %@ failed: %@", what, why);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Couldn't %@", what]
                                                                   message:why preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

// Playing this album: NaviMus's own play/pause, as the lock screen's button. Otherwise NaviMus plays it.
- (void)play {
    if ([self albumIsCurrent]) {
        MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
        BOOL done = FZRemoteSend(center.togglePlayPauseCommand)
            || FZRemoteSend(FZNowPlayingIsPlaying() ? center.pauseCommand : center.playCommand);
        if (done) return;
    }
    _shuffleOn = NO;
    __weak typeof(self) weakSelf = self;
    NSString *kind = self.kind;
    // Play plays in order from the first song (shuffle has its own button): NaviMus's shuffle goes off first.
    BOOL wasShuffled = FZRNaviMusShuffleOff();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wasShuffled ? 0.25 : 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) page = weakSelf;
        if (!page) return;
        if (page->_playlist && FZRActivateNaviMusControl(page->_naviMusPage, nil, @[@"Play"])) return;   // NaviMus's own Play on its page
        FZRNaviMusPlay(kind, page->_albumID, ^(BOOL ok, NSString *why) {
            [weakSelf report:[NSString stringWithFormat:@"play the %@", kind.lowercaseString] ok:ok why:why];
        });
    });
}

// Shuffle: NaviMus's own shuffle on its album page (its header's left button, which NaviMus labels "Repeat"; device
// log, build 37), so the album shuffle-plays exactly as in NaviMus. NaviMus doesn't report its shuffle state to the
// system, so the page keeps it: on until the album is played in order or stops being the one playing. Tapped while
// on, NaviMus's own shuffle handler turns it off (MediaRemote shuffle mode 1).
- (void)shuffle {
    if (_shuffleOn && [self albumIsCurrent]) {
        BOOL ok = FZRemoteSendWithOptions(MPRemoteCommandCenter.sharedCommandCenter.changeShuffleModeCommand,
                                          @{@"kMRMediaRemoteOptionShuffleMode": @1});
        FZLog("redesign album: NaviMus's shuffle off → %d", ok);
        _shuffleOn = NO;
        [self showPlayback];
        return;
    }
    if (!FZRActivateNaviMusControl(_naviMusPage, nil, @[@"Shuffle", @"Repeat"])) {
        [self report:@"shuffle" ok:NO why:@"NaviMus's shuffle button wasn't found on its album page."];
        return;
    }
    _shuffleOn = YES;
    [self showPlayback];
}

// Download: the Download item of NaviMus's own ⋯ menu (its album download lives there). A SwiftUI menu has no items
// until it first shows, so NaviMus's ⋯ opens out of sight, Download is performed from it and it closes again: one
// tap, no menu on screen (FZRPerformMenuActionUnseen).
- (void)download {
    UIWindow *window = self.view.window;
    CGPoint more = [_more convertPoint:CGPointMake(CGRectGetMidX(_more.bounds), CGRectGetMidY(_more.bounds)) toView:window];
    // The button's choice (Redesigned pages → Album): Download, + or Love, each the item of NaviMus's own ⋯ menu.
    NSInteger button = albumButton();
    NSArray *labels = button == 1 ? @[@"Add to Playlist", @"Add to playlist", @"Add to a Playlist"]
                    : button == 2 ? @[@"Love", @"Unlove", @"Favorite", @"Unfavorite", @"Add to Favorites", @"Remove from Favorites", @"Favourite", @"Unfavourite", @"Add to Favourites", @"Remove from Favourites"]
                    : @[@"Download", @"Download Album", @"Download All", @"Remove Download", @"Remove Downloads", @"Delete Download"];
    FZLog("redesign album: button %@", labels.firstObject);
    if (button == 0 && FZRActivateNaviMusControl(_naviMusPage, nil, @[@"Download", @"Downloaded", @"Remove Download"])) return;
    if (button == 2 && FZRActivateNaviMusControl(_naviMusPage, nil, @[@"Love", @"Unlove", @"Favorite", @"Unfavorite", @"Favourite", @"Unfavourite"])) return;
    __weak typeof(self) weakSelf = self;
    FZRPerformMenuActionUnseen(window, more, labels, ^(BOOL ok) {
        if (ok || !weakSelf) return;
        // The menu is on screen now (it had no such action, or never opened unseen): its item by accessibility.
        [weakSelf pickMenuItem:labels];
    });
}

- (void)pickMenuItem:(NSArray<NSString *> *)labels {
    __block NSUInteger tries = 0;
    __block void (^pick)(void);
    __weak typeof(self) weakSelf = self;
    pick = ^{
        if (FZRActivateMenuItem(labels) || !weakSelf) { pick = nil; return; }
        if (++tries < 20) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (pick) pick(); });
        } else {
            FZLogError("redesign album: NaviMus's menu has no %@ item; left open", labels.firstObject);
            pick = nil;
        }
    };
    dispatch_async(dispatch_get_main_queue(), ^{ if (pick) pick(); });
}

// NaviMus's own ⋯ sits under the rebuilt page's (its bar takes the touch); this runs only if it didn't.
- (BOOL)openNaviMusMenu {
    UIWindow *window = self.view.window;
    CGPoint center = [_more convertPoint:CGPointMake(CGRectGetMidX(_more.bounds), CGRectGetMidY(_more.bounds)) toView:window];
    return FZRActivateNaviMusControl(_naviMusPage, nil, @[@"More"]) || FZRTap(window, center);
}

- (void)showMore {
    if (![self openNaviMusMenu]) {
        [self report:@"open the menu" ok:NO why:@"NaviMus's ⋯ button wasn't found on its album page."];
    }
}

// A row's ⋯: NaviMus's own ⋯ on the same song's row (the first "More" button after the song's title), tapped
// where the user tapped so its menu opens there.
- (void)showSongMenu:(UIButton *)sender {
    CGPoint point = [sender convertPoint:CGPointMake(CGRectGetMidX(sender.bounds), CGRectGetMidY(sender.bounds)) toView:_table];
    NSIndexPath *path = [_table indexPathForRowAtPoint:point];
    if (!path) return;
    NSString *title = string(_songs[(NSUInteger)path.row][@"title"]);
    CGPoint inWindow = [sender convertPoint:CGPointMake(CGRectGetMidX(sender.bounds), CGRectGetMidY(sender.bounds)) toView:self.view.window];
    // Asked again for up to 2 s while NaviMus is still loading its page, as a song tap is.
    __weak typeof(self) weakSelf = self;
    __block NSUInteger tries = 0;
    __block void (^attempt)(void);
    attempt = ^{
        typeof(self) page = weakSelf;
        if (!page) { attempt = nil; return; }
        if (FZRPressNaviMusControl(page->_naviMusPage, title, @[@"More"], inWindow)) { attempt = nil; return; }
        if (++tries < 7) {
            void (^again)(void) = attempt;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), again);
            return;
        }
        attempt = nil;
        [page report:@"open the song's menu" ok:NO why:@"NaviMus's ⋯ for this song wasn't found on its album page."];
    };
    attempt();
}

- (void)openArtist {
    if (_playlist) return;
    NSString *artistID = string(_album[@"artistId"]);
    // NaviMus's own artist button in its page's header (its OpenArtistIntent reported success but opened nothing from
    // Library → Albums on device, build 61).
    NSString *name = _header.artist.text;
    if (name.length && FZRActivateNaviMusControl(_naviMusPage, nil, @[name])) {
        FZLog("redesign album: NaviMus's artist button \"%@\" pressed", name);
        return;
    }
    if (!artistID.length) return;
    __weak typeof(self) weakSelf = self;
    FZRNaviMusOpen(@"Artist", artistID, ^(BOOL ok, NSString *why) { [weakSelf report:@"open the artist" ok:ok why:why]; });
}

- (void)refreshExplicitBadges {
    BOOL on = FZEnabled(FZRKeyExplicitBadge);
    for (NSIndexPath *path in _table.indexPathsForVisibleRows) {
        FZRTrackCell *cell = (FZRTrackCell *)[_table cellForRowAtIndexPath:path];
        if (![cell isKindOfClass:FZRTrackCell.class] || (NSUInteger)path.row >= _songs.count) continue;
        NSDictionary *song = _songs[(NSUInteger)path.row];
        BOOL explicit = [string(song[@"explicitStatus"]) isEqualToString:@"explicit"] || [_explicitIDs containsObject:string(song[@"id"]) ?: @""];
        if (cell.explicitBadge.hidden == (explicit && on)) {
            cell.explicitBadge.hidden = !(explicit && on);
            [cell setNeedsLayout];
        }
    }
}

- (void)goBack {
    [_naviMusPage.navigationController popViewControllerAnimated:YES];
}

#pragma mark table

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _songs.count;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    FZRTrackCell *cell = [table dequeueReusableCellWithIdentifier:@"track" forIndexPath:path];
    NSDictionary *song = _songs[(NSUInteger)path.row];
    cell.name.text = string(song[@"title"]);
    cell.artists.text = string(song[@"displayArtist"]) ?: string(song[@"artist"]);
    BOOL explicit = [string(song[@"explicitStatus"]) isEqualToString:@"explicit"] || [_explicitIDs containsObject:string(song[@"id"]) ?: @""];
    cell.explicitBadge.hidden = !explicit || !FZEnabled(FZRKeyExplicitBadge);
    cell.cover.hidden = !_playlist;
    if (_playlist) [self loadCover:string(song[@"coverArt"]) ?: string(song[@"albumId"]) into:cell];
    [cell.more removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [cell.more addTarget:self action:@selector(showSongMenu:) forControlEvents:UIControlEventTouchUpInside];
    NSString *playing = FZNowPlayingSongID();
    BOOL here = playing && [string(song[@"id"]) isEqualToString:playing];
    [cell showPlaying:here moving:here && FZNowPlayingIsPlaying()];
    return cell;
}

// A playlist row's cover: kept for the session, so scrolling back shows it at once.
- (void)loadCover:(NSString *)coverID into:(FZRTrackCell *)cell {
    static NSCache<NSString *, UIImage *> *covers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ covers = [NSCache new]; covers.countLimit = 400; });
    cell.coverID = coverID;
    cell.cover.image = coverID ? [covers objectForKey:coverID] : nil;
    if (!coverID || cell.cover.image) return;
    NSInteger pixels = (NSInteger)ceil(_table.rowHeight * UIScreen.mainScreen.scale);
    __weak FZRTrackCell *weakCell = cell;
    FZServerImage(FZServerCoverURL(coverID, pixels), ^(UIImage *image) {
        if (!image) return;
        [covers setObject:image forKey:coverID];
        FZRTrackCell *c = weakCell;
        if (c && [c.coverID isEqualToString:coverID]) c.cover.image = image;   // still that song's row
    });
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *songID = string(_songs[(NSUInteger)path.row][@"id"]);
    if (!songID.length) return;
    // NaviMus's own row for that song, under the rebuilt page: NaviMus then plays the album from there, the songs after
    // it queued (PlaySongIntent played the one song alone, device build 44).
    NSString *title = string(_songs[(NSUInteger)path.row][@"title"]);
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    CGPoint point = cell ? [cell convertPoint:CGPointMake(CGRectGetMidX(cell.bounds), CGRectGetMidY(cell.bounds)) toView:nil] : CGPointZero;
    // On the next turn of the run loop, outside UIKit's delivery of the user's own touch (Frozio's tap shares it).
    __weak typeof(self) weakSelf = self;
    // NaviMus's page may still be loading its songs just after it opened: asked again for up to 2 s before the song is
    // played on its own (without the album queued).
    __block NSUInteger tries = 0;
    __block void (^attempt)(void);
    attempt = ^{
        typeof(self) page = weakSelf;
        if (!page) { attempt = nil; return; }
        if (title && FZRTapNaviMusRow(page->_naviMusPage, title, point)) {
            FZLog("redesign album: NaviMus's row \"%@\" tapped (try %lu)", title, (unsigned long)tries);
            attempt = nil;
            return;
        }
        if (++tries < 7) {
            void (^again)(void) = attempt;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), again);
            return;
        }
        attempt = nil;
        FZRNaviMusPlay(@"Song", songID, ^(BOOL ok, NSString *why) { [weakSelf report:@"play the song" ok:ok why:why]; });
    };
    // The song picked plays first and the album follows in order: NaviMus's shuffle, if on, goes off first (with it on,
    // NaviMus started a random song and queued the album shuffled; the user, build 74).
    BOOL wasShuffled = FZRNaviMusShuffleOff();
    _shuffleOn = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wasShuffled ? 0.25 : 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), attempt);
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    [_header stretchBy:-scroll.contentOffset.y];
}
@end

#pragma mark - options

FZModRow *FZRButtonRow(NSString *title, NSString *switchKey, NSString *choiceKey, NSArray<NSString *> *names, NSInteger fallback);

// Pages: the bars and NaviMus's pages Frozio rebuilds (album, playlist, artist).
UIViewController *FZRRedesignOptionsPage(void) {
    FZModRow *circleBack = FZWithSymbol(FZSwitchRow(@"Back", @"On every page, and ⌄ in the player.", FZRKeyCircleBack), @"chevron.left.circle");
    FZModRow *circleMore = FZWithSymbol(FZSwitchRow(@"More (⋯)", nil, FZRKeyCircleMore), @"ellipsis.circle");
    FZModRow *circleOthers = FZWithSymbol(FZSwitchRow(@"Sort, filter and others", nil, FZRKeyCircleOthers), @"line.3.horizontal.decrease.circle");
    FZModRow *circleActions = FZWithSymbol(FZSwitchRow(@"Shuffle and the button beside Play", @"On album, playlist and artist pages.", FZRKeyCircleActions), @"shuffle.circle");
    FZModRow *barWhite = FZWithSymbol(FZSwitchRow(@"White buttons", @"Off keeps NaviMus's tint.", FZRKeyBarWhite), @"paintbrush");
    FZModRow *bareBack = FZWithSymbol(FZSwitchRow(@"Back without the page's name", nil, FZRKeyBarBareBack), @"chevron.left");

    FZModRow *reveal = FZWithSymbol(FZSwitchRow(@"Fade in when ready", @"A page appears in one fade once its cover, colour and songs are in. At once with Snappy.", FZRKeyReveal), @"sparkles.rectangle.stack");
    FZModRow *shuffle = FZWithSymbol(FZSwitchRow(@"Shuffle button", nil, FZRKeyAlbumShuffle), @"shuffle");
    FZModRow *button = FZWithSymbol(FZRButtonRow(@"Button beside Play", FZRKeyAlbumDownload, FZRKeyAlbumButton, @[@"Download", @"Add to Playlist", @"Love"], 0), @"arrow.down.circle");
    FZModRow *meta = FZWithSymbol(FZSwitchRow(@"Genre, type and year", nil, FZRKeyAlbumMeta), @"text.alignleft");
    extern NSString *const FZRKeyArtistHeader;
    FZModRow *artistPage = FZWithSymbol(FZSwitchRow(@"Artist pages like albums", @"The artist's picture across the top, with shuffle, Play and the heart. The albums below stay NaviMus's.", FZRKeyArtistHeader), @"person.crop.square");
    FZModRow *playlistPage = FZWithSymbol(FZSwitchRow(@"Playlist pages like albums", @"A big cover on top, each song with its own cover.", FZRKeyPlaylistPage), @"music.note.list");
    NSArray *sections = @[
        FZNotedSection(@"Glass behind buttons", @[circleBack, circleMore, circleOthers, circleActions], @"Before iOS 26; iOS 26 draws its own glass."),
        FZSection(@"Bar buttons", @[barWhite, bareBack]),
        FZNotedSection(@"Albums, playlists and artists", @[reveal, shuffle, button, meta, playlistPage, artistPage], @"Changes show the next time a page opens."),
    ];
    return [[FZModPage alloc] initWithTitle:@"Pages" intro:nil sections:sections footer:nil];
}

// Player: Frozio's player, its mini player and animated covers.
UIViewController *FZRPlayerOptionsPage(void) {
    NSMutableArray *sections = [NSMutableArray arrayWithArray:FZRPlayerOptionSections()];
    [sections insertObject:FZRAnimatedCoversSection() atIndex:sections.count - 1];
    return [[FZModPage alloc] initWithTitle:@"Player" intro:nil sections:sections footer:nil];
}

#pragma mark - the album header for NaviMus's artist page

UIView *FZRArtistHeaderMake(void) {
    FZRAlbumHeader *header = [FZRAlbumHeader new];
    header.fieldColor = UIColor.blackColor;   // NaviMus's artist list under it is black
    header.backgroundColor = UIColor.blackColor;
    header.meta.hidden = YES;
    [header.download setSymbol:@"heart"];
    header.download.accessibilityLabel = @"Love";
    // No picture (yet, or none on the server): NaviMus's star on grey, until one comes.
    header.picture.backgroundColor = [UIColor colorWithWhite:0.86 alpha:1];
    UIImageView *star = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"star.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:120 weight:UIImageSymbolWeightRegular]]];
    star.tintColor = UIColor.whiteColor;
    star.contentMode = UIViewContentModeCenter;
    star.tag = 4242;
    star.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    star.frame = header.picture.bounds;
    [header.picture addSubview:star];
    return header;
}

CGFloat FZRArtistHeaderHeight(UIView *header, CGFloat width) {
    return [header isKindOfClass:FZRAlbumHeader.class] ? [(FZRAlbumHeader *)header heightForWidth:width] : 0;
}

void FZRArtistHeaderSet(UIView *view, UIImage *picture, NSString *name, NSString *info, BOOL loved) {
    if (![view isKindOfClass:FZRAlbumHeader.class]) return;
    FZRAlbumHeader *header = (FZRAlbumHeader *)view;
    if (picture) {
        header.picture.image = picture;
        header.picture.backgroundColor = UIColor.blackColor;
        [header.picture viewWithTag:4242].hidden = YES;
    }
    header.title.text = name;
    header.artist.text = info;
    header.artist.accessibilityTraits = UIAccessibilityTraitStaticText;
    [header.download setSymbol:loved ? @"heart.fill" : @"heart"];
    header.download.accessibilityLabel = loved ? @"Unlove" : @"Love";
    [header setNeedsLayout];
}

UIControl *FZRArtistHeaderControl(UIView *view, NSInteger which) {
    if (![view isKindOfClass:FZRAlbumHeader.class]) return nil;
    FZRAlbumHeader *header = (FZRAlbumHeader *)view;
    return which == 0 ? header.shuffle : which == 1 ? (UIControl *)header.play : header.download;
}

UILabel *FZRArtistHeaderTitle(UIView *view) {
    return [view isKindOfClass:FZRAlbumHeader.class] ? ((FZRAlbumHeader *)view).title : nil;
}
