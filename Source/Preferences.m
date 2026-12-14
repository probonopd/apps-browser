/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "Preferences.h"
#import "SearchEngines.h"
#import "Session.h"
#import "Privacy.h"
#import "WebsitesWindow.h"
#import "BrowserWindowController.h"
#import "BrowserFeatures.h"
#import "BrowserTab.h"
#import "AppearanceMetrics.h"
#import <WebKit/WebKit.h>

static const CGFloat kWidth = 480.0;
static const CGFloat kLabelWidth = 110.0;
static const CGFloat kRowGap = 8.0;

@interface BPPreferences : NSObject
{
    NSPanel *_panel;
    NSTextField *_homepage;
    NSPopUpButton *_engine;
    NSButton *_restore;
    NSButton *_tracking;
    NSButton *_autoplay;
    NSButton *_codes;
    CGFloat _y;   /* the top of the next row, from the panel's bottom */
}
@end

@implementation BPPreferences

- (NSTextField *)_label:(NSString *)text
{
    NSTextField *l = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, _y - METRICS_TEXT_INPUT_FIELD_HEIGHT,
                   kLabelWidth, METRICS_TEXT_INPUT_FIELD_HEIGHT - 3)] autorelease];

    [l setStringValue:text];
    [l setAlignment:NSRightTextAlignment];
    [l setEditable:NO];
    [l setSelectable:NO];
    [l setBordered:NO];
    [l setBezeled:NO];
    [l setDrawsBackground:NO];
    [[_panel contentView] addSubview:l];
    return l;
}

/* Where a row's control goes, right of its label. */
- (NSRect)_controlFrameWithHeight:(CGFloat)h width:(CGFloat)w
{
    CGFloat x = METRICS_CONTENT_SIDE_MARGIN + kLabelWidth + kRowGap;

    if (w <= 0) {
        w = kWidth - METRICS_CONTENT_SIDE_MARGIN - x;
    }
    return NSMakeRect(x, _y - h, w, h);
}

- (NSButton *)_checkbox:(NSString *)title action:(SEL)action
{
    NSButton *b = [[NSButton alloc] initWithFrame:
        [self _controlFrameWithHeight:METRICS_TEXT_INPUT_FIELD_HEIGHT width:0]];

    [b setButtonType:NSSwitchButton];
    [b setTitle:title];
    [b setTarget:self];
    [b setAction:action];
    [[_panel contentView] addSubview:b];
    return b;
}

- (id)init
{
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSButton *current, *websites;
    CGFloat height = 370.0;

    if (!(self = [super init])) {
        return nil;
    }
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, height)
                                        styleMask:NSTitledWindowMask | NSClosableWindowMask
                                          backing:NSBackingStoreBuffered
                                            defer:YES];
    [_panel setTitle:@"Preferences"];
    /* Stays up while the user goes to a browser window to find a page for
       Set to Current Page. */
    [_panel setHidesOnDeactivate:NO];
    [_panel setReleasedWhenClosed:NO];
    [_panel setDelegate:(id)self];
    _y = height - METRICS_CONTENT_TOP_MARGIN;

    [self _label:@"Homepage:"];
    _homepage = [[NSTextField alloc] initWithFrame:
        [self _controlFrameWithHeight:METRICS_TEXT_INPUT_FIELD_HEIGHT width:0]];
    [_homepage setStringValue:[ud stringForKey:@"Homepage"]];
    [_homepage setTarget:self];
    [_homepage setAction:@selector(homepageChanged:)];
    [_homepage setDelegate:(id)self];
    [[_panel contentView] addSubview:_homepage];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + kRowGap;

    current = [[[NSButton alloc] initWithFrame:
        [self _controlFrameWithHeight:METRICS_BUTTON_HEIGHT width:160]] autorelease];
    [current setTitle:@"Set to Current Page"];
    [current setBezelStyle:NSRoundedBezelStyle];
    [current setTarget:self];
    [current setAction:@selector(useCurrentPage:)];
    [current sizeToFit];
    [[_panel contentView] addSubview:current];
    _y -= METRICS_BUTTON_HEIGHT + 2 * kRowGap;

    [self _label:@"Search engine:"];
    _engine = [[NSPopUpButton alloc] initWithFrame:
        [self _controlFrameWithHeight:METRICS_TEXT_INPUT_FIELD_HEIGHT width:180] pullsDown:NO];
    [_engine addItemsWithTitles:SEEngineNames()];
    [_engine selectItemWithTitle:SECurrentEngineName()];
    [_engine setTarget:self];
    [_engine setAction:@selector(engineChosen:)];
    [[_panel contentView] addSubview:_engine];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + 2 * kRowGap;

    [self _label:@"At launch:"];
    _restore = [self _checkbox:@"Reopen windows and tabs from last time"
                        action:@selector(restoreChanged:)];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + 2 * kRowGap;

    [self _label:@"Privacy:"];
    _tracking = [self _checkbox:@"Prevent cross-site tracking" action:@selector(trackingChanged:)];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _codes = [self _checkbox:@"Remove tracking codes from addresses" action:@selector(codesChanged:)];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _autoplay = [self _checkbox:@"Keep videos quiet until I play them" action:@selector(autoplayChanged:)];
    _y -= METRICS_TEXT_INPUT_FIELD_HEIGHT + kRowGap;
    websites = [[[NSButton alloc] initWithFrame:
        [self _controlFrameWithHeight:METRICS_BUTTON_HEIGHT width:160]] autorelease];
    [websites setTitle:@"Manage Websites\u2026"];
    [websites setBezelStyle:NSRoundedBezelStyle];
    [websites setTarget:self];
    [websites setAction:@selector(manageWebsites:)];
    [websites sizeToFit];
    [[_panel contentView] addSubview:websites];
    _y -= METRICS_BUTTON_HEIGHT;

    /* The rows decide the height: shrink the panel to them, keeping the
       bottom margin, by moving every control down by what is left over. */
    {
        CGFloat spare = _y - METRICS_CONTENT_BOTTOM_MARGIN;
        NSRect f = [_panel frame];

        for (NSView *v in [[_panel contentView] subviews]) {
            NSRect r = [v frame];
            r.origin.y -= spare;
            [v setFrame:r];
        }
        f.size.height -= spare;
        [_panel setFrame:f display:NO];
    }
    [_panel center];
    return self;
}

- (void)show
{
    [_homepage setStringValue:[[NSUserDefaults standardUserDefaults] stringForKey:@"Homepage"]];
    [_engine selectItemWithTitle:SECurrentEngineName()];
    [_restore setState:BSRestoresSession() ? NSOnState : NSOffState];
    [_tracking setState:PRPreventsCrossSiteTracking() ? NSOnState : NSOffState];
    [_autoplay setState:PRKeepsAutoplayQuiet() ? NSOnState : NSOffState];
    [_codes setState:PRRemovesTrackingCodes() ? NSOnState : NSOffState];
    [_panel makeKeyAndOrderFront:nil];
}

- (void)homepageChanged:(id)sender
{
    NSString *home = [[sender stringValue] stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceCharacterSet]];

    /* An empty home page means a blank one, which is what new tabs show. */
    [[NSUserDefaults standardUserDefaults] setObject:[home length] ? home : @"about:blank"
                                              forKey:@"Homepage"];
}

/* Leaving the field keeps what was typed, as Return does. */
- (void)controlTextDidEndEditing:(NSNotification *)n
{
    [self homepageChanged:[n object]];
}

- (void)useCurrentPage:(id)sender
{
    id c = [[NSApp mainWindow] delegate];
    NSString *url;

    (void)sender;
    if (![c isKindOfClass:[BrowserWindowController class]]) {
        NSBeep();
        return;
    }
    url = [[[c _currentTab] webView] mainFrameURL];
    if (![url length]) {
        NSBeep();
        return;
    }
    [_homepage setStringValue:url];
    [self homepageChanged:_homepage];
}

- (void)engineChosen:(id)sender
{
    SESetCurrentEngineName([sender titleOfSelectedItem]);
}

- (void)restoreChanged:(id)sender
{
    BSSetRestoresSession([sender state] == NSOnState);
}

- (void)trackingChanged:(id)sender
{
    PRSetPreventsCrossSiteTracking([sender state] == NSOnState);
}

- (void)codesChanged:(id)sender
{
    PRSetRemovesTrackingCodes([sender state] == NSOnState);
}

/* Pages already open keep the policy they were opened with. */
- (void)autoplayChanged:(id)sender
{
    PRSetKeepsAutoplayQuiet([sender state] == NSOnState);
}

- (void)manageWebsites:(id)sender
{
    (void)sender;
    SDShowWebsites();
}

- (void)windowWillClose:(NSNotification *)n
{
    (void)n;
    [_panel makeFirstResponder:nil];
}

@end

void BPShowPreferences(void)
{
    static BPPreferences *prefs;

    if (!prefs) {
        prefs = [BPPreferences new];
    }
    [prefs show];
}
