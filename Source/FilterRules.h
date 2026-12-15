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
    NSUInteger _skipped;
}
/* Adds the filters of one list. Exceptions and $badfilter act across all
 * lists added, as in uBlock Origin. */
- (void)addFilterList:(NSString *)text;
- (NSArray *)networkRules;
- (NSArray *)cosmeticRules;
/* Filters that became rules, and filters WebKit cannot express. */
- (NSUInteger)ruleCount;
- (NSUInteger)skippedCount;
@end

/* The url-filter for a uBlock Origin network pattern (the part before the
 * options), or nil when WebKit cannot express it. */
NSString *FRURLFilterForPattern(NSString *pattern);
