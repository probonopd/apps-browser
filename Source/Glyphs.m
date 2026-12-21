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

/* A padlock: a body with a shackle over it, swung open to the right when
   open. */
static void BGDrawLock(NSRect r, BOOL open)
{
    CGFloat w = NSWidth(r) * 0.7, bodyH = NSHeight(r) * 0.48;
    NSRect body = NSMakeRect(floor(NSMidX(r) - w / 2), NSMinY(r), w, bodyH);
    CGFloat sw = w * 0.62, shackleBottom = NSMaxY(body) - 0.5;
    CGFloat sx = open ? NSMaxX(body) - sw * 0.35 : NSMidX(body) - sw / 2;
    NSBezierPath *shackle = [NSBezierPath bezierPath];

    [[NSBezierPath bezierPathWithRoundedRect:body xRadius:1.5 yRadius:1.5] fill];
    [shackle moveToPoint:NSMakePoint(sx, open ? shackleBottom + NSHeight(r) * 0.12 : shackleBottom)];
    [shackle appendBezierPathWithArcWithCenter:NSMakePoint(sx + sw / 2, NSMaxY(r) - sw / 2 - 0.8)
                                        radius:sw / 2 startAngle:180.0 endAngle:0.0 clockwise:YES];
    [shackle lineToPoint:NSMakePoint(sx + sw, shackleBottom)];
    [shackle setLineWidth:1.6];
    [shackle stroke];
}

NSImage *BGGlyphImage(BGGlyph glyph, CGFloat side)
{
    return BGGlyphImageInColor(glyph, side, nil);
}

NSImage *BGGlyphImageInColor(BGGlyph glyph, CGFloat side, NSColor *color)
{
    static NSMutableDictionary *cache = nil;
    NSString *key;
    NSImage *image;
    NSRect r = NSMakeRect(0, 0, side, side);

    /* The theme's own text color, so the glyphs stay visible on its dark
       buttons as well as its light ones. Resolved here, and part of the
       cache key, because the image keeps the color it was drawn with. */
    if (!color) {
        color = [NSColor controlTextColor];
    }
    /* A system color such as controlTextColor is named: its description
       stays "System controlTextColor" when the theme changes what it
       resolves to. Key the cache, and draw, with the RGB it has now, so a
       switch between Light and Dark gets glyphs in the new color. */
    {
        NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
        if (rgb) {
            color = rgb;
        }
    }
    key = [NSString stringWithFormat:@"%d-%g-%@", (int)glyph, side,
                                     [color description]];
    image = [cache objectForKey:key];

    if (image) {
        return image;
    }
    if (!cache) {
        cache = [[NSMutableDictionary alloc] init];
    }
    image = [[[NSImage alloc] initWithSize:r.size] autorelease];
    [image lockFocus];
    [color set];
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
    case BGLock:
    case BGLockOpen:
        BGDrawLock(NSInsetRect(r, 1.0, 0.5), glyph == BGLockOpen);
        break;
    }
    [image unlockFocus];
    [cache setObject:image forKey:key];
    return image;
}
