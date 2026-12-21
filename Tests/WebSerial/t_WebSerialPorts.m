/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/WebSerialPorts.c"

#if defined(__linux__)
#include <pty.h>
#elif defined(__FreeBSD__) || defined(__DragonFly__)
#include <libutil.h>
#else
#include <util.h>
#endif

/* What the port's thread reported, in order. */
static pthread_mutex_t eventsLock = PTHREAD_MUTEX_INITIALIZER;
static uint8_t received[256];
static size_t receivedLength;
static int written, drained, failed;
static char failure[160];

static void collect(void *context, WSEvent event, const uint8_t *bytes, size_t length)
{
    (void)context;
    pthread_mutex_lock(&eventsLock);
    switch (event) {
    case WSEventData:
        if (receivedLength + length <= sizeof received) {
            memcpy(received + receivedLength, bytes, length);
            receivedLength += length;
        }
        break;
    case WSEventWritten:
        written++;
        break;
    case WSEventDrained:
        drained++;
        break;
    case WSEventFailed:
        failed++;
        snprintf(failure, sizeof failure, "%.*s", (int)length, (const char *)bytes);
        break;
    }
    pthread_mutex_unlock(&eventsLock);
}

/* Waits up to a second for *counter to reach n. */
static int waitFor(int *counter, size_t *length, size_t n)
{
    int i;
    size_t have = 0;

    for (i = 0; i < 100; i++) {
        pthread_mutex_lock(&eventsLock);
        have = counter ? (size_t)*counter : *length;
        pthread_mutex_unlock(&eventsLock);
        if (have >= n) {
            return 1;
        }
        usleep(10000);
    }
    return 0;
}

static unsigned long speedOf(int fd)
{
#if defined(__linux__)
    struct termios2 t2;
    return ioctl(fd, TCGETS2, &t2) == 0 ? (unsigned long)t2.c_ospeed : 0;
#else
    struct termios t;
    return tcgetattr(fd, &t) == 0 ? (unsigned long)cfgetospeed(&t) : 0;
#endif
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    WSOptions o;
    char error[256], value[96];

    START_SET("options")
    PASS(WSMakeOptions(9600, 8, 1, "none", 255, "none", &o, error, sizeof error) == 0
         && o.baudRate == 9600 && o.dataBits == 8 && o.stopBits == 1 && o.parity == WSParityNone
         && o.bufferSize == 255 && !o.hardwareFlowControl, "the defaults");
    PASS(WSMakeOptions(31250, 7, 2, "odd", 4096, "hardware", &o, error, sizeof error) == 0
         && o.baudRate == 31250 && o.dataBits == 7 && o.stopBits == 2 && o.parity == WSParityOdd
         && o.hardwareFlowControl, "MIDI's rate, 7O2, hardware flow control");
    PASS(WSMakeOptions(0, 8, 1, "none", 255, "none", &o, error, sizeof error) == -1
         && strcmp(error, "Requested baud rate must be greater than zero.") == 0, "baud rate 0");
    PASS(WSMakeOptions(9600.5, 8, 1, "none", 255, "none", &o, error, sizeof error) == -1,
         "a fractional baud rate");
    PASS(WSMakeOptions(9600, 6, 1, "none", 255, "none", &o, error, sizeof error) == -1
         && strstr(error, "data bits") != NULL, "6 data bits");
    PASS(WSMakeOptions(9600, 8, 3, "none", 255, "none", &o, error, sizeof error) == -1
         && strstr(error, "stop bits") != NULL, "3 stop bits");
    PASS(WSMakeOptions(9600, 8, 1, "mark", 255, "none", &o, error, sizeof error) == -1,
         "mark parity");
    PASS(WSMakeOptions(9600, 8, 1, "none", 0, "none", &o, error, sizeof error) == -1
         && strstr(error, "buffer size") != NULL, "buffer size 0");
    PASS(WSMakeOptions(9600, 8, 1, "none", WS_MAX_BUFFER_SIZE, "none", &o, error, sizeof error) == 0,
         "a 16 MiB buffer");
    PASS(WSMakeOptions(9600, 8, 1, "none", WS_MAX_BUFFER_SIZE + 1, "none", &o, error, sizeof error)
         == -1, "a larger buffer");
    PASS(WSMakeOptions(9600, 8, 1, "none", 255, "software", &o, error, sizeof error) == -1,
         "software flow control is not in the specification");
    END_SET("options")

    START_SET("the listing's parsers")
    {
        /* The Pi's CH9102, as libdevinfo gives it. */
        const char *pnp = "vendor=0x1a86 product=0x55d3 devclass=0x02 devsubclass=0x00 devproto=0x00 "
                          "sernum=\"5971027391\" release=0x0445 mode=host intclass=0x02 "
                          "intsubclass=0x02 intprotocol=0x01 ttyname=U0 ttyports=1";
        WSPortInfo p;

        PASS(WSPnpValue(pnp, "vendor", value, sizeof value) && strcmp(value, "0x1a86") == 0,
             "vendor");
        PASS(WSPnpValue(pnp, "product", value, sizeof value) && strcmp(value, "0x55d3") == 0,
             "product");
        PASS(WSPnpValue(pnp, "sernum", value, sizeof value) && strcmp(value, "5971027391") == 0,
             "the serial number, unquoted");
        PASS(WSPnpValue(pnp, "ttyname", value, sizeof value) && strcmp(value, "U0") == 0,
             "the tty name");
        PASS(!WSPnpValue(pnp, "ttyname2", value, sizeof value), "no such key");
        PASS(!WSPnpValue(pnp, "port", value, sizeof value), "no key matched inside another");
        PASS(WSPnpValue("sernum=\"a ttyname=U9\" ttyname=U1", "ttyname", value, sizeof value)
             && strcmp(value, "U1") == 0, "a quoted value is skipped whole");
        PASS(WSPnpValue("name=serial@7d001000 compat=arm,pl011 ", "compat", value, sizeof value)
             && strcmp(value, "arm,pl011") == 0, "a UART's pnpinfo");

        WSProductName("vendor 0x1a86 USB Single Serial, class 2/0, rev 1.10/4.45, addr 2",
                      value, sizeof value);
        PASS(strcmp(value, "USB Single Serial") == 0, "a device with no manufacturer string");
        WSProductName("FTDI FT232R USB UART, class 0/0, rev 2.00/6.00, addr 3", value, sizeof value);
        PASS(strcmp(value, "FTDI FT232R USB UART") == 0, "a device with one");
        WSProductName("PrimeCell UART (PL011)", value, sizeof value);
        PASS(strcmp(value, "PrimeCell UART (PL011)") == 0, "a UART");

        memset(&p, 0, sizeof p);
        snprintf(p.path, sizeof p.path, "/dev/cuaU0");
        p.usbVendorId = 0x1a86;
        p.usbProductId = 0x55d3;
        WSMakeKey(&p, "5971027391");
        PASS(strcmp(p.key, "usb:1a86:55d3:5971027391") == 0, "a USB device with a serial number");
        WSMakeKey(&p, "");
        PASS(strcmp(p.key, "path:/dev/cuaU0") == 0, "without one, the path");
        p.usbVendorId = p.usbProductId = -1;
        WSMakeKey(&p, NULL);
        PASS(strcmp(p.key, "path:/dev/cuaU0") == 0, "not USB, the path");
    }
    END_SET("the listing's parsers")

    START_SET("the listing")
    {
        WSPortInfo ports[32];
        int n = WSListPorts(ports, 32, error, sizeof error), i, ok = 1;

        PASS(n >= 0, "lists (%s)", n < 0 ? error : "ok");
        for (i = 0; i < n && i < 32; i++) {
            printf("  %s  %s  %s  %04x:%04x\n", ports[i].path, ports[i].name, ports[i].key,
                   ports[i].usbVendorId & 0xffff, ports[i].usbProductId & 0xffff);
            ok = ok && WSIsPortPath(WSSystemName(), ports[i].path);
            if (i > 0) {
                ok = ok && strcmp(ports[i - 1].path, ports[i].path) < 0;
            }
        }
        PASS(ok, "only port nodes, in order");
        /* The device on the test Pi. */
        for (i = 0; i < n && i < 32; i++) {
            if (strcmp(ports[i].path, "/dev/cuaU0") == 0 && ports[i].usbVendorId == 0x1a86) {
                PASS(ports[i].usbProductId == 0x55d3
                     && strcmp(ports[i].key, "usb:1a86:55d3:5971027391") == 0
                     && strcmp(ports[i].name, "USB Single Serial (cuaU0)") == 0,
                     "the Pi's CH9102 with its ids, serial number and name");
            }
        }
    }
    END_SET("the listing")

    START_SET("a pty as a port")
    {
        int master, slave, errnum;
        char *path;
        WSPort *port, *again;
        struct termios t;
        char buffer[16];
        ssize_t n;
        unsigned signals;

        NEED(PASS(openpty(&master, &slave, NULL, NULL, NULL) == 0, "a pty"));
        path = strdup(ttyname(slave));
        WSMakeOptions(31250, 8, 1, "none", 255, "none", &o, error, sizeof error);
        port = WSPortOpen(path, &o, collect, NULL, &errnum, error, sizeof error);
        close(slave);
        NEED(PASS(port != NULL, "opens %s (%s)", path, port ? "ok" : error));
        PASS(speedOf(WSPortDescriptor(port)) == 31250, "at 31250 baud, which has no B constant");
        tcgetattr(WSPortDescriptor(port), &t);
        PASS((t.c_cflag & CSIZE) == CS8 && !(t.c_cflag & PARENB) && !(t.c_cflag & CSTOPB)
             && !(t.c_cflag & CRTSCTS) && (t.c_cflag & CLOCAL) && !(t.c_lflag & ICANON)
             && !(t.c_lflag & ECHO), "raw 8N1");

        again = WSPortOpen(path, &o, collect, NULL, &errnum, error, sizeof error);
        if (geteuid() == 0) {
            /* An exclusive port (TIOCEXCL) is refused to everyone but root,
               who opens it again: a CI container runs as root. */
            printf("  not checked: root can open an exclusive port again\n");
            if (again) {
                WSPortClose(again);
            }
        } else {
            PASS(again == NULL && errnum == EBUSY, "a second open fails: the port is exclusive (%s)",
                 error);
        }

        PASS(write(master, "hello", 5) == 5 && waitFor(NULL, &receivedLength, 5)
             && memcmp(received, "hello", 5) == 0, "what the device sends arrives");
        PASS(WSPortWrite(port, (const uint8_t *)"world", 5, error, sizeof error) == 0
             && waitFor(&written, NULL, 1), "a write is reported done");
        n = read(master, buffer, sizeof buffer);
        PASS(n == 5 && memcmp(buffer, "world", 5) == 0, "and the device got it");
        PASS(WSPortDrain(port, error, sizeof error) == 0 && waitFor(&drained, NULL, 1),
             "a drain is reported done");
        if (WSPortGetSignals(port, &signals, error, sizeof error) == 0) {
            printf("  pty signals: %#x\n", signals);
        } else {
            printf("  a pty has no modem signals here: %s\n", error);
        }
        close(master);
        PASS(waitFor(&failed, NULL, 1) && strcmp(failure, "The device has been lost.") == 0,
             "the device going away is reported");
        WSPortClose(port);
        free(path);
    }
    END_SET("a pty as a port")

    START_SET("a page reading slowly")
    {
        int master, slave, errnum;
        char *path;
        WSPort *port;

        NEED(PASS(openpty(&master, &slave, NULL, NULL, NULL) == 0, "a pty"));
        path = strdup(ttyname(slave));
        WSMakeOptions(9600, 8, 1, "none", 8, "none", &o, error, sizeof error);
        pthread_mutex_lock(&eventsLock);
        receivedLength = 0;
        failed = 0;
        pthread_mutex_unlock(&eventsLock);
        port = WSPortOpen(path, &o, collect, NULL, &errnum, error, sizeof error);
        close(slave);
        NEED(PASS(port != NULL, "opens %s (%s)", path, port ? "ok" : error));
        PASS(write(master, "abcdefghijklmnopqrst", 20) == 20 && waitFor(NULL, &receivedLength, 8),
             "the device sends 20 bytes; the first 8 arrive");
        usleep(300000);
        PASS(receivedLength == 8, "no more than bufferSize while the page has not taken them (%zu)",
             receivedLength);
        WSPortTaken(port, 8);
        PASS(waitFor(NULL, &receivedLength, 16), "8 taken, 8 more arrive");
        WSPortTaken(port, 8);
        PASS(waitFor(NULL, &receivedLength, 20) && memcmp(received, "abcdefghijklmnopqrst", 20) == 0,
             "and the rest, nothing lost");
        WSPortClose(port);
        close(master);
        free(path);
    }
    END_SET("a page reading slowly")

    START_SET("framing on a pty")
    {
        int master, slave, errnum;
        WSPort *port;
        #if !defined(__linux__)
        struct termios t;
#endif

        openpty(&master, &slave, NULL, NULL, NULL);
        WSMakeOptions(115200, 7, 2, "even", 255, "hardware", &o, error, sizeof error);
        port = WSPortOpen(ttyname(slave), &o, collect, NULL, &errnum, error, sizeof error);
        close(slave);
#if defined(__linux__)
        /* Linux's ptys keep CS8 and no parity whatever they are told. */
        PASS(port == NULL && strstr(error, "does not take 7 data bits, even parity, 2 stop bits") != NULL,
             "a pty that will not take 7E2 refuses clearly (%s)", error);
        if (port) {
            WSPortClose(port);
        }
#else
        NEED(PASS(port != NULL, "opens 7E2 with hardware flow control (%s)", port ? "ok" : error));
        tcgetattr(WSPortDescriptor(port), &t);
        PASS((t.c_cflag & CSIZE) == CS7 && (t.c_cflag & PARENB) && !(t.c_cflag & PARODD)
             && (t.c_cflag & CSTOPB) && (t.c_cflag & CRTSCTS), "7E2, RTS/CTS");
        PASS(speedOf(WSPortDescriptor(port)) == 115200, "115200 baud");
        WSPortClose(port);
#endif
        close(master);
    }
    END_SET("framing on a pty")

    [arp release];
    return 0;
}
