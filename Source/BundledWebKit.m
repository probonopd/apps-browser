/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BundledWebKit.h"
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef BROWSER_BUNDLED_WEBKIT

static void BWKSetEnv(const char *name, NSString *value)
{
    if (setenv(name, [value fileSystemRepresentation], 1) != 0) {
        NSLog(@"Browser: can't set %s: %s", name, strerror(errno));
        exit(1);
    }
}

void BWKPrepareBundledWebKit(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *resources = [[NSBundle mainBundle] resourcePath];
    NSString *webkit = [resources stringByAppendingPathComponent:@"WebKit"];
    NSString *libs = [webkit stringByAppendingPathComponent:@"Libraries"];
    NSString *helpers = [libs stringByAppendingPathComponent:@"wpe-webkit-2.0"];
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,
                            NSUserDomainMask, YES) lastObject];
    NSString *registry = [[caches stringByAppendingPathComponent:@"Browser"]
                             stringByAppendingPathComponent:@"gstreamer-1.0"];
    const char *oldPath = getenv("LD_LIBRARY_PATH");

    if (![fm isExecutableFileAtPath:[helpers stringByAppendingPathComponent:@"WPEWebProcess"]]) {
        NSLog(@"Browser: the bundled WebKit is missing from %@", webkit);
        exit(1);
    }

    /* The program finds the libraries through its DT_RPATH, but the helper
       processes WebKit starts have none. */
    BWKSetEnv("LD_LIBRARY_PATH", oldPath && *oldPath
                  ? [NSString stringWithFormat:@"%@:%s", libs, oldPath] : libs);
    BWKSetEnv("WEBKIT_INJECTED_BUNDLE_PATH",
              [helpers stringByAppendingPathComponent:@"injected-bundle"]);
    BWKSetEnv("WEBKIT_INSPECTOR_RESOURCES_PATH",
              [webkit stringByAppendingPathComponent:@"Application Support/wpe-webkit-2.0"]);
    /* GIO and GStreamer would otherwise load modules built for other
       versions of themselves from /usr/lib. */
    BWKSetEnv("GIO_MODULE_DIR", [libs stringByAppendingPathComponent:@"gio/modules"]);
    BWKSetEnv("GST_PLUGIN_SYSTEM_PATH_1_0",
              [libs stringByAppendingPathComponent:@"gstreamer-1.0"]);
    BWKSetEnv("GST_PLUGIN_SCANNER_1_0",
              [webkit stringByAppendingPathComponent:@"Libexec/gst-plugin-scanner"]);
    /* A registry of its own: the default one is shared with any GStreamer
       installed in the system, which has other plug-ins. */
    if (![fm createDirectoryAtPath:registry withIntermediateDirectories:YES
                        attributes:nil error:NULL]) {
        NSLog(@"Browser: can't create %@", registry);
        exit(1);
    }
    BWKSetEnv("GST_REGISTRY_1_0", [registry stringByAppendingPathComponent:@"registry.bin"]);

    /* The bundled libWPEWebKit starts its helper processes from a path
       relative to Resources (WebKitBundle/fetch-webkit.sh). Nothing in
       Browser resolves paths against the working directory: only absolute
       paths on the command line are files. */
    if (chdir([resources fileSystemRepresentation]) != 0) {
        NSLog(@"Browser: can't change to %@: %s", resources, strerror(errno));
        exit(1);
    }
    [pool release];
}

BOOL BWKLinkBundledWebKit(NSString *browser, NSString *path)
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *from = [browser stringByAppendingPathComponent:@"Resources/WebKit"];
    NSString *link = [path stringByAppendingPathComponent:@"Resources/WebKit"];
    NSString *current = [fm pathContentOfSymbolicLinkAtPath:link];

    if ([current isEqualToString:from]) {
        return YES;
    }
    if (current && ![fm removeFileAtPath:link handler:nil]) {
        NSLog(@"Browser: can't replace %@", link);
        return NO;
    }
    if (![fm createSymbolicLinkAtPath:link pathContent:from]) {
        NSLog(@"Browser: can't link %@ to %@", link, from);
        return NO;
    }
    return YES;
}

#else

void BWKPrepareBundledWebKit(void)
{
}

BOOL BWKLinkBundledWebKit(NSString *browser, NSString *path)
{
    (void)browser;
    (void)path;
    return YES;
}

#endif
