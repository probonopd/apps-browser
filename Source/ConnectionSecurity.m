/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "ConnectionSecurity.h"
#import "Glyphs.h"
#import "AppearanceMetrics.h"

typedef enum {
    CSNone,        /* not from the network: nothing to say */
    CSNotSecure,   /* plain HTTP */
    CSSecure,      /* encrypted, certificate valid */
    CSVerified,    /* and an authority vouched for the organization */
    CSBroken       /* encrypted, but the certificate was not good enough, or
                      parts came without encryption */
} CSState;

static NSString *hostOf(WebView *view)
{
    return [[NSURL URLWithString:[view mainFrameURL]] host];
}

static CSState stateOf(WebView *view)
{
    NSString *scheme = [[[NSURL URLWithString:[view mainFrameURL]] scheme] lowercaseString];
    WebCertificate *certificate;

    if ([scheme isEqualToString:@"http"]) {
        return CSNotSecure;
    }
    if (![scheme isEqualToString:@"https"]) {
        return CSNone;
    }
    certificate = [view serverCertificate];
    if (!certificate) {
        return CSNone;   /* still loading: nothing known yet */
    }
    if ([view certificateErrors] || [view hasInsecureContent]) {
        return CSBroken;
    }
    /* Green says more than "encrypted": that an authority checked who runs
       the site. It no longer singles out extended validation, which browsers
       have stopped treating differently. */
    return [certificate isOrganizationValidated] ? CSVerified : CSSecure;
}

/* What is wrong, in words. */
static NSString *reasonsFor(NSUInteger errors)
{
    NSMutableArray *r = [NSMutableArray array];

    if (errors & WebCertificateErrorUnknownCA) {
        [r addObject:@"it is not signed by an authority this computer trusts"];
    }
    if (errors & WebCertificateErrorBadIdentity) {
        [r addObject:@"it was made for a different site"];
    }
    if (errors & WebCertificateErrorNotActivated) {
        [r addObject:@"it is not valid yet"];
    }
    if (errors & WebCertificateErrorExpired) {
        [r addObject:@"it has expired"];
    }
    if (errors & WebCertificateErrorRevoked) {
        [r addObject:@"it has been revoked"];
    }
    if (errors & WebCertificateErrorInsecure) {
        [r addObject:@"it uses weak encryption"];
    }
    if (![r count]) {
        [r addObject:@"it could not be checked"];
    }
    return [r componentsJoinedByString:@", and "];
}

static NSString *summaryOf(WebView *view)
{
    NSString *host = hostOf(view);
    WebCertificate *c = [view serverCertificate];

    switch (stateOf(view)) {
    case CSNotSecure:
        return [NSString stringWithFormat:@"The connection to %@ is not encrypted. Others on the "
                   @"network could read or change what you send and see, so do not enter "
                   @"passwords or card numbers here.", host];
    case CSSecure:
        return [NSString stringWithFormat:@"The connection to %@ is encrypted, and %@ vouches "
                   @"that you are connected to %@.", host,
                   [[c issuer] subjectAttribute:@"O"] ?: [c issuerAttribute:@"O"] ?: @"an authority",
                   host];
    case CSVerified:
        return [NSString stringWithFormat:@"The connection to %@ is encrypted, and %@ has checked "
                   @"that the site is run by %@.", host,
                   [c issuerAttribute:@"O"] ?: @"an authority",
                   [c subjectAttribute:@"O"] ?: @"the organization named in its certificate"];
    case CSBroken:
        if ([view certificateErrors]) {
            return [NSString stringWithFormat:@"The certificate of %@ cannot be trusted: %@. "
                       @"You chose to visit the site anyway.", host,
                       reasonsFor([view certificateErrors])];
        }
        return [NSString stringWithFormat:@"The connection to %@ is encrypted, but parts of this "
                   @"page were loaded without encryption, so others could have changed them.", host];
    case CSNone:
        break;
    }
    return @"This page did not come over the network.";
}

void CSUpdateLock(NSButton *lock, WebView *view)
{
    CGFloat side = METRICS_BEVEL_ICON_SIDE;
    NSImage *image = nil;
    NSString *tip = nil;

    switch (stateOf(view)) {
    case CSNone:
        break;
    case CSNotSecure:
        image = BGGlyphImageInColor(BGLockOpen, side, [NSColor grayColor]);
        tip = @"Not secure";
        break;
    case CSSecure:
        image = BGGlyphImage(BGLock, side);
        tip = @"Secure connection";
        break;
    case CSVerified:
        image = BGGlyphImageInColor(BGLock, side,
                                    [NSColor colorWithCalibratedRed:0.1 green:0.55 blue:0.15 alpha:1.0]);
        tip = [NSString stringWithFormat:@"Secure connection to %@",
                  [[view serverCertificate] subjectAttribute:@"O"]];
        break;
    case CSBroken:
        image = BGGlyphImageInColor(BGLockOpen, side,
                                    [NSColor colorWithCalibratedRed:0.8 green:0.1 blue:0.1 alpha:1.0]);
        tip = @"Not fully secure";
        break;
    }
    [lock setImage:image];
    [lock setEnabled:image != nil];
    [lock setToolTip:tip];
    /* Not drawn beside the image, but what the lock is called for
       assistive tools and UI tests. */
    [lock setTitle:tip ? tip : @""];
}

/* ---- the certificate sheet ---- */

static NSString *describe(WebCertificate *c)
{
    NSDateFormatter *f = [[[NSDateFormatter alloc] init] autorelease];
    NSMutableString *s = [NSMutableString string];
    NSArray *names = [c DNSNames];

    [f setDateStyle:NSDateFormatterLongStyle];
    [f setTimeStyle:NSDateFormatterShortStyle];
    [s appendFormat:@"Issued to\n    %@\n\n", [c subjectName]];
    [s appendFormat:@"Issued by\n    %@\n\n", [c issuerName]];
    [s appendFormat:@"Valid from\n    %@\nuntil\n    %@\n\n",
        [f stringFromDate:[c notValidBefore]], [f stringFromDate:[c notValidAfter]]];
    if ([names count]) {
        [s appendFormat:@"For the sites\n    %@\n\n", [names componentsJoinedByString:@"\n    "]];
    }
    [s appendFormat:@"SHA-256 fingerprint\n    %@\n", [c SHA256Fingerprint]];
    return s;
}

@interface CSCertificatePanel : NSPanel
{
    NSArray *_chain;
    NSTextView *_details;
}
@end

@implementation CSCertificatePanel

- (id)initWithView:(WebView *)view certificate:(WebCertificate *)certificate
           summary:(NSString *)summary
{
    CGFloat w = 520.0, h = 440.0, m = METRICS_CONTENT_SIDE_MARGIN, inner = w - 2 * m;
    NSMutableArray *chain = [NSMutableArray array];
    NSTextField *text = [[[NSTextField alloc] init] autorelease];
    NSPopUpButton *pick;
    NSScrollView *scroll;
    NSButton *done;
    WebCertificate *c;
    CGFloat textH, y;

    (void)view;
    self = [super initWithContentRect:NSMakeRect(0, 0, w, h)
                            styleMask:NSTitledWindowMask
                              backing:NSBackingStoreBuffered
                                defer:YES];
    if (!self) {
        return nil;
    }
    [self setTitle:@"Certificate"];
    for (c = certificate; c; c = [c issuer]) {
        [chain addObject:c];
    }
    _chain = [chain retain];

    done = [[[NSButton alloc] initWithFrame:NSMakeRect(w - m - METRICS_BUTTON_MIN_WIDTH,
        METRICS_CONTENT_BOTTOM_MARGIN, METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT)] autorelease];
    [done setTitle:@"Done"];
    [done setKeyEquivalent:@"\r"];
    [done setTarget:self];
    [done setAction:@selector(done:)];
    [[self contentView] addSubview:done];

    [text setStringValue:summary];
    [text setEditable:NO];
    [text setSelectable:NO];
    [text setBezeled:NO];
    [text setBordered:NO];
    [text setDrawsBackground:NO];
    [[text cell] setWraps:YES];
    textH = [[text cell] cellSizeForBounds:NSMakeRect(0, 0, inner, 10000)].height;
    [text setFrame:NSMakeRect(m, h - METRICS_CONTENT_TOP_MARGIN - textH, inner, textH)];
    [[self contentView] addSubview:text];

    y = NSMinY([text frame]) - METRICS_BUTTON_VERT_INTERSPACE - METRICS_BUTTON_HEIGHT;
    pick = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(m, y, inner, METRICS_BUTTON_HEIGHT)
                                       pullsDown:NO] autorelease];
    for (c in chain) {
        NSString *name = [c subjectAttribute:@"CN"] ?: [c subjectAttribute:@"O"] ?: [c subjectName];
        /* Through the menu, which keeps two certificates of the same name
           apart; the pop-up's own method would merge them. */
        [[pick menu] addItemWithTitle:name action:NULL keyEquivalent:@""];
    }
    [pick selectItemAtIndex:0];
    [pick setTarget:self];
    [pick setAction:@selector(pick:)];
    [[self contentView] addSubview:pick];

    y -= METRICS_BUTTON_VERT_INTERSPACE;
    scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(m,
        METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT + METRICS_BUTTON_VERT_INTERSPACE,
        inner, y - (METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT
                    + METRICS_BUTTON_VERT_INTERSPACE))] autorelease];
    [scroll setHasVerticalScroller:YES];
    [scroll setBorderType:NSBezelBorder];
    _details = [[NSTextView alloc] initWithFrame:[[scroll contentView] bounds]];
    [_details setEditable:NO];
    [_details setFont:[NSFont userFixedPitchFontOfSize:11.0]];
    [_details setAutoresizingMask:NSViewWidthSizable];
    [scroll setDocumentView:_details];
    [[self contentView] addSubview:scroll];
    [self pick:pick];
    return self;
}

- (void)dealloc
{
    [_chain release];
    [_details release];
    [super dealloc];
}

- (void)pick:(id)sender
{
    NSInteger i = [sender indexOfSelectedItem];

    if (i >= 0 && i < (NSInteger)[_chain count]) {
        [_details setString:describe([_chain objectAtIndex:i])];
    }
}

- (void)done:(id)sender
{
    (void)sender;
    [NSApp endSheet:self];
}

@end

@interface CSSheetEnder : NSObject
@end

@implementation CSSheetEnder
+ (void)sheetDidEnd:(NSWindow *)sheet returnCode:(NSInteger)code contextInfo:(void *)info
{
    (void)code;
    (void)info;
    [sheet orderOut:nil];
    [sheet autorelease];
}
@end

static void showCertificate(WebView *view, WebCertificate *certificate, NSString *summary,
                            NSWindow *window)
{
    CSCertificatePanel *panel;

    if (!certificate) {
        NSRunAlertPanel(@"Connection", @"%@", @"OK", nil, nil, summary);
        return;
    }
    panel = [[CSCertificatePanel alloc] initWithView:view certificate:certificate summary:summary];
    [panel setReleasedWhenClosed:NO];
    /* Window-modal: beginSheet: returns at once, the panel goes when the
       sheet has ended. */
    [NSApp beginSheet:panel modalForWindow:window modalDelegate:[CSSheetEnder class]
       didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:) contextInfo:NULL];
}

void CSShowCertificate(WebView *view, NSWindow *window)
{
    showCertificate(view, [view serverCertificate], summaryOf(view), window);
}

/* ---- the warning ---- */

@interface CSWarning : NSObject
{
@public
    WebView *view;
    WebCertificate *certificate;
    NSUInteger errors;
    NSString *url;
    NSWindow *window;
}
@end

@implementation CSWarning

- (void)dealloc
{
    [view release];
    [certificate release];
    [url release];
    [window release];
    [super dealloc];
}

- (NSString *)host
{
    return [[NSURL URLWithString:url] host];
}

- (void)show
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];

    [alert setMessageText:@"This connection is not private"];
    [alert setInformativeText:[NSString stringWithFormat:
        @"The certificate of %@ cannot be trusted: %@. Someone may be trying to "
        @"read or change what you send to it, such as passwords or card numbers.",
        [self host], reasonsFor(errors)]];
    [alert addButtonWithTitle:@"Go Back"];
    [alert addButtonWithTitle:@"Show Certificate"];
    [alert addButtonWithTitle:@"Visit Anyway"];
    [self retain];
    [alert beginSheetModalForWindow:window modalDelegate:self
                     didEndSelector:@selector(alertDidEnd:returnCode:contextInfo:)
                        contextInfo:NULL];
}

- (void)alertDidEnd:(NSAlert *)alert returnCode:(NSInteger)code contextInfo:(void *)info
{
    (void)info;
    [[alert window] orderOut:nil];
    if (code == NSAlertSecondButtonReturn) {
        /* After the certificate, the question is still open. */
        showCertificate(view, certificate, [NSString stringWithFormat:
            @"The certificate of %@ cannot be trusted: %@.", [self host], reasonsFor(errors)],
            window);
        [self performSelector:@selector(showAfterCertificate) withObject:nil afterDelay:0];
    } else if (code == NSAlertThirdButtonReturn) {
        [view allowCertificate:certificate forHost:[self host]];
        [view setMainFrameURL:url];
    } else if ([view canGoBack]) {
        [view goBack:nil];
    }
    [self release];
}

/* Asked again once the certificate sheet is gone. */
- (void)showAfterCertificate
{
    if ([window attachedSheet]) {
        [self performSelector:@selector(showAfterCertificate) withObject:nil afterDelay:0.2];
        return;
    }
    [self show];
}

@end

void CSWarnAboutCertificate(WebView *view, WebCertificate *certificate, NSUInteger errors,
                            NSString *url, NSWindow *window)
{
    CSWarning *w = [[[CSWarning alloc] init] autorelease];

    w->view = [view retain];
    w->certificate = [certificate retain];
    w->errors = errors;
    w->url = [url copy];
    w->window = [window retain];
    [w show];
}
