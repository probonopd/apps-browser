/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "WebInspector.h"
#import "URLFetch.h"
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static NSString *inspectorAddress = nil;

/* Every web app is a Browser process with an inspector server of its own,
 * so no fixed port would do. */
static unsigned short WIFreePort(void)
{
    struct sockaddr_in addr;
    socklen_t len = sizeof(addr);
    int fd = socket(AF_INET, SOCK_STREAM, 0);

    if (fd < 0) {
        NSLog(@"Browser: can't create a socket: %s", strerror(errno));
        exit(1);
    }
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0
        || getsockname(fd, (struct sockaddr *)&addr, &len) != 0) {
        NSLog(@"Browser: can't find a free port: %s", strerror(errno));
        exit(1);
    }
    close(fd);
    return ntohs(addr.sin_port);
}

void WIStartInspectorServer(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    /* Loopback only: the inspector can read every open page, cookies
       included. */
    inspectorAddress = [[NSString alloc] initWithFormat:@"127.0.0.1:%u", WIFreePort()];
    if (setenv("WEBKIT_INSPECTOR_HTTP_SERVER", [inspectorAddress UTF8String], 1) != 0) {
        NSLog(@"Browser: can't set WEBKIT_INSPECTOR_HTTP_SERVER: %s", strerror(errno));
        exit(1);
    }
    [pool release];
}

static NSString *WIListURL(void)
{
    return [NSString stringWithFormat:@"http://%@/", inspectorAddress];
}

BOOL WIIsInspectorURL(NSString *url)
{
    return [url hasPrefix:WIListURL()];
}

/* The list page writes names and addresses as they are, with no escaping. */
static NSString *WILookUp(NSString *list, NSString *url, NSString *title)
{
    NSRegularExpression *row = [NSRegularExpression
        regularExpressionWithPattern:@"<div class=\"targetname\">(.*?)</div>"
                                     @"<div class=\"targeturl\">(.*?)</div>"
                                     @"(?:(?!</tr>).)*?(/socket/[0-9]+/[0-9]+/WebPage)"
                             options:NSRegularExpressionDotMatchesLineSeparators
                               error:NULL];
    NSMutableArray *sameURL = [NSMutableArray array];
    NSMutableArray *sameTitle = [NSMutableArray array];
    NSArray *chosen;

    for (NSTextCheckingResult *m in [row matchesInString:list options:0
                                                    range:NSMakeRange(0, [list length])]) {
        NSString *socket = [list substringWithRange:[m rangeAtIndex:3]];
        if (![[list substringWithRange:[m rangeAtIndex:2]] isEqualToString:url]) {
            continue;
        }
        [sameURL addObject:socket];
        if ([[list substringWithRange:[m rangeAtIndex:1]] isEqualToString:title]) {
            [sameTitle addObject:socket];
        }
    }
    /* Tabs showing the same page can only be told apart by the user. */
    chosen = [sameURL count] == 1 ? sameURL : sameTitle;
    if ([chosen count] == 1) {
        return [NSString stringWithFormat:@"http://%@/Main.html?ws=%@%@",
                   inspectorAddress, inspectorAddress, [chosen objectAtIndex:0]];
    }
    return [sameURL count] > 0 ? WIListURL() : nil;
}

@interface WIInspectorLookup : NSObject
{
    NSString *_url, *_title;
    id _target;
    SEL _action;
}
@end

@implementation WIInspectorLookup

- (id)initWithURL:(NSString *)url title:(NSString *)title target:(id)target action:(SEL)action
{
    if ((self = [super init])) {
        _url = [url copy];
        _title = [title copy];
        _target = [target retain];
        _action = action;
    }
    return self;
}

- (void)dealloc
{
    [_url release];
    [_title release];
    [_target release];
    [super dealloc];
}

/* On a thread of its own: the server answers from the main thread. */
- (void)run
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSData *data = UFDataAtURL([NSURL URLWithString:WIListURL()]);
    NSString *list = data ? [[[NSString alloc] initWithData:data
                                                   encoding:NSUTF8StringEncoding] autorelease]
                          : nil;
    NSString *found = nil;

    if (!list) {
        NSLog(@"Browser: no answer from the inspector server at %@", WIListURL());
    } else {
        found = WILookUp(list, _url, _title);
    }
    [_target performSelectorOnMainThread:_action withObject:found waitUntilDone:NO];
    [pool release];
}

@end

void WIFindInspector(NSString *url, NSString *title, id target, SEL action)
{
    WIInspectorLookup *lookup = [[WIInspectorLookup alloc] initWithURL:url title:title
                                                               target:target action:action];

    [NSThread detachNewThreadSelector:@selector(run) toTarget:lookup withObject:nil];
    [lookup release];
}
