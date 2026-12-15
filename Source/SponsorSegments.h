/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The kinds of video segments SponsorBlock knows, which of them the user
 * skips, and reading SponsorBlock's answers (SponsorSkip.h uses them). */
#import <Foundation/Foundation.h>

/* Every kind of segment offered, in order: dictionaries with Identifier
 * (SponsorBlock's category) and Title. */
NSArray *SSCategories(void);
BOOL SSSkipsCategory(NSString *identifier);
void SSSetSkipsCategory(NSString *identifier, BOOL flag);

/* The segments of video in a skipSegments answer, of the given
 * categories, to be skipped: dictionaries with start, end (seconds),
 * uuid and label, as SponsorSkip.js takes them. */
NSArray *SSSegmentsFromAnswer(NSData *json, NSString *video, NSArray *categories);
/* The identifiers of the categories the user skips, in order. */
NSArray *SSChosenCategories(void);
