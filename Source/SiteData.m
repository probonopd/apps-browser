/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SiteData.h"
#import "BrowserWindowController.h"
#import "BrowserTab.h"
#import <WebKit/WebKit.h>

static NSString *const kForgetKey = @"ForgetSites";
static NSString *const kKeptKey = @"KeptCookies";

/* Long enough for Reopen Closed Tab to bring a site back as it was. */
static const NSTimeInterval kForgetDelay = 30.0;

/* Second-level labels under which people register names (example.co.uk).
   Without a public suffix list this covers the common ones; WebKit groups
   its own records the right way, and those are matched by suffix. */
static NSSet *registrySecondLevels(void)
{
    static NSSet *set;

    if (!set) {
        set = [[NSSet alloc] initWithObjects:
            @"co.uk", @"org.uk", @"ac.uk", @"gov.uk", @"me.uk", @"ltd.uk", @"plc.uk",
            @"com.au", @"net.au", @"org.au", @"edu.au", @"gov.au",
            @"co.jp", @"ne.jp", @"or.jp", @"ac.jp", @"go.jp",
            @"co.nz", @"org.nz", @"com.br", @"com.cn", @"com.tw", @"com.hk",
            @"co.in", @"co.za", @"com.mx", @"com.tr", @"com.ar", @"co.kr", @"com.sg", nil];
    }
    return set;
}

NSString *SDSiteForHost(NSString *host)
{
    NSArray *labels;
    NSUInteger n;

    host = [host lowercaseString];
    if (![host length]) {
        return nil;
    }
    labels = [host componentsSeparatedByString:@"."];
    n = [labels count];
    /* An address or a single name is its own site. */
    if (n <= 2 || [host rangeOfCharacterFromSet:
                       [[NSCharacterSet characterSetWithCharactersInString:@"0123456789.:"] invertedSet]]
                       .location == NSNotFound) {
        return host;
    }
    if ([registrySecondLevels() containsObject:
            [[labels subarrayWithRange:NSMakeRange(n - 2, 2)] componentsJoinedByString:@"."]]) {
        return [[labels subarrayWithRange:NSMakeRange(n - 3, 3)] componentsJoinedByString:@"."];
    }
    return [[labels subarrayWithRange:NSMakeRange(n - 2, 2)] componentsJoinedByString:@"."];
}

NSString *SDSiteOfView(WebView *view)
{
    NSURL *url = [NSURL URLWithString:[view mainFrameURL]];
    NSString *scheme = [[url scheme] lowercaseString];

    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) {
        return nil;
    }
    return SDSiteForHost([url host]);
}

BOOL SDNameBelongsToSite(NSString *name, NSString *site)
{
    name = [name lowercaseString];
    /* A cookie for a whole domain names it with a leading dot. */
    if ([name hasPrefix:@"."]) {
        name = [name substringFromIndex:1];
    }
    return [name isEqualToString:site] || [name hasSuffix:[@"." stringByAppendingString:site]];
}

NSArray *SDForgetSites(void)
{
    NSArray *sites = [[NSUserDefaults standardUserDefaults] arrayForKey:kForgetKey];

    return sites ? sites : [NSArray array];
}

BOOL SDForgetsSite(NSString *site)
{
    return site && [SDForgetSites() containsObject:site];
}

void SDSetForgetsSite(NSString *site, BOOL forget)
{
    NSMutableArray *sites = [[SDForgetSites() mutableCopy] autorelease];

    [sites removeObject:site];
    if (forget) {
        [sites addObject:site];
        [sites sortUsingSelector:@selector(compare:)];
    }
    [[NSUserDefaults standardUserDefaults] setObject:sites forKey:kForgetKey];
}

static NSString *cookieKey(NSHTTPCookie *cookie)
{
    return [NSString stringWithFormat:@"%@\t%@\t%@", [cookie name],
               [[cookie domain] lowercaseString], [cookie path]];
}

BOOL SDKeepsCookie(NSHTTPCookie *cookie)
{
    return [[[NSUserDefaults standardUserDefaults] arrayForKey:kKeptKey]
               containsObject:cookieKey(cookie)];
}

void SDSetKeepsCookie(NSHTTPCookie *cookie, BOOL keep)
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSMutableArray *kept = [[[ud arrayForKey:kKeptKey] mutableCopy] autorelease];

    if (!kept) {
        kept = [NSMutableArray array];
    }
    [kept removeObject:cookieKey(cookie)];
    if (keep) {
        [kept addObject:cookieKey(cookie)];
    }
    [ud setObject:kept forKey:kKeptKey];
}

static BOOL belongsToAny(NSString *name, NSArray *sites)
{
    for (NSString *site in sites) {
        if (SDNameBelongsToSite(name, site)) {
            return YES;
        }
    }
    return NO;
}

/* Deletes the cookies one by one, then calls handler. */
static void deleteCookies(NSArray *cookies, void (^handler)(void))
{
    WebDataStore *store = [WebDataStore defaultDataStore];
    __block NSUInteger left = [cookies count];
    void (^done)(void) = [[handler copy] autorelease];

    if (!left) {
        done();
        return;
    }
    for (NSHTTPCookie *c in cookies) {
        [store deleteCookie:c completionHandler:^{
            if (--left == 0) {
                done();
            }
        }];
    }
}

static void removeData(NSArray *sites, BOOL keepKept, void (^handler)(void))
{
    WebDataStore *store = [WebDataStore defaultDataStore];
    void (^done)(void) = [[handler copy] autorelease];

    if (![sites count]) {
        done();
        return;
    }
    sites = [[sites copy] autorelease];
    /* With what tracking prevention keeps, so that storage access the site
       was allowed is taken back too. */
    [store fetchDataRecordsOfTypes:WebDataTypeStorage | WebDataTypeCache | WebDataTypeTracking
                 completionHandler:^(NSArray *records) {
        NSMutableArray *mine = [NSMutableArray array];

        for (WebDataRecord *r in records) {
            if (belongsToAny([r displayName], sites)) {
                [mine addObject:r];
            }
        }
        [store removeDataOfTypes:WebDataTypeStorage | WebDataTypeCache | WebDataTypeTracking
                  forDataRecords:mine
               completionHandler:^{
            /* Cookie by cookie, so the kept ones stay. */
            [store getAllCookies:^(NSArray *cookies) {
                NSMutableArray *doomed = [NSMutableArray array];

                for (NSHTTPCookie *c in cookies) {
                    if (belongsToAny([c domain], sites) && !(keepKept && SDKeepsCookie(c))) {
                        [doomed addObject:c];
                    }
                }
                deleteCookies(doomed, done);
            }];
        }];
    }];
}

void SDForget(NSArray *sites, void (^handler)(void))
{
    removeData(sites, YES, handler);
}

void SDRemoveAll(NSArray *sites, void (^handler)(void))
{
    removeData(sites, NO, handler);
}

/* ---- leaving a site ---- */

static NSMutableSet *sOpenSites;
static NSMutableDictionary *sLeftAt;   /* site -> NSDate its last tab left it */

static NSSet *openSites(void)
{
    NSMutableSet *open = [NSMutableSet set];

    for (BrowserWindowController *c in [BrowserWindowController windowControllers]) {
        for (BrowserTab *t in [c tabs]) {
            NSURL *url = [NSURL URLWithString:[t URLString]];
            NSString *site = SDSiteForHost([url host]);

            if (site) {
                [open addObject:site];
            }
        }
    }
    return open;
}

@interface SDLeaveTimer : NSObject
+ (void)check;
@end

@implementation SDLeaveTimer
+ (void)check
{
    NSSet *open = openSites();
    NSMutableArray *due = [NSMutableArray array];

    for (NSString *site in [sLeftAt allKeys]) {
        if ([open containsObject:site]) {
            [sLeftAt removeObjectForKey:site];
        } else if (-[[sLeftAt objectForKey:site] timeIntervalSinceNow] >= kForgetDelay - 0.5) {
            [sLeftAt removeObjectForKey:site];
            if (SDForgetsSite(site)) {
                [due addObject:site];
            }
        }
    }
    SDForget(due, ^{});
}
@end

void SDOpenSitesDidChange(void)
{
    NSSet *open = openSites();

    if (!sLeftAt) {
        sLeftAt = [[NSMutableDictionary alloc] init];
        sOpenSites = [[NSMutableSet alloc] init];
    }
    for (NSString *site in sOpenSites) {
        if (![open containsObject:site] && SDForgetsSite(site)) {
            [sLeftAt setObject:[NSDate date] forKey:site];
            [[SDLeaveTimer class] performSelector:@selector(check) withObject:nil
                                       afterDelay:kForgetDelay];
        }
    }
    for (NSString *site in open) {
        [sLeftAt removeObjectForKey:site];
    }
    [sOpenSites setSet:open];
}
