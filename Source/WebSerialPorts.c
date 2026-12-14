/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* None of the user's other software talks to serial ports (searched for
 * cfsetspeed and tcsetattr), so this follows termios(4) and, for any baud
 * rate on Linux, termios2 as the kernel documents it. The reader thread
 * follows WebMIDIPorts.c. */

#include "WebSerialPorts.h"
#include "WebSerialAccess.h"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <devinfo.h>
#define WS_DEVINFO 1
#endif

#if defined(__linux__)
/* struct termios2 is in <asm/termbits.h>, which cannot be included next to
 * <termios.h>; TCGETS2 and TCSETS2 from <sys/ioctl.h> only need its name. */
struct termios2 {
    tcflag_t c_iflag, c_oflag, c_cflag, c_lflag;
    cc_t c_line;
    cc_t c_cc[19];
    speed_t c_ispeed, c_ospeed;
};
#ifndef BOTHER
#define BOTHER 0010000
#endif
#endif

#define READ_SIZE 4096

static void setError(char *error, size_t size, const char *what, const char *detail)
{
    if (error != NULL && size > 0) {
        if (detail != NULL) {
            snprintf(error, size, "%s: %s", what, detail);
        } else {
            snprintf(error, size, "%s", what);
        }
    }
}

/* ---- reading the system's descriptions ---- */

int WSPnpValue(const char *pnpinfo, const char *key, char *value, size_t size)
{
    size_t keyLength = strlen(key);
    const char *p = pnpinfo;

    while (*p) {
        const char *end;
        while (*p == ' ') {
            p++;
        }
        if (strncmp(p, key, keyLength) == 0 && p[keyLength] == '=') {
            p += keyLength + 1;
            if (*p == '"') {
                p++;
                end = strchr(p, '"');
                if (end == NULL) {
                    end = p + strlen(p);
                }
            } else {
                end = p + strcspn(p, " ");
            }
            snprintf(value, size, "%.*s", (int)(end - p), p);
            return 1;
        }
        /* The next word: past any quoted value, which may hold blanks. */
        while (*p && *p != ' ') {
            if (*p == '"') {
                end = strchr(p + 1, '"');
                p = end ? end + 1 : p + strlen(p);
            } else {
                p++;
            }
        }
    }
    return 0;
}

void WSProductName(const char *description, char *name, size_t size)
{
    const char *p = description;
    size_t length;

    /* A device without a manufacturer string is "vendor 0x1a86 ...". */
    if (strncmp(p, "vendor 0x", 9) == 0) {
        p += 9;
        while (isxdigit((unsigned char)*p)) {
            p++;
        }
        while (*p == ' ') {
            p++;
        }
    }
    length = strcspn(p, ",");
    while (length > 0 && p[length - 1] == ' ') {
        length--;
    }
    snprintf(name, size, "%.*s", (int)length, p);
}

void WSMakeKey(WSPortInfo *port, const char *serialNumber)
{
    if (port->usbVendorId >= 0 && port->usbProductId >= 0 && serialNumber != NULL
        && serialNumber[0] != '\0') {
        snprintf(port->key, sizeof port->key, "usb:%04x:%04x:%s", port->usbVendorId,
                 port->usbProductId, serialNumber);
    } else {
        snprintf(port->key, sizeof port->key, "path:%s", port->path);
    }
}

/* What is known of a node besides its name. */
typedef struct {
    char product[128];
    char serialNumber[96];
    int vendor, productId;
} WSDetails;

#if defined(WS_DEVINFO)

/* The USB serial adapters (their pnpinfo has ttyname=U0) and the UARTs
 * (uart0 is ttyu0) of the device tree. */
#define MAX_DEVICES 64

typedef struct {
    char tty[16];
    WSDetails details;
} WSDevice;

typedef struct {
    WSDevice devices[MAX_DEVICES];
    int count;
} WSDevices;

static int visitDevice(struct devinfo_dev *dev, void *arg)
{
    WSDevices *all = arg;
    char value[96];

    if (all->count < MAX_DEVICES && dev->dd_name != NULL) {
        WSDevice *d = &all->devices[all->count];
        memset(d, 0, sizeof *d);
        d->details.vendor = d->details.productId = -1;
        if (dev->dd_pnpinfo != NULL && WSPnpValue(dev->dd_pnpinfo, "ttyname", value, sizeof value)) {
            snprintf(d->tty, sizeof d->tty, "%s", value);
            if (WSPnpValue(dev->dd_pnpinfo, "vendor", value, sizeof value)) {
                d->details.vendor = (int)strtol(value, NULL, 16);
            }
            if (WSPnpValue(dev->dd_pnpinfo, "product", value, sizeof value)) {
                d->details.productId = (int)strtol(value, NULL, 16);
            }
            WSPnpValue(dev->dd_pnpinfo, "sernum", d->details.serialNumber,
                       sizeof d->details.serialNumber);
            WSProductName(dev->dd_desc ? dev->dd_desc : "", d->details.product,
                          sizeof d->details.product);
            all->count++;
        } else if (dev->dd_drivername != NULL && strcmp(dev->dd_drivername, "uart") == 0
                   && strncmp(dev->dd_name, "uart", 4) == 0) {
            snprintf(d->tty, sizeof d->tty, "u%s", dev->dd_name + 4);
            snprintf(d->details.product, sizeof d->details.product, "%s",
                     dev->dd_desc ? dev->dd_desc : "");
            all->count++;
        }
    }
    return devinfo_foreach_device_child(dev, visitDevice, arg);
}

static int loadDevices(WSDevices *all, char *error, size_t errorSize)
{
    struct devinfo_dev *root;
    int e;

    memset(all, 0, sizeof *all);
    e = devinfo_init();
    if (e != 0) {
        setError(error, errorSize, "cannot read the device tree", strerror(e));
        return -1;
    }
    root = devinfo_handle_to_device(DEVINFO_ROOT_DEVICE);
    if (root != NULL) {
        devinfo_foreach_device_child(root, visitDevice, all);
    }
    devinfo_free();
    return 0;
}

/* name is the node's: cuaU0, cuaU1.2 (a port of adapter U1), cuau0. */
static void detailsFromDevices(const WSDevices *all, const char *name, WSDetails *details)
{
    char tty[16];
    int i;

    snprintf(tty, sizeof tty, "%.*s", (int)strcspn(name + 3, "."), name + 3);
    for (i = 0; i < all->count; i++) {
        if (strcmp(all->devices[i].tty, tty) == 0) {
            *details = all->devices[i].details;
            return;
        }
    }
}

#endif

#if defined(__linux__)

static int readLine(const char *dir, const char *file, char *value, size_t size)
{
    char path[PATH_MAX];
    FILE *f;
    int ok;

    snprintf(path, sizeof path, "%s/%s", dir, file);
    f = fopen(path, "r");
    if (f == NULL) {
        return 0;
    }
    ok = fgets(value, (int)size, f) != NULL;
    fclose(f);
    if (ok) {
        value[strcspn(value, "\n")] = '\0';
    }
    return ok;
}

/* The USB device a tty belongs to is the nearest directory above its
 * interface that has an idVendor. */
static void detailsFromSysfs(const char *name, WSDetails *details)
{
    char link[PATH_MAX], dir[PATH_MAX], value[32];
    int up;

    snprintf(link, sizeof link, "/sys/class/tty/%s/device", name);
    if (realpath(link, dir) == NULL) {
        return;
    }
    for (up = 0; up < 6; up++) {
        char *slash;
        if (readLine(dir, "idVendor", value, sizeof value)) {
            details->vendor = (int)strtol(value, NULL, 16);
            if (readLine(dir, "idProduct", value, sizeof value)) {
                details->productId = (int)strtol(value, NULL, 16);
            }
            readLine(dir, "serial", details->serialNumber, sizeof details->serialNumber);
            readLine(dir, "product", details->product, sizeof details->product);
            return;
        }
        slash = strrchr(dir, '/');
        if (slash == NULL || slash == dir) {
            return;
        }
        *slash = '\0';
    }
}

#endif

static int comparePaths(const void *a, const void *b)
{
    return strcmp(((const WSPortInfo *)a)->path, ((const WSPortInfo *)b)->path);
}

int WSListPorts(WSPortInfo *ports, size_t capacity, char *error, size_t errorSize)
{
    const char *system = WSSystemName();
    DIR *dir;
    struct dirent *entry;
    size_t count = 0;
#if defined(WS_DEVINFO)
    static WSDevices devices;
#endif

    if (WSPortPrefixes(system) == NULL) {
        char what[96];
        snprintf(what, sizeof what, "Web Serial is not implemented on %s", system);
        setError(error, errorSize, what, NULL);
        return -1;
    }
#if defined(WS_DEVINFO)
    if (loadDevices(&devices, error, errorSize) != 0) {
        return -1;
    }
#endif
    dir = opendir("/dev");
    if (dir == NULL) {
        setError(error, errorSize, "cannot read /dev", strerror(errno));
        return -1;
    }
    while ((entry = readdir(dir)) != NULL) {
        char path[64];
        WSDetails details;
        WSPortInfo *p;

        snprintf(path, sizeof path, "/dev/%s", entry->d_name);
        if (!WSIsPortPath(system, path) || WSCheckPortNode(path, NULL, 0) != 0) {
            continue;
        }
        if (count >= capacity) {
            count++;
            continue;
        }
        memset(&details, 0, sizeof details);
        details.vendor = details.productId = -1;
#if defined(WS_DEVINFO)
        detailsFromDevices(&devices, entry->d_name, &details);
#elif defined(__linux__)
        detailsFromSysfs(entry->d_name, &details);
#endif
        p = &ports[count++];
        memset(p, 0, sizeof *p);
        snprintf(p->path, sizeof p->path, "%s", path);
        p->usbVendorId = details.vendor;
        p->usbProductId = details.productId;
        if (details.product[0]) {
            snprintf(p->name, sizeof p->name, "%s (%s)", details.product, entry->d_name);
        } else {
            snprintf(p->name, sizeof p->name, "Serial port %s", entry->d_name);
        }
        WSMakeKey(p, details.serialNumber);
    }
    closedir(dir);
    qsort(ports, count < capacity ? count : capacity, sizeof *ports, comparePaths);
    return (int)count;
}

/* ---- options ---- */

static int wholeIn(double value, double low, double high)
{
    return value >= low && value <= high && floor(value) == value;
}

int WSMakeOptions(double baudRate, double dataBits, double stopBits, const char *parity,
                  double bufferSize, const char *flowControl, WSOptions *options,
                  char *error, size_t errorSize)
{
    memset(options, 0, sizeof *options);
    if (!wholeIn(baudRate, 0, 4294967295.0)) {
        setError(error, errorSize, "baudRate is not an unsigned long", NULL);
        return -1;
    }
    if (baudRate == 0) {
        setError(error, errorSize, "Requested baud rate must be greater than zero.", NULL);
        return -1;
    }
    if (!(dataBits == 7 || dataBits == 8)) {
        setError(error, errorSize, "Requested number of data bits must be 7 or 8.", NULL);
        return -1;
    }
    if (!(stopBits == 1 || stopBits == 2)) {
        setError(error, errorSize, "Requested number of stop bits must be 1 or 2.", NULL);
        return -1;
    }
    if (!wholeIn(bufferSize, 0, 4294967295.0)) {
        setError(error, errorSize, "bufferSize is not an unsigned long", NULL);
        return -1;
    }
    if (bufferSize == 0) {
        setError(error, errorSize, "Requested buffer size must be greater than zero.", NULL);
        return -1;
    }
    if (bufferSize > WS_MAX_BUFFER_SIZE) {
        setError(error, errorSize, "Requested buffer size is too large.", NULL);
        return -1;
    }
    if (parity == NULL || strcmp(parity, "none") == 0) {
        options->parity = WSParityNone;
    } else if (strcmp(parity, "even") == 0) {
        options->parity = WSParityEven;
    } else if (strcmp(parity, "odd") == 0) {
        options->parity = WSParityOdd;
    } else {
        setError(error, errorSize, "parity is not one of none, even, odd", NULL);
        return -1;
    }
    if (flowControl == NULL || strcmp(flowControl, "none") == 0) {
        options->hardwareFlowControl = 0;
    } else if (strcmp(flowControl, "hardware") == 0) {
        options->hardwareFlowControl = 1;
    } else {
        setError(error, errorSize, "flowControl is not one of none, hardware", NULL);
        return -1;
    }
    options->baudRate = (unsigned long)baudRate;
    options->dataBits = (int)dataBits;
    options->stopBits = (int)stopBits;
    options->bufferSize = (unsigned long)bufferSize;
    return 0;
}

/* ---- the port ---- */

struct WSPort {
    int fd;
    int wake[2];                /* the main thread's nudge to the port's thread */
    pthread_t thread;
    pthread_mutex_t lock;       /* guards what follows */
    uint8_t *out;               /* the write in progress */
    size_t outLength, outDone;
    int drainWanted;
    int stopping;
    int failed;
    /* Bytes handed to the page that it has not taken yet; no more are read
       while they fill bufferSize, so a page reading slowly holds the device
       back (in the system's buffer and by flow control) instead of losing
       what it sends, as the specification has it. */
    size_t unread, bufferSize;
    WSPortSink sink;
    void *context;
};

/* Raw bytes with the page's framing; the speed is set apart. */
static void applyOptions(struct termios *t, const WSOptions *o)
{
    cfmakeraw(t);
    t->c_iflag &= ~(IXON | IXOFF | IXANY);
    t->c_cflag &= ~(CSIZE | PARENB | PARODD | CSTOPB | CRTSCTS);
    t->c_cflag |= CLOCAL | CREAD | HUPCL | (o->dataBits == 7 ? CS7 : CS8);
    if (o->parity != WSParityNone) {
        t->c_cflag |= PARENB | (o->parity == WSParityOdd ? PARODD : 0);
        t->c_iflag |= INPCK;
    }
    if (o->stopBits == 2) {
        t->c_cflag |= CSTOPB;
    }
    if (o->hardwareFlowControl) {
        t->c_cflag |= CRTSCTS;
    }
    /* The port's thread polls, so a read returns what is there. */
    t->c_cc[VMIN] = 1;
    t->c_cc[VTIME] = 0;
}

static int setSpeed(int fd, struct termios *t, unsigned long baud, char *error, size_t errorSize)
{
    char what[96];

#if defined(__linux__)
    /* glibc's cfsetspeed takes only the B constants; termios2 takes any
     * rate the driver can make. */
    struct termios2 t2;

    cfsetspeed(t, B38400);
    if (tcsetattr(fd, TCSANOW, t) != 0) {
        setError(error, errorSize, "cannot set the port up", strerror(errno));
        return -1;
    }
    if (ioctl(fd, TCGETS2, &t2) != 0) {
        setError(error, errorSize, "cannot read the port's speed (termios2)", strerror(errno));
        return -1;
    }
    t2.c_cflag &= ~CBAUD;
    t2.c_cflag |= BOTHER;
    t2.c_ispeed = t2.c_ospeed = (speed_t)baud;
    if (ioctl(fd, TCSETS2, &t2) != 0 || ioctl(fd, TCGETS2, &t2) != 0) {
        snprintf(what, sizeof what, "the device does not take %lu baud", baud);
        setError(error, errorSize, what, strerror(errno));
        return -1;
    }
    if (t2.c_ospeed != baud) {
        snprintf(what, sizeof what, "the device does not take %lu baud (it would use %lu)",
                 baud, (unsigned long)t2.c_ospeed);
        setError(error, errorSize, what, NULL);
        return -1;
    }
    return 0;
#else
    /* The BSDs' speed_t is the rate itself. */
    if (cfsetspeed(t, (speed_t)baud) != 0) {
        snprintf(what, sizeof what, "%lu baud", baud);
        setError(error, errorSize, what, strerror(errno));
        return -1;
    }
    if (tcsetattr(fd, TCSANOW, t) != 0) {
        snprintf(what, sizeof what, "the device does not take these options at %lu baud", baud);
        setError(error, errorSize, what, strerror(errno));
        return -1;
    }
    if (tcgetattr(fd, t) != 0) {
        setError(error, errorSize, "cannot read the port's settings back", strerror(errno));
        return -1;
    }
    if (cfgetospeed(t) != (speed_t)baud) {
        snprintf(what, sizeof what, "the device does not take %lu baud (it would use %lu)",
                 baud, (unsigned long)cfgetospeed(t));
        setError(error, errorSize, what, NULL);
        return -1;
    }
    return 0;
#endif
}

/* A driver may keep a setting it cannot make and still succeed. */
static int checkFraming(int fd, const WSOptions *o, char *error, size_t errorSize)
{
    struct termios t, want;
    const tcflag_t bits = CSIZE | PARENB | PARODD | CSTOPB | CRTSCTS;

    if (tcgetattr(fd, &t) != 0) {
        setError(error, errorSize, "cannot read the port's settings back", strerror(errno));
        return -1;
    }
    memset(&want, 0, sizeof want);
    applyOptions(&want, o);
    if ((t.c_cflag & bits) != (want.c_cflag & bits)) {
        char what[128];
        snprintf(what, sizeof what, "the device does not take %d data bits, %s parity, "
                 "%d stop bits%s", o->dataBits,
                 o->parity == WSParityNone ? "no" : o->parity == WSParityEven ? "even" : "odd",
                 o->stopBits, o->hardwareFlowControl ? " and hardware flow control" : "");
        setError(error, errorSize, what, NULL);
        return -1;
    }
    return 0;
}

static void fail(WSPort *p, const char *why)
{
    pthread_mutex_lock(&p->lock);
    p->failed = 1;
    pthread_mutex_unlock(&p->lock);
    p->sink(p->context, WSEventFailed, (const uint8_t *)why, strlen(why));
}

static void *runPort(void *arg)
{
    WSPort *p = arg;
    uint8_t buffer[READ_SIZE];
    char why[160];

    for (;;) {
        struct pollfd fds[2];
        int stop, writing, drain;
        size_t room;

        pthread_mutex_lock(&p->lock);
        stop = p->stopping;
        room = p->unread < p->bufferSize ? p->bufferSize - p->unread : 0;
        writing = p->outDone < p->outLength;
        drain = p->drainWanted;
        pthread_mutex_unlock(&p->lock);
        if (stop) {
            return NULL;
        }
        if (drain && !writing) {
            if (tcdrain(p->fd) != 0 && errno != EINTR) {
                snprintf(why, sizeof why, "cannot drain the port: %s", strerror(errno));
                fail(p, why);
                return NULL;
            }
            pthread_mutex_lock(&p->lock);
            p->drainWanted = 0;
            pthread_mutex_unlock(&p->lock);
            p->sink(p->context, WSEventDrained, NULL, 0);
            continue;
        }
        fds[0].fd = p->fd;
        fds[0].events = (room ? POLLIN : 0) | (writing ? POLLOUT : 0);
        fds[0].revents = 0;
        fds[1].fd = p->wake[0];
        fds[1].events = POLLIN;
        fds[1].revents = 0;
        if (poll(fds, 2, -1) < 0) {
            if (errno == EINTR) {
                continue;
            }
            snprintf(why, sizeof why, "cannot wait for the port: %s", strerror(errno));
            fail(p, why);
            return NULL;
        }
        if (fds[1].revents) {
            char drainBytes[64];
            while (read(p->wake[0], drainBytes, sizeof drainBytes) > 0) {
            }
        }
        if (fds[0].revents & (POLLERR | POLLNVAL)) {
            fail(p, "The device has been lost.");
            return NULL;
        }
        if (room && (fds[0].revents & (POLLIN | POLLHUP))) {
            ssize_t n = read(p->fd, buffer, room < sizeof buffer ? room : sizeof buffer);
            if (n > 0) {
                pthread_mutex_lock(&p->lock);
                p->unread += (size_t)n;
                pthread_mutex_unlock(&p->lock);
                p->sink(p->context, WSEventData, buffer, (size_t)n);
            } else if (n == 0 || (errno != EAGAIN && errno != EINTR)
                       || (fds[0].revents & POLLHUP)) {
                /* End of file or a hang-up on a port that ignores the
                 * modem lines (CLOCAL): the device is gone. */
                fail(p, "The device has been lost.");
                return NULL;
            }
        }
        if (fds[0].revents & POLLOUT) {
            ssize_t n;
            int done = 0;
            pthread_mutex_lock(&p->lock);
            n = write(p->fd, p->out + p->outDone, p->outLength - p->outDone);
            if (n > 0) {
                p->outDone += (size_t)n;
                if (p->outDone == p->outLength) {
                    free(p->out);
                    p->out = NULL;
                    p->outDone = p->outLength = 0;
                    done = 1;
                }
            }
            pthread_mutex_unlock(&p->lock);
            if (n < 0 && errno != EAGAIN && errno != EINTR) {
                snprintf(why, sizeof why, "cannot write to the port: %s", strerror(errno));
                fail(p, why);
                return NULL;
            }
            if (done) {
                p->sink(p->context, WSEventWritten, NULL, 0);
            }
        }
    }
}

WSPort *WSPortOpenDescriptor(int fd, const WSOptions *options, WSPortSink sink, void *context,
                             char *error, size_t errorSize)
{
    struct termios t;
    WSPort *p;
    int flags;

    /* Nobody else, Browser included, opens it while the page has it. */
    if (ioctl(fd, TIOCEXCL) != 0) {
        setError(error, errorSize, "cannot have the port to itself", strerror(errno));
        close(fd);
        return NULL;
    }
    flags = fcntl(fd, F_GETFL);
    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) != 0
        || fcntl(fd, F_SETFD, FD_CLOEXEC) != 0) {
        setError(error, errorSize, "cannot set the port up", strerror(errno));
        close(fd);
        return NULL;
    }
    if (tcgetattr(fd, &t) != 0) {
        setError(error, errorSize, "not a serial port", strerror(errno));
        close(fd);
        return NULL;
    }
    applyOptions(&t, options);
    if (setSpeed(fd, &t, options->baudRate, error, errorSize) != 0
        || checkFraming(fd, options, error, errorSize) != 0) {
        close(fd);
        return NULL;
    }
    /* What came before the page opened the port is not the page's. */
    tcflush(fd, TCIOFLUSH);

    p = calloc(1, sizeof *p);
    if (p == NULL) {
        setError(error, errorSize, "out of memory", NULL);
        close(fd);
        return NULL;
    }
    p->fd = fd;
    p->bufferSize = options->bufferSize;
    p->sink = sink;
    p->context = context;
    if (pipe(p->wake) != 0) {
        setError(error, errorSize, "no pipe", strerror(errno));
        close(fd);
        free(p);
        return NULL;
    }
    fcntl(p->wake[0], F_SETFL, O_NONBLOCK);
    fcntl(p->wake[1], F_SETFL, O_NONBLOCK);
    fcntl(p->wake[0], F_SETFD, FD_CLOEXEC);
    fcntl(p->wake[1], F_SETFD, FD_CLOEXEC);
    pthread_mutex_init(&p->lock, NULL);
    if (pthread_create(&p->thread, NULL, runPort, p) != 0) {
        setError(error, errorSize, "no thread for the port", NULL);
        close(p->wake[0]);
        close(p->wake[1]);
        close(fd);
        pthread_mutex_destroy(&p->lock);
        free(p);
        return NULL;
    }
    return p;
}

WSPort *WSPortOpen(const char *path, const WSOptions *options, WSPortSink sink, void *context,
                   int *errnum, char *error, size_t errorSize)
{
    char what[96];
    int fd;

    *errnum = 0;
    fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
        *errnum = errno;
        snprintf(what, sizeof what, "cannot open %s", path);
        setError(error, errorSize, what, strerror(errno));
        return NULL;
    }
    return WSPortOpenDescriptor(fd, options, sink, context, error, errorSize);
}

static void nudge(WSPort *p)
{
    char b = 0;

    /* A full pipe already wakes the thread. */
    (void)write(p->wake[1], &b, 1);
}

void WSPortTaken(WSPort *p, size_t length)
{
    pthread_mutex_lock(&p->lock);
    p->unread = length < p->unread ? p->unread - length : 0;
    pthread_mutex_unlock(&p->lock);
    nudge(p);
}

int WSPortWrite(WSPort *p, const uint8_t *bytes, size_t length, char *error, size_t errorSize)
{
    uint8_t *copy;

    if (length == 0) {
        p->sink(p->context, WSEventWritten, NULL, 0);
        return 0;
    }
    copy = malloc(length);
    if (copy == NULL) {
        setError(error, errorSize, "out of memory", NULL);
        return -1;
    }
    memcpy(copy, bytes, length);
    pthread_mutex_lock(&p->lock);
    if (p->failed || p->outDone < p->outLength) {
        int failed = p->failed;
        pthread_mutex_unlock(&p->lock);
        free(copy);
        setError(error, errorSize, failed ? "The device has been lost." : "a write is in progress",
                 NULL);
        return -1;
    }
    p->out = copy;
    p->outLength = length;
    p->outDone = 0;
    pthread_mutex_unlock(&p->lock);
    nudge(p);
    return 0;
}

int WSPortDrain(WSPort *p, char *error, size_t errorSize)
{
    pthread_mutex_lock(&p->lock);
    if (p->failed) {
        pthread_mutex_unlock(&p->lock);
        setError(error, errorSize, "The device has been lost.", NULL);
        return -1;
    }
    p->drainWanted = 1;
    pthread_mutex_unlock(&p->lock);
    nudge(p);
    return 0;
}

int WSPortSetSignals(WSPort *p, unsigned mask, unsigned values, char *error, size_t errorSize)
{
    int lines, on, off;

    if (mask & (WSSignalDTR | WSSignalRTS)) {
        lines = ((mask & WSSignalDTR) ? TIOCM_DTR : 0) | ((mask & WSSignalRTS) ? TIOCM_RTS : 0);
        on = lines & (((values & WSSignalDTR) ? TIOCM_DTR : 0)
                      | ((values & WSSignalRTS) ? TIOCM_RTS : 0));
        off = lines & ~on;
        if ((on && ioctl(p->fd, TIOCMBIS, &on) != 0) || (off && ioctl(p->fd, TIOCMBIC, &off) != 0)) {
            setError(error, errorSize, "cannot set the port's signals", strerror(errno));
            return -1;
        }
    }
    if (mask & WSSignalBreak) {
        if (ioctl(p->fd, (values & WSSignalBreak) ? TIOCSBRK : TIOCCBRK) != 0) {
            setError(error, errorSize, "cannot set the port's break", strerror(errno));
            return -1;
        }
    }
    return 0;
}

int WSPortGetSignals(WSPort *p, unsigned *signals, char *error, size_t errorSize)
{
    int lines;

    if (ioctl(p->fd, TIOCMGET, &lines) != 0) {
        setError(error, errorSize, "cannot read the port's signals", strerror(errno));
        return -1;
    }
    *signals = ((lines & TIOCM_CTS) ? WSSignalCTS : 0) | ((lines & TIOCM_DSR) ? WSSignalDSR : 0)
             | ((lines & TIOCM_CD) ? WSSignalDCD : 0) | ((lines & TIOCM_RI) ? WSSignalRI : 0);
    return 0;
}

int WSPortDescriptor(WSPort *p)
{
    return p->fd;
}

void WSPortClose(WSPort *p)
{
    pthread_mutex_lock(&p->lock);
    p->stopping = 1;
    pthread_mutex_unlock(&p->lock);
    nudge(p);
    pthread_join(p->thread, NULL);
    close(p->wake[0]);
    close(p->wake[1]);
    close(p->fd);
    pthread_mutex_destroy(&p->lock);
    free(p->out);
    free(p);
}
