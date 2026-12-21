/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "StatusBar.h"
#import "AppearanceMetrics.h"
#import <GNUstepGUI/GSTheme.h>
#import <GNUstepGUI/GSToolbarView.h>

@implementation BrowserStatusBar

+ (CGFloat)preferredHeight
{
    return METRICS_GROW_BOX_SIZE + 1;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_text release];
    [super dealloc];
}

/* The theme draws the toolbar surface of a window that is not key
   differently, so the strip follows its window as the toolbar does. */
- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSString *names[] = { NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
                          NSWindowDidBecomeMainNotification, NSWindowDidResignMainNotification };
    NSUInteger i;

    [super viewWillMoveToWindow:newWindow];
    for (i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        [nc removeObserver:self name:names[i] object:nil];
        if (newWindow != nil) {
            [nc addObserver:self selector:@selector(windowKeyStateChanged:)
                       name:names[i] object:newWindow];
        }
    }
}

- (void)windowKeyStateChanged:(NSNotification *)n
{
    (void)n;
    [self setNeedsDisplay:YES];
}

- (void)setText:(NSString *)text
{
    if (text == _text || [text isEqualToString:_text]) {
        return;
    }
    [_text release];
    _text = [text copy];
    [self setNeedsDisplay:YES];
}

- (NSString *)text
{
    return _text;
}

- (void)drawRect:(NSRect)rect
{
    NSRect bounds = [self bounds];
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    NSDictionary *attrs;
    NSSize size;

    /* The theme's toolbar surface with a hairline on top, as Workspace
       ends its windows: the bottom edge matches the top one. */
    [[GSTheme theme] drawToolbarRect:rect frame:bounds borderMask:GSToolbarViewTopBorder];
    if (![_text length]) {
        return;
    }
    [style setLineBreakMode:NSLineBreakByTruncatingMiddle];
    attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                 METRICS_FONT_SYSTEM_REGULAR_11, NSFontAttributeName,
                 [NSColor controlTextColor], NSForegroundColorAttributeName,
                 style, NSParagraphStyleAttributeName, nil];
    size = [_text sizeWithAttributes:attrs];
    /* Centered in the strip below its hairline; the resize handle keeps
       its corner on the right. A long address loses its middle, where
       the host and the file name at either end stay readable. */
    [_text drawInRect:NSMakeRect(NSMinX(bounds) + METRICS_SPACE_8,
                                 floor(NSMinY(bounds) + (NSHeight(bounds) - 1 - size.height) / 2),
                                 NSWidth(bounds) - 2 * METRICS_SPACE_8 - METRICS_GROW_BOX_SIZE,
                                 size.height)
       withAttributes:attrs];
}

@end
