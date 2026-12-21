/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Blocking ads, trackers and malware with the filter lists uBlock Origin
 * uses, in its syntax (FilterRules.h), with its lists on by default
 * (Resources/FilterLists.plist). The lists are downloaded from their
 * publishers at run time and again when they are four days old; the user
 * turns lists on and off, and adds lists of their own by address. */
#import <Foundation/Foundation.h>

@class WebView;

BOOL CBBlocksContent(void);
void CBSetBlocksContent(BOOL flag);

/* Every list offered, built-in ones first: dictionaries with Identifier,
 * Title, Group, URL, On (NSNumber), Updated (NSDate, nil when never
 * downloaded), Error (the last download's, or nil) and Custom (NSNumber). */
NSArray *CBFilterLists(void);
void CBSetListOn(NSString *identifier, BOOL on);
/* Returns NO for an address that is not http(s) or a list already there. */
BOOL CBAddCustomList(NSString *url);
void CBRemoveCustomList(NSString *identifier);

/* Downloads every list that is on, whatever its age. */
void CBUpdateNow(void);
BOOL CBIsUpdating(void);
/* One line on what is blocked, or on what went wrong. */
NSString *CBStatus(void);
/* Posted on the main thread when lists, their state or CBStatus change. */
extern NSString *const CBStatusDidChangeNotification;

/* At launch: the rules compiled last time apply at once, and lists that
 * are due are updated in the background. */
void CBStart(void);
/* A new tab's view gets the rules that are in force. */
void CBPrepareView(WebView *view);

/* The scriptlet calls (FilterRules.h) for a page at url, or none when
 * blocking is off; for CBScriptletsSource. */
NSArray *CBScriptletCallsForURL(NSURL *url);
/* The page script that runs calls with Resources/Scriptlets.js, in the
 * page's own world at document start. */
NSString *CBScriptletsSource(NSArray *calls);
