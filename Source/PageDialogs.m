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

/* A text field under the question, which NSAlert here cannot hold. */
@interface PromptPanel : NSPanel
{
@public
    NSTextField *field;
    BOOL ok;
}
@end

@implementation PromptPanel

- (void)answer:(id)sender
{
    ok = [sender tag] == 1;
    [NSApp stopModal];
}

+ (NSString *)askWithTitle:(NSString *)title prompt:(NSString *)prompt
               defaultText:(NSString *)text
{
    CGFloat w = METRICS_ALERT_MIN_WIDTH, inner = w - 2 * METRICS_CONTENT_SIDE_MARGIN;
    NSTextField *heading = [[[NSTextField alloc] init] autorelease];
    NSTextField *question = [[[NSTextField alloc] init] autorelease];
    NSArray *labels = [NSArray arrayWithObjects:heading, question, nil];
    CGFloat y = METRICS_CONTENT_BOTTOM_MARGIN, h;
    PromptPanel *panel;
    NSButton *okButton, *cancelButton;
    NSString *answer = nil;

    [heading setStringValue:title];
    [heading setFont:[NSFont boldSystemFontOfSize:0]];
    [question setStringValue:prompt];
    for (NSTextField *l in labels) {
        [l setEditable:NO];
        [l setSelectable:NO];
        [l setBezeled:NO];
        [l setBordered:NO];
        [l setDrawsBackground:NO];
        [l setFrameSize:NSMakeSize(inner, 1)];
        [[l cell] setWraps:YES];
        [l setFrameSize:NSMakeSize(inner, [[l cell] cellSizeForBounds:
            NSMakeRect(0, 0, inner, 10000)].height)];
    }
    h = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE
        + METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE
        + NSHeight([question frame]) + METRICS_BUTTON_VERT_INTERSPACE / 2
        + NSHeight([heading frame]) + METRICS_CONTENT_TOP_MARGIN;
    panel = [[PromptPanel alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                           styleMask:NSTitledWindowMask
                                             backing:NSBackingStoreBuffered
                                               defer:YES];
    [panel setTitle:@""];

    okButton = [[[NSButton alloc] initWithFrame:NSMakeRect(
        w - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH, y,
        METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [okButton setTitle:@"OK"];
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

    panel->field = [[[NSTextField alloc] initWithFrame:NSMakeRect(
        METRICS_CONTENT_SIDE_MARGIN, y, inner, METRICS_TEXT_INPUT_FIELD_HEIGHT)] autorelease];
    [panel->field setStringValue:text ? text : @""];
    [[panel contentView] addSubview:panel->field];
    y += METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE;

    [question setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, y)];
    y += NSHeight([question frame]) + METRICS_BUTTON_VERT_INTERSPACE / 2;
    [heading setFrameOrigin:NSMakePoint(METRICS_CONTENT_SIDE_MARGIN, y)];
    [[panel contentView] addSubview:question];
    [[panel contentView] addSubview:heading];

    [panel center];
    [panel makeFirstResponder:panel->field];
    [panel->field selectText:nil];
    [NSApp runModalForWindow:panel];
    if (panel->ok) {
        answer = [[[panel->field stringValue] copy] autorelease];
    }
    [panel orderOut:nil];
    [panel release];
    return answer;
}

@end

@implementation BrowserTab (PageDialogs)

- (void)webView:(WebView *)sender runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WebFrame *)frame
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    (void)frame;
    [alert setMessageText:askerOf(sender)];
    [alert setInformativeText:message];
    [alert addButtonWithTitle:@"OK"];
    [alert runModal];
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
    return [alert runModal] == NSAlertFirstButtonReturn;
}

- (NSString *)webView:(WebView *)sender runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
          defaultText:(NSString *)defaultText initiatedByFrame:(WebFrame *)frame
{
    (void)frame;
    return [PromptPanel askWithTitle:askerOf(sender) prompt:prompt defaultText:defaultText];
}

/* A page's own words are not shown: pages have used them to keep people
   from leaving, so browsers ask in their own words. */
- (BOOL)webView:(WebView *)sender runBeforeUnloadConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WebFrame *)frame
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    (void)sender;
    (void)message;
    (void)frame;
    [alert setMessageText:@"Leave this page?"];
    [alert setInformativeText:@"Changes you made on it may not be saved."];
    [alert addButtonWithTitle:@"Leave Page"];
    [alert addButtonWithTitle:@"Stay on Page"];
    return [alert runModal] == NSAlertFirstButtonReturn;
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
