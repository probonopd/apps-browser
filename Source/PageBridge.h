/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What Browser's page APIs (Web MIDI, WebMIDI.h; Web Serial, WebSerial.h)
 * have in common: a script in the page's own world gives the page the API,
 * and Resources/PageBridge.js, in a world of its own that the page cannot
 * reach, passes its calls to a handler in Browser together with the
 * frame's real origin and whether the user has just acted on the page.
 * Browser answers and sends events back through a pending "poll" call. */
#import <WebKit/WebKit.h>

/* Adds the page script Resources/<name>Page.js in the page's world and the
 * bridge, for the API name ("WebMIDI"), in the world "Browser<name>" with
 * the handler "browser<name>"; their events are "browser-<name in lower
 * case>-request" and "-reply". label ("Web MIDI") is for messages. */
void PBAddPageAPI(WebView *view, NSString *name, NSString *label,
                  id<WebScriptMessageHandler> handler);

/* "https://example.org", "http://localhost:8000": as a page's
 * location.origin gives it; nil for one without (file:, about:). */
NSString *PBOriginOfURL(NSURL *url);
/* A secure context: https, or this computer. */
BOOL PBIsTrustworthy(NSURL *url);
/* nil when a frame of view whose bridge gave origin may use the API: a
 * secure page, and the page's own origin (a frame of another site would use
 * what the user allowed the page's site); else the reason, as an error
 * string (PBErrorString). */
NSString *PBCheckFrame(WebView *view, id origin, NSString *label);
/* "SomeError: what happened": the bridge turns it into a DOMException. */
NSString *PBErrorString(NSString *name, NSString *message);
/* The page's APIs go on while a menu is open or a sheet is up. */
NSArray *PBRunLoopModes(void);
