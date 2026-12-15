/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Protections that are on without the user doing anything: no cross-site
 * tracking, no tracking codes in addresses, and no sound starting by
 * itself. Each can be turned off in Preferences, as it may break a site. */
#import <Foundation/Foundation.h>

BOOL PRPreventsCrossSiteTracking(void);
void PRSetPreventsCrossSiteTracking(BOOL flag);
BOOL PRBlocksThirdPartyCookies(void);
void PRSetBlocksThirdPartyCookies(BOOL flag);
BOOL PRSendsDoNotTrack(void);
void PRSetSendsDoNotTrack(BOOL flag);
BOOL PRRemovesTrackingCodes(void);
void PRSetRemovesTrackingCodes(BOOL flag);
BOOL PRKeepsAutoplayQuiet(void);
void PRSetKeepsAutoplayQuiet(BOOL flag);

/* Hands the settings to WebKit; before the first page, and again after a
 * change. */
void PRApplyPrivacySettings(void);
@class WebView;
/* What a new tab's pages need for these settings: with quiet autoplay, Web
 * Audio that a page leaves suspended starts on the user's first click or
 * key (Resources/AudioResume.js). */
void PRPreparePages(WebView *view);
