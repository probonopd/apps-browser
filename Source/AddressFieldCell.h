/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The address field's cell: the site's icon at the left of the address,
 * as in other browsers, with the text, shown or edited, after it. */
#import <AppKit/AppKit.h>

@interface AddressFieldCell : NSTextFieldCell
{
    NSImage *_icon;
}
/* nil leaves the icon's place empty. */
- (void)setIcon:(NSImage *)icon;
- (NSImage *)icon;
@end
