/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The parser grew out of the raw device parser of Composer
 * (Engine/CPMidiIn.c, Copyright (c) 2026 Simon Peter, BSD-2-Clause). Web MIDI
 * passes on every message, system exclusive and system common included,
 * where Composer keeps channel voice messages only. */

#include "WebMIDIBytes.h"

#include <stdlib.h>

/* Neither defined by the MIDI specification: a device sending them is
 * broken, and a page sending them would reach devices that may treat them
 * as anything. */
static int isUndefined(uint8_t status)
{
    return status == 0xF4 || status == 0xF5 || status == 0xF9 || status == 0xFD;
}

static size_t dataLength(uint8_t status)
{
    switch (status & 0xF0) {
    case 0xC0:
    case 0xD0:
        return 1;
    case 0xF0:
        switch (status) {
        case 0xF1:
        case 0xF3:
            return 1;
        case 0xF2:
            return 2;
        default:
            return 0;
        }
    default:
        return 2;
    }
}

int WMParserInit(WMParser *parser)
{
    parser->sysex = malloc(WM_SYSEX_MAX);
    if (parser->sysex == NULL) {
        return -1;
    }
    WMParserReset(parser);
    return 0;
}

void WMParserReset(WMParser *parser)
{
    parser->status = 0;
    parser->have = 0;
    parser->inSysex = 0;
    parser->sysexTooLong = 0;
    parser->sysexLength = 0;
}

void WMParserFree(WMParser *parser)
{
    free(parser->sysex);
    parser->sysex = NULL;
}

static void feedByte(WMParser *p, uint8_t b, WMMessageSink sink, void *context)
{
    if (b >= 0xF8) {
        if (!isUndefined(b)) {
            sink(context, &b, 1);
        }
        return;
    }
    if (b >= 0x80) {
        if (p->inSysex) {
            p->inSysex = 0;
            if (b == 0xF7) {
                if (!p->sysexTooLong) {
                    p->sysex[p->sysexLength++] = 0xF7;
                    sink(context, p->sysex, p->sysexLength);
                }
                p->status = 0;
                return;
            }
            /* Cut off by the next message: what arrived of it is not a
             * message, and the status byte starts the next one. */
        }
        p->have = 0;
        p->status = 0;
        if (b == 0xF0) {
            p->inSysex = 1;
            p->sysexTooLong = 0;
            p->sysex[0] = 0xF0;
            p->sysexLength = 1;
        } else if (b == 0xF6) {
            sink(context, &b, 1);
        } else if (b != 0xF7 && !isUndefined(b)) {
            p->status = b;
        }
        return;
    }
    if (p->inSysex) {
        /* One byte stays free for the closing 0xF7. */
        if (p->sysexLength < WM_SYSEX_MAX - 1) {
            p->sysex[p->sysexLength++] = b;
        } else {
            p->sysexTooLong = 1;
        }
        return;
    }
    if (p->status == 0) {
        return;
    }
    p->data[p->have++] = b;
    if (p->have == dataLength(p->status)) {
        uint8_t m[3] = {p->status, p->data[0], p->data[1]};
        sink(context, m, p->have + 1);
        p->have = 0;
        /* System common messages have no running status. */
        if (p->status >= 0xF0) {
            p->status = 0;
        }
    }
}

void WMParserFeed(WMParser *parser, const uint8_t *bytes, size_t length,
                  WMMessageSink sink, void *context)
{
    size_t i;

    for (i = 0; i < length; i++) {
        feedByte(parser, bytes[i], sink, context);
    }
}

WMCheck WMCheckOutgoing(const uint8_t *bytes, size_t length, int sysexAllowed)
{
    size_t i = 0, k, n;
    int inSysex = 0, sawSysex = 0;

    while (i < length) {
        uint8_t b = bytes[i];

        if (inSysex) {
            if (b == 0xF7) {
                inSysex = 0;
            } else if (b >= 0x80 && (b < 0xF8 || isUndefined(b))) {
                return WMCheckInvalid;
            }
            i++;
            continue;
        }
        if (b < 0x80 || b == 0xF7 || isUndefined(b)) {
            return WMCheckInvalid;
        }
        if (b == 0xF0) {
            inSysex = 1;
            sawSysex = 1;
            i++;
            continue;
        }
        n = dataLength(b);
        if (b >= 0xF6) {
            n = 0;
        }
        if (length - i - 1 < n) {
            return WMCheckInvalid;
        }
        for (k = 1; k <= n; k++) {
            if (bytes[i + k] >= 0x80) {
                return WMCheckInvalid;
            }
        }
        i += n + 1;
    }
    if (inSysex) {
        return WMCheckInvalid;
    }
    /* A malformed sequence is a TypeError whatever it holds; only a well
     * formed one is refused for lack of sysex access. */
    if (sawSysex && !sysexAllowed) {
        return WMCheckSysexDenied;
    }
    return WMCheckOK;
}

int WMIsSysex(const uint8_t *message, size_t length)
{
    return length > 0 && message[0] == 0xF0;
}
