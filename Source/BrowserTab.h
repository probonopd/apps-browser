/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* One browser tab: a WebView plus the chrome state that belongs to it. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@class BrowserWindowController;

@interface BrowserTab : NSObject <WebFrameLoadDelegate, WebUIDelegate, WebDownloadDelegate,
                                  WebPolicyDelegate>
{
    WebView                *_webView;
    BOOL                    _closed;
    NSTabViewItem          *_item;
    NSString               *_title;
    double                  _progress;
    BOOL                    _loading;
    BrowserWindowController *_controller;  /* unretained */
    NSString               *_typedAddress; /* typed, not yet entered */
    BOOL                    _showingError; /* loading Browser's error page */
    NSString               *_deferredURL;  /* restored, loads when first shown */
    NSString               *_pageURL;      /* the page shown: WebKit forgets it
                                              when the page's process ends */
    NSImage                *_icon;         /* the site's, for the tab */
    BOOL                    _pinned;       /* kept narrow, at the left */
    WebUserScript          *_scriptlets;   /* the site's, from the filter lists */
    NSArray                *_scriptletCalls;
    NSString               *_httpFallback; /* a typed host tried over https: http if that fails */
}

- (id)initWithController:(BrowserWindowController *)controller;
- (WebView *)webView;
/* End the page: the tab or its window is closing. */
- (void)close;
- (NSTabViewItem *)tabViewItem;
- (NSString *)title;
/* The site's icon for the page; nil until it has one. */
- (NSImage *)icon;
/* A pinned tab sits narrow at the left of the strip, showing only its
 * site's icon, without a close button. */
- (BOOL)isPinned;
- (void)setPinned:(BOOL)pinned;
/* WebMediaCaptureActive while the page uses the camera or the microphone,
 * Muted while it has paused them. */
- (WebMediaCaptureState)captureState;
- (double)progress;
- (BOOL)isLoading;
- (void)loadURLString:(NSString *)s;
/* A host typed without a scheme, as https://host: if that fails to load,
 * the same address is tried once over http. */
- (void)loadTypedHostURLString:(NSString *)s;
/* A restored tab in the background: shows title and loads url only when
 * it is first selected, so a session of many tabs does not load them all
 * at once on a small machine. */
- (void)deferLoadOfURLString:(NSString *)url title:(NSString *)title;
- (void)loadDeferredURL;
/* The page's address, or the one it will load when first shown. */
- (NSString *)URLString;
/* The address of the last page shown that was not Browser's own error or
 * crash page. */
- (NSString *)pageURL;
/* What was typed in the address field and not entered, kept while
 * another tab is showing (nextbsd/nextbsd#919); nil for none. */
- (NSString *)typedAddress;
- (void)setTypedAddress:(NSString *)s;
@end

/* A page whose process crashed or hangs (PageRecovery.m). */
@interface BrowserTab (PageRecovery)
/* Takes down the not-responding sheet, if the page has one up. */
- (void)_endHangSheet;
@end
