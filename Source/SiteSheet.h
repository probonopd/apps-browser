/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What clicking the lock shows: how the page came, whether Browser forgets
 * the site when the user leaves it, and its cookies with a Keep switch
 * each. The Websites window (WebsitesWindow.h) shows every site. */
#import <AppKit/AppKit.h>

@class WebView;

void SDShowSiteSheet(WebView *view, NSWindow *window);
