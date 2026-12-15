/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Serves one file over HTTP on 127.0.0.1, to every request, until killed.
 * A browser opens several connections at once (one ahead of need, one for
 * the site icon); this keeps listening while it answers, so none of them
 * is refused, as with nc restarted after each connection.
 *
 * With a third argument, every request must carry HTTP Basic credentials
 * of that base64 value ("user:password" encoded); others are answered 401.
 *
 * usage: serve <file> <port> [<basic credentials>] */
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static const char *credentials;   /* base64, or NULL for none */

static void answer(int c, const char *path)
{
    char head[256];
    const char *type = "text/html";
    const char *dot = strrchr(path, '.');
    static const char refused[] =
        "HTTP/1.0 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"Fixture\"\r\n"
        "Content-Type: text/html\r\nConnection: close\r\n\r\n<title>Refused</title>";
    char buf[4096];
    size_t n, seen = 0;
    FILE *f;

    /* Read the request up to its blank line before answering. */
    while (seen < sizeof(buf) - 1) {
        ssize_t r = read(c, buf + seen, sizeof(buf) - 1 - seen);
        if (r <= 0) {
            return;
        }
        seen += (size_t)r;
        buf[seen] = 0;
        /* A TLS hello (record type 22): this server has no TLS, and closes
           the connection as such a server does, rather than wait for a
           request line that never comes. */
        if ((unsigned char)buf[0] == 0x16) {
            return;
        }
        if (strstr(buf, "\r\n\r\n") || strstr(buf, "\n\n")) {
            break;
        }
    }
    if (credentials) {
        char expected[512];

        snprintf(expected, sizeof(expected), "Authorization: Basic %s", credentials);
        if (!strstr(buf, expected)) {
            if (write(c, refused, sizeof(refused) - 1) < 0) {
                return;
            }
            return;
        }
    }
    if (dot && !strcmp(dot, ".txt")) {
        type = "text/plain";
    }
    /* A request with "download" in it gets the file as an attachment, as
       a site offers a file to save. */
    snprintf(head, sizeof(head), "HTTP/1.0 200 OK\r\nContent-Type: %s\r\n%sConnection: close\r\n\r\n",
             type, strstr(buf, "download") && strstr(buf, "download") < strstr(buf, "\r\n")
                 ? "Content-Disposition: attachment\r\n" : "");
    if (write(c, head, strlen(head)) < 0) {
        return;
    }
    f = fopen(path, "rb");
    if (!f) {
        return;
    }
    while ((n = fread(buf, 1, sizeof(buf), f)) > 0) {
        if (write(c, buf, n) < 0) {
            break;
        }
    }
    fclose(f);
}

int main(int argc, char **argv)
{
    struct sockaddr_in a;
    int s, one = 1;

    if (argc != 3 && argc != 4) {
        fprintf(stderr, "usage: %s <file> <port> [<basic credentials>]\n", argv[0]);
        return 2;
    }
    credentials = argc == 4 ? argv[3] : NULL;
    signal(SIGPIPE, SIG_IGN);
    s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        perror("socket");
        return 1;
    }
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_port = htons((unsigned short)atoi(argv[2]));
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(s, (struct sockaddr *)&a, sizeof(a)) < 0 || listen(s, 16) < 0) {
        perror("bind");
        return 1;
    }
    for (;;) {
        int c = accept(s, NULL, NULL);
        if (c < 0) {
            continue;
        }
        answer(c, argv[1]);
        close(c);
    }
}
