/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* One way of reaching MIDI ports, for WebMIDIPorts.c. A system can have
 * more than one at once: FreeBSD's device nodes, and the ALSA sequencer of
 * alsa-seq-server, which takes over the nodes it was told to. Each port's
 * identifier says which backend it belongs to. */
#ifndef WEBMIDIBACKEND_H
#define WEBMIDIBACKEND_H

#include "WebMIDIPorts.h"

/* Which backends this system has. The ALSA sequencer is Linux's own; on
 * FreeBSD and DragonFly it comes with alsa-seq-server, when Browser was
 * built where alsa-lib was installed (GNUmakefile). */
#if defined(__linux__)
#define WM_HAVE_ALSA 1
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__NetBSD__)
#define WM_HAVE_NODES 1
#elif defined(__OpenBSD__)
#define WM_HAVE_SNDIO 1
#else
#error "No Web MIDI backend for this system"
#endif

/* How long a reader thread waits before it looks whether it is to stop:
 * the upper bound on how long closing an input takes. */
#define WM_POLL_MS 100

typedef struct {
    const char *name;
    /* Whether the system offers it now. */
    int (*available)(char *error, size_t errorSize);
    /* Whether identifier is one of its ports' identifiers. */
    int (*owns)(const char *identifier);
    int (*listInputs)(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize);
    int (*listOutputs)(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize);
    void *(*openInput)(const char *identifier, WMInputSink sink, void *context,
                       char *error, size_t errorSize);
    void (*closeInput)(void *input);
    void *(*openOutput)(const char *identifier, char *error, size_t errorSize);
    int (*send)(void *output, const uint8_t *bytes, size_t length, char *error, size_t errorSize);
    void (*closeOutput)(void *output);
} WMBackend;

#if defined(WM_HAVE_ALSA)
extern const WMBackend WMAlsaBackend;
#endif
#if defined(WM_HAVE_NODES) || defined(WM_HAVE_SNDIO)
extern const WMBackend WMStreamBackend;
#endif

void WMSetError(char *error, size_t size, const char *what, const char *detail);
void WMFillPort(WMPortInfo *port, const char *identifier, const char *name);

#endif
