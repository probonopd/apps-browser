/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "WebMIDI.h"

#include "WebMIDIBytes.h"
#include "WebMIDIPorts.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* The bridge's world and handler; the page's own scripts can reach neither. */
static NSString *const kWorld = @"BrowserWebMIDI";
static NSString *const kHandler = @"browserWebMIDI";

#define MAX_PORTS 64
/* A poll the page left waiting is answered empty after this long, and a
 * session whose page does not poll again within kSessionTimeout is taken to
 * be gone (its frame was removed without a pagehide). */
static const NSTimeInterval kPollTimeout = 25.0;
static const NSTimeInterval kSessionTimeout = 15.0;

/* ---- what the reader threads hand to the main thread ----
 * Records of [token][length][bytes] in one buffer, and a byte down a pipe
 * that wakes the run loop: the reader threads run no Objective-C. */

#define QUEUE_MAX (4 * 1024 * 1024)

static pthread_mutex_t queueLock = PTHREAD_MUTEX_INITIALIZER;
static uint8_t *queueBytes;
static size_t queueLength, queueCapacity;
static int queueOverflowed;
static int wakePipe[2] = {-1, -1};

static void enqueue(void *context, const uint8_t *message, size_t length)
{
    uint32_t header[2] = {(uint32_t)(uintptr_t)context, (uint32_t)length};
    size_t need = sizeof header + length;
    int wasEmpty;

    pthread_mutex_lock(&queueLock);
    if (queueLength + need > queueCapacity) {
        size_t capacity = queueCapacity ? queueCapacity : 4096;
        uint8_t *bigger;
        while (capacity < queueLength + need) {
            capacity *= 2;
        }
        bigger = capacity <= QUEUE_MAX ? realloc(queueBytes, capacity) : NULL;
        if (bigger == NULL) {
            /* The main thread is not keeping up: drop rather than grow
             * without end. */
            queueOverflowed = 1;
            pthread_mutex_unlock(&queueLock);
            return;
        }
        queueBytes = bigger;
        queueCapacity = capacity;
    }
    wasEmpty = queueLength == 0;
    memcpy(queueBytes + queueLength, header, sizeof header);
    memcpy(queueBytes + queueLength + sizeof header, message, length);
    queueLength += need;
    pthread_mutex_unlock(&queueLock);
    if (wasEmpty) {
        char b = 0;
        /* A full pipe already wakes the main thread. */
        (void)write(wakePipe[1], &b, 1);
    }
}

/* ---- sessions: one per frame that uses Web MIDI ---- */

@class WMPage;

@interface WMSession : NSObject
{
@public
    NSString *identifier;
    WMPage *page;                   /* unretained: it owns this */
    BOOL granted, sysex;
    BOOL asking;
    NSMutableArray *waiting;        /* requests until the user answered */
    id<WebScriptMessageReply> poll;
    NSDate *pollSince, *lastSeen;
    NSMutableArray *events;
    NSMutableSet *openInputs;       /* port identifiers */
}
- (void)post:(NSDictionary *)event;
- (void)flush;
@end

@interface WMPage : NSObject <WebScriptMessageHandler>
{
@public
    WebView *view;                  /* unretained: it owns this, through its controller */
    NSMutableDictionary *sessions;  /* identifier -> WMSession */
    /* One question at a time: the frames of a page ask together as it
     * loads, and a second question while the first is up would be turned
     * down unseen. Once the first is answered, the next ones usually
     * get the remembered answer without a question. */
    WMSession *questioning;         /* unretained: held by its listener */
    NSMutableArray *askQueue;
}
- (id)initWithView:(WebView *)aView;
- (void)dropSession:(WMSession *)session;
@end

/* ---- the ports, shared by every page ---- */

@interface WMHub : NSObject <RunLoopEvents>
{
    NSArray *inputs, *outputs;      /* NSDictionary of id, name, manufacturer, version */
    NSString *failure;              /* why the backend cannot list ports */
    NSMutableArray *pages;          /* NSValue of unretained WMPage */
    NSMutableDictionary *openInputs;    /* id -> NSValue of WMInput * */
    NSMutableDictionary *inputTokens;   /* NSNumber token -> id */
    NSMutableDictionary *inputErrors;   /* id -> why it did not open */
    NSMutableDictionary *openOutputs;   /* id -> NSValue of WMOutput * */
    uint32_t nextToken;
    NSTimer *timer;
}
+ (WMHub *)sharedHub;
- (void)addPage:(WMPage *)page;
- (void)removePage:(WMPage *)page;
/* Lists the ports again; nil, or why they cannot be listed. */
- (NSString *)refresh;
- (NSDictionary *)portsWithSysex:(BOOL)sysex;
/* Opens and closes inputs so that exactly those some session wants are open. */
- (void)reconcile;
- (NSString *)errorOfInput:(NSString *)identifier;
- (BOOL)isInputOpen:(NSString *)identifier;
- (BOOL)hasInput:(NSString *)identifier;
/* nil, or the error to reject with. */
- (NSString *)send:(NSData *)bytes to:(NSString *)identifier;
- (void)sessionsChanged;
@end

static NSDictionary *portDictionary(const WMPortInfo *p)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSString stringWithUTF8String:p->identifier], @"id",
        [NSString stringWithUTF8String:p->name], @"name",
        [NSString stringWithUTF8String:p->manufacturer], @"manufacturer",
        @"", @"version", nil];
}

static NSArray *portList(int (*list)(WMPortInfo *, size_t, char *, size_t), NSString **failure)
{
    WMPortInfo ports[MAX_PORTS];
    char error[256] = "";
    int n = list(ports, MAX_PORTS, error, sizeof error);
    NSMutableArray *a;
    int i;

    if (n < 0) {
        *failure = [NSString stringWithFormat:@"%s (%s)", error, WMBackendName()];
        return nil;
    }
    a = [NSMutableArray array];
    for (i = 0; i < n && i < MAX_PORTS; i++) {
        [a addObject:portDictionary(&ports[i])];
    }
    return a;
}

static NSArray *bytesArray(const uint8_t *bytes, size_t length)
{
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:length];
    size_t i;

    for (i = 0; i < length; i++) {
        [a addObject:[NSNumber numberWithUnsignedChar:bytes[i]]];
    }
    return a;
}

static NSArray *runLoopModes(void)
{
    /* MIDI goes on while a menu is open or a sheet is up. */
    return [NSArray arrayWithObjects:NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                     NSEventTrackingRunLoopMode, nil];
}

@implementation WMHub

+ (WMHub *)sharedHub
{
    static WMHub *hub;

    if (!hub) {
        hub = [[WMHub alloc] init];
    }
    return hub;
}

- (id)init
{
    NSEnumerator *e;
    NSString *mode;

    if (!(self = [super init])) {
        return nil;
    }
    pages = [[NSMutableArray alloc] init];
    openInputs = [[NSMutableDictionary alloc] init];
    inputTokens = [[NSMutableDictionary alloc] init];
    inputErrors = [[NSMutableDictionary alloc] init];
    openOutputs = [[NSMutableDictionary alloc] init];
    inputs = [[NSArray alloc] init];
    outputs = [[NSArray alloc] init];
    if (pipe(wakePipe) != 0) {
        [NSException raise:NSInternalInconsistencyException
                    format:@"Web MIDI: no pipe: %s", strerror(errno)];
    }
    fcntl(wakePipe[0], F_SETFL, O_NONBLOCK);
    fcntl(wakePipe[1], F_SETFL, O_NONBLOCK);
    fcntl(wakePipe[0], F_SETFD, FD_CLOEXEC);
    fcntl(wakePipe[1], F_SETFD, FD_CLOEXEC);
    e = [runLoopModes() objectEnumerator];
    while ((mode = [e nextObject])) {
        [[NSRunLoop currentRunLoop] addEvent:(void *)(intptr_t)wakePipe[0] type:ET_RDESC
                                     watcher:self forMode:mode];
    }
    return self;
}

- (void)addPage:(WMPage *)page
{
    [pages addObject:[NSValue valueWithNonretainedObject:page]];
}

- (void)removePage:(WMPage *)page
{
    [pages removeObject:[NSValue valueWithNonretainedObject:page]];
    [self sessionsChanged];
}

- (NSArray *)sessions
{
    NSMutableArray *all = [NSMutableArray array];
    NSEnumerator *e = [pages objectEnumerator];
    NSValue *v;

    while ((v = [e nextObject])) {
        [all addObjectsFromArray:[((WMPage *)[v nonretainedObjectValue])->sessions allValues]];
    }
    return all;
}

- (NSString *)refresh
{
    NSString *why = nil;
    NSArray *newInputs = portList(WMListInputs, &why);
    NSArray *newOutputs = newInputs ? portList(WMListOutputs, &why) : nil;
    NSEnumerator *e;
    WMSession *s;
    NSString *identifier;

    if (!newOutputs) {
        if (![why isEqualToString:failure]) {
            NSLog(@"Web MIDI: cannot list the MIDI ports: %@", why);
        }
        ASSIGN(failure, why);
        return failure;
    }
    DESTROY(failure);
    if ([newInputs isEqual:inputs] && [newOutputs isEqual:outputs]) {
        return nil;
    }
    ASSIGN(inputs, newInputs);
    ASSIGN(outputs, newOutputs);
    /* An output that went away is opened anew if it comes back: its
     * device node or sequencer client is another one by then. */
    e = [[openOutputs allKeys] objectEnumerator];
    while ((identifier = [e nextObject])) {
        if (![[outputs valueForKey:@"id"] containsObject:identifier]) {
            WMOutputClose([[openOutputs objectForKey:identifier] pointerValue]);
            [openOutputs removeObjectForKey:identifier];
        }
    }
    [self reconcile];
    e = [[self sessions] objectEnumerator];
    while ((s = [e nextObject])) {
        if (s->granted) {
            NSMutableDictionary *event =
                [NSMutableDictionary dictionaryWithDictionary:[self portsWithSysex:s->sysex]];
            [event setObject:@"ports" forKey:@"event"];
            [s post:event];
        }
    }
    return nil;
}

- (NSDictionary *)portsWithSysex:(BOOL)sysex
{
    return [NSDictionary dictionaryWithObjectsAndKeys:inputs, @"inputs", outputs, @"outputs",
                                                      [NSNumber numberWithBool:sysex],
                                                      @"sysexEnabled", nil];
}

- (BOOL)hasInput:(NSString *)identifier
{
    return [[inputs valueForKey:@"id"] containsObject:identifier];
}

- (BOOL)isInputOpen:(NSString *)identifier
{
    return [openInputs objectForKey:identifier] != nil;
}

- (NSString *)errorOfInput:(NSString *)identifier
{
    return [inputErrors objectForKey:identifier];
}

- (void)reconcile
{
    NSMutableSet *wanted = [NSMutableSet set];
    NSEnumerator *e = [[self sessions] objectEnumerator];
    WMSession *s;
    NSString *identifier;
    NSNumber *token;

    while ((s = [e nextObject])) {
        if (s->granted) {
            [wanted unionSet:s->openInputs];
        }
    }
    [wanted intersectSet:[NSSet setWithArray:[inputs valueForKey:@"id"]]];
    e = [[inputTokens allKeys] objectEnumerator];
    while ((token = [e nextObject])) {
        identifier = [inputTokens objectForKey:token];
        if (![wanted containsObject:identifier]) {
            WMInputClose([[openInputs objectForKey:identifier] pointerValue]);
            [openInputs removeObjectForKey:identifier];
            [inputTokens removeObjectForKey:token];
        }
    }
    e = [wanted objectEnumerator];
    while ((identifier = [e nextObject])) {
        char error[256] = "";
        WMInput *in;
        if ([openInputs objectForKey:identifier]) {
            continue;
        }
        token = [NSNumber numberWithUnsignedInt:++nextToken];
        in = WMInputOpen([identifier UTF8String], enqueue, (void *)(uintptr_t)nextToken,
                         error, sizeof error);
        if (!in) {
            NSLog(@"Web MIDI: cannot open the input %@: %s", identifier, error);
            [inputErrors setObject:[NSString stringWithUTF8String:error] forKey:identifier];
            continue;
        }
        [inputErrors removeObjectForKey:identifier];
        [openInputs setObject:[NSValue valueWithPointer:in] forKey:identifier];
        [inputTokens setObject:identifier forKey:token];
    }
}

- (NSString *)send:(NSData *)bytes to:(NSString *)identifier
{
    char error[256] = "";
    WMOutput *out = [[openOutputs objectForKey:identifier] pointerValue];

    if (![[outputs valueForKey:@"id"] containsObject:identifier]) {
        return @"InvalidStateError: the MIDI output is not connected";
    }
    if (!out) {
        out = WMOutputOpen([identifier UTF8String], error, sizeof error);
        if (!out) {
            NSLog(@"Web MIDI: cannot open the output %@: %s", identifier, error);
            return [NSString stringWithFormat:@"InvalidAccessError: %s", error];
        }
        [openOutputs setObject:[NSValue valueWithPointer:out] forKey:identifier];
    }
    if (WMOutputSend(out, [bytes bytes], [bytes length], error, sizeof error) != 0) {
        NSLog(@"Web MIDI: cannot send to %@: %s", identifier, error);
        return [NSString stringWithFormat:@"InvalidStateError: %s", error];
    }
    return nil;
}

/* The timer runs while a page uses Web MIDI: it notices ports coming and
 * going (polling: none of the backends is asked to announce them) and
 * pages that went without saying so. */
- (void)tick:(NSTimer *)t
{
    NSDate *now = [NSDate date];
    NSEnumerator *e = [[self sessions] objectEnumerator];
    WMSession *s;

    (void)t;
    while ((s = [e nextObject])) {
        if (s->poll && [now timeIntervalSinceDate:s->pollSince] > kPollTimeout) {
            [s flush];
            [s->poll replyWithObject:[NSArray array]];
            DESTROY(s->poll);
            ASSIGN(s->lastSeen, now);
        } else if (!s->poll && !s->asking
                   && [now timeIntervalSinceDate:s->lastSeen] > kSessionTimeout) {
            [s->page dropSession:s];
        }
    }
    [self refresh];
}

- (void)sessionsChanged
{
    NSArray *all = [self sessions];
    BOOL anyGranted = NO;
    NSEnumerator *e = [all objectEnumerator];
    WMSession *s;

    [self reconcile];
    while ((s = [e nextObject])) {
        anyGranted = anyGranted || s->granted;
    }
    if (!anyGranted) {
        NSEnumerator *o = [openOutputs objectEnumerator];
        NSValue *v;
        while ((v = [o nextObject])) {
            WMOutputClose([v pointerValue]);
        }
        [openOutputs removeAllObjects];
    }
    if ([all count] && !timer) {
        NSEnumerator *m = [runLoopModes() objectEnumerator];
        NSString *mode;
        timer = [[NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(tick:)
                                       userInfo:nil repeats:YES] retain];
        while ((mode = [m nextObject])) {
            [[NSRunLoop currentRunLoop] addTimer:timer forMode:mode];
        }
    } else if (![all count] && timer) {
        [timer invalidate];
        DESTROY(timer);
    }
}

/* Messages from the reader threads, to the sessions that listen to their
 * port. */
- (void)receivedEvent:(void *)data type:(RunLoopEventType)type extra:(void *)extra
              forMode:(NSString *)mode
{
    char drain[64];
    uint8_t *bytes;
    size_t length, at = 0;
    int overflowed;
    NSArray *all = [self sessions];
    NSMutableSet *touched = [NSMutableSet set];

    (void)data;
    (void)type;
    (void)extra;
    (void)mode;
    while (read(wakePipe[0], drain, sizeof drain) > 0) {
    }
    pthread_mutex_lock(&queueLock);
    bytes = queueBytes;
    length = queueLength;
    overflowed = queueOverflowed;
    queueBytes = NULL;
    queueLength = queueCapacity = 0;
    queueOverflowed = 0;
    pthread_mutex_unlock(&queueLock);
    if (overflowed) {
        NSLog(@"Web MIDI: input came faster than pages took it; some was dropped");
    }
    while (at + 2 * sizeof(uint32_t) <= length) {
        uint32_t header[2];
        NSString *identifier;
        const uint8_t *m;
        NSDictionary *event = nil;
        NSEnumerator *e;
        WMSession *s;

        memcpy(header, bytes + at, sizeof header);
        m = bytes + at + sizeof header;
        at += sizeof header + header[1];
        identifier = [inputTokens objectForKey:[NSNumber numberWithUnsignedInt:header[0]]];
        if (!identifier) {
            continue;   /* closed since */
        }
        e = [all objectEnumerator];
        while ((s = [e nextObject])) {
            if (!s->granted || ![s->openInputs containsObject:identifier]
                || (WMIsSysex(m, header[1]) && !s->sysex)) {
                continue;
            }
            if (!event) {
                event = [NSDictionary dictionaryWithObjectsAndKeys:@"message", @"event",
                                      identifier, @"port", bytesArray(m, header[1]), @"data",
                                      nil];
            }
            [s->events addObject:event];
            [touched addObject:s];
        }
    }
    free(bytes);
    [touched makeObjectsPerformSelector:@selector(flush)];
}

@end

/* ---- permission ---- */

@interface WMPermissionListener : NSObject <WebPermissionDecisionListener>
{
    void (^answer)(BOOL);
}
- (id)initWithAnswer:(void (^)(BOOL))block;
@end

@implementation WMPermissionListener

- (id)initWithAnswer:(void (^)(BOOL))block
{
    if ((self = [super init])) {
        answer = Block_copy(block);
    }
    return self;
}

- (void)_answer:(BOOL)allowed
{
    if (answer) {
        void (^block)(BOOL) = answer;
        answer = NULL;
        block(allowed);
        Block_release(block);
    }
}

- (void)allow { [self _answer:YES]; }
- (void)deny  { [self _answer:NO]; }

- (void)dealloc
{
    /* Never answered: no. */
    [self _answer:NO];
    [super dealloc];
}

@end

@implementation WMSession

- (void)dealloc
{
    if (poll) {
        [poll replyWithErrorMessage:@"InvalidStateError: MIDI access ended"];
    }
    [(id)poll release];
    [identifier release];
    [waiting release];
    [pollSince release];
    [lastSeen release];
    [events release];
    [openInputs release];
    [super dealloc];
}

- (void)post:(NSDictionary *)event
{
    [events addObject:event];
    [self flush];
}

/* Hands what has come to the page's waiting poll. */
- (void)flush
{
    if (poll && [events count]) {
        [poll replyWithObject:[[events copy] autorelease]];
        [events removeAllObjects];
        DESTROY(poll);
        ASSIGN(lastSeen, [NSDate date]);
    }
}

@end

/* "https://example.org", "http://localhost:8000": as a page's
 * location.origin gives it; nil for one without (file:, about:). */
static NSString *originOfURL(NSURL *url)
{
    NSString *scheme = [[url scheme] lowercaseString];
    NSString *host = [[url host] lowercaseString];
    NSNumber *port = [url port];

    if (!host || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"])) {
        return nil;
    }
    if ([host rangeOfString:@":"].location != NSNotFound && ![host hasPrefix:@"["]) {
        host = [NSString stringWithFormat:@"[%@]", host];
    }
    if (port && !(([scheme isEqualToString:@"http"] && [port intValue] == 80)
                  || ([scheme isEqualToString:@"https"] && [port intValue] == 443))) {
        return [NSString stringWithFormat:@"%@://%@:%@", scheme, host, port];
    }
    return [NSString stringWithFormat:@"%@://%@", scheme, host];
}

/* A secure context: https, or this computer. */
static BOOL isTrustworthy(NSURL *url)
{
    NSString *host = [[url host] lowercaseString];

    if ([[[url scheme] lowercaseString] isEqualToString:@"https"]) {
        return YES;
    }
    return [host isEqualToString:@"localhost"] || [host hasSuffix:@".localhost"]
        || [host isEqualToString:@"127.0.0.1"] || [host isEqualToString:@"::1"]
        || [host isEqualToString:@"[::1]"];
}

static NSString *errorString(NSString *name, NSString *message)
{
    return [NSString stringWithFormat:@"%@: %@", name, message];
}

@implementation WMPage

- (id)initWithView:(WebView *)aView
{
    if ((self = [super init])) {
        view = aView;
        sessions = [[NSMutableDictionary alloc] init];
        askQueue = [[NSMutableArray alloc] init];
        [[WMHub sharedHub] addPage:self];
    }
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [sessions release];
    [askQueue release];
    [[WMHub sharedHub] removePage:self];
    [super dealloc];
}

- (void)dropSession:(WMSession *)session
{
    [[session retain] autorelease];
    [askQueue removeObjectIdenticalTo:session];
    [sessions removeObjectForKey:session->identifier];
    [[WMHub sharedHub] sessionsChanged];
}

- (void)answer:(id<WebScriptMessageReply>)reply session:(WMSession *)s wantsSysex:(BOOL)sysex
{
    if (!s->granted || (sysex && !s->sysex)) {
        [reply replyWithErrorMessage:errorString(@"NotAllowedError",
                                                 @"MIDI access was not allowed")];
        return;
    }
    /* Each MIDIAccess has sysex as it was asked for, whatever the frame has. */
    [reply replyWithObject:[[WMHub sharedHub] portsWithSysex:sysex]];
}

/* Sent from the run loop: the delegate may put up a sheet, which it must not
 * from inside WebKit. */
- (void)askNext
{
    WMSession *s;

    if (questioning || ![askQueue count]) {
        return;
    }
    s = [[[askQueue objectAtIndex:0] retain] autorelease];
    [askQueue removeObjectAtIndex:0];
    questioning = s;
    [self ask:s];
}

- (void)ask:(WMSession *)s
{
    id delegate = [view uiDelegate];
    NSString *origin = originOfURL([NSURL URLWithString:[view mainFrameURL]]);
    BOOL wantsSysex = NO;
    NSEnumerator *e = [s->waiting objectEnumerator];
    NSArray *request;
    WebPermissions permissions;
    WMPermissionListener *listener;

    while ((request = [e nextObject])) {
        wantsSysex = wantsSysex || [[request objectAtIndex:1] boolValue];
    }
    permissions = WebPermissionMIDI | (wantsSysex ? WebPermissionMIDISysEx : 0);
    listener = [[[WMPermissionListener alloc] initWithAnswer:^(BOOL allowed) {
        NSArray *answered = [[s->waiting copy] autorelease];
        NSEnumerator *r = [answered objectEnumerator];
        NSArray *one;

        s->asking = NO;
        [s->waiting removeAllObjects];
        if (questioning == s) {
            questioning = nil;
            [self performSelector:@selector(askNext) withObject:nil afterDelay:0];
        }
        if (allowed) {
            s->granted = YES;
            s->sysex = s->sysex || wantsSysex;
        }
        ASSIGN(s->lastSeen, [NSDate date]);
        while ((one = [r nextObject])) {
            [self answer:[one objectAtIndex:0] session:s wantsSysex:[[one objectAtIndex:1] boolValue]];
        }
        [[WMHub sharedHub] sessionsChanged];
        [s release];
    }] autorelease];

    [s retain];   /* until answered */
    if (!origin || ![delegate respondsToSelector:
                         @selector(webView:decidePermissions:forOrigin:decisionListener:)]) {
        [listener deny];
        return;
    }
    [delegate webView:view decidePermissions:permissions forOrigin:origin decisionListener:listener];
}

- (void)request:(NSDictionary *)body session:(WMSession *)s reply:(id<WebScriptMessageReply>)reply
{
    BOOL wantsSysex = [[body objectForKey:@"sysex"] boolValue];
    NSString *failure = [[WMHub sharedHub] refresh];

    if (failure) {
        [reply replyWithErrorMessage:errorString(@"NotSupportedError", failure)];
        return;
    }
    if (s->granted && (!wantsSysex || s->sysex)) {
        [self answer:reply session:s wantsSysex:wantsSysex];
        return;
    }
    [s->waiting addObject:[NSArray arrayWithObjects:reply,
                                   [NSNumber numberWithBool:wantsSysex], nil]];
    if (!s->asking) {
        s->asking = YES;
        [askQueue addObject:s];
        [self performSelector:@selector(askNext) withObject:nil afterDelay:0];
    }
}

- (void)open:(NSString *)port session:(WMSession *)s reply:(id<WebScriptMessageReply>)reply
{
    WMHub *hub = [WMHub sharedHub];

    if (![hub hasInput:port]) {
        [reply replyWithErrorMessage:errorString(@"InvalidAccessError",
                                                 @"no such MIDI input")];
        return;
    }
    [s->openInputs addObject:port];
    [hub reconcile];
    if (![hub isInputOpen:port]) {
        [s->openInputs removeObject:port];
        [reply replyWithErrorMessage:errorString(@"InvalidAccessError", [hub errorOfInput:port])];
        return;
    }
    [reply replyWithObject:[NSNumber numberWithBool:YES]];
}

- (void)send:(NSDictionary *)body session:(WMSession *)s reply:(id<WebScriptMessageReply>)reply
{
    NSArray *data = [body objectForKey:@"data"];
    NSMutableData *bytes = [NSMutableData dataWithCapacity:[data count]];
    NSString *failure;
    NSUInteger i;

    if (![data isKindOfClass:[NSArray class]]) {
        [reply replyWithErrorMessage:errorString(@"TypeError", @"no MIDI data")];
        return;
    }
    for (i = 0; i < [data count]; i++) {
        id n = [data objectAtIndex:i];
        uint8_t b;
        if (![n isKindOfClass:[NSNumber class]] || [n intValue] < 0 || [n intValue] > 255
            || [n doubleValue] != [n intValue]) {
            [reply replyWithErrorMessage:errorString(@"TypeError", @"MIDI data must be bytes")];
            return;
        }
        b = (uint8_t)[n intValue];
        [bytes appendBytes:&b length:1];
    }
    /* The page checked this too, but the page's check is the page's. */
    switch (WMCheckOutgoing([bytes bytes], [bytes length], s->sysex)) {
    case WMCheckInvalid:
        [reply replyWithErrorMessage:errorString(@"TypeError", @"not a valid MIDI message")];
        return;
    case WMCheckSysexDenied:
        [reply replyWithErrorMessage:errorString(@"InvalidAccessError",
                                                 @"system exclusive messages need sysex access")];
        return;
    case WMCheckOK:
        break;
    }
    failure = [[WMHub sharedHub] send:bytes to:[body objectForKey:@"port"]];
    if (failure) {
        [reply replyWithErrorMessage:failure];
        return;
    }
    [reply replyWithObject:[NSNumber numberWithBool:YES]];
}

- (void)userContentController:(WebUserContentController *)controller
      didReceiveScriptMessage:(WebScriptMessage *)message
                        reply:(id<WebScriptMessageReply>)reply
{
    NSDictionary *body = [message body];
    NSString *op, *sessionId, *port;
    NSURL *top = [NSURL URLWithString:[view mainFrameURL]];
    WMSession *s;

    (void)controller;
    if (![body isKindOfClass:[NSDictionary class]]) {
        [reply replyWithErrorMessage:errorString(@"TypeError", @"bad Web MIDI message")];
        return;
    }
    op = [body objectForKey:@"op"];
    sessionId = [body objectForKey:@"session"];
    port = [body objectForKey:@"port"];
    if (![op isKindOfClass:[NSString class]] || ![sessionId isKindOfClass:[NSString class]]
        || (port && ![port isKindOfClass:[NSString class]])) {
        [reply replyWithErrorMessage:errorString(@"TypeError", @"bad Web MIDI message")];
        return;
    }
    s = [sessions objectForKey:sessionId];
    if ([op isEqualToString:@"bye"]) {
        if (s) {
            [self dropSession:s];
        }
        [reply replyWithObject:nil];
        return;
    }
    if (!s) {
        NSString *origin = [body objectForKey:@"origin"];
        if (![op isEqualToString:@"request"]) {
            [reply replyWithErrorMessage:errorString(@"InvalidStateError", @"no MIDI access")];
            return;
        }
        /* A frame of another site would use what the user allowed the
         * page's site; the bridge's origin is the frame's own, which the
         * page cannot change. */
        if (!isTrustworthy(top) || ![origin isKindOfClass:[NSString class]]
            || ![origin isEqualToString:originOfURL(top)]) {
            [reply replyWithErrorMessage:errorString(@"SecurityError",
                @"MIDI is for secure pages and frames of the page's own site")];
            return;
        }
        s = [[[WMSession alloc] init] autorelease];
        s->identifier = [sessionId copy];
        s->page = self;
        s->waiting = [[NSMutableArray alloc] init];
        s->events = [[NSMutableArray alloc] init];
        s->openInputs = [[NSMutableSet alloc] init];
        [sessions setObject:s forKey:sessionId];
        [[WMHub sharedHub] sessionsChanged];
    }
    ASSIGN(s->lastSeen, [NSDate date]);

    if ([op isEqualToString:@"request"]) {
        [self request:body session:s reply:reply];
        return;
    }
    if (!s->granted) {
        [reply replyWithErrorMessage:errorString(@"InvalidStateError", @"no MIDI access")];
        return;
    }
    if ([op isEqualToString:@"poll"]) {
        /* One poll per session; an earlier one still waiting is answered
         * empty. */
        if (s->poll) {
            [s->poll replyWithObject:[NSArray array]];
        }
        ASSIGN(s->poll, (id)reply);
        ASSIGN(s->pollSince, [NSDate date]);
        [s flush];
    } else if ([op isEqualToString:@"open"]) {
        [self open:port session:s reply:reply];
    } else if ([op isEqualToString:@"close"]) {
        [s->openInputs removeObject:port];
        [[WMHub sharedHub] reconcile];
        [reply replyWithObject:[NSNumber numberWithBool:YES]];
    } else if ([op isEqualToString:@"send"]) {
        [self send:body session:s reply:reply];
    } else {
        [reply replyWithErrorMessage:errorString(@"TypeError", @"unknown Web MIDI call")];
    }
}

@end

static NSString *script(NSString *name)
{
    NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"js"];
    NSString *source = path ? [NSString stringWithContentsOfFile:path
                                                        encoding:NSUTF8StringEncoding
                                                           error:NULL] : nil;

    if (!source) {
        [NSException raise:NSInternalInconsistencyException
                    format:@"Web MIDI: %@.js is missing from Browser's resources", name];
    }
    return source;
}

void WMEnableWebMIDI(WebView *view)
{
    WebUserContentController *content = [view userContentController];
    WMPage *page = [[[WMPage alloc] initWithView:view] autorelease];
    WebUserScript *pageScript, *bridge;

    pageScript = [[[WebUserScript alloc] initWithSource:script(@"WebMIDIPage")
                                          injectionTime:WebUserScriptInjectAtDocumentStart
                                       forMainFrameOnly:NO
                                              worldName:nil] autorelease];
    bridge = [[[WebUserScript alloc] initWithSource:script(@"WebMIDIBridge")
                                      injectionTime:WebUserScriptInjectAtDocumentStart
                                   forMainFrameOnly:NO
                                          worldName:kWorld] autorelease];
    [content addUserScript:pageScript];
    [content addUserScript:bridge];
    [content addScriptMessageHandler:page name:kHandler worldName:kWorld];
}
