/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* With "Keep videos quiet until I play them" (Source/Privacy.h) WebKit
 * starts a page's Web Audio suspended until the page resumes it from a
 * click. Pages written before browsers did that never resume it, so they
 * stayed silent however often they were clicked. This resumes their audio
 * on the user's first click or key on the page, as they expect; audio the
 * page suspended itself stays suspended. */
(function () {
    'use strict';
    var Original = window.AudioContext || window.webkitAudioContext;
    var contexts = [], pausedByPage = new WeakSet();

    if (!Original) {
        return;
    }
    class AudioContext extends Original {
        constructor() {
            super(...arguments);
            contexts.push(new WeakRef(this));
        }
        suspend() {
            pausedByPage.add(this);
            return super.suspend();
        }
        resume() {
            pausedByPage.delete(this);
            return super.resume();
        }
    }
    window.AudioContext = AudioContext;
    if (window.webkitAudioContext) {
        window.webkitAudioContext = AudioContext;
    }

    function resumeAll(event) {
        if (!event.isTrusted) {
            return;
        }
        contexts = contexts.filter(function (ref) {
            var context = ref.deref();
            /* WebKit calls audio held back by the autoplay policy
               "interrupted", Chrome "suspended". */
            if (context && (context.state === 'suspended' || context.state === 'interrupted')
                && !pausedByPage.has(context)) {
                Original.prototype.resume.call(context);
            }
            return context && context.state !== 'closed';
        });
    }
    ['pointerdown', 'keydown', 'touchstart'].forEach(function (type) {
        window.addEventListener(type, resumeAll, {capture: true});
    });
})();
