/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/TrackingCodes.m"

static NSString *stripped(NSString *s)
{
    return [TCURLWithoutTrackingCodes([NSURL URLWithString:s]) absoluteString];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    PASS(stripped(@"https://example.org/a") == nil, "no query: nothing to remove");
    PASS(stripped(@"https://example.org/a?id=3&ref=x") == nil, "own parameters stay");
    PASS_EQUAL(stripped(@"https://example.org/a?utm_source=news&utm_medium=mail"),
               @"https://example.org/a", "only tracking codes: the query goes");
    PASS_EQUAL(stripped(@"https://example.org/a?id=3&fbclid=abc&page=2"),
               @"https://example.org/a?id=3&page=2", "the rest stays, in order");
    PASS_EQUAL(stripped(@"https://example.org/a?GCLID=1&q=caf%C3%A9#top"),
               @"https://example.org/a?q=caf%C3%A9#top", "case, encoding and fragment kept");
    PASS(stripped(@"https://example.org/a#x?utm_source=1") == nil,
         "a question mark in the fragment is not a query");
    PASS_EQUAL(stripped(@"https://example.org/?utm_campaign=x&utm_term="),
               @"https://example.org/", "empty values count too");
    [pool release];
    return 0;
}
