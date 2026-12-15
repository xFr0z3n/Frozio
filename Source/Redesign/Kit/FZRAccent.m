// Accent storage and picker adapted from taurus/tweak/Sources/Redesigned/Kit/SGRAccent.x @ fe3211c
// (GPL-3.0). The UIColor/CALayer green-swapping hooks are not ported (Spotify-specific).
#import "Redesign/Kit/FZRAccent.h"
#import "Settings/Kit/FZKitCore.h"
#import "Settings/Kit/FZPageStyle.h"
#import <math.h>

NSNotificationName const FZRAccentDidChangeNotification = @"FZRAccentDidChange";
static const NSInteger kDefaultAccent = 0x07D2FF;    // Frozio's default (FZSettings registerDefaults), the user's cyan
static const NSInteger kRedesignGreen = 0x37F200;

static NSInteger FZChosenAccent(void) {
    NSInteger rgb = FZInt(FZAccentKey, kDefaultAccent);
    return rgb >= 0 && rgb <= 0xFFFFFF ? rgb : kDefaultAccent;
}

UIColor *FZRAccentColor(void) {
    NSInteger rgb = FZChosenAccent();
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

NSString *FZRAccentLabel(void) {
    NSInteger rgb = FZChosenAccent();
    if (rgb == kDefaultAccent) return @"Frozio default";
    if (rgb == kRedesignGreen) return @"Redesign green";
    if (rgb == 0x1ED760) return @"Spotify green";
    return [NSString stringWithFormat:@"#%06lX", (long)rgb];
}

static void FZStoreAccent(NSInteger rgb) {
    FZSetInt(FZAccentKey, rgb);
    FZLogNS(@"accent: now #%06lX", (long)rgb);
    [NSNotificationCenter.defaultCenter postNotificationName:FZRAccentDidChangeNotification object:nil];
}

@interface FZRAccentPicker : NSObject <UIColorPickerViewControllerDelegate>
@end

@implementation FZRAccentPicker
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
    NSInteger rgb = ((NSInteger)lround(MIN(1, MAX(0, r)) * 255) << 16)
                  | ((NSInteger)lround(MIN(1, MAX(0, g)) * 255) << 8)
                  | (NSInteger)lround(MIN(1, MAX(0, b)) * 255);
    FZStoreAccent(rgb);
}
@end

static void pickCustomAccent(void);

// Ready colours first (iOS's colour picker takes no saved colours from an app), then the full picker.
void FZRPickAccent(void) {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Accent colour" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray *> *presets = @[@[@"Frozio default", @(kDefaultAccent)], @[@"Spotify green", @0x1ED760], @[@"Redesign green", @(kRedesignGreen)], @[@"White", @0xFFFFFF]];
    for (NSArray *preset in presets) {
        NSInteger rgb = [preset[1] integerValue];
        UIAlertAction *action = [UIAlertAction actionWithTitle:preset[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { FZStoreAccent(rgb); }];
        UIGraphicsImageRenderer *swatch = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(22, 22)];
        UIImage *dot = [[swatch imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1] setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 20, 20)] fill];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        [action setValue:dot forKey:@"image"];
        if (rgb == FZChosenAccent()) [action setValue:@YES forKey:@"checked"];
        [sheet addAction:action];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Custom colour…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { pickCustomAccent(); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *top = FZTopController();
    sheet.popoverPresentationController.sourceView = top.view;
    [top presentViewController:sheet animated:YES completion:nil];
}

static void pickCustomAccent(void) {
    static FZRAccentPicker *delegate;
    if (!delegate) delegate = [FZRAccentPicker new];
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = NO;
    picker.selectedColor = FZRAccentColor();
    picker.delegate = delegate;
    picker.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [FZTopController() presentViewController:picker animated:YES completion:nil];
}

void FZRResetAccent(void) {
    FZStoreAccent(kDefaultAccent);
}
