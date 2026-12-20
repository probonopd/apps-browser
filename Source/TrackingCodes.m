/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TrackingCodes.h"

/* Names only ever used to follow people, never by a page to work: generic
   ones such as ref or source stay, as sites use them for themselves. */
static NSSet *trackingNames(void)
{
    static NSSet *names;

    if (!names) {
        names = [[NSSet alloc] initWithObjects:
            @"fbclid", @"gclid", @"dclid", @"gbraid", @"wbraid", @"gclsrc", @"_gl",
            @"msclkid", @"twclid", @"ttclid", @"yclid", @"igshid", @"li_fat_id",
            @"mc_eid", @"mc_cid", @"_hsenc", @"_hsmi", @"__hssc", @"__hstc", @"__hsfp",
            @"vero_id", @"vero_conv", @"mkt_tok", @"oly_anon_id", @"oly_enc_id",
            @"s_cid", @"_openstat", @"wickedid", @"srsltid", @"ref_src", nil];
    }
    return names;
}

static BOOL isTrackingName(NSString *name)
{
    name = [name lowercaseString];
    return [name hasPrefix:@"utm_"] || [trackingNames() containsObject:name];
}

NSURL *TCURLWithoutTrackingCodes(NSURL *url)
{
    NSString *s = [url absoluteString];
    NSRange q = [s rangeOfString:@"?"];
    NSRange hash = [s rangeOfString:@"#"];
    NSString *query, *head, *tail;
    NSMutableArray *kept = [NSMutableArray array];
    BOOL removed = NO;

    if (q.location == NSNotFound || (hash.location != NSNotFound && hash.location < q.location)) {
        return nil;
    }
    head = [s substringToIndex:q.location];
    if (hash.location != NSNotFound) {
        query = [s substringWithRange:NSMakeRange(NSMaxRange(q), hash.location - NSMaxRange(q))];
        tail = [s substringFromIndex:hash.location];
    } else {
        query = [s substringFromIndex:NSMaxRange(q)];
        tail = @"";
    }
    /* Taken apart and put together as written, so nothing else in the
       address changes, its encoding included. */
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSString *name = [[pair componentsSeparatedByString:@"="] objectAtIndex:0];

        if (isTrackingName([name stringByRemovingPercentEncoding] ?: name)) {
            removed = YES;
        } else {
            [kept addObject:pair];
        }
    }
    if (!removed) {
        return nil;
    }
    if ([kept count]) {
        head = [head stringByAppendingFormat:@"?%@", [kept componentsJoinedByString:@"&"]];
    }
    return [NSURL URLWithString:[head stringByAppendingString:tail]];
}
