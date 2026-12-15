#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Serves one file over HTTP on 127.0.0.1, to every request, until killed:
# permissions are only asked for pages from a host, never for files.
# The server is serve.c, built here on first use.
#
# usage: serve.sh <file> <port> [<basic credentials, base64 of user:password>]

here=$(cd "$(dirname "$0")" && pwd)
bin=$here/serve
if [ ! -x "$bin" ] || [ "$here/serve.c" -nt "$bin" ]; then
	# The compiler GNUstep was set up with: not every system has a cc.
	cc=$(gnustep-config --variable=CC) || exit 1
	$cc -O2 -Wall -o "$bin" "$here/serve.c" || exit 1
fi
exec "$bin" "$@"
