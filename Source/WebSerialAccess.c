/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "WebSerialAccess.h"

#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/utsname.h>
#include <unistd.h>

static void setError(char *error, size_t size, const char *format, const char *detail)
{
    if (error != NULL && size > 0) {
        snprintf(error, size, format, detail);
    }
}

const char *WSSystemName(void)
{
    static struct utsname name;
    static int known;

    if (!known) {
        if (uname(&name) != 0) {
            snprintf(name.sysname, sizeof name.sysname, "unknown");
        }
        known = 1;
    }
    return name.sysname;
}

/* ---- the one table of device names per system ----
 * Callout nodes on the BSDs (cua*, NetBSD's dty*): opening one does not
 * wait for a carrier. */

static const char *const bsdPrefixes[] = {"cuaU", "cuau", NULL};
static const char *const openbsdPrefixes[] = {"cuaU", NULL};
static const char *const netbsdPrefixes[] = {"dtyU", NULL};
static const char *const linuxPrefixes[] = {"ttyUSB", "ttyACM", "ttyS", NULL};

static const struct {
    const char *system;
    const char *const *prefixes;
} portNames[] = {
    {"NextBSD", bsdPrefixes},
    {"FreeBSD", bsdPrefixes},
    {"DragonFly", bsdPrefixes},
    {"OpenBSD", openbsdPrefixes},
    {"NetBSD", netbsdPrefixes},
    {"Linux", linuxPrefixes},
};

const char *const *WSPortPrefixes(const char *system)
{
    size_t i;

    for (i = 0; i < sizeof portNames / sizeof portNames[0]; i++) {
        if (strcmp(system, portNames[i].system) == 0) {
            return portNames[i].prefixes;
        }
    }
    return NULL;
}

/* "0", "12", "0.1" (one port of a FreeBSD multi-port adapter). */
static int isUnit(const char *s)
{
    int digits = 0, dots = 0;

    for (; *s; s++) {
        if (isdigit((unsigned char)*s)) {
            digits++;
        } else if (*s == '.' && digits > 0 && dots == 0) {
            dots++;
            digits = 0;
        } else {
            return 0;
        }
    }
    return digits > 0;
}

int WSIsPortPath(const char *system, const char *path)
{
    const char *const *prefixes = WSPortPrefixes(system);
    const char *name;

    if (prefixes == NULL || strncmp(path, "/dev/", 5) != 0) {
        return 0;
    }
    name = path + 5;
    for (; *prefixes; prefixes++) {
        size_t n = strlen(*prefixes);
        if (strncmp(name, *prefixes, n) == 0 && isUnit(name + n)) {
            return 1;
        }
    }
    return 0;
}

int WSCheckPortNode(const char *path, char *error, size_t errorSize)
{
    const char *system = WSSystemName();
    struct stat st;

    if (WSPortPrefixes(system) == NULL) {
        setError(error, errorSize, "Web Serial is not implemented on %s", system);
        return -1;
    }
    if (!WSIsPortPath(system, path)) {
        setError(error, errorSize, "%s is not a serial port", path);
        return -1;
    }
    if (lstat(path, &st) != 0) {
        setError(error, errorSize, "%s", strerror(errno));
        return -1;
    }
    if (!S_ISCHR(st.st_mode)) {
        setError(error, errorSize, "%s is not a character device", path);
        return -1;
    }
    /* Linux has a ttyS node for every possible 8250 port; those without
     * hardware have type 0 (PORT_UNKNOWN). */
    if (strcmp(system, "Linux") == 0 && strncmp(path, "/dev/ttyS", 9) == 0) {
        char typePath[96], type[16] = "";
        FILE *f;
        snprintf(typePath, sizeof typePath, "/sys/class/tty/%s/type", path + 5);
        f = fopen(typePath, "r");
        if (f == NULL || fgets(type, sizeof type, f) == NULL || atoi(type) == 0) {
            if (f != NULL) {
                fclose(f);
            }
            setError(error, errorSize, "%s has no UART", path);
            return -1;
        }
        fclose(f);
    }
    return 0;
}

/* ---- the commands ---- */

/* A user or group name that cannot be taken for an option or a path. */
static int isPlainName(const char *s)
{
    if (s == NULL || !(isalnum((unsigned char)*s) || *s == '_')) {
        return 0;
    }
    for (; *s; s++) {
        if (!(isalnum((unsigned char)*s) || *s == '_' || *s == '-' || *s == '.')) {
            return 0;
        }
    }
    return 1;
}

static const char *firstExecutable(const char *const *candidates, WSExecutableTest executable)
{
    for (; *candidates; candidates++) {
        if (executable(*candidates)) {
            return *candidates;
        }
    }
    return NULL;
}

/* Fills argv from the group tool onwards; 0, or -1 with a message. The
 * per-system table of how a user is added to a group. */
static int groupCommand(const char *system, const char *user, const char *group,
                        WSExecutableTest executable, const char **argv,
                        char *error, size_t errorSize)
{
    if (strcmp(system, "FreeBSD") == 0 || strcmp(system, "DragonFly") == 0
        || strcmp(system, "NextBSD") == 0) {
        /* NextBSD may come to keep its users in DirectoryServices, where
         * pw would change files nothing reads. */
        if (strcmp(system, "NextBSD") == 0 && executable("/usr/bin/dscl")) {
            setError(error, errorSize, "%s",
                     "adding a user to a group through DirectoryServices (dscl) "
                     "is not implemented on NextBSD");
            return -1;
        }
        if (!executable("/usr/sbin/pw")) {
            setError(error, errorSize, "%s", "/usr/sbin/pw is missing");
            return -1;
        }
        argv[0] = "/usr/sbin/pw";
        argv[1] = "groupmod";
        argv[2] = group;
        argv[3] = "-m";
        argv[4] = user;
        argv[5] = NULL;
        return 0;
    }
    if (strcmp(system, "Linux") == 0) {
        if (executable("/usr/sbin/usermod")) {
            argv[0] = "/usr/sbin/usermod";
            argv[1] = "-a";
            argv[2] = "-G";
            argv[3] = group;
            argv[4] = user;
            argv[5] = NULL;
            return 0;
        }
        if (executable("/usr/sbin/gpasswd")) {
            argv[0] = "/usr/sbin/gpasswd";
            argv[1] = "-a";
            argv[2] = user;
            argv[3] = group;
            argv[4] = NULL;
            return 0;
        }
        setError(error, errorSize, "%s", "neither /usr/sbin/usermod nor /usr/sbin/gpasswd is there");
        return -1;
    }
    if (strcmp(system, "OpenBSD") == 0) {
        /* OpenBSD's usermod -G adds to the groups the user has. */
        if (!executable("/usr/sbin/usermod")) {
            setError(error, errorSize, "%s", "/usr/sbin/usermod is missing");
            return -1;
        }
        argv[0] = "/usr/sbin/usermod";
        argv[1] = "-G";
        argv[2] = group;
        argv[3] = user;
        argv[4] = NULL;
        return 0;
    }
    setError(error, errorSize, "adding a user to a group is not implemented on %s", system);
    return -1;
}

int WSAccessCommands(const char *system, const char *helper, const char *path,
                     const char *user, const char *group, int alsoAddToGroup,
                     WSExecutableTest executable, WSCommand *commands,
                     char *error, size_t errorSize)
{
    static const char *const sudos[] = {"/usr/bin/sudo", "/usr/local/bin/sudo",
                                        "/usr/pkg/bin/sudo", NULL};
    const char *sudo;

    memset(commands, 0, WS_MAX_COMMANDS * sizeof *commands);
    if (WSPortPrefixes(system) == NULL) {
        setError(error, errorSize, "Web Serial is not implemented on %s", system);
        return -1;
    }
    if (!WSIsPortPath(system, path)) {
        setError(error, errorSize, "%s is not a serial port", path);
        return -1;
    }
    sudo = firstExecutable(sudos, executable);
    if (sudo == NULL) {
        setError(error, errorSize, "%s", "sudo is not installed");
        return -1;
    }
    if (!executable(helper)) {
        setError(error, errorSize, "%s is missing", helper);
        return -1;
    }
    commands[0].argv[0] = sudo;
    commands[0].argv[1] = "-A";
    commands[0].argv[2] = helper;
    commands[0].argv[3] = path;
    commands[0].argv[4] = NULL;
    if (!alsoAddToGroup) {
        return 1;
    }
    if (!isPlainName(user) || !isPlainName(group)) {
        setError(error, errorSize, "%s", "the user or group name is not a plain name");
        return -1;
    }
    commands[1].argv[0] = sudo;
    commands[1].argv[1] = "-A";
    if (groupCommand(system, user, group, executable, commands[1].argv + 2, error, errorSize) != 0) {
        return -1;
    }
    return 2;
}

/* ---- passing the descriptor ---- */

int WSSendDescriptor(int sock, int fd, char *error, size_t errorSize)
{
    char byte = 0;
    struct iovec iov = {&byte, 1};
    union {
        struct cmsghdr header;
        char space[CMSG_SPACE(sizeof(int))];
    } control;
    struct msghdr msg;
    struct cmsghdr *c;

    memset(&msg, 0, sizeof msg);
    memset(&control, 0, sizeof control);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = control.space;
    msg.msg_controllen = sizeof control.space;
    c = CMSG_FIRSTHDR(&msg);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(c), &fd, sizeof fd);
    while (sendmsg(sock, &msg, 0) < 0) {
        if (errno != EINTR) {
            setError(error, errorSize, "cannot pass the port on: %s", strerror(errno));
            return -1;
        }
    }
    return 0;
}

int WSReceiveDescriptor(int sock, char *error, size_t errorSize)
{
    char byte;
    struct iovec iov = {&byte, 1};
    union {
        struct cmsghdr header;
        char space[CMSG_SPACE(sizeof(int))];
    } control;
    struct msghdr msg;
    struct cmsghdr *c;
    ssize_t n;
    int fd;

    memset(&msg, 0, sizeof msg);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = control.space;
    msg.msg_controllen = sizeof control.space;
    while ((n = recvmsg(sock, &msg, 0)) < 0 && errno == EINTR) {
    }
    if (n < 0) {
        setError(error, errorSize, "no port came back: %s", strerror(errno));
        return -1;
    }
    c = CMSG_FIRSTHDR(&msg);
    if (n == 0 || c == NULL || c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS
        || c->cmsg_len != CMSG_LEN(sizeof(int)) || (msg.msg_flags & MSG_CTRUNC)) {
        setError(error, errorSize, "%s", "no port came back");
        return -1;
    }
    memcpy(&fd, CMSG_DATA(c), sizeof fd);
    return fd;
}
