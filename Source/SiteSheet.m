/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SiteSheet.h"
#import "SiteData.h"
#import "CookieList.h"
#import "WebsitesWindow.h"
#import "ConnectionSecurity.h"
#import "Permissions.h"
#import "AppearanceMetrics.h"
#import <WebKit/WebKit.h>

/* The cell's own measure gives one line here for text that wraps, so the
   text is laid out as a text view would. */
static CGFloat textHeight(NSString *text, NSFont *font, CGFloat width)
{
    NSTextStorage *storage = [[[NSTextStorage alloc] initWithString:text
        attributes:[NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName]] autorelease];
    NSLayoutManager *layout = [[[NSLayoutManager alloc] init] autorelease];
    /* The cell insets its text by a couple of points on each side. */
    NSTextContainer *container = [[[NSTextContainer alloc]
        initWithContainerSize:NSMakeSize(width - 4, 1.0e6)] autorelease];

    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    [layout glyphRangeForTextContainer:container];
    return ceil(NSHeight([layout usedRectForTextContainer:container])) + 4;
}

static NSTextField *label(NSString *text, CGFloat width, NSFont *font)
{
    NSTextField *t = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width, 10)] autorelease];

    [t setStringValue:text];
    [t setEditable:NO];
    [t setSelectable:NO];
    [t setBezeled:NO];
    [t setBordered:NO];
    [t setDrawsBackground:NO];
    [t setFont:font];
    [[t cell] setWraps:YES];
    [t setFrameSize:NSMakeSize(width, textHeight(text, font, width))];
    return t;
}

static NSButton *button(NSString *title, id target, SEL action)
{
    NSButton *b = [[[NSButton alloc] initWithFrame:
        NSMakeRect(0, 0, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];

    [b setTitle:title];
    [b setBezelStyle:NSRoundedBezelStyle];
    [b setTarget:target];
    [b setAction:action];
    [b sizeToFit];
    if (NSWidth([b frame]) < METRICS_BUTTON_MIN_WIDTH) {
        [b setFrameSize:NSMakeSize(METRICS_BUTTON_MIN_WIDTH, NSHeight([b frame]))];
    }
    return b;
}

/* What the page captures now, for the sheet; nil when nothing. */
static NSString *captureText(WebView *view)
{
    BOOL camera = [view cameraCaptureState] != WebMediaCaptureNone;
    BOOL microphone = [view microphoneCaptureState] != WebMediaCaptureNone;

    if (camera && microphone) {
        return @"This page is using your camera and microphone.";
    }
    if (camera) {
        return @"This page is using your camera.";
    }
    if (microphone) {
        return @"This page is using your microphone.";
    }
    return nil;
}

/* ---- the sheet ---- */

@interface SDSitePanel : NSPanel
{
    WebView *_view;
    NSWindow *_browserWindow;
    NSString *_site;
    NSButton *_forget;
    SDCookieList *_cookies;
}
- (id)initWithView:(WebView *)view site:(NSString *)site parent:(NSWindow *)parent;
@end

@implementation SDSitePanel

- (id)initWithView:(WebView *)view site:(NSString *)site parent:(NSWindow *)parent
{
    CGFloat w = 480.0, m = METRICS_CONTENT_SIDE_MARGIN, inner = w - 2 * m;
    CGFloat listH = 140.0, y;
    NSArray *permissions = PMPermissions();
    CGFloat rowH = METRICS_TEXT_INPUT_FIELD_HEIGHT, rowGap = METRICS_SPACE_8;
    CGFloat labelW = 110.0, popupW = 120.0;
    NSUInteger i;
    NSTextField *summary = label(CSSummary(view), inner, METRICS_FONT_SYSTEM_REGULAR_13);
    NSTextField *note = label(@"Its cookies, storage and cache are removed 30 seconds after you "
                              @"leave it, and when Browser quits. Cookies you keep stay.",
                              inner - 20, METRICS_FONT_SYSTEM_REGULAR_11);
    NSTextField *heading = label([NSString stringWithFormat:@"Cookies of %@:", site], inner,
                                 METRICS_FONT_SYSTEM_REGULAR_13);
    NSButton *certificate = [view serverCertificate]
        ? button(@"Show Certificate…", self, @selector(showCertificate:)) : nil;
    NSString *capturing = captureText(view);
    NSTextField *capture = capturing ? label(capturing, inner, METRICS_FONT_SYSTEM_BOLD_13) : nil;
    NSButton *stop = capturing ? button(@"Stop", self, @selector(stopCapture:)) : nil;
    NSButton *done = button(@"Done", self, @selector(done:));
    NSButton *all = button(@"All Websites…", self, @selector(allWebsites:));
    NSButton *clear = button(@"Clear Site Now", self, @selector(clearSite:));
    CGFloat h = METRICS_CONTENT_TOP_MARGIN + NSHeight([summary frame])
              + (certificate ? METRICS_BUTTON_VERT_INTERSPACE / 2 + METRICS_BUTTON_HEIGHT : 0)
              + (capture ? METRICS_BUTTON_VERT_INTERSPACE + NSHeight([capture frame])
                           + METRICS_BUTTON_VERT_INTERSPACE / 2 + METRICS_BUTTON_HEIGHT : 0)
              + METRICS_BUTTON_VERT_INTERSPACE + METRICS_TEXT_INPUT_FIELD_HEIGHT
              + NSHeight([note frame]) + METRICS_BUTTON_VERT_INTERSPACE
              + [permissions count] * (rowH + rowGap) - rowGap + METRICS_BUTTON_VERT_INTERSPACE
              + NSHeight([heading frame]) + 4 + listH
              + METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;
    NSView *cv;

    self = [super initWithContentRect:NSMakeRect(0, 0, w, h) styleMask:NSTitledWindowMask
                              backing:NSBackingStoreBuffered defer:YES];
    if (!self) {
        return nil;
    }
    [self setTitle:site];
    _view = [view retain];
    _browserWindow = parent;
    _site = [site copy];
    cv = [self contentView];

    y = h - METRICS_CONTENT_TOP_MARGIN - NSHeight([summary frame]);
    [summary setFrameOrigin:NSMakePoint(m, y)];
    [cv addSubview:summary];
    if (certificate) {
        y -= METRICS_BUTTON_VERT_INTERSPACE / 2 + METRICS_BUTTON_HEIGHT;
        [certificate setFrameOrigin:NSMakePoint(m, y)];
        [cv addSubview:certificate];
    }
    if (capture) {
        y -= METRICS_BUTTON_VERT_INTERSPACE + NSHeight([capture frame]);
        [capture setFrameOrigin:NSMakePoint(m, y)];
        [cv addSubview:capture];
        y -= METRICS_BUTTON_VERT_INTERSPACE / 2 + METRICS_BUTTON_HEIGHT;
        [stop setFrameOrigin:NSMakePoint(m, y)];
        [cv addSubview:stop];
    }

    y -= METRICS_BUTTON_VERT_INTERSPACE + METRICS_TEXT_INPUT_FIELD_HEIGHT;
    _forget = [[NSButton alloc] initWithFrame:NSMakeRect(m, y, inner, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_forget setButtonType:NSSwitchButton];
    [_forget setTitle:@"Forget this site when I leave"];
    [_forget setState:SDForgetsSite(site) ? NSOnState : NSOffState];
    [_forget setTarget:self];
    [_forget setAction:@selector(forgetChanged:)];
    [cv addSubview:_forget];
    y -= NSHeight([note frame]);
    [note setFrameOrigin:NSMakePoint(m + 20, y)];
    [note setTextColor:[NSColor darkGrayColor]];
    [cv addSubview:note];

    y -= METRICS_BUTTON_VERT_INTERSPACE - rowGap;
    for (i = 0; i < [permissions count]; i++) {
        WebPermissions p = [[permissions objectAtIndex:i] unsignedIntegerValue];
        NSTextField *name = label([PMNameOfPermission(p) stringByAppendingString:@":"], labelW,
                                  METRICS_FONT_SYSTEM_REGULAR_13);
        y -= rowGap + rowH;
        [name setAlignment:NSRightTextAlignment];
        [name setFrameOrigin:NSMakePoint(m, y + (rowH - NSHeight([name frame])) / 2)];
        [cv addSubview:name];
        [cv addSubview:PMDecisionButton(site, p, NSMakeRect(m + labelW + METRICS_SPACE_8, y,
                                                            popupW, rowH))];
    }

    y -= METRICS_BUTTON_VERT_INTERSPACE + NSHeight([heading frame]);
    [heading setFrameOrigin:NSMakePoint(m, y)];
    [cv addSubview:heading];
    y -= 4 + listH;
    _cookies = [[SDCookieList alloc] initWithFrame:NSMakeRect(m, y, inner, listH)];
    [cv addSubview:[_cookies view]];
    [_cookies showSite:site];

    [done setKeyEquivalent:@"\r"];
    [done setFrameOrigin:NSMakePoint(w - m - NSWidth([done frame]), METRICS_CONTENT_BOTTOM_MARGIN)];
    [all setFrameOrigin:NSMakePoint(NSMinX([done frame]) - METRICS_BUTTON_HORIZ_INTERSPACE
                                        - NSWidth([all frame]), METRICS_CONTENT_BOTTOM_MARGIN)];
    [clear setFrameOrigin:NSMakePoint(m, METRICS_CONTENT_BOTTOM_MARGIN)];
    [cv addSubview:done];
    [cv addSubview:all];
    [cv addSubview:clear];
    return self;
}

- (void)dealloc
{
    [_view release];
    [_site release];
    [_forget release];
    [_cookies release];
    [super dealloc];
}

- (void)forgetChanged:(id)sender
{
    SDSetForgetsSite(_site, [sender state] == NSOnState);
}

- (void)stopCapture:(id)sender
{
    (void)sender;
    [_view stopMediaCapture];
    [NSApp endSheet:self];
}

- (void)clearSite:(id)sender
{
    (void)sender;
    [self retain];
    SDForget([NSArray arrayWithObject:_site], ^{
        [_cookies showSite:_site];
        [self release];
    });
}

- (void)done:(id)sender
{
    (void)sender;
    [NSApp endSheet:self];
}

- (void)showCertificate:(id)sender
{
    (void)sender;
    [NSApp endSheet:self];
    /* One sheet at a time on a window: the certificate comes once this
       one is gone. */
    [self performSelector:@selector(_certificate) withObject:nil afterDelay:0];
}

- (void)_certificate
{
    CSShowCertificate(_view, _browserWindow);
}

- (void)allWebsites:(id)sender
{
    (void)sender;
    [NSApp endSheet:self];
    SDShowWebsites();
}

@end

@interface SDSheetEnder : NSObject
@end

@implementation SDSheetEnder
+ (void)sheetDidEnd:(NSWindow *)sheet returnCode:(NSInteger)code contextInfo:(void *)info
{
    (void)code;
    (void)info;
    [sheet orderOut:nil];
    [sheet autorelease];
}
@end

void SDShowSiteSheet(WebView *view, NSWindow *window)
{
    NSString *site = SDSiteOfView(view);
    SDSitePanel *panel;

    /* A file or a blank page keeps nothing for a site. */
    if (!site) {
        CSShowCertificate(view, window);
        return;
    }
    panel = [[SDSitePanel alloc] initWithView:view site:site parent:window];
    [panel setReleasedWhenClosed:NO];
    [NSApp beginSheet:panel modalForWindow:window modalDelegate:[SDSheetEnder class]
       didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:) contextInfo:NULL];
}
