#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# The position and size of the window titled exactly <title>, as "x,y wxh",
# or, with a second argument, waits up to ten seconds for it to be that.
# "screen" stands for the whole display at 0,0, and @<file> for what an
# earlier call wrote to that file.
#
# usage: window-geometry.sh <title> [<expected> | screen | @<file>]

geometry() {
	w=$(xdotool search --onlyvisible --name "^$1\$" | tail -1)
	[ -n "$w" ] || return 1
	xdotool getwindowgeometry "$w" | awk '/Position/ {split($2, p, ","); x = p[1]; y = p[2]}
		/Geometry/ {print x "," y " " $2}'
}

if [ $# -eq 1 ]; then
	geometry "$1"
	exit
fi
want=$2
case "$want" in
screen) want="0,0 $(xdotool getdisplaygeometry | tr ' ' x)" ;;
@*) want=$(cat "${want#@}") || exit 1 ;;
esac
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
	[ "$(geometry "$1")" = "$want" ] && exit 0
	sleep 0.5
done
echo "window \"$1\" is $(geometry "$1"), not $want" >&2
exit 1
