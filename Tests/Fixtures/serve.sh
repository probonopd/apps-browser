#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Serves one file over HTTP on 127.0.0.1, to every request, until killed:
# permissions are only asked for pages from a host, never for files.
#
# Needs an nc that has -N (OpenBSD's, as in the BSDs and netcat-openbsd):
# without it the connection stays open and the page never finishes loading.
#
# usage: serve.sh <file> <port>

while :; do
	{
		printf 'HTTP/1.0 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n'
		cat "$1"
	} | nc -N -l 127.0.0.1 "$2" >/dev/null
done
