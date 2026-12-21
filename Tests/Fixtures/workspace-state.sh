#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Puts aside the user's choices of the applications NSWorkspace opens web
# links and files with, and brings them back as they were (restore). save
# leaves choices naming the given application for http, https and .html,
# so a test starts from Browser not being the default.
#
# usage: workspace-state.sh save <application>
#        workspace-state.sh restore

dir=$(gnustep-config --variable=GNUSTEP_USER_LIBRARY)/Services || exit 1
kept=$HOME/Library/Browser/WorkspaceState.uitest

case "$1" in
save)
	[ -n "$2" ] || exit 2
	# A run that failed before restoring left the user's choices here.
	[ -d "$kept" ] && { "$0" restore || exit 1; }
	mkdir -p "$kept" "$dir" || exit 1
	for f in .GNUstepURLPrefs .GNUstepExtPrefs; do
		if [ -f "$dir/$f" ]; then
			cp -p "$dir/$f" "$kept/$f" || exit 1
		fi
	done
	printf '{ http = { Editor = "%s"; }; https = { Editor = "%s"; }; }\n' "$2" "$2" \
		> "$dir/.GNUstepURLPrefs" || exit 1
	printf '{ html = { Editor = "%s"; }; }\n' "$2" > "$dir/.GNUstepExtPrefs" || exit 1
	exit 0
	;;
restore)
	[ -d "$kept" ] || exit 1
	for f in .GNUstepURLPrefs .GNUstepExtPrefs; do
		if [ -f "$kept/$f" ]; then
			cp -p "$kept/$f" "$dir/$f" || exit 1
		else
			rm -f "$dir/$f"
		fi
	done
	rm -rf "$kept"
	exit 0
	;;
esac
echo "usage: $0 save <application> | restore" >&2
exit 2
