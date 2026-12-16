#!/bin/sh
#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: BSD-2-Clause
#
# Stages the prebuilt WebKit of nextbsd/WebKit and the libraries it needs from
# nextbsd/nextbsd-webkit-support in <stage>/WebKit, laid out for
# Browser.app/Resources/WebKit, so Browser runs on a system that has neither
# installed.  Nothing is installed into the system.
#
# The release links NextBSD's own GNUstep; on Gershwin it is adapted to the
# installed one and checked by loading it.
#
# usage: fetch-webkit.sh <stage> <GNUstep system libraries directory>

set -eu

die()
{
	echo "fetch-webkit.sh: $*" >&2
	exit 1
}

[ $# -eq 2 ] || die "usage: fetch-webkit.sh <stage> <GNUstep system libraries directory>"
stage=$1
gnustep_libs=$2
here=$(cd "$(dirname "$0")" && pwd)
# The compiler GNUstep was built with: a system may have no cc at all.
CC=${CC:-$(gnustep-config --variable=CC)}
download=$here/download

# The release binaries link NextBSD's libc, libthr and libc++.
[ "$(uname -s)" = NextBSD ] || die "the WebKit release binaries run on NextBSD only; install WebKit.framework to /System/Library/Frameworks instead"
arch=$(uname -m)
case $arch in
amd64|arm64) ;;
*) die "no WebKit release for $arch" ;;
esac

# Kept outside the stage so that "make clean", which Build.app runs before
# every build, does not download 75 MB again.
get()
{
	repo=$1
	asset=$2
	if [ ! -s "$download/$asset" ]; then
		mkdir -p "$download"
		fetch -o "$download/$asset.part" \
		    "https://github.com/nextbsd/$repo/releases/download/continuous/$asset"
		mv "$download/$asset.part" "$download/$asset"
	fi
}
get WebKit "nextbsd-webkit-$arch.tar.gz"
get nextbsd-webkit-support "nextbsd-webkit-support-$arch.tar.gz"

# The GNUstep API (libWebKit) is built here from its sources, at the commit
# Browser was written against: it is a thin layer over libWPEWebKit, and
# Browser needs more of it than the release has. WebKit itself is not built.
wrapper_repo=probonopd/WebKit
wrapper_commit=e2efe06b2b20a2369a86d207d2ffeb14782df609
wrapper_dir=Source/WebKit/UIProcess/API/wpe/gnustep
wrapper_files="GSWebBackForwardList.h GSWebBackForwardList.m GSWebBackForwardListInternal.h
GSWebCertificate.h GSWebCertificate.m GSWebCertificateInternal.h
GSWebDataSource.h GSWebDataSource.m GSWebDataSourceInternal.h
GSWebDataStore.h GSWebDataStore.m GSWebDMABuf.h GSWebDMABuf.m
GSWebDownload.h GSWebDownload.m GSWebDownloadInternal.h
GSWebFrame.h GSWebFrame.m GSWebFrameInternal.h
GSWebNotification.h GSWebNotification.m
GSWebPreferences.h GSWebPreferences.m GSWebRunLoop.h GSWebRunLoop.m
GSWebUserContent.h GSWebUserContent.m GSWebUserContentInternal.h
GSWebProcessExtension.c
WebKitGNUstep.h WebView.h WebView.m"
wrapper_src=$download/wrapper-$wrapper_commit
for f in $wrapper_files; do
	if [ ! -s "$wrapper_src/$f" ]; then
		mkdir -p "$wrapper_src"
		fetch -o "$wrapper_src/$f.part" \
		    "https://raw.githubusercontent.com/$wrapper_repo/$wrapper_commit/$wrapper_dir/$f"
		mv "$wrapper_src/$f.part" "$wrapper_src/$f"
	fi
done

rm -rf "$stage"
mkdir -p "$stage/webkit" "$stage/support"
tar -xzf "$download/nextbsd-webkit-$arch.tar.gz" -C "$stage/webkit"
tar -xzf "$download/nextbsd-webkit-support-$arch.tar.gz" -C "$stage/support" ./usr/lib ./usr/libexec

wk=$stage/webkit/System/Library
sup=$stage/support/usr
out=$stage/WebKit
mkdir -p "$out/Frameworks" "$out/Libraries" "$out/Application Support" "$out/Libexec"

# The headers Browser compiles against are committed (Build.app checks
# headers before anything is downloaded); a release with other headers needs
# them updated, not a build that may not match the library.
# The GNUstep API, built from its sources against the release's libWPEWebKit.
fw=$out/Frameworks/WebKit.framework/Versions/0
wpe_headers=$wk/Headers/wpe-webkit-2.0
command -v gnustep-config >/dev/null || die "gnustep-config not found; source GNUstep.sh"
command -v pkg-config >/dev/null || die "pkg-config not found"
# cairo paints frames as the GNUstep backend does; dma-buf frames go into
# the X server through DRI3.
wrapper_pkgs="glib-2.0 gobject-2.0 gio-2.0 xkbcommon cairo cairo-xlib-xrender x11-xcb xcb-dri3 xrender"
pkg-config --exists $wrapper_pkgs || die "the headers of $wrapper_pkgs are needed to build the GNUstep API"
mkdir -p "$stage/wrapper"
for m in "$wrapper_src"/*.m; do
	o=$stage/wrapper/$(basename "$m" .m).o
	"$CC" -c -fPIC -x objective-c $(gnustep-config --objc-flags) \
	    -I"$wpe_headers" -I"$wpe_headers/wpe-platform" -I"$here/shim" -I"$wrapper_src" \
	    $(pkg-config --cflags $wrapper_pkgs) "$m" -o "$o"
done
cp -pRP "$wk/Frameworks/WebKit.framework" "$out/Frameworks/"
rm -f "$fw/libWebKit.so" "$fw"/Headers/*
"$CC" -shared -o "$fw/libWebKit.so" "$stage"/wrapper/*.o \
    -L"$wk/Libraries" -lWPEWebKit-2.0 "$sup/lib/libsoup-3.0.so.0" $(gnustep-config --gui-libs) \
    $(pkg-config --libs $wrapper_pkgs)
# WebKit loads this into every web process; WebView finds it next to itself.
mkdir -p "$fw/WebProcessExtensions"
"$CC" -shared -fPIC -o "$fw/WebProcessExtensions/libGSWebProcessExtension.so" \
    "$wrapper_src/GSWebProcessExtension.c" \
    -I"$wpe_headers" -I"$here/shim" $(pkg-config --cflags glib-2.0 gio-2.0) \
    -L"$wk/Libraries" -lWPEWebKit-2.0 "$sup/lib/libsoup-3.0.so.0" \
    $(pkg-config --libs glib-2.0 gobject-2.0)
# Installed under their API names, as WebKit's own build does.
for h in WebView.h WebKitGNUstep.h; do
	cp -p "$wrapper_src/$h" "$fw/Headers/"
done
cp -p "$wrapper_src/WebKitGNUstep.h" "$fw/Headers/WebKit.h"
for h in DataSource DataStore Download Frame Preferences BackForwardList Certificate UserContent; do
	cp -p "$wrapper_src/GSWeb$h.h" "$fw/Headers/Web$h.h"
done

headers=$fw/Headers
[ "$(cd "$headers" && ls)" = "$(cd "$here/Headers/WebKit" && ls)" ] \
    || die "the GNUstep API headers at $wrapper_commit differ from WebKitBundle/Headers/WebKit; update them"
for h in "$headers"/*.h; do
	cmp -s "$h" "$here/Headers/WebKit/${h##*/}" \
	    || die "${h##*/} at $wrapper_commit differs from WebKitBundle/Headers/WebKit; update it"
done

cp -pRP "$wk/Libraries/libWebKit.so" "$wk/Libraries"/libWPEWebKit-2.0.so* \
    "$wk/Libraries/wpe-webkit-2.0" "$out/Libraries/"
cp -pRP "$wk/Application Support/wpe-webkit-2.0" "$out/Application Support/"
cp -pRP "$sup/lib/gio" "$sup/lib/gstreamer-1.0" "$out/Libraries/"
cp -pRP "$sup/libexec/gstreamer-1.0/gst-plugin-scanner" "$out/Libexec/"

# Only the support libraries something in the bundle loads: a copy nothing
# needs could only shadow the system's own for the system's libraries (a pkg
# libgnutls does not load with the bundled libtasn1).
queue=$stage/queue
find "$out" -type f \( -name '*.so*' -o -perm -u+x \) > "$queue"
while [ -s "$queue" ]; do
	f=$(head -n 1 "$queue")
	tail -n +2 "$queue" > "$queue.new"
	mv "$queue.new" "$queue"
	for lib in $(readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p'); do
		if [ -e "$out/Libraries/$lib" ] || [ ! -e "$sup/lib/$lib" ]; then
			continue
		fi
		while :; do
			cp -pRP "$sup/lib/$lib" "$out/Libraries/"
			[ -L "$sup/lib/$lib" ] || break
			lib=$(readlink "$sup/lib/$lib")
		done
		echo "$out/Libraries/$lib" >> "$queue"
	done
done

"$CC" -o "$stage/replace-string" "$here/replace-string.c"

replace()
{
	n=$("$stage/replace-string" "$1" "$2" "$3")
	[ "$n" -ge "${4:-1}" ] || die "\"$2\" not found in $1"
	[ -z "${4:-}" ] || [ "$n" -eq "$4" ] || die "\"$2\" found $n times in $1, expected $4"
}

# A release build of WPE WebKit starts WPEWebProcess and WPENetworkProcess
# only from the directory compiled in as PKGLIBEXECDIR and ignores
# WEBKIT_EXEC_PATH. The bundled copy gets a path relative to Resources,
# which Browser makes its working directory (BundledWebKit.m). Same length,
# so that a string the linker merged into its tail stays valid.
replace "$out/Libraries/libWPEWebKit-2.0.so.1" \
    /System/Library/Libraries/wpe-webkit-2.0 \
    ././././/WebKit/Libraries/wpe-webkit-2.0 1

# GLib's stub libintl has the soname of GNU gettext's libintl, which the
# system's own libraries (fontconfig) need, and the two share no symbols: the
# bundled stub goes by another name so that both can be loaded.
if [ -e "$out/Libraries/libintl.so.8" ]; then
	[ ! -L "$out/Libraries/libintl.so.8" ] || die "libintl.so.8 of the release is a link; expected GLib's stub"
	mv "$out/Libraries/libintl.so.8" "$out/Libraries/libglintl.so"
	replace "$out/Libraries/libglintl.so" libintl.so.8 libglintl.so
	find "$out" -type f -name '*.so*' | while read -r f; do
		if readelf -d "$f" | grep -q '(NEEDED).*\[libintl\.so\.8\]'; then
			replace "$f" libintl.so.8 libglintl.so
		fi
	done
fi

# Every symbol libWebKit and libWPEWebKit take from this system's GNUstep
# and libraries must be there, or Browser would only fail when it starts.
"$CC" -o "$stage/check-load" "$here/check-load.c"
LD_LIBRARY_PATH="$out/Libraries:$gnustep_libs${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    "$stage/check-load" "$out/Libraries/libWebKit.so"

rm -rf "$stage/webkit" "$stage/support"
touch "$stage/.done"
