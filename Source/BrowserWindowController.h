/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import <AppKit/AppKit.h>
#import "LoadingBar.h"
#import "TabStrip.h"

@class BrowserTab;
@class BrowserStatusBar;

@interface BrowserWindowController : NSObject
{
    NSWindow            *_window;
    NSTabView           *_tabView;
    TabStrip            *_tabStrip;
    NSSegmentedControl  *_navControl;      /* Back and Forward */
    NSButton            *_reloadButton;
    NSView              *_addressView;     /* the field, its star and Downloads */
    NSButton            *_lockButton;      /* how the page is secured (ConnectionSecurity.h) */
    NSSearchField       *_searchField;
    NSTextField         *_urlField;
    LoadingBar          *_progress;
    BrowserStatusBar    *_status;
    NSString            *_downloadStatus;  /* shown when nothing is loading */
    NSString            *_hoverLink;       /* the link under the pointer */
    NSMutableArray      *_tabs;
    BOOL                 _private;         /* pages leave nothing behind */
    BrowserTab          *_fullScreenTab;   /* its page fills the screen (PageFullScreen.m) */
    BOOL                 _windowWasFullScreen;   /* before that page went full screen */
}

+ (BrowserWindowController *)openNewWindowWithURL:(NSString *)url;
/* A window whose pages leave no history, cookies, storage or session
 * behind (WebView's private browsing). */
+ (BrowserWindowController *)openNewPrivateWindow;
/* Every Browser window's controller, in the order they were opened. */
+ (NSArray *)windowControllers;

- (id)init;
- (id)initPrivate:(BOOL)private;
- (BOOL)isPrivate;
- (NSWindow *)window;
- (NSArray *)tabs;   /* BrowserTab, in the order of the tab strip */
- (void)newTab:(id)sender;
- (BrowserTab *)newTabReturningTab;   /* the tab, for window.open */
- (void)closeTab:(id)sender;
- (void)closeBrowserTab:(BrowserTab *)tab;   /* for window.close() */
/* Puts tab at index in the strip, selected (a tab dragged along it).
 * Pinned tabs stay before the others: index is kept within tab's group. */
- (void)moveBrowserTab:(BrowserTab *)tab toIndex:(NSInteger)index;
/* Pins or unpins tab, moving it to the end of the pinned ones or to the
 * start of the others. */
- (void)setBrowserTab:(BrowserTab *)tab pinned:(BOOL)pinned;
/* How many tabs are pinned; they are the first ones. */
- (NSUInteger)pinnedTabCount;
- (void)goBack:(id)sender;
- (void)goForward:(id)sender;
- (void)reloadOrStop:(id)sender;
/* Esc: NO when nothing loads, so the key goes on to the focused view. */
- (BOOL)stopLoadingIfLoading;
- (void)focusURLField:(id)sender;
- (void)urlEntered:(id)sender;
/* The status line shows it while the pointer is on a link; nil when not. */
- (void)showHoveredLink:(NSString *)url;
- (void)loadURLString:(NSString *)s;
/* Where a click with modifiers opens url, as in other browsers: Command or
 * the middle button, a new tab behind this one (in front with Shift);
 * Option, a new window. NO when the click has none of these, and the
 * caller does what a plain click does. */
- (BOOL)openURLString:(NSString *)url forClick:(NSEvent *)e;
- (void)addToDock:(id)sender;       /* File → Add to Dock… (WebApp.h) */
- (void)openInBrowser:(id)sender;   /* a web app's Open in Browser */

/* Called by tabs when their state changes. */
- (void)tabDidChangeState:(BrowserTab *)tab;
/* A download's progress, for the status line (nil clears it). */
- (void)setDownloadStatus:(NSString *)status;
@end

/* A page in full screen, a video's full screen button say: the window
 * covers the screen and shows the page alone (PageFullScreen.m). */
@interface BrowserWindowController (PageFullScreen)
- (void)pageEnteredFullScreenInTab:(BrowserTab *)tab;
- (void)pageExitedFullScreenInTab:(BrowserTab *)tab;
/* Asks the page in full screen to leave it; NO when none is. */
- (BOOL)exitPageFullScreen;
/* For a tab that goes away while its page is in full screen. */
- (void)tabWillClose:(BrowserTab *)tab;
@end

/* The toolbar (BrowserToolbar.m). */
@interface BrowserWindowController (Toolbar)
- (void)_buildToolbarViews;
- (NSToolbar *)_makeToolbar;
@end
