/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The system's serial ports, for Web Serial: listing them with readable
 * names and USB ids, and reading and writing one through termios.
 *
 * Which nodes are ports comes from one table (WSPortPrefixes,
 * WebSerialAccess.h), chosen by the system Browser runs on. USB ids come
 * from libdevinfo on FreeBSD, NextBSD and DragonFly and from sysfs on
 * Linux; OpenBSD and NetBSD ports have none here yet.
 *
 * Plain C. Listing, opening, writing, signals and closing are called from
 * one thread (the main thread); each open port has a thread of its own
 * that reads, writes and drains, and reports through a sink. */

#ifndef WEBSERIALPORTS_H
#define WEBSERIALPORTS_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    char path[64];        /* the node opened: /dev/cuaU0 */
    char key[192];        /* what a grant is remembered by (WSMakeKey) */
    char name[160];       /* for people: "USB Single Serial (cuaU0)" */
    int usbVendorId;      /* -1 when not known */
    int usbProductId;
} WSPortInfo;

/* Fill up to capacity entries, sorted by path, and return how many ports
 * there are (may exceed capacity), or -1 with a message in error. */
int WSListPorts(WSPortInfo *ports, size_t capacity, char *error, size_t errorSize);

/* ---- the parts of the listing that read text ---- */

/* The value of key in a FreeBSD %pnpinfo string ("vendor=0x1a86
 * sernum=\"597\" ttyname=U0"), quotes removed. 1 when found. */
int WSPnpValue(const char *pnpinfo, const char *key, char *value, size_t size);
/* The product out of a FreeBSD device description: "vendor 0x1a86 USB
 * Single Serial, class 2/0, rev 1.10/4.45, addr 2" -> "USB Single Serial". */
void WSProductName(const char *description, char *name, size_t size);
/* "usb:1a86:55d3:<serial>" for a USB device that has a serial number: the
 * same device on any socket. Otherwise "path:<path>": a device without one
 * cannot be told from another of its kind, only by where it is. */
void WSMakeKey(WSPortInfo *port, const char *serialNumber);

/* ---- open ---- */

typedef enum {
    WSParityNone,
    WSParityEven,
    WSParityOdd
} WSParity;

typedef struct {
    unsigned long baudRate;
    int dataBits;          /* 7 or 8 */
    int stopBits;          /* 1 or 2 */
    WSParity parity;
    int hardwareFlowControl;
    unsigned long bufferSize;
} WSOptions;

/* The largest bufferSize the specification allows. */
#define WS_MAX_BUFFER_SIZE (16UL * 1024 * 1024)

/* SerialOptions as a page gives them (JSON numbers, enum strings, the
 * defaults already filled in) into options. 0, or -1 with the TypeError's
 * message in error. */
int WSMakeOptions(double baudRate, double dataBits, double stopBits, const char *parity,
                  double bufferSize, const char *flowControl, WSOptions *options,
                  char *error, size_t errorSize);

typedef struct WSPort WSPort;

typedef enum {
    WSEventData,       /* bytes read */
    WSEventWritten,    /* the write asked for has gone to the device */
    WSEventDrained,    /* the device has sent all that was written */
    WSEventFailed      /* bytes: why, NUL-terminated; nothing follows */
} WSEvent;

/* Called on the port's thread; quick, and must not call into this file.
 * No call is running or follows once WSPortClose has returned. */
typedef void (*WSPortSink)(void *context, WSEvent event, const uint8_t *bytes, size_t length);

/* NULL with a message in error, and *errnum the errno (EACCES when the
 * user may not open the node, 0 when it opened but would not take the
 * options). */
WSPort *WSPortOpen(const char *path, const WSOptions *options, WSPortSink sink, void *context,
                   int *errnum, char *error, size_t errorSize);
/* The same for a node already opened (SerialPortOpener's); the port owns fd
 * from then on, also when this fails. */
WSPort *WSPortOpenDescriptor(int fd, const WSOptions *options, WSPortSink sink, void *context,
                             char *error, size_t errorSize);
/* The page has taken length of the bytes WSEventData brought: the port
 * reads on while fewer than the open's bufferSize are waiting for it. */
void WSPortTaken(WSPort *port, size_t length);
/* Queues bytes; WSEventWritten once all have gone. One write at a time.
 * 0, or -1 with a message in error. */
int WSPortWrite(WSPort *port, const uint8_t *bytes, size_t length, char *error, size_t errorSize);
/* WSEventDrained once what was written has left the device. */
int WSPortDrain(WSPort *port, char *error, size_t errorSize);

enum {
    WSSignalDTR = 1,      /* data terminal ready, ours */
    WSSignalRTS = 2,      /* request to send, ours */
    WSSignalBreak = 4,    /* ours */
    WSSignalCTS = 8,      /* clear to send, the device's */
    WSSignalDSR = 16,     /* data set ready */
    WSSignalDCD = 32,     /* data carrier detect */
    WSSignalRI = 64       /* ring indicator */
};

/* Sets the signals in mask (DTR, RTS, break) to those in values. */
int WSPortSetSignals(WSPort *port, unsigned mask, unsigned values, char *error, size_t errorSize);
/* CTS, DSR, DCD and RI into *signals. */
int WSPortGetSignals(WSPort *port, unsigned *signals, char *error, size_t errorSize);
/* The termios file descriptor, for tests. */
int WSPortDescriptor(WSPort *port);
void WSPortClose(WSPort *port);

#ifdef __cplusplus
}
#endif

#endif
