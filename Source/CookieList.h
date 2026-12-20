/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* A table of one site's cookies, with a Keep switch for each: the cookies
 * kept stay when the site is forgotten. Used by the site sheet and the
 * Websites window. */
#import <AppKit/AppKit.h>

@interface SDCookieList : NSObject
{
    NSTableView *_table;
    NSScrollView *_scroll;
    NSArray *_cookies;
    NSString *_site;
}
- (id)initWithFrame:(NSRect)frame;
/* The table in its scroll view, to place in a window. */
- (NSScrollView *)view;
/* Shows site's cookies; nil shows none. */
- (void)showSite:(NSString *)site;
- (NSUInteger)numberOfCookies;
@end
