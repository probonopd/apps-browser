/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SiteIcons.h"

/* host -> NSImage, or NSNull for a host without an icon on disk either:
   menus ask for the same hosts again and again. */
static NSMutableDictionary *sIcons;

static NSString *iconDirectory(void)
{
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES)
                           objectAtIndex:0];
    return [[caches stringByAppendingPathComponent:@"Browser"]
               stringByAppendingPathComponent:@"SiteIcons"];
}

/* A host name is safe as a file name once it has no path separators;
   names that are not plain are not kept. */
static NSString *pathForHost(NSString *host)
{
    if (![host length] || [host rangeOfString:@"/"].location != NSNotFound
        || [host hasPrefix:@"."]) {
        return nil;
    }
    return [[iconDirectory() stringByAppendingPathComponent:[host lowercaseString]]
               stringByAppendingPathExtension:@"png"];
}

static NSString *hostOf(NSString *url)
{
    return url ? [[NSURL URLWithString:url] host] : nil;
}

void SIStoreIcon(NSImage *image, NSString *url)
{
    NSString *host = hostOf(url), *path = pathForHost(host);
    NSBitmapImageRep *rep = nil;
    NSData *png;
    NSEnumerator *e;
    id r;

    if (!image || !path) {
        return;
    }
    e = [[image representations] objectEnumerator];
    while ((r = [e nextObject]) && !rep) {
        if ([r isKindOfClass:[NSBitmapImageRep class]]) {
            rep = r;
        }
    }
    png = [rep representationUsingType:NSPNGFileType properties:nil];
    if (!png) {
        return;
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:iconDirectory()
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    [png writeToFile:path atomically:YES];
    if (!sIcons) {
        sIcons = [[NSMutableDictionary alloc] init];
    }
    [sIcons removeObjectForKey:[host lowercaseString]];
}

NSImage *SIIconForURL(NSString *url)
{
    NSString *host = [hostOf(url) lowercaseString], *path = pathForHost(host);
    id icon;

    if (!path) {
        return nil;
    }
    if (!sIcons) {
        sIcons = [[NSMutableDictionary alloc] init];
    }
    icon = [sIcons objectForKey:host];
    if (!icon) {
        NSImage *image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
        [image setSize:NSMakeSize(16, 16)];
        icon = image ? (id)image : (id)[NSNull null];
        [sIcons setObject:icon forKey:host];
    }
    return icon == [NSNull null] ? nil : icon;
}
