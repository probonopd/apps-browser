#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# CI on FreeBSD: the engine SDK and WebKit.framework installed as a user
# would, Browser built against them, its unit tests, and Browser loading a
# page and saving it as a picture on a virtual display. Run as root, in the
# FreeBSD system or, for arm64, in its root file system (the framework's
# ci/freebsd-arm64-xtools.sh).
#
# SDK_PLATFORM: the engine SDK, for example freebsd15-amd64.
# NO_RENDER: set to skip the page that is rendered (see the end of this file).
# FRAMEWORK_REPO, FRAMEWORK_REF: the framework to build against.

# GNUstep.sh reads unset variables.
set -e +u
freebsd-version -u
here=$(cd "$(dirname "$0")/.." && pwd)
. /usr/local/GNUstep/System/Library/Makefiles/GNUstep.sh
# The engine SDK, checked, and installed as webkit-engine does.
mkdir -p /tmp/sdk && cd /tmp/sdk
base=https://github.com/webkit-on-gnustep/webkit-engine/releases/download/continuous
fetch -q "$base/webkit-engine-$SDK_PLATFORM.tar.zst" "$base/webkit-engine-$SDK_PLATFORM.tar.zst.sha256"
sha256 -c "$(cut -d' ' -f1 webkit-engine-$SDK_PLATFORM.tar.zst.sha256)" webkit-engine-$SDK_PLATFORM.tar.zst
git clone -q --depth 1 https://github.com/webkit-on-gnustep/webkit-engine.git /tmp/webkit-engine
cd /tmp/webkit-engine
SDK=/tmp/sdk/webkit-engine-$SDK_PLATFORM.tar.zst gmake
gmake install GNUSTEP_INSTALLATION_DOMAIN=LOCAL
# The framework.
git clone -q --depth 1 -b "$FRAMEWORK_REF" "https://github.com/$FRAMEWORK_REPO.git" /tmp/webkit-framework
cd /tmp/webkit-framework
gmake
gmake install GNUSTEP_INSTALLATION_DOMAIN=LOCAL
# Browser.
cd "$here"
gmake
# Unit tests, the ones that need no display.
(cd Tests && gnustep-tests FilterRules SponsorSegments TrackingCodes WebMIDI WebSerial)
# Not under qemu-user (the arm64 chroot of freebsd-arm64-xtools.sh): WebKit's web
# process does not get as far as loading a page there, though the same build
# renders on real arm64 (Debian, the Raspberry Pi) and on amd64 FreeBSD.
if [ -z "${NO_RENDER:-}" ]; then
  # A page, rendered.
  # The display is stopped when the script ends: a background
  # process holds the VM's session open, and the job never finishes.
  Xvfb :99 -screen 0 1280x1024x24 -nolisten tcp > /tmp/xvfb.log 2>&1 &
  xvfb=$!
  trap 'kill $xvfb' EXIT
  sleep 3
  DISPLAY=:99 sh Tests/snapshot-check.sh ./Browser.app/Browser > /tmp/snapshot.log 2>&1 &
  pid=$!
  n=0
  while kill -0 $pid 2>/dev/null && [ $n -lt 300 ]; do sleep 2; n=$((n+1)); done
  grep -E 'snapshot-check|wrote' /tmp/snapshot.log || true
  if kill -0 $pid 2>/dev/null; then
    echo "the snapshot check did not finish; where Browser's threads are:"
    ps -axww -o pid,ppid,state,wchan,command | grep -E 'Browser|WPE'
    for p in $(pgrep -x Browser); do procstat -kk $p; done
    pkill -9 -x Browser
    exit 1
  fi
  wait $pid
fi
