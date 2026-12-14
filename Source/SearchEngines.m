/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SearchEngines.h"

NSString *const SEEngineDidChangeNotification = @"SEEngineDidChangeNotification";

static NSString *const kEngineKey = @"SearchEngine";
/* Engines that do not build a profile of the user come first, the one that
   needs no account or consent banner as the default. */
static NSString *const kDefaultEngine = @"DuckDuckGo";

static const struct {
    NSString *name;
    NSString *format;   /* %@ is the encoded terms */
} kEngines[] = {
    { @"DuckDuckGo",   @"https://duckduckgo.com/?q=%@" },
    { @"Startpage",    @"https://www.startpage.com/do/search?q=%@" },
    { @"Brave Search", @"https://search.brave.com/search?q=%@" },
    { @"Ecosia",       @"https://www.ecosia.org/search?q=%@" },
    { @"Qwant",        @"https://www.qwant.com/?q=%@" },
    { @"Wikipedia",    @"https://en.wikipedia.org/w/index.php?search=%@" },
    { @"Google",       @"https://www.google.com/search?q=%@" },
    { @"Bing",         @"https://www.bing.com/search?q=%@" },
};

static NSString *formatFor(NSString *name)
{
    for (size_t i = 0; i < sizeof(kEngines) / sizeof(kEngines[0]); i++) {
        if ([kEngines[i].name isEqualToString:name]) {
            return kEngines[i].format;
        }
    }
    return nil;
}

NSArray *SEEngineNames(void)
{
    NSMutableArray *names = [NSMutableArray array];

    for (size_t i = 0; i < sizeof(kEngines) / sizeof(kEngines[0]); i++) {
        [names addObject:kEngines[i].name];
    }
    return names;
}

NSString *SECurrentEngineName(void)
{
    NSString *name = [[NSUserDefaults standardUserDefaults] stringForKey:kEngineKey];

    /* An engine this version no longer offers is not one to search with. */
    if (!formatFor(name)) {
        return kDefaultEngine;
    }
    return name;
}

void SESetCurrentEngineName(NSString *name)
{
    NSCAssert(formatFor(name), @"unknown search engine");
    [[NSUserDefaults standardUserDefaults] setObject:name forKey:kEngineKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:SEEngineDidChangeNotification
                                                        object:nil];
}

NSString *SEURLForTerms(NSString *terms)
{
    /* A query's own separators must not end the search terms early. */
    NSMutableCharacterSet *allowed = [[[NSCharacterSet URLQueryAllowedCharacterSet]
                                          mutableCopy] autorelease];

    [allowed removeCharactersInString:@"&+=#"];
    return [NSString stringWithFormat:formatFor(SECurrentEngineName()),
               [terms stringByAddingPercentEncodingWithAllowedCharacters:allowed]];
}
