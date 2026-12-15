/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Filter lists written in uBlock Origin's syntax, turned into WebKit
 * content blocker rules (the JSON format WebContentRuleListStore compiles).
 *
 * WebKit applies the rules itself, before a request leaves and before an
 * element is drawn, so there is no script in the page and no cost per
 * request in Browser. What WebKit cannot express is left out and counted:
 * scriptlets, HTML filters, procedural cosmetic filters, regular
 * expressions beyond its subset, and options that rewrite requests rather
 * than block them.
 *
 * The rules come in two sets, because an exception in WebKit
 * (ignore-previous-rules) undoes every earlier rule of its own list:
 * network filters with their exceptions, and element hiding with its own
 * ($elemhide, $generichide). A $document exception goes into both. */
#import <Foundation/Foundation.h>

@interface FRRuleSet : NSObject
{
    NSMutableArray *_blocks;           /* network: trigger + action dictionaries */
    NSMutableArray *_exceptions;
    NSMutableArray *_importantBlocks;  /* $important: over exceptions, under $document */
    NSMutableDictionary *_blockTexts;  /* filter text -> rule, for $badfilter */
    NSMutableSet *_badFilters;
    NSMutableArray *_genericHide;      /* selectors hidden on every site */
    NSMutableArray *_specificHide;     /* {domains, selector} */
    NSMutableDictionary *_hideExceptions;  /* selector -> domains it must not hide on ("" = all) */
    NSMutableArray *_cosmeticExceptions;   /* rules ending element hiding on sites */
    NSMutableArray *_documentExceptions;
    NSMutableDictionary *_scriptlets;          /* site -> [call], a call being [name, arg...] */
    NSMutableDictionary *_scriptletExceptions; /* site -> [call], or "*" for all */
    BOOL _trusted;                             /* the list being added may use trusted- scriptlets */
    NSUInteger _skipped;
}
/* Adds the filters of one list. Exceptions and $badfilter act across all
 * lists added, as in uBlock Origin. */
- (void)addFilterList:(NSString *)text;
/* A trusted list (uBlock Origin's own) may also use the scriptlets that can
 * do anything in a page (trusted-*, replace-node-text). */
- (void)addFilterList:(NSString *)text trusted:(BOOL)trusted;
- (NSArray *)networkRules;
- (NSArray *)cosmeticRules;
/* Scriptlets (##+js(...)) by site, for FRScriptletCallsForHost: JSON-ready. */
- (NSDictionary *)scriptletTable;
/* Filters that became rules, and filters WebKit cannot express. */
- (NSUInteger)ruleCount;
- (NSUInteger)skippedCount;
@end

/* The url-filter for a uBlock Origin network pattern (the part before the
 * options), or nil when WebKit cannot express it. */
NSString *FRURLFilterForPattern(NSString *pattern);

/* "set, a.b, 'x,y'" -> (set, a.b, x,y): a scriptlet call's name and
 * arguments, split on commas that are neither escaped nor quoted. */
NSArray *FRScriptletArguments(NSString *inner);

/* The scriptlet calls for a page of host, from a scriptletTable: those of
 * the host, its parent domains and its entity names (kat.* for kat.am),
 * less the exceptions for any of them. */
NSArray *FRScriptletCallsForHost(NSDictionary *table, NSString *host);
