/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Where searches go: from the address field, the search field and a page's
 * context menu. Chosen in Preferences, kept in the SearchEngine default. */
#import <Foundation/Foundation.h>

/* Posted when another engine is chosen, so search fields name it. */
extern NSString *const SEEngineDidChangeNotification;

/* The engines to choose from, by name, in menu order. */
NSArray *SEEngineNames(void);
NSString *SECurrentEngineName(void);
void SESetCurrentEngineName(NSString *name);
/* The chosen engine's results page for terms. */
NSString *SEURLForTerms(NSString *terms);
