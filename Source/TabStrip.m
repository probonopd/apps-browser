/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TabStrip.h"
#import "BrowserWindowController.h"
#import "BrowserTab.h"
#import <GNUstepGUI/GSTheme.h>
#import "Glyphs.h"
#import "AppearanceMetrics.h"

/* GSTheme draws the tab fills with this; it is not in its public header. */
@interface GSTheme (TabStripFill)
- (void)drawTabFillInRect:(NSRect)rect forPart:(GSTabPart)part type:(NSTabViewType)type;
@end

static const NSTabViewType kType = NSTopTabsBezelBorder;
/* Like Chrome: tabs share the width up to this, then get narrower. */
static const CGFloat kMaxTabWidth = 200.0;
static const CGFloat kCloseSize = 12.0;
static const CGFloat kPadding = 3.0;
static const CGFloat kIconSize = 16.0;
static const CGFloat kCaptureDot = 8.0;

@implementation TabStrip

+ (CGFloat)height
{
    return [[GSTheme theme] tabHeightForType:kType];
}

- (id)initWithFrame:(NSRect)frame tabView:(NSTabView *)tabView
         controller:(BrowserWindowController *)controller
{
    if ((self = [super initWithFrame:frame])) {
        _tabView = [tabView retain];
        _controller = controller;
        _pressedClose = -1;
        _hoverClose = -1;
        _closeTracking = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void)dealloc
{
    [_closeTracking release];
    [_tabView release];
    [super dealloc];
}

/* As in NSTabView, which the theme's tab images are drawn for. */
- (BOOL)isFlipped
{
    return YES;
}

- (NSImage *)part:(GSTabPart)part
{
    return [[GSTheme theme] imageForTabPart:part type:kType];
}

/* Where tab i's label and button go: between its edge images. */
- (NSRect)tabRect:(NSInteger)i
{
    NSInteger count = [_tabView numberOfTabViewItems];
    CGFloat left = [[self part:GSTabSelectedLeft] size].width;
    CGFloat junction = [[self part:GSTabUnSelectedJunction] size].width;
    CGFloat right = [[self part:GSTabSelectedRight] size].width;
    CGFloat room = NSWidth([self bounds]) - left - right - junction * (count - 1)
                   - METRICS_BEVEL_BUTTON_WIDTH;
    CGFloat width = floor(MIN(kMaxTabWidth, room / MAX(count, 1)));

    return NSMakeRect(left + i * (width + junction), 0, width, NSHeight([self bounds]));
}

/* New Tab, at the right end of the row, as in Safari. */
- (NSRect)plusRect
{
    NSRect b = [self bounds];

    return NSMakeRect(NSMaxX(b) - METRICS_BEVEL_BUTTON_WIDTH, 0,
                      METRICS_BEVEL_BUTTON_WIDTH, NSHeight(b));
}

- (NSRect)closeRect:(NSInteger)i
{
    NSRect t = [self tabRect:i];

    return NSMakeRect(NSMaxX(t) - kPadding - kCloseSize,
                      floor(NSMidY(t) - kCloseSize / 2.0), kCloseSize, kCloseSize);
}

- (NSInteger)tabAtPoint:(NSPoint)p
{
    NSInteger i, count = [_tabView numberOfTabViewItems];

    for (i = 0; i < count; i++) {
        NSRect t = [self tabRect:i];
        if (p.x >= NSMinX(t) && p.x < NSMaxX(t)) {
            return i;
        }
    }
    return -1;
}

/* Filled when the pointer is on it, so it shows it would close the tab;
   darker while held down. */
- (void)drawCloseButton:(NSRect)r hover:(BOOL)hover pressed:(BOOL)pressed
{
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 0.5, 0.5)];
    NSBezierPath *x = [NSBezierPath bezierPath];
    NSRect cross = NSInsetRect(r, 3.5, 3.5);
    NSColor *ink = [NSColor colorWithCalibratedWhite:0.35 alpha:1.0];

    if (pressed || hover) {
        [[NSColor colorWithCalibratedWhite:pressed ? 0.25 : 0.55 alpha:1.0] set];
        [circle fill];
        ink = [NSColor whiteColor];
    } else {
        [ink set];
        [circle setLineWidth:1.0];
        [circle stroke];
    }
    [x moveToPoint:NSMakePoint(NSMinX(cross), NSMinY(cross))];
    [x lineToPoint:NSMakePoint(NSMaxX(cross), NSMaxY(cross))];
    [x moveToPoint:NSMakePoint(NSMaxX(cross), NSMinY(cross))];
    [x lineToPoint:NSMakePoint(NSMinX(cross), NSMaxY(cross))];
    [x setLineWidth:1.5];
    [ink set];
    [x stroke];
}

- (void)drawLabel:(NSString *)label icon:(NSImage *)icon
          capture:(WebMediaCaptureState)capture inRect:(NSRect)r
{
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    NSDictionary *attrs;
    NSRect text;
    NSSize size;

    [style setLineBreakMode:NSLineBreakByTruncatingTail];
    attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                 [NSFont systemFontOfSize:11.0], NSFontAttributeName,
                 [NSColor controlTextColor], NSForegroundColorAttributeName,
                 style, NSParagraphStyleAttributeName, nil];
    size = [label sizeWithAttributes:attrs];
    text = NSMakeRect(NSMinX(r) + kPadding, floor(NSMidY(r) - size.height / 2.0),
                      NSWidth(r) - 3.0 * kPadding - kCloseSize, size.height);
    /* The site's icon first, as people find a tab by it before reading. */
    if (icon) {
        NSRect box = NSMakeRect(NSMinX(text), floor(NSMidY(r) - kIconSize / 2.0), kIconSize, kIconSize);
        [icon drawInRect:box fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0
          respectFlipped:YES hints:nil];
        text.origin.x += kIconSize + kPadding;
        text.size.width -= kIconSize + kPadding;
    }
    /* A page using the camera or microphone is found among many tabs by a
       recording dot; gray while the page has paused it. */
    if (capture != WebMediaCaptureNone) {
        NSRect dot = NSMakeRect(NSMinX(text), floor(NSMidY(r) - kCaptureDot / 2.0),
                                kCaptureDot, kCaptureDot);
        [(capture == WebMediaCaptureActive
              ? [NSColor colorWithCalibratedRed:0.85 green:0.1 blue:0.1 alpha:1.0]
              : [NSColor grayColor]) set];
        [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
        text.origin.x += kCaptureDot + kPadding;
        text.size.width -= kCaptureDot + kPadding;
    }
    [label drawInRect:text withAttributes:attrs];
}

- (void)drawPart:(GSTabPart)part atX:(CGFloat)x
{
    NSImage *image = [self part:part];

    [image drawInRect:NSMakeRect(x, 0, [image size].width, [image size].height)
             fromRect:NSZeroRect
            operation:NSCompositeSourceOver
             fraction:1.0
       respectFlipped:YES
                hints:nil];
}

/* One tracking rect per X, made again when the tabs move. */
- (void)updateCloseTracking
{
    NSInteger i, count = [_tabView numberOfTabViewItems];
    NSSize layout = NSMakeSize(count, NSWidth([self tabRect:0]));

    if ([self window] == nil || NSEqualSizes(layout, _trackedLayout)) {
        return;
    }
    for (NSNumber *tag in _closeTracking) {
        [self removeTrackingRect:[tag integerValue]];
    }
    [_closeTracking removeAllObjects];
    for (i = 0; i < count; i++) {
        [_closeTracking addObject:[NSNumber numberWithInteger:
            [self addTrackingRect:[self closeRect:i] owner:self
                         userData:(void *)(intptr_t)i assumeInside:NO]]];
    }
    _trackedLayout = layout;
    _hoverClose = -1;
}

- (void)mouseEntered:(NSEvent *)e
{
    _hoverClose = (NSInteger)(intptr_t)[e userData];
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)e
{
    if (_hoverClose == (NSInteger)(intptr_t)[e userData]) {
        _hoverClose = -1;
        [self setNeedsDisplay:YES];
    }
}

- (void)drawRect:(NSRect)dirty
{
    [self updateCloseTracking];
    [self drawTabsInRect:dirty];
}

- (void)drawTabsInRect:(NSRect)dirty
{
    GSTheme *theme = [GSTheme theme];
    NSInteger i, count = [_tabView numberOfTabViewItems];
    NSTabViewItem *selected = [_tabView selectedTabViewItem];
    CGFloat end = 0;

    (void)dirty;
    for (i = 0; i < count; i++) {
        NSTabViewItem *item = [_tabView tabViewItemAtIndex:i];
        BOOL on = item == selected;
        BOOL previousOn = i > 0 && [_tabView tabViewItemAtIndex:i - 1] == selected;
        NSRect r = [self tabRect:i];

        if (i == 0) {
            [self drawPart:on ? GSTabSelectedLeft : GSTabUnSelectedLeft
                       atX:NSMinX(r) - [[self part:GSTabSelectedLeft] size].width];
        } else {
            GSTabPart junction = on ? GSTabUnSelectedToSelectedJunction
                               : previousOn ? GSTabSelectedToUnSelectedJunction
                               : GSTabUnSelectedJunction;
            [self drawPart:junction atX:NSMinX(r) - [[self part:junction] size].width];
        }
        [theme drawTabFillInRect:r forPart:on ? GSTabSelectedFill : GSTabUnSelectedFill
                            type:kType];
        [self drawLabel:[item label] icon:[(BrowserTab *)[item identifier] icon]
                capture:[(BrowserTab *)[item identifier] captureState] inRect:r];
        [self drawCloseButton:[self closeRect:i]
                        hover:i == _hoverClose && _pressedClose < 0
                      pressed:i == _pressedClose && _closeArmed];
        if (i == count - 1) {
            [self drawPart:on ? GSTabSelectedRight : GSTabUnSelectedRight atX:NSMaxX(r)];
            end = NSMaxX(r) + [[self part:GSTabSelectedRight] size].width;
        }
    }
    if (end < NSMaxX([self bounds])) {
        [theme drawTabFillInRect:NSMakeRect(end, 0, NSMaxX([self bounds]) - end,
                                            NSHeight([self bounds]))
                         forPart:GSTabBackgroundFill
                            type:kType];
    }
    {
        NSRect p = [self plusRect];
        CGFloat side = METRICS_BEVEL_ICON_SIDE;
        [BGGlyphImage(BGPlus, side) drawInRect:NSMakeRect(floor(NSMidX(p) - side / 2.0),
                                                          floor(NSMidY(p) - side / 2.0), side, side)
                                      fromRect:NSZeroRect
                                     operation:NSCompositeSourceOver
                                      fraction:1.0
                                respectFlipped:YES
                                         hints:nil];
    }
}

- (BrowserTab *)tabAt:(NSInteger)i
{
    return (BrowserTab *)[[_tabView tabViewItemAtIndex:i] identifier];
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    NSInteger i = [self tabAtPoint:p];

    if (NSPointInRect(p, [self plusRect])) {
        [_controller newTab:self];
        return;
    }
    if (i < 0) {
        return;
    }
    if (NSPointInRect(p, [self closeRect:i])) {
        _pressedClose = i;
        _closeArmed = YES;
        [self setNeedsDisplay:YES];
        return;
    }
    [_tabView selectTabViewItemAtIndex:i];
}

- (void)mouseDragged:(NSEvent *)e
{
    BOOL inside;

    if (_pressedClose < 0) {
        return;
    }
    inside = NSPointInRect([self convertPoint:[e locationInWindow] fromView:nil],
                           [self closeRect:_pressedClose]);
    if (inside != _closeArmed) {
        _closeArmed = inside;
        [self setNeedsDisplay:YES];
    }
}

- (void)mouseUp:(NSEvent *)e
{
    NSInteger i = _pressedClose;
    BOOL close = _closeArmed;

    (void)e;
    _pressedClose = -1;
    _closeArmed = NO;
    [self setNeedsDisplay:YES];
    if (i >= 0 && close && i < [_tabView numberOfTabViewItems]) {
        [_controller closeBrowserTab:[self tabAt:i]];
    }
}

/* A middle click closes a tab, and on the strip beside the tabs opens a
 * new one, as in other browsers. */
- (void)otherMouseUp:(NSEvent *)e
{
    NSInteger i = [self tabAtPoint:[self convertPoint:[e locationInWindow] fromView:nil]];

    if ([e buttonNumber] != 2) {
        return;
    }
    if (i >= 0) {
        [_controller closeBrowserTab:[self tabAt:i]];
    } else {
        [_controller newTab:nil];
    }
}

@end
