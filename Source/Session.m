/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Session.h"
#import "BrowserWindowController.h"
#import "BrowserFeatures.h"
#import "BrowserTab.h"
#import "WebApp.h"

static NSString *const kSessionKey = @"LastSession";
static NSString *const kRestoreKey = @"RestoreSession";
static NSString *const kFrame = @"Frame";
static NSString *const kTabs = @"Tabs";
static NSString *const kSelected = @"Selected";
static NSString *const kURL = @"URL";
static NSString *const kTitle = @"Title";
static NSString *const kPinned = @"Pinned";

/* Long enough to save a page that redirects twice only once. */
static const NSTimeInterval kSaveDelay = 2.0;

static BOOL sEnded;

@interface BSSaver : NSObject
+ (void)save;
@end

static NSArray *snapshot(void)
{
    NSMutableArray *windows = [NSMutableArray array];

    for (BrowserWindowController *c in [BrowserWindowController windowControllers]) {
        NSMutableArray *tabs = [NSMutableArray array];
        /* Nothing of a private window is kept, so nothing comes back. */
        if ([c isPrivate]) {
            continue;
        }
        BrowserTab *current = [c _currentTab];
        NSUInteger selected = 0;

        for (BrowserTab *t in [c tabs]) {
            NSString *url = [t URLString];

            /* An empty tab has nothing to come back to. */
            if (![url length] || [url isEqualToString:@"about:blank"]) {
                continue;
            }
            if (t == current) {
                selected = [tabs count];
            }
            [tabs addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                url, kURL, [t title], kTitle,
                                [NSNumber numberWithBool:[t isPinned]], kPinned, nil]];
        }
        if ([tabs count]) {
            [windows addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                NSStringFromRect([[c window] frame]), kFrame,
                tabs, kTabs,
                [NSNumber numberWithUnsignedInteger:selected], kSelected, nil]];
        }
    }
    return windows;
}

static void save(void)
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];

    if (sEnded || WAIsWebApp()) {
        return;
    }
    /* Turned off, the pages visited are not kept anywhere either. */
    if (!BSRestoresSession()) {
        [ud removeObjectForKey:kSessionKey];
        return;
    }
    [ud setObject:snapshot() forKey:kSessionKey];
    /* Written now, as the point is to have it after a crash. */
    [ud synchronize];
}

@implementation BSSaver
+ (void)save
{
    save();
}
@end

BOOL BSRestoresSession(void)
{
    return [[NSUserDefaults standardUserDefaults] boolForKey:kRestoreKey];
}

void BSSetRestoresSession(BOOL restore)
{
    [[NSUserDefaults standardUserDefaults] setBool:restore forKey:kRestoreKey];
    save();
}

void BSSessionDidChange(void)
{
    if (sEnded || WAIsWebApp()) {
        return;
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:[BSSaver class]
                                             selector:@selector(save) object:nil];
    [[BSSaver class] performSelector:@selector(save) withObject:nil afterDelay:kSaveDelay];
}

void BSSessionWillEnd(void)
{
    [NSObject cancelPreviousPerformRequestsWithTarget:[BSSaver class]
                                             selector:@selector(save) object:nil];
    save();
    sEnded = YES;
}

BOOL BSRestoreSession(void)
{
    NSArray *windows;
    BOOL opened = NO;

    if (WAIsWebApp() || !BSRestoresSession()) {
        return NO;
    }
    windows = [[NSUserDefaults standardUserDefaults] arrayForKey:kSessionKey];
    for (NSDictionary *w in windows) {
        NSArray *tabs = [w objectForKey:kTabs];
        NSUInteger selected = [[w objectForKey:kSelected] unsignedIntegerValue];
        NSRect frame = NSRectFromString([w objectForKey:kFrame]);
        BrowserWindowController *c;
        BrowserTab *first;

        if (![tabs count]) {
            continue;
        }
        c = [BrowserWindowController openNewWindowWithURL:nil];
        first = [c _currentTab];
        for (NSDictionary *t in tabs) {
            BrowserTab *tab = (t == [tabs objectAtIndex:0]) ? first : [c newTabReturningTab];
            [tab deferLoadOfURLString:[t objectForKey:kURL] title:[t objectForKey:kTitle]];
            if ([[t objectForKey:kPinned] boolValue]) {
                [c setBrowserTab:tab pinned:YES];
            }
        }
        if (!NSIsEmptyRect(frame)) {
            [[c window] setFrame:frame display:YES];
        }
        [[c tabView] selectTabViewItemAtIndex:selected < [tabs count] ? selected : 0];
        /* Selecting the tab that already is selected loads nothing. */
        [[c _currentTab] loadDeferredURL];
        opened = YES;
    }
    return opened;
}
