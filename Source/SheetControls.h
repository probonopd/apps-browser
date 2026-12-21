/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The labels and buttons of Browser's hand-laid-out sheets and panels,
 * sized by AppearanceMetrics.h. */
#import <AppKit/AppKit.h>

/* A wrapping label width wide, as high as its text needs. */
NSTextField *SCLabel(NSString *text, CGFloat width, NSFont *font);
/* A push button METRICS_BUTTON_HEIGHT high and at least
 * METRICS_BUTTON_MIN_WIDTH wide, wider when its title needs it. */
NSButton *SCButton(NSString *title, id target, SEL action);
/* A check box width wide, METRICS_RADIO_BUTTON_SIZE high; rows of them
 * are METRICS_RADIO_BUTTON_LINE_SPACING apart. */
NSButton *SCCheckbox(NSString *title, id target, SEL action, CGFloat width);
