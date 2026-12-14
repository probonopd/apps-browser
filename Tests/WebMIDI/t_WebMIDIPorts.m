/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/WebMIDIBytes.c"
#include "../../Source/WebMIDIPorts.c"
#include "../../Source/WebMIDIAlsa.c"
#include "../../Source/WebMIDIStream.c"

#include <pthread.h>
#include <string.h>
#include <unistd.h>

#if defined(WM_HAVE_ALSA)
#include <alsa/asoundlib.h>

/* Whether a sequencer client of Browser's (named so in WebMIDIAlsa.c) is
 * still there. */
static BOOL hasBrowserClient(void)
{
    snd_seq_t *seq;
    snd_seq_client_info_t *client;
    BOOL found = NO;

    if (snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, 0) < 0) {
        return NO;
    }
    snd_seq_client_info_alloca(&client);
    snd_seq_client_info_set_client(client, -1);
    while (snd_seq_query_next_client(seq, client) >= 0) {
        if (strcmp(snd_seq_client_info_get_name(client), "Browser") == 0) {
            found = YES;
        }
    }
    snd_seq_close(seq);
    return found;
}
#endif

/* What arrived on the reader thread, appended in order. */
static pthread_mutex_t receivedLock = PTHREAD_MUTEX_INITIALIZER;
static uint8_t received[256];
static size_t receivedLength;

static void collect(void *context, const uint8_t *m, size_t n)
{
    (void)context;
    pthread_mutex_lock(&receivedLock);
    if (receivedLength + n <= sizeof received) {
        memcpy(received + receivedLength, m, n);
        receivedLength += n;
    }
    pthread_mutex_unlock(&receivedLock);
}

static size_t waitFor(size_t length)
{
    size_t have = 0;
    int i;

    for (i = 0; i < 100; i++) {
        pthread_mutex_lock(&receivedLock);
        have = receivedLength;
        pthread_mutex_unlock(&receivedLock);
        if (have >= length) {
            break;
        }
        usleep(10000);
    }
    return have;
}

/* A port that hands back what it is sent, as both an input and an output:
 * ALSA's "Midi Through" (snd-seq-dummy). Other systems have none without
 * a device plugged in. */
static BOOL findLoopback(char *identifier, size_t size)
{
    WMPortInfo ins[64], outs[64];
    int ni = WMListInputs(ins, 64, NULL, 0), no = WMListOutputs(outs, 64, NULL, 0);
    int i, k;

    for (i = 0; i < ni && i < 64; i++) {
        for (k = 0; k < no && k < 64; k++) {
            if (strcmp(ins[i].identifier, outs[k].identifier) == 0
                && strncmp(ins[i].name, "Midi Through", 12) == 0) {
                snprintf(identifier, size, "%s", ins[i].identifier);
                return YES;
            }
        }
    }
    return NO;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    char error[256] = "";
    WMPortInfo ports[64];
    int n;

    PASS(strlen(WMBackendName()) > 0, "backend: %s", WMBackendName());
    n = WMListInputs(ports, 64, error, sizeof error);
    PASS(n >= 0, "inputs can be listed (%d) %s", n, error);
    n = WMListOutputs(ports, 64, error, sizeof error);
    PASS(n >= 0, "outputs can be listed (%d) %s", n, error);

    error[0] = 0;
    PASS(WMInputOpen("/etc/passwd", collect, NULL, error, sizeof error) == NULL
         && error[0] != 0, "a page's made-up input is refused: %s", error);
    error[0] = 0;
    PASS(WMOutputOpen("../../etc/passwd", error, sizeof error) == NULL && error[0] != 0,
         "a page's made-up output is refused: %s", error);

    error[0] = 0;
#if defined(WM_HAVE_ALSA)
    START_SET("port names")
    {
        char name[128];
        alsaPortName(name, sizeof name, "Focusrite - Nova", "port-0          ");
        PASS(strcmp(name, "Focusrite - Nova port-0") == 0,
             "alsa-seq-server's: the device first, the padding gone (%s)", name);
        alsaPortName(name, sizeof name, "Midi Through", "Midi Through Port-0");
        PASS(strcmp(name, "Midi Through Port-0") == 0,
             "Linux's: the device named once (%s)", name);
        alsaPortName(name, sizeof name, "", "port-1");
        PASS(strcmp(name, "port-1") == 0, "no client name: the port's alone (%s)", name);
    }
    END_SET("port names")

#endif
    START_SET("loopback")
    {
        char identifier[64];
        const uint8_t sent[] = {0x90, 0x3C, 0x64, 0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7,
                                0xB0, 0x07, 0x40};
        NSData *want = [NSData dataWithBytes:sent length:sizeof sent];
        WMInput *in;
        WMOutput *out;
        NSData *got;

        if (!findLoopback(identifier, sizeof identifier)) {
            SKIP("no loopback port on this system")
        }
        in = WMInputOpen(identifier, collect, NULL, error, sizeof error);
        NEED(PASS(in != NULL, "the loopback input opens %s", error));
        out = WMOutputOpen(identifier, error, sizeof error);
        NEED(PASS(out != NULL, "the loopback output opens %s", error));
        PASS(WMOutputSend(out, sent, sizeof sent, error, sizeof error) == 0,
             "messages are sent %s", error);
        waitFor(sizeof sent);
        pthread_mutex_lock(&receivedLock);
        got = [NSData dataWithBytes:received length:receivedLength];
        pthread_mutex_unlock(&receivedLock);
        PASS_EQUAL(got, want, "and come back whole, system exclusive included");
        WMOutputClose(out);
        WMInputClose(in);
#if defined(WM_HAVE_ALSA)
        PASS(!hasBrowserClient(), "the sequencer clients go with the last port");
#endif
    }
    END_SET("loopback")

    [pool release];
    return 0;
}
