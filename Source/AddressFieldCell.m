/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "AddressFieldCell.h"

static const CGFloat kIconSide = 16.0;
static const CGFloat kIconInset = 4.0;

@implementation AddressFieldCell

- (void)dealloc
{
    [_icon release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
    AddressFieldCell *c = [super copyWithZone:zone];

    c->_icon = [_icon retain];
    return c;
}

- (void)setIcon:(NSImage *)icon
{
    ASSIGN(_icon, icon);
}

- (NSImage *)icon
{
    return _icon;
}

/* Where the text goes: after the icon's place, kept also while there is no
 * icon, so that the address does not move when one arrives and the field
 * editor, placed when editing starts, never covers it. */
- (NSRect)_textFrame:(NSRect)frame
{
    frame.origin.x += kIconInset + kIconSide;
    frame.size.width -= kIconInset + kIconSide;
    return frame;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    if (_icon) {
        NSRect r = NSMakeRect(NSMinX(frame) + kIconInset,
                              NSMinY(frame) + floor((NSHeight(frame) - kIconSide) / 2),
                              kIconSide, kIconSide);

        [_icon drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0
           respectFlipped:YES hints:nil];
    }
    [super drawInteriorWithFrame:[self _textFrame:frame] inView:view];
}

- (void)editWithFrame:(NSRect)frame inView:(NSView *)view editor:(NSText *)editor
             delegate:(id)delegate event:(NSEvent *)event
{
    [super editWithFrame:[self _textFrame:frame] inView:view editor:editor delegate:delegate event:event];
}

- (void)selectWithFrame:(NSRect)frame inView:(NSView *)view editor:(NSText *)editor
               delegate:(id)delegate start:(NSInteger)start length:(NSInteger)length
{
    [super selectWithFrame:[self _textFrame:frame] inView:view editor:editor delegate:delegate
                     start:start length:length];
}

@end
