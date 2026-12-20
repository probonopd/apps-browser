/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

/* The right-click menu and ⌘-click (nextbsd/nextbsd#918). Browser's tabs
 * use this WebView: the right mouse button goes to the page first, then
 * Browser asks the page what is under the pointer (a link, an image, the
 * selection) and shows its own menu. A page that handles the right click
 * itself, as Google Docs and Maps do, is left alone. ⌘-click on a link
 * opens it in a new tab. */
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@interface BrowserWebView : WebView
{
    BOOL _swallowMouseUp;
    BOOL _hoverAsking, _hoverAgain;   /* one question at a time */
    double _hoverX, _hoverY;          /* the pointer, as fractions of the view */
}
@end

/* Notes, in the page, whether the page handled the right click itself. */
void CMInstallPageScript(WebView *w);
