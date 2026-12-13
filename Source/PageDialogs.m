/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What a page asks of the user: alert(), confirm(), prompt(), whether to
 * leave it, and the files for a file input. Each dialog names the site that
 * asks, so a page cannot pass its words off as Browser's own. */
#import "BrowserTab.h"
#import "AppearanceMetrics.h"

@interface BrowserTab (PageDialogs)
@end

static NSString *askerOf(WebView *view)
{
    NSString *host = [[NSURL URLWithString:[view mainFrameURL]] host];

    return [host length] ? [NSString stringWithFormat:@"The page at %@ says:", host]
                         : @"This page says:";
}

/* A question with text fields under it, which NSAlert here cannot hold:
 * prompt() and logins. */
@interface AskPanel : NSPanel
{
@public
    BOOL ok;
    BOOL isSheet;
}
@end

static NSTextField *labelWithText(NSString *text, NSFont *font, CGFloat width)
{
    NSTextField *l = [[[NSTextField alloc] init] autorelease];

    [l setStringValue:text];
    [l setFont:font];
    [l setEditable:NO];
    [l setSelectable:NO];
    [l setBezeled:NO];
    [l setBordered:NO];
    [l setDrawsBackground:NO];
    [[l cell] setWraps:YES];
    [l setFrameSize:NSMakeSize(width, [[l cell] cellSizeForBounds:
        NSMakeRect(0, 0, width, 10000)].height)];
    return l;
}

/* Sheets here are window-modal and return at once, as in Cocoa, but a page
 * waits for its answer: so the run loop runs until the sheet has ended.
 * Other windows keep working meanwhile. */
@interface SheetWaiter : NSObject
{
@public
    BOOL ended;
    NSInteger code;
}
@end

@implementation SheetWaiter
- (void)sheetDidEnd:(id)sheet returnCode:(NSInteger)c contextInfo:(void *)info
{
    (void)info;
    if ([sheet isKindOfClass:[NSWindow class]]) {
        [sheet orderOut:nil];
    }
    code = c;
    ended = YES;
}
@end

/* Events have to be fetched and sent here as a modal loop does: the run
   loop alone receives them but delivers none. The end of a sheet can come
   from a timer rather than an event, so the loop looks again every so
   often instead of waiting for the next event. */
static void waitFor(SheetWaiter *w)
{
    while (!w->ended) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *e = [NSApp nextEventMatchingMask:NSAnyEventMask
                                        untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]
                                           inMode:NSDefaultRunLoopMode
                                          dequeue:YES];
        if (e) {
            [NSApp sendEvent:e];
        }
        [pool release];
    }
}

static void runSheetAndWait(NSWindow *sheet, NSWindow *window)
{
    SheetWaiter *w = [[[SheetWaiter alloc] init] autorelease];

    [NSApp beginSheet:sheet modalForWindow:window modalDelegate:w
       didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:) contextInfo:NULL];
    waitFor(w);
}

@implementation AskPanel

- (void)answer:(id)sender
{
    ok = [sender tag] == 1;
    if (isSheet) {
        [NSApp endSheet:self];
    } else {
        [NSApp stopModal];
    }
}

/* fields: one dictionary per field, with "value", and optionally "label" and
   "secure". Returns their texts, or nil when cancelled. */
+ (NSArray *)askWithTitle:(NSString *)title message:(NSString *)message
                   fields:(NSArray *)fields okTitle:(NSString *)okTitle
                 onWindow:(NSWindow *)window
{
    CGFloat w = METRICS_ALERT_MIN_WIDTH, inner = w - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSMutableArray *views = [NSMutableArray array];   /* bottom to top */
    NSMutableArray *inputs = [NSMutableArray array];
    NSEnumerator *e = [fields reverseObjectEnumerator];
    NSDictionary *f;
    CGFloat y, h;
    AskPanel *panel;
    NSButton *okButton, *cancelButton;
    NSMutableArray *answers = nil;

    while ((f = [e nextObject])) {
        NSTextField *input = [[f objectForKey:@"secure"] boolValue]
            ? [[[NSSecureTextField alloc] init] autorelease]
            : [[[NSTextField alloc] init] autorelease];
        [input setFrameSize:NSMakeSize(inner, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
        [input setStringValue:[f objectForKey:@"value"] ? [f objectForKey:@"value"] : @""];
        [inputs insertObject:input atIndex:0];
        [views addObject:input];
        if ([f objectForKey:@"label"]) {
            [views addObject:labelWithText([f objectForKey:@"label"],
                                           [NSFont systemFontOfSize:0], inner)];
        }
    }
    [views addObject:labelWithText(message, [NSFont systemFontOfSize:0], inner)];
    [views addObject:labelWithText(title, [NSFont boldSystemFontOfSize:0], inner)];

    h = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_TOP_MARGIN;
    for (NSView *v in views) {
        h += NSHeight([v frame]) + METRICS_BUTTON_VERT_INTERSPACE / 2;
    }
    h += METRICS_BUTTON_VERT_INTERSPACE / 2;
    panel = [[AskPanel alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                        styleMask:NSTitledWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:YES];
    [panel setTitle:@""];

    y = METRICS_CONTENT_BOTTOM_MARGIN;
    okButton = [[[NSButton alloc] initWithFrame:NSMakeRect(
        w - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, y,
        METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [okButton setTitle:okTitle];
    [okButton setTag:1];
    [okButton setKeyEquivalent:@"\r"];
    cancelButton = [[[NSButton alloc] initWithFrame:NSMakeRect(
        NSMinX([okButton frame]) - METRICS_BUTTON_HORIZ_INTERSPACE - METRICS_BUTTON_MIN_WIDTH, y,
        METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setKeyEquivalent:@"\e"];
    for (NSButton *b in [NSArray arrayWithObjects:okButton, cancelButton, nil]) {
        [b setTarget:panel];
        [b setAction:@selector(answer:)];
        [[panel contentView] addSubview:b];
    }
    y += METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE;
    for (NSView *v in views) {
        [v setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, y)];
        [[panel contentView] addSubview:v];
        y += NSHeight([v frame]) + METRICS_BUTTON_VERT_INTERSPACE / 2;
    }

    /* Tab goes from field to field, round. */
    for (NSUInteger i = 0; i < [inputs count]; i++) {
        [[inputs objectAtIndex:i] setNextKeyView:
            [inputs objectAtIndex:(i + 1) % [inputs count]]];
    }
    [panel setReleasedWhenClosed:NO];
    [panel makeFirstResponder:[inputs objectAtIndex:0]];
    [[inputs objectAtIndex:0] selectText:nil];
    /* A sheet on the page's window, so it is clear which page asks. */
    if (window) {
        panel->isSheet = YES;
        runSheetAndWait(panel, window);
    } else {
        [panel center];
        [NSApp runModalForWindow:panel];
    }
    if (panel->ok) {
        answers = [NSMutableArray array];
        for (NSTextField *input in inputs) {
            [answers addObject:[[[input stringValue] copy] autorelease]];
        }
    }
    [panel orderOut:nil];
    [panel release];
    return answers;
}

@end

/* NSAlert as a sheet on window, answered before this returns. */
static NSInteger runAlertSheet(NSAlert *alert, NSWindow *window)
{
    SheetWaiter *w = [[[SheetWaiter alloc] init] autorelease];

    if (!window) {
        return [alert runModal];
    }
    [alert beginSheetModalForWindow:window modalDelegate:w
                     didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:)
                        contextInfo:NULL];
    waitFor(w);
    return w->code;
}

@implementation BrowserTab (PageDialogs)

- (void)webView:(WebView *)sender runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WebFrame *)frame
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    (void)frame;
    [alert setMessageText:askerOf(sender)];
    [alert setInformativeText:message];
    [alert addButtonWithTitle:@"OK"];
    runAlertSheet(alert, [sender window]);
}

- (BOOL)webView:(WebView *)sender runJavaScriptConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WebFrame *)frame
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    (void)frame;
    [alert setMessageText:askerOf(sender)];
    [alert setInformativeText:message];
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:@"Cancel"];
    return runAlertSheet(alert, [sender window]) == NSAlertFirstButtonReturn;
}

- (NSString *)webView:(WebView *)sender runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
          defaultText:(NSString *)defaultText initiatedByFrame:(WebFrame *)frame
{
    (void)frame;
    return [[AskPanel askWithTitle:askerOf(sender) message:prompt
                            fields:[NSArray arrayWithObject:
                                       [NSDictionary dictionaryWithObject:defaultText ? defaultText : @""
                                                                   forKey:@"value"]]
                           okTitle:@"OK"
                          onWindow:[sender window]] lastObject];
}

/* A page's own words are not shown: pages have used them to keep people
   from leaving, so browsers ask in their own words. */
- (BOOL)webView:(WebView *)sender runBeforeUnloadConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WebFrame *)frame
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    (void)message;
    (void)frame;
    [alert setMessageText:@"Leave this page?"];
    [alert setInformativeText:@"Changes you made on it may not be saved."];
    [alert addButtonWithTitle:@"Leave Page"];
    [alert addButtonWithTitle:@"Stay on Page"];
    return runAlertSheet(alert, [sender window]) == NSAlertFirstButtonReturn;
}

/* The site's realm is its own words, so it is quoted as the site's. The
   password is kept until Browser quits, not on disk. */
- (NSURLCredential *)webView:(WebView *)sender
    credentialForAuthenticationChallengeOnHost:(NSString *)host
                                          port:(NSInteger)port
                                         realm:(NSString *)realm
                                       isProxy:(BOOL)isProxy
                          previousFailureCount:(NSUInteger)previousFailureCount
{
    NSString *where = port && port != 80 && port != 443
        ? [NSString stringWithFormat:@"%@:%ld", host, (long)port] : host;
    NSString *title = isProxy ? [NSString stringWithFormat:@"Log in to the proxy %@", where]
                              : [NSString stringWithFormat:@"Log in to %@", where];
    NSString *message = previousFailureCount
        ? @"The user name or password was not accepted. Try again."
        : [realm length] ? [NSString stringWithFormat:@"The site says: \u201c%@\u201d", realm]
                         : @"The site asks for a user name and password.";
    NSArray *answers;

    answers = [AskPanel askWithTitle:title message:message
                              fields:[NSArray arrayWithObjects:
                                  [NSDictionary dictionaryWithObjectsAndKeys:
                                      @"User name:", @"label", @"", @"value", nil],
                                  [NSDictionary dictionaryWithObjectsAndKeys:
                                      @"Password:", @"label", @"", @"value",
                                      [NSNumber numberWithBool:YES], @"secure", nil],
                                  nil]
                             okTitle:@"Log In"
                            onWindow:[sender window]];
    if (!answers) {
        return nil;
    }
    return [NSURLCredential credentialWithUser:[answers objectAtIndex:0]
                                      password:[answers objectAtIndex:1]
                                   persistence:NSURLCredentialPersistenceForSession];
}

- (void)webView:(WebView *)sender
    runOpenPanelForFileButtonWithResultListener:(id<WebOpenPanelResultListener>)resultListener
                             allowMultipleFiles:(BOOL)allowMultipleFiles
{
    NSOpenPanel *panel = [NSOpenPanel openPanel];

    (void)sender;
    [panel setCanChooseFiles:YES];
    [panel setCanChooseDirectories:NO];
    [panel setAllowsMultipleSelection:allowMultipleFiles];
    if ([panel runModal] == NSOKButton) {
        [resultListener chooseFilenames:[panel filenames]];
    } else {
        [resultListener cancel];
    }
}

@end
