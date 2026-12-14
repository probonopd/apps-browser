/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web MIDI (navigator.requestMIDIAccess) for the pages of a WebView.
 * WebKit has none, so Browser adds it: WebMIDIPage.js gives the page the
 * API, PageBridge.js (PageBridge.h), in a script world of its own that the
 * page cannot reach, passes its calls to Browser, and Browser reaches the
 * system's MIDI ports through WebMIDIPorts.h.
 *
 * Pages in secure contexts only, and frames of the page's own origin only.
 * Access is asked from the view's UI delegate as WebPermissionMIDI (and
 * WebPermissionMIDISysEx for system exclusive messages), through
 * -webView:decidePermissions:forOrigin:decisionListener:, as WebKit's own
 * permissions are. */
#import <WebKit/WebKit.h>

/* Gives the pages view loads from now on Web MIDI. */
void WMEnableWebMIDI(WebView *view);
