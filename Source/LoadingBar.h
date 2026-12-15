/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* How far the page has loaded, as a strip along the bottom of the address
 * field. Not an NSProgressIndicator: the theme plays the completion sound
 * whenever one of those fills up, and pages finish loading all the time.
 *
 * WebKit reports progress in jumps; the strip follows them on a damped
 * spring, so it glides instead of jumping. */
#import <AppKit/AppKit.h>

@interface LoadingBar : NSView
{
    double _shown, _target, _velocity;
    BOOL _finishing;
    NSTimer *_timer;
}
/* Shows the strip and moves it towards fraction (0.0 to 1.0). */
- (void)setFraction:(double)fraction;
/* Fills the strip, then hides it. */
- (void)finish;
- (void)reset;
@end
