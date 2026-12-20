/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "URLFetch.h"

NSData *UFDataAtURL(NSURL *url)
{
    NSURLResponse *response = nil;
    NSData *data;

    if (!url) {
        return nil;
    }
    if ([url isFileURL]) {
        return [NSData dataWithContentsOfFile:[url path]];
    }
    data = [NSURLConnection sendSynchronousRequest:[NSURLRequest requestWithURL:url]
                                 returningResponse:&response error:NULL];
    if ([response isKindOfClass:[NSHTTPURLResponse class]]
        && [(NSHTTPURLResponse *)response statusCode] != 200) {
        return nil;
    }
    return data;
}
