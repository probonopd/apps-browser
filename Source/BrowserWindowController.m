/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: MIT
 */

#import "BrowserWindowController.h"
#import "BrowserTab.h"
#import "WebApp.h"
#import "BrowserFeatures.h"
#import "BookmarksHistory.h"

#define BAR_HEIGHT   34.0
#define STATUS_HEIGHT 18.0

static NSMutableArray *sWindows = nil;

/* Browser's windows: Zoom In's key equivalent is "+", which on most
   keyboards needs Shift. Plain Command-= zooms in too, as in other
   browsers. */
@interface BrowserWindow : NSWindow
@end

@implementation BrowserWindow
- (BOOL)performKeyEquivalent:(NSEvent *)e
{
    NSUInteger m = [e modifierFlags] & (NSCommandKeyMask | NSShiftKeyMask
                                        | NSAlternateKeyMask | NSControlKeyMask);
    if (m == NSCommandKeyMask
        && [[e charactersIgnoringModifiers] isEqualToString:@"="]
        && [NSApp sendAction:@selector(browserZoomIn:) to:nil from:self])
        return YES;
    return [super performKeyEquivalent:e];
}

/* Chrome's F11 and F12, next to the menu items' own shortcuts. Caught here:
   a function key without modifiers goes straight to the first responder,
   and the address field would take it as typing. */
- (void)sendEvent:(NSEvent *)e
{
    if ([e type] == NSKeyDown
        && ([e modifierFlags] & (NSCommandKeyMask | NSShiftKeyMask
                                 | NSAlternateKeyMask | NSControlKeyMask)) == 0
        && [[e charactersIgnoringModifiers] length] == 1) {
        unichar c = [[e charactersIgnoringModifiers] characterAtIndex:0];
        SEL action = c == NSF11FunctionKey ? @selector(toggleFullScreen:)
                   : c == NSF12FunctionKey ? @selector(showDeveloperTools:) : NULL;
        if (action && [NSApp sendAction:action to:nil from:self]) {
            return;
        }
        /* Esc stops a page that is loading, as in Chrome, whichever view
           has the focus; otherwise it is the focused control's. */
        if (c == 0x1b && [(BrowserWindowController *)[self delegate] stopLoadingIfLoading]) {
            return;
        }
    }
    [super sendEvent:e];
}
@end

@implementation BrowserWindowController

+ (BrowserWindowController *)openNewWindowWithURL:(NSString *)url
{
    BrowserWindowController *c = [[self alloc] init];
    if (!sWindows) sWindows = [[NSMutableArray alloc] init];
    [sWindows addObject:c];
    [[c window] makeKeyAndOrderFront:nil];
    if ([url length])
        [c loadURLString:url];
    return c;
}

- (NSButton *)_barButton:(NSString *)title frame:(NSRect)f action:(SEL)sel
{
    NSButton *b = [[NSButton alloc] initWithFrame:f];
    [b setTitle:title];
    [b setBezelStyle:NSRegularSquareBezelStyle];
    [b setTarget:self];
    [b setAction:sel];
    [b setAutoresizingMask:NSViewMaxXMargin];
    return [b autorelease];
}

- (id)init
{
    self = [super init];
    if (!self) return nil;

    _tabs = [[NSMutableArray alloc] init];

    NSRect content = NSMakeRect(0, 0, 1100, 800);
    _window = [[BrowserWindow alloc]
        initWithContentRect:content
                  styleMask:NSTitledWindowMask | NSClosableWindowMask
                          | NSMiniaturizableWindowMask | NSResizableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [_window setTitle:WAIsWebApp() ? WAName() : @"Browser"];
    [_window setDelegate:(id)self];
    [_window setAcceptsMouseMovedEvents:YES];

    /* The first window opens centred in the usable part of the screen,
       each next one down and to the right of the one before, rather than
       all in the corner under the NeXT menu. */
    {
        static NSPoint next;
        static BOOL started = NO;
        if (!started) {
            NSRect f;
            [_window center];
            f = [_window frame];
            next = NSMakePoint(NSMinX(f), NSMaxY(f));
            started = YES;
        }
        next = [_window cascadeTopLeftFromPoint:next];
    }

    NSView *cv = [_window contentView];
    NSRect b = [cv bounds];

    /* A web app (WebApp.h): the site alone, no bar, tabs or status line. */
    if (WAIsWebApp()) {
        _tabView = [[NSTabView alloc] initWithFrame:b];
        [_tabView setTabViewType:NSNoTabsNoBorder];
        [_tabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [_tabView setDelegate:(id)self];
        [cv addSubview:_tabView];
        [self newTabReturningTab];
        return self;
    }

    /* --- control bar across the top --- */
    _barView = [[NSView alloc] initWithFrame:
        NSMakeRect(0, NSMaxY(b) - BAR_HEIGHT, NSWidth(b), BAR_HEIGHT)];
    [_barView setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];

    CGFloat x = 6.0, bw = 34.0, by = 4.0, bh = 26.0;
    _backButton    = [self _barButton:@"<" frame:NSMakeRect(x, by, bw, bh)
                               action:@selector(goBack:)];              x += bw + 3;
    _forwardButton = [self _barButton:@">" frame:NSMakeRect(x, by, bw, bh)
                               action:@selector(goForward:)];           x += bw + 3;
    _reloadButton  = [self _barButton:@"Reload" frame:NSMakeRect(x, by, 60, bh)
                               action:@selector(reloadOrStop:)];        x += 63;
    [_barView addSubview:_backButton];
    [_barView addSubview:_forwardButton];
    [_barView addSubview:_reloadButton];

    CGFloat newTabW = 30.0;
    CGFloat fieldW = NSWidth(b) - x - newTabW - 12.0;
    _urlField = [[NSTextField alloc] initWithFrame:NSMakeRect(x, by, fieldW, bh)];
    [_urlField setAutoresizingMask:NSViewWidthSizable];
    [_urlField setTarget:self];
    [_urlField setAction:@selector(urlEntered:)];
    [[_urlField cell] setPlaceholderString:@"Enter a URL or search term"];
    [_barView addSubview:_urlField];

    NSButton *plus = [self _barButton:@"+"
        frame:NSMakeRect(NSWidth(b) - newTabW - 6.0, by, newTabW, bh)
        action:@selector(newTab:)];
    [plus setAutoresizingMask:NSViewMinXMargin];
    [_barView addSubview:plus];
    BFInstallToolbarItems(self, _barView, _urlField);   /* Downloads */

    /* Inside the address field (LoadingBar.h). */
    _progress = [[LoadingBar alloc] initWithFrame:NSZeroRect];
    [_urlField addSubview:_progress];

    [cv addSubview:_barView];

    /* --- status line along the bottom --- */
    _status = [[NSTextField alloc] initWithFrame:
        NSMakeRect(0, 0, NSWidth(b), STATUS_HEIGHT)];
    [_status setEditable:NO];
    [_status setSelectable:NO];
    [_status setBordered:NO];
    [_status setBezeled:NO];
    [_status setDrawsBackground:NO];
    [_status setFont:[NSFont systemFontOfSize:10.0]];
    [_status setStringValue:@""];
    [_status setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [cv addSubview:_status];

    /* --- the tabs (TabStrip.h), then the pages fill the rest --- */
    CGFloat stripH = [TabStrip height];
    _tabView = [[NSTabView alloc] initWithFrame:
        NSMakeRect(0, STATUS_HEIGHT,
                   NSWidth(b), NSHeight(b) - BAR_HEIGHT - STATUS_HEIGHT - stripH)];
    [_tabView setTabViewType:NSNoTabsNoBorder];
    [_tabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_tabView setDelegate:(id)self];
    [cv addSubview:_tabView];
    _tabStrip = [[TabStrip alloc] initWithFrame:
        NSMakeRect(0, NSMaxY(b) - BAR_HEIGHT - stripH, NSWidth(b), stripH)
                                        tabView:_tabView controller:self];
    [_tabStrip setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [cv addSubview:_tabStrip];

    /* The star and the address suggestions. */
    BHInstallInWindow(self, _barView, _urlField, _tabView);

    /* Create the first tab empty: the caller loads the start URL into it.
     * Going through -newTab: would load the home page first and that load
     * would then be cancelled, which WebKit reports as an interrupted load. */
    [self newTabReturningTab];
    return self;
}

- (void)dealloc
{
    [_tabStrip release];
    [_tabs release];
    [_window release];
    [_downloadStatus release];
    [super dealloc];
}

- (NSWindow *)window { return _window; }

- (BrowserTab *)_currentTab
{
    NSTabViewItem *item = [_tabView selectedTabViewItem];
    return item ? (BrowserTab *)[item identifier] : nil;
}

- (WebView *)_currentWebView
{
    return [[self _currentTab] webView];
}

/* ---- actions ---- */

- (BrowserTab *)newTabReturningTab
{
    /* A web app has no tabs: a page it opens (window.open, a sign-in
       pop-up) gets a window of its own. */
    if (WAIsWebApp() && [_tabs count] > 0) {
        BrowserWindowController *c = [BrowserWindowController openNewWindowWithURL:nil];
        return [c _currentTab];
    }
    BrowserTab *tab = [[BrowserTab alloc] initWithController:self];
    [_tabs addObject:tab];
    [_tabView addTabViewItem:[tab tabViewItem]];
    [_tabView selectTabViewItem:[tab tabViewItem]];
    [tab release];
    [self focusURLField:nil];
    [self tabDidChangeState:nil];
    return tab;
}

- (void)newTab:(id)sender
{
    (void)sender;
    BrowserTab *tab = [self newTabReturningTab];
    NSString *home = [[NSUserDefaults standardUserDefaults] stringForKey:@"Homepage"];

    if ([home length])
        [tab loadURLString:home];
}

- (void)closeTab:(id)sender
{
    (void)sender;
    [self closeBrowserTab:[self _currentTab]];
}

- (void)closeBrowserTab:(BrowserTab *)tab
{
    if (!tab || ![_tabs containsObject:tab]) return;
    if ([_tabs count] == 1) {
        [_window performClose:nil];
        return;
    }
    BHTabWillClose([tab webView], [tab title]);   /* Recently Closed */
    [tab close];
    [_tabView removeTabViewItem:[tab tabViewItem]];
    [_tabs removeObject:tab];
    [self tabDidChangeState:nil];
}

- (BOOL)stopLoadingIfLoading
{
    WebView *w = [self _currentWebView];

    if (![w isLoading]) {
        return NO;
    }
    [w stopLoading:nil];
    return YES;
}

- (void)goBack:(id)sender    { (void)sender; [[self _currentWebView] goBack:nil]; }
- (void)goForward:(id)sender { (void)sender; [[self _currentWebView] goForward:nil]; }

- (void)reloadOrStop:(id)sender
{
    (void)sender;
    WebView *w = [self _currentWebView];
    if (!w) return;
    if ([w isLoading]) [w stopLoading:nil];
    else               [w reload:nil];
}

- (void)focusURLField:(id)sender
{
    (void)sender;
    [_window makeFirstResponder:_urlField];
}

/* Turn whatever the user typed into something loadable. */
- (NSString *)_normalizeInput:(NSString *)s
{
    s = [s stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![s length]) return nil;

    NSRange scheme = [s rangeOfString:@"://"];
    if (scheme.location != NSNotFound)
        return s;
    if ([s hasPrefix:@"about:"] || [s hasPrefix:@"data:"] || [s hasPrefix:@"file:"])
        return s;

    /* A token with a dot and no spaces is probably a hostname. */
    BOOL hasSpace = ([s rangeOfString:@" "].location != NSNotFound);
    BOOL hasDot   = ([s rangeOfString:@"."].location != NSNotFound);
    if (!hasSpace && hasDot)
        return [@"https://" stringByAppendingString:s];

    /* Otherwise treat it as a search. */
    NSMutableString *q = [NSMutableString stringWithString:s];
    [q replaceOccurrencesOfString:@" " withString:@"+"
                          options:0 range:NSMakeRange(0, [q length])];
    return [@"https://duckduckgo.com/?q=" stringByAppendingString:q];
}

- (void)urlEntered:(id)sender
{
    (void)sender;
    NSString *u = [self _normalizeInput:[_urlField stringValue]];
    [[self _currentTab] setTypedAddress:nil];
    if (u) {
        [self loadURLString:u];
        /* The page takes the keyboard, as in other browsers, and the
           address field shows where the tab really is from now on (an
           address that turned into a download leaves the page as it was). */
        [_window makeFirstResponder:[[self _currentTab] webView]];
        [self tabDidChangeState:nil];
    }
}

- (void)loadURLString:(NSString *)s
{
    BrowserTab *tab = [self _currentTab];
    if (!tab) return;
    [_urlField setStringValue:s];
    [tab loadURLString:s];
}

/* File → Add to Dock…: this page as a web app (WebApp.h). */
- (void)addToDock:(id)sender
{
    (void)sender;
    WebView *w = [self _currentWebView];
    if (w)
        WAAddToDock(w, [[self _currentTab] title], _window);
}

/* A web app's "Open in Browser": the page it shows, in Browser. */
- (void)openInBrowser:(id)sender
{
    (void)sender;
    WAOpenInBrowser([[self _currentWebView] mainFrameURL]);
}

/* ---- state sync ---- */

- (void)tabDidChangeState:(BrowserTab *)tab
{
    BrowserTab *cur = [self _currentTab];

    [_tabStrip setNeedsDisplay:YES];
    if (tab && tab != cur)
        return;  /* background tab: only its label needed updating */

    WebView *w = [cur webView];
    if (!w) return;

    [_backButton setEnabled:[w canGoBack]];
    [_forwardButton setEnabled:[w canGoForward]];
    [_reloadButton setTitle:[w isLoading] ? @"Stop" : @"Reload"];

    if ([w isLoading]) {
        [_progress setFraction:[w estimatedProgress]];
        [_status setStringValue:@"Loading..."];
    } else {
        [_progress finish];
        [_status setStringValue:_downloadStatus ? _downloadStatus : @""];
    }

    NSString *u = [w mainFrameURL];
    if ([u length] && ![_urlField currentEditor])
        [_urlField setStringValue:u];

    NSString *t = [cur title];
    [_window setTitle:[t length] ? t : (WAIsWebApp() ? WAName() : @"Browser")];
    BHWindowDidChangeState(self, u, t);   /* the star */
}

- (void)setDownloadStatus:(NSString *)status
{
    if (status == _downloadStatus)
        return;
    [_downloadStatus release];
    _downloadStatus = [status copy];
    if (![[[self _currentTab] webView] isLoading])
        [_status setStringValue:_downloadStatus ? _downloadStatus : @""];
}

/* ---- NSTabView delegate ---- */

/* nextbsd/nextbsd#919: the address field follows the selected tab. What
 * was typed and not entered stays with the tab it was typed in. */
- (void)tabView:(NSTabView *)tv willSelectTabViewItem:(NSTabViewItem *)item
{
    (void)tv; (void)item;
    BrowserTab *old = [self _currentTab];
    if (!old || ![_urlField currentEditor])
        return;
    NSString *typed = [_urlField stringValue];
    NSString *u = [[old webView] mainFrameURL];
    [old setTypedAddress:([typed length] && ![typed isEqualToString:u ? u : @""]) ? typed : nil];
}

- (void)tabView:(NSTabView *)tv didSelectTabViewItem:(NSTabViewItem *)item
{
    (void)tv; (void)item;
    BrowserTab *cur = [self _currentTab];
    if (_urlField && cur) {
        NSString *typed = [cur typedAddress];
        NSString *u = typed ? typed : [[cur webView] mainFrameURL];
        if ([_urlField currentEditor])
            [_urlField abortEditing];
        [_urlField setStringValue:u ? u : @""];
        [cur setTypedAddress:nil];
        if (typed || ![u length])
            [self focusURLField:nil];
        else
            [_window makeFirstResponder:[cur webView]];
    }
    [self tabDidChangeState:nil];
    BFTabDidSwitch(self);   /* the find bar follows (FindBar.h) */
}

/* ---- NSWindow delegate ---- */

- (void)windowWillClose:(NSNotification *)n
{
    (void)n;
    /* Recently Closed */
    for (BrowserTab *t in _tabs)
        BHTabWillClose([t webView], [t title]);
    /* Its pages end with the window (apps-browser#8). */
    [_tabs makeObjectsPerformSelector:@selector(close)];
    [sWindows removeObject:self];
    if ([sWindows count] == 0)
        [NSApp terminate:nil];
}

@end
