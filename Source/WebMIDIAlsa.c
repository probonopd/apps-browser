/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web MIDI's ports in the ALSA sequencer (WebMIDIBackend.h): Linux's own,
 * and on FreeBSD alsa-seq-server's, which offers the device nodes it holds
 * there. The port listing and subscription handling follow Composer
 * (Engine/CPMidiIn.c and CPMidiOut.c, Copyright (c) 2026 Simon Peter,
 * BSD-2-Clause). Unlike Composer, each port is opened on its own, since
 * each page opens the ports it wants. */

#include "WebMIDIBackend.h"

#if defined(WM_HAVE_ALSA)

#include "WebMIDIBytes.h"

#include <alsa/asoundlib.h>
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define SEQUENCER_NODE "/dev/snd/seq"

/* ---- ALSA sequencer ----
 * One client for all inputs, read by one thread, and one for all outputs,
 * written from the main thread: ALSA handles are not safe to share between
 * threads. Subscriptions are changed through a throw-away client for the
 * same reason. */

#define CLIENT_NAME "Browser"

typedef struct AlsaInput AlsaInput;

struct AlsaInput {
    AlsaInput *next;
    int client, port;
    WMParser parser;
    WMInputSink sink;
    void *context;
};

typedef struct AlsaOutput AlsaOutput;

/* Each output has a port of its own, connected to the one it sends to:
   alsa-seq-server drops events addressed to a port directly, and delivers
   them only through a connection. */
struct AlsaOutput {
    int client, port;
    int ownPort;
    snd_midi_event_t *encoder;
};

static pthread_mutex_t alsaInputLock = PTHREAD_MUTEX_INITIALIZER;
static AlsaInput *alsaInputs;            /* guarded by alsaInputLock */
static snd_seq_t *alsaInputSeq;
static int alsaInputClient = -1, alsaInputPort;
static pthread_t alsaInputThread;
static volatile int alsaInputQuit;
static snd_seq_t *alsaOutputSeq;
static int alsaOutputClient = -1, alsaOutputUsers;

static void alsaCloseInput(void *opened);

/* What a page shows for a port. Port names alone can say nothing of the
   device (alsa-seq-server calls them "port-0"), so the client's name goes
   first, unless the port's has it already, as on Linux; both may come
   padded with spaces. */
static void alsaPortName(char *name, size_t size, const char *clientName, const char *portName)
{
    int clientLength = (int)strlen(clientName), portLength = (int)strlen(portName);

    while (clientLength > 0 && clientName[clientLength - 1] == ' ') {
        clientLength--;
    }
    while (portLength > 0 && portName[portLength - 1] == ' ') {
        portLength--;
    }
    if (clientLength == 0 || strncmp(portName, clientName, (size_t)clientLength) == 0) {
        snprintf(name, size, "%.*s", portLength, portName);
    } else {
        snprintf(name, size, "%.*s %.*s", clientLength, clientName, portLength, portName);
    }
}

static int alsaListPorts(WMPortInfo *ports, size_t capacity, unsigned caps, char *error, size_t errorSize)
{
    snd_seq_t *seq;
    snd_seq_client_info_t *client;
    snd_seq_port_info_t *port;
    size_t count = 0;
    int rc = snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, 0);

    if (rc < 0) {
        WMSetError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_client_info_alloca(&client);
    snd_seq_port_info_alloca(&port);
    snd_seq_client_info_set_client(client, -1);
    while (snd_seq_query_next_client(seq, client) >= 0) {
        int c = snd_seq_client_info_get_client(client);
        if (c == SND_SEQ_CLIENT_SYSTEM || c == snd_seq_client_id(seq) || c == alsaInputClient
            || c == alsaOutputClient) {
            continue;
        }
        snd_seq_port_info_set_client(port, c);
        snd_seq_port_info_set_port(port, -1);
        while (snd_seq_query_next_port(seq, port) >= 0) {
            unsigned have = snd_seq_port_info_get_capability(port);
            char id[32];
            if ((have & caps) != caps || (have & SND_SEQ_PORT_CAP_NO_EXPORT)) {
                continue;
            }
            if (count < capacity) {
                char name[sizeof ports[0].name];
                snprintf(id, sizeof id, "%d:%d", c, snd_seq_port_info_get_port(port));
                alsaPortName(name, sizeof name, snd_seq_client_info_get_name(client),
                             snd_seq_port_info_get_name(port));
                WMFillPort(&ports[count], id, name);
            }
            count++;
        }
    }
    snd_seq_close(seq);
    return (int)count;
}

static int alsaListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return alsaListPorts(ports, capacity, SND_SEQ_PORT_CAP_READ | SND_SEQ_PORT_CAP_SUBS_READ,
                     error, errorSize);
}

static int alsaListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return alsaListPorts(ports, capacity, SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE,
                     error, errorSize);
}

static int alsaParseAddress(const char *identifier, int *client, int *port)
{
    char rest;
    return sscanf(identifier, "%d:%d%c", client, port, &rest) == 2 && *client >= 0
           && *client < 256 && *port >= 0 && *port < 256;
}

static void alsaDeliver(void *context, const uint8_t *m, size_t n)
{
    AlsaInput *in = context;
    in->sink(in->context, m, n);
}

static void *alsaReadInputs(void *unused)
{
    int nfds = snd_seq_poll_descriptors_count(alsaInputSeq, POLLIN);
    struct pollfd *fds = calloc((size_t)nfds, sizeof *fds);
    unsigned char *bytes = malloc(WM_SYSEX_MAX);
    snd_midi_event_t *decoder = NULL;

    (void)unused;
    if (fds == NULL || bytes == NULL || snd_midi_event_new(16, &decoder) < 0) {
        fprintf(stderr, "Web MIDI: out of memory, MIDI input stops\n");
        free(fds);
        free(bytes);
        return NULL;
    }
    /* Every message with its status byte: the parser expects that of a
     * single event, and its own running status spans events. */
    snd_midi_event_no_status(decoder, 1);
    snd_seq_poll_descriptors(alsaInputSeq, fds, (unsigned)nfds, POLLIN);
    while (!alsaInputQuit) {
        snd_seq_event_t *ev;
        if (poll(fds, (nfds_t)nfds, WM_POLL_MS) <= 0) {
            continue;
        }
        while (snd_seq_event_input(alsaInputSeq, &ev) >= 0 && ev != NULL) {
            AlsaInput *in;
            long n;
            pthread_mutex_lock(&alsaInputLock);
            for (in = alsaInputs; in; in = in->next) {
                if (in->client == ev->source.client && in->port == ev->source.port) {
                    break;
                }
            }
            if (in) {
                snd_midi_event_reset_decode(decoder);
                n = snd_midi_event_decode(decoder, bytes, WM_SYSEX_MAX, ev);
                if (n > 0) {
                    WMParserFeed(&in->parser, bytes, (size_t)n, alsaDeliver, in);
                }
            }
            pthread_mutex_unlock(&alsaInputLock);
        }
    }
    snd_midi_event_free(decoder);
    free(bytes);
    free(fds);
    return NULL;
}

static int alsaStartInputClient(char *error, size_t errorSize)
{
    int rc = snd_seq_open(&alsaInputSeq, "default", SND_SEQ_OPEN_INPUT, SND_SEQ_NONBLOCK);

    if (rc < 0) {
        WMSetError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_set_client_name(alsaInputSeq, CLIENT_NAME);
    alsaInputPort = snd_seq_create_simple_port(alsaInputSeq, "Web MIDI Input",
                                           SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE,
                                           SND_SEQ_PORT_TYPE_MIDI_GENERIC
                                           | SND_SEQ_PORT_TYPE_APPLICATION);
    if (alsaInputPort < 0) {
        WMSetError(error, errorSize, "cannot create an ALSA sequencer port", snd_strerror(alsaInputPort));
        snd_seq_close(alsaInputSeq);
        return -1;
    }
    alsaInputClient = snd_seq_client_id(alsaInputSeq);
    alsaInputQuit = 0;
    if (pthread_create(&alsaInputThread, NULL, alsaReadInputs, NULL) != 0) {
        WMSetError(error, errorSize, "MIDI input", "cannot start the reader thread");
        snd_seq_close(alsaInputSeq);
        alsaInputClient = -1;
        return -1;
    }
    return 0;
}

static void alsaStopInputClient(void)
{
    alsaInputQuit = 1;
    pthread_join(alsaInputThread, NULL);
    snd_seq_close(alsaInputSeq);
    alsaInputSeq = NULL;
    alsaInputClient = -1;
}

static int alsaSubscribe(int senderClient, int senderPort, int on, char *error, size_t errorSize)
{
    snd_seq_t *seq;
    snd_seq_port_subscribe_t *sub;
    snd_seq_addr_t sender = {(unsigned char)senderClient, (unsigned char)senderPort};
    snd_seq_addr_t dest = {(unsigned char)alsaInputClient, (unsigned char)alsaInputPort};
    int rc = snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, 0);

    if (rc < 0) {
        WMSetError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_port_subscribe_alloca(&sub);
    snd_seq_port_subscribe_set_sender(sub, &sender);
    snd_seq_port_subscribe_set_dest(sub, &dest);
    rc = on ? snd_seq_subscribe_port(seq, sub) : snd_seq_unsubscribe_port(seq, sub);
    snd_seq_close(seq);
    /* EBUSY: already connected, which is what is wanted. */
    if (rc < 0 && !(on && rc == -EBUSY)) {
        WMSetError(error, errorSize, "cannot connect the MIDI input", snd_strerror(rc));
        return -1;
    }
    return 0;
}

static void *alsaOpenInput(const char *identifier, WMInputSink sink, void *context,
                       char *error, size_t errorSize)
{
    AlsaInput *in;
    int client, port;

    if (!alsaParseAddress(identifier, &client, &port)) {
        WMSetError(error, errorSize, "not an ALSA sequencer port", identifier);
        return NULL;
    }
    in = calloc(1, sizeof *in);
    if (in == NULL || WMParserInit(&in->parser) != 0) {
        free(in);
        WMSetError(error, errorSize, "MIDI input", "out of memory");
        return NULL;
    }
    in->client = client;
    in->port = port;
    in->sink = sink;
    in->context = context;
    if (alsaInputClient < 0 && alsaStartInputClient(error, errorSize) != 0) {
        WMParserFree(&in->parser);
        free(in);
        return NULL;
    }
    pthread_mutex_lock(&alsaInputLock);
    in->next = alsaInputs;
    alsaInputs = in;
    pthread_mutex_unlock(&alsaInputLock);
    if (alsaSubscribe(client, port, 1, error, errorSize) != 0) {
        alsaCloseInput(in);
        return NULL;
    }
    return in;
}

static void alsaCloseInput(void *opened)
{
    AlsaInput *input = opened;
    AlsaInput **p;
    int last;

    if (input == NULL) {
        return;
    }
    pthread_mutex_lock(&alsaInputLock);
    for (p = &alsaInputs; *p; p = &(*p)->next) {
        if (*p == input) {
            *p = input->next;
            break;
        }
    }
    last = alsaInputs == NULL;
    pthread_mutex_unlock(&alsaInputLock);
    /* Fails when the device has gone, taking the subscription with it. */
    alsaSubscribe(input->client, input->port, 0, NULL, 0);
    WMParserFree(&input->parser);
    free(input);
    if (last) {
        alsaStopInputClient();
    }
}

static void *alsaOpenOutput(const char *identifier, char *error, size_t errorSize)
{
    AlsaOutput *out;
    int client, port, rc;

    if (!alsaParseAddress(identifier, &client, &port)) {
        WMSetError(error, errorSize, "not an ALSA sequencer port", identifier);
        return NULL;
    }
    if (alsaOutputSeq == NULL) {
        rc = snd_seq_open(&alsaOutputSeq, "default", SND_SEQ_OPEN_OUTPUT, 0);
        if (rc < 0) {
            WMSetError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
            alsaOutputSeq = NULL;
            return NULL;
        }
        snd_seq_set_client_name(alsaOutputSeq, CLIENT_NAME);
        alsaOutputClient = snd_seq_client_id(alsaOutputSeq);
    }
    out = calloc(1, sizeof *out);
    if (out == NULL || snd_midi_event_new(WM_SYSEX_MAX, &out->encoder) < 0) {
        WMSetError(error, errorSize, identifier, "out of memory");
        free(out);
        out = NULL;
    } else {
        out->ownPort = snd_seq_create_simple_port(alsaOutputSeq, "Web MIDI Output",
                                                  SND_SEQ_PORT_CAP_READ,
                                                  SND_SEQ_PORT_TYPE_MIDI_GENERIC
                                                  | SND_SEQ_PORT_TYPE_APPLICATION);
        rc = out->ownPort < 0 ? out->ownPort
                              : snd_seq_connect_to(alsaOutputSeq, out->ownPort, client, port);
        if (rc < 0) {
            WMSetError(error, errorSize, identifier, snd_strerror(rc));
            if (out->ownPort >= 0) {
                snd_seq_delete_simple_port(alsaOutputSeq, out->ownPort);
            }
            snd_midi_event_free(out->encoder);
            free(out);
            out = NULL;
        }
    }
    if (out == NULL) {
        if (alsaOutputUsers == 0) {
            snd_seq_close(alsaOutputSeq);
            alsaOutputSeq = NULL;
            alsaOutputClient = -1;
        }
        return NULL;
    }
    out->client = client;
    out->port = port;
    alsaOutputUsers++;
    return out;
}

static int alsaSendMessage(void *opened, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    AlsaOutput *output = opened;
    size_t done = 0;

    snd_midi_event_reset_encode(output->encoder);
    while (done < length) {
        snd_seq_event_t ev;
        long used;
        int rc;

        snd_seq_ev_clear(&ev);
        used = snd_midi_event_encode(output->encoder, bytes + done, (long)(length - done), &ev);
        if (used <= 0) {
            WMSetError(error, errorSize, "MIDI output", used < 0 ? snd_strerror((int)used)
                                                               : "message not understood");
            return -1;
        }
        done += (size_t)used;
        if (ev.type == SND_SEQ_EVENT_NONE) {
            continue;
        }
        snd_seq_ev_set_source(&ev, (unsigned char)output->ownPort);
        snd_seq_ev_set_subs(&ev);
        snd_seq_ev_set_direct(&ev);
        rc = snd_seq_event_output_direct(alsaOutputSeq, &ev);
        if (rc < 0) {
            WMSetError(error, errorSize, "MIDI output", snd_strerror(rc));
            return -1;
        }
    }
    return 0;
}

static void alsaCloseOutput(void *opened)
{
    AlsaOutput *output = opened;
    if (output == NULL) {
        return;
    }
    /* Fails when the device has gone, taking the connection with it. */
    snd_seq_disconnect_to(alsaOutputSeq, output->ownPort, output->client, output->port);
    snd_seq_delete_simple_port(alsaOutputSeq, output->ownPort);
    snd_midi_event_free(output->encoder);
    free(output);
    if (--alsaOutputUsers == 0) {
        snd_seq_close(alsaOutputSeq);
        alsaOutputSeq = NULL;
        alsaOutputClient = -1;
    }
}

/* Without the device node no sequencer runs: on Linux the snd-seq module
   is not loaded, on FreeBSD alsa-seq-server is not running. */
static int alsaAvailable(char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return access(SEQUENCER_NODE, F_OK) == 0;
}

static int alsaOwns(const char *identifier)
{
    int client, port;
    return alsaParseAddress(identifier, &client, &port);
}

const WMBackend WMAlsaBackend = {
    "ALSA sequencer", alsaAvailable, alsaOwns, alsaListInputs, alsaListOutputs,
    alsaOpenInput, alsaCloseInput, alsaOpenOutput, alsaSendMessage, alsaCloseOutput
};

#endif
