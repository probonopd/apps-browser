/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/SponsorSegments.m"

static NSData *json(NSString *s)
{
    return [s dataUsingEncoding:NSUTF8StringEncoding];
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *answer =
        @"[{\"videoID\":\"other123456\",\"segments\":[{\"category\":\"sponsor\",\"actionType\":\"skip\","
        @"\"segment\":[1,2],\"UUID\":\"o\"}]},"
        @"{\"videoID\":\"aQp-iM0bCs4\",\"segments\":["
        @"{\"category\":\"sponsor\",\"actionType\":\"skip\",\"segment\":[0,31.861],\"UUID\":\"a\"},"
        @"{\"category\":\"selfpromo\",\"actionType\":\"skip\",\"segment\":[100,110],\"UUID\":\"b\"},"
        @"{\"category\":\"sponsor\",\"actionType\":\"mute\",\"segment\":[200,210],\"UUID\":\"c\"}]}]";
    NSArray *found;
    NSDictionary *s;

    found = SSSegmentsFromAnswer(json(answer), @"aQp-iM0bCs4", [NSArray arrayWithObject:@"sponsor"]);
    PASS([found count] == 1, "only the video's own segments, of the chosen kinds, to skip");
    s = [found lastObject];
    PASS([[s objectForKey:@"start"] doubleValue] == 0.0 && [[s objectForKey:@"end"] doubleValue] == 31.861,
         "start and end in seconds");
    PASS_EQUAL([s objectForKey:@"uuid"], @"a", "the segment's identity, to skip it once");
    PASS_EQUAL([s objectForKey:@"label"], @"Sponsors", "the kind's title, to show what was skipped");

    found = SSSegmentsFromAnswer(json(answer), @"aQp-iM0bCs4",
                                 [NSArray arrayWithObjects:@"sponsor", @"selfpromo", nil]);
    PASS([found count] == 2, "further kinds when chosen");
    PASS([SSSegmentsFromAnswer(json(answer), @"nothere0000", [NSArray arrayWithObject:@"sponsor"]) count] == 0,
         "a video without segments has none");
    PASS([SSSegmentsFromAnswer(json(@"Not Found"), @"aQp-iM0bCs4", [NSArray arrayWithObject:@"sponsor"]) count] == 0,
         "an answer that is not JSON gives none");
    PASS([SSSegmentsFromAnswer(nil, @"aQp-iM0bCs4", [NSArray arrayWithObject:@"sponsor"]) count] == 0,
         "no answer gives none");

    PASS(SSSkipsCategory(@"sponsor") && !SSSkipsCategory(@"selfpromo"),
         "only sponsors are skipped until more are chosen");
    [pool release];
    return 0;
}
