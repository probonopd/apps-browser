/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system's MIDI ports from every backend it has (WebMIDIBackend.h),
 * in one list; each port is opened through the backend it came from. */

#include "WebMIDIBackend.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#if defined(WM_HAVE_NODES) && !defined(WM_HAVE_ALSA)
#define SEQUENCER_NODE "/dev/snd/seq"
#endif

static const WMBackend *const backends[] = {
#if defined(WM_HAVE_ALSA)
    &WMAlsaBackend,
#endif
#if defined(WM_HAVE_NODES) || defined(WM_HAVE_SNDIO)
    &WMStreamBackend,
#endif
};
#define BACKEND_COUNT (sizeof backends / sizeof backends[0])

struct WMInput {
    const WMBackend *backend;
    void *opened;
};

struct WMOutput {
    const WMBackend *backend;
    void *opened;
};

void WMSetError(char *error, size_t size, const char *what, const char *detail)
{
    if (error != NULL && size > 0) {
        snprintf(error, size, "%s: %s", what, detail);
    }
}

void WMFillPort(WMPortInfo *port, const char *identifier, const char *name)
{
    memset(port, 0, sizeof *port);
    snprintf(port->identifier, sizeof port->identifier, "%s", identifier);
    snprintf(port->name, sizeof port->name, "%s", name);
}

const char *WMBackendName(void)
{
    static char names[128];
    size_t i;

    names[0] = 0;
    for (i = 0; i < BACKEND_COUNT; i++) {
        snprintf(names + strlen(names), sizeof names - strlen(names), "%s%s",
                 i ? " and " : "", backends[i]->name);
    }
    return names;
}

/* alsa-seq-server holds the device nodes it serves, so without the ALSA
   sequencer they would quietly be missing from the list. */
static int checkSystem(char *error, size_t errorSize)
{
#if defined(SEQUENCER_NODE)
    if (access(SEQUENCER_NODE, F_OK) == 0) {
        WMSetError(error, errorSize, "the MIDI devices are served by alsa-seq-server",
                   "Browser was built without alsa-lib, so it cannot reach them");
        return -1;
    }
#endif
    (void)error;
    (void)errorSize;
    return 0;
}

static int list(int inputs, WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    size_t i, count = 0;

    if (checkSystem(error, errorSize) != 0) {
        return -1;
    }
    for (i = 0; i < BACKEND_COUNT; i++) {
        const WMBackend *b = backends[i];
        size_t room = count < capacity ? capacity - count : 0;
        int n;
        if (!b->available(error, errorSize)) {
            continue;
        }
        n = inputs ? b->listInputs(ports + (capacity - room), room, error, errorSize)
                   : b->listOutputs(ports + (capacity - room), room, error, errorSize);
        if (n < 0) {
            return -1;
        }
        count += (size_t)n;
    }
    return (int)count;
}

int WMListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return list(1, ports, capacity, error, errorSize);
}

int WMListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return list(0, ports, capacity, error, errorSize);
}

/* The identifier comes from a page: only one a backend recognizes as its
   own is opened, by that backend. */
static const WMBackend *backendOf(const char *identifier, char *error, size_t errorSize)
{
    size_t i;

    for (i = 0; i < BACKEND_COUNT; i++) {
        if (backends[i]->owns(identifier)) {
            return backends[i];
        }
    }
    WMSetError(error, errorSize, "not a MIDI port", identifier);
    return NULL;
}

WMInput *WMInputOpen(const char *identifier, WMInputSink sink, void *context,
                     char *error, size_t errorSize)
{
    const WMBackend *b = backendOf(identifier, error, errorSize);
    WMInput *in;

    if (b == NULL) {
        return NULL;
    }
    in = calloc(1, sizeof *in);
    if (in == NULL) {
        WMSetError(error, errorSize, "MIDI input", "out of memory");
        return NULL;
    }
    in->backend = b;
    in->opened = b->openInput(identifier, sink, context, error, errorSize);
    if (in->opened == NULL) {
        free(in);
        return NULL;
    }
    return in;
}

void WMInputClose(WMInput *input)
{
    if (input == NULL) {
        return;
    }
    input->backend->closeInput(input->opened);
    free(input);
}

WMOutput *WMOutputOpen(const char *identifier, char *error, size_t errorSize)
{
    const WMBackend *b = backendOf(identifier, error, errorSize);
    WMOutput *out;

    if (b == NULL) {
        return NULL;
    }
    out = calloc(1, sizeof *out);
    if (out == NULL) {
        WMSetError(error, errorSize, "MIDI output", "out of memory");
        return NULL;
    }
    out->backend = b;
    out->opened = b->openOutput(identifier, error, errorSize);
    if (out->opened == NULL) {
        free(out);
        return NULL;
    }
    return out;
}

int WMOutputSend(WMOutput *output, const uint8_t *bytes, size_t length,
                 char *error, size_t errorSize)
{
    return output->backend->send(output->opened, bytes, length, error, errorSize);
}

void WMOutputClose(WMOutput *output)
{
    if (output == NULL) {
        return;
    }
    output->backend->closeOutput(output->opened);
    free(output);
}
