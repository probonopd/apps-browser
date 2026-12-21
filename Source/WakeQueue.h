/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* What device threads hand to the main thread: records of [token][kind]
 * [length][bytes] in one buffer, and a byte down a pipe that wakes the run
 * loop. The device threads run no Objective-C, so this is plain C. Used by
 * Web MIDI and Web Serial. */

#ifndef WAKEQUEUE_H
#define WAKEQUEUE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct WQQueue WQQueue;

/* NULL with a message in error. */
WQQueue *WQCreate(char *error, size_t errorSize);
/* Readable when records are waiting: for the run loop to watch. */
int WQDescriptor(const WQQueue *queue);
/* From any thread. Past 4 MiB waiting, records are dropped rather than
 * the queue growing without end: the main thread is not keeping up. */
void WQPush(WQQueue *queue, uint32_t token, uint32_t kind, const uint8_t *bytes, size_t length);
/* On the main thread: everything waiting, for the caller to free(), and
 * whether some was dropped since the last take. */
uint8_t *WQTake(WQQueue *queue, size_t *length, int *overflowed);
/* The record at *at in what WQTake gave, moving *at past it; 0 at the end. */
int WQNext(const uint8_t *records, size_t length, size_t *at, uint32_t *token, uint32_t *kind,
           const uint8_t **bytes, size_t *byteCount);

#ifdef __cplusplus
}
#endif

#endif
