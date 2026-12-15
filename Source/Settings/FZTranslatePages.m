// See FZTranslatePages.h.
#import "Settings/FZTranslatePages.h"
#import "Lyrics/FZLyricsTranslator.h"
#import "Lyrics/Retrine/RTTranslate.h"
#import "Prefs/FZSettings.h"
#import "Core/FZLog.h"

static NSArray<NSString *> *translatorNames(void) {
    return @[@"Google Translate", @"On this iPhone (offline)", @"Apple Translate"];
}

NSString *FZTranslatorName(void) {
    return translatorNames()[(NSUInteger)FZLyricsTranslatorChosen()];
}

#pragma mark - translator

@interface FZTranslatorController : UITableViewController
@end

@implementation FZTranslatorController
- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Translator";
    return self;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 3; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return @"Google Translate sends the song's lyrics (nothing else) to Google; with no internet it uses the offline "
           @"translator, if its languages are downloaded. On this iPhone uses Google's offline models (about 30 MB a "
           @"language, in Offline languages): nothing leaves the phone. Apple Translate needs iOS 18 or later and the "
           @"languages downloaded in Apple's Translate app; without them Google translates.";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSInteger row = path.row;
    cell.textLabel.text = translatorNames()[(NSUInteger)row];
    BOOL enabled = YES;
    if (row == FZTranslatorApple && !FZAppleTranslateAvailable()) {
        enabled = NO;
        cell.detailTextLabel.text = @"Needs iOS 18 or later";
    } else if (row == FZTranslatorOffline && !FZOfflineTranslateAvailable()) {
        enabled = NO;
        cell.detailTextLabel.text = @"Not in this build";
    }
    cell.textLabel.enabled = cell.detailTextLabel.enabled = enabled;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.userInteractionEnabled = enabled;
    cell.accessoryType = row == FZLyricsTranslatorChosen() ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [[FZSettings defaults] setInteger:path.row forKey:FZKeyLyricsTranslator];
    FZLog("translate: translator %@", translatorNames()[(NSUInteger)path.row]);
    [table reloadData];
}
@end

UIViewController *FZTranslatorPage(void) { return [FZTranslatorController new]; }

#pragma mark - language

@interface FZTranslateIntoController : UITableViewController <UISearchResultsUpdating>
@end

@implementation FZTranslateIntoController {
    NSArray<NSString *> *_tags, *_names;
    NSArray<NSNumber *> *_shown;
    UISearchController *_search;
}
- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Translate into";
    _tags = FZLyricsTranslateTags();
    _names = FZLyricsTranslateNames();
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < _tags.count; i++) [all addObject:@(i)];
    _shown = all;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.searchResultsUpdater = self;
    _search.obscuresBackgroundDuringPresentation = NO;
    _search.searchBar.placeholder = @"Search languages";
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *text = search.searchBar.text;
    NSMutableArray *shown = [NSMutableArray array];
    for (NSUInteger i = 0; i < _tags.count; i++) {
        if (!text.length || [_names[i] rangeOfString:text options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) [shown addObject:@(i)];
    }
    _shown = shown;
    [self.tableView reloadData];
}
- (NSString *)chosenTag { return [[FZSettings defaults] stringForKey:FZKeyLyricsTranslateInto] ?: @""; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_shown.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"language"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"language"];
    NSUInteger i = _shown[(NSUInteger)path.row].unsignedIntegerValue;
    cell.textLabel.text = _names[i];
    cell.accessoryType = [_tags[i] isEqualToString:[self chosenTag]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *tag = _tags[_shown[(NSUInteger)path.row].unsignedIntegerValue];
    if (tag.length) [[FZSettings defaults] setObject:tag forKey:FZKeyLyricsTranslateInto];
    else [[FZSettings defaults] removeObjectForKey:FZKeyLyricsTranslateInto];
    FZLog("translate: into %@", tag.length ? tag : @"the phone's language");
    [table reloadData];
}
@end

UIViewController *FZTranslateIntoPage(void) { return [FZTranslateIntoController new]; }

#pragma mark - offline languages

@interface FZOfflineLanguagesController : UITableViewController
@end

@implementation FZOfflineLanguagesController {
    NSArray<NSString *> *_codes;
    NSMutableDictionary<NSString *, NSNumber *> *_progress;
}
- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Offline languages";
    NSLocale *english = [NSLocale localeWithLocaleIdentifier:@"en"];
    _codes = [FZOfflineLanguages() sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [[english localizedStringForLanguageCode:a] ?: a localizedCaseInsensitiveCompare:[english localizedStringForLanguageCode:b] ?: b];
    }];
    _progress = [NSMutableDictionary dictionary];
    return self;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_codes.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (!_codes.count) return @"The offline translator isn't in this build, so lyrics are translated online.";
    return @"Tap a language to download it (about 30 MB) or to delete it. Translating offline needs both the song's "
           @"language and the one you translate into. English is always there.";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSString *code = _codes[(NSUInteger)path.row];
    cell.textLabel.text = [[NSLocale localeWithLocaleIdentifier:@"en"] localizedStringForLanguageCode:code] ?: code;
    NSNumber *progress = _progress[code];
    if (progress || FZOfflineLanguageDownloading(code)) cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f %%", progress.doubleValue * 100];
    else if (FZOfflineLanguageReady(code)) cell.detailTextLabel.text = @"On this iPhone";
    else cell.detailTextLabel.text = @"Download";
    cell.detailTextLabel.textColor = FZOfflineLanguageReady(code) && !progress ? UIColor.secondaryLabelColor : self.view.tintColor;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *code = _codes[(NSUInteger)path.row];
    if (_progress[code] || FZOfflineLanguageDownloading(code)) return;
    __weak typeof(self) weakSelf = self;
    void (^reload)(void) = ^{ [weakSelf.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone]; };
    if (FZOfflineLanguageReady(code)) {
        if ([code isEqualToString:@"en"]) return;
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[table cellForRowAtIndexPath:path].textLabel.text message:@"Delete this language from the iPhone? You can download it again." preferredStyle:UIAlertControllerStyleAlert];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            FZOfflineDelete(code, ^(NSString *error) { if (error) FZLogError("translate: delete %@: %@", code, error); reload(); });
        }]];
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }
    _progress[code] = @0;
    reload();
    FZOfflineDownload(code, ^(double fraction) {
        typeof(self) page = weakSelf;
        if (!page) return;
        page->_progress[code] = @(fraction);
        reload();
    }, ^(NSString *error) {
        typeof(self) page = weakSelf;
        if (!page) return;
        [page->_progress removeObjectForKey:code];
        reload();
        FZLog("translate: download %@ → %@", code, error ?: @"done");
        if (!error) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Couldn't download" message:error preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [page presentViewController:alert animated:YES completion:nil];
    });
}
@end

UIViewController *FZOfflineLanguagesPage(void) { return [FZOfflineLanguagesController new]; }
