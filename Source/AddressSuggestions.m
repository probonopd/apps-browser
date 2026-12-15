/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import "AddressSuggestions.h"
#import "BookmarksHistory.h"
#import "Bookmarks.h"
#import "SiteIcons.h"
#import "History.h"
#import "BrowserWindowController.h"

#define ASRowHeight 22.0
#define ASMaxRows 8
#define ASMaxBookmarks 3
#define ASIconSpace 20.0   /* a 16 point site icon and its gap */

/* A list that never takes the keyboard from the address field. */
@interface BHSuggestionsPanel : NSPanel
@end

@implementation BHSuggestionsPanel
- (BOOL)canBecomeKeyWindow  { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface BHSuggestionsView : NSView
{
@public
    BHSuggestions *owner;   /* unretained */
    NSArray       *items;   /* unretained: the owner's */
    NSInteger      selected;
}
@end

/* `s`, cut short with … to fit `width`. */
static NSString *fit(NSString *s, NSFont *font, CGFloat width)
{
    NSUInteger n = [s length];
    if ([font widthOfString:s] <= width)
        return s;
    while (n > 1) {
        NSString *t;
        n = n * 9 / 10;
        t = [[s substringToIndex:n] stringByAppendingString:@"…"];
        if ([font widthOfString:t] <= width)
            return t;
    }
    return @"";
}

@implementation BHSuggestionsView

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }

- (void)drawRect:(NSRect)r
{
    NSRect b = [self bounds];
    NSFont *big = [NSFont systemFontOfSize:12.0], *small = [NSFont systemFontOfSize:11.0];
    NSUInteger i, n = [items count];
    CGFloat titleW = floor(NSWidth(b) * 0.5);

    (void)r;
    [[NSColor textBackgroundColor] set];
    NSRectFill(b);
    for (i = 0; i < n; i++) {
        NSDictionary *it = [items objectAtIndex:i];
        NSRect row = NSMakeRect(1, 2 + i * ASRowHeight, NSWidth(b) - 2, ASRowHeight);
        BOOL sel = ((NSInteger)i == selected);
        NSColor *fg = sel ? [NSColor selectedTextColor] : [NSColor textColor];
        NSColor *dim = sel ? [NSColor selectedTextColor] : [NSColor disabledControlTextColor];
        NSString *title = [it objectForKey:BHEntryTitle];
        NSString *mark = [it objectForKey:@"Bookmark"] ? @"★ " : @"";
        NSImage *icon;

        if (sel) {
            [[NSColor selectedTextBackgroundColor] set];
            NSRectFill(row);
        }
        if (![title length])
            title = BHShortURL([it objectForKey:BHEntryURL]);
        /* The site's icon first, as in tabs, history and bookmarks. */
        icon = SIIconForURL([it objectForKey:BHEntryURL]);
        if (icon) {
            [icon drawInRect:NSMakeRect(8, NSMinY(row) + floor((ASRowHeight - 16) / 2), 16, 16)
                    fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0
              respectFlipped:YES hints:nil];
        }
        title = fit([mark stringByAppendingString:title], big, titleW - 16 - ASIconSpace);
        [title drawAtPoint:NSMakePoint(10 + ASIconSpace, NSMinY(row) + 3)
            withAttributes:[NSDictionary dictionaryWithObjectsAndKeys:
                               big, NSFontAttributeName, fg, NSForegroundColorAttributeName, nil]];
        [fit(BHShortURL([it objectForKey:BHEntryURL]), small, NSWidth(b) - titleW - 12)
            drawAtPoint:NSMakePoint(titleW, NSMinY(row) + 5)
         withAttributes:[NSDictionary dictionaryWithObjectsAndKeys:
                            small, NSFontAttributeName, dim, NSForegroundColorAttributeName, nil]];
    }
    [[NSColor controlShadowColor] set];
    NSFrameRect(b);
}

- (void)mouseDown:(NSEvent *)e
{
    NSPoint p = [self convertPoint:[e locationInWindow] fromView:nil];
    NSInteger row = (NSInteger)floor((p.y - 2) / ASRowHeight);
    if (row >= 0 && row < (NSInteger)[items count])
        [owner choose:row];
}

@end

@implementation BHSuggestions

- (id)initWithField:(NSTextField *)field controller:(BrowserWindowController *)c
{
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    self = [super init];
    if (!self) return nil;
    _field = field;
    _controller = c;
    _selected = -1;
    [nc addObserver:self selector:@selector(textDidChange:)
               name:NSControlTextDidChangeNotification object:field];
    [nc addObserver:self selector:@selector(textDidEnd:)
               name:NSControlTextDidEndEditingNotification object:field];
    [nc addObserver:self selector:@selector(windowChanged:)
               name:NSWindowDidResignKeyNotification object:[field window]];
    [nc addObserver:self selector:@selector(windowChanged:)
               name:NSWindowDidMoveNotification object:[field window]];
    [nc addObserver:self selector:@selector(windowChanged:)
               name:NSWindowDidResizeNotification object:[field window]];
    /* ↓, ↑, Return and Esc come to the field's delegate. */
    if (![field delegate])
        [field setDelegate:(id)self];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if ([_field delegate] == (id)self)
        [_field setDelegate:nil];
    [_panel orderOut:nil];
    [_panel release];
    [_view release];
    [_items release];
    [super dealloc];
}

- (void)hide
{
    if ([_panel isVisible])
        [_panel orderOut:nil];
    _selected = -1;
}

- (NSArray *)_suggestionsFor:(NSString *)text
{
    NSMutableArray *a = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];

    for (NSDictionary *b in [[BHBookmarks sharedBookmarks] bookmarksMatching:text]) {
        NSString *u = [b objectForKey:BHURL];
        if ([seen containsObject:u])
            continue;
        [seen addObject:u];
        [a addObject:[NSDictionary dictionaryWithObjectsAndKeys:
            u, BHEntryURL, [b objectForKey:BHTitle], BHEntryTitle, @"YES", @"Bookmark", nil]];
        if ([a count] >= ASMaxBookmarks)
            break;
    }
    for (NSDictionary *h in [[BHHistory sharedHistory] suggestionsFor:text limit:ASMaxRows]) {
        if ([a count] >= ASMaxRows)
            break;
        if ([seen containsObject:[h objectForKey:BHEntryURL]])
            continue;
        [seen addObject:[h objectForKey:BHEntryURL]];
        [a addObject:h];
    }
    return a;
}

- (void)_show
{
    NSWindow *w = [_field window];
    NSRect fr = [_field convertRect:[_field bounds] toView:nil];
    NSPoint origin = [w convertBaseToScreen:fr.origin];
    CGFloat h = [_items count] * ASRowHeight + 4.0;
    NSRect frame = NSMakeRect(origin.x, origin.y - h - 1.0, NSWidth(fr), h);

    if (!_panel) {
        _panel = [[BHSuggestionsPanel alloc] initWithContentRect:frame
                                                       styleMask:NSBorderlessWindowMask
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [_panel setLevel:NSPopUpMenuWindowLevel];
        [_panel setHasShadow:YES];
        [_panel setReleasedWhenClosed:NO];
        _view = [[BHSuggestionsView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), h)];
        _view->owner = self;
        [_view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [[_panel contentView] addSubview:_view];
    }
    _view->items = _items;
    _view->selected = _selected;
    [_panel setFrame:frame display:NO];
    [_view setFrame:[[_panel contentView] bounds]];
    [_view setNeedsDisplay:YES];
    if (![_panel isVisible])
        [_panel orderFront:nil];
    [_panel display];
}

- (void)textDidChange:(NSNotification *)n
{
    NSText *editor = [[n userInfo] objectForKey:@"NSFieldEditor"];
    NSString *text = editor ? [editor string] : [_field stringValue];

    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [_items release];
    _items = [[self _suggestionsFor:text] retain];
    _selected = -1;
    if ([_items count] == 0) {
        [self hide];
        return;
    }
    [self _show];
}

- (void)textDidEnd:(NSNotification *)n
{
    (void)n;
    [self hide];
}

- (void)windowChanged:(NSNotification *)n
{
    (void)n;
    [self hide];
}

- (void)choose:(NSInteger)row
{
    NSString *url;
    if (row < 0 || row >= (NSInteger)[_items count])
        return;
    url = [[[[_items objectAtIndex:(NSUInteger)row] objectForKey:BHEntryURL] retain] autorelease];
    [self hide];
    /* End the editing first: the field shows the page's address only when
       it isn't being edited. */
    [[_field window] makeFirstResponder:[_field window]];
    [_controller loadURLString:url];
}

- (void)_select:(NSInteger)row
{
    _selected = row;
    _view->selected = row;
    [_view setNeedsDisplay:YES];
    [_panel display];
}

/* The address field's delegate: keys while the list is up. */
- (BOOL)control:(NSControl *)c textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd
{
    NSInteger n = (NSInteger)[_items count];
    (void)c; (void)tv;
    if (![_panel isVisible] || n == 0)
        return NO;
    if (sel_isEqual(cmd, @selector(moveDown:))) {
        [self _select:_selected + 1 >= n ? 0 : _selected + 1];
        return YES;
    }
    if (sel_isEqual(cmd, @selector(moveUp:))) {
        [self _select:_selected <= 0 ? n - 1 : _selected - 1];
        return YES;
    }
    if (sel_isEqual(cmd, @selector(cancelOperation:)) || sel_isEqual(cmd, @selector(complete:))) {
        [self hide];
        return YES;
    }
    if ((sel_isEqual(cmd, @selector(insertNewline:)) || sel_isEqual(cmd, @selector(insertNewlineIgnoringFieldEditor:)))
        && _selected >= 0) {
        [self choose:_selected];
        return YES;
    }
    return NO;
}

@end
