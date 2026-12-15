#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Puts the user's downloaded filter lists and compiled rules aside for a
# test, and brings them back afterwards, so a test run costs the user no
# download and no rebuild of the rules.
#
# usage: filter-state.sh save|restore

lists=$HOME/Library/Browser/FilterLists
rules=$HOME/Library/Caches/Browser/ContentRules
kept=$HOME/Library/Browser/FilterState.uitest

case "$1" in
save)
	rm -rf "$kept"
	mkdir -p "$kept" || exit 1
	[ -d "$lists" ] && mv "$lists" "$kept/lists"
	[ -d "$rules" ] && mv "$rules" "$kept/rules"
	defaults read Browser CompiledFilterLists > "$kept/compiled" 2>/dev/null \
	    || rm -f "$kept/compiled"
	defaults delete Browser CompiledFilterLists > /dev/null 2>&1
	exit 0
	;;
restore)
	[ -d "$kept" ] || exit 1
	rm -rf "$lists" "$rules"
	[ -d "$kept/lists" ] && mv "$kept/lists" "$lists"
	[ -d "$kept/rules" ] && mv "$kept/rules" "$rules"
	defaults delete Browser CompiledFilterLists > /dev/null 2>&1
	[ -s "$kept/compiled" ] && defaults write Browser CompiledFilterLists "$(cat "$kept/compiled")"
	rm -rf "$kept"
	exit 0
	;;
esac
echo "usage: $0 save|restore" >&2
exit 2
