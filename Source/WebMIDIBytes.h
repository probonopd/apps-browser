/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* MIDI byte streams for Web MIDI: assembling what a device sends into the
 * complete messages a page's onmidimessage gets, and checking what a page
 * hands to MIDIOutput.send(). Plain C, so the reader threads of
 * WebMIDIPorts.c use it without the Objective-C runtime. */

#ifndef WEBMIDIBYTES_H
#define WEBMIDIBYTES_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The longest system exclusive message passed on; a longer one is dropped
 * whole, since a cut one would be a different, wrong message. */
#define WM_SYSEX_MAX 65536

typedef void (*WMMessageSink)(void *context, const uint8_t *message, size_t length);

/* One per input port: running status, real time bytes in between, system
 * exclusive assembled. */
typedef struct {
    uint8_t status;      /* running status, 0 for none */
    uint8_t data[2];
    size_t have;
    int inSysex;
    int sysexTooLong;
    uint8_t *sysex;      /* WM_SYSEX_MAX bytes */
    size_t sysexLength;
} WMParser;

/* 0, or -1 when out of memory. */
int WMParserInit(WMParser *parser);
void WMParserReset(WMParser *parser);
void WMParserFree(WMParser *parser);
/* Calls sink with each message completed by these bytes. */
void WMParserFeed(WMParser *parser, const uint8_t *bytes, size_t length,
                  WMMessageSink sink, void *context);

typedef enum {
    WMCheckOK,
    WMCheckInvalid,       /* not a sequence of complete MIDI messages: TypeError */
    WMCheckSysexDenied    /* system exclusive without sysex access: InvalidAccessError */
} WMCheck;

/* What MIDIOutput.send() accepts: one or more complete messages, without
 * running status; real time messages may sit inside system exclusive. */
WMCheck WMCheckOutgoing(const uint8_t *bytes, size_t length, int sysexAllowed);

/* 1 when message (complete, as from WMParserFeed) is system exclusive. */
int WMIsSysex(const uint8_t *message, size_t length);

#ifdef __cplusplus
}
#endif

#endif
