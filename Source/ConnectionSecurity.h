/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How a page's connection is secured, shown as a lock at the start of the
 * address field, with the certificate behind it on a click, and the warning
 * when a site's certificate cannot be trusted. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

/* The lock for view's page: its symbol, color and tool tip. */
void CSUpdateLock(NSButton *lock, WebView *view);

/* How view's page came, in a sentence or two for the user. */
NSString *CSSummary(WebView *view);

/* The certificate sheet for view's page, on window. */
void CSShowCertificate(WebView *view, NSWindow *window);

/* A site's certificate could not be trusted, so url was not loaded: says
 * why, on window, and lets the user go back, see the certificate, or go
 * ahead anyway. */
void CSWarnAboutCertificate(WebView *view, WebCertificate *certificate, NSUInteger errors,
                            NSString *url, NSWindow *window);
