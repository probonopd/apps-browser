/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/WebSerialAccess.c"
/* The helper's main, to run unprivileged in a child here; GNUstep may
 * have a main macro of its own for the test's. */
#pragma push_macro("main")
#undef main
#define main serialPortOpenerMain
#include "../../Source/SerialPortOpener.c"
#undef main
#pragma pop_macro("main")

#include <signal.h>
#include <sys/wait.h>
#if defined(__linux__)
#include <pty.h>
#elif defined(__FreeBSD__) || defined(__DragonFly__)
#include <libutil.h>
#else
#include <util.h>
#endif

static NSString *const kHelper = @"/System/Applications/Browser.app/Resources/SerialPortOpener";

/* The programs a pretend system has. */
static const char *present[8];

static int pretendExecutable(const char *path)
{
    int i;

    for (i = 0; present[i] != NULL; i++) {
        if (strcmp(present[i], path) == 0) {
            return 1;
        }
    }
    return 0;
}

static void pretend(const char *a, const char *b, const char *c, const char *d)
{
    memset(present, 0, sizeof present);
    present[0] = [kHelper UTF8String];
    present[1] = a;
    present[2] = b;
    present[3] = c;
    present[4] = d;
}

static NSString *line(const WSCommand *c)
{
    NSMutableArray *words = [NSMutableArray array];
    int i;

    for (i = 0; c->argv[i] != NULL; i++) {
        [words addObject:[NSString stringWithUTF8String:c->argv[i]]];
    }
    return [words componentsJoinedByString:@" "];
}

/* Runs the helper on path in a child whose standard input is one end of a
 * socket pair (or /dev/null), as sudo would. Its exit status; *fd gets
 * the descriptor it sent, or -1; its stderr goes to message. */
static int runHelper(const char *path, BOOL socketIn, int *fd, char *message, size_t size)
{
    int sv[2], err[2], status;
    pid_t pid;
    ssize_t n;

    *fd = -1;
    socketpair(AF_UNIX, SOCK_STREAM, 0, sv);
    pipe(err);
    pid = fork();
    if (pid == 0) {
        char *argv[] = {"SerialPortOpener", (char *)path, NULL};
        int in = socketIn ? sv[1] : open("/dev/null", O_RDONLY);
        dup2(in, 0);
        dup2(err[1], 2);
        close(sv[0]);
        _exit(serialPortOpenerMain(2, argv));
    }
    close(sv[1]);
    close(err[1]);
    waitpid(pid, &status, 0);
    n = read(err[0], message, size - 1);
    message[n > 0 ? n : 0] = '\0';
    close(err[0]);
    if (WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        *fd = WSReceiveDescriptor(sv[0], NULL, 0);
    }
    close(sv[0]);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    const char *helper = [kHelper UTF8String];
    WSCommand commands[WS_MAX_COMMANDS];
    char error[256];
    int n;

    START_SET("serial port paths")
    PASS(WSIsPortPath("NextBSD", "/dev/cuaU0"), "a USB port on NextBSD");
    PASS(WSIsPortPath("NextBSD", "/dev/cuaU1.2"), "a port of a multi-port adapter");
    PASS(WSIsPortPath("FreeBSD", "/dev/cuau0"), "a UART on FreeBSD");
    PASS(!WSIsPortPath("NextBSD", "/dev/cuaU0.init"), "not the initial-state node");
    PASS(!WSIsPortPath("NextBSD", "/dev/cuaU0.lock"), "not the lock-state node");
    PASS(!WSIsPortPath("NextBSD", "/dev/ttyU0"), "not the dial-in node");
    PASS(!WSIsPortPath("NextBSD", "/dev/cuaU"), "a unit is needed");
    PASS(!WSIsPortPath("NextBSD", "/dev/../dev/cuaU0"), "no way around /dev");
    PASS(!WSIsPortPath("NextBSD", "/dev/cuaU0/x"), "nothing below a node");
    PASS(!WSIsPortPath("NextBSD", "/tmp/cuaU0"), "nothing outside /dev");
    PASS(!WSIsPortPath("NextBSD", "/dev/ttyUSB0"), "Linux's names are not NextBSD's");
    PASS(WSIsPortPath("Linux", "/dev/ttyUSB0") && WSIsPortPath("Linux", "/dev/ttyACM3")
         && WSIsPortPath("Linux", "/dev/ttyS1"), "Linux: ttyUSB, ttyACM, ttyS");
    PASS(!WSIsPortPath("Linux", "/dev/tty1"), "not a Linux console");
    PASS(WSIsPortPath("OpenBSD", "/dev/cuaU0") && !WSIsPortPath("OpenBSD", "/dev/cuau0"),
         "OpenBSD: cuaU only");
    PASS(WSIsPortPath("NetBSD", "/dev/dtyU0"), "NetBSD: dtyU");
    PASS(WSPortPrefixes("Haiku") == NULL && !WSIsPortPath("Haiku", "/dev/cuaU0"),
         "a system without a table has no ports");
    PASS(WSCheckPortNode("/dev/null", error, sizeof error) != 0
         && strstr(error, "not a serial port") != NULL, "the helper's check refuses /dev/null");
    END_SET("serial port paths")

    START_SET("commands, the group box off")
    pretend("/usr/bin/sudo", "/usr/sbin/pw", NULL, NULL);
    n = WSAccessCommands("NextBSD", helper, "/dev/cuaU0", "admin", "dialer", 0,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == 1, "one command");
    PASS_EQUAL(line(&commands[0]),
               @"/usr/bin/sudo -A /System/Applications/Browser.app/Resources/SerialPortOpener "
               @"/dev/cuaU0", "the helper under sudo -A");
    pretend("/usr/pkg/bin/sudo", NULL, NULL, NULL);
    n = WSAccessCommands("NetBSD", helper, "/dev/dtyU0", "admin", "dialer", 0,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == 1 && strcmp(commands[0].argv[0], "/usr/pkg/bin/sudo") == 0,
         "sudo where the system has it");
    pretend(NULL, NULL, NULL, NULL);
    n = WSAccessCommands("NextBSD", helper, "/dev/cuaU0", "admin", "dialer", 0,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strcmp(error, "sudo is not installed") == 0, "no sudo: said so");
    pretend("/usr/bin/sudo", NULL, NULL, NULL);
    n = WSAccessCommands("NextBSD", helper, "/etc/master.passwd", "admin", "dialer", 0,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strstr(error, "is not a serial port") != NULL, "only serial ports");
    n = WSAccessCommands("Haiku", helper, "/dev/cuaU0", "admin", "dialer", 0,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strcmp(error, "Web Serial is not implemented on Haiku") == 0,
         "an unknown system is named");
    END_SET("commands, the group box off")

    START_SET("commands, the group box on")
    pretend("/usr/bin/sudo", "/usr/sbin/pw", NULL, NULL);
    n = WSAccessCommands("NextBSD", helper, "/dev/cuaU0", "admin", "dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == 2, "two commands");
    PASS_EQUAL(line(&commands[0]),
               @"/usr/bin/sudo -A /System/Applications/Browser.app/Resources/SerialPortOpener "
               @"/dev/cuaU0", "the helper first, so the port opens and askpass asks once");
    PASS_EQUAL(line(&commands[1]), @"/usr/bin/sudo -A /usr/sbin/pw groupmod dialer -m admin",
               "NextBSD adds with pw");
    n = WSAccessCommands("FreeBSD", helper, "/dev/cuau0", "admin", "dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == 2 && [line(&commands[1]) isEqual:@"/usr/bin/sudo -A /usr/sbin/pw groupmod dialer -m admin"],
         "FreeBSD adds with pw");
    pretend("/usr/bin/sudo", "/usr/sbin/pw", "/usr/bin/dscl", NULL);
    n = WSAccessCommands("NextBSD", helper, "/dev/cuaU0", "admin", "dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strstr(error, "DirectoryServices") != NULL,
         "NextBSD with DirectoryServices: not done, and said so");
    pretend("/usr/bin/sudo", "/usr/sbin/usermod", "/usr/sbin/gpasswd", NULL);
    n = WSAccessCommands("Linux", helper, "/dev/ttyUSB0", "admin", "dialout", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS_EQUAL(line(&commands[1]), @"/usr/bin/sudo -A /usr/sbin/usermod -a -G dialout admin",
               "Linux adds with usermod");
    pretend("/usr/bin/sudo", "/usr/sbin/gpasswd", NULL, NULL);
    n = WSAccessCommands("Linux", helper, "/dev/ttyUSB0", "admin", "dialout", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS_EQUAL(line(&commands[1]), @"/usr/bin/sudo -A /usr/sbin/gpasswd -a admin dialout",
               "or with gpasswd");
    pretend("/usr/bin/sudo", NULL, NULL, NULL);
    n = WSAccessCommands("Linux", helper, "/dev/ttyUSB0", "admin", "dialout", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strstr(error, "usermod") != NULL, "Linux without either: said so");
    pretend("/usr/bin/sudo", "/usr/sbin/usermod", NULL, NULL);
    n = WSAccessCommands("OpenBSD", helper, "/dev/cuaU0", "admin", "dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS_EQUAL(line(&commands[1]), @"/usr/bin/sudo -A /usr/sbin/usermod -G dialer admin",
               "OpenBSD adds with usermod -G");
    n = WSAccessCommands("NetBSD", helper, "/dev/dtyU0", "admin", "dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1 && strcmp(error, "adding a user to a group is not implemented on NetBSD") == 0,
         "NetBSD's group tool is not done, and said so");
    pretend("/usr/bin/sudo", "/usr/sbin/pw", NULL, NULL);
    n = WSAccessCommands("NextBSD", helper, "/dev/cuaU0", "admin", "-dialer", 1,
                         pretendExecutable, commands, error, sizeof error);
    PASS(n == -1, "a group name that would be an option is refused");
    END_SET("commands, the group box on")

    START_SET("passing the descriptor")
    {
        int sv[2], master = -1, slave = -1, got;
        char buffer[16] = "";

        NEED(PASS(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0
                  && openpty(&master, &slave, NULL, NULL, NULL) == 0, "a socket pair and a pty"));
        PASS(WSSendDescriptor(sv[1], slave, error, sizeof error) == 0, "sent");
        got = WSReceiveDescriptor(sv[0], error, sizeof error);
        PASS(got >= 0 && got != slave, "a new descriptor came back");
        close(slave);
        PASS(write(got, "ping", 4) == 4 && read(master, buffer, sizeof buffer) == 4
             && memcmp(buffer, "ping", 4) == 0, "it is the pty: what goes in comes out");
        close(sv[1]);
        PASS(WSReceiveDescriptor(sv[0], error, sizeof error) == -1
             && strcmp(error, "no port came back") == 0, "nothing sent: said so");
        close(got);
        close(master);
        close(sv[0]);
    }
    END_SET("passing the descriptor")

    START_SET("the helper, unprivileged")
    {
        int master, slave, fd, status;
        char message[512];

        openpty(&master, &slave, NULL, NULL, NULL);
        status = runHelper(ttyname(slave), YES, &fd, message, sizeof message);
        PASS(status == 1 && fd == -1 && strstr(message, "is not a serial port") != NULL,
             "a pty is not a serial port to it");
        close(slave);
        close(master);
        status = runHelper("/dev/cuaU0", NO, &fd, message, sizeof message);
        PASS(status == 1 && strstr(message, "standard input is not a socket") != NULL,
             "only a socket takes the port");
        status = runHelper("/etc/master.passwd", YES, &fd, message, sizeof message);
        PASS(status == 1 && fd == -1, "nothing but a port");
        /* A port of this machine the test user may not open, as on the Pi
         * (cuaU0, group dialer): the helper fails the way Browser does. */
        {
            const char *candidates[] = {"/dev/cuaU0", "/dev/cuau0", "/dev/ttyUSB0", "/dev/ttyS0", NULL};
            const char *denied = NULL;
            int i;
            for (i = 0; candidates[i] && !denied; i++) {
                int probe;
                if (WSCheckPortNode(candidates[i], NULL, 0) != 0) {
                    continue;
                }
                probe = open(candidates[i], O_RDWR | O_NOCTTY | O_NONBLOCK);
                if (probe < 0 && errno == EACCES) {
                    denied = candidates[i];
                } else if (probe >= 0) {
                    close(probe);
                }
            }
            if (denied) {
                status = runHelper(denied, YES, &fd, message, sizeof message);
                PASS(status == 1 && fd == -1 && strstr(message, strerror(EACCES)) != NULL,
                     "%s, not ours to open, is refused by the system", denied);
            } else {
                printf("No port here that the user may not open: unprivileged open not run\n");
            }
        }
    }
    END_SET("the helper, unprivileged")

    [arp release];
    return 0;
}
