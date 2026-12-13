/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* WPE's headers name these libsoup types, only ever through pointers, and
 * the GNUstep API does not use them: so building it needs no libsoup. */
typedef struct _SoupCookie SoupCookie;
typedef struct _SoupMessageHeaders SoupMessageHeaders;
