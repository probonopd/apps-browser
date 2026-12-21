/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The strip along the bottom of a browser window that names the link
 * under the pointer, the page loading or the last download. It looks like
 * Workspace's status bar, so the two kinds of window end alike. */
#import <AppKit/AppKit.h>

@interface BrowserStatusBar : NSView
{
    NSString *_text;
}

/* The resize corner's grow box plus the hairline above it. */
+ (CGFloat)preferredHeight;

- (void)setText:(NSString *)text;
- (NSString *)text;

@end
