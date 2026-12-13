/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* WebKit's Web Inspector. WPE has no inspector window of its own: it serves
 * the inspector as web pages from an HTTP server in Browser's process, and
 * Browser shows them like any other page. */
#import <Foundation/Foundation.h>

/* Starts the inspector server on a free local port. Call before WebKit
 * starts: WebKit reads the address once, when it starts. */
void WIStartInspectorServer(void);

/* Whether url is one of the inspector's own pages. */
BOOL WIIsInspectorURL(NSString *url);

/* Looks up the inspector for the page showing url with title and sends
 * action to target on the main thread with its address: the inspector itself,
 * the list of inspectable pages when several pages match, or nil when no
 * page does. */
void WIFindInspector(NSString *url, NSString *title, id target, SEL action);
