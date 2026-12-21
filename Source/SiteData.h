/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What sites keep on this computer, and whether Browser forgets it. A site
 * is remembered unless the user chose "Forget this site when I leave": then
 * its cookies, storage and cache go 30 seconds after its last tab closed or
 * left it, and when Browser quits, except the cookies the user keeps. */
#import <Foundation/Foundation.h>

@class WebView;

/* The site a host belongs to: example.co.uk for www.example.co.uk; nil for
 * a page that did not come from a host (a file, a blank page). */
NSString *SDSiteForHost(NSString *host);
NSString *SDSiteOfView(WebView *view);
/* Whether a cookie domain or a WebKit data record name belongs to site. */
BOOL SDNameBelongsToSite(NSString *name, NSString *site);

BOOL SDForgetsSite(NSString *site);
void SDSetForgetsSite(NSString *site, BOOL forget);
/* Every site set to be forgotten. */
NSArray *SDForgetSites(void);

/* A kept cookie survives its site being forgotten; kept by name, domain
 * and path, so a new value from the site keeps it kept. */
BOOL SDKeepsCookie(NSHTTPCookie *cookie);
void SDSetKeepsCookie(NSHTTPCookie *cookie, BOOL keep);

/* Removes what these sites keep (cookies except kept ones, storage,
 * cache), then calls handler. */
void SDForget(NSArray *sites, void (^handler)(void));
/* Removes everything these sites keep, kept cookies too. */
void SDRemoveAll(NSArray *sites, void (^handler)(void));

/* The tabs changed: sites set to be forgotten that no tab shows any more
 * are forgotten 30 seconds later, unless a tab shows them again by then. */
void SDOpenSitesDidChange(void);
