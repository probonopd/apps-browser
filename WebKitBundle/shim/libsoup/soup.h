/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* WPE's headers name these libsoup types only through pointers, and the
 * GNUstep API uses no more of libsoup than the cookie and header accessors below, which
 * it links from the libsoup the release bundles: so building it needs no
 * libsoup headers. The prototypes are libsoup 3's. */
#include <glib.h>

typedef struct _SoupCookie SoupCookie;
typedef struct _SoupMessageHeaders SoupMessageHeaders;

SoupCookie *soup_cookie_new(const char *name, const char *value, const char *domain,
                            const char *path, int max_age);
void soup_cookie_free(SoupCookie *cookie);
const char *soup_cookie_get_name(SoupCookie *cookie);
const char *soup_cookie_get_value(SoupCookie *cookie);
const char *soup_cookie_get_domain(SoupCookie *cookie);
const char *soup_cookie_get_path(SoupCookie *cookie);
GDateTime *soup_cookie_get_expires(SoupCookie *cookie);
gboolean soup_cookie_get_secure(SoupCookie *cookie);
gboolean soup_cookie_get_http_only(SoupCookie *cookie);
void soup_message_headers_replace(SoupMessageHeaders *hdrs, const char *name, const char *value);
