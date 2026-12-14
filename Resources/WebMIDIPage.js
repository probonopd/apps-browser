/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web MIDI for the page (https://www.w3.org/TR/webmidi/), which WebKit does
 * not have: navigator.requestMIDIAccess() and the MIDIAccess, MIDIPort,
 * MIDIInput, MIDIOutput, MIDIMessageEvent and MIDIConnectionEvent it hands
 * out. Runs in the page's own world before the page's scripts; Browser does
 * the work, reached through WebMIDIBridge.js (Source/WebMIDI.h). Nothing
 * here is trusted by Browser: access, origin and messages are checked
 * there. */
(function () {
    'use strict';

    if (!window.isSecureContext || navigator.requestMIDIAccess) {
        return;
    }

    /* Taken now: the page may replace them later, for itself, and this
     * script must go on working. */
    var doc = document;
    var dispatch = EventTarget.prototype.dispatchEvent;
    var listen = EventTarget.prototype.addEventListener;
    var unlisten = EventTarget.prototype.removeEventListener;
    var stringify = JSON.stringify, parse = JSON.parse;
    var NativeCustomEvent = CustomEvent, NativeEvent = Event;
    var now = performance.now.bind(performance);
    var defineProperty = Object.defineProperty;

    var nextCall = 1;
    var calls = new Map();       /* call id -> {resolve, reject} */
    var accesses = [];           /* every MIDIAccess handed out */

    function call(op, args) {
        return new Promise(function (resolve, reject) {
            var id = nextCall++;
            var message = {id: id, op: op};
            Object.keys(args || {}).forEach(function (k) {
                message[k] = args[k];
            });
            calls.set(id, {resolve: resolve, reject: reject});
            dispatch.call(doc, new NativeCustomEvent('browser-webmidi-request',
                                                     {detail: stringify(message)}));
        });
    }

    function domError(name, message) {
        return new DOMException(message, name);
    }

    /* on<event> attributes, as event handler IDL attributes behave. */
    function handlerAttribute(proto, type, onSet) {
        var key = '__on' + type;
        defineProperty(proto, 'on' + type, {
            configurable: true,
            enumerable: true,
            get: function () {
                return this[key] ? this[key].handler : null;
            },
            set: function (f) {
                if (this[key]) {
                    unlisten.call(this, type, this[key].listener);
                    this[key] = null;
                }
                if (typeof f === 'function') {
                    var self = this;
                    var entry = {handler: f, listener: function (e) {
                        return f.call(self, e);
                    }};
                    defineProperty(this, key, {value: entry, writable: true, configurable: true});
                    listen.call(this, type, entry.listener);
                    if (onSet) {
                        onSet.call(this);
                    }
                }
            }
        });
    }

    class MIDIConnectionEvent extends NativeEvent {
        #port;
        constructor(type, init) {
            super(type, init);
            this.#port = (init && init.port) || null;
        }
        get port() {
            return this.#port;
        }
    }

    class MIDIMessageEvent extends NativeEvent {
        #data;
        constructor(type, init) {
            super(type, init);
            this.#data = (init && init.data) || null;
        }
        get data() {
            return this.#data;
        }
    }

    /* readonly maplike<DOMString, MIDIPort> */
    class MIDIPortMap {
        #map = new Map();
        get size() { return this.#map.size; }
        get(key) { return this.#map.get(key); }
        has(key) { return this.#map.has(key); }
        keys() { return this.#map.keys(); }
        values() { return this.#map.values(); }
        entries() { return this.#map.entries(); }
        forEach(callback, thisArg) {
            this.#map.forEach(function (value, key) {
                callback.call(thisArg, value, key, this);
            }, this);
        }
        [Symbol.iterator]() { return this.#map.entries(); }
        _set(key, value) { this.#map.set(key, value); }
    }
    class MIDIInputMap extends MIDIPortMap {}
    class MIDIOutputMap extends MIDIPortMap {}

    class MIDIPort extends EventTarget {
        #info;
        #type;
        #state = 'connected';
        #connection = 'closed';
        constructor(access, info, type) {
            super();
            defineProperty(this, '_access', {value: access});
            this.#info = info;
            this.#type = type;
        }
        get id() { return this.#info.id; }
        get manufacturer() { return this.#info.manufacturer || null; }
        get name() { return this.#info.name || null; }
        get version() { return this.#info.version || null; }
        get type() { return this.#type; }
        get state() { return this.#state; }
        get connection() { return this.#connection; }

        _changed() {
            var event = {port: this};
            dispatch.call(this, new MIDIConnectionEvent('statechange', event));
            dispatch.call(this._access, new MIDIConnectionEvent('statechange', event));
        }
        _setState(state) {
            if (state === this.#state) {
                return;
            }
            this.#state = state;
            if (state === 'disconnected' && this.#connection === 'open') {
                this.#connection = 'pending';
            }
            this._changed();
            if (state === 'connected' && this.#connection === 'pending') {
                this.open();
            }
        }
        _setConnection(connection) {
            if (connection !== this.#connection) {
                this.#connection = connection;
                this._changed();
            }
        }
        _nativeOpen() {
            return Promise.resolve();
        }
        _nativeClose() {
            return Promise.resolve();
        }

        open() {
            var self = this;
            if (this.#connection === 'open') {
                return Promise.resolve(this);
            }
            if (this.#state === 'disconnected') {
                this._setConnection('pending');
                return Promise.resolve(this);
            }
            return this._nativeOpen().then(function () {
                self._setConnection('open');
                return self;
            });
        }
        close() {
            var self = this;
            if (this.#connection === 'closed') {
                return Promise.resolve(this);
            }
            return this._nativeClose().then(function () {
                self._setConnection('closed');
                return self;
            });
        }
    }
    handlerAttribute(MIDIPort.prototype, 'statechange');

    class MIDIInput extends MIDIPort {
        constructor(access, info) {
            super(access, info, 'input');
        }
        _nativeOpen() {
            return call('open', {port: this.id});
        }
        _nativeClose() {
            return call('close', {port: this.id});
        }
        /* Listening for messages opens the port, as the specification says. */
        addEventListener(type, listener, options) {
            listen.call(this, type, listener, options);
            if (type === 'midimessage') {
                this.open();
            }
        }
        _receive(data) {
            if (this.connection === 'open') {
                dispatch.call(this, new MIDIMessageEvent('midimessage',
                                                         {data: new Uint8Array(data)}));
            }
        }
    }
    handlerAttribute(MIDIInput.prototype, 'midimessage', function () {
        this.open();
    });

    /* What Browser checks too (Source/WebMIDIBytes.c): complete messages,
     * no running status, real time messages only inside system exclusive. */
    function checkMessages(bytes, sysexEnabled) {
        var i = 0, n, k, b, inSysex = false, sawSysex = false;
        var undefinedStatus = [0xF4, 0xF5, 0xF9, 0xFD];
        while (i < bytes.length) {
            b = bytes[i];
            if (inSysex) {
                if (b === 0xF7) {
                    inSysex = false;
                } else if (b >= 0x80 && (b < 0xF8 || undefinedStatus.indexOf(b) >= 0)) {
                    throw new TypeError('not a valid MIDI message');
                }
                i++;
                continue;
            }
            if (b < 0x80 || b === 0xF7 || undefinedStatus.indexOf(b) >= 0) {
                throw new TypeError('not a valid MIDI message');
            }
            if (b === 0xF0) {
                inSysex = sawSysex = true;
                i++;
                continue;
            }
            n = b >= 0xF6 ? 0 : (b === 0xF1 || b === 0xF3) ? 1 : b === 0xF2 ? 2
                : ((b & 0xF0) === 0xC0 || (b & 0xF0) === 0xD0) ? 1 : 2;
            if (i + n >= bytes.length) {
                throw new TypeError('an incomplete MIDI message');
            }
            for (k = 1; k <= n; k++) {
                if (bytes[i + k] >= 0x80) {
                    throw new TypeError('not a valid MIDI message');
                }
            }
            i += n + 1;
        }
        if (inSysex) {
            throw new TypeError('an incomplete system exclusive message');
        }
        if (sawSysex && !sysexEnabled) {
            throw domError('InvalidAccessError', 'system exclusive messages need sysex access');
        }
    }

    class MIDIOutput extends MIDIPort {
        #timers = new Set();
        constructor(access, info) {
            super(access, info, 'output');
        }
        send(data, timestamp) {
            var bytes = [], self = this, delay, timer;
            if (data === null || data === undefined || typeof data.length !== 'number') {
                throw new TypeError('MIDIOutput.send needs a sequence of bytes');
            }
            for (var i = 0; i < data.length; i++) {
                var b = Number(data[i]);
                if (!(b >= 0 && b <= 255) || Math.floor(b) !== b) {
                    throw new TypeError('MIDI data must be bytes');
                }
                bytes.push(b);
            }
            checkMessages(bytes, this._access.sysexEnabled);
            if (this.state === 'disconnected') {
                throw domError('InvalidStateError', 'the MIDI output is not connected');
            }
            if (this.connection !== 'open') {
                this.open();
            }
            function go() {
                call('send', {port: self.id, data: bytes}).catch(function (e) {
                    console.error('Web MIDI: ' + e.message);
                });
            }
            delay = timestamp ? Number(timestamp) - now() : 0;
            if (delay > 0) {
                timer = setTimeout(function () {
                    self.#timers.delete(timer);
                    go();
                }, delay);
                this.#timers.add(timer);
            } else {
                go();
            }
        }
        clear() {
            this.#timers.forEach(clearTimeout);
            this.#timers.clear();
        }
    }

    class MIDIAccess extends EventTarget {
        #inputs = new MIDIInputMap();
        #outputs = new MIDIOutputMap();
        #sysex;
        constructor(lists) {
            super();
            this.#sysex = !!lists.sysexEnabled;
            this._update(lists, false);
        }
        get inputs() { return this.#inputs; }
        get outputs() { return this.#outputs; }
        get sysexEnabled() { return this.#sysex; }

        _update(lists, announce) {
            var self = this;
            [[this.#inputs, lists.inputs, MIDIInput], [this.#outputs, lists.outputs, MIDIOutput]]
                .forEach(function (kind) {
                    var map = kind[0], present = new Set();
                    (kind[1] || []).forEach(function (info) {
                        var port = map.get(info.id);
                        present.add(info.id);
                        if (!port) {
                            port = new kind[2](self, info);
                            map._set(info.id, port);
                            if (announce) {
                                port._changed();
                            }
                        } else {
                            port._setState('connected');
                        }
                    });
                    map.forEach(function (port, id) {
                        if (!present.has(id)) {
                            port._setState('disconnected');
                        }
                    });
                });
        }
        _receive(portId, data) {
            var input = this.#inputs.get(portId);
            /* Browser sends system exclusive to the frame when one of its
             * MIDIAccess objects may have it, not to every one. */
            if (input && (this.#sysex || data[0] !== 0xF0)) {
                input._receive(data);
            }
        }
    }
    handlerAttribute(MIDIAccess.prototype, 'statechange');

    listen.call(doc, 'browser-webmidi-reply', function (event) {
        var message, pending;
        try {
            message = parse(event.detail);
        } catch (e) {
            return;
        }
        if (!message || typeof message !== 'object') {
            return;
        }
        if (message.id) {
            pending = calls.get(message.id);
            if (!pending) {
                return;
            }
            calls.delete(message.id);
            if (message.error) {
                pending.reject(domError(message.error.name, message.error.message));
            } else {
                pending.resolve(message.result);
            }
        } else if (message.event === 'message') {
            accesses.forEach(function (a) {
                a._receive(message.port, message.data);
            });
        } else if (message.event === 'ports') {
            accesses.forEach(function (a) {
                a._update(message, true);
            });
        }
    });

    function requestMIDIAccess(options) {
        var sysex = !!(options && options.sysex);
        return call('request', {sysex: sysex}).then(function (lists) {
            var access = new MIDIAccess(lists);
            accesses.push(access);
            return access;
        });
    }

    [MIDIAccess, MIDIPort, MIDIInput, MIDIOutput, MIDIInputMap, MIDIOutputMap,
     MIDIConnectionEvent, MIDIMessageEvent].forEach(function (c) {
        defineProperty(window, c.name, {value: c, writable: true, configurable: true});
    });
    defineProperty(Navigator.prototype, 'requestMIDIAccess', {
        value: requestMIDIAccess, writable: true, configurable: true, enumerable: true
    });
})();
