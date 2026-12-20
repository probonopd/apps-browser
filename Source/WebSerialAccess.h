/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which device nodes are serial ports, and how Browser gets at one the user
 * may not open: SerialPortOpener (Source/SerialPortOpener.c), started
 * through "sudo -A", opens it as root and hands the open descriptor back
 * over a socket; optionally the user is also added to the node's group, so
 * that later logins need no password.
 *
 * Plain C, shared by Browser and SerialPortOpener. */

#ifndef WEBSERIALACCESS_H
#define WEBSERIALACCESS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* What uname(3) calls this system: "NextBSD", "FreeBSD", "Linux", ...
 * Decided at run time: NextBSD and FreeBSD share a compiler and headers. */
const char *WSSystemName(void);

/* The device names under /dev that are serial ports on system (a
 * WSSystemName), as prefixes followed by a unit, NULL-terminated; NULL for
 * a system Web Serial does not know. One table for the listing, the
 * helper's check and the tests. */
const char *const *WSPortPrefixes(const char *system);

/* 1 when path names a node the port listing (WebSerialPorts.h) lists on
 * system: /dev/<prefix><unit> (WSPortPrefixes), the unit digits and dots;
 * no callout .init or .lock nodes, nothing else. The name only:
 * WSCheckPortNode looks at the node too. */
int WSIsPortPath(const char *system, const char *path);

/* 0 when path is a port path of this system (WSIsPortPath) whose node is
 * a character device itself, not a link to one, and on Linux a ttyS* that
 * the kernel has a UART for; -1 with a message in error. SerialPortOpener runs this
 * as root before it opens anything. */
int WSCheckPortNode(const char *path, char *error, size_t errorSize);

/* Whether a program exists and may be run: access(2) X_OK, or a test's own. */
typedef int (*WSExecutableTest)(const char *path);

#define WS_MAX_ARGS 10
#define WS_MAX_COMMANDS 2

typedef struct {
    const char *argv[WS_MAX_ARGS];   /* NULL-terminated; points into the inputs */
} WSCommand;

/* The commands Browser runs on system, in order, to open path for user:
 * the helper under sudo -A, then, with alsoAddToGroup, the system's own
 * tool adding user to group under sudo -A. The helper goes first: the user
 * wants the port now, and sudo then remembers the password for the second
 * command, so askpass asks once. Returns how many commands (1 or 2), or -1
 * with a message in error when a program is missing (sudo, the group tool)
 * or the system is one this is not done for. */
int WSAccessCommands(const char *system, const char *helper, const char *path,
                     const char *user, const char *group, int alsoAddToGroup,
                     WSExecutableTest executable, WSCommand *commands,
                     char *error, size_t errorSize);

/* Hands fd to the other end of the socket sock (SCM_RIGHTS). 0, or -1 with
 * a message in error. */
int WSSendDescriptor(int sock, int fd, char *error, size_t errorSize);
/* The descriptor sent over sock, or -1 with a message in error. */
int WSReceiveDescriptor(int sock, char *error, size_t errorSize);

#ifdef __cplusplus
}
#endif

#endif
