/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web MIDI, Browser's side of the page (Source/WebMIDI.h). This script runs
 * in a script world of its own: it shares the document with the page, but
 * the page can neither reach browserWebMIDI nor change what this script
 * sees, window.origin included, which Browser decides access by.
 *
 * It passes the calls of WebMIDIPage.js to Browser and Browser's answers
 * and events back, as events on the document carrying JSON strings: those
 * are the same in every world. */
(function () {
    'use strict';

    var handler = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.browserWebMIDI;
    var session, polling = false, ended = false;

    if (!window.isSecureContext || !handler) {
        return;
    }
    session = crypto.randomUUID();

    function toPage(message) {
        document.dispatchEvent(new CustomEvent('browser-webmidi-reply',
                                               {detail: JSON.stringify(message)}));
    }

    function post(message) {
        message.session = session;
        /* The document's origin: location.origin is "null" in a srcdoc
         * frame, which has its parent's. */
        message.origin = window.origin;
        return handler.postMessage(message);
    }

    /* Browser rejects with "SomeError: what happened". */
    function errorOf(e) {
        var text = String(e && e.message !== undefined ? e.message : e);
        var match = /^(\w+Error): ([\s\S]*)$/.exec(text);
        return match ? {name: match[1], message: match[2]} : {name: 'NotSupportedError', message: text};
    }

    /* Browser answers a poll when it has events for this frame. */
    function poll() {
        if (polling || ended) {
            return;
        }
        polling = true;
        post({op: 'poll'}).then(function (events) {
            polling = false;
            (events || []).forEach(toPage);
            poll();
        }, function (e) {
            polling = false;
            ended = true;
            console.error('Web MIDI: ' + errorOf(e).message);
        });
    }

    document.addEventListener('browser-webmidi-request', function (event) {
        var call;
        try {
            call = JSON.parse(event.detail);
        } catch (e) {
            return;
        }
        if (!call || typeof call !== 'object') {
            return;
        }
        if (ended) {
            toPage({id: call.id, error: {name: 'InvalidStateError', message: 'MIDI access ended'}});
            return;
        }
        post({op: String(call.op), sysex: !!call.sysex, port: String(call.port || ''),
              data: Array.isArray(call.data) ? call.data : []}).then(function (result) {
            if (call.op === 'request') {
                poll();
            }
            toPage({id: call.id, result: result});
        }, function (e) {
            toPage({id: call.id, error: errorOf(e)});
        });
    });

    /* Browser lets go of the ports this frame opened. */
    window.addEventListener('pagehide', function () {
        if (!ended) {
            ended = true;
            post({op: 'bye'});
        }
    });
})();
