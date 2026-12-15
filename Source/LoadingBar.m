/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "LoadingBar.h"
#include <math.h>

static const NSTimeInterval kStep = 1.0 / 60.0;
/* Critically damped: as quick as it gets without overshooting, which would
   show more loaded than there is. */
static const double kStiffness = 40.0;

@implementation LoadingBar

- (id)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        [self setHidden:YES];
    }
    return self;
}

/* Spans the whole field inside its bezel, at the bottom. Fitted on every
   update rather than through autoresizing: the field is resized after the
   bar goes in, and a text field does not resize its subviews. */
- (void)fitToSuperview
{
    NSView *field = [self superview];
    NSRect fb = [field bounds];
    CGFloat bezel = 1.0, height = 3.0;
    NSRect want = NSMakeRect(bezel, [field isFlipped] ? NSMaxY(fb) - bezel - height : bezel,
                             NSWidth(fb) - 2.0 * bezel, height);

    /* A new frame redraws the whole field around it. */
    if (!NSEqualRects(want, [self frame])) {
        [self setFrame:want];
    }
}

/* Opaque, so a step redraws the strip alone and not the address field
   with its text behind it, many times a second while pages load. */
- (BOOL)isOpaque
{
    return YES;
}

- (CGFloat)edgeFor:(double)fraction
{
    return floor(NSWidth([self bounds]) * fraction);
}

/* Only the part between the old and the new edge changes. */
- (void)redrawFrom:(double)from to:(double)to
{
    CGFloat a = [self edgeFor:from], b = [self edgeFor:to];
    NSRect r = [self bounds];

    if (a == b) {
        return;
    }
    r.origin.x = MIN(a, b);
    r.size.width = fabs(b - a);
    [self setNeedsDisplayInRect:r];
}

- (void)stopTimer
{
    [_timer invalidate];
    _timer = nil;
}

- (void)startTimer
{
    if (_timer) {
        return;
    }
    /* The tracking mode keeps it moving while a menu is open. */
    _timer = [NSTimer timerWithTimeInterval:kStep target:self
                                   selector:@selector(step:) userInfo:nil repeats:YES];
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSDefaultRunLoopMode];
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSEventTrackingRunLoopMode];
}

- (void)step:(NSTimer *)t
{
    double damping = 2.0 * sqrt(kStiffness);
    double before = _shown;

    (void)t;
    _velocity += (kStiffness * (_target - _shown) - damping * _velocity) * kStep;
    _shown += _velocity * kStep;
    if (fabs(_target - _shown) < 0.001 && fabs(_velocity) < 0.01) {
        _shown = _target;
        _velocity = 0.0;
        [self stopTimer];
        if (_finishing) {
            _finishing = NO;
            _shown = _target = 0.0;
            [self setHidden:YES];
            return;
        }
    }
    [self redrawFrom:before to:_shown];
}

- (void)setFraction:(double)fraction
{
    fraction = fraction < 0.0 ? 0.0 : fraction > 1.0 ? 1.0 : fraction;
    /* A new load, or another tab's: start from there, not by sliding back. */
    if (fraction < _shown || _finishing) {
        _shown = fraction;
        _velocity = 0.0;
        _finishing = NO;
        [self setNeedsDisplay:YES];
    }
    _target = fraction;
    [self fitToSuperview];
    if ([self isHidden]) {
        [self setHidden:NO];
    }
    [self startTimer];
}

- (void)finish
{
    if ([self isHidden] || _finishing) {
        return;
    }
    _finishing = YES;
    _target = 1.0;
    [self startTimer];
}

- (void)reset
{
    [self stopTimer];
    _finishing = NO;
    _shown = _target = _velocity = 0.0;
    [self setHidden:YES];
}

/* The timer holds the bar; let go of it with the window. */
- (void)viewWillMoveToWindow:(NSWindow *)w
{
    if (!w) {
        [self stopTimer];
    }
    [super viewWillMoveToWindow:w];
}

- (void)drawRect:(NSRect)r
{
    NSRect done = [self bounds], rest;

    done.size.width = [self edgeFor:_shown];
    rest = [self bounds];
    rest.origin.x = NSMaxX(done);
    rest.size.width -= NSWidth(done);
    [[NSColor selectedControlColor] set];
    NSRectFill(NSIntersectionRect(done, r));
    [[NSColor textBackgroundColor] set];
    NSRectFill(NSIntersectionRect(rest, r));
}

@end
