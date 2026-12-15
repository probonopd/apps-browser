#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Puts the user's downloaded filter lists, compiled rules and settings aside
# for a test, and brings them back afterwards, so a test run costs the user
# no download and no rebuild of the rules.
#
# usage: filter-state.sh save|restore

here=$(cd "$(dirname "$0")" && pwd)
lists=$HOME/Library/Browser/FilterLists
rules=$HOME/Library/Caches/Browser/ContentRules
kept=$HOME/Library/Browser/FilterState.uitest

case "$1" in
save)
	# A run that failed before restoring left the user's lists here.
	[ -d "$kept" ] && { "$0" restore || exit 1; }
	mkdir -p "$kept" || exit 1
	[ -d "$lists" ] && mv "$lists" "$kept/lists"
	[ -d "$rules" ] && mv "$rules" "$kept/rules"
	"$here/defaults-state.sh" save CompiledFilterLists
	;;
restore)
	[ -d "$kept" ] || exit 1
	rm -rf "$lists" "$rules"
	[ -d "$kept/lists" ] && mv "$kept/lists" "$lists"
	[ -d "$kept/rules" ] && mv "$kept/rules" "$rules"
	rm -rf "$kept"
	"$here/defaults-state.sh" restore
	;;
*)
	echo "usage: $0 save|restore" >&2
	exit 2
	;;
esac
