#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Browser loads a page and saves it as a picture, with no window shown
# (--snapshot): the whole stack, from Browser through WebKit.framework and
# the engine to a rendered frame, on a display (a virtual one will do).
# Checks that the picture exists and is not a blank one: the page has a
# colored box and a heading, so it holds more than a few hundred bytes.
#
# usage: snapshot-check.sh <Browser executable>

browser=${1:?usage: snapshot-check.sh <Browser executable>}
here=$(cd "$(dirname "$0")" && pwd)
out=${TMPDIR:-/tmp}/browser-snapshot.$$.png

rm -f "$out"
# -BlockContent NO: no filter lists are downloaded and compiled for a check
# of the page's rendering (on a slow machine that would take most of it).
"$browser" -BlockContent NO --snapshot "$out" "file://$here/Fixtures/snapshot.html" || exit 1
[ -s "$out" ] || { echo "snapshot-check: no picture was written"; exit 1; }
size=$(wc -c < "$out" | tr -d ' ')
echo "snapshot-check: $size bytes"
rm -f "$out"
[ "$size" -gt 10000 ] || { echo "snapshot-check: the picture is blank"; exit 1; }
echo "snapshot-check: ok"
