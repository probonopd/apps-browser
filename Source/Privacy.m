/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Privacy.h"
#import <WebKit/WebKit.h>

static NSString *const kTrackingKey = @"PreventCrossSiteTracking";
static NSString *const kAutoplayKey = @"KeepAutoplayQuiet";

static void registerDefaults(void)
{
    static BOOL done;

    if (!done) {
        [[NSUserDefaults standardUserDefaults] registerDefaults:
            [NSDictionary dictionaryWithObjectsAndKeys:
                [NSNumber numberWithBool:YES], kTrackingKey,
                [NSNumber numberWithBool:YES], kAutoplayKey, nil]];
        done = YES;
    }
}

BOOL PRPreventsCrossSiteTracking(void)
{
    registerDefaults();
    return [[NSUserDefaults standardUserDefaults] boolForKey:kTrackingKey];
}

void PRSetPreventsCrossSiteTracking(BOOL flag)
{
    [[NSUserDefaults standardUserDefaults] setBool:flag forKey:kTrackingKey];
    PRApplyPrivacySettings();
}

BOOL PRKeepsAutoplayQuiet(void)
{
    registerDefaults();
    return [[NSUserDefaults standardUserDefaults] boolForKey:kAutoplayKey];
}

void PRSetKeepsAutoplayQuiet(BOOL flag)
{
    [[NSUserDefaults standardUserDefaults] setBool:flag forKey:kAutoplayKey];
    PRApplyPrivacySettings();
}

void PRApplyPrivacySettings(void)
{
    WebPreferences *prefs = [WebPreferences standardPreferences];

    [WebView setPreventsCrossSiteTracking:PRPreventsCrossSiteTracking()];
    /* Muted videos may still play by themselves: sites use them in place
       of animated pictures. */
    [prefs setAutoplayPolicy:PRKeepsAutoplayQuiet() ? WebAutoplayAllowedWithoutSound
                                                    : WebAutoplayAllowed];
}
