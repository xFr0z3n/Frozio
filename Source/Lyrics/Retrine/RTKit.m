// See RTKit.h. SGKaraokePieceLine from Retrine's Shared/Lyrics/KaraokeTiming.m @ 44a5ff6 (GPL-3.0), as it is; the
// request after its SGLyricsSourceRequest, without the invocation context.
#import "Lyrics/Retrine/RTKit.h"
#import "Core/FZLog.h"

@implementation SGKaraokePiece
@end

SGKaraokeLine *SGKaraokePieceLine(NSArray<SGKaraokePiece *> *pieces, NSInteger start, NSInteger end) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    SGKaraokeWord *open = nil;   // the word the next piece runs on into
    NSMutableString *openText = nil;
    BOOL spaced = YES;           // a space has gone by, so the next word is not joined to the last
    for (SGKaraokePiece *piece in pieces) {
        if (piece.spaceBefore) {
            open.text = openText;
            open = nil;
            openText = nil;
            spaced = YES;
        }
        // A Chinese or Japanese syllable is a word of its own: run together, a line would light up whole.
        BOOL unspaced = SGKaraokeUnspacedScript(piece.text);
        if (piece.text.length && open && !unspaced) {
            [openText appendString:piece.text];
            open.end = MAX(open.end, piece.end);
        } else if (piece.text.length) {
            open.text = openText;
            SGKaraokeWord *word = [SGKaraokeWord new];
            if (unspaced) word.text = piece.text;
            word.start = piece.start;
            word.end = piece.end;
            word.joined = !spaced;
            [words addObject:word];
            open = unspaced ? nil : word;
            openText = unspaced ? nil : [piece.text mutableCopy];
            spaced = NO;
        }
        if (!piece.text.length || piece.spaceAfter) {
            open.text = openText;
            open = nil;
            openText = nil;
            spaced = YES;
        }
    }
    open.text = openText;
    if (!words.count) return nil;
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = MAX(end, words.lastObject.end);
    line.timing = SGKaraokeTimingWords;
    return line;
}

@interface RTRequestDelegate : NSObject <NSURLSessionDataDelegate>
@end
@implementation RTRequestDelegate
// No redirect carries the request's headers (a key, a cookie) on to another host.
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    NSMutableURLRequest *next = [request mutableCopy];
    if (![next.URL.host isEqualToString:task.originalRequest.URL.host]) {
        for (NSString *field in task.originalRequest.allHTTPHeaderFields) [next setValue:nil forHTTPHeaderField:field];
    }
    completionHandler(next);
}
@end

void RTRequest(NSURL *url, NSDictionary<NSString *, NSString *> *headers, NSData *body, void (^done)(NSData *, NSInteger)) {
    if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ done(nil, 0); }); return; }
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.timeoutIntervalForRequest = 12;
        config.timeoutIntervalForResource = 20;
        config.HTTPCookieStorage = nil;
        session = [NSURLSession sessionWithConfiguration:config delegate:[RTRequestDelegate new] delegateQueue:nil];
    });
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *field, NSString *value, BOOL *stop) { [request setValue:value forHTTPHeaderField:field]; }];
    if (body) { request.HTTPMethod = @"POST"; request.HTTPBody = body; }
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (data.length > 2 * 1024 * 1024) data = nil;
        if (error) FZLog("lyrics source: %@ failed (%@)", url.host, error.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : data, status); });
    }] resume];
}

NSRegularExpression *RTLRCStamp(void) {
    static NSRegularExpression *stamp;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        stamp = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]" options:0 error:nil];
    });
    return stamp;
}

NSInteger RTLRCStampMs(NSString *row, NSTextCheckingResult *match) {
    NSInteger minutes = [[row substringWithRange:[match rangeAtIndex:1]] integerValue];
    NSInteger seconds = [[row substringWithRange:[match rangeAtIndex:2]] integerValue];
    NSInteger fraction = 0;
    NSRange part = [match rangeAtIndex:3];
    if (part.location != NSNotFound) {
        NSString *digits = [row substringWithRange:part];
        fraction = digits.integerValue * (digits.length == 1 ? 100 : digits.length == 2 ? 10 : 1);
    }
    return (minutes * 60 + seconds) * 1000 + fraction;
}
