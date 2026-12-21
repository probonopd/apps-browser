/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "DefaultBrowser.h"
#import <AppKit/AppKit.h>

/* Must match CFBundleURLSchemes and NSUnixExtensions in BrowserInfo.plist:
   a scheme Browser does not declare is not offered to it by Workspace. */
static NSArray *schemes(void)
{
    return [NSArray arrayWithObjects:@"http", @"https", nil];
}

static NSArray *extensions(void)
{
    return [NSArray arrayWithObjects:@"html", @"htm", @"xhtml", nil];
}

static NSString *appName(void)
{
    return [[NSProcessInfo processInfo] processName];
}

BOOL DBIsDefaultBrowser(void)
{
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSEnumerator *e;
    NSString *s;

    e = [schemes() objectEnumerator];
    while ((s = [e nextObject])) {
        if (![[ws getBestAppInRole:nil forScheme:s] isEqualToString:appName()]) {
            return NO;
        }
    }
    e = [extensions() objectEnumerator];
    while ((s = [e nextObject])) {
        if (![[ws getBestAppInRole:nil forExtension:s] isEqualToString:appName()]) {
            return NO;
        }
    }
    return YES;
}

void DBMakeDefaultBrowser(void)
{
    NSWorkspace *ws = [NSWorkspace sharedWorkspace];
    NSEnumerator *e;
    NSString *s;

    /* A nil role is kept as the Editor choice, which NSWorkspace asks
       before the Viewer one, so it also wins over an HTML editor. */
    e = [schemes() objectEnumerator];
    while ((s = [e nextObject])) {
        [ws setBestApp:appName() inRole:nil forScheme:s];
    }
    e = [extensions() objectEnumerator];
    while ((s = [e nextObject])) {
        [ws setBestApp:appName() inRole:nil forExtension:s];
    }
}
