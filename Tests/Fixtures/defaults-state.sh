#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Puts the user's Browser settings aside for a test that needs the defaults
# (save removes the given keys), and brings them back as they were
# (restore). The settings file is copied whole: read back with the defaults
# tool, values would come back as text. Browser must not be running.
#
# usage: defaults-state.sh save <key>...
#        defaults-state.sh restore

dir=$HOME/$(gnustep-config --variable=GNUSTEP_USER_DEFAULTS_DIR) || exit 1
file=$dir/Browser.plist
kept=$HOME/Library/Browser/DefaultsState.uitest

case "$1" in
save)
	shift
	# A run that failed before restoring left the user's settings here.
	[ -d "$kept" ] && { "$0" restore || exit 1; }
	mkdir -p "$kept" || exit 1
	if [ -f "$file" ]; then
		cp -p "$file" "$kept/Browser.plist" || exit 1
	fi
	for key in "$@"; do
		defaults delete Browser "$key" > /dev/null 2>&1
	done
	exit 0
	;;
restore)
	[ -d "$kept" ] || exit 1
	if [ -f "$kept/Browser.plist" ]; then
		cp -p "$kept/Browser.plist" "$file" || exit 1
	else
		rm -f "$file"
	fi
	rm -rf "$kept"
	exit 0
	;;
esac
echo "usage: $0 save <key>... | restore" >&2
exit 2
