/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "WakeQueue.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define QUEUE_MAX (4 * 1024 * 1024)

struct WQQueue {
    pthread_mutex_t lock;
    uint8_t *bytes;
    size_t length, capacity;
    int overflowed;
    int wake[2];
};

WQQueue *WQCreate(char *error, size_t errorSize)
{
    WQQueue *q = calloc(1, sizeof *q);

    if (q == NULL) {
        snprintf(error, errorSize, "out of memory");
        return NULL;
    }
    if (pipe(q->wake) != 0) {
        snprintf(error, errorSize, "no pipe: %s", strerror(errno));
        free(q);
        return NULL;
    }
    fcntl(q->wake[0], F_SETFL, O_NONBLOCK);
    fcntl(q->wake[1], F_SETFL, O_NONBLOCK);
    fcntl(q->wake[0], F_SETFD, FD_CLOEXEC);
    fcntl(q->wake[1], F_SETFD, FD_CLOEXEC);
    pthread_mutex_init(&q->lock, NULL);
    return q;
}

int WQDescriptor(const WQQueue *q)
{
    return q->wake[0];
}

void WQPush(WQQueue *q, uint32_t token, uint32_t kind, const uint8_t *bytes, size_t length)
{
    uint32_t header[3] = {token, kind, (uint32_t)length};
    size_t need = sizeof header + length;
    int wasEmpty;

    pthread_mutex_lock(&q->lock);
    if (q->length + need > q->capacity) {
        size_t capacity = q->capacity ? q->capacity : 4096;
        uint8_t *bigger;
        while (capacity < q->length + need) {
            capacity *= 2;
        }
        bigger = capacity <= QUEUE_MAX ? realloc(q->bytes, capacity) : NULL;
        if (bigger == NULL) {
            q->overflowed = 1;
            pthread_mutex_unlock(&q->lock);
            return;
        }
        q->bytes = bigger;
        q->capacity = capacity;
    }
    wasEmpty = q->length == 0;
    memcpy(q->bytes + q->length, header, sizeof header);
    if (length > 0) {
        memcpy(q->bytes + q->length + sizeof header, bytes, length);
    }
    q->length += need;
    pthread_mutex_unlock(&q->lock);
    if (wasEmpty) {
        char b = 0;
        /* A full pipe already wakes the main thread. */
        (void)write(q->wake[1], &b, 1);
    }
}

uint8_t *WQTake(WQQueue *q, size_t *length, int *overflowed)
{
    char drain[64];
    uint8_t *bytes;

    while (read(q->wake[0], drain, sizeof drain) > 0) {
    }
    pthread_mutex_lock(&q->lock);
    bytes = q->bytes;
    *length = q->length;
    *overflowed = q->overflowed;
    q->bytes = NULL;
    q->length = q->capacity = 0;
    q->overflowed = 0;
    pthread_mutex_unlock(&q->lock);
    return bytes;
}

int WQNext(const uint8_t *records, size_t length, size_t *at, uint32_t *token, uint32_t *kind,
           const uint8_t **bytes, size_t *byteCount)
{
    uint32_t header[3];

    if (*at + sizeof header > length) {
        return 0;
    }
    memcpy(header, records + *at, sizeof header);
    *token = header[0];
    *kind = header[1];
    *byteCount = header[2];
    *bytes = records + *at + sizeof header;
    *at += sizeof header + header[2];
    return 1;
}
