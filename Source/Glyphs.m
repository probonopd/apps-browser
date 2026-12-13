/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Glyphs.h"
#include <math.h>

static void BGDrawArrow(NSRect r, BOOL left)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat tip = left ? NSMinX(r) : NSMaxX(r), back = left ? NSMaxX(r) : NSMinX(r);

    /* A solid triangle, a little narrower than high. */
    [p moveToPoint:NSMakePoint(tip, NSMidY(r))];
    [p lineToPoint:NSMakePoint(back, NSMaxY(r))];
    [p lineToPoint:NSMakePoint(back, NSMinY(r))];
    [p closePath];
    [p fill];
}

static void BGDrawReload(NSRect r)
{
    NSPoint c = NSMakePoint(NSMidX(r), NSMidY(r));
    CGFloat radius = NSWidth(r) / 2.0 - 1.0;
    NSBezierPath *arc = [NSBezierPath bezierPath];
    NSBezierPath *head = [NSBezierPath bezierPath];
    CGFloat end = 60.0 * M_PI / 180.0;
    NSPoint e = NSMakePoint(c.x + radius * cos(end), c.y + radius * sin(end));
    CGFloat h = NSWidth(r) * 0.32;

    /* Most of a circle, open at the top right, with the arrowhead where it
       ends, pointing on round. */
    [arc appendBezierPathWithArcWithCenter:c radius:radius startAngle:90.0 endAngle:60.0 clockwise:NO];
    [arc setLineWidth:1.6];
    [arc stroke];
    [head moveToPoint:NSMakePoint(e.x + h * 0.6, e.y + h * 0.5)];
    [head lineToPoint:NSMakePoint(e.x - h * 0.7, e.y + h * 0.55)];
    [head lineToPoint:NSMakePoint(e.x + h * 0.15, e.y - h * 0.75)];
    [head closePath];
    [head fill];
}

static void BGDrawCross(NSRect r, CGFloat width)
{
    NSBezierPath *p = [NSBezierPath bezierPath];

    [p moveToPoint:NSMakePoint(NSMinX(r), NSMinY(r))];
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r))];
    [p moveToPoint:NSMakePoint(NSMaxX(r), NSMinY(r))];
    [p lineToPoint:NSMakePoint(NSMinX(r), NSMaxY(r))];
    [p setLineWidth:width];
    [p setLineCapStyle:NSRoundLineCapStyle];
    [p stroke];
}

static void BGDrawPlus(NSRect r)
{
    NSBezierPath *p = [NSBezierPath bezierPath];

    [p moveToPoint:NSMakePoint(NSMidX(r), NSMinY(r))];
    [p lineToPoint:NSMakePoint(NSMidX(r), NSMaxY(r))];
    [p moveToPoint:NSMakePoint(NSMinX(r), NSMidY(r))];
    [p lineToPoint:NSMakePoint(NSMaxX(r), NSMidY(r))];
    [p setLineWidth:1.6];
    [p stroke];
}

NSImage *BGGlyphImage(BGGlyph glyph, CGFloat side)
{
    static NSMutableDictionary *cache = nil;
    NSString *key = [NSString stringWithFormat:@"%d-%g", (int)glyph, side];
    NSImage *image = [cache objectForKey:key];
    NSRect r = NSMakeRect(0, 0, side, side);

    if (image) {
        return image;
    }
    if (!cache) {
        cache = [[NSMutableDictionary alloc] init];
    }
    image = [[[NSImage alloc] initWithSize:r.size] autorelease];
    [image lockFocus];
    [[NSColor colorWithCalibratedWhite:0.25 alpha:1.0] set];
    switch (glyph) {
    case BGBack:
        BGDrawArrow(NSInsetRect(r, side * 0.2, side * 0.12), YES);
        break;
    case BGForward:
        BGDrawArrow(NSInsetRect(r, side * 0.2, side * 0.12), NO);
        break;
    case BGReload:
        BGDrawReload(NSInsetRect(r, 1.0, 1.0));
        break;
    case BGStop:
        BGDrawCross(NSInsetRect(r, side * 0.22, side * 0.22), 1.8);
        break;
    case BGPlus:
        BGDrawPlus(NSInsetRect(r, side * 0.18, side * 0.18));
        break;
    }
    [image unlockFocus];
    [cache setObject:image forKey:key];
    return image;
}
