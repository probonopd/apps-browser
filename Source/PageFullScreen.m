/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BrowserWindowController.h"
#import "BrowserTab.h"
#import "BrowserFeatures.h"
#import "FullScreen.h"
#import "StatusBar.h"
#import "TabStrip.h"
#import <WebKit/WebKit.h>

@implementation BrowserWindowController (PageFullScreen)

/* GNUstep grows or shrinks the window by the toolbar's height when the
   toolbar comes or goes; the window keeps its frame here and the page
   gets or gives the room instead, so the window manager restores the
   frame it saved, whatever the order it does that in. */
- (void)_setToolbarVisible:(BOOL)visible
{
    NSRect frame = [_window frame];

    [[_window toolbar] setVisible:visible];
    [_window setFrame:frame display:YES];
}

- (void)pageEnteredFullScreenInTab:(BrowserTab *)tab
{
    NSView *cv = [_window contentView];

    /* Only the page in front can have the screen; one behind it is told
       no at once, so it does not stay styled for a screen it is not on. */
    if (tab != [self _currentTab] || _fullScreenTab) {
        [[tab webView] exitFullScreen];
        return;
    }
    _fullScreenTab = tab;
    _windowWasFullScreen = FSIsFullScreen(_window);
    [self _setToolbarVisible:NO];
    [_tabStrip setHidden:YES];
    [_status setHidden:YES];
    [_tabView setFrame:[cv bounds]];
    if (!_windowWasFullScreen) {
        FSSetFullScreen(_window, YES);
    }
    [_window makeFirstResponder:[tab webView]];
}

- (void)_restoreFromPageFullScreen
{
    NSView *cv = [_window contentView];
    CGFloat statusH = [BrowserStatusBar preferredHeight];
    NSRect b;

    _fullScreenTab = nil;
    [self _setToolbarVisible:YES];
    [_tabStrip setHidden:NO];
    [_status setHidden:NO];
    b = [cv bounds];
    /* A web app (WebApp.h) has no strip or status line around its page. */
    if (!_tabStrip) {
        [_tabView setFrame:b];
    } else {
        [_tabView setFrame:NSMakeRect(0, statusH, NSWidth(b),
                                      NSHeight(b) - statusH - [TabStrip height])];
    }
    /* A window that was in full screen before the page stays in it. */
    if (!_windowWasFullScreen) {
        FSSetFullScreen(_window, NO);
    }
}

- (void)pageExitedFullScreenInTab:(BrowserTab *)tab
{
    if (tab != _fullScreenTab) {
        return;
    }
    [self _restoreFromPageFullScreen];
}

- (BOOL)exitPageFullScreen
{
    if (!_fullScreenTab) {
        return NO;
    }
    [[_fullScreenTab webView] exitFullScreen];
    return YES;
}

/* The page is not asked: its view goes with the tab. */
- (void)tabWillClose:(BrowserTab *)tab
{
    if (tab == _fullScreenTab) {
        [self _restoreFromPageFullScreen];
    }
}

@end
