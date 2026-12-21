/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web MIDI's ports that are byte streams (WebMIDIBackend.h): the device
 * nodes of FreeBSD, DragonFly and NetBSD, and sndio's ports on OpenBSD.
 * The raw device reader follows Composer (Engine/CPMidiIn.c, Copyright (c)
 * 2026 Simon Peter, BSD-2-Clause). */

#include "WebMIDIBackend.h"

#if defined(WM_HAVE_NODES) || defined(WM_HAVE_SNDIO)

#include "WebMIDIBytes.h"

#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#if defined(WM_HAVE_NODES)
#include <dirent.h>
#include <fcntl.h>
#else
#include <sndio.h>
#include <sys/stat.h>
#endif

/* ---- byte stream devices: raw device nodes, sndio ----
 * A reader thread per open input. */

typedef struct Device Device;   /* the backend's open handle */

static Device *streamOpenDevice(const char *identifier, int forInput, char *error, size_t errorSize);
static void streamCloseDevice(Device *device);
/* Waits up to WM_POLL_MS. Bytes read, 0 for none yet, -1 when the device has
 * gone. */
static long streamReadDevice(Device *device, uint8_t *buffer, size_t size);
static int streamWriteDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize);

typedef struct StreamInput StreamInput;

struct StreamInput {
    Device *device;
    WMParser parser;
    WMInputSink sink;
    void *context;
    pthread_t thread;
    volatile int quit;
};

typedef struct StreamOutput StreamOutput;

struct StreamOutput {
    Device *device;
};

static void *streamReadInput(void *arg)
{
    StreamInput *in = arg;
    int gone = 0;

    while (!in->quit) {
        uint8_t buffer[256];
        long n;
        if (gone) {
            /* Unplugged: nothing more comes; the owner closes the input
             * when it sees the port missing from the list. */
            poll(NULL, 0, WM_POLL_MS);
            continue;
        }
        n = streamReadDevice(in->device, buffer, sizeof buffer);
        if (n < 0) {
            gone = 1;
        } else if (n > 0) {
            WMParserFeed(&in->parser, buffer, (size_t)n, in->sink, in->context);
        }
    }
    return NULL;
}

static void *streamOpenInput(const char *identifier, WMInputSink sink, void *context,
                       char *error, size_t errorSize)
{
    StreamInput *in = calloc(1, sizeof *in);

    if (in == NULL || WMParserInit(&in->parser) != 0) {
        free(in);
        WMSetError(error, errorSize, "MIDI input", "out of memory");
        return NULL;
    }
    in->sink = sink;
    in->context = context;
    in->device = streamOpenDevice(identifier, 1, error, errorSize);
    if (in->device == NULL) {
        WMParserFree(&in->parser);
        free(in);
        return NULL;
    }
    if (pthread_create(&in->thread, NULL, streamReadInput, in) != 0) {
        WMSetError(error, errorSize, "MIDI input", "cannot start the reader thread");
        streamCloseDevice(in->device);
        WMParserFree(&in->parser);
        free(in);
        return NULL;
    }
    return in;
}

static void streamCloseInput(void *opened)
{
    StreamInput *input = opened;
    if (input == NULL) {
        return;
    }
    input->quit = 1;
    pthread_join(input->thread, NULL);
    streamCloseDevice(input->device);
    WMParserFree(&input->parser);
    free(input);
}

static void *streamOpenOutput(const char *identifier, char *error, size_t errorSize)
{
    StreamOutput *out = calloc(1, sizeof *out);

    if (out == NULL) {
        WMSetError(error, errorSize, "MIDI output", "out of memory");
        return NULL;
    }
    out->device = streamOpenDevice(identifier, 0, error, errorSize);
    if (out->device == NULL) {
        free(out);
        return NULL;
    }
    return out;
}

static int streamSendMessage(void *opened, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    StreamOutput *output = opened;
    return streamWriteDevice(output->device, bytes, length, error, errorSize);
}

static void streamCloseOutput(void *opened)
{
    StreamOutput *output = opened;
    if (output == NULL) {
        return;
    }
    streamCloseDevice(output->device);
    free(output);
}

#if defined(WM_HAVE_NODES)

/* ---- device nodes: uaudio(4)'s /dev/umidiN.M, NetBSD's /dev/rmidiN ----
 * Each node is a port in both directions; the input and the output of one
 * node are opened separately, for reading and for writing. */

#if defined(__NetBSD__)
#define NODE_PREFIX "rmidi"
#else
#define NODE_PREFIX "umidi"
#endif
/* Elsewhere only for testing the whole path without a device: FIFOs there
 * stand in for the nodes. */
#ifndef WM_RAW_DEVICE_DIR
#define WM_RAW_DEVICE_DIR "/dev"
#endif
#define MAX_HELD 32

struct Device {
    int fd;
    char path[sizeof ((WMPortInfo *)0)->identifier];
};

/* The nodes Browser has open, so that listing does not take them for
 * another program's (see streamListNodes). Main thread only. */
static Device *streamHeld[MAX_HELD];

static int streamIsHeld(const char *path)
{
    int i;
    for (i = 0; i < MAX_HELD; i++) {
        if (streamHeld[i] && strcmp(streamHeld[i]->path, path) == 0) {
            return 1;
        }
    }
    return 0;
}

static int streamCompareNames(const void *a, const void *b)
{
    return strcmp(((const WMPortInfo *)a)->identifier, ((const WMPortInfo *)b)->identifier);
}

/* A node another program holds cannot be opened (EBUSY): it is left out,
 * which is what keeps a device alsa-seq-server took over from appearing a
 * second time, next to its ALSA sequencer port. */
static int streamListNodes(WMPortInfo *ports, size_t capacity, int forInput, char *error, size_t errorSize)
{
    DIR *dir = opendir(WM_RAW_DEVICE_DIR);
    struct dirent *e;
    size_t count = 0;

    if (dir == NULL) {
        WMSetError(error, errorSize, "cannot list " WM_RAW_DEVICE_DIR, strerror(errno));
        return -1;
    }
    while ((e = readdir(dir)) != NULL) {
        char path[sizeof ports[0].identifier];
        if (strncmp(e->d_name, NODE_PREFIX, strlen(NODE_PREFIX)) != 0) {
            continue;
        }
        snprintf(path, sizeof path, WM_RAW_DEVICE_DIR "/%s", e->d_name);
        if (!streamIsHeld(path)) {
            int fd = open(path, (forInput ? O_RDONLY : O_WRONLY) | O_NONBLOCK | O_CLOEXEC);
            if (fd < 0 && errno == EBUSY) {
                continue;
            }
            if (fd >= 0) {
                close(fd);
            }
        }
        if (count < capacity) {
            WMFillPort(&ports[count], path, e->d_name);
        }
        count++;
    }
    closedir(dir);
    /* readdir's order is the directory's: sorted, ports keep their place
     * in a page's list while others come and go. */
    qsort(ports, count < capacity ? count : capacity, sizeof *ports, streamCompareNames);
    return (int)count;
}

static int streamListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return streamListNodes(ports, capacity, 1, error, errorSize);
}

static int streamListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    return streamListNodes(ports, capacity, 0, error, errorSize);
}

static int streamOwns(const char *identifier)
{
    /* The identifier comes from a page: never anything but a MIDI node. */
    return strncmp(identifier, WM_RAW_DEVICE_DIR "/" NODE_PREFIX,
                   strlen(WM_RAW_DEVICE_DIR "/" NODE_PREFIX)) == 0
           && strchr(identifier + strlen(WM_RAW_DEVICE_DIR "/"), '/') == NULL;
}

static int streamAvailable(char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return 1;
}

static Device *streamOpenDevice(const char *identifier, int forInput, char *error, size_t errorSize)
{
    Device *d;
    int fd, i;

    if (!streamOwns(identifier)) {
        WMSetError(error, errorSize, "not a MIDI device", identifier);
        return NULL;
    }
    for (i = 0; i < MAX_HELD && streamHeld[i]; i++) {
    }
    if (i == MAX_HELD) {
        WMSetError(error, errorSize, identifier, "too many MIDI ports open");
        return NULL;
    }
    fd = open(identifier, (forInput ? O_RDONLY | O_NONBLOCK : O_WRONLY) | O_CLOEXEC);
    if (fd < 0) {
        WMSetError(error, errorSize, identifier, strerror(errno));
        return NULL;
    }
    d = calloc(1, sizeof *d);
    if (d == NULL) {
        close(fd);
        WMSetError(error, errorSize, identifier, "out of memory");
        return NULL;
    }
    d->fd = fd;
    snprintf(d->path, sizeof d->path, "%s", identifier);
    streamHeld[i] = d;
    return d;
}

static void streamCloseDevice(Device *device)
{
    int i;
    for (i = 0; i < MAX_HELD; i++) {
        if (streamHeld[i] == device) {
            streamHeld[i] = NULL;
        }
    }
    close(device->fd);
    free(device);
}

static long streamReadDevice(Device *device, uint8_t *buffer, size_t size)
{
    struct pollfd p = {device->fd, POLLIN, 0};
    ssize_t n;

    if (poll(&p, 1, WM_POLL_MS) <= 0) {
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

static int streamWriteDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    while (length > 0) {
        ssize_t n = write(device->fd, bytes, length);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            WMSetError(error, errorSize, "MIDI output", strerror(errno));
            return -1;
        }
        bytes += n;
        length -= (size_t)n;
    }
    return 0;
}

#else /* WM_HAVE_SNDIO */

/* ---- sndio: rmidi/N for the MIDI devices, midithru/0 for programs ---- */

#define MAX_RMIDI 16

struct Device {
    struct mio_hdl *hdl;
};

static int streamListSndio(WMPortInfo *ports, size_t capacity)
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
            WMFillPort(&ports[count], name, name);
        }
        count++;
    }
    if (count < capacity) {
        WMFillPort(&ports[count], "midithru/0", "MIDI Thru");
    }
    count++;
    return (int)count;
}

static int streamListInputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return streamListSndio(ports, capacity);
}

static int streamListOutputs(WMPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return streamListSndio(ports, capacity);
}

/* The identifier comes from a page: only the ports listed above. */
static int streamOwns(const char *identifier)
{
    return strncmp(identifier, "rmidi/", 6) == 0 || strcmp(identifier, "midithru/0") == 0;
}

static int streamAvailable(char *error, size_t errorSize)
{
    (void)error;
    (void)errorSize;
    return 1;
}

static Device *streamOpenDevice(const char *identifier, int forInput, char *error, size_t errorSize)
{
    Device *d;
    struct mio_hdl *hdl;

    if (!streamOwns(identifier)) {
        WMSetError(error, errorSize, "not a MIDI port", identifier);
        return NULL;
    }
    hdl = mio_open(identifier, forInput ? MIO_IN : MIO_OUT, forInput);
    if (hdl == NULL) {
        WMSetError(error, errorSize, identifier, "sndio cannot open it");
        return NULL;
    }
    d = calloc(1, sizeof *d);
    if (d == NULL) {
        mio_close(hdl);
        WMSetError(error, errorSize, identifier, "out of memory");
        return NULL;
    }
    d->hdl = hdl;
    return d;
}

static void streamCloseDevice(Device *device)
{
    mio_close(device->hdl);
    free(device);
}

static long streamReadDevice(Device *device, uint8_t *buffer, size_t size)
{
    struct pollfd p[8];
    int n = mio_nfds(device->hdl);
    size_t got;

    if (n <= 0 || n > 8) {
        return -1;
    }
    n = mio_pollfd(device->hdl, p, POLLIN);
    if (poll(p, (nfds_t)n, WM_POLL_MS) <= 0) {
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

static int streamWriteDevice(Device *device, const uint8_t *bytes, size_t length,
                       char *error, size_t errorSize)
{
    if (mio_write(device->hdl, bytes, length) != length) {
        WMSetError(error, errorSize, "MIDI output", "sndio did not take the message");
        return -1;
    }
    return 0;
}

#endif

const WMBackend WMStreamBackend = {
#if defined(WM_HAVE_NODES)
    "MIDI device nodes",
#else
    "sndio",
#endif
    streamAvailable, streamOwns, streamListInputs, streamListOutputs, streamOpenInput, streamCloseInput, streamOpenOutput, streamSendMessage,
    streamCloseOutput
};

#endif
