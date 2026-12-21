/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "FullScreen.h"
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <string.h>

static BOOL FSXWindow(NSWindow *window, Display **display, Window *xid)
{
    GSDisplayServer *server = GSServerForWindow(window);
    Class x11 = NSClassFromString(@"XGServer");

    *display = NULL;
    *xid = 0;
    /* Only the X11 backend's device is an X Display: another display
       server's is something else, and Xlib would crash on it. */
    if (!x11 || ![server isKindOfClass:x11]) {
        return NO;
    }
    *display = (Display *)[server serverDevice];
    *xid = (Window)(uintptr_t)[server windowDevice:[window windowNumber]];
    return *display != NULL && *xid != 0;
}

/* Whether the atom is in the list property on xid. */
static BOOL FSListHas(Display *display, Window xid, const char *list, const char *atom)
{
    Atom want = XInternAtom(display, atom, False);
    Atom type = None;
    int format = 0;
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    BOOL found = NO;

    if (XGetWindowProperty(display, xid, XInternAtom(display, list, False), 0, 65536, False,
                           XA_ATOM, &type, &format, &count, &remaining, &data) == Success
        && data) {
        const Atom *atoms = (const Atom *)data;
        for (unsigned long i = 0; i < count && !found; i++) {
            found = atoms[i] == want;
        }
        XFree(data);
    }
    return found;
}

BOOL FSCanFullScreen(NSWindow *window)
{
    Display *display = NULL;
    Window xid = 0;

    return window != nil && FSXWindow(window, &display, &xid);
}

/* Asked of the window manager each time, so a window it took out of full
   screen on its own is not taken for one still in it. */
BOOL FSIsFullScreen(NSWindow *window)
{
    Display *display = NULL;
    Window xid = 0;

    return FSXWindow(window, &display, &xid)
        && FSListHas(display, xid, "_NET_WM_STATE", "_NET_WM_STATE_FULLSCREEN");
}

void FSSetFullScreen(NSWindow *window, BOOL on)
{
    Display *display = NULL;
    Window xid = 0;
    XEvent event;

    /* No X11 window manager to ask: a page taking the screen still fills
       the window, the window just stays as it is. */
    if (!FSCanFullScreen(window)) {
        return;
    }
    if (!FSXWindow(window, &display, &xid)) {
        NSLog(@"Browser: no X window for %@", window);
        NSBeep();
        return;
    }
    if (!FSListHas(display, DefaultRootWindow(display), "_NET_SUPPORTED",
                   "_NET_WM_STATE_FULLSCREEN")) {
        NSLog(@"Browser: the window manager does not do full screen");
        NSBeep();
        return;
    }
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = xid;
    event.xclient.message_type = XInternAtom(display, "_NET_WM_STATE", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = on ? 1 : 0;   /* add, remove */
    event.xclient.data.l[1] = XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", False);
    event.xclient.data.l[3] = 1;   /* asked by an application */
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XFlush(display);
}
