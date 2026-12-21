/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Full screen through the window manager (EWMH _NET_WM_STATE_FULLSCREEN):
 * GNUstep has no -toggleFullScreen:, and only the window manager can put a
 * window above the menu bar without its title bar. */
#import <AppKit/AppKit.h>

/* Whether the display server can put the window in full screen at all. */
BOOL FSCanFullScreen(NSWindow *window);
BOOL FSIsFullScreen(NSWindow *window);
void FSSetFullScreen(NSWindow *window, BOOL on);
