/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The ALSA port listing and subscription handling and the raw device reader
 * follow Composer (Engine/CPMidiIn.c and CPMidiOut.c, Copyright (c) 2026
 * Simon Peter, BSD-2-Clause). Unlike Composer, each port is opened on its
 * own, since each page opens the ports it wants. */

#include "WebMIDIPorts.h"
#include "WebMIDIBytes.h"

#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if !defined(WM_MIDI_ALSA) && !defined(WM_MIDI_RAW) && !defined(WM_MIDI_SNDIO)
#if defined(__linux__)
#define WM_MIDI_ALSA 1
#elif defined(__OpenBSD__)
#define WM_MIDI_SNDIO 1
#elif defined(__FreeBSD__) || defined(__DragonFly__)
#define WM_MIDI_RAW 1
#else
#error "No Web MIDI backend for this system"
#endif
#endif

#if defined(WM_MIDI_ALSA)
#include <alsa/asoundlib.h>
#elif defined(WM_MIDI_RAW)
#include <dirent.h>
#include <fcntl.h>
#include <unistd.h>
#elif defined(WM_MIDI_SNDIO)
#include <sndio.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

/* How long a reader thread waits before it looks whether it is to stop:
 * the upper bound on how long closing an input takes. */
#define POLL_MS 100

static void setError(char *error, size_t size, const char *what, const char *detail)
{
    if (error != NULL && size > 0) {
        snprintf(error, size, "%s: %s", what, detail);
    }
}

static void fillPort(WMPortInfo *port, const char *identifier, const char *name)
{
    memset(port, 0, sizeof *port);
    snprintf(port->identifier, sizeof port->identifier, "%s", identifier);
    snprintf(port->name, sizeof port->name, "%s", name);
}

#if defined(WM_MIDI_ALSA)

/* ---- ALSA sequencer ----
 * One client for all inputs, read by one thread, and one for all outputs,
 * written from the main thread: ALSA handles are not safe to share between
 * threads. Subscriptions are changed through a throw-away client for the
 * same reason. */

#define CLIENT_NAME "Browser"

struct WMInput {
    WMInput *next;
    int client, port;
    WMParser parser;
    WMInputSink sink;
    void *context;
};

struct WMOutput {
    int client, port;
    snd_midi_event_t *encoder;
};

static pthread_mutex_t inputLock = PTHREAD_MUTEX_INITIALIZER;
static WMInput *inputs;            /* guarded by inputLock */
static snd_seq_t *inputSeq;
static int inputClient = -1, inputPort;
static pthread_t inputThread;
static volatile int inputQuit;
static snd_seq_t *outputSeq;
static int outputClient = -1, outputPort, outputUsers;

const char *WMBackendName(void)
{
    return "ALSA sequencer";
}

static int listPorts(WMPortInfo *ports, size_t capacity, unsigned caps, char *error, size_t errorSize)
{
    snd_seq_t *seq;
    snd_seq_client_info_t *client;
    snd_seq_port_info_t *port;
    size_t count = 0;
    int rc = snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, 0);

    if (rc < 0) {
        setError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_client_info_alloca(&client);
    snd_seq_port_info_alloca(&port);
    snd_seq_client_info_set_client(client, -1);
    while (snd_seq_query_next_client(seq, client) >= 0) {
        int c = snd_seq_client_info_get_client(client);
        if (c == SND_SEQ_CLIENT_SYSTEM || c == snd_seq_client_id(seq) || c == inputClient
            || c == outputClient) {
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
                snprintf(id, sizeof id, "%d:%d", c, snd_seq_port_info_get_port(port));
                fillPort(&ports[count], id, snd_seq_port_info_get_name(port));
            }
            count++;
        }
    }
    snd_seq_close(seq);
    return (int)count;
}

int WMListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return listPorts(ports, capacity, SND_SEQ_PORT_CAP_READ | SND_SEQ_PORT_CAP_SUBS_READ,
                     error, errorSize);
}

int WMListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return listPorts(ports, capacity, SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE,
                     error, errorSize);
}

static int parseAddress(const char *identifier, int *client, int *port)
{
    char rest;
    return sscanf(identifier, "%d:%d%c", client, port, &rest) == 2 && *client >= 0
           && *client < 256 && *port >= 0 && *port < 256;
}

static void deliver(void *context, const uint8_t *m, size_t n)
{
    WMInput *in = context;
    in->sink(in->context, m, n);
}

static void *readInputs(void *unused)
{
    int nfds = snd_seq_poll_descriptors_count(inputSeq, POLLIN);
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
    snd_seq_poll_descriptors(inputSeq, fds, (unsigned)nfds, POLLIN);
    while (!inputQuit) {
        snd_seq_event_t *ev;
        if (poll(fds, (nfds_t)nfds, POLL_MS) <= 0) {
            continue;
        }
        while (snd_seq_event_input(inputSeq, &ev) >= 0 && ev != NULL) {
            WMInput *in;
            long n;
            pthread_mutex_lock(&inputLock);
            for (in = inputs; in; in = in->next) {
                if (in->client == ev->source.client && in->port == ev->source.port) {
                    break;
                }
            }
            if (in) {
                snd_midi_event_reset_decode(decoder);
                n = snd_midi_event_decode(decoder, bytes, WM_SYSEX_MAX, ev);
                if (n > 0) {
                    WMParserFeed(&in->parser, bytes, (size_t)n, deliver, in);
                }
            }
            pthread_mutex_unlock(&inputLock);
        }
    }
    snd_midi_event_free(decoder);
    free(bytes);
    free(fds);
    return NULL;
}

static int startInputClient(char *error, size_t errorSize)
{
    int rc = snd_seq_open(&inputSeq, "default", SND_SEQ_OPEN_INPUT, SND_SEQ_NONBLOCK);

    if (rc < 0) {
        setError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_set_client_name(inputSeq, CLIENT_NAME);
    inputPort = snd_seq_create_simple_port(inputSeq, "Web MIDI Input",
                                           SND_SEQ_PORT_CAP_WRITE | SND_SEQ_PORT_CAP_SUBS_WRITE,
                                           SND_SEQ_PORT_TYPE_MIDI_GENERIC
                                           | SND_SEQ_PORT_TYPE_APPLICATION);
    if (inputPort < 0) {
        setError(error, errorSize, "cannot create an ALSA sequencer port", snd_strerror(inputPort));
        snd_seq_close(inputSeq);
        return -1;
    }
    inputClient = snd_seq_client_id(inputSeq);
    inputQuit = 0;
    if (pthread_create(&inputThread, NULL, readInputs, NULL) != 0) {
        setError(error, errorSize, "MIDI input", "cannot start the reader thread");
        snd_seq_close(inputSeq);
        inputClient = -1;
        return -1;
    }
    return 0;
}

static void stopInputClient(void)
{
    inputQuit = 1;
    pthread_join(inputThread, NULL);
    snd_seq_close(inputSeq);
    inputSeq = NULL;
    inputClient = -1;
}

static int subscribe(int senderClient, int senderPort, int on, char *error, size_t errorSize)
{
    snd_seq_t *seq;
    snd_seq_port_subscribe_t *sub;
    snd_seq_addr_t sender = {(unsigned char)senderClient, (unsigned char)senderPort};
    snd_seq_addr_t dest = {(unsigned char)inputClient, (unsigned char)inputPort};
    int rc = snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, 0);

    if (rc < 0) {
        setError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
        return -1;
    }
    snd_seq_port_subscribe_alloca(&sub);
    snd_seq_port_subscribe_set_sender(sub, &sender);
    snd_seq_port_subscribe_set_dest(sub, &dest);
    rc = on ? snd_seq_subscribe_port(seq, sub) : snd_seq_unsubscribe_port(seq, sub);
    snd_seq_close(seq);
    /* EBUSY: already connected, which is what is wanted. */
    if (rc < 0 && !(on && rc == -EBUSY)) {
        setError(error, errorSize, "cannot connect the MIDI input", snd_strerror(rc));
        return -1;
    }
    return 0;
}

WMInput *WMInputOpen(const char *identifier, WMInputSink sink, void *context,
                     char *error, size_t errorSize)
{
    WMInput *in;
    int client, port;

    if (!parseAddress(identifier, &client, &port)) {
        setError(error, errorSize, "not an ALSA sequencer port", identifier);
        return NULL;
    }
    in = calloc(1, sizeof *in);
    if (in == NULL || WMParserInit(&in->parser) != 0) {
        free(in);
        setError(error, errorSize, "MIDI input", "out of memory");
        return NULL;
    }
    in->client = client;
    in->port = port;
    in->sink = sink;
    in->context = context;
    if (inputClient < 0 && startInputClient(error, errorSize) != 0) {
        WMParserFree(&in->parser);
        free(in);
        return NULL;
    }
    pthread_mutex_lock(&inputLock);
    in->next = inputs;
    inputs = in;
    pthread_mutex_unlock(&inputLock);
    if (subscribe(client, port, 1, error, errorSize) != 0) {
        WMInputClose(in);
        return NULL;
    }
    return in;
}

void WMInputClose(WMInput *input)
{
    WMInput **p;
    int last;

    if (input == NULL) {
        return;
    }
    pthread_mutex_lock(&inputLock);
    for (p = &inputs; *p; p = &(*p)->next) {
        if (*p == input) {
            *p = input->next;
            break;
        }
    }
    last = inputs == NULL;
    pthread_mutex_unlock(&inputLock);
    /* Fails when the device has gone, taking the subscription with it. */
    subscribe(input->client, input->port, 0, NULL, 0);
    WMParserFree(&input->parser);
    free(input);
    if (last) {
        stopInputClient();
    }
}

WMOutput *WMOutputOpen(const char *identifier, char *error, size_t errorSize)
{
    WMOutput *out;
    snd_seq_port_info_t *info;
    int client, port, rc;

    if (!parseAddress(identifier, &client, &port)) {
        setError(error, errorSize, "not an ALSA sequencer port", identifier);
        return NULL;
    }
    if (outputSeq == NULL) {
        rc = snd_seq_open(&outputSeq, "default", SND_SEQ_OPEN_OUTPUT, 0);
        if (rc < 0) {
            setError(error, errorSize, "cannot open the ALSA sequencer", snd_strerror(rc));
            outputSeq = NULL;
            return NULL;
        }
        snd_seq_set_client_name(outputSeq, CLIENT_NAME);
        outputPort = snd_seq_create_simple_port(outputSeq, "Web MIDI Output",
                                                SND_SEQ_PORT_CAP_READ,
                                                SND_SEQ_PORT_TYPE_MIDI_GENERIC
                                                | SND_SEQ_PORT_TYPE_APPLICATION);
        if (outputPort < 0) {
            setError(error, errorSize, "cannot create an ALSA sequencer port",
                     snd_strerror(outputPort));
            snd_seq_close(outputSeq);
            outputSeq = NULL;
            return NULL;
        }
        outputClient = snd_seq_client_id(outputSeq);
    }
    snd_seq_port_info_alloca(&info);
    rc = snd_seq_get_any_port_info(outputSeq, client, port, info);
    out = rc < 0 ? NULL : calloc(1, sizeof *out);
    if (out == NULL || snd_midi_event_new(WM_SYSEX_MAX, &out->encoder) < 0) {
        setError(error, errorSize, identifier, rc < 0 ? snd_strerror(rc) : "out of memory");
        free(out);
        if (outputUsers == 0) {
            snd_seq_close(outputSeq);
            outputSeq = NULL;
            outputClient = -1;
        }
        return NULL;
    }
    out->client = client;
    out->port = port;
    outputUsers++;
    return out;
}

int WMOutputSend(WMOutput *output, const uint8_t *bytes, size_t length,
                 char *error, size_t errorSize)
{
    size_t done = 0;

    snd_midi_event_reset_encode(output->encoder);
    while (done < length) {
        snd_seq_event_t ev;
        long used;
        int rc;

        snd_seq_ev_clear(&ev);
        used = snd_midi_event_encode(output->encoder, bytes + done, (long)(length - done), &ev);
        if (used <= 0) {
            setError(error, errorSize, "MIDI output", used < 0 ? snd_strerror((int)used)
                                                               : "message not understood");
            return -1;
        }
        done += (size_t)used;
        if (ev.type == SND_SEQ_EVENT_NONE) {
            continue;
        }
        snd_seq_ev_set_source(&ev, (unsigned char)outputPort);
        snd_seq_ev_set_dest(&ev, (unsigned char)output->client, (unsigned char)output->port);
        snd_seq_ev_set_direct(&ev);
        rc = snd_seq_event_output_direct(outputSeq, &ev);
        if (rc < 0) {
            setError(error, errorSize, "MIDI output", snd_strerror(rc));
            return -1;
        }
    }
    return 0;
}

void WMOutputClose(WMOutput *output)
{
    if (output == NULL) {
        return;
    }
    snd_midi_event_free(output->encoder);
    free(output);
    if (--outputUsers == 0) {
        snd_seq_close(outputSeq);
        outputSeq = NULL;
        outputClient = -1;
    }
}

#else

/* ---- byte stream devices: raw device nodes, sndio ----
 * A reader thread per open input. */

typedef struct Device Device;   /* the backend's open handle */

static Device *openDevice(const char *identifier, int forInput, char *error, size_t errorSize);
static void closeDevice(Device *device);
/* Waits up to POLL_MS. Bytes read, 0 for none yet, -1 when the device has
 * gone. */
static long readDevice(Device *device, uint8_t *buffer, size_t size);
static int writeDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize);

struct WMInput {
    Device *device;
    WMParser parser;
    WMInputSink sink;
    void *context;
    pthread_t thread;
    volatile int quit;
};

struct WMOutput {
    Device *device;
};

static void *readInput(void *arg)
{
    WMInput *in = arg;
    int gone = 0;

    while (!in->quit) {
        uint8_t buffer[256];
        long n;
        if (gone) {
            /* Unplugged: nothing more comes; the owner closes the input
             * when it sees the port missing from the list. */
            poll(NULL, 0, POLL_MS);
            continue;
        }
        n = readDevice(in->device, buffer, sizeof buffer);
        if (n < 0) {
            gone = 1;
        } else if (n > 0) {
            WMParserFeed(&in->parser, buffer, (size_t)n, in->sink, in->context);
        }
    }
    return NULL;
}

WMInput *WMInputOpen(const char *identifier, WMInputSink sink, void *context,
                     char *error, size_t errorSize)
{
    WMInput *in = calloc(1, sizeof *in);

    if (in == NULL || WMParserInit(&in->parser) != 0) {
        free(in);
        setError(error, errorSize, "MIDI input", "out of memory");
        return NULL;
    }
    in->sink = sink;
    in->context = context;
    in->device = openDevice(identifier, 1, error, errorSize);
    if (in->device == NULL) {
        WMParserFree(&in->parser);
        free(in);
        return NULL;
    }
    if (pthread_create(&in->thread, NULL, readInput, in) != 0) {
        setError(error, errorSize, "MIDI input", "cannot start the reader thread");
        closeDevice(in->device);
        WMParserFree(&in->parser);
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
    input->quit = 1;
    pthread_join(input->thread, NULL);
    closeDevice(input->device);
    WMParserFree(&input->parser);
    free(input);
}

WMOutput *WMOutputOpen(const char *identifier, char *error, size_t errorSize)
{
    WMOutput *out = calloc(1, sizeof *out);

    if (out == NULL) {
        setError(error, errorSize, "MIDI output", "out of memory");
        return NULL;
    }
    out->device = openDevice(identifier, 0, error, errorSize);
    if (out->device == NULL) {
        free(out);
        return NULL;
    }
    return out;
}

int WMOutputSend(WMOutput *output, const uint8_t *bytes, size_t length,
                 char *error, size_t errorSize)
{
    return writeDevice(output->device, bytes, length, error, errorSize);
}

void WMOutputClose(WMOutput *output)
{
    if (output == NULL) {
        return;
    }
    closeDevice(output->device);
    free(output);
}

#if defined(WM_MIDI_RAW)

/* ---- raw device nodes: /dev/umidiN.M of uaudio(4) ----
 * Each node is a port in both directions; the input and the output of one
 * node are opened separately, for reading and for writing. */

#define NODE_PREFIX "umidi"
/* Elsewhere only for testing the whole path without a device: FIFOs there
 * stand in for the nodes. */
#ifndef WM_RAW_DEVICE_DIR
#define WM_RAW_DEVICE_DIR "/dev"
#endif

struct Device {
    int fd;
};

const char *WMBackendName(void)
{
    return "raw MIDI devices";
}

static int compareNames(const void *a, const void *b)
{
    return strcmp(((const WMPortInfo *)a)->identifier, ((const WMPortInfo *)b)->identifier);
}

static int listNodes(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    DIR *dir = opendir(WM_RAW_DEVICE_DIR);
    struct dirent *e;
    size_t count = 0;

    if (dir == NULL) {
        setError(error, errorSize, "cannot list " WM_RAW_DEVICE_DIR, strerror(errno));
        return -1;
    }
    while ((e = readdir(dir)) != NULL) {
        char path[sizeof ports[0].identifier];
        if (strncmp(e->d_name, NODE_PREFIX, strlen(NODE_PREFIX)) != 0) {
            continue;
        }
        if (count < capacity) {
            snprintf(path, sizeof path, WM_RAW_DEVICE_DIR "/%s", e->d_name);
            fillPort(&ports[count], path, e->d_name);
        }
        count++;
    }
    closedir(dir);
    /* readdir's order is the directory's: sorted, ports keep their place
     * in a page's list while others come and go. */
    qsort(ports, count < capacity ? count : capacity, sizeof *ports, compareNames);
    return (int)count;
}

int WMListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return listNodes(ports, capacity, error, errorSize);
}

int WMListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return listNodes(ports, capacity, error, errorSize);
}

static Device *openDevice(const char *identifier, int forInput, char *error, size_t errorSize)
{
    Device *d;
    int fd;

    /* The identifier comes from a page: never open anything but a MIDI node. */
    if (strncmp(identifier, WM_RAW_DEVICE_DIR "/" NODE_PREFIX,
                strlen(WM_RAW_DEVICE_DIR "/" NODE_PREFIX)) != 0
        || strchr(identifier + strlen(WM_RAW_DEVICE_DIR "/"), '/') != NULL) {
        setError(error, errorSize, "not a MIDI device", identifier);
        return NULL;
    }
    fd = open(identifier, (forInput ? O_RDONLY | O_NONBLOCK : O_WRONLY) | O_CLOEXEC);
    if (fd < 0) {
        setError(error, errorSize, identifier, strerror(errno));
        return NULL;
    }
    d = calloc(1, sizeof *d);
    if (d == NULL) {
        close(fd);
        setError(error, errorSize, identifier, "out of memory");
        return NULL;
    }
    d->fd = fd;
    return d;
}

static void closeDevice(Device *device)
{
    close(device->fd);
    free(device);
}

static long readDevice(Device *device, uint8_t *buffer, size_t size)
{
    struct pollfd p = {device->fd, POLLIN, 0};
    ssize_t n;

    if (poll(&p, 1, POLL_MS) <= 0) {
        return 0;
    }
    if (p.revents & (POLLHUP | POLLERR | POLLNVAL)) {
        return -1;
    }
    n = read(device->fd, buffer, size);
    if (n < 0) {
        return (errno == EAGAIN || errno == EINTR) ? 0 : -1;
    }
    /* End of file: the device went away. */
    return n == 0 ? -1 : (long)n;
}

static int writeDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    while (length > 0) {
        ssize_t n = write(device->fd, bytes, length);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            setError(error, errorSize, "MIDI output", strerror(errno));
            return -1;
        }
        bytes += n;
        length -= (size_t)n;
    }
    return 0;
}

#elif defined(WM_MIDI_SNDIO)

/* ---- sndio: rmidi/N for the MIDI devices, midithru/0 for programs ---- */

#define MAX_RMIDI 16

struct Device {
    struct mio_hdl *hdl;
};

const char *WMBackendName(void)
{
    return "sndio";
}

static int listSndio(WMPortInfo *ports, size_t capacity)
{
    size_t count = 0;
    int i;

    /* sndio cannot list devices: those of midi(4) are the device nodes. */
    for (i = 0; i < MAX_RMIDI; i++) {
        char node[32], name[32];
        struct stat st;
        snprintf(node, sizeof node, "/dev/rmidi%d", i);
        if (stat(node, &st) != 0) {
            continue;
        }
        if (count < capacity) {
            snprintf(name, sizeof name, "rmidi/%d", i);
            fillPort(&ports[count], name, name);
        }
        count++;
    }
    if (count < capacity) {
        fillPort(&ports[count], "midithru/0", "MIDI Thru");
    }
    count++;
    return (int)count;
}

int WMListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return listSndio(ports, capacity);
}

int WMListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return listSndio(ports, capacity);
}

static Device *openDevice(const char *identifier, int forInput, char *error, size_t errorSize)
{
    Device *d;
    struct mio_hdl *hdl;

    /* The identifier comes from a page: only the ports listed above. */
    if (strncmp(identifier, "rmidi/", 6) != 0 && strcmp(identifier, "midithru/0") != 0) {
        setError(error, errorSize, "not a MIDI port", identifier);
        return NULL;
    }
    hdl = mio_open(identifier, forInput ? MIO_IN : MIO_OUT, forInput);
    if (hdl == NULL) {
        setError(error, errorSize, identifier, "sndio cannot open it");
        return NULL;
    }
    d = calloc(1, sizeof *d);
    if (d == NULL) {
        mio_close(hdl);
        setError(error, errorSize, identifier, "out of memory");
        return NULL;
    }
    d->hdl = hdl;
    return d;
}

static void closeDevice(Device *device)
{
    mio_close(device->hdl);
    free(device);
}

static long readDevice(Device *device, uint8_t *buffer, size_t size)
{
    struct pollfd p[8];
    int n = mio_nfds(device->hdl);
    size_t got;

    if (n <= 0 || n > 8) {
        return -1;
    }
    n = mio_pollfd(device->hdl, p, POLLIN);
    if (poll(p, (nfds_t)n, POLL_MS) <= 0) {
        return mio_eof(device->hdl) ? -1 : 0;
    }
    if (!(mio_revents(device->hdl, p) & POLLIN)) {
        return mio_eof(device->hdl) ? -1 : 0;
    }
    got = mio_read(device->hdl, buffer, size);
    if (got == 0 && mio_eof(device->hdl)) {
        return -1;
    }
    return (long)got;
}

static int writeDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    if (mio_write(device->hdl, bytes, length) != length) {
        setError(error, errorSize, "MIDI output", "sndio did not take the message");
        return -1;
    }
    return 0;
}

#endif

#endif
