/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/WebMIDIBytes.c"

/* What the parser handed on, each message as hex, space separated. */
static NSMutableArray *received;

static void collect(void *context, const uint8_t *m, size_t n)
{
    NSMutableString *s = [NSMutableString string];
    size_t i;

    (void)context;
    for (i = 0; i < n; i++) {
        [s appendFormat:(i ? @" %02X" : @"%02X"), m[i]];
    }
    [received addObject:s];
}

static NSArray *parse(WMParser *p, const uint8_t *bytes, size_t n)
{
    received = [NSMutableArray array];
    WMParserFeed(p, bytes, n, collect, NULL);
    return received;
}

static NSArray *list(NSString *first, ...)
{
    NSMutableArray *a = [NSMutableArray array];
    va_list ap;
    NSString *s;

    va_start(ap, first);
    for (s = first; s; s = va_arg(ap, NSString *)) {
        [a addObject:s];
    }
    va_end(ap);
    return a;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    WMParser p;
    NSArray *want;

    PASS(WMParserInit(&p) == 0, "parser set up");

    {
        const uint8_t b[] = {0x90, 0x3C, 0x64};
        want = list(@"90 3C 64", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "a note on is one message");
    }
    {
        const uint8_t b[] = {0x90, 0x3C, 0x64, 0x3E, 0x00, 0xC1, 0x05, 0x07};
        want = list(@"90 3C 64", @"90 3E 00", @"C1 05", @"C1 07", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "running status is expanded");
    }
    {
        const uint8_t a[] = {0xB0, 0x07};
        const uint8_t b[] = {0x40};
        PASS([parse(&p, a, sizeof a) count] == 0, "half a message waits");
        want = list(@"B0 07 40", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "and completes with the next read");
    }
    {
        const uint8_t b[] = {0x90, 0x3C, 0xF8, 0x64};
        want = list(@"F8", @"90 3C 64", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "real time inside a message comes first");
    }
    {
        const uint8_t b[] = {0xF0, 0x7E, 0x7F, 0xF8, 0x06, 0x01, 0xF7};
        want = list(@"F8", @"F0 7E 7F 06 01 F7", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "system exclusive assembled, real time taken out");
    }
    {
        const uint8_t a[] = {0xF0, 0x43, 0x10};
        const uint8_t b[] = {0x4C, 0x00, 0xF7};
        PASS([parse(&p, a, sizeof a) count] == 0, "system exclusive over two reads waits");
        want = list(@"F0 43 10 4C 00 F7", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "and is one message");
    }
    {
        const uint8_t b[] = {0xF0, 0x43, 0x10, 0x90, 0x3C, 0x64};
        want = list(@"90 3C 64", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want,
                   "system exclusive cut off by a status byte is dropped");
    }
    {
        const uint8_t b[] = {0x3C, 0x64, 0xF7, 0x90, 0x3C, 0x64};
        WMParserReset(&p);
        want = list(@"90 3C 64", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "stray data and end of exclusive are ignored");
    }
    {
        const uint8_t b[] = {0xF2, 0x10, 0x20, 0x30, 0xF6, 0xF1, 0x05};
        want = list(@"F2 10 20", @"F6", @"F1 05", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want,
                   "system common messages, and no running status after them");
    }
    {
        const uint8_t b[] = {0xF4, 0x01, 0xF9, 0xFD, 0xFE};
        want = list(@"FE", nil);
        PASS_EQUAL(parse(&p, b, sizeof b), want, "undefined status bytes are dropped");
    }
    {
        uint8_t *big = malloc(WM_SYSEX_MAX + 10);
        const uint8_t after[] = {0x80, 0x3C, 0x00};
        size_t i;

        big[0] = 0xF0;
        for (i = 1; i < WM_SYSEX_MAX + 9; i++) {
            big[i] = 0x11;
        }
        big[WM_SYSEX_MAX + 9] = 0xF7;
        PASS([parse(&p, big, WM_SYSEX_MAX + 10) count] == 0,
             "system exclusive longer than the limit is dropped whole");
        want = list(@"80 3C 00", nil);
        PASS_EQUAL(parse(&p, after, sizeof after), want, "and what follows still parses");
        free(big);
    }
    WMParserFree(&p);

    {
        const uint8_t on[] = {0x90, 0x3C, 0x64};
        const uint8_t two[] = {0x90, 0x3C, 0x64, 0x80, 0x3C, 0x00};
        const uint8_t running[] = {0x90, 0x3C, 0x64, 0x3E, 0x64};
        const uint8_t shortMsg[] = {0x90, 0x3C};
        const uint8_t data[] = {0x3C};
        const uint8_t highData[] = {0x90, 0x3C, 0x80};
        const uint8_t sysex[] = {0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7};
        const uint8_t sysexClock[] = {0xF0, 0x7E, 0xF8, 0x7F, 0xF7};
        const uint8_t openSysex[] = {0xF0, 0x7E, 0x7F};
        const uint8_t sysexNote[] = {0xF0, 0x7E, 0x90, 0x3C, 0x64};
        const uint8_t endOnly[] = {0xF7};
        const uint8_t undefined[] = {0xF4};
        const uint8_t clock[] = {0xF8, 0xFA};

        PASS(WMCheckOutgoing(on, sizeof on, 0) == WMCheckOK, "a note on may be sent");
        PASS(WMCheckOutgoing(two, sizeof two, 0) == WMCheckOK, "two messages in one send");
        PASS(WMCheckOutgoing(clock, sizeof clock, 0) == WMCheckOK, "real time messages");
        PASS(WMCheckOutgoing(on, 0, 0) == WMCheckOK, "nothing at all");
        PASS(WMCheckOutgoing(running, sizeof running, 0) == WMCheckInvalid,
             "running status is refused");
        PASS(WMCheckOutgoing(shortMsg, sizeof shortMsg, 0) == WMCheckInvalid,
             "an incomplete message is refused");
        PASS(WMCheckOutgoing(data, sizeof data, 0) == WMCheckInvalid,
             "a data byte without status is refused");
        PASS(WMCheckOutgoing(highData, sizeof highData, 0) == WMCheckInvalid,
             "a status byte where data belongs is refused");
        PASS(WMCheckOutgoing(undefined, sizeof undefined, 0) == WMCheckInvalid,
             "an undefined status is refused");
        PASS(WMCheckOutgoing(endOnly, sizeof endOnly, 1) == WMCheckInvalid,
             "an end of exclusive alone is refused");
        PASS(WMCheckOutgoing(sysex, sizeof sysex, 0) == WMCheckSysexDenied,
             "system exclusive needs sysex access");
        PASS(WMCheckOutgoing(sysex, sizeof sysex, 1) == WMCheckOK,
             "system exclusive with sysex access");
        PASS(WMCheckOutgoing(sysexClock, sizeof sysexClock, 1) == WMCheckOK,
             "real time inside system exclusive");
        PASS(WMCheckOutgoing(openSysex, sizeof openSysex, 1) == WMCheckInvalid,
             "unterminated system exclusive is refused");
        PASS(WMCheckOutgoing(sysexNote, sizeof sysexNote, 1) == WMCheckInvalid,
             "a status byte inside system exclusive is refused");
        PASS(WMIsSysex(sysex, sizeof sysex) && !WMIsSysex(on, sizeof on),
             "system exclusive is told apart");
    }

    [pool release];
    return 0;
}
