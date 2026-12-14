/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Codes that sites and newsletters append to links (utm_source, fbclid,
 * gclid ...) to tell who followed which link where. Removing them changes
 * nothing on the page that opens. */
#import <Foundation/Foundation.h>

/* url without its tracking codes, or nil when it has none. */
NSURL *TCURLWithoutTrackingCodes(NSURL *url);
