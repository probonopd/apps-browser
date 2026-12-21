/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* SerialPortOpener <path>: opens the serial port path and hands the open
 * descriptor back over its standard input, which must be a socket
 * (WebSerialAccess.h). Browser runs it through "sudo -A" for a port the
 * user may not open, so it runs as root: it opens nothing but a node that
 * Browser's own port listing would list, checked here and not taken from
 * Browser on trust. Standard input carries the descriptor because sudo
 * closes every other one it was given. */

#include "WebSerialAccess.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef O_NOFOLLOW
#error "SerialPortOpener needs O_NOFOLLOW"
#endif

int main(int argc, char **argv)
{
    char error[256] = "";
    struct stat named, opened, in;
    int fd;

    if (argc != 2) {
        fprintf(stderr, "usage: SerialPortOpener <serial port>\n");
        return 2;
    }
    if (fstat(0, &in) != 0 || !S_ISSOCK(in.st_mode)) {
        fprintf(stderr, "SerialPortOpener: standard input is not a socket\n");
        return 1;
    }
    if (WSCheckPortNode(argv[1], error, sizeof error) != 0
        || lstat(argv[1], &named) != 0) {
        fprintf(stderr, "SerialPortOpener: %s\n", error[0] ? error : strerror(errno));
        return 1;
    }
    fd = open(argv[1], O_RDWR | O_NOCTTY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) {
        fprintf(stderr, "SerialPortOpener: cannot open %s: %s\n", argv[1], strerror(errno));
        return 1;
    }
    /* The node could have been replaced between the check and the open. */
    if (fstat(fd, &opened) != 0 || !S_ISCHR(opened.st_mode) || opened.st_ino != named.st_ino
        || opened.st_dev != named.st_dev || opened.st_rdev != named.st_rdev) {
        fprintf(stderr, "SerialPortOpener: %s changed while it was opened\n", argv[1]);
        return 1;
    }
    if (WSSendDescriptor(0, fd, error, sizeof error) != 0) {
        fprintf(stderr, "SerialPortOpener: %s\n", error);
        return 1;
    }
    return 0;
}
