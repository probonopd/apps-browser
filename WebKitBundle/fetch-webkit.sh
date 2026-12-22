#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Makes the WebKit that goes into Browser.app when none is installed: the
# engine SDK (a release of webkit-on-gnustep/webkit-engine, checked against
# its checksum) and WebKit.framework (built from its sources), both staged in
# a folder of their own. Nothing is installed into the system.
#
# usage: fetch-webkit.sh <stage folder>
# FRAMEWORK_REPO, FRAMEWORK_REF: the framework to build (owner/name, branch).

set -e
die() { echo "fetch-webkit.sh: $*" >&2; exit 1; }

stage=$1
[ -n "$stage" ] || die "usage: fetch-webkit.sh <stage folder>"
here=$(cd "$(dirname "$0")" && pwd)
FRAMEWORK_REPO=${FRAMEWORK_REPO:-probonopd/webkit-framework}
FRAMEWORK_REF=${FRAMEWORK_REF:-port-dev}

# The engine is built per operating system and architecture.
case "$(uname -m)" in
x86_64|amd64) arch=amd64 ;;
aarch64|arm64) arch=arm64 ;;
*) die "no WebKit engine for $(uname -m)" ;;
esac
case "$(uname -s)" in
Linux) platform=linux-$arch ;;
FreeBSD) platform=freebsd$(uname -r | cut -d. -f1)-$arch ;;
# NextBSD has its own release numbers (27.x) but is built from FreeBSD 15,
# which is what the engine is published for.
NextBSD) platform=freebsd15-$arch ;;
*) die "no WebKit engine for $(uname -s)" ;;
esac

work=$here/download
mkdir -p "$work"
base=https://github.com/webkit-on-gnustep/webkit-engine/releases/download/continuous
asset=webkit-engine-$platform.tar.zst
get() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL -o "$2" "$1"
	else
		fetch -q -o "$2" "$1"
	fi
}
get "$base/$asset" "$work/$asset"
get "$base/$asset.sha256" "$work/$asset.sha256"
want=$(cut -d' ' -f1 "$work/$asset.sha256")
if command -v sha256sum >/dev/null 2>&1; then
	have=$(sha256sum "$work/$asset" | cut -d' ' -f1)
else
	have=$(sha256 -q "$work/$asset")
fi
[ "$want" = "$have" ] || die "the checksum of $asset does not match"

# GNUstep's own make, as the build of Browser uses it.
[ -n "$GNUSTEP_MAKEFILES" ] || die "GNUSTEP_MAKEFILES is not set"
gmake=${MAKE:-make}
command -v gmake >/dev/null 2>&1 && gmake=gmake

rm -rf "$stage" "$work/webkit-engine" "$work/webkit-framework"
mkdir -p "$stage"
stage=$(cd "$stage" && pwd)
git clone -q --depth 1 https://github.com/webkit-on-gnustep/webkit-engine.git "$work/webkit-engine"
(cd "$work/webkit-engine" && SDK="$work/$asset" $gmake && $gmake install DESTDIR="$stage" GNUSTEP_INSTALLATION_DOMAIN=SYSTEM)
git clone -q --depth 1 -b "$FRAMEWORK_REF" "https://github.com/$FRAMEWORK_REPO.git" "$work/webkit-framework"
(cd "$work/webkit-framework" && $gmake DESTDIR="$stage" && $gmake install DESTDIR="$stage" GNUSTEP_INSTALLATION_DOMAIN=SYSTEM)
touch "$stage/.done"
