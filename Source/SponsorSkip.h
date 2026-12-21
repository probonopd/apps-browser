/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Skipping sponsors and other marked parts of YouTube videos, with the
 * segments SponsorBlock's contributors submit (sponsor.ajay.app, data
 * under CC BY-NC-SA 4.0). On by default, for sponsors only; the user
 * chooses further kinds of segments. Resources/SponsorSkip.js does the
 * skipping in the page; this side looks the segments up. */
#import <Foundation/Foundation.h>

@class WebView;

BOOL SSSkipsSegments(void);
/* Applies to tabs opened from then on. */
void SSSetSkipsSegments(BOOL flag);

/* A new tab's pages skip segments, when that is on. */
void SSPrepareView(WebView *view);

/* Preferences > Content > Choose What to Skip... */
void SSShowSettings(void);
