/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The labels and buttons of Browser's hand-laid-out sheets (the site's
 * sheet, SiteSheet.h; Web Serial's, SerialChooser.m), sized by
 * AppearanceMetrics.h. */
#import <AppKit/AppKit.h>

/* A wrapping label width wide, as high as its text needs. */
NSTextField *SCLabel(NSString *text, CGFloat width, NSFont *font);
/* A push button at least METRICS_BUTTON_MIN_WIDTH wide. */
NSButton *SCButton(NSString *title, id target, SEL action);
