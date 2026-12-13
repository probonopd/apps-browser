/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * A Browser built where WebKit.framework is not installed carries the
 * prebuilt WebKit release and its libraries in Resources/WebKit
 * (WebKitBundle/fetch-webkit.sh).
 */

#import <Foundation/Foundation.h>

/* Points WebKit, its helper processes, GIO and GStreamer at the copies in
 * Resources/WebKit; exits when they are missing. Must run before anything
 * uses WebKit. Does nothing in a Browser built against the system's
 * WebKit. */
void BWKPrepareBundledWebKit(void);

/* Gives the web app bundle at path the bundled WebKit of the Browser.app at
 * browser, which the web app's copy of the program needs to start. Returns
 * YES without doing anything in a Browser built against the system's
 * WebKit. */
BOOL BWKLinkBundledWebKit(NSString *browser, NSString *path);
