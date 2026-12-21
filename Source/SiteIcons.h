/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The icons sites show in their tabs, kept per host so that history and
 * bookmarks can show them too, also for pages not open now. */
#import <AppKit/AppKit.h>

/* Remembers image as the icon of url's host. */
void SIStoreIcon(NSImage *image, NSString *url);
/* The icon of url's host at 16 by 16 points; nil when none was seen. */
NSImage *SIIconForURL(NSString *url);
