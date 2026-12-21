/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The row of tabs above the pages. NSTabView's own tabs are the theme's,
 * which centers them as in a dialog and has no close buttons; a browser's
 * tabs start at the left and each one closes on its own. The tab view
 * still holds the pages, without tabs of its own. Drawn with the theme's
 * tab images, so they look like the theme's tabs. */
#import <AppKit/AppKit.h>

@class BrowserWindowController;

@interface TabStrip : NSView
{
    NSTabView *_tabView;
    BrowserWindowController *_controller;   /* not retained: it owns us */
    NSInteger _pressedClose;                /* tab whose X is held, or -1 */
    BOOL _closeArmed;                       /* the pointer is still on it */
    NSInteger _hoverClose;                  /* tab whose X the pointer is on, or -1 */
    NSMutableArray *_closeTracking;         /* tracking rect tags of the X buttons */
    NSSize _trackedLayout;                  /* tab count and width they were made for */
    NSInteger _draggedTab;                  /* tab being dragged to a new place, or -1 */
    CGFloat _dragStartX;
}
- (id)initWithFrame:(NSRect)frame tabView:(NSTabView *)tabView
         controller:(BrowserWindowController *)controller;
/* The height the theme gives its tabs. */
+ (CGFloat)height;
@end
