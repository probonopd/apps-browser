/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system's MIDI ports, for Web MIDI, from every backend the system
 * has (WebMIDIBackend.h): the ALSA sequencer on Linux; the device nodes of
 * FreeBSD, NextBSD, DragonFly and NetBSD, and on the first three also the
 * ALSA sequencer of alsa-seq-server; sndio on OpenBSD. A backend that
 * fails says why, and pages are told.
 *
 * Plain C. The list, open, close and send functions are called from one
 * thread (the main thread); input arrives on reader threads. */

#ifndef WEBMIDIPORTS_H
#define WEBMIDIPORTS_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char identifier[64];   /* ALSA "client:port", a device node, a sndio name */
    char name[128];
    char manufacturer[64]; /* empty when the backend does not know */
} WMPortInfo;

/* "ALSA sequencer", "raw MIDI devices" or "sndio". */
const char *WMBackendName(void);

/* Fill up to capacity entries and return how many ports there are (may
 * exceed capacity), or -1 with a message in error. */
int WMListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize);
int WMListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize);

typedef struct WMInput WMInput;
typedef struct WMOutput WMOutput;

/* Called on a reader thread with each complete message (WebMIDIBytes.h),
 * system exclusive included. It must be quick and must not call into this
 * file. No call is running or follows once WMInputClose has returned. */
typedef void (*WMInputSink)(void *context, const uint8_t *message, size_t length);

/* NULL with a message in error when the port cannot be opened. */
WMInput *WMInputOpen(const char *identifier, WMInputSink sink, void *context,
                     char *error, size_t errorSize);
void WMInputClose(WMInput *input);

WMOutput *WMOutputOpen(const char *identifier, char *error, size_t errorSize);
/* bytes are complete messages (WMCheckOutgoing). 0, or -1 with a message
 * in error. */
int WMOutputSend(WMOutput *output, const uint8_t *bytes, size_t length,
                 char *error, size_t errorSize);
void WMOutputClose(WMOutput *output);

#ifdef __cplusplus
}
#endif

#endif
