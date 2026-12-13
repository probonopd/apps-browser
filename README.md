# Browser

NextBSD's web browser: a GNUstep app on WebKit (the WPE port with the GNUstep
API, from [nextbsd/WebKit](https://github.com/nextbsd/WebKit) branch `gnustep`).

- Tabs, back/forward/reload/stop, a URL bar that searches when the text isn't
  an address, load progress, per-tab titles and in-page error pages
- Cmd-N / T / W / L / R, Cmd-[ and Cmd-]
- URLs on the command line open in new windows
- `--snapshot <file>` captures the page without showing a window

## Building

Needs `WebKit.framework` in `/System/Library/Frameworks` and its libraries
(GLib, libsoup, GStreamer and the rest) from nextbsd-webkit-support.

    gmake
    sudo -E gmake install

(into the SYSTEM domain, /System/Applications).

Without `WebKit.framework` in `/System/Library/Frameworks` (Gershwin on
NextBSD, or Build.app on a fresh system), `gmake` downloads the prebuilt
`continuous` releases of [nextbsd/WebKit](https://github.com/nextbsd/WebKit)
and [nextbsd-webkit-support](https://github.com/nextbsd/nextbsd-webkit-support)
and puts WebKit, its helper processes and the libraries it needs into
`Browser.app/Resources/WebKit`; nothing is installed into the system. The
GNUstep API (`libWebKit`, the thin Objective-C layer over WPE) is built from
its sources at the commit pinned in the script, against the release's
`libWPEWebKit`; WebKit itself is not built. That needs GLib's and
xkbcommon's headers. See `WebKitBundle/fetch-webkit.sh` for the details: the
helper path patched in the bundled `libWPEWebKit`, GLib's stub libintl
renamed beside GNU gettext's, and the load check that fails the build if the
release does not fit the installed GNUstep. The WebKit headers in
`WebKitBundle/Headers` must match the pinned GNUstep API; the build says so
when they don't.

## Licence

MIT; see [LICENSE](LICENSE). Imported from pkgdemon/gnustep-browser by its
author and relicensed from LGPL-2.1 to MIT.
