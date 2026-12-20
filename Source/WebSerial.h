/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web Serial (navigator.serial) for the pages of a WebView. WebKit has
 * none, so Browser adds it as it adds Web MIDI: WebSerialPage.js gives the
 * page the API, PageBridge.js (PageBridge.h) passes its calls to Browser,
 * and Browser reaches the ports through WebSerialPorts.h.
 *
 * Pages in secure contexts only, and frames of the page's own origin only.
 * WebKit has no serial permission: a site may use a port once the user
 * picked it in the chooser that requestPort() puts up, and Browser
 * remembers that per site and device (WSMakeKey). A port the user's
 * account may not open is opened, if the user agrees, through
 * SerialPortOpener under sudo (WebSerialAccess.h). */
#import <WebKit/WebKit.h>

/* Gives the pages view loads from now on Web Serial. */
void WSEnableWebSerial(WebView *view);

/* The ports site may use, as NSDictionary of "key" and "name", for the
 * site's sheet. */
NSArray *WSGrantedPorts(NSString *site);
/* Takes back site's use of the port of key: its pages lose it now. */
void WSForgetPort(NSString *site, NSString *key);

/* What Browser's UI delegate (the tab, SerialChooser.m) does for Web
 * Serial. Each answer is called once, on the main thread. */
@interface NSObject (WebSerialUIDelegate)
/* The user picks one of ports (NSDictionary with "name") for site, or
 * none: answer(nil). */
- (void)webView:(WebView *)view chooseSerialPortForSite:(NSString *)site
      fromPorts:(NSArray *)ports answer:(void (^)(NSDictionary *port))answer;
/* Whether Browser may open the port named name, which only members of
 * group may open, with the user's password; and whether to add the user to
 * group for later logins. */
- (void)webView:(WebView *)view askToOpenSerialPort:(NSString *)name group:(NSString *)group
         answer:(void (^)(BOOL allowed, BOOL addToGroup))answer;
/* Something that went wrong outside the page's view: adding the user to
 * the group. */
- (void)webView:(WebView *)view reportSerialProblem:(NSString *)problem;
@end
