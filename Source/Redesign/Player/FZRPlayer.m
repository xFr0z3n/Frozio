// The redesign's player (R3), 1:1 with chroma.pw's. Adapted from taurus/tweak/Sources/Redesigned/Player/
// PlayerHeader.x, PlayerArtwork.x, PlayerControls.x, PlayerFooter.x, PlayerField.x and PlayerLyrics.x @ fe3211c
// (GPL-3.0), values in docs/DESIGN_TOKENS.md:
// - the field from the cover (FZRArtworkField), the cover with radius 12 and its shadow plate (black 45 %, 32 pt
//   blur, 12 pt down), shrinking to 0.84 while paused (0.92 under Reduce Motion), on the layout spring;
// - glass ⌄ and ⋯ in 44 pt circles, the "Playing from" line between them;
// - the title Title 2 bold, the artist Body secondary, download beside them (the user's choice over chroma.pw's +);
// - the scrubber with elapsed and remaining in monospaced digits;
// - shuffle, previous and next at 32 pt, play/pause in a white circle, repeat;
// - the footer 20 pt above the safe area (34 at least): AirPlay, sleep timer, lyrics, queue.
// Every button can be hidden (Frozio settings → Appearance → Redesigned pages).
#import <AVKit/AVKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Redesign/Kit/FZRField.h"
#import "Redesign/Kit/FZRKawarp.h"
#import "Redesign/Player/FZRQueue.h"
#import "Redesign/Player/FZRAudioLevels.h"
#import "Redesign/Data/FZServer.h"
#import "Redesign/Data/FZRExplicit.h"
#import "Redesign/FZRNaviMusControls.h"
#import "Redesign/Kit/FZRRoundButton.h"
#import "Redesign/Album/FZRAlbumPage.h"
#import "Lyrics/FZNaviMusLyrics.h"
#import "Redesign/Player/FZRLyricsFetch.h"
#import "Redesign/Player/FZRLyricsLook.h"
#import "Lyrics/Retrine/RTRomanise.h"
#import "Redesign/Player/FZRAnimatedCovers.h"
#import "Redesign/Kit/FZRVisualizer.h"
#import "Redesign/Player/FZRLyricsStyle.h"
#import "Redesign/Player/FZRKaraoke.h"
#import "Redesign/Kit/FZRHaptics.h"
#import "Redesign/FZRSnappy.h"
#import "Redesign/Kit/FZRThermal.h"
#import "Prefs/FZSettings.h"
#import "Settings/Kit/FZModPage.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZRemote.h"
#import "Core/FZLog.h"
#import "Lyrics/FZLyricsTranslator.h"
#import "Lyrics/Retrine/RTTranslate.h"
#import "Settings/FZTranslatePages.h"
#import "Redesign/Player/FZRLyricsLook.h"

NSString *const FZRKeyPlayerContext = @"fz.redesign.player.context";
NSString *const FZRKeyPlayerDownload = @"fz.redesign.player.download";
NSString *const FZRKeyPlayerButton = @"fz.redesign.player.button";
NSString *const FZRKeyMiniButton = @"fz.redesign.mini.button";

NSInteger FZRButtonChoice(NSString *key, NSString *legacyDownload) {
    NSUserDefaults *store = [FZSettings defaults];
    if (![store objectForKey:key]) {
        if (!legacyDownload || !FZHidden(legacyDownload)) return 0;
        [store setInteger:1 forKey:key];   // the old switch's Download, kept
    }
    NSInteger choice = [store integerForKey:key];
    return choice >= 0 && choice <= 2 ? choice : 0;
}
NSString *const FZRKeyPlayerShuffle = @"fz.redesign.player.shuffle";
NSString *const FZRKeyPlayerRepeat = @"fz.redesign.player.repeat";
NSString *const FZRKeyPlayerAirPlay = @"fz.redesign.player.airplay";
NSString *const FZRKeyPlayerSleep = @"fz.redesign.player.sleep";
NSString *const FZRKeyPlayerLyrics = @"fz.redesign.player.lyrics";
NSString *const FZRKeyPlayerQueue = @"fz.redesign.player.queue";
NSString *const FZRKeyPlayerMore = @"fz.redesign.player.more";
NSString *const FZRKeyPlayerShrink = @"fz.redesign.player.shrink";
NSString *const FZRKeyPlayerTimes = @"fz.redesign.player.times";
NSString *const FZRKeyExplicitBadge = @"fz.redesign.explicitBadge";   // the E before explicit songs' artists (on)
// chroma.pw's Artwork: 0 Cover Art, 1 Animated, 2 Visualizer, 3 Auto (an animated cover when there is one).
static NSString *const kArtworkKey = @"fz.redesign.player.artwork";
// An animated cover fills the whole screen behind the player (on), or stays in the cover's window (off).
static NSString *const kLyricsShadersKey = @"fz.redesign.lyrics.shaders";   // chroma.pw's Lyrics → Lyrics shaders (off)
typedef NS_ENUM(NSInteger, FZRArtworkMode) { FZRArtworkCover = 0, FZRArtworkAnimated, FZRArtworkVisualizer, FZRArtworkAuto };

static const CGFloat kSide = 24, kHeaderTop = 4, kCircle = 44, kSkipGlyph = 32, kSmallGlyph = 24;
static const CGFloat kPausedScale = 0.84, kPausedScaleReduced = 0.92, kFooterMinBottom = 34;

static NSString *string(id value) { return [value isKindOfClass:NSString.class] && [value length] ? value : nil; }

static NSString *timeText(NSTimeInterval seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    NSInteger s = (NSInteger)floor(seconds);
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(s / 3600), (long)(s / 60 % 60), (long)(s % 60)]
                     : [NSString stringWithFormat:@"%ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

#pragma mark - sleep timer

// Frozio's own: NaviMus's pause handler when the time is up, or at the end of the song.
static NSTimer *sSleepTimer;
static NSDate *sSleepEnd;
static BOOL sSleepEndOfSong;
static NSString *sSleepSong;
NSNotificationName const FZRSleepTimerDidChangeNotification = @"fz.redesign.sleepTimerDidChange";

static void pauseNow(void) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL done = FZRemoteSend(center.pauseCommand) || (FZNowPlayingIsPlaying() && FZRemoteSend(center.togglePlayPauseCommand));
    FZLog("player: sleep timer paused → %d", done);
}

static void stopSleepTimer(void) {
    [sSleepTimer invalidate];
    sSleepTimer = nil;
    sSleepEnd = nil;
    sSleepEndOfSong = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:FZRSleepTimerDidChangeNotification object:nil];
}

static void startSleepTimer(NSTimeInterval minutes) {
    stopSleepTimer();
    sSleepEndOfSong = minutes <= 0;
    sSleepSong = FZNowPlayingSongID();
    sSleepEnd = sSleepEndOfSong ? nil : [NSDate dateWithTimeIntervalSinceNow:minutes * 60];
    sSleepTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        BOOL due = NO;
        if (sSleepEndOfSong) {
            NSTimeInterval duration = FZNowPlayingDuration();
            NSString *song = FZNowPlayingSongID();
            // The last half second of the song, or the next one already started.
            due = (duration > 0 && FZNowPlayingElapsed() >= duration - 0.75) || (song && sSleepSong && ![song isEqualToString:sSleepSong]);
        } else {
            due = sSleepEnd.timeIntervalSinceNow <= 0;
        }
        if (!due) return;
        pauseNow();
        stopSleepTimer();
    }];
    FZLog("player: sleep timer %@", sSleepEndOfSong ? @"at the end of the song" : [NSString stringWithFormat:@"in %.0f min", minutes]);
    [NSNotificationCenter.defaultCenter postNotificationName:FZRSleepTimerDidChangeNotification object:nil];
}

static NSString *sleepSummary(void) {
    if (sSleepEndOfSong) return @"End of song";
    if (!sSleepEnd) return nil;
    return [NSString stringWithFormat:@"%@ left", timeText(MAX(0, sSleepEnd.timeIntervalSinceNow))];
}

static UIMenu *sleepMenu(void) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *minutes in @[@5, @10, @15, @30, @45, @60]) {
        [items addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"%@ minutes", minutes] image:nil identifier:nil
                                           handler:^(UIAction *a) { startSleepTimer(minutes.doubleValue); }]];
    }
    [items addObject:[UIAction actionWithTitle:@"End of song" image:[UIImage systemImageNamed:@"music.note"] identifier:nil
                                       handler:^(UIAction *a) { startSleepTimer(0); }]];
    if (sSleepTimer) {
        UIAction *off = [UIAction actionWithTitle:@"Turn off timer" image:[UIImage systemImageNamed:@"xmark"] identifier:nil
                                          handler:^(UIAction *a) { stopSleepTimer(); }];
        off.attributes = UIMenuElementAttributesDestructive;
        [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[off]]];
    }
    NSString *summary = sleepSummary();
    return [UIMenu menuWithTitle:summary ? [NSString stringWithFormat:@"Sleep timer · %@", summary] : @"Sleep timer" children:items];
}

#pragma mark - the scrubber

@interface FZRScrubber : UIControl
@property (nonatomic) double value;          // 0…1
@property (nonatomic, readonly) BOOL scrubbing;
@end

@implementation FZRScrubber {
    UIView *_track, *_fill, *_thumb;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.22];
    _track.userInteractionEnabled = NO;
    _fill = [UIView new];
    _fill.backgroundColor = UIColor.whiteColor;
    _fill.userInteractionEnabled = NO;
    _thumb = [UIView new];
    _thumb.backgroundColor = UIColor.whiteColor;
    _thumb.userInteractionEnabled = NO;
    for (UIView *v in @[_track, _fill, _thumb]) [self addSubview:v];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Position";
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    return self;
}
- (void)setValue:(double)value {
    _value = MIN(1, MAX(0, isfinite(value) ? value : 0));
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    // chroma.pw: a 4 pt line with no knob; touched, it thickens and a knob shows.
    CGFloat thickness = _scrubbing ? 6 : 4, thumb = _scrubbing ? 16 : 0;
    CGFloat y = round(b.size.height / 2 - thickness / 2);
    _track.frame = CGRectMake(0, y, b.size.width, thickness);
    _fill.frame = CGRectMake(0, y, b.size.width * _value, thickness);
    _track.layer.cornerRadius = _fill.layer.cornerRadius = thickness / 2;
    _thumb.bounds = CGRectMake(0, 0, thumb, thumb);
    _thumb.layer.cornerRadius = thumb / 2;
    _thumb.hidden = thumb <= 0;
    _thumb.center = CGPointMake(MIN(MAX(thumb / 2, b.size.width * _value), b.size.width - thumb / 2), b.size.height / 2);
}
- (void)follow:(UITouch *)touch {
    CGFloat x = [touch locationInView:self].x;
    self.value = self.bounds.size.width > 0 ? x / self.bounds.size.width : 0;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _scrubbing = YES;
    [self follow:touch];
    FZRScrubFeedbackBegan(self.value);
    FZRAnimate(FZRMotionPress, ^{ [self layoutIfNeeded]; }, nil);
    return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self follow:touch]; FZRScrubFeedbackMoved(self.value); return YES; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _scrubbing = NO;
    FZRScrubFeedbackEnded();
    FZRAnimate(FZRMotionPress, ^{ [self layoutIfNeeded]; }, nil);
    [self sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    _scrubbing = NO;
    [self setNeedsLayout];
}
- (void)accessibilityIncrement { self.value += 0.05; [self sendActionsForControlEvents:UIControlEventPrimaryActionTriggered]; }
- (void)accessibilityDecrement { self.value -= 0.05; [self sendActionsForControlEvents:UIControlEventPrimaryActionTriggered]; }
@end

#pragma mark - lyrics

// NaviMus's own synced lyrics (FZNaviMusLyrics) as chroma.pw shows them (the user's screenshot): big bold lines on
// the left, the sung one white, the rest dimmed and blurred the further they are from it, the lines fading out at the
// top and bottom; a line tapped seeks there. Values from taurus/tweak/Sources/Redesigned/Lyrics/SGRKaraokeView.m and
// LyricsLook.m @ fe3211c (GPL-3.0): 30 pt bold lines 24 pt apart (its "Apple Music" look), dim 0.3, 1.4 pt of blur
// a line away up to 6, the sung line resting 28 % down, a 10 % fade at each edge, 3 s before following again after
// a scroll by hand.
static const CGFloat kLyricsDim = 0.3, kBlurPerLine = 1.4, kMaxBlur = 6;
// The size of the words and the room between lines: Settings → Lyrics → Lyrics look (FZRLyricsLook.h; 30 and 24 unset).
#define kLyricsSize (FZRLyricsLookNow().size)
#define kLyricsGap (FZRLyricsLookNow().spacing)
static const CGFloat kLyricsAnchor = 0.28, kLyricsEdgeFade = 0.1;
static const NSTimeInterval kBrowseHold = 3;
// The lyrics' and the queue's layout (taurus PlayerLyrics.x @ fe3211c, GPL-3.0).
static const CGFloat kThumbSide = 72, kThumbGap = 16, kTitleGap = 12, kLyricsTop = 20, kLyricsBottom = 8;

@interface FZRLyricsView : UIScrollView <UIScrollViewDelegate>
@property (nonatomic, copy) void (^seek)(NSTimeInterval seconds);
/// While the lines are on their own a tap on them only brings the controls back, it doesn't seek.
@property (nonatomic) BOOL seekOff;
- (BOOL)showSong:(NSString *)songID;
@property (nonatomic, readonly, copy) NSString *shownSong;
- (void)follow:(NSTimeInterval)seconds;
/// Builds the lines again in the chosen style (FZRLyricsStyle.current) and the word, translation and pronunciation choices.
- (void)restyle;
@property (nonatomic, readonly) BOOL hasTranslation, hasPronunciation;
@end

// Word by word, the dots of a break, a second voice, backing vocals, translation and pronunciation: FZRKaraoke.h,
// after taurus's SGRKaraokeView (GPL-3.0). The lyrics follow the song on a display link of their own while shown.
@implementation FZRLyricsView {
    FZRLyricsStyle *_style;
    FZSyncedLyrics *_lyrics;
    NSString *_song;
    NSString *_choices;                   // the word-by-word, translation and pronunciation choices the rows were built with
    CFTimeInterval _choicesChecked;
    NSArray<FZRLyricRow *> *_rows;
    NSMutableArray<UIView *> *_lines;     // each row's own view, which takes the blur (SGRKaraokeLineView's way)
    NSInteger _current;
    double _ms;                           // where the song was last drawn, in the lyrics' time
    CFTimeInterval _browsed;
    CAGradientLayer *_fade;
    CADisplayLink *_link;
}
// Room around a line's text inside its view, so its blur isn't cut off at the edges.
static const CGFloat kBlurRoom = 12;
// taurus's backing (0.62 of the line), the translation and pronunciation under it, and the open break's height.
static const CGFloat kBackingScale = 0.62, kExtraScale = 0.55, kBackingGap = 4, kExtraGap = 6, kBreakHeight = 34;
enum { kTagText = 1, kTagMark = 2, kTagBacking = 4, kTagPronunciation = 5, kTagTranslation = 6, kTagDots = 7 };

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsVerticalScrollIndicator = NO;
    self.alwaysBounceVertical = YES;
    self.delegate = self;
    self.clipsToBounds = NO;
    _lines = [NSMutableArray array];
    _rows = @[];
    _current = -1;
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    _fade.locations = @[@0, @(kLyricsEdgeFade), @(1 - kLyricsEdgeFade), @1];
    self.layer.mask = _fade;
    return self;
}

- (BOOL)hasTranslation { return FZRLyricRowsHaveTranslation(_rows); }
- (BOOL)hasPronunciation { return FZRLyricRowsHavePronunciation(_rows); }

// A second voice sings from the other side, unless the style centres every line.
static NSTextAlignment rowAlignment(FZRLyricRow *row, FZRLyricsStyle *style) {
    NSTextAlignment alignment = style ? style.alignment : NSTextAlignmentLeft;
    if (row.line.align != SGKaraokeAlignTrailing || alignment == NSTextAlignmentCenter) return alignment;
    return alignment == NSTextAlignmentRight ? NSTextAlignmentLeft : NSTextAlignmentRight;
}

static UILabel *extraLabel(NSString *text, NSInteger tag) {
    UILabel *label = [UILabel new];
    label.tag = tag;
    label.numberOfLines = 0;
    label.text = text;
    label.backgroundColor = UIColor.clearColor;
    return label;
}

static NSString *FZRLyricsChoices(void) {
    return [[NSString stringWithFormat:@"%d%d%d%d%@|%d%ld%@|", FZEnabled(FZRKeyLyricsWords), FZHidden(FZRKeyLyricsSimulate),
            FZHidden(FZRKeyLyricsTranslation), FZHidden(FZRKeyLyricsPronunciation), FZRLyricsStyle.current.key ?: @"",
            FZHidden(FZKeyLyricsGoogleTranslate), (long)FZLyricsTranslatorChosen(), FZLyricsTranslateTarget() ?: @""] stringByAppendingString:FZRLyricsLookKey()];
}

- (NSString *)shownSong { return _song; }

- (BOOL)showSong:(NSString *)songID {
    NSString *choices = FZRLyricsChoices();
    if (songID && [songID isEqualToString:_song] && _lyrics && _rows.count && [choices isEqualToString:_choices]) return YES;
    _choices = choices;
    _song = [songID copy];
    _lyrics = songID ? FZRKnownLyrics(songID) : nil;
    for (UIView *line in _lines) [line removeFromSuperview];
    [_lines removeAllObjects];
    _current = -1;
    _style = FZRLyricsStyle.current;
    _rows = _lyrics ? FZRLyricRowsFor(_lyrics) : @[];
    // Retrine's translation: the lines come back with theirs, and are built again.
    if (_lyrics && songID) {
        __weak typeof(self) weakView = self;
        NSString *asked = [songID copy];
        FZRTranslateLyrics(asked, ^(BOOL translated) {
            typeof(self) view = weakView;
            if (translated && view && [view->_song isEqualToString:asked]) [view restyle];
        });
    }
    BOOL translation = FZHidden(FZRKeyLyricsTranslation), pronunciation = FZHidden(FZRKeyLyricsPronunciation);
    NSMutableArray<SGKaraokeLine *> *sungLines = [NSMutableArray array];
    for (FZRLyricRow *row in _rows) if (row.line) [sungLines addObject:row.line];
    BOOL japanese = pronunciation && FZLyricsLooksJapanese(sungLines);
    for (NSUInteger i = 0; i < _rows.count; i++) {
        FZRLyricRow *row = _rows[i];
        UIView *holder = [UIView new];
        holder.backgroundColor = UIColor.clearColor;
        holder.opaque = NO;
        if (!row.line) {
            FZRKaraokeDots *dots = [[FZRKaraokeDots alloc] initWithSide:round(kLyricsSize * 0.5) color:_style.unsung ?: FZRPrimary()];
            dots.tag = kTagDots;
            dots.alignment = i + 1 < _rows.count ? rowAlignment(_rows[i + 1], _style) : (_style ? _style.alignment : NSTextAlignmentLeft);
            [holder addSubview:dots];
            holder.userInteractionEnabled = NO;
            holder.alpha = 0;
        } else {
            // The style's marker behind the sung line (Highlighter's highlight, Subtitles' pill).
            UIView *mark = [UIView new];
            mark.tag = kTagMark;
            mark.hidden = YES;
            mark.layer.cornerCurve = kCACornerCurveContinuous;
            [holder addSubview:mark];
            FZRKaraokeText *text = [[FZRKaraokeText alloc] initWithLine:row.line uppercase:_style.uppercase];
            text.tag = kTagText;
            [holder addSubview:text];
            if (row.line.backing.words.count) {
                FZRKaraokeText *backing = [[FZRKaraokeText alloc] initWithLine:row.line.backing uppercase:_style.uppercase];
                backing.tag = kTagBacking;
                [holder addSubview:backing];
            }
            if (pronunciation && row.line.pronunciation.words.count) [holder addSubview:extraLabel(SGKaraokeLineText(row.line.pronunciation), kTagPronunciation)];
            // Retrine: a line in another script, read in Latin letters, where the source gave no pronunciation.
            else if (pronunciation) {
                NSString *latin = FZLyricsRomanised(SGKaraokeLineText(row.line), japanese);
                if (latin) [holder addSubview:extraLabel(latin, kTagPronunciation)];
            }
            if (translation && row.line.translation.length) [holder addSubview:extraLabel(row.line.translation, kTagTranslation)];
            [holder addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
        }
        Class cls = NSClassFromString(@"CAFilter");
        SEL make = NSSelectorFromString(@"filterWithType:");
        if ([cls respondsToSelector:make]) holder.layer.filters = @[((id (*)(id, SEL, NSString *))objc_msgSend)(cls, make, @"gaussianBlur")];
        [self addSubview:holder];
        [_lines addObject:holder];
    }
    self.contentOffset = CGPointZero;
    [self setNeedsLayout];
    [self restyleAnimated:NO];
    return _rows.count > 0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = CGRectMake(-kBlurRoom, self.contentOffset.y, self.bounds.size.width + 2 * kBlurRoom, self.bounds.size.height);
    [CATransaction commit];
    CGFloat anchor = _style ? _style.anchor : kLyricsAnchor;
    CGFloat width = self.bounds.size.width, y = self.bounds.size.height * anchor;
    for (NSUInteger i = 0; i < _lines.count && i < _rows.count; i++) {
        UIView *holder = _lines[i];
        FZRLyricRow *row = _rows[i];
        if (!row.line) {
            // A break takes room only while it is on: the lines close up over it otherwise, as Apple Music's do.
            BOOL open = (NSInteger)i == _current;
            CGFloat height = open ? kBreakHeight : 0;
            holder.frame = CGRectMake(-kBlurRoom, y - kBlurRoom, width + 2 * kBlurRoom, height + 2 * kBlurRoom);
            UIView *dots = [holder viewWithTag:kTagDots];
            CGFloat side = round(kLyricsSize * 0.5);
            dots.frame = CGRectMake(kBlurRoom, kBlurRoom + (kBreakHeight - side) / 2 - (open ? 0 : kBreakHeight / 2), width, side);
            if (open) y += height + kLyricsGap;
            continue;
        }
        FZRKaraokeText *text = [holder viewWithTag:kTagText];
        CGFloat height = [text heightForWidth:width];
        text.frame = CGRectMake(kBlurRoom, kBlurRoom, width, height);
        CGFloat bottom = kBlurRoom + height;
        for (NSNumber *tag in @[@(kTagBacking), @(kTagPronunciation), @(kTagTranslation)]) {
            UIView *part = [holder viewWithTag:tag.integerValue];
            if (!part) continue;
            CGFloat partHeight = [part isKindOfClass:FZRKaraokeText.class] ? [(FZRKaraokeText *)part heightForWidth:width]
                                                                           : ceil([part sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
            bottom += tag.integerValue == kTagBacking ? kBackingGap : kExtraGap;
            part.frame = CGRectMake(kBlurRoom, bottom, width, partHeight);
            bottom += partHeight;
        }
        holder.frame = CGRectMake(-kBlurRoom, y - kBlurRoom, width + 2 * kBlurRoom, bottom + kBlurRoom);
        UIView *mark = [holder viewWithTag:kTagMark];
        CGFloat textWidth = [text textWidthForWidth:width];
        NSTextAlignment alignment = rowAlignment(row, _style);
        CGFloat x = alignment == NSTextAlignmentCenter ? (width - textWidth) / 2 : alignment == NSTextAlignmentRight ? width - textWidth : 0;
        if (_style.pill) {
            mark.frame = CGRectMake(kBlurRoom + x - 10, kBlurRoom - 4, textWidth + 20, height + 8);
            mark.layer.cornerRadius = MIN(18, (height + 8) / 2);
        } else {
            mark.frame = CGRectMake(kBlurRoom + x - 6, kBlurRoom - 2, textWidth + 12, height + 4);
            mark.layer.cornerRadius = 4;
        }
        y += bottom - kBlurRoom + kLyricsGap;
    }
    CGSize size = CGSizeMake(width, y + self.bounds.size.height * (1 - anchor));
    if (!CGSizeEqualToSize(self.contentSize, size)) self.contentSize = size;
}

// A line's blur eases from wherever it is on screen (SGRKaraokeView's -setBlur:, 0.6 s).
static void blurLine(UIView *holder, CGFloat radius, BOOL animated) {
    if (!holder.layer.filters.count) return;
    NSString *path = @"filters.gaussianBlur.inputRadius";
    id shown = [holder.layer.presentationLayer valueForKeyPath:path];
    [holder.layer setValue:@(radius) forKeyPath:path];
    if (!animated) return;
    CABasicAnimation *ease = [CABasicAnimation animationWithKeyPath:path];
    ease.fromValue = [shown isKindOfClass:NSNumber.class] ? shown : @(radius);
    ease.toValue = @(radius);
    ease.duration = 0.6;
    ease.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [holder.layer addAnimation:ease forKey:@"blur"];
}

// One of a line's texts in the style: unsung in the unsung colour (or as an outline), sung in the sung colour (or
// gradient); while a word-timed line is sung, its words not reached yet stay as dim as the other lines.
- (void)paintText:(FZRKaraokeText *)text size:(CGFloat)size alignment:(NSTextAlignment)alignment sung:(BOOL)sung wordTimed:(BOOL)wordTimed {
    if (!text) return;
    FZRLyricsStyle *style = _style;
    UIFont *font = [style fontOfSize:size];
    NSMutableDictionary *common = [NSMutableDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
    if (style.tracking != 0) common[NSKernAttributeName] = @(style.tracking * size);
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.alignment = alignment;
    common[NSParagraphStyleAttributeName] = paragraph;
    NSMutableDictionary *unsung = [common mutableCopy], *lit = [common mutableCopy];
    UIColor *plain = style.unsung ?: FZRPrimary();
    if (style.outline) {
        unsung[NSForegroundColorAttributeName] = UIColor.clearColor;
        unsung[NSStrokeColorAttributeName] = plain;
        unsung[NSStrokeWidthAttributeName] = @3;
    } else {
        unsung[NSForegroundColorAttributeName] = sung && wordTimed ? [plain colorWithAlphaComponent:CGColorGetAlpha(plain.CGColor) * MAX(style.dim, 0.35)] : plain;
    }
    lit[NSForegroundColorAttributeName] = [style sungColorForLineHeight:font.lineHeight];
    [text paintBase:unsung lit:lit];
    // The style's glow, scaled by the look's; a style without one glows white on its sung words when the look asks.
    CGFloat glow = FZRLyricsLookNow().glow;
    text.lit.layer.shadowOpacity = 0;   // its holder glows instead (not cut by the fill's mask)
    for (UIView *view in @[text.base, text.litGlow]) {
        BOOL isLit = view == text.litGlow;
        if (glow > 0 && (style.glow || isLit)) {
            view.layer.shadowColor = (style.glow ?: UIColor.whiteColor).CGColor;
            view.layer.shadowRadius = FZRGlowRadius(style.glow ? style.glowRadius : 6, glow);
            view.layer.shadowOffset = CGSizeZero;
            view.layer.shadowOpacity = FZRGlowOpacity(style.glow ? (isLit ? 1 : 0.35f) : 0.45f, glow);
        } else {
            view.layer.shadowOpacity = 0;
        }
    }
    if (!sung) [text showUnlit];
    else if (!wordTimed) [text showLit];
    else { [text setNeedsLayout]; [text layoutIfNeeded]; [text fillTo:_ms]; }
}

- (void)paintLine:(UIView *)holder row:(FZRLyricRow *)row sung:(BOOL)sung {
    if (!row.line) return;
    FZRLyricsStyle *style = _style;
    NSTextAlignment alignment = rowAlignment(row, style);
    [self paintText:[holder viewWithTag:kTagText] size:kLyricsSize alignment:alignment sung:sung wordTimed:row.wordTimed];
    [self paintText:[holder viewWithTag:kTagBacking] size:round(kLyricsSize * kBackingScale) alignment:alignment sung:sung wordTimed:row.wordTimed];
    for (NSNumber *tag in @[@(kTagPronunciation), @(kTagTranslation)]) {
        UILabel *label = [holder viewWithTag:tag.integerValue];
        if (!label) continue;
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.alignment = alignment;
        UIColor *color = style.outline ? FZRPrimary() : (style.unsung ?: FZRPrimary());
        label.attributedText = [[NSAttributedString alloc] initWithString:label.text ?: @"" attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:round(kLyricsSize * kExtraScale) weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: [color colorWithAlphaComponent:CGColorGetAlpha(color.CGColor) * (sung ? 0.8 : 0.6)],
            NSParagraphStyleAttributeName: paragraph}];
    }
    UIView *mark = [holder viewWithTag:kTagMark];
    mark.backgroundColor = style.mark;
    mark.hidden = !(sung && style.mark);
}

- (void)restyle {
    NSString *song = _song;
    _song = nil;
    _lyrics = nil;
    [self showSong:song];
}

- (void)restyleAnimated:(BOOL)animated {
    CGFloat lookBlur = FZRLyricsLookNow().blur;
    CGFloat perLine = kBlurPerLine * lookBlur * (_style ? _style.blur : 1), dim = _style ? _style.dim : kLyricsDim;
    for (NSUInteger i = 0; i < _lines.count && i < _rows.count; i++) {
        NSInteger distance = _current < 0 ? 1 : labs((NSInteger)i - _current);
        UIView *holder = _lines[i];
        FZRLyricRow *row = _rows[i];
        blurLine(holder, MIN(kMaxBlur * MAX(1, lookBlur), perLine * distance), animated);
        BOOL sung = distance == 0 && _current >= 0;
        NSNumber *was = objc_getAssociatedObject(holder, @selector(paintLine:row:sung:));
        if (row.line && (!was || was.boolValue != sung)) {
            objc_setAssociatedObject(holder, @selector(paintLine:row:sung:), @(sung), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (animated) [UIView transitionWithView:holder duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                                          animations:^{ [self paintLine:holder row:row sung:sung]; } completion:nil];
            else [self paintLine:holder row:row sung:sung];
        }
    }
    void (^apply)(void) = ^{
        for (NSUInteger i = 0; i < self->_lines.count && i < self->_rows.count; i++) {
            NSInteger distance = self->_current < 0 ? 1 : labs((NSInteger)i - self->_current);
            self->_lines[i].alpha = !self->_rows[i].line ? (distance == 0 ? 1 : 0) : distance == 0 ? 1 : dim;
        }
    };
    if (animated) [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                                   animations:apply completion:nil];
    else apply();
}
- (void)tapped:(UITapGestureRecognizer *)tap {
    NSUInteger index = [_lines indexOfObject:tap.view];
    if (self.seekOff || index == NSNotFound || index >= _rows.count || !self.seek || !_rows[index].line) return;
    self.seek(MAX(0, (_rows[index].start + _lyrics.offset) / 1000.0));
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll { _browsed = CACurrentMediaTime(); }
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll { _browsed = CACurrentMediaTime(); }

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_link invalidate];
    _link = nil;
    if (!self.window) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
    _link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    _link.paused = self.hidden;
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
// No frames while the lyrics are hidden (the queue or the cover shown): the link ran at 60 fps for nothing.
- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    _link.paused = hidden;
}
- (void)step {
    if (self.hidden || self.alpha < 0.01 || !_rows.count) return;
    // A choice changed in Frozio's settings while the lyrics are up: rebuilt with it (checked about once a second).
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _choicesChecked > 1) {
        _choicesChecked = now;
        if (_choices && ![FZRLyricsChoices() isEqualToString:_choices]) [self restyle];
    }
    [self follow:FZNowPlayingElapsed()];
}

- (void)follow:(NSTimeInterval)seconds {
    if (!_lyrics || !_rows.count) return;
    double ms = seconds * 1000 - _lyrics.offset;
    _ms = ms;
    NSInteger current = -1;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        if (_rows[i].start <= ms) current = (NSInteger)i; else break;
    }
    if (current != _current) {
        BOOL breaks = (_current >= 0 && (NSUInteger)_current < _rows.count && !_rows[(NSUInteger)_current].line)
                   || (current >= 0 && !_rows[(NSUInteger)current].line);
        _current = current;
        [self restyleAnimated:YES];
        BOOL follows = current >= 0 && !self.isDragging && !self.isDecelerating && CACurrentMediaTime() - _browsed >= kBrowseHold;
        if (follows || breaks) {
            FZRAnimate(FZRMotionLayout, ^{
                [self setNeedsLayout];
                [self layoutIfNeeded];
                if (!follows || (NSUInteger)current >= self->_lines.count) return;
                UIView *holder = self->_lines[(NSUInteger)current];
                CGFloat lineTop = CGRectGetMinY(holder.frame) + kBlurRoom;
                CGFloat target = MAX(0, MIN(lineTop - self.bounds.size.height * (self->_style ? self->_style.anchor : kLyricsAnchor),
                                            self.contentSize.height - self.bounds.size.height));
                self.contentOffset = CGPointMake(0, target);
            }, nil);
        }
    }
    [self drawCurrent];
}

// The sung line's sweep, or the break's dots, where the song is now.
- (void)drawCurrent {
    if (_current < 0 || (NSUInteger)_current >= _rows.count || (NSUInteger)_current >= _lines.count) return;
    FZRLyricRow *row = _rows[(NSUInteger)_current];
    UIView *holder = _lines[(NSUInteger)_current];
    if (!row.line) {
        [(FZRKaraokeDots *)[holder viewWithTag:kTagDots] showMs:_ms from:row.start to:row.end];
        return;
    }
    if (!row.wordTimed) return;
    [(FZRKaraokeText *)[holder viewWithTag:kTagText] fillTo:_ms];
    [(FZRKaraokeText *)[holder viewWithTag:kTagBacking] fillTo:_ms];
}
@end

#pragma mark - queue

// NaviMus's queue (FZRQueue) in its own sections, as NaviMus's player lists it: what was added to play next, the rest
// of what's playing, then autoplay. A song tapped is reached with NaviMus's own next-track handler, once per song
// before it, so NaviMus's queue stays its own.
@interface FZRQueueView : UITableView <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, readonly) NSCache<NSString *, UIImage *> *coverCache;
- (void)reload;
/// Loads every queued song's cover ahead, so the list shows them at once (called as the song changes).
+ (void)prefetch;
@end

// Covers for the queue, kept for the whole session: the playing song's own artwork goes in at once under its cover ID
// (most of the queue is the same album), the rest load in the background as soon as the queue is known.
static NSCache<NSString *, UIImage *> *queueCovers(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 300; });
    return cache;
}

static UIImage *placeholderCover(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(44, 44)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:1 alpha:0.08] setFill];
            UIRectFill(CGRectMake(0, 0, 44, 44));
        }];
    });
    return image;
}

@implementation FZRQueueView {
    NSArray<NSDictionary *> *_sections;   // {title, songs}
    NSCache<NSString *, UIImage *> *_covers;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame style:UITableViewStylePlain])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.dataSource = self;
    self.delegate = self;
    self.rowHeight = 60;
    self.showsVerticalScrollIndicator = NO;
    // Rows flush with the section titles and the player's 24 pt margin.
    self.layoutMargins = UIEdgeInsetsZero;
    self.cellLayoutMarginsFollowReadableWidth = NO;
    self.preservesSuperviewLayoutMargins = NO;
    if (@available(iOS 15.0, *)) self.sectionHeaderTopPadding = 0;
    _covers = queueCovers();
    [self registerClass:UITableViewCell.class forCellReuseIdentifier:@"song"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(coverLoaded:) name:@"fz.redesign.queueCoverLoaded" object:nil];
    return self;
}
// From the first song on, whether or not the player is open, so the covers are there when the queue is.
+ (void)load {
    [NSNotificationCenter.defaultCenter addObserverForName:FZNowPlayingDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        static NSString *lastSong;
        NSString *song = FZNowPlayingSongID();
        if (!song || [song isEqualToString:lastSong]) return;
        lastSong = song;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [FZRQueueView prefetch]; });
        // The lyrics too, so they're there at once when asked for.
        FZRFetchLyrics(song, FZNowPlayingInfo(), ^(FZSyncedLyrics *lyrics) {});
    }];
}

+ (void)prefetch {
    NSDictionary *queue = FZRNaviMusQueue();
    if (!queue) return;
    NSCache *cache = queueCovers();
    NSString *current = string(queue[@"current"][@"coverArt"]);
    UIImage *artwork = current && ![cache objectForKey:current] ? FZNowPlayingArtwork(CGSizeMake(132, 132)) : nil;
    if (artwork) [cache setObject:artwork forKey:current];
    if (!FZServerReady()) return;
    static NSMutableSet *loading;
    if (!loading) loading = [NSMutableSet set];
    for (NSString *part in @[@"next", @"context", @"autoplay"]) {
        for (NSDictionary *song in queue[part]) {
            NSString *cover = string(song[@"coverArt"]);
            if (!cover || [cache objectForKey:cover] || [loading containsObject:cover]) continue;
            [loading addObject:cover];
            FZServerImage(FZServerCoverURL(cover, 132), ^(UIImage *image) {
                [loading removeObject:cover];
                if (image) [cache setObject:image forKey:cover];
                [NSNotificationCenter.defaultCenter postNotificationName:@"fz.redesign.queueCoverLoaded" object:cover];
            });
        }
    }
}

- (void)coverLoaded:(NSNotification *)note {
    NSString *cover = note.object;
    NSMutableArray *paths = [NSMutableArray array];
    for (NSIndexPath *path in self.indexPathsForVisibleRows) {
        if ((NSUInteger)path.section >= _sections.count) { [self reloadData]; return; }
        NSArray *songs = _sections[(NSUInteger)path.section][@"songs"];
        if ((NSUInteger)path.row >= songs.count || (NSInteger)songs.count != [self numberOfRowsInSection:path.section]) { [self reloadData]; return; }
        NSDictionary *song = songs[(NSUInteger)path.row];
        if ([string(song[@"coverArt"]) isEqualToString:cover]) [paths addObject:path];
    }
    // reloadRows throws when the table's counts are behind its data; checked above.
    if (paths.count && (NSInteger)_sections.count == self.numberOfSections) [self reloadRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationNone];
    else if (paths.count) [self reloadData];
}

- (void)reload {
    [FZRQueueView prefetch];
    NSDictionary *queue = FZRNaviMusQueue();
    NSMutableArray *sections = [NSMutableArray array];
    NSString *album = string(queue[@"current"][@"album"]);
    NSArray *parts = @[@[@"next", @"Playing Next"], @[@"context", album ? [@"Next from: " stringByAppendingString:album] : @"Up Next"], @[@"autoplay", @"Autoplay"]];
    for (NSArray *part in parts) {
        NSArray *songs = queue[part[0]];
        if ([songs isKindOfClass:NSArray.class] && songs.count) [sections addObject:@{@"title": part[1], @"songs": songs}];
    }
    _sections = sections;
    [self reloadData];
    self.backgroundView = sections.count ? nil : ({
        UILabel *empty = [UILabel new];
        empty.text = queue ? @"Nothing up next" : @"NaviMus's queue shows once a song has started";
        empty.textColor = FZRSecondary();
        empty.textAlignment = NSTextAlignmentCenter;
        empty.numberOfLines = 0;
        empty.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
        empty;
    });
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)[_sections[(NSUInteger)section][@"songs"] count]; }
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return 36; }
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    UILabel *title = [UILabel new];
    title.text = _sections[(NSUInteger)section][@"title"];
    title.font = FZRFont(UIFontTextStyleHeadline, UIFontWeightBold, UIContentSizeCategoryExtraLarge);
    title.textColor = FZRPrimary();
    UIView *header = [UIView new];
    [header addSubview:title];
    title.frame = CGRectMake(0, 8, table.bounds.size.width, 22);
    return header;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"song" forIndexPath:path];
    NSDictionary *song = _sections[(NSUInteger)path.section][@"songs"][(NSUInteger)path.row];
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = string(song[@"title"]) ?: @"";
    content.secondaryText = string(song[@"artist"]);
    content.textProperties.font = FZRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    content.textProperties.color = FZRPrimary();
    content.textProperties.numberOfLines = 1;
    content.secondaryTextProperties.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    content.secondaryTextProperties.color = FZRSecondary();
    content.secondaryTextProperties.numberOfLines = 1;
    content.imageProperties.maximumSize = CGSizeMake(44, 44);
    content.imageProperties.reservedLayoutSize = CGSizeMake(44, 44);
    content.imageProperties.cornerRadius = 6;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
    content.imageToTextPadding = 12;
    NSString *cover = string(song[@"coverArt"]);
    UIImage *image = cover ? [_covers objectForKey:cover] : nil;
    content.image = image ?: placeholderCover();
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.clearColor;
    cell.preservesSuperviewLayoutMargins = NO;
    cell.layoutMargins = UIEdgeInsetsZero;
    cell.contentView.preservesSuperviewLayoutMargins = NO;
    cell.contentView.layoutMargins = UIEdgeInsetsZero;
    UIView *pressed = [UIView new];
    pressed.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    cell.selectedBackgroundView = pressed;
    if (cover && !image) [FZRQueueView prefetch];
    return cell;
}
- (NSCache<NSString *, UIImage *> *)coverCache { return _covers; }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSUInteger steps = 1;
    for (NSInteger section = 0; section < path.section; section++) steps += [_sections[(NSUInteger)section][@"songs"] count];
    steps += (NSUInteger)path.row;
    FZLog("player: queue song %lu ahead", (unsigned long)steps);
    MPRemoteCommand *next = MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand;
    for (NSUInteger i = 0; i < steps; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ FZRemoteSend(next); });
    }
}
@end

#pragma mark - the player

NSString *const FZRKeyPlayerBackground = @"fz.redesign.player.backdrop";     // 0 fluid artwork (Kawarp), 1 blurred cover, 2 colours, 3 cover
NSString *const FZRKeyPlayerRightSlot = @"fz.redesign.player.rightSlot";     // right of next: 0 sleep timer, 1 repeat

// Measured on chroma.pw's player (the user's screenshot, 390 × 844): ⌄ and ⋯ in 44 pt glass circles centred 71 pt
// down, the album name between them; the cover 24 pt from the sides with its top 84 pt under the header's centre;
// the title Title 1 bold, the explicit badge and artist Body under it, + (download here) at the right; the 4 pt
// scrubber 62 pt over the controls; shuffle, previous, a bare 44 pt play/pause glyph, next and the sleep timer
// centred at 36, 112, 195, 278 and 354 pt; lyrics, AirPlay and queue at 20 %, 50 % and 80 % of the width, centred
// 22 pt above the 34 pt bottom inset.
static const CGFloat kCoverBelowHeader = 84, kControlsAboveFooter = 70, kTimesAboveControls = 62, kSkipOffset = 83;

@interface FZRPlayerViewController : UIViewController <UIScrollViewDelegate, UIGestureRecognizerDelegate>
@end


@implementation FZRCoverPicker {
    NSArray<NSString *> *_names, *_shown;
    NSString *_chosen;
}
- (instancetype)initWithNames:(NSArray<NSString *> *)names chosen:(NSString *)chosen album:(NSString *)album {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    _names = names ?: @[];
    _chosen = chosen;
    self.title = album;
    // The album's name as the first search, so its likely videos are at the top.
    NSString *first = [album componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"([-"]].firstObject;
    NSString *word = [first stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.text = word;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(close)];
    [self filter:word];
    return self;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)filter:(NSString *)text {
    NSString *needle = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _shown = needle.length ? [_names filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS[cd] %@", needle]] : _names;
    if (needle.length && !_shown.count) _shown = _names;
    [self.tableView reloadData];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search { [self filter:search.searchBar.text]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_shown.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return _names.count ? @"Kept for this album for good. Match automatically again undoes it." : @"No videos in the covers folder.";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"name"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"name"];
    NSString *name = _shown[(NSUInteger)path.row];
    cell.textLabel.text = name.stringByDeletingPathExtension;
    cell.textLabel.numberOfLines = 2;
    cell.accessoryType = [name isEqualToString:_chosen] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *name = _shown[(NSUInteger)path.row];
    if (self.picked) self.picked(name);
    [self close];
}
@end

// Sees every touch on the player and takes none (taurus 2's SGRPlayerTouchWatcher): never recognizes, only reports a
// finger down and the last one up.
@interface FZRTouchWatcher : UIGestureRecognizer <UIGestureRecognizerDelegate>
@property (nonatomic, copy) void (^began)(void), (^lifted)(void);
@end
@implementation FZRTouchWatcher {
    BOOL _down;
}
- (instancetype)init {
    if (!(self = [super initWithTarget:nil action:nil])) return nil;
    self.delegate = self;
    self.cancelsTouchesInView = NO;
    self.delaysTouchesBegan = NO;
    self.delaysTouchesEnded = NO;
    return self;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)r shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)o { return YES; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)o { return NO; }
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)o { return NO; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_down && self.began) self.began();
    _down = YES;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self liftedFrom:event]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self liftedFrom:event]; }
- (void)liftedFrom:(UIEvent *)event {
    for (UITouch *touch in [event touchesForGestureRecognizer:self])
        if (touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled) return;
    self.state = UIGestureRecognizerStateFailed;
}
- (void)reset {
    [super reset];
    if (!_down) return;
    _down = NO;
    if (self.lifted) self.lifted();
}
@end

@implementation FZRPlayerViewController {
    NSString *_importingFor;   // the song an .lrc file is being picked for
    FZRAnimatedCoverView *_animated, *_animatedBackdrop;
    UIView *_animatedScrim;   // darkens the full-screen video at the top and bottom, for the controls
    BOOL _backdropShowing;
    FZRVisualizerView *_visualizer, *_lyricsShader;
    NSString *_animatedAlbum;   // "artist|album" the animated cover was asked for
    FZRArtworkField *_field;
    FZRKawarpView *_fluid;
    FZRRoundButton *_close, *_more;
    UILabel *_contextName;
    UIView *_plate;
    UIImageView *_cover;
    FZRLyricsView *_lyrics;
    FZRQueueView *_queueList;
    UILabel *_title, *_artist, *_explicitBadge;
    FZRRoundButton *_download;
    FZRScrubber *_scrubber;
    UILabel *_elapsed, *_remaining;
    FZRRoundButton *_shuffle, *_previous, *_next, *_play, *_slot;
    UIView *_shuffleDot;
    AVRoutePickerView *_route;
    FZRRoundButton *_lyricsButton, *_queue;
    NSTimer *_timer;
    NSString *_coverSong, *_downloadedSong, *_lovedSong;
    NSString *_serverCoverSong;   // the song whose cover was asked of the server
    NSDictionary *_pending;          // the song a skip goes to, shown at once (NaviMus reports it only once it loads)
    NSString *_pendingFrom;          // the song playing when it was asked
    CFTimeInterval _pendingUntil;
    BOOL _lyricsOpen, _queueOpen, _shuffleOn;
    NSInteger _repeatMode;   // 0 off, 1 all, 2 one
    // The lines on their own (taurus 2's PlayerLyrics.x): after kRest untouched while playing, the controls fade.
    BOOL _alone, _touching;
    NSTimer *_rest;
    UITapGestureRecognizer *_wake;
}

- (instancetype)init {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    self.transitioningDelegate = FZRPlayerTransitioning();   // grows out of the mini player and back into it
    self.modalPresentationCapturesStatusBarAppearance = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    _shuffleOn = center.changeShuffleModeCommand.currentShuffleType != MPShuffleTypeOff;
    MPRepeatType repeat = center.changeRepeatModeCommand.currentRepeatType;
    _repeatMode = repeat == MPRepeatTypeAll ? 1 : repeat == MPRepeatTypeOne ? 2 : 0;
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

/// The still cover, for the open/close animation.
- (UIImageView *)coverView { return _cover; }

- (FZRRoundButton *)button:(NSString *)symbol size:(CGFloat)size label:(NSString *)label action:(SEL)action {
    FZRRoundButton *button = [[FZRRoundButton alloc] initWithSymbol:symbol pointSize:size weight:UIImageSymbolWeightRegular label:label];
    button.circled = NO;
    if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    return button;
}

- (UILabel *)label:(UIFontTextStyle)style weight:(UIFontWeight)weight color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.font = FZRFont(style, weight, UIContentSizeCategoryExtraExtraLarge);
    label.textColor = color;
    [self.view addSubview:label];
    return label;
}

// Shows `image` as the song's cover everywhere in the player.
- (void)showCover:(UIImage *)image forSong:(NSString *)song {
    if (!image) return;
    BOOL animated = _cover.image != nil && self.view.window != nil;
    if (animated) {
        [UIView transitionWithView:_cover duration:FZRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{ self->_cover.image = image; } completion:nil];
    } else {
        _cover.image = image;
    }
    [_field setArtwork:image identity:song animated:animated];
    [_fluid setImage:image animated:animated];
    [_visualizer setImage:image];
    [_lyricsShader setImage:image];
    _coverSong = song;
    [self prefetchAnimatedCovers];
}

// chroma.pw's player: Fluid artwork (its Kawarp field) behind everything; the redesign's other fields as options.
- (void)applyBackground {
    NSInteger kind = FZInt(FZRKeyPlayerBackground, 0);
    BOOL fluid = kind == 0 && _fluid.available;
    _fluid.hidden = !fluid;
    _field.hidden = fluid;
    _field.showsBackdrop = YES;
    _field.flows = kind == 2;
    _field.fluid = NO;
    _field.fills = kind == 3;
    if (fluid) FZRApplyFluidLook(_fluid);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *view = self.view;
    view.backgroundColor = FZRNeutralField();
    view.clipsToBounds = YES;
    _field = [[FZRArtworkField alloc] initWithFrame:view.bounds];
    _field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _field.bleed = UIEdgeInsetsMake(200, 0, 600, 0);
    [view addSubview:_field];
    _fluid = [[FZRKawarpView alloc] initWithFrame:view.bounds];
    _fluid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:_fluid];
    // An animated cover over the whole screen, under everything else.
    _animatedBackdrop = [[FZRAnimatedCoverView alloc] initWithFrame:view.bounds];
    _animatedBackdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:_animatedBackdrop];
    _animatedScrim = [[UIView alloc] initWithFrame:view.bounds];
    _animatedScrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _animatedScrim.userInteractionEnabled = NO;
    _animatedScrim.alpha = 0;
    CAGradientLayer *shade = [CAGradientLayer layer];
    shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.45].CGColor, (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                     (id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.75].CGColor];
    shade.locations = @[@0, @0.22, @0.45, @0.85];
    shade.frame = view.bounds;
    shade.needsDisplayOnBoundsChange = YES;
    [_animatedScrim.layer addSublayer:shade];
    [view addSubview:_animatedScrim];
    // Lyrics shaders: a shader moving with the music behind the lines.
    _lyricsShader = [[FZRVisualizerView alloc] initWithFrame:view.bounds];
    _lyricsShader.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _lyricsShader.style = FZRVisualizerNebula;
    _lyricsShader.intensity = 0.8;
    _lyricsShader.alpha = 0;
    _lyricsShader.hidden = YES;
    [view addSubview:_lyricsShader];
    [self applyBackground];

    _close = [self button:@"chevron.down" size:20 label:@"Close" action:@selector(closePlayer)];
    _close.circled = YES;
    _more = [self button:@"ellipsis" size:20 label:@"More" action:nil];
    _more.circled = YES;
    _contextName = [self label:UIFontTextStyleHeadline weight:UIFontWeightSemibold color:FZRPrimary()];
    _contextName.textAlignment = NSTextAlignmentCenter;

    // The shadow plate: a rounded rect under the cover carrying its shadow (shadow.artwork).
    _plate = [UIView new];
    _plate.layer.shadowColor = UIColor.blackColor.CGColor;
    _plate.layer.shadowOpacity = 0.45;
    _plate.layer.shadowRadius = 32;
    _plate.layer.shadowOffset = CGSizeMake(0, 12);
    [view addSubview:_plate];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = FZRRadiusArtwork;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    [_plate addSubview:_cover];
    _animated = [FZRAnimatedCoverView new];
    _animated.layer.cornerRadius = FZRRadiusArtwork;
    _animated.layer.cornerCurve = kCACornerCurveContinuous;
    [_plate addSubview:_animated];
    // The Visualizer behind the whole player, under the cover (as chroma.pw's shaders are).
    _visualizer = [[FZRVisualizerView alloc] initWithFrame:view.bounds];
    _visualizer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _visualizer.dim = 0.85;
    _visualizer.hidden = YES;
    [view insertSubview:_visualizer belowSubview:_animatedScrim];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(animatedCoversChanged) name:FZRAnimatedCoversDidChangeNotification object:nil];

    _lyrics = [FZRLyricsView new];
    _lyrics.alpha = 0;
    _lyrics.hidden = YES;
    __weak typeof(self) weakSelf = self;
    _lyrics.seek = ^(NSTimeInterval seconds) { FZRPlayFeedback(FZRFeedbackDetent); [weakSelf seekTo:seconds]; };
    [view addSubview:_lyrics];
    _queueList = [FZRQueueView new];
    _queueList.alpha = 0;
    _queueList.hidden = YES;
    [view addSubview:_queueList];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(queueChanged) name:FZRQueueDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(queueChanged) name:FZNowPlayingDidChangeNotification object:nil];

    _title = [self label:UIFontTextStyleTitle1 weight:UIFontWeightBold color:FZRPrimary()];
    _artist = [self label:UIFontTextStyleBody weight:UIFontWeightRegular color:FZRSecondary()];
    _artist.userInteractionEnabled = YES;
    _artist.accessibilityTraits = UIAccessibilityTraitButton;
    [_artist addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openArtist)]];
    // The explicit badge: a small rounded "E" in the secondary white before the artist.
    _explicitBadge = [self label:UIFontTextStyleCaption2 weight:UIFontWeightBold color:UIColor.blackColor];
    _explicitBadge.text = @"E";
    _explicitBadge.textAlignment = NSTextAlignmentCenter;
    _explicitBadge.backgroundColor = FZRTertiary();
    _explicitBadge.layer.cornerRadius = 3;
    _explicitBadge.layer.masksToBounds = YES;
    _download = [self button:@"plus.circle" size:30 label:@"Add to Playlist" action:@selector(titleButton)];

    _scrubber = [FZRScrubber new];
    [_scrubber addTarget:self action:@selector(scrubbing) forControlEvents:UIControlEventValueChanged];
    [_scrubber addTarget:self action:@selector(scrubbed) forControlEvents:UIControlEventPrimaryActionTriggered];
    [view addSubview:_scrubber];
    _elapsed = [self label:UIFontTextStyleCaption1 weight:UIFontWeightMedium color:FZRSecondary()];
    _remaining = [self label:UIFontTextStyleCaption1 weight:UIFontWeightMedium color:FZRSecondary()];
    _elapsed.font = FZRMonospacedDigitsFont(_elapsed.font);
    _remaining.font = FZRMonospacedDigitsFont(_remaining.font);
    _remaining.textAlignment = NSTextAlignmentRight;

    _shuffle = [self button:@"shuffle" size:kSmallGlyph label:@"Shuffle" action:@selector(toggleShuffle)];
    _shuffleDot = [UIView new];
    _shuffleDot.backgroundColor = FZRAccent();
    _shuffleDot.layer.cornerRadius = 2;
    _shuffleDot.userInteractionEnabled = NO;
    [view addSubview:_shuffleDot];
    _previous = [self button:@"backward.fill" size:kSkipGlyph label:@"Previous" action:@selector(previous)];
    _play = [self button:@"play.fill" size:44 label:@"Play" action:@selector(playPause)];
    _next = [self button:@"forward.fill" size:kSkipGlyph label:@"Next" action:@selector(next)];
    _slot = [self button:@"timer" size:kSmallGlyph label:@"Sleep timer" action:nil];

    _lyricsButton = [self button:@"quote.bubble" size:kSmallGlyph label:@"Lyrics" action:@selector(toggleLyrics)];
    _route = [AVRoutePickerView new];
    _route.prioritizesVideoDevices = NO;
    // As big as the lyrics and queue glyphs beside it, as spoti.pw draws it (AVRoutePickerView's own glyph is smaller).
    _route.transform = CGAffineTransformMakeScale(1.25, 1.25);
    [view addSubview:_route];
    _queue = [self button:@"list.bullet" size:kSmallGlyph label:@"Queue" action:@selector(openQueue)];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)];
    pan.delegate = self;
    [view addGestureRecognizer:pan];
    UITapGestureRecognizer *coverTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(playPause)];
    coverTap.numberOfTapsRequired = 2;
    [_plate addGestureRecognizer:coverTap];
    // The thumbnail brings the cover back from the lyrics or the queue.
    UITapGestureRecognizer *thumbTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(thumbTapped)];
    [thumbTap requireGestureRecognizerToFail:coverTap];
    [_plate addGestureRecognizer:thumbTap];
    // The lines on their own: every touch holds the clock (and starts it again once lifted), and while they are alone
    // a tap anywhere brings the controls back. Both take no touch from anything else.
    __weak typeof(self) weakPlayer = self;
    FZRTouchWatcher *watcher = [FZRTouchWatcher new];
    watcher.began = ^{ typeof(self) s = weakPlayer; if (s) { s->_touching = YES; [s->_rest invalidate]; s->_rest = nil; } };
    watcher.lifted = ^{ typeof(self) s = weakPlayer; if (s) { s->_touching = NO; [s restartRest]; } };
    [view addGestureRecognizer:watcher];
    _wake = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(woke)];
    _wake.cancelsTouchesInView = NO;
    _wake.delaysTouchesEnded = NO;
    _wake.delegate = self;
    _wake.enabled = NO;
    [view addGestureRecognizer:_wake];

    for (NSNotificationName name in @[FZNowPlayingDidChangeNotification, FZRSleepTimerDidChangeNotification, NSUserDefaultsDidChangeNotification, FZRFluidLookDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:name object:nil];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(routeChanged) name:AVAudioSessionRouteChangeNotification object:nil];
    [self refresh];
}

- (void)routeChanged { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; }); }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_timer invalidate];
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    [self refresh];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
    [self setAlone:NO animated:NO];
    [_rest invalidate];
    _rest = nil;
}

#pragma mark state

static BOOL externalRoute(void) {
    NSString *type = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject.portType;
    return type && ![type isEqualToString:AVAudioSessionPortBuiltInSpeaker] && ![type isEqualToString:AVAudioSessionPortBuiltInReceiver];
}

// The song a skip goes to, from NaviMus's queue, so the player changes the moment the button is tapped (NaviMus sets
// Now Playing only once the new song has loaded, up to a few seconds on a slow server). Kept until Now Playing
// names it, or 4 s.
- (void)expectSong:(NSDictionary *)song {
    if (![song isKindOfClass:NSDictionary.class] || !string(song[@"id"]) || [string(song[@"id"]) isEqualToString:FZNowPlayingSongID()]) return;
    _pending = song;
    _pendingFrom = FZNowPlayingSongID();
    _pendingUntil = CACurrentMediaTime() + 4;
    [self refresh];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
}

- (NSDictionary *)pendingSong {
    if (!_pending) return nil;
    NSString *now = FZNowPlayingSongID();
    // Done when Now Playing names it, when another song came instead, or after 4 s.
    if (CACurrentMediaTime() > _pendingUntil || [string(_pending[@"id"]) isEqualToString:now] || (now && _pendingFrom && ![now isEqualToString:_pendingFrom])) _pending = nil;
    return _pending;
}

static NSDictionary *firstIn(NSDictionary *queue, NSArray<NSString *> *parts) {
    for (NSString *part in parts) {
        NSArray *songs = [queue[part] isKindOfClass:NSArray.class] ? queue[part] : nil;
        if ([songs.firstObject isKindOfClass:NSDictionary.class]) return songs.firstObject;
    }
    return nil;
}

- (void)refresh {
    if (!self.isViewLoaded) return;
    NSDictionary *info = FZNowPlayingInfo();
    NSDictionary *pending = [self pendingSong];
    NSString *songID = pending ? string(pending[@"id"]) : FZNowPlayingSongID();
    if (pending) {
        _title.text = string(pending[@"title"]) ?: @"";
        _artist.text = string(pending[@"artist"]) ?: @"";
        _contextName.text = string(pending[@"album"]) ?: _contextName.text;
    } else {
        _title.text = string(info[MPMediaItemPropertyTitle]) ?: @"Not playing";
        _artist.text = string(info[MPMediaItemPropertyArtist]) ?: string(info[MPMediaItemPropertyAlbumArtist]) ?: @"";
        _contextName.text = string(info[MPMediaItemPropertyAlbumTitle]) ?: @"";
    }
    // spoti.pw's E before the artist: NaviMus's Now Playing doesn't say, so the server's explicitStatus, else the
    // public catalogues (FZRExplicit), answer once per song, kept for good.
    id explicitFlag = pending ? nil : (info[@"isExplicit"] ?: info[MPMediaItemPropertyIsExplicit]);
    BOOL explicit = [explicitFlag respondsToSelector:@selector(boolValue)] && [explicitFlag boolValue];
    if (!explicit) explicit = [self songIsExplicit:songID];
    BOOL badgeWasHidden = _explicitBadge.hidden;
    _explicitBadge.hidden = !explicit || !FZEnabled(FZRKeyExplicitBadge);
    if (badgeWasHidden != _explicitBadge.hidden) [self.view setNeedsLayout];
    _contextName.hidden = !FZEnabled(FZRKeyPlayerContext);
    [self applyBackground];

    if (pending) {
        // The new song's cover from NaviMus's own cache, at once; the rest follows when NaviMus reports the song.
        NSString *coverID = string(pending[@"coverArt"]);
        UIImage *image = coverID ? FZRNaviMusCachedCover(coverID) : nil;
        if (image && ![songID isEqualToString:_coverSong]) {
            [UIView transitionWithView:_cover duration:FZRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ self->_cover.image = image; } completion:nil];
            [_field setArtwork:image identity:songID animated:YES];
            [_fluid setImage:image animated:YES];
            _coverSong = songID;
        }
        [self updateSkipButtons];
        [self.view setNeedsLayout];
        return;
    }

    NSString *song = FZNowPlayingSongID() ?: _title.text;
    // The check after a download stays with that song.
    BOOL downloaded = _downloadedSong && [song isEqualToString:_downloadedSong];
    BOOL loved = _lovedSong && [song isEqualToString:_lovedSong];
    // Beside the title: spoti.pw's + (Add to Playlist, the default), Download or Love.
    NSInteger choice = FZRButtonChoice(FZRKeyPlayerButton, FZRKeyPlayerDownload);
    NSString *symbol = choice == 1 ? (downloaded ? @"checkmark.circle.fill" : @"arrow.down.circle")
                     : choice == 2 ? (loved ? @"heart.fill" : @"heart") : @"plus.circle";
    [_download setSymbol:symbol];
    _download.accessibilityLabel = choice == 1 ? @"Download" : choice == 2 ? @"Love" : @"Add to Playlist";
    _download.glyph.tintColor = (choice == 1 && downloaded) || (choice == 2 && loved) ? FZRAccent() : FZRPrimary();
    if (![song isEqualToString:_coverSong] || !_cover.image) {
        // The song's own cover first, by its cover ID: NaviMus's copy on the phone, else the server's. Now Playing's
        // picture can still be the last song's for a moment after a skip, and taken then it stayed for the whole song
        // (the user, build 101: COCOON's cover over a lyfëstyle song). It is only used for a song with no cover ID.
        NSDictionary *current = FZRNaviMusQueue()[@"current"];
        id coverID = [current isKindOfClass:NSDictionary.class] && [current[@"id"] isEqual:song] ? current[@"coverArt"] : nil;
        if (![coverID isKindOfClass:NSString.class] || ![coverID length]) coverID = nil;
        UIImage *image = coverID ? FZRNaviMusCachedCover(coverID) : FZNowPlayingArtwork(CGSizeMake(600, 600));
        if (!image && coverID && ![song isEqualToString:_serverCoverSong]) {
            _serverCoverSong = song;
            NSURL *url = FZServerCoverURL(coverID, 900);
            __weak typeof(self) weakPlayer = self;
            if (url) FZServerImage(url, ^(UIImage *cover) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    typeof(self) player = weakPlayer;
                    if (!player || ![song isEqualToString:FZNowPlayingSongID()]) return;
                    // No server (offline): Now Playing's picture, by now the song's own.
                    [player showCover:cover ?: FZNowPlayingArtwork(CGSizeMake(600, 600)) forSong:song];
                });
            });
        }
        if (image) [self showCover:image forSong:song];
        [self updateArtwork];
        if (_lyricsOpen && ![_lyrics showSong:FZNowPlayingSongID()]) {
            NSString *next = FZNowPlayingSongID();
            __weak typeof(self) weakSelf = self;
            FZRFetchLyrics(next, FZNowPlayingInfo(), ^(FZSyncedLyrics *lyrics) {
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf || ![next isEqualToString:FZNowPlayingSongID()]) return;
                if (!lyrics || ![strongSelf->_lyrics showSong:next]) [strongSelf setLyricsOpen:NO];
            });
        }
    }

    BOOL playing = FZNowPlayingIsPlaying();
    if (!playing && _alone) [self setAlone:NO animated:YES];
    if (playing && _lyricsOpen && !_alone && !_rest) [self restartRest];
    [_play setSymbol:playing ? @"pause.fill" : @"play.fill"];
    _play.accessibilityLabel = playing ? @"Pause" : @"Play";
    _shuffle.glyph.tintColor = _shuffleOn ? FZRAccent() : FZRPrimary();
    _shuffleDot.hidden = !_shuffleOn || _shuffle.hidden;

    // Right of next: the sleep timer (chroma.pw's) or repeat.
    BOOL repeatSlot = FZInt(FZRKeyPlayerRightSlot, 0) == 1;
    [_slot removeTarget:self action:NULL forControlEvents:UIControlEventTouchUpInside];
    if (repeatSlot) {
        [_slot setSymbol:_repeatMode == 2 ? @"repeat.1" : @"repeat"];
        _slot.glyph.tintColor = _repeatMode ? FZRAccent() : FZRPrimary();
        _slot.accessibilityLabel = @"Repeat";
        _slot.menu = nil;
        [_slot addTarget:self action:@selector(cycleRepeat) forControlEvents:UIControlEventTouchUpInside];
        _slot.hidden = !FZEnabled(FZRKeyPlayerRepeat);
    } else {
        _slot.glyph.image = sleepTimerGlyph();   // spoti.pw's stopwatch, drawn as it is
        _slot.glyph.tintColor = sSleepTimer ? FZRAccent() : FZRPrimary();
        _slot.accessibilityLabel = @"Sleep timer";
        _slot.menu = sleepMenu();
        _slot.hidden = !FZEnabled(FZRKeyPlayerSleep);
    }
    _lyricsButton.glyph.tintColor = _lyricsOpen ? FZRAccent() : FZRPrimary();
    _queue.glyph.tintColor = _queueOpen ? FZRAccent() : FZRPrimary();
    [_lyricsButton setSymbol:_lyricsOpen ? @"quote.bubble.fill" : @"quote.bubble"];
    _route.tintColor = externalRoute() ? FZRAccent() : FZRPrimary();
    _route.activeTintColor = FZRAccent();
    _more.menu = [self moreMenu];
    _close.circled = YES;   // spoti.pw's ⌄ always sits in its circle (bar backs follow "Circle behind back")
    _more.circled = FZEnabled(FZRKeyCircleMore);

    _download.hidden = NO;
    _shuffle.hidden = !FZEnabled(FZRKeyPlayerShuffle);
    _shuffleDot.hidden = _shuffleDot.hidden || _shuffle.hidden;
    _route.hidden = !FZEnabled(FZRKeyPlayerAirPlay);
    _lyricsButton.hidden = !FZEnabled(FZRKeyPlayerLyrics);
    _queue.hidden = !FZEnabled(FZRKeyPlayerQueue);
    _more.hidden = !FZEnabled(FZRKeyPlayerMore);
    _elapsed.hidden = _remaining.hidden = !FZEnabled(FZRKeyPlayerTimes);
    [self updateSkipButtons];
    [self tick];
    [self.view setNeedsLayout];
    [self showPaused:!playing animated:self.view.window != nil];
}

- (BOOL)songIsExplicit:(NSString *)songID {
    if (!songID.length) return NO;
    NSNumber *known = FZRExplicitKnown(songID);
    if (known) return known.boolValue;
    static NSMutableSet<NSString *> *asked;
    if (!asked) asked = [NSMutableSet set];
    if ([asked containsObject:songID]) return NO;
    [asked addObject:songID];
    NSDictionary *info = FZNowPlayingInfo();
    BOOL playing = [songID isEqualToString:FZNowPlayingSongID()];
    NSString *title = playing ? string(info[MPMediaItemPropertyTitle]) : string(_pending[@"title"]);
    NSString *artist = playing ? string(info[MPMediaItemPropertyArtist]) : string(_pending[@"artist"]);
    __weak typeof(self) weakSelf = self;
    void (^decide)(NSString *, NSString *, NSString *) = ^(NSString *serverStatus, NSString *t, NSString *a) {
        FZRExplicitForSong(songID, t ?: title, a ?: artist, serverStatus, ^(BOOL explicit) {
            typeof(self) strongSelf = weakSelf;
            if (explicit && strongSelf && ([songID isEqualToString:FZNowPlayingSongID()] || [songID isEqualToString:string(strongSelf->_pending[@"id"])])) [strongSelf refresh];
        });
    };
    // The server's own answer first (NaviMus's Now Playing doesn't carry it), else the public catalogues.
    if (!FZServerReady()) { decide(nil, nil, nil); return NO; }
    FZServerGet(@"getSong", @{@"id": songID}, ^(NSDictionary *response, NSError *error) {
        NSDictionary *song = [response[@"song"] isKindOfClass:NSDictionary.class] ? response[@"song"] : nil;
        decide(string(song[@"explicitStatus"]), string(song[@"title"]), string(song[@"artist"]));
    });
    return NO;
}

// Both skips always work, as in NaviMus's own player: next on the last song goes on to the first of what was started
// (NaviMus wraps), previous on the first song starts it again. Greying them by position (build 76) was wrong too often
// (both grey after a relaunch or from Search) and blocked what NaviMus itself allows.
- (void)updateSkipButtons {
    _previous.enabled = YES;
    _next.enabled = YES;
    // Faded while the lyrics are on their own: refresh must not bring them back.
    _previous.alpha = _alone ? 0 : 1;
    _next.alpha = _alone ? 0 : 1;
}

- (void)tick {
    NSTimeInterval duration = FZNowPlayingDuration(), elapsed = FZNowPlayingElapsed();
    if (!_scrubber.scrubbing) {
        _scrubber.value = duration > 0 ? elapsed / duration : 0;
        _elapsed.text = timeText(elapsed);
        _remaining.text = [@"-" stringByAppendingString:timeText(MAX(0, duration - elapsed))];
    }
    if (_lyricsOpen) {
        // Skipping fast left the lines of a song already gone (the user, build 104): whatever the lines show must be
        // the playing song's. Another song's are cleared at once and the right ones shown when they come.
        NSString *now = FZNowPlayingSongID();
        if (now.length && ![now isEqualToString:_lyrics.shownSong]) {
            if (![_lyrics showSong:now]) {
                __weak typeof(self) weakSelf = self;
                FZRFetchLyrics(now, FZNowPlayingInfo(), ^(FZSyncedLyrics *lyrics) {
                    typeof(self) strongSelf = weakSelf;
                    if (!strongSelf || ![now isEqualToString:FZNowPlayingSongID()]) return;
                    if (lyrics) [strongSelf->_lyrics showSong:now];
                });
            }
        }
        [_lyrics follow:elapsed];
    }
}

- (void)showPaused:(BOOL)paused animated:(BOOL)animated {
    CGFloat scale = paused && FZEnabled(FZRKeyPlayerShrink) && !_lyricsOpen && !_queueOpen ? (FZRReduceMotion() ? kPausedScaleReduced : kPausedScale) : 1;
    if (CGAffineTransformEqualToTransform(_plate.transform, CGAffineTransformMakeScale(scale, scale))) return;
    void (^change)(void) = ^{ self->_plate.transform = CGAffineTransformMakeScale(scale, scale); };
    if (animated) FZRAnimate(FZRMotionLayout, change, nil); else change();
}

#pragma mark layout

static void centre(UIView *view, CGFloat x, CGFloat y, CGFloat side) {
    // By bounds and centre, so a view drawn larger (AirPlay) keeps its place.
    view.bounds = CGRectMake(0, 0, side, side);
    view.center = CGPointMake(round(x), round(y));
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat width = b.size.width, side = kSide + MAX(safe.left, safe.right), inner = width - 2 * side;

    // Header: centred 71 pt down on an iPhone with a 47 pt top inset.
    CGFloat headerMid = safe.top + kHeaderTop + kCircle / 2 + 2;
    centre(_close, 16 + safe.left + kCircle / 2, headerMid, kCircle);
    centre(_more, width - 16 - safe.right - kCircle / 2, headerMid, kCircle);
    CGFloat contextX = CGRectGetMaxX(_close.frame) + 8;
    CGFloat nameH = ceil(_contextName.font.lineHeight);
    _contextName.frame = CGRectMake(contextX, round(headerMid - nameH / 2), CGRectGetMinX(_more.frame) - 8 - contextX, nameH);

    // From the bottom up: footer, controls, times and scrubber, title, then the cover in what's left.
    CGFloat footerMid = b.size.height - MAX(safe.bottom, kFooterMinBottom) - kCircle / 2;
    BOOL footer = !_route.hidden || !_lyricsButton.hidden || !_queue.hidden;
    centre(_lyricsButton, width * 0.2, footerMid, kCircle);
    centre(_route, width * 0.5, footerMid, kCircle);
    centre(_queue, width * 0.8, footerMid, kCircle);

    CGFloat controlsMid = footer ? footerMid - kControlsAboveFooter : footerMid;
    CGFloat mid = width / 2;
    centre(_play, mid, controlsMid, 72);
    centre(_previous, mid - kSkipOffset, controlsMid, 60);
    centre(_next, mid + kSkipOffset, controlsMid, 60);
    centre(_shuffle, side + 12, controlsMid, kCircle);
    centre(_slot, width - side - 12, controlsMid, kCircle);
    _shuffleDot.frame = CGRectMake(round(_shuffle.center.x - 2), round(controlsMid + 16), 4, 4);

    CGFloat timesMid = controlsMid - kTimesAboveControls;
    CGFloat timesH = ceil(_elapsed.font.lineHeight);
    _elapsed.frame = CGRectMake(side, round(timesMid - timesH / 2), inner / 2, timesH);
    _remaining.frame = CGRectMake(side + inner / 2, round(timesMid - timesH / 2), inner / 2, timesH);
    CGFloat scrubMid = timesMid - 15;
    _scrubber.frame = CGRectMake(side, round(scrubMid - 14), inner, 28);

    CGFloat titleH = ceil(_title.font.lineHeight), artistH = ceil(_artist.font.lineHeight);
    CGFloat artistY = round(scrubMid - 26 - artistH);
    CGFloat titleY = artistY - titleH;
    CGFloat textW = inner - (_download.hidden ? 0 : kCircle + 8);
    _title.frame = CGRectMake(side, titleY, textW, titleH);
    CGFloat badge = _explicitBadge.hidden ? 0 : 16;
    _explicitBadge.frame = CGRectMake(side, round(artistY + (artistH - badge) / 2), badge, badge);
    CGFloat artistX = side + (badge ? badge + 8 : 0);
    _artist.frame = CGRectMake(artistX, artistY, textW - (artistX - side), artistH);
    centre(_download, width - side - kCircle / 2 + 6, titleY + (titleH + artistH) / 2, kCircle);

    // The cover: the full width between the margins with its top 84 pt under the header's centre, smaller only if
    // the title would meet it.
    CGFloat top = headerMid + kCoverBelowHeader, bottom = titleY - 24;
    CGFloat coverSide = MAX(0, MIN(inner, bottom - top));
    CGRect cover = CGRectMake(round((width - coverSide) / 2), top, coverSide, coverSide);
    CGRect content = CGRectMake(side, headerMid + kCircle / 2 + 12, inner, bottom - (headerMid + kCircle / 2 + 12));
    if (_lyricsOpen || _queueOpen) {
        // Lyrics or the queue (taurus PlayerLyrics.x: a 72 pt thumbnail 8 pt under the band's top, the title 16 pt
        // beside it, 12 pt clear of the trailing controls, the lines 20 pt under the row and 8 pt above the bar).
        CGRect thumb = CGRectMake(side, headerMid + kCircle / 2 + 8, kThumbSide, kThumbSide);
        cover = thumb;
        CGFloat textX = CGRectGetMaxX(thumb) + kThumbGap;
        CGFloat trailing = _download.hidden ? 0 : kCircle + kTitleGap;
        CGFloat rowTextW = width - side - trailing - textX;
        CGFloat rowY = round(CGRectGetMidY(thumb) - (titleH + artistH) / 2);
        _title.frame = CGRectMake(textX, rowY, rowTextW, titleH);
        _explicitBadge.frame = CGRectMake(textX, round(rowY + titleH + (artistH - badge) / 2), badge, badge);
        CGFloat rowArtistX = textX + (badge ? badge + 8 : 0);
        _artist.frame = CGRectMake(rowArtistX, rowY + titleH, rowTextW - (rowArtistX - textX), artistH);
        centre(_download, width - side - kCircle / 2 + 6, CGRectGetMidY(thumb), kCircle);
        CGFloat contentTop = CGRectGetMaxY(thumb) + kLyricsTop;
        content = CGRectMake(side, contentTop, inner, CGRectGetMinY(_scrubber.frame) - kLyricsBottom - contentTop);
        // On their own, the lines grow down over the faded controls to the bottom of the safe area.
        if (_alone && _lyricsOpen) content.size.height = b.size.height - MAX(safe.bottom, kFooterMinBottom) - kLyricsBottom - contentTop;
    }
    CGAffineTransform transform = _plate.transform;
    _plate.transform = CGAffineTransformIdentity;
    _plate.frame = cover;
    _plate.transform = transform;
    _cover.frame = _plate.bounds;
    _animated.frame = _plate.bounds;
    _animatedScrim.layer.sublayers.firstObject.frame = _animatedScrim.bounds;
    CGSize viewSize = self.view.bounds.size;
    if (viewSize.width > 0 && viewSize.height > 0) {
        CGRect plate = _plate.frame;
        _visualizer.coverRect = CGRectMake(plate.origin.x / viewSize.width, plate.origin.y / viewSize.height,
                                           plate.size.width / viewSize.width, plate.size.height / viewSize.height);
    }
    CGFloat radius = (_lyricsOpen || _queueOpen) ? FZRRadiusThumb : FZRRadiusArtwork;
    _cover.layer.cornerRadius = radius;
    _animated.layer.cornerRadius = radius;
    _plate.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_plate.bounds cornerRadius:radius].CGPath;
    _lyrics.frame = content;
    _queueList.frame = content;
}

#pragma mark actions

- (void)closePlayer { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)playPause {
    FZRPlayPauseFeedback();
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL done = FZRemoteSend(center.togglePlayPauseCommand) || FZRemoteSend(FZNowPlayingIsPlaying() ? center.pauseCommand : center.playCommand);
    if (!done) FZLogError("player: NaviMus has no play/pause handler");
}

- (void)next {
    FZRPlayFeedback(FZRFeedbackSkip);
    NSDictionary *queue = _repeatMode == 2 ? nil : FZRNaviMusQueue();
    NSDictionary *coming = firstIn(queue, @[@"next", @"context", @"autoplay"]);
    if (!FZRemoteSend(MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand)) { FZLogError("player: no next-track handler"); return; }
    [self expectSong:coming];
}

// NaviMus's own previous-track handler, as the lock screen's button: back a song in the first 3 s, else the start.
- (void)previous {
    FZRPlayFeedback(FZRFeedbackSkip);
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    NSDictionary *queue = FZNowPlayingElapsed() < 3 && _repeatMode != 2 ? FZRNaviMusQueue() : nil;
    NSArray *history = [queue[@"history"] isKindOfClass:NSArray.class] ? queue[@"history"] : nil;
    NSDictionary *coming = FZRNaviMusQueuePosition() > 0 && [history.lastObject isKindOfClass:NSDictionary.class] ? history.lastObject : nil;
    if (!FZRemoteSend(center.previousTrackCommand)) { FZLogError("player: no previous-track handler"); return; }
    [self expectSong:coming];
}

- (void)toggleShuffle {
    FZRPlayFeedback(FZRFeedbackToggle);
    BOOL on = !_shuffleOn;
    BOOL ok = FZRemoteSendWithOptions(MPRemoteCommandCenter.sharedCommandCenter.changeShuffleModeCommand,
                                      @{@"kMRMediaRemoteOptionShuffleMode": on ? @3 : @1});
    FZLog("player: shuffle %@ → %d", on ? @"on" : @"off", ok);
    if (ok) _shuffleOn = on;
    [self refresh];
}

- (void)cycleRepeat {
    FZRPlayFeedback(FZRFeedbackToggle);
    NSInteger mode = (_repeatMode + 1) % 3;
    // MediaRemote's repeat modes: 1 off, 2 one, 3 all.
    NSNumber *option = mode == 0 ? @1 : mode == 2 ? @2 : @3;
    BOOL ok = FZRemoteSendWithOptions(MPRemoteCommandCenter.sharedCommandCenter.changeRepeatModeCommand,
                                      @{@"kMRMediaRemoteOptionRepeatMode": option});
    FZLog("player: repeat %ld → %d", (long)mode, ok);
    if (ok) _repeatMode = mode;
    [self refresh];
}

- (void)seekTo:(NSTimeInterval)seconds {
    BOOL ok = FZRemoteSeek(seconds);
    if (!ok) FZLogError("player: NaviMus has no change-position handler");
}

- (void)scrubbing {
    NSTimeInterval duration = FZNowPlayingDuration();
    _elapsed.text = timeText(_scrubber.value * duration);
    _remaining.text = [@"-" stringByAppendingString:timeText(MAX(0, duration - _scrubber.value * duration))];
}

- (void)scrubbed {
    NSTimeInterval duration = FZNowPlayingDuration();
    if (duration > 0) [self seekTo:_scrubber.value * duration];
}

// Cover, lyrics or queue: the cover moves into the thumbnail and back on the layout spring, the title with it, and
// the lines or the list come up from just under full size (taurus PlayerLyrics.x: in 0.30 s after 0.12 s, out 0.16 s).
- (void)setLyricsOpen:(BOOL)lyrics queueOpen:(BOOL)queue {
    FZSnappyBurst();
    if (!lyrics || queue) [self setAlone:NO animated:YES];
    BOOL wasCompact = _lyricsOpen || _queueOpen;
    _lyricsOpen = lyrics;
    _queueOpen = queue;
    BOOL compact = lyrics || queue;
    if (queue) [_queueList reload];
    UIFont *titleFont = FZRFont(compact ? UIFontTextStyleTitle3 : UIFontTextStyleTitle1, UIFontWeightBold, UIContentSizeCategoryExtraExtraLarge);
    if (compact != wasCompact) {
        [UIView transitionWithView:_title duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ self->_title.font = titleFont; } completion:nil];
    }
    [self showPaused:NO animated:YES];
    [self updateLyricsShader];
    [self applyBackdropLayout];
    FZRAnimateLayout(self.view, ^{ [self.view setNeedsLayout]; }, nil);
    for (UIView *panel in @[_lyrics, _queueList]) {
        BOOL shown = (panel == _lyrics && lyrics) || (panel == _queueList && queue);
        if (shown) {
            panel.hidden = NO;
            panel.transform = CGAffineTransformMakeScale(0.96, 0.96);
            [UIView animateWithDuration:0.3 delay:0.12 options:UIViewAnimationOptionCurveEaseInOut animations:^{
                panel.alpha = 1;
                panel.transform = CGAffineTransformIdentity;
            } completion:nil];
        } else if (!panel.hidden) {
            [UIView animateWithDuration:0.16 animations:^{ panel.alpha = 0; } completion:^(BOOL finished) {
                if (panel.alpha < 0.01) panel.hidden = YES;
            }];
        }
    }
    [self refresh];
    [self restartRest];
}

- (void)setLyricsOpen:(BOOL)open { [self setLyricsOpen:open queueOpen:NO]; }

#pragma mark the lines on their own

// taurus 2's Redesigned/Player/PlayerLyrics.x (GPL-3.0): after kRest without a touch while the song plays, the controls
// under the lines fade and the lines grow down into their room, the way the Music app leaves its lyrics alone. The
// cover thumbnail and the title row stay. A tap brings the controls back (and doesn't seek); a pause brings them back and
// keeps them; VoiceOver, a sheet over the player and the app in the background keep them up.
static const NSTimeInterval kRest = 4;

- (NSArray<UIView *> *)restingControls {
    return @[_scrubber, _elapsed, _remaining, _shuffle, _shuffleDot, _previous, _play, _next, _slot, _lyricsButton, _route, _queue];
}

- (BOOL)mayCount {
    return FZEnabled(FZRKeyLyricsAlone) && _lyricsOpen && !_queueOpen && !_alone && !_touching && FZNowPlayingIsPlaying()
        && self.view.window && !self.presentedViewController && !UIAccessibilityIsVoiceOverRunning()
        && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

- (void)restartRest {
    [_rest invalidate];
    _rest = nil;
    if (![self mayCount]) return;
    __weak typeof(self) weakSelf = self;
    _rest = [NSTimer scheduledTimerWithTimeInterval:kRest repeats:NO block:^(NSTimer *timer) {
        typeof(self) s = weakSelf;
        if (!s) return;
        s->_rest = nil;
        if ([s mayCount]) [s setAlone:YES animated:YES];
        else if (!s->_alone) [s restartRest];
    }];
}

- (void)woke {
    [self setAlone:NO animated:YES];
    [self restartRest];
}

- (void)setAlone:(BOOL)alone animated:(BOOL)animated {
    if (alone == _alone || (alone && !_lyricsOpen)) return;
    _alone = alone;
    _wake.enabled = alone;
    if (alone) {
        _lyrics.seekOff = YES;
    } else {
        // A turn of the run loop later: the tap that brought the controls back must not also seek.
        dispatch_async(dispatch_get_main_queue(), ^{ if (!self->_alone) self->_lyrics.seekOff = NO; });
    }
    NSArray<UIView *> *controls = [self restingControls];
    void (^fade)(void) = ^{ for (UIView *v in controls) v.alpha = alone ? 0 : 1; };
    if (animated) {
        FZRAnimateLayout(self.view, ^{ [self.view setNeedsLayout]; [self.view layoutIfNeeded]; }, nil);
        // Going, the controls take their time; coming back at a touch, they answer at once.
        [UIView animateWithDuration:alone ? 0.6 : 0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:fade completion:nil];
    } else {
        fade();
        [self.view setNeedsLayout];
    }
    FZLog("player: the lines %@", alone ? @"on their own" : @"with the controls");
}

- (void)thumbTapped {
    if (_lyricsOpen || _queueOpen) [self setLyricsOpen:NO queueOpen:NO];
}

- (void)queueChanged {
    [self updateSkipButtons];
    if (_queueOpen) [_queueList reload]; else [FZRQueueView prefetch];
}

- (void)toggleLyrics {
    FZRPlayFeedback(FZRFeedbackToggle);
    if (_lyricsOpen) { [self setLyricsOpen:NO]; return; }
    NSString *song = FZNowPlayingSongID();
    if ([_lyrics showSong:song]) {
        [self setLyricsOpen:YES];
        [_lyrics follow:FZNowPlayingElapsed()];
        return;
    }
    // Not saved by NaviMus: asked from the server, then LRCLIB (FZRLyricsFetch); usually already fetched when the
    // song started.
    _lyricsButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    FZRFetchLyrics(song, FZNowPlayingInfo(), ^(FZSyncedLyrics *lyrics) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_lyricsButton.enabled = YES;
        if (![song isEqualToString:FZNowPlayingSongID()]) return;
        if (lyrics && [strongSelf->_lyrics showSong:song]) {
            [strongSelf setLyricsOpen:YES];
            [strongSelf->_lyrics follow:FZNowPlayingElapsed()];
            return;
        }
        NSString *source = FZRLyricsSourceForSong(song);
        NSString *message = [source isEqualToString:FZRLyricsAutomatic]
            ? @"Neither NaviMus, your server nor the online sources have synced lyrics for this song."
            : @"The source chosen for this song has no synced lyrics for it. Choose another under ⋯ → Lyrics Source.";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"No synced lyrics" message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Import .lrc File" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [weakSelf importLRC]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    });
}

// taurus's Lyrics Source, per song and kept for good (FZRSetLyricsSourceForSong): the lyrics reload from it at once.
- (UIMenu *)lyricsSourceMenu {
    NSString *song = FZNowPlayingSongID();
    NSString *chosen = FZRLyricsSourceForSong(song), *chosenName = @"Automatic";
    NSMutableArray *items = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (NSArray<NSString *> *source in FZRLyricsSources()) {
        NSString *key = source[0];
        UIAction *action = [UIAction actionWithTitle:source[1] image:nil identifier:nil handler:^(UIAction *a) {
            if ([key isEqualToString:FZRLyricsImported]) { [weakSelf importLRC]; return; }
            [weakSelf chooseLyricsSource:key];
        }];
        if ([key isEqualToString:chosen]) { action.state = UIMenuElementStateOn; chosenName = source[1]; }
        if (!song.length) action.attributes = UIMenuElementAttributesDisabled;
        [items addObject:action];
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Lyrics Source" image:[UIImage systemImageNamed:@"text.quote"] identifier:nil options:0 children:items];
    menu.subtitle = chosenName;
    return menu;
}

- (void)chooseLyricsSource:(NSString *)key {
    NSString *song = FZNowPlayingSongID();
    if (!song.length) return;
    FZRSetLyricsSourceForSong(song, key);
    // Shown again from the new source (or its "no lyrics" answer).
    if (_lyricsOpen) [self setLyricsOpen:NO];
    [self toggleLyrics];
}

- (void)importLRC {
    UTType *lrc = [UTType typeWithFilenameExtension:@"lrc"] ?: UTTypePlainText;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[lrc, UTTypePlainText] asCopy:YES];
    picker.delegate = (id<UIDocumentPickerDelegate>)self;
    _importingFor = FZNowPlayingSongID();
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *song = _importingFor;
    NSString *text = urls.firstObject ? [NSString stringWithContentsOfURL:urls.firstObject encoding:NSUTF8StringEncoding error:nil] : nil;
    if (!text) text = urls.firstObject ? [NSString stringWithContentsOfURL:urls.firstObject usedEncoding:NULL error:nil] : nil;
    if (!song.length || !text || !FZRImportLRC(song, text)) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't import the lyrics"
            message:@"The file has no timed lines ([mm:ss.xx] text)." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    if ([song isEqualToString:FZNowPlayingSongID()]) {
        if (_lyricsOpen) [self setLyricsOpen:NO];
        [self toggleLyrics];
    }
}

#pragma mark artwork, visualizer, lyrics shaders

- (FZRArtworkMode)artworkMode { return (FZRArtworkMode)FZInt(kArtworkKey, FZRArtworkAuto); }

// The cover, an animated cover in its place when the album has one (Animated, Auto), or the visualizer.
- (void)updateArtwork {
    if (!self.isViewLoaded) return;
    FZRArtworkMode mode = [self artworkMode];
    BOOL visualizer = mode == FZRArtworkVisualizer && _visualizer.available;
    _visualizer.style = (FZRVisualizerStyle)FZInt(FZRKeyVisualizerStyle, FZRVisualizerShuffle);
    if (visualizer == _visualizer.hidden) {
        _visualizer.alpha = visualizer ? 0 : 1;
        _visualizer.hidden = NO;
        [UIView animateWithDuration:0.35 animations:^{ self->_visualizer.alpha = visualizer ? 1 : 0; }
                         completion:^(BOOL done) { if (!visualizer) self->_visualizer.hidden = YES; [self applyBackdropLayout]; }];
    }
    [self applyBackdropLayout];
    if (visualizer || mode == FZRArtworkCover || !FZRAnimatedCoversConfigured()) {
        _animatedAlbum = nil;
        [_animated stop];
        [self showAnimatedFile:nil];
        return;
    }
    NSDictionary *info = FZNowPlayingInfo();
    NSString *album = string(info[MPMediaItemPropertyAlbumTitle]);
    NSString *artist = string(info[MPMediaItemPropertyAlbumArtist]) ?: string(info[MPMediaItemPropertyArtist]);
    NSString *key = [NSString stringWithFormat:@"%@|%@", artist ?: @"", album ?: @""];
    if ([key isEqualToString:_animatedAlbum]) return;
    _animatedAlbum = key;
    if (!album.length) { [self showAnimatedFile:nil]; return; }
    __weak typeof(self) weakSelf = self;
    FZRAnimatedCoverFor(artist, album, ^(NSURL *file) {
        typeof(self) player = weakSelf;
        if (!player || ![key isEqualToString:player->_animatedAlbum]) return;
        [player showAnimatedFile:file];
    });
}

// Full screen (the default): the video behind the whole player and the still cover's window gone while the cover
// shows; the lyrics and queue keep the thumbnail. In the window: the video in place of the still cover.
- (void)showAnimatedFile:(NSURL *)file {
    NSString *album = string(FZNowPlayingInfo()[MPMediaItemPropertyAlbumTitle]);
    FZRAnimatedCoverMode albumMode = FZRAnimatedCoverModeFor(album);
    BOOL fullWanted = albumMode == FZRAnimatedCoverFull || (albumMode != FZRAnimatedCoverWindow && FZEnabled(FZRKeyAnimatedFullScreen));
    BOOL full = file && fullWanted;
    if (file && !full) [_animated playFile:file]; else [_animated stop];
    if (full) [_animatedBackdrop playFile:file]; else [_animatedBackdrop stop];
    _backdropShowing = full;
    [self applyBackdropLayout];
}

- (void)applyBackdropLayout {
    BOOL compact = _lyricsOpen || _queueOpen;
    BOOL visualizer = !_visualizer.hidden && [self artworkMode] == FZRArtworkVisualizer;
    CGFloat scrim = _backdropShowing || visualizer ? 1 : 0, plate = _backdropShowing && !compact ? 0 : 1;
    [UIView animateWithDuration:0.35 animations:^{
        self->_animatedScrim.alpha = scrim;
        self->_plate.alpha = plate;
    }];
}

- (void)setAnimatedFullScreen:(BOOL)on {
    FZSetEnabled(FZRKeyAnimatedFullScreen, on);
    _animatedAlbum = nil;
    [self updateArtwork];
}

- (void)animatedCoversChanged {
    _animatedAlbum = nil;
    [self updateArtwork];
}

- (void)setArtworkMode:(FZRArtworkMode)mode {
    FZSetInt(kArtworkKey, mode);
    _animatedAlbum = nil;
    [self updateArtwork];
}

- (void)setVisualizerStyle:(FZRVisualizerStyle)style {
    FZSetInt(FZRKeyVisualizerStyle, style);
    FZSetInt(kArtworkKey, FZRArtworkVisualizer);
    [self updateArtwork];
}

- (void)updateLyricsShader {
    NSInteger background = FZRLyricsStyle.current.background;
    if (background >= 0) _lyricsShader.style = (FZRVisualizerStyle)background;
    BOOL show = _lyricsOpen && background >= 0 && _lyricsShader.available;
    if (show == !_lyricsShader.hidden && (show ? _lyricsShader.alpha > 0.5 : YES)) return;
    if (show) { _lyricsShader.hidden = NO; [self.view insertSubview:_lyricsShader aboveSubview:_animatedScrim]; }
    [UIView animateWithDuration:0.4 animations:^{ self->_lyricsShader.alpha = show ? 1 : 0; }
                     completion:^(BOOL done) { if (!show && !self->_lyricsOpen) self->_lyricsShader.hidden = YES; }];
}

// What's behind the player, from its ⋯ too (the user, build 104), as in Frozio's settings.
- (UIMenu *)backgroundMenu {
    __weak typeof(self) weakSelf = self;
    NSArray *names = @[@"Fluid", @"Blurred Cover", @"Colours", @"Cover"];
    NSArray *symbols = @[@"drop", @"aqi.medium", @"paintpalette", @"photo"];
    NSInteger now = FZInt(FZRKeyPlayerBackground, 0);
    NSMutableArray *items = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        UIAction *action = [UIAction actionWithTitle:names[i] image:[UIImage systemImageNamed:symbols[i]] identifier:nil handler:^(UIAction *a) {
            [[FZSettings defaults] setInteger:i forKey:FZRKeyPlayerBackground];
            [weakSelf applyBackground];
        }];
        if (i == now) action.state = UIMenuElementStateOn;
        [items addObject:action];
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Background" image:[UIImage systemImageNamed:@"square.3.layers.3d"] identifier:nil options:0 children:items];
    menu.subtitle = now >= 0 && now < (NSInteger)names.count ? names[(NSUInteger)now] : nil;
    return menu;
}

- (UIMenu *)artworkMenu {
    __weak typeof(self) weakSelf = self;
    FZRArtworkMode mode = [self artworkMode];
    NSArray *names = @[@"Cover Art", @"Animated", @"Visualizer", @"Auto"];
    NSArray *symbols = @[@"photo", @"livephoto", @"waveform", @"wand.and.stars"];
    NSMutableArray *items = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UIAction *action = [UIAction actionWithTitle:names[i] image:[UIImage systemImageNamed:symbols[i]] identifier:nil
                                             handler:^(UIAction *a) { [weakSelf setArtworkMode:(FZRArtworkMode)i]; }];
        if (i == mode) action.state = UIMenuElementStateOn;
        if (i == FZRArtworkAnimated || i == FZRArtworkAuto) {
            action.subtitle = FZRAnimatedCoversConfigured() ? (i == FZRArtworkAuto ? @"Animated when the album has one" : @"From your covers folder")
                                                            : @"Set a covers folder in Frozio settings";
        }
        [items addObject:action];
    }
    // This album's own choice, kept for good: full screen, in the cover's window or its still cover; and which video.
    NSString *album = string(FZNowPlayingInfo()[MPMediaItemPropertyAlbumTitle]);
    if (album.length && FZRAnimatedCoversConfigured()) {
        FZRAnimatedCoverMode albumMode = FZRAnimatedCoverModeFor(album);
        BOOL globalFull = FZEnabled(FZRKeyAnimatedFullScreen);
        NSArray *titles = @[globalFull ? @"Full screen (default)" : @"In the cover window (default)", @"Full screen", @"In the cover window", @"Still cover"];
        NSArray *symbols = @[@"circle.dashed", @"arrow.up.left.and.arrow.down.right", @"square", @"photo"];
        NSMutableArray *albumItems = [NSMutableArray array];
        for (NSInteger i = 0; i < 4; i++) {
            UIAction *choice = [UIAction actionWithTitle:titles[i] image:[UIImage systemImageNamed:symbols[i]] identifier:nil handler:^(UIAction *a) {
                FZRSetAnimatedCoverMode(album, (FZRAnimatedCoverMode)i);
            }];
            if (i == albumMode) choice.state = UIMenuElementStateOn;
            [albumItems addObject:choice];
        }
        NSString *chosen = FZRAnimatedCoverChosenFile(album);
        UIAction *pick = [UIAction actionWithTitle:@"Choose the video…" image:[UIImage systemImageNamed:@"film.stack"] identifier:nil
                                           handler:^(UIAction *a) { [weakSelf chooseAnimatedCover]; }];
        pick.subtitle = chosen ?: @"Matched automatically";
        [albumItems addObject:pick];
        if (chosen) {
            [albumItems addObject:[UIAction actionWithTitle:@"Match automatically again" image:[UIImage systemImageNamed:@"wand.and.stars"] identifier:nil
                                                    handler:^(UIAction *a) { FZRSetAnimatedCoverChosenFile(album, nil); }]];
        }
        UIMenu *albumMenu = [UIMenu menuWithTitle:@"This album" image:[UIImage systemImageNamed:@"square.stack"] identifier:nil options:0 children:albumItems];
        albumMenu.subtitle = albumMode == FZRAnimatedCoverDefault || (NSUInteger)albumMode >= titles.count ? album : [NSString stringWithFormat:@"%@ · %@", titles[(NSUInteger)albumMode], album];
        [items addObject:[UIMenu menuWithTitle:@"Animated cover" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[albumMenu]]];
    }
    FZRVisualizerStyle style = (FZRVisualizerStyle)FZInt(FZRKeyVisualizerStyle, FZRVisualizerShuffle);
    NSArray<NSString *> *styleNames = FZRVisualizerStyleNames();
    NSMutableArray *styles = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)styleNames.count; i++) {
        UIAction *action = [UIAction actionWithTitle:styleNames[i] image:i == FZRVisualizerShuffle ? [UIImage systemImageNamed:@"shuffle"] : nil
                                          identifier:nil handler:^(UIAction *a) { [weakSelf setVisualizerStyle:(FZRVisualizerStyle)i]; }];
        if (mode == FZRArtworkVisualizer && i == style) action.state = UIMenuElementStateOn;
        [styles addObject:action];
    }
    // Shuffle Shaders first, as chroma.pw lists it.
    [styles insertObject:styles.lastObject atIndex:0];
    [styles removeLastObject];
    [items addObject:[UIMenu menuWithTitle:@"Visualizer" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:styles]];
    UIMenu *menu = [UIMenu menuWithTitle:@"Artwork" image:[UIImage systemImageNamed:@"dot.circle.viewfinder"] identifier:nil options:0 children:items];
    // Both read from settings (an import, an older build): never past the lists.
    if (mode == FZRArtworkVisualizer) menu.subtitle = (NSUInteger)style < styleNames.count ? styleNames[(NSUInteger)style] : nil;
    else menu.subtitle = (NSUInteger)mode < names.count ? names[(NSUInteger)mode] : nil;
    return menu;
}

- (UIMenu *)lyricsLookMenu {
    __weak typeof(self) weakSelf = self;
    FZRLyricsStyle *current = FZRLyricsStyle.current;
    NSMutableArray *items = [NSMutableArray array];
    for (FZRLyricsStyle *style in FZRLyricsStyle.all) {
        NSString *key = style.key;
        UIAction *action = [UIAction actionWithTitle:style.name image:nil identifier:nil handler:^(UIAction *a) { [weakSelf chooseLyricsStyle:key]; }];
        if (style == current) action.state = UIMenuElementStateOn;
        [items addObject:action];
    }
    // Word by word, and a line's translation and pronunciation where the source has them (taurus's lyrics' glass button).
    UIAction *(^toggle)(NSString *, NSString *, NSString *, BOOL) = ^UIAction *(NSString *title, NSString *symbol, NSString *key, BOOL on) {
        UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *a) {
            FZSetEnabled(key, !on);
            [weakSelf lyricsChoicesChanged];
        }];
        action.state = on ? UIMenuElementStateOn : UIMenuElementStateOff;
        return action;
    };
    NSMutableArray *choices = [NSMutableArray arrayWithObject:toggle(@"Word by Word", @"text.word.spacing", FZRKeyLyricsWords, FZEnabled(FZRKeyLyricsWords))];
    if (FZEnabled(FZRKeyLyricsWords)) [choices addObject:toggle(@"Simulate Word Timing", @"wand.and.stars", FZRKeyLyricsSimulate, FZHidden(FZRKeyLyricsSimulate))];
    [choices addObject:toggle(@"Pronunciation", @"character.phonetic", FZRKeyLyricsPronunciation, FZHidden(FZRKeyLyricsPronunciation))];
    [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:choices]];
    // The look: Retrine's presets, and the sliders' page.
    NSMutableArray *looks = [NSMutableArray array];
    NSArray<NSString *> *presets = FZRLyricsLookPresetNames();
    NSInteger presetNow = FZRLyricsLookPresetIndex(FZRLyricsLookNow());
    for (NSUInteger i = 0; i < presets.count; i++) {
        UIAction *preset = [UIAction actionWithTitle:presets[i] image:nil identifier:nil handler:^(UIAction *a) {
            FZRSetLyricsLook(FZRLyricsLookPreset(i));
            [weakSelf lyricsChoicesChanged];
        }];
        if ((NSInteger)i == presetNow) preset.state = UIMenuElementStateOn;
        [looks addObject:preset];
    }
    [looks addObject:[UIAction actionWithTitle:@"Adjust Look…" image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil
                                       handler:^(UIAction *a) { [weakSelf openLyricsPage:FZRLyricsLookPage()]; }]];
    UIMenu *look = [UIMenu menuWithTitle:@"Look" image:[UIImage systemImageNamed:@"textformat.size"] identifier:nil options:0 children:looks];
    look.subtitle = presetNow >= 0 && (NSUInteger)presetNow < presets.count ? presets[(NSUInteger)presetNow] : @"Your own";
    // Translation: on or off, the translator, the language, and the offline languages, as in Settings → Lyrics.
    BOOL translating = FZHidden(FZKeyLyricsGoogleTranslate);
    NSMutableArray *translate = [NSMutableArray array];
    UIAction *onOff = [UIAction actionWithTitle:@"Translate Lyrics" image:[UIImage systemImageNamed:@"translate"] identifier:nil handler:^(UIAction *a) {
        FZSetEnabled(FZKeyLyricsGoogleTranslate, !translating);
        if (!translating) FZSetEnabled(FZRKeyLyricsTranslation, YES);
        [weakSelf lyricsChoicesChanged];
    }];
    onOff.state = translating ? UIMenuElementStateOn : UIMenuElementStateOff;
    [translate addObject:onOff];
    if (translating || _lyrics.hasTranslation) [translate addObject:toggle(@"Show Translation", @"text.below.photo", FZRKeyLyricsTranslation, FZHidden(FZRKeyLyricsTranslation))];
    NSArray<NSString *> *translators = @[@"Google Translate", @"On this iPhone (offline)", @"Apple Translate"];
    NSMutableArray *which = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)translators.count; i++) {
        UIAction *pick = [UIAction actionWithTitle:translators[(NSUInteger)i] image:nil identifier:nil handler:^(UIAction *a) {
            [[FZSettings defaults] setInteger:i forKey:FZKeyLyricsTranslator];
            [weakSelf lyricsChoicesChanged];
        }];
        if (i == FZLyricsTranslatorChosen()) pick.state = UIMenuElementStateOn;
        if (i == FZTranslatorApple && !FZAppleTranslateAvailable()) { pick.attributes = UIMenuElementAttributesDisabled; pick.subtitle = @"Needs iOS 18 or later"; }
        if (i == FZTranslatorOffline && !FZOfflineTranslateAvailable()) { pick.attributes = UIMenuElementAttributesDisabled; pick.subtitle = @"Not in this build"; }
        [which addObject:pick];
    }
    UIMenu *translatorMenu = [UIMenu menuWithTitle:@"Translator" image:[UIImage systemImageNamed:@"character.bubble"] identifier:nil options:0 children:which];
    translatorMenu.subtitle = translators[(NSUInteger)FZLyricsTranslatorChosen()];
    [translate addObject:translatorMenu];
    NSString *into = [[FZSettings defaults] stringForKey:FZKeyLyricsTranslateInto] ?: @"";
    NSUInteger intoIndex = [FZLyricsTranslateTags() indexOfObject:into];
    UIAction *language = [UIAction actionWithTitle:@"Translate Into…" image:[UIImage systemImageNamed:@"globe"] identifier:nil
                                           handler:^(UIAction *a) { [weakSelf openLyricsPage:FZTranslateIntoPage()]; }];
    language.subtitle = FZLyricsTranslateNames()[intoIndex == NSNotFound ? 0 : intoIndex];
    [translate addObject:language];
    if (FZOfflineTranslateAvailable()) {
        [translate addObject:[UIAction actionWithTitle:@"Offline Languages…" image:[UIImage systemImageNamed:@"arrow.down.circle"] identifier:nil
                                               handler:^(UIAction *a) { [weakSelf openLyricsPage:FZOfflineLanguagesPage()]; }]];
    }
    UIMenu *translation = [UIMenu menuWithTitle:@"Translation" image:[UIImage systemImageNamed:@"translate"] identifier:nil options:0 children:translate];
    translation.subtitle = translating ? translators[(NSUInteger)FZLyricsTranslatorChosen()] : @"Off";
    [items addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[look, translation]]];
    UIMenu *menu = [UIMenu menuWithTitle:@"Lyrics" image:[UIImage systemImageNamed:@"quote.bubble"] identifier:nil options:0 children:items];
    menu.subtitle = current.name;
    return menu;
}

// One of the lyrics settings' pages over the player, closed with Done; the lyrics are built again after.
- (void)openLyricsPage:(UIViewController *)page {
    if (!page || self.presentedViewController) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    nav.modalInPresentation = YES;
    __weak typeof(self) weakSelf = self;
    __weak UINavigationController *weakNav = nav;
    page.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:@"Done" image:nil identifier:nil handler:^(UIAction *a) {
        [weakNav dismissViewControllerAnimated:YES completion:^{ [weakSelf lyricsChoicesChanged]; }];
    }]];
    page.navigationItem.rightBarButtonItem.style = UIBarButtonItemStyleDone;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)lyricsChoicesChanged {
    [_lyrics restyle];
    if (_lyricsOpen) [_lyrics follow:FZNowPlayingElapsed()];
    else [self toggleLyrics];
}

- (void)chooseLyricsStyle:(NSString *)key {
    [[FZSettings defaults] setObject:key forKey:FZRKeyLyricsStyle];
    [_lyrics restyle];
    if (_lyricsOpen) { [_lyrics follow:FZNowPlayingElapsed()]; [self updateLyricsShader]; }
    else [self toggleLyrics];
}

// Any video from the covers folder for this album, kept for good (when the automatic match picked the wrong one).
- (void)chooseAnimatedCover {
    NSString *album = string(FZNowPlayingInfo()[MPMediaItemPropertyAlbumTitle]);
    if (!album.length) return;
    __weak typeof(self) weakSelf = self;
    FZRAnimatedCoverFileNames(^(NSArray<NSString *> *names) {
        typeof(self) player = weakSelf;
        if (!player) return;
        FZRCoverPicker *picker = [[FZRCoverPicker alloc] initWithNames:names chosen:FZRAnimatedCoverChosenFile(album) album:album];
        picker.picked = ^(NSString *name) { FZRSetAnimatedCoverChosenFile(album, name); };
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
        nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        [player presentViewController:nav animated:YES completion:nil];
    });
}

// The playing song's ids from NaviMus's queue (its album and artist).
static NSDictionary *currentSong(void) {
    id song = FZRNaviMusQueue()[@"current"];
    return [song isKindOfClass:NSDictionary.class] ? song : nil;
}

// The artist's name opens their page, as in NaviMus's player.
- (void)openArtist {
    NSString *artistID = string(currentSong()[@"artistId"]);
    if (!artistID.length) { [self naviMusSongAction:@[@"Go to Artist"] what:@"Go to Artist" dismissFirst:YES]; return; }
    [self dismissViewControllerAnimated:YES completion:^{
        FZRNaviMusOpen(@"Artist", artistID, ^(BOOL ok, NSString *why) { FZLog("player: open artist → %d %@", ok, why ?: @""); });
    }];
}

- (void)openAlbum {
    NSString *albumID = string(currentSong()[@"albumId"]);
    if (!albumID.length) { [self naviMusSongAction:@[@"Go to Album"] what:@"Go to Album" dismissFirst:YES]; return; }
    [self dismissViewControllerAnimated:YES completion:^{
        FZRNaviMusOpen(@"Album", albumID, ^(BOOL ok, NSString *why) { FZLog("player: open album → %d %@", ok, why ?: @""); });
    }];
}

// NaviMus's own player menu, 1:1 (the user's screenshot): each item is NaviMus's, performed from its own menu.
- (UIMenu *)naviMusMoreMenu {
    __weak typeof(self) weakSelf = self;
    // title, symbol, presents something (Frozio's player steps aside first)
    NSArray<NSArray *> *items = @[
        @[@"Quick Settings", @"gearshape", @YES],
        @[@"Playback Speed", @"gauge.with.dots.needle.67percent", @YES],
        @[@"Sleep Timer", @"moon.zzz", @YES],
        @[@"Clear Play Queue", @"eraser.fill", @YES],
        @[@"Add to Playlist", @"music.note.list", @YES],
        @[@"Start Radio", @"dot.radiowaves.left.and.right", @NO],
        @[@"Rate", @"star.leadinghalf.filled", @YES],
        @[@"Go to Album", @"square.stack", @YES],
        @[@"Go to Artist", @"music.mic", @YES],
        @[@"Share", @"square.and.arrow.up", @YES],
        @[@"Song Info", @"info.circle.fill", @YES],
    ];
    NSMutableArray *actions = [NSMutableArray array];
    for (NSArray *item in items) {
        NSString *title = item[0];
        UIImage *image = FZRNaviMusMenuIcon(title) ?: [UIImage systemImageNamed:item[1]];
        BOOL presents = [item[2] boolValue];
        UIAction *action = [UIAction actionWithTitle:title image:image identifier:nil handler:^(UIAction *a) {
            typeof(self) player = weakSelf;
            if ([title isEqualToString:@"Go to Album"]) { [player openAlbum]; return; }
            if ([title isEqualToString:@"Go to Artist"]) { [player openArtist]; return; }
            [player naviMusSongAction:@[title] what:title dismissFirst:presents];
        }];
        [actions addObject:action];
    }
    // As NaviMus groups them: settings, playback, the song.
    UIMenu *first = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[actions[0]]];
    UIMenu *second = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(1, 1)]];
    UIMenu *third = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(2, 1)]];
    UIMenu *fourth = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(3, 1)]];
    UIMenu *fifth = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(4, 1)]];
    UIMenu *sixth = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(5, 1)]];
    UIMenu *song = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(6, 3)]];
    UIMenu *share = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(9, 1)]];
    UIMenu *info = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:[actions subarrayWithRange:NSMakeRange(10, 1)]];
    return [UIMenu menuWithTitle:@"More" image:[UIImage systemImageNamed:@"ellipsis.circle"] identifier:nil options:0
                        children:@[first, second, third, fourth, fifth, sixth, song, share, info]];
}

// The next albums' animated covers, ready before their songs start.
- (void)prefetchAnimatedCovers {
    if (!FZRAnimatedCoversConfigured()) return;
    NSDictionary *queue = FZRNaviMusQueue();
    NSMutableSet *albums = [NSMutableSet set];
    for (NSString *part in @[@"next", @"context", @"autoplay"]) {
        for (NSDictionary *song in [queue[part] isKindOfClass:NSArray.class] ? queue[part] : @[]) {
            NSString *album = string(song[@"album"]);
            if (!album.length || [albums containsObject:album]) continue;
            [albums addObject:album];
            FZRAnimatedCoverPrefetch(string(song[@"artist"]), album);
            if (albums.count >= 2) return;
        }
    }
}

- (void)openNaviMusPlayer {
    UIViewController *presenter = self.presentingViewController;
    [self dismissViewControllerAnimated:YES completion:^{
        UITabBarController *tabs = FZRPlayerTabs();
        if (tabs) FZRShowNaviMusPlayer(tabs, FZRPlayerMiniBar());
        (void)presenter;
    }];
}

// NaviMus's queue, in Frozio's player (as NaviMus's player shows it: the cover up top, the list above the bar).
- (void)openQueue { FZRPlayFeedback(FZRFeedbackToggle); [self setLyricsOpen:NO queueOpen:!_queueOpen]; }

- (void)titleButton {
    FZRPlayFeedback(FZRFeedbackAdd);
    NSInteger choice = FZRButtonChoice(FZRKeyPlayerButton, FZRKeyPlayerDownload);
    if (choice == 1) { [self download]; return; }
    if (choice == 2) { [self love]; return; }
    [self naviMusSongAction:@[@"Add to Playlist", @"Add to playlist", @"Add to a Playlist"] what:@"Add to playlist" dismissFirst:YES];
}

- (void)download {
    UITabBarController *tabs = FZRPlayerTabs();
    __weak typeof(self) weakSelf = self;
    _download.enabled = NO;
    FZRNaviMusPlayerAction(tabs, FZRPlayerMiniBar(), @[@"Download", @"Download Song", @"Download Track", @"Remove Download", @"Delete Download"],
                           ^(BOOL ok, NSString *why) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_download.enabled = YES;
        FZLog("player: download → %d%@", ok, why ? [@" " stringByAppendingString:why] : @"");
        if (ok) {
            strongSelf->_downloadedSong = FZNowPlayingSongID() ?: strongSelf->_title.text;
            [strongSelf refresh];
            return;
        }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't download" message:why preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Open NaviMus's player" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [weakSelf openNaviMusPlayer]; }]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    });
}

#pragma mark the ⋯ menu

// NaviMus's own player does what Frozio's can't reach on its own (a song's playlist and queue): its menu item is
// pressed out of sight, as for download.
- (void)naviMusSongAction:(NSArray<NSString *> *)labels what:(NSString *)what dismissFirst:(BOOL)dismissFirst {
    void (^run)(void) = ^{
        FZRNaviMusPlayerAction(FZRPlayerTabs(), FZRPlayerMiniBar(), labels, ^(BOOL ok, NSString *why) {
            FZLog("player: %@ → %d%@", what, ok, why ? [@" " stringByAppendingString:why] : @"");
            if (ok) return;
            UIViewController *top = FZRPlayerTabs().view.window.rootViewController;
            while (top.presentedViewController) top = top.presentedViewController;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Couldn't do \u201C%@\u201D", what]
                                                                           message:why preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            [top presentViewController:alert animated:YES completion:nil];
        });
    };
    // NaviMus's playlist picker is a sheet it presents itself, which it can't while Frozio's player is up.
    if (dismissFirst) [self dismissViewControllerAnimated:YES completion:run]; else run();
}

- (void)share {
    NSDictionary *info = FZNowPlayingInfo();
    NSString *title = string(info[MPMediaItemPropertyTitle]) ?: @"";
    NSString *artist = string(info[MPMediaItemPropertyArtist]);
    NSMutableArray *items = [NSMutableArray arrayWithObject:artist ? [NSString stringWithFormat:@"%@ – %@", title, artist] : title];
    UIImage *cover = FZNowPlayingArtwork(CGSizeMake(600, 600));
    if (cover) [items addObject:cover];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = _more;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)love {
    NSString *song = FZNowPlayingSongID() ?: _title.text;
    __weak typeof(self) weakSelf = self;
    FZRNaviMusPerform(@"LikeSongIntent", ^(BOOL ok, NSString *why) {
        FZLog("player: love → %d%@", ok, why ? [@" " stringByAppendingString:why] : @"");
        if (!ok) return;
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
        typeof(self) player = weakSelf;
        if (!player) return;
        player->_lovedSong = song;   // the heart fills for that song
        [player refresh];
    });
}

// spoti.pw's sleep timer glyph (the user's screenshot, measured): a ring, a crown on a short stem above it, one hand
// standing up from just above the middle. SF Symbols' stopwatch has a side button and a centre dot it doesn't have.
static UIImage *sleepTimerGlyph(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGFloat side = 26, line = 1.9;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
        image = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setStroke];
            CGFloat r = 9.0, cx = side / 2, cy = side - r - line / 2 - 0.5;
            UIBezierPath *ring = [UIBezierPath bezierPathWithArcCenter:CGPointMake(cx, cy) radius:r startAngle:0 endAngle:2 * M_PI clockwise:YES];
            ring.lineWidth = line;
            [ring stroke];
            CGFloat top = cy - r;
            UIBezierPath *stem = [UIBezierPath bezierPath];
            [stem moveToPoint:CGPointMake(cx, top)];
            [stem addLineToPoint:CGPointMake(cx, top - 3.4)];
            stem.lineWidth = line;
            [stem stroke];
            UIBezierPath *crown = [UIBezierPath bezierPath];
            [crown moveToPoint:CGPointMake(cx - 3.4, top - 4.2)];
            [crown addLineToPoint:CGPointMake(cx + 3.4, top - 4.2)];
            crown.lineWidth = line;
            crown.lineCapStyle = kCGLineCapRound;
            [crown stroke];
            UIBezierPath *hand = [UIBezierPath bezierPath];
            [hand moveToPoint:CGPointMake(cx, cy - 1.2)];
            [hand addLineToPoint:CGPointMake(cx, cy - r * 0.62)];
            hand.lineWidth = line;
            hand.lineCapStyle = kCGLineCapRound;
            [hand stroke];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
    return image;
}

static UIAction *comingAction(NSString *title, NSString *symbol, NSString *subtitle) {
    UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *a) {}];
    action.subtitle = subtitle ?: @"Coming in a later Frozio build";
    action.attributes = UIMenuElementAttributesDisabled;
    return action;
}

// NaviMus's playback speed through its own rate handler, when it has one.
- (UIMenuElement *)speedMenu {
    MPRemoteCommand *rate = MPRemoteCommandCenter.sharedCommandCenter.changePlaybackRateCommand;
    if (!FZRemoteHandles(rate)) return comingAction(@"Speed", @"slider.horizontal.3", @"NaviMus doesn't take speed from outside yet");
    // The speed playing now: NaviMus leaves Now Playing's default rate at 1 (the tick stayed on 1× after 1.25×,
    // build 96), and its playing rate lags (0.75 shown while NaviMus played 1.0, build 98). The rate NaviMus last set
    // on its player is the truth; else the last chosen here, else 1.
    static NSNumber *chosen;
    double set = FZRNaviMusSpeed();
    NSNumber *now = set > 0.01 ? @(set) : (chosen ?: @1);
    NSMutableArray *rates = [NSMutableArray array];
    for (NSNumber *value in @[@0.5, @0.75, @1, @1.25, @1.5, @2]) {
        UIAction *action = [UIAction actionWithTitle:[NSString stringWithFormat:@"%g×", value.doubleValue] image:nil identifier:nil handler:^(UIAction *a) {
            // NaviMus's rate handler ignores the rate asked for and steps to its next speed, round 0.5 → 0.75 → 1 →
            // 1.25 → 1.5 → 2 (device, build 96: picking 1× gave 1.5×, then 2×). It's stepped as often as it takes.
            NSArray<NSNumber *> *cycle = @[@0.5, @0.75, @1, @1.25, @1.5, @2];
            double setNow = FZRNaviMusSpeed();
            NSNumber *from = setNow > 0.01 ? @(setNow) : (chosen ?: @1);
            NSUInteger start = NSNotFound, target = [cycle indexOfObject:value];
            for (NSUInteger i = 0; i < cycle.count; i++) if (fabs(cycle[i].doubleValue - from.doubleValue) < 0.01) start = i;
            NSUInteger steps = start == NSNotFound ? 1 : (target + cycle.count - start) % cycle.count;
            for (NSUInteger i = 0; i < steps; i++) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    FZRemoteSendWithOptions(rate, @{@"kMRMediaRemoteOptionPlaybackRate": value});
                });
            }
            chosen = value;
            FZLog("player: speed %@ → %@ in %lu steps", from, value, (unsigned long)steps);
        }];
        action.state = fabs(now.doubleValue - value.doubleValue) < 0.01 ? UIMenuElementStateOn : UIMenuElementStateOff;
        [rates addObject:action];
    }
    UIMenu *menu = [UIMenu menuWithTitle:@"Speed" image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil options:0 children:rates];
    menu.subtitle = [NSString stringWithFormat:@"%g×", now.doubleValue];
    return menu;
}

// chroma.pw's player menu, top to bottom (the user's screenshot): Add to playlist, Add to Queue and Share in a row;
// Speed, pitch and reverb; Artwork; Lyrics; Exclude track from your taste profile (here NaviMus's Love, its
// counterpart); More. AutoMix and Music Haptics are left out: NaviMus has neither (they sat there greyed, build 91).
- (UIMenu *)moreMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *playlist = [UIAction actionWithTitle:@"Add to playlist" image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *a) {
        [weakSelf naviMusSongAction:@[@"Add to Playlist", @"Add to playlist", @"Add to a Playlist"] what:@"Add to playlist" dismissFirst:YES];
    }];
    UIAction *queue = [UIAction actionWithTitle:@"Add to Queue" image:[UIImage systemImageNamed:@"text.line.last.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *a) {
        [weakSelf naviMusSongAction:@[@"Add to Queue", @"Play Last", @"Queue"] what:@"Add to Queue" dismissFirst:NO];
    }];
    UIAction *share = [UIAction actionWithTitle:@"Share" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(UIAction *a) { [weakSelf share]; }];
    UIMenu *top = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[playlist, queue, share]];
    if (@available(iOS 16.0, *)) top.preferredElementSize = UIMenuElementSizeMedium;

    UIMenu *artwork = [self artworkMenu];
    UIMenu *lyrics = [self lyricsLookMenu];
    UIMenu *features = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline
                                    children:@[[self speedMenu], [self backgroundMenu], artwork, lyrics, [self lyricsSourceMenu]]];

    UIAction *love = [UIAction actionWithTitle:@"Love" image:[UIImage systemImageNamed:@"heart"] identifier:nil handler:^(UIAction *a) { [weakSelf love]; }];
    UIMenu *more = [self naviMusMoreMenu];
    UIMenu *last = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[love, more]];
    return [UIMenu menuWithTitle:@"" children:@[top, features, last]];
}

#pragma mark swipe down to close

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (![gesture isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    CGPoint velocity = [(UIPanGestureRecognizer *)gesture velocityInView:self.view];
    CGPoint start = [gesture locationInView:self.view];
    // Down and not on the scrubber or in scrolled lyrics.
    if (CGRectContainsPoint(CGRectInset(_scrubber.frame, 0, -10), start)) return NO;
    if (_lyricsOpen && CGRectContainsPoint(_lyrics.frame, start) && _lyrics.contentOffset.y > 1) return NO;
    if (_queueOpen && CGRectContainsPoint(_queueList.frame, start) && _queueList.contentOffset.y > 1) return NO;
    return velocity.y > fabs(velocity.x);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    // The tap that brings the controls back lets every other recognizer have the same tap (the thumbnail's too).
    return gesture == _wake || other == _wake;
}

// A swipe down takes the player toward the mini bar with the finger, as the close animation does (it went down like
// a page before; the user, builds 85 to 87); let go, it either closes from there or comes back up.
- (CGFloat)swipeProgress:(CGFloat)y {
    // The player stays under the finger.
    return MAX(0, MIN(1, y / MAX(1, [FZRPlayerMorph morphFor:self].travel)));
}

- (void)dragged:(UIPanGestureRecognizer *)pan {
    CGFloat y = MAX(0, [pan translationInView:self.view.superview].y);
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
        case UIGestureRecognizerStateChanged:
            [[FZRPlayerMorph morphFor:self] setProgress:[self swipeProgress:y]];
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled: {
            CGFloat velocity = [pan velocityInView:self.view.superview].y;
            if (pan.state == UIGestureRecognizerStateEnded && (y > 140 || velocity > 900)) {
                [self dismissViewControllerAnimated:YES completion:nil];   // the close goes on from here
            } else {
                FZRPlayerMorph *morph = [FZRPlayerMorph morphFor:self];
                __weak typeof(self) weakSelf = self;
                [morph animateTo:0 duration:0.22 completion:^{
                    [morph end];
                    if (weakSelf) [FZRPlayerMorph forget:weakSelf];
                }];
            }
            break;
        }
        default: break;
    }
}
@end

#pragma mark - opening it

void FZRPresentPlayer(void) {
    UITabBarController *tabs = FZRPlayerTabs();
    UIViewController *top = tabs.view.window.rootViewController ?: tabs;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    if ([top isKindOfClass:FZRPlayerViewController.class]) return;
    FZLog("player: opening Frozio's player");
    [top presentViewController:[FZRPlayerViewController new] animated:YES completion:nil];
}

#pragma mark - options

// A switch and the choice it shows, as one row: "None" switches it off (the user, build 104: one row, no "That button").
FZModRow *FZRButtonRow(NSString *title, NSString *switchKey, NSString *choiceKey, NSArray<NSString *> *names, NSInteger fallback) {
    NSArray *choices = [@[@"None"] arrayByAddingObjectsFromArray:names];
    return FZMenuRow(title, choices, ^NSString *{
        if (!FZEnabled(switchKey)) return @"None";
        NSInteger i = FZInt(choiceKey, fallback);
        return i >= 0 && i < (NSInteger)names.count ? names[(NSUInteger)i] : names[(NSUInteger)fallback];
    }, ^(NSInteger index) {
        FZSetEnabled(switchKey, index > 0);
        if (index > 0) [[FZSettings defaults] setInteger:index - 1 forKey:choiceKey];
    });
}

NSArray *FZRPlayerOptionSections(void) {
    FZRButtonChoice(FZRKeyPlayerButton, FZRKeyPlayerDownload);   // the old switch's choice, carried over before the row reads it
    FZRButtonChoice(FZRKeyMiniButton, FZRKeyMiniDownloadInstead);
    NSArray *buttons = @[@"Add to Playlist", @"Download", @"Love"];

    FZModRow *rebuilt = FZWithSymbol(FZSwitchRow(@"Frozio's player", @"Off brings back NaviMus's own mini player and player.", FZRKeyPlayerRebuilt), @"play.rectangle");

    FZModRow *background = FZWithSymbol(FZChoiceRow(@"Background", nil, FZRKeyPlayerBackground, @[@"Fluid", @"Blurred cover", @"Colours", @"Cover"], 0), @"square.3.layers.3d");
    FZModRow *fluidLook = FZWithSymbol(FZPageRow(@"Fluid settings", ^UIViewController *{ return FZRFluidOptionsPage(); }), @"drop");
    fluidLook.subtitle = @"Preset, speed, warp, grain, blur, saturation and brightness.";
    FZModRow *context = FZWithSymbol(FZSwitchRow(@"Album name at the top", nil, FZRKeyPlayerContext), @"text.alignleft");
    FZModRow *shrink = FZWithSymbol(FZSwitchRow(@"Smaller cover when paused", nil, FZRKeyPlayerShrink), @"arrow.down.right.and.arrow.up.left");
    FZModRow *explicitBadge = FZWithSymbol(FZSwitchRow(@"Explicit badge", @"An E before the artist, in the player and on album and playlist pages.", FZRKeyExplicitBadge), @"e.square.fill");
    FZModRow *animatedFull = FZWithSymbol(FZSwitchRow(@"Animated covers fill the screen", @"Off plays them in the cover's place.", FZRKeyAnimatedFullScreen), @"arrow.up.left.and.arrow.down.right");

    FZModRow *download = FZWithSymbol(FZChoiceRow(@"Button beside the title", nil, FZRKeyPlayerButton, buttons, 0), @"plus.circle");
    FZModRow *slot = FZWithSymbol(FZChoiceRow(@"Button after Next", nil, FZRKeyPlayerRightSlot, @[@"Sleep timer", @"Repeat"], 0), @"timer");
    FZModRow *shuffle = FZWithSymbol(FZSwitchRow(@"Shuffle", nil, FZRKeyPlayerShuffle), @"shuffle");
    FZModRow *repeat = FZWithSymbol(FZSwitchRow(@"Repeat", nil, FZRKeyPlayerRepeat), @"repeat");
    FZModRow *times = FZWithSymbol(FZSwitchRow(@"Time played and left", nil, FZRKeyPlayerTimes), @"clock");
    FZModRow *airPlay = FZWithSymbol(FZSwitchRow(@"AirPlay", nil, FZRKeyPlayerAirPlay), @"airplayaudio");
    FZModRow *sleep = FZWithSymbol(FZSwitchRow(@"Sleep timer", nil, FZRKeyPlayerSleep), @"moon.zzz");
    FZModRow *lyrics = FZWithSymbol(FZSwitchRow(@"Lyrics", nil, FZRKeyPlayerLyrics), @"quote.bubble");
    FZModRow *queue = FZWithSymbol(FZSwitchRow(@"Queue", nil, FZRKeyPlayerQueue), @"list.bullet");
    FZModRow *more = FZWithSymbol(FZSwitchRow(@"More menu (⋯)", nil, FZRKeyPlayerMore), @"ellipsis.circle");
    FZModRow *haptics = FZWithSymbol(FZSwitchRow(@"Haptics", @"A tap you feel on play, pause, skip, shuffle and repeat, and ticks as you drag the progress bar.", FZRKeyHaptics), @"iphone.radiowaves.left.and.right");

    FZModRow *miniPlay = FZWithSymbol(FZSwitchRow(@"Play and pause", nil, @"fz.redesign.mini.playPause"), @"playpause");
    FZModRow *miniPrevious = FZWithSymbol(FZOptionRow(@"Previous", nil, @"fz.redesign.mini.previous"), @"backward");
    FZModRow *miniNext = FZWithSymbol(FZSwitchRow(@"Next", nil, @"fz.redesign.mini.next"), @"forward");
    FZModRow *miniAirPlay = FZWithSymbol(FZOptionRow(@"AirPlay", nil, @"fz.redesign.mini.airplay"), @"airplayaudio");
    FZModRow *miniButton = FZWithSymbol(FZRButtonRow(@"Button beside play", @"fz.redesign.mini.download", FZRKeyMiniButton, buttons, 0), @"plus.circle");
    FZModRow *miniProgress = FZWithSymbol(FZSwitchRow(@"Progress line", nil, @"fz.redesign.mini.progress"), @"minus");
    FZModRow *miniRound = FZWithSymbol(FZSwitchRow(@"Round cover", nil, @"fz.redesign.mini.roundArtwork"), @"circle");
    FZModRow *miniSwipe = FZWithSymbol(FZSwitchRow(@"Swipe to change song", nil, @"fz.redesign.mini.swipe"), @"hand.draw");

    FZModRow *thermal = FZWithSymbol(FZSwitchRow(@"Save power when warm", @"Fluid and the Visualizer draw less often when the phone gets warm, and stop when it's hot.", FZRKeyThermal), @"thermometer.medium");
    return @[
        FZSection(nil, @[rebuilt]),
        FZSection(@"Look", @[background, fluidLook, context, shrink, explicitBadge, animatedFull]),
        FZSection(@"Controls", @[download, slot, shuffle, repeat, times, airPlay, sleep, lyrics, queue, more, haptics]),
        FZSection(@"Mini player", @[miniPlay, miniPrevious, miniNext, miniAirPlay, miniButton, miniProgress, miniRound, miniSwipe]),
        FZSection(@"Battery", @[thermal]),
    ];
}
