// See FZRKaraoke.h. Adapted from taurus (github.com/xFr0z3n/taurus @ fe3211c, GPL-3.0),
// tweak/Sources/Redesigned/Lyrics/SGRKaraokeView.m: the 7 s break, the dots' sizes and timeline, the backing's scale,
// the feathered sweep. Rebuilt for Frozio's lyrics view: one sweep per line laid out by TextKit instead of a view per
// word, and the dots driven by the lyrics' own display link rather than Core Animation keyframes.
#import "Lyrics/Retrine/RTRomanise.h"
#import "Redesign/Player/FZRKaraoke.h"
#import "Settings/Kit/FZKitCore.h"

NSString *const FZRKeyLyricsAlone = @"fz.lyrics.alone";
NSString *const FZRKeyLyricsWords = @"fz.lyrics.words";
NSString *const FZRKeyLyricsSimulate = @"fz.lyrics.simulateWords";
NSString *const FZRKeyLyricsTranslation = @"fz.lyrics.translation";
NSString *const FZRKeyLyricsPronunciation = @"fz.lyrics.pronunciation";

// taurus: "A pause in the singing this long is an instrumental break" (BiniLyrics' web player draws them from 7 s).
static const NSInteger kBreakMinMs = 7000;

@implementation FZRLyricRow
@end

NSArray<FZRLyricRow *> *FZRLyricRowsFor(FZSyncedLyrics *lyrics) {
    NSArray<SGKaraokeLine *> *lines = lyrics.karaokeLines;
    if (!lines.count) {
        NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
        NSMutableArray<NSString *> *texts = [NSMutableArray array];
        for (FZLyricLine *line in lyrics.lines) {
            [starts addObject:@(line.start)];
            [texts addObject:line.text ?: @""];
        }
        lines = SGKaraokeEstimatedLines(starts, texts);
    }
    lines = SGKaraokeInTimeOrder(lines ?: @[]);
    BOOL words = FZEnabled(FZRKeyLyricsWords), simulate = FZHidden(FZRKeyLyricsSimulate);
    NSMutableArray<FZRLyricRow *> *rows = [NSMutableArray array];
    NSInteger sungOut = 0;
    for (SGKaraokeLine *line in lines) {
        if (!line.words.count) continue;
        if (line.start - sungOut >= kBreakMinMs) {
            FZRLyricRow *pause = [FZRLyricRow new];
            pause.start = sungOut;
            pause.end = line.start;
            [rows addObject:pause];
        }
        FZRLyricRow *row = [FZRLyricRow new];
        row.line = line;
        row.start = line.start;
        row.end = MAX(line.start, SGKaraokeSungEnd(line));
        row.wordTimed = words && (line.timing == SGKaraokeTimingWords || (simulate && line.timing == SGKaraokeTimingLine));
        [rows addObject:row];
        sungOut = MAX(sungOut, row.end);
    }
    return rows;
}

BOOL FZRLyricRowsHaveTranslation(NSArray<FZRLyricRow *> *rows) {
    for (FZRLyricRow *row in rows) if (row.line.translation.length) return YES;
    return NO;
}
BOOL FZRLyricRowsHavePronunciation(NSArray<FZRLyricRow *> *rows) {
    for (FZRLyricRow *row in rows) if (row.line.pronunciation.words.count) return YES;
    // Or one Frozio can read in Latin letters itself (Retrine's romanisation).
    for (FZRLyricRow *row in rows) if (row.line && FZLyricsRomanised(SGKaraokeLineText(row.line), NO)) return YES;
    return NO;
}

#pragma mark - a line's sweep

@implementation FZRKaraokeText {
    SGKaraokeLine *_line;
    NSArray<NSValue *> *_ranges;   // each word's characters in the text
    NSArray<NSArray<NSValue *> *> *_rects;    // each word's pieces, one per row it's on (a hyphenated word wraps); nil until laid out
    CGFloat _rectsWidth;
    CALayer *_mask, *_above, *_row;
    CAGradientLayer *_edge;
    CGFloat _feather;
}

- (instancetype)initWithLine:(SGKaraokeLine *)line uppercase:(BOOL)uppercase {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _line = line;
    NSMutableString *text = [NSMutableString string];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    for (SGKaraokeWord *word in line.words) {
        NSString *piece = word.text ?: @"";
        if (uppercase) piece = piece.uppercaseString;
        if (text.length && !word.joined) [text appendString:@" "];
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(text.length, piece.length)]];
        [text appendString:piece];
    }
    _text = [text copy];
    _ranges = ranges;
    self.userInteractionEnabled = NO;
    _base = [UILabel new];
    _lit = [UILabel new];
    // The lit text sits in a holder that carries its glow: a glow on the masked label itself would be cut along
    // the mask's edges (a hard line under the row being sung, device, build 103, glow 150 %).
    _litGlow = [UIView new];
    _litGlow.userInteractionEnabled = NO;
    _litGlow.backgroundColor = UIColor.clearColor;
    for (UILabel *label in @[_base, _lit]) {
        label.numberOfLines = 0;
        label.backgroundColor = UIColor.clearColor;
        label.text = _text;
    }
    [self addSubview:_base];
    [self addSubview:_litGlow];
    [_litGlow addSubview:_lit];
    _lit.hidden = YES;
    _mask = [CALayer layer];
    _above = [CALayer layer];
    _row = [CALayer layer];
    _edge = [CAGradientLayer layer];
    for (CALayer *layer in @[_above, _row]) {
        layer.backgroundColor = UIColor.blackColor.CGColor;
        [_mask addSublayer:layer];
    }
    _edge.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    _edge.startPoint = CGPointMake(0, 0.5);
    _edge.endPoint = CGPointMake(1, 0.5);
    [_mask addSublayer:_edge];
    return self;
}

- (void)paintBase:(NSDictionary *)base lit:(NSDictionary *)lit {
    _base.attributedText = [[NSAttributedString alloc] initWithString:_text attributes:base];
    _lit.attributedText = [[NSAttributedString alloc] initWithString:_text attributes:lit];
    UIFont *font = base[NSFontAttributeName];
    _feather = font ? round(font.pointSize * 0.7) : 20;
    _rects = nil;
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return ceil([_base sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
}
- (CGFloat)textWidthForWidth:(CGFloat)width {
    return MIN(width, ceil([_base sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].width));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _base.frame = self.bounds;
    _litGlow.frame = self.bounds;
    _lit.frame = _litGlow.bounds;
    if (_rectsWidth != self.bounds.size.width) _rects = nil;
}

// Where each word is, by TextKit set the way UILabel sets the same text at the same width: one piece per row the
// word is on. "(Woo-ooh-ooh-ooh)" is a single timed word that wraps after "Woo-"; as one box spanning two rows the
// fill went across the wrong row and the last one showed half lit (the user's screenshot, build 107).
- (NSArray<NSArray<NSValue *> *> *)rects {
    if (_rects) return _rects;
    CGFloat width = self.bounds.size.width;
    NSAttributedString *text = _base.attributedText;
    if (width <= 0 || !text.length) return @[];
    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:text];
    NSLayoutManager *layout = [NSLayoutManager new];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(width, CGFLOAT_MAX)];
    container.lineFragmentPadding = 0;
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    [layout ensureLayoutForTextContainer:container];
    CGFloat used = [layout usedRectForTextContainer:container].size.height;
    CGFloat real = [_base sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height;
    CGFloat scale = used > 1 && real > 1 ? real / used : 1;
    NSMutableArray<NSArray<NSValue *> *> *rects = [NSMutableArray array];
    for (NSValue *value in _ranges) {
        NSRange range = value.rangeValue;
        NSMutableArray<NSValue *> *pieces = [NSMutableArray array];
        if (range.length && NSMaxRange(range) <= text.length) {
            NSRange glyphs = [layout glyphRangeForCharacterRange:range actualCharacterRange:NULL];
            [layout enumerateLineFragmentsForGlyphRange:glyphs usingBlock:^(CGRect fragment, CGRect usedRect, NSTextContainer *c, NSRange fragmentGlyphs, BOOL *stop) {
                NSRange part = NSIntersectionRange(glyphs, fragmentGlyphs);
                if (!part.length) return;
                CGRect box = [layout boundingRectForGlyphRange:part inTextContainer:container];
                [pieces addObject:[NSValue valueWithCGRect:CGRectMake(box.origin.x, fragment.origin.y * scale, box.size.width, fragment.size.height * scale)]];
            }];
        }
        [rects addObject:pieces];
    }
    _rects = rects;
    _rectsWidth = width;
    return rects;
}

- (void)showUnlit {
    _base.hidden = NO;
    _lit.hidden = YES;
}
- (void)showLit {
    _lit.layer.mask = nil;
    _lit.hidden = NO;
    _base.hidden = YES;
}

// The feathered edge sits on the cursor and runs on into the space after a word (taurus's -fillTo:).
- (void)fillTo:(double)ms {
    NSArray<SGKaraokeWord *> *words = _line.words;
    if (!words.count) return;
    if (ms >= words.lastObject.end) { [self showLit]; return; }
    NSArray<NSArray<NSValue *> *> *rects = [self rects];
    if (rects.count != words.count) { [self showLit]; return; }
    CGRect row = CGRectNull;
    CGFloat cursor = 0;
    for (NSUInteger i = 0; i < words.count; i++) {
        NSArray<NSValue *> *pieces = rects[i];
        if (!pieces.count) continue;
        SGKaraokeWord *word = words[i];
        CGRect last = pieces.lastObject.CGRectValue;
        if (ms >= word.end) { row = last; cursor = CGRectGetMaxX(last) + _feather / 2; continue; }
        if (ms >= word.start) {
            // Across the word's rows in order: the share sung so far of all its pieces together.
            double p = word.end > word.start ? (ms - word.start) / (double)(word.end - word.start) : 1;
            CGFloat total = 0;
            for (NSValue *piece in pieces) total += piece.CGRectValue.size.width;
            CGFloat left = total * p;
            for (NSValue *piece in pieces) {
                CGRect box = piece.CGRectValue;
                row = box;
                if (left <= box.size.width || piece == pieces.lastObject) { cursor = box.origin.x + MIN(left, box.size.width); break; }
                left -= box.size.width;
            }
        } else if (CGRectIsNull(row)) {
            row = pieces.firstObject.CGRectValue;
            cursor = row.origin.x - _feather / 2;
        }
        break;
    }
    if (CGRectIsNull(row)) { [self showLit]; return; }
    CGFloat width = self.bounds.size.width;
    // Only the last row reaches on below itself (its glow); any other stops where the next begins, or the next
    // row's top half lit with it (device, build 91).
    CGFloat bottom = 0;
    for (NSArray<NSValue *> *pieces in rects) for (NSValue *value in pieces) bottom = MAX(bottom, CGRectGetMaxY(value.CGRectValue));
    CGFloat height = CGRectGetMaxY(row) >= bottom - 0.5 ? row.size.height + _feather : row.size.height;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _mask.frame = self.bounds;
    _above.frame = CGRectMake(-_feather, -_feather, width + 2 * _feather, row.origin.y + _feather);
    _row.frame = CGRectMake(-_feather, row.origin.y, MAX(0, cursor - _feather / 2 + _feather), height);
    _edge.frame = CGRectMake(cursor - _feather / 2, row.origin.y, _feather, height);
    [CATransaction commit];
    if (_lit.layer.mask != _mask) _lit.layer.mask = _mask;
    _lit.hidden = NO;
    _base.hidden = NO;
}
@end

#pragma mark - the dots

// taurus's numbers: the dots half the font across with 0.27 of it between them; in over 0.4 s after waiting 0.25 s,
// breathing between 85 % and 112 % in eight second cycles timed to end small, swelling to 120 % and shrinking away in
// 0.35 s that ends half a second before the next line.
static const double kBreakWait = 0.25, kBreakIn = 0.4, kBreakFadeIn = 0.16, kBreathHalf = 4, kBreathLow = 0.85, kBreathHigh = 1.12;
static const double kBreakOut = 0.35, kBreakSwell = 1.2, kBreakSwellShare = 0.35, kBreakCollapse = 0.5;
static const CGFloat kDotDim = 0.3;

static double easeOutExpo(double p) { return p <= 0 ? 0 : p >= 1 ? 1 : 1 - pow(2, -10 * p); }
static double smoothstep(double p) { p = MAX(0, MIN(1, p)); return p * p * (3 - 2 * p); }

@implementation FZRKaraokeDots {
    CALayer *_group;
    NSArray<CALayer *> *_dots;
    CGFloat _side;
}

- (instancetype)initWithSide:(CGFloat)side color:(UIColor *)color {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    _side = side;
    CGFloat gap = round(side * 0.54);
    _group = [CALayer layer];
    _group.bounds = CGRectMake(0, 0, 3 * side + 2 * gap, side);
    NSMutableArray *dots = [NSMutableArray array];
    for (NSUInteger i = 0; i < 3; i++) {
        CALayer *dot = [CALayer layer];
        dot.frame = CGRectMake(i * (side + gap), 0, side, side);
        dot.cornerRadius = side / 2;
        dot.backgroundColor = color.CGColor;
        dot.opacity = kDotDim;
        [_group addSublayer:dot];
        [dots addObject:dot];
    }
    _dots = dots;
    _group.opacity = 0;
    [self.layer addSublayer:_group];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGSize size = self.bounds.size, group = _group.bounds.size;
    CGFloat x = _alignment == NSTextAlignmentCenter ? size.width / 2 : _alignment == NSTextAlignmentRight ? size.width - group.width / 2 : group.width / 2;
    _group.position = CGPointMake(x, size.height / 2);
    [CATransaction commit];
}

- (void)setAlignment:(NSTextAlignment)alignment {
    _alignment = alignment;
    [self setNeedsLayout];
}

- (void)showMs:(double)ms from:(NSInteger)start to:(NSInteger)end {
    double t = (ms - start) / 1000.0, length = (end - start) / 1000.0;
    double exitAt = MAX(kBreakWait + kBreakIn, length - kBreakCollapse - kBreakOut), over = exitAt + kBreakOut;
    double cycle = 2 * kBreathHalf, phase = fmod(fmod(t + kBreathHalf - fmod(exitAt, cycle), cycle) + cycle, cycle);
    double low = (1 - cos(M_PI * phase / kBreathHalf)) / 2;
    double scale = (kBreathHigh + (kBreathLow - kBreathHigh) * low) * easeOutExpo((t - kBreakWait) / kBreakIn);
    double alpha = MAX(0, MIN(1, (t - kBreakWait) / kBreakFadeIn));
    if (t >= over) {
        scale = 0.001;
        alpha = 0;
    } else if (t >= exitAt) {
        double p = (t - exitAt) / kBreakOut;
        BOOL swelling = p <= kBreakSwellShare;
        double eased = smoothstep(swelling ? p / kBreakSwellShare : (p - kBreakSwellShare) / (1 - kBreakSwellShare));
        scale = swelling ? kBreathLow + (kBreakSwell - kBreathLow) * eased : kBreakSwell * (1 - eased);
        alpha = swelling ? 1 : 1 - eased;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _group.transform = CATransform3DMakeScale(MAX(scale, 0.001), MAX(scale, 0.001), 1);
    _group.opacity = alpha;
    double third = exitAt / 3;
    for (NSUInteger i = 0; i < _dots.count; i++) {
        double fill = third > 0 ? MAX(0, MIN(1, (t - i * third) / third)) : 1;   // left to right, the way the lines read
        _dots[i].opacity = kDotDim + (1 - kDotDim) * fill;
    }
    [CATransaction commit];
}
@end
