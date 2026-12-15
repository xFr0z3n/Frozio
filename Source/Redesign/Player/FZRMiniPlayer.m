// The redesign's mini player (R2): a glass card over the tab bar, as chroma.pw's. Adapted from
// taurus/tweak/Sources/Redesigned/NowPlayingBar/NowPlayingBar.x @ fe3211c (GPL-3.0): the card's 24 pt radius,
// its glass, the cover, the 2 pt progress line 3 pt off the bottom with a 24 % white track.
// See FZRPlayer.h for how it sits over NaviMus's own.
#import "Redesign/Kit/FZRHaptics.h"
#import "Redesign/Player/FZRAnimatedCovers.h"
#import <AVKit/AVKit.h>
#import <objc/runtime.h>
#import "Redesign/Player/FZRPlayer.h"
#import "Redesign/Player/FZRQueue.h"
#import "Redesign/FZRBarButtons.h"
#import "Redesign/FZRAppLook.h"
#import "Redesign/Kit/FZRTokens.h"
#import "Redesign/Kit/FZGlass.h"
#import "Redesign/Kit/FZRRoundButton.h"
#import "Settings/Kit/FZKitCore.h"
#import "Core/FZRemote.h"
#import "Core/FZHook.h"
#import "Core/FZLog.h"
#import "Redesign/Data/FZServer.h"
#import "Redesign/FZRNaviMusControls.h"

NSString *const FZRKeyPlayerRebuilt = @"fz.redesign.player";
NSString *const FZRKeyMiniPlayPause = @"fz.redesign.mini.playPause";
NSString *const FZRKeyMiniPrevious = @"fz.redesign.mini.previous";
NSString *const FZRKeyMiniNext = @"fz.redesign.mini.next";
NSString *const FZRKeyMiniAirPlay = @"fz.redesign.mini.airplay";
NSString *const FZRKeyMiniDownload = @"fz.redesign.mini.download";          // the button by play: + (on)
NSString *const FZRKeyMiniDownloadInstead = @"fz.redesign.mini.downloadInstead";   // Download in place of + (off)
NSString *const FZRKeyMiniProgress = @"fz.redesign.mini.progress";
NSString *const FZRKeyMiniRoundArtwork = @"fz.redesign.mini.roundArtwork";
NSString *const FZRKeyMiniSwipe = @"fz.redesign.mini.swipe";

// Measured on chroma.pw's mini player (the user's screenshot, 390 pt wide): a 55 pt card 8 pt from the sides, corners
// about 18 pt, a 40 pt round cover 8 pt in, the text 64 pt in, 44 pt buttons 8 pt from the right edge, and a 2 pt
// progress line flush along the bottom, clipped by the corners.
static const CGFloat kCardHeight = 56, kCardRadius = 18, kCardSide = 8, kCardAboveBar = 8;
static const CGFloat kArtwork = 40, kInset = 8, kButton = 44, kTextGap = 16, kProgress = 2;

static NSArray<NSString *> *downloadLabels(void) {
    return @[@"Download", @"Download Song", @"Download Track", @"Remove Download", @"Delete Download"];
}

BOOL FZRPlayerActive(void) {
    return FZRRedesignActive() && FZEnabled(FZRKeyPlayerRebuilt);
}

#pragma mark - the progress line

@interface FZRMiniProgress : UIView
@property (nonatomic) CGFloat progress;
@end

@implementation FZRMiniProgress {
    UIView *_track, *_fill;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.28];
    _fill = [UIView new];
    _fill.backgroundColor = UIColor.whiteColor;
    [self addSubview:_track];
    [self addSubview:_fill];
    return self;
}
- (void)setProgress:(CGFloat)progress {
    _progress = MIN(1, MAX(0, isfinite(progress) ? progress : 0));
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    // Square ends: the card's rounded corners clip the line, so it runs into them seamlessly.
    _track.frame = b;
    _fill.frame = CGRectMake(0, 0, b.size.width * _progress, b.size.height);
}
@end

#pragma mark - the bar

// The output the sound goes to, shown under the title in the accent as chroma.pw does ("WH-1000XM6" with a
// Bluetooth glyph); nothing for the phone's own speaker.
static NSString *routeName(NSString **symbol) {
    AVAudioSessionPortDescription *output = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
    NSString *type = output.portType;
    if (!output || [type isEqualToString:AVAudioSessionPortBuiltInSpeaker] || [type isEqualToString:AVAudioSessionPortBuiltInReceiver]) return nil;
    NSString *glyph = @"hifispeaker";
    if ([type isEqualToString:AVAudioSessionPortBluetoothA2DP] || [type isEqualToString:AVAudioSessionPortBluetoothHFP]
        || [type isEqualToString:AVAudioSessionPortBluetoothLE]) glyph = @"headphones";   // SF Symbols has no Bluetooth logo
    else if ([type isEqualToString:AVAudioSessionPortAirPlay]) glyph = @"airplayaudio";
    else if ([type isEqualToString:AVAudioSessionPortHeadphones]) glyph = @"headphones";
    else if ([type isEqualToString:AVAudioSessionPortCarAudio]) glyph = @"car";
    if (symbol) *symbol = glyph;
    return output.portName.length ? output.portName : nil;
}

static UIImage *routeGlyph(NSString *symbol, UIFont *font) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithFont:font scale:UIImageSymbolScaleSmall];
    return [UIImage systemImageNamed:symbol withConfiguration:config];
}

static void placeBar(UITabBarController *tabs);

@interface FZRMiniBar : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UITabBarController *tabs;
- (void)refresh;
@end

@implementation FZRMiniBar {
    UIVisualEffectView *_glass;
    UIView *_content;
    UIImageView *_artwork, *_routeIcon;
    UILabel *_title, *_byline, *_route;
    FZRRoundButton *_download, *_previous, *_play, *_next;
    AVRoutePickerView *_airPlay;
    FZRMiniProgress *_progress;
    NSTimer *_timer;
    NSString *_artworkSong;
    NSString *_serverCoverSong;   // the song whose cover was asked of the server
    NSString *_lovedSong;         // the song Love was done for: its heart filled
    UIImage *_fallbackCover;      // that cover, once it came (NaviMus's cache or the server)
    CFTimeInterval _serverCoverAskedAt;
}

/// The cover, for the player's open/close animation.
- (UIImageView *)artworkView { return _artwork; }
static char kBarGlassKey;

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.accessibilityIdentifier = @"FZRMiniPlayer";
    _glass = FZGlassFor(self, &kBarGlassKey);
    _content = [UIView new];
    _content.clipsToBounds = YES;
    _content.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_content];

    _artwork = [UIImageView new];
    _artwork.contentMode = UIViewContentModeScaleAspectFill;
    _artwork.clipsToBounds = YES;
    _artwork.layer.cornerCurve = kCACornerCurveContinuous;
    _artwork.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _title = [UILabel new];
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightMedium, UIContentSizeCategoryExtraLarge);
    _title.textColor = FZRPrimary();
    _byline = [UILabel new];
    _byline.lineBreakMode = NSLineBreakByTruncatingTail;
    _byline.font = FZRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
    _byline.textColor = FZRSecondary();
    _route = [UILabel new];
    _route.font = FZRFont(UIFontTextStyleFootnote, UIFontWeightMedium, UIContentSizeCategoryExtraLarge);
    _route.textColor = FZRAccent();
    _routeIcon = [UIImageView new];
    _routeIcon.tintColor = FZRAccent();
    _routeIcon.contentMode = UIViewContentModeCenter;
    for (UIView *v in @[_artwork, _title, _byline, _route, _routeIcon]) [_content addSubview:v];

    _airPlay = [AVRoutePickerView new];
    _airPlay.prioritizesVideoDevices = NO;
    [_content addSubview:_airPlay];
    _download = [self button:@"plus.circle" size:22 label:@"Add to Playlist" action:@selector(titleButton)];
    _previous = [self button:@"backward.fill" size:20 label:@"Previous" action:@selector(previous)];
    _next = [self button:@"forward.fill" size:20 label:@"Next" action:@selector(next)];
    _play = [self button:@"play.fill" size:24 label:@"Play" action:@selector(playPause)];

    _progress = [FZRMiniProgress new];
    [_content addSubview:_progress];

    self.isAccessibilityElement = NO;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
    [self addGestureRecognizer:tap];
    UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
    up.direction = UISwipeGestureRecognizerDirectionUp;
    UISwipeGestureRecognizer *left = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
    left.direction = UISwipeGestureRecognizerDirectionLeft;
    UISwipeGestureRecognizer *right = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
    right.direction = UISwipeGestureRecognizerDirectionRight;
    for (UIGestureRecognizer *g in @[up, left, right]) [self addGestureRecognizer:g];
    for (UIGestureRecognizer *g in @[tap, up, left, right]) g.delegate = self;

    for (NSNotificationName name in @[FZNowPlayingDidChangeNotification, NSUserDefaultsDidChangeNotification, AVAudioSessionRouteChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshSoon) name:name object:nil];
    }
    return self;
}

- (FZRRoundButton *)button:(NSString *)symbol size:(CGFloat)size label:(NSString *)label action:(SEL)action {
    FZRRoundButton *button = [[FZRRoundButton alloc] initWithSymbol:symbol pointSize:size weight:UIImageSymbolWeightRegular label:label];
    button.circled = NO;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_content addSubview:button];
    return button;
}

// The bar's own tap and swipes leave its buttons (and AirPlay's picker) to themselves.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view = touch.view; view && view != self; view = view.superview) {
        if ([view isKindOfClass:UIControl.class] || [view isKindOfClass:AVRoutePickerView.class]) return NO;
    }
    return YES;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window) return;
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    [self refresh];
}

- (void)tick {
    NSTimeInterval duration = FZNowPlayingDuration();
    _progress.progress = duration > 0 ? FZNowPlayingElapsed() / duration : 0;
    // Stays just over NaviMus's root view in the window (placeBar), whatever is added later.
    UITabBarController *tabs = self.tabs;
    if (tabs) placeBar(tabs);
}

- (void)refreshSoon {
    // Route changes arrive off the main thread.
    dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
}

- (void)refresh {
    NSDictionary *info = FZNowPlayingInfo();
    NSString *title = info[MPMediaItemPropertyTitle] ?: @"";
    NSString *artist = info[MPMediaItemPropertyArtist] ?: info[MPMediaItemPropertyAlbumArtist] ?: @"";
    // "Title • Artist" on one line, the artist in the secondary white (chroma.pw); the title gives way first, so the
    // artist still shows beside a long title (the user's screenshot, build 44).
    _title.text = title;
    _byline.text = artist.length ? [@" • " stringByAppendingString:artist] : nil;
    NSString *symbol = nil;
    NSString *route = routeName(&symbol);
    _route.text = route;
    _route.hidden = _routeIcon.hidden = route == nil;
    _routeIcon.image = symbol ? routeGlyph(symbol, _route.font) : nil;
    _airPlay.tintColor = route ? FZRAccent() : FZRPrimary();
    _airPlay.activeTintColor = FZRAccent();

    BOOL playing = FZNowPlayingIsPlaying();
    [_play setSymbol:playing ? @"pause.fill" : @"play.fill"];
    _play.accessibilityLabel = playing ? @"Pause" : @"Play";
    NSString *song = FZNowPlayingSongID() ?: title;
    UIImage *image = FZNowPlayingArtwork(CGSizeMake(kArtwork * 3, kArtwork * 3));
    // No picture from Now Playing, but the one Frozio fetched for this song: kept. Every refresh used to clear it,
    // and it was never asked for again, so the mini player sat empty (the user, build 95).
    if (!image && [song isEqualToString:_serverCoverSong] && _fallbackCover) {
        if (_artwork.image != _fallbackCover) _artwork.image = _fallbackCover;
    } else if (image || ![song isEqualToString:_artworkSong]) {
        if (image && ![song isEqualToString:_artworkSong] && _artwork.image) {
            [UIView transitionWithView:_artwork duration:FZRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                            animations:^{ self->_artwork.image = image; } completion:nil];
        } else {
            _artwork.image = image;
        }
        _artworkSong = image ? song : nil;
    }
    // NaviMus sometimes hands the system no picture (back in the app, or after iOS relaunched it): the mini player was
    // an empty grey circle (the user's screenshot, build 70). The cover then comes from the server, as Frozio's pages
    // load theirs.
    BOOL retry = [song isEqualToString:_serverCoverSong] && !_fallbackCover && CACurrentMediaTime() - _serverCoverAskedAt > 15;
    if (!_artworkSong && song.length && (![song isEqualToString:_serverCoverSong] || retry)) {
        _serverCoverSong = song;
        _fallbackCover = nil;
        _serverCoverAskedAt = CACurrentMediaTime();
        NSDictionary *current = FZRNaviMusQueue()[@"current"];
        NSString *coverID = [current isKindOfClass:NSDictionary.class] && [current[@"id"] isEqual:song] && [current[@"coverArt"] isKindOfClass:NSString.class]
            ? current[@"coverArt"] : song;
        // NaviMus's own copy on the phone first: the server may be out of reach (the user's grey circle came while
        // the server's name didn't resolve, device log build 73).
        UIImage *cached = FZRNaviMusCachedCover(coverID);
        if (cached) {
            _artwork.image = _fallbackCover = cached;
            FZLog("mini player: cover from NaviMus's cache for %@ (Now Playing had none)", song);
        } else {
            __weak typeof(self) weakSelf = self;
            FZServerImage(FZServerCoverURL(coverID, (NSInteger)(kArtwork * 3)), ^(UIImage *cover) {
                typeof(self) bar = weakSelf;
                if (!bar || bar->_artworkSong) return;
                // Nothing came back (the server out of reach): asked again on a refresh 15 s later.
                if (!cover) return;
                NSString *now = FZNowPlayingSongID() ?: bar->_title.text;
                if (![now isEqualToString:song]) return;
                bar->_artwork.image = bar->_fallbackCover = cover;
                FZLog("mini player: cover from the server for %@ (Now Playing had none)", song);
            });
        }
    }
    // spoti.pw's + (Add to Playlist), or Download or Love in its place.
    NSInteger choice = FZRButtonChoice(FZRKeyMiniButton, FZRKeyMiniDownloadInstead);
    BOOL loved = _lovedSong && [_lovedSong isEqualToString:FZNowPlayingSongID() ?: @""];
    [_download setSymbol:choice == 1 ? @"arrow.down.circle" : choice == 2 ? (loved ? @"heart.fill" : @"heart") : @"plus.circle"];
    _download.glyph.tintColor = choice == 2 && loved ? FZRAccent() : FZRPrimary();
    _download.accessibilityLabel = choice == 1 ? @"Download" : choice == 2 ? @"Love" : @"Add to Playlist";
    _download.hidden = !FZEnabled(FZRKeyMiniDownload);
    _previous.hidden = !FZHidden(FZRKeyMiniPrevious);
    _play.hidden = !FZEnabled(FZRKeyMiniPlayPause);
    _next.hidden = !FZEnabled(FZRKeyMiniNext);
    _airPlay.hidden = !FZHidden(FZRKeyMiniAirPlay);
    _progress.hidden = !FZEnabled(FZRKeyMiniProgress);
    [self tick];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat radius = MIN(kCardRadius, b.size.height / 2);
    _glass.frame = b;
    FZShapeGlass(_glass, radius, NO);
    BOOL liquid = NO;
    if (@available(iOS 26.0, *)) liquid = YES;
    if (!liquid) {
        // chroma.pw on iOS 17: the grey material with a faint lighter ring, as its glass circles.
        _glass.layer.borderWidth = 1;
        _glass.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    }
    _content.frame = b;
    _content.layer.cornerRadius = radius;

    CGFloat artwork = MIN(kArtwork, b.size.height - 2 * kInset);
    _artwork.frame = CGRectMake(kInset, round((b.size.height - artwork) / 2), artwork, artwork);
    _artwork.layer.cornerRadius = FZEnabled(FZRKeyMiniRoundArtwork) ? artwork / 2 : FZRRadiusThumb;

    // From the right: play/pause last, next just before it, then previous, download and AirPlay (chroma.pw's
    // AirPlay, +, pause; the user asked for next before play/pause).
    CGFloat x = b.size.width - kInset;
    for (UIView *button in @[_play, _next, _previous, _download, _airPlay]) {
        if (button.hidden) continue;
        x -= kButton;
        button.frame = CGRectMake(x, round((b.size.height - kButton) / 2), kButton, kButton);
    }
    CGFloat textX = CGRectGetMaxX(_artwork.frame) + kTextGap;
    CGFloat textWidth = MAX(0, x - 6 - textX);
    CGFloat titleHeight = ceil(_title.font.lineHeight), routeHeight = _route.hidden ? 0 : ceil(_route.font.lineHeight);
    CGFloat top = round((b.size.height - titleHeight - routeHeight) / 2);
    CGFloat bylineNatural = _byline.text.length ? ceil([_byline sizeThatFits:CGSizeMake(CGFLOAT_MAX, titleHeight)].width) : 0;
    CGFloat titleNatural = ceil([_title sizeThatFits:CGSizeMake(CGFLOAT_MAX, titleHeight)].width);
    // The title comes first (device, build 94: a long title and two artists left "Sleep…" and "• Yeat, Lil U…", the
    // byline having taken up to 60 %). A title that doesn't fit gets the line to itself, as in Apple Music's mini
    // player; one that fits is followed by as much of the byline as there's room for (none under 44 pt: only its dot).
    CGFloat titleWidth = MIN(titleNatural, textWidth);
    CGFloat bylineWidth = MIN(bylineNatural, MAX(0, textWidth - titleWidth));
    if (bylineWidth < MIN(bylineNatural, 44)) bylineWidth = 0;
    _title.frame = CGRectMake(textX, top, titleWidth, titleHeight);
    _byline.frame = CGRectMake(textX + titleWidth, top, bylineWidth, titleHeight);
    _byline.hidden = bylineWidth <= 0;
    CGFloat icon = _routeIcon.image ? 14 : 0;
    _routeIcon.frame = CGRectMake(textX - 2, top + titleHeight, icon, routeHeight);
    _route.frame = CGRectMake(textX + icon + (icon ? 4 : 0), top + titleHeight, MAX(0, textWidth - icon - 4), routeHeight);

    // Flush along the bottom edge, the full width: the card's corners clip it.
    _progress.frame = CGRectMake(0, b.size.height - kProgress, b.size.width, kProgress);
}

- (NSArray *)accessibilityElements {
    UIAccessibilityElement *summary = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:self];
    summary.accessibilityLabel = [NSString stringWithFormat:@"%@%@", _title.text ?: @"", _byline.text ?: @""];
    summary.accessibilityValue = _route.hidden ? nil : _route.text;
    summary.accessibilityHint = @"Opens the player";
    summary.accessibilityTraits = UIAccessibilityTraitButton;
    summary.accessibilityFrameInContainerSpace = CGRectMake(0, 0, MAX(0, CGRectGetMaxX(_byline.frame)), self.bounds.size.height);
    NSMutableArray *elements = [NSMutableArray arrayWithObject:summary];
    for (UIView *button in @[_airPlay, _download, _previous, _next, _play]) if (!button.hidden) [elements addObject:button];
    return elements;
}

- (BOOL)accessibilityActivate { [self open]; return YES; }

#pragma mark actions

- (void)open { FZRPresentPlayer(); }

- (void)playPause {
    FZRPlayPauseFeedback();
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL done = FZRemoteSend(center.togglePlayPauseCommand) || FZRemoteSend(FZNowPlayingIsPlaying() ? center.pauseCommand : center.playCommand);
    if (!done) FZLogError("player: NaviMus has no play/pause handler");
}
- (void)next { FZRPlayFeedback(FZRFeedbackSkip); if (!FZRemoteSend(MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand)) FZLogError("player: no next-track handler"); }
- (void)previous { FZRPlayFeedback(FZRFeedbackSkip); if (!FZRemoteSend(MPRemoteCommandCenter.sharedCommandCenter.previousTrackCommand)) FZLogError("player: no previous-track handler"); }

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    if (!FZEnabled(FZRKeyMiniSwipe)) return;
    if (swipe.direction == UISwipeGestureRecognizerDirectionLeft) [self next]; else [self previous];
}

- (void)titleButton {
    FZRPlayFeedback(FZRFeedbackAdd);
    NSInteger choice = FZRButtonChoice(FZRKeyMiniButton, FZRKeyMiniDownloadInstead);
    if (choice == 1) { [self download]; return; }
    if (choice == 2) { [self love]; return; }
    __weak typeof(self) weakSelf = self;
    FZRNaviMusPlayerAction(self.tabs, self, @[@"Add to Playlist", @"Add to playlist", @"Add to a Playlist"], ^(BOOL ok, NSString *why) {
        FZLog("player: mini player add to playlist → %d%@", ok, why ? [@" " stringByAppendingString:why] : @"");
        if (ok || !weakSelf) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't add to a playlist" message:why preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf.tabs presentViewController:alert animated:YES completion:nil];
    });
}

// NaviMus's own Love for the song playing (its LikeSongIntent, as the player's ⋯ → Love).
- (void)love {
    NSString *song = FZNowPlayingSongID();
    __weak typeof(self) weakSelf = self;
    FZRNaviMusPerform(@"LikeSongIntent", ^(BOOL ok, NSString *why) {
        FZLog("player: mini player love → %d%@", ok, why ? [@" " stringByAppendingString:why] : @"");
        if (!ok) return;
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
        typeof(self) bar = weakSelf;
        if (!bar) return;
        bar->_lovedSong = song;
        [bar refresh];
    });
}

- (void)download {
    UITabBarController *tabs = self.tabs;
    __weak typeof(self) weakSelf = self;
    FZRNaviMusPlayerAction(tabs, self, downloadLabels(), ^(BOOL ok, NSString *why) {
        FZLog("player: mini player download → %d%@", ok, why ? [@" " stringByAppendingString:why] : @"");
        if (ok || !weakSelf) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't download" message:why preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf.tabs presentViewController:alert animated:YES completion:nil];
    });
}
@end

#pragma mark - over the tab bar controller

static IMP fz_origTabsLayout;
static __weak UITabBarController *sTabs;
static char kMiniBarKey;


static FZRMiniBar *barOf(UITabBarController *tabs) {
    FZRMiniBar *bar = objc_getAssociatedObject(tabs, &kMiniBarKey);
    if (!bar) {
        bar = [FZRMiniBar new];
        bar.tabs = tabs;
        objc_setAssociatedObject(tabs, &kMiniBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        FZLog("player: Frozio's mini player made for %@", NSStringFromClass(tabs.class));
    }
    return bar;
}

// SwiftUI can make NaviMus's tab bar transparent (its backdrop came from the band now hidden): the redesign's
// material goes back on before iOS 26 whenever the bar has no background of its own.
static char kTabBackdropKey;

// SwiftUI leaves NaviMus's tab bar with an empty background (`_UIBarBackground` without its material, device build
// 90): the page showed through the tabs. Frozio's own material sits behind the buttons, as chroma.pw's bar on iOS 17.
static void ensureTabBarBackdrop(UITabBar *tabBar) {
    UIView *background = nil;
    for (UIView *sub in tabBar.subviews) if ([NSStringFromClass(sub.class) isEqualToString:@"_UIBarBackground"]) background = sub;
    UIVisualEffectView *backdrop = objc_getAssociatedObject(tabBar, &kTabBackdropKey);
    BOOL own = NO;   // whether UIKit draws a material of its own
    for (UIView *sub in background.subviews) if ([sub isKindOfClass:UIVisualEffectView.class] && !sub.hidden && sub.alpha > 0.01) own = YES;
    if (own || !background) { backdrop.hidden = YES; return; }
    if (!backdrop) {
        backdrop = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark]];
        backdrop.userInteractionEnabled = NO;
        backdrop.accessibilityElementsHidden = YES;
        // A dark tint under the blur: the tabs stay readable over a bright cover whatever the blur makes of it.
        backdrop.contentView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        UIView *hairline = [UIView new];
        hairline.backgroundColor = FZRHairline();
        hairline.frame = CGRectMake(0, 0, 0, 1.0 / UIScreen.mainScreen.scale);
        hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [backdrop.contentView addSubview:hairline];
        objc_setAssociatedObject(tabBar, &kTabBackdropKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        FZLog("player: the tab bar had no material; Frozio's put behind it");
    }
    if (backdrop.superview != tabBar || [tabBar.subviews indexOfObject:backdrop] != [tabBar.subviews indexOfObject:background] + 1) {
        [tabBar insertSubview:backdrop aboveSubview:background];
    }
    CGRect frame = background.frame;
    if (!CGRectEqualToRect(backdrop.frame, frame)) backdrop.frame = frame;
    for (UIView *sub in backdrop.contentView.subviews) sub.frame = CGRectMake(0, 0, frame.size.width, sub.frame.size.height);
    backdrop.hidden = NO;
}

static void ensureTabBarBackground(UITabBar *tabBar) {
    UITabBarAppearance *look = FZRTabBarLook();
    if (!look || !tabBar) return;
    ensureTabBarBackdrop(tabBar);
    for (UITabBarAppearance *appearance in @[tabBar.standardAppearance ?: NSNull.null, tabBar.scrollEdgeAppearance ?: NSNull.null]) {
        BOOL bare = [appearance isKindOfClass:NSNull.class]
            || (!((UITabBarAppearance *)appearance).backgroundEffect && CGColorGetAlpha(((UITabBarAppearance *)appearance).backgroundColor.CGColor) < 0.5
                && !((UITabBarAppearance *)appearance).backgroundImage);
        if (!bare) continue;
        tabBar.standardAppearance = look;
        tabBar.scrollEdgeAppearance = look;
        FZLog("player: the tab bar's background put back");
        return;
    }
}

static void placeBar(UITabBarController *tabs) {
    if (!tabs.isViewLoaded || !tabs.view.window) return;
    ensureTabBarBackground(tabs.tabBar);
    sTabs = tabs;
    BOOL active = FZRPlayerActive();
    BOOL playing = FZNowPlayingInfo() != nil;
    FZRMiniBar *bar = objc_getAssociatedObject(tabs, &kMiniBarKey);
    // NaviMus hides its tab bar for a list in edit mode (a playlist's Edit) and puts its toolbar where its mini player
    // was: nothing of NaviMus's is hidden then, and Frozio's bar steps aside. Hiding that toolbar crashed SwiftUI
    // (device, build 80: Edit on a playlist).
    UITabBar *tabBarNow = tabs.tabBar;
    BOOL tabBarShown = tabBarNow.window && !tabBarNow.hidden && tabBarNow.alpha > 0.01 && !tabBarNow.isHidden
        && CGRectGetMinY([tabBarNow convertRect:tabBarNow.bounds toView:tabs.view]) < tabs.view.bounds.size.height - 1;
    if (!tabBarShown) {
        if (!bar.hidden) FZLog("player: the tab bar is hidden (edit mode?): Frozio's bar steps aside, NaviMus's views are left alone");
        bar.hidden = YES;
        FZRSetNaviMusMiniHidden(tabs, NO);
        return;
    }
    if (!active || !playing) {
        bar.hidden = YES;
        if (!active) FZRSetNaviMusMiniHidden(tabs, NO);
        else FZRSetNaviMusMiniHidden(tabs, YES);
        return;
    }
    bar = barOf(tabs);
    // In the window just over NaviMus's root view, under anything presented: NaviMus draws its own card in its root
    // hosting view over the tabs (device, build 40), and SwiftUI's gestures there would also take every touch on a
    // bar inside that view (harness: the card underneath was tapped with each of Frozio's buttons).
    UIWindow *window = tabs.view.window;
    UIView *top = tabs.view;
    while (top.superview && top.superview != window) top = top.superview;
    UIView *host = window ?: tabs.view;
    if (top.superview == window) {
        NSUInteger above = [window.subviews indexOfObject:top] + 1;
        if (bar.superview != window || [window.subviews indexOfObject:bar] != above) [window insertSubview:bar aboveSubview:top];
    } else if (bar.superview != host) {
        [host addSubview:bar];
    }
    UITabBar *tabBar = tabs.tabBar;
    BOOL barShown = tabBar.window && !tabBar.hidden && tabBar.alpha > 0.01;
    CGFloat bottom = barShown ? CGRectGetMinY([tabBar convertRect:tabBar.bounds toView:host]) : host.bounds.size.height - host.safeAreaInsets.bottom;
    CGRect frame = CGRectMake(kCardSide + host.safeAreaInsets.left, bottom - kCardAboveBar - kCardHeight,
                              host.bounds.size.width - 2 * kCardSide - host.safeAreaInsets.left - host.safeAreaInsets.right, kCardHeight);
    if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
    bar.hidden = FZRNaviMusPlayerShown();
    FZRSetNaviMusMiniHidden(tabs, YES);
}

static void fz_tabsLayout(UITabBarController *self, SEL _cmd) {
    ((void (*)(id, SEL))fz_origTabsLayout)(self, _cmd);
    placeBar(self);
}

void FZRInstallPlayer(void) {
    if (!FZRRedesignActive()) return;
    FZRInstallQueue();
    FZRInstallMenuGuard();   // NaviMus's band unmasked while a menu is up (playlist Edit)
    FZRInstallLibraryChips();
    FZRInstallAnimatedCoverWarmUp();
    BOOL layout = FZHookInstanceMethod(UITabBarController.class, @selector(viewDidLayoutSubviews), "v@:",
                                       (IMP)fz_tabsLayout, &fz_origTabsLayout, "redesign.player.tabs");
    // A song starting or the switch flipping lays the bar out again.
    for (NSNotificationName name in @[FZNowPlayingDidChangeNotification, NSUserDefaultsDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            // NaviMus writes its settings often: one pass on the next turn of the run loop for any number of them.
            static BOOL pending;
            if (pending) return;
            pending = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                pending = NO;
                UITabBarController *tabs = sTabs;
                if (tabs) placeBar(tabs);
            });
        }];
    }
    FZLog("redesign: player %@", layout ? @"installed" : @"NOT installed");
}

void FZRRecheckNaviMusMini(void) {
    for (NSNumber *delay in @[@0, @0.2, @0.45]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UITabBarController *tabs = sTabs;
            if (tabs && FZRPlayerActive() && FZNowPlayingInfo()) FZRSetNaviMusMiniHidden(tabs, YES);
        });
    }
}

UITabBarController *FZRPlayerTabs(void) { return sTabs; }
UIView *FZRPlayerMiniBar(void) { UITabBarController *tabs = sTabs; return tabs ? objc_getAssociatedObject(tabs, &kMiniBarKey) : nil; }
