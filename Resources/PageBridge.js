/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Browser's side of a page API (Source/PageBridge.h): __LABEL__. This
 * script runs in a script world of its own: it shares the document with
 * the page, but the page can neither reach __HANDLER__ nor change what this
 * script sees, window.origin and the user's own input included, which
 * Browser decides access by.
 *
 * It passes the calls of the page's script to Browser and Browser's
 * answers and events back, as events on the document carrying JSON
 * strings: those are the same in every world. */
(function () {
    'use strict';

    var handler = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.__HANDLER__;
    var session, polling = false, started = false, ended = false;
    /* When the user last clicked, typed or touched the page: transient
     * activation, which some calls need. Only events the user made count,
     * and the page cannot make those. */
    var lastActivation = -Infinity;
    var ACTIVATION_MS = 5000;

    if (!window.isSecureContext || !handler) {
        return;
    }
    session = crypto.randomUUID();

    ['keydown', 'mousedown', 'pointerdown', 'pointerup', 'touchend'].forEach(function (type) {
        window.addEventListener(type, function (event) {
            if (event.isTrusted) {
                lastActivation = performance.now();
            }
        }, true);
    });

    function toPage(message) {
        document.dispatchEvent(new CustomEvent('__EVENTS__-reply',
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
            console.error('__LABEL__: ' + errorOf(e).message);
        });
    }

    document.addEventListener('__EVENTS__-request', function (event) {
        var call, message = {};
        try {
            call = JSON.parse(event.detail);
        } catch (e) {
            return;
        }
        if (!call || typeof call !== 'object') {
            return;
        }
        if (ended) {
            toPage({id: call.id, error: {name: 'InvalidStateError', message: '__LABEL__ has ended for this page'}});
            return;
        }
        Object.keys(call).forEach(function (k) {
            if (k !== 'id' && k !== 'session' && k !== 'origin' && k !== 'activation') {
                message[k] = call[k];
            }
        });
        message.op = String(call.op);
        message.activation = performance.now() - lastActivation < ACTIVATION_MS;
        post(message).then(function (result) {
            /* Events come once Browser knows the frame. */
            if (!started) {
                started = true;
                poll();
            }
            toPage({id: call.id, result: result});
        }, function (e) {
            toPage({id: call.id, error: errorOf(e)});
        });
    });

    /* Browser lets go of what this frame opened. */
    window.addEventListener('pagehide', function () {
        if (!ended) {
            ended = true;
            post({op: 'bye'});
        }
    });
})();
