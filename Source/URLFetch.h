/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Fetching a URL's data, for threads that may wait for it. Not
 * -[NSData dataWithContentsOfURL:]: GNUstep's URL handles hand back the
 * first file again for a second address on the same host. */
#import <Foundation/Foundation.h>

/* The data at url (http, https or file), or nil when it cannot be had or an
 * HTTP server answers with anything but 200. Blocks until done. */
NSData *UFDataAtURL(NSURL *url);
