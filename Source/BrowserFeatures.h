/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* Downloads, Find, Zoom and the right-click menu (nextbsd/nextbsd#914,
 * #915, #918). Each lives in a file of its own; these are the few calls the
 * shared code (main.m, BrowserWindowController.m, BrowserTab.m) makes into
 * them, so that code stays as it was apart from one line per hook. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import "BrowserWindowController.h"

@class BrowserTab;

/* main.m: Edit › Find, View (zoom) and Window › Downloads. */
void BFAddMenuItems(NSMenu *menu);

/* BrowserWindowController.m: the Downloads button, at the end of the
 * address field. */
void BFInstallToolbarItems(BrowserWindowController *c, NSView *bar,
                           NSTextField *urlField);

/* BrowserWindowController.m: another tab was selected. */
void BFTabDidSwitch(BrowserWindowController *c);

/* BrowserTab.m: a new page is in place (commit), and it has loaded. */
void BFPageDidCommit(BrowserTab *tab);
void BFPageDidFinish(BrowserTab *tab);

/* The controller methods the features use (BrowserWindowController.m). */
@interface BrowserWindowController (Private)
- (BrowserTab *)_currentTab;
- (WebView *)_currentWebView;
@end
@interface BrowserWindowController (Features)
- (NSTabView *)tabView;
- (BrowserStatusBar *)statusBar;
@end
