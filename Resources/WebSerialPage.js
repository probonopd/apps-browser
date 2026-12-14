/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Web Serial for the page (https://wicg.github.io/serial/), which WebKit
 * does not have: navigator.serial and the SerialPort objects it hands out.
 * Runs in the page's own world before the page's scripts; Browser does the
 * work, reached through PageBridge.js (Source/PageBridge.h). Nothing here
 * is trusted by Browser: grants, origin, options and data are checked
 * there. */
(function () {
    'use strict';

    if (!window.isSecureContext || navigator.serial) {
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
    var NativeReadableStream = ReadableStream, NativeWritableStream = WritableStream;
    var NativeUint8Array = Uint8Array, NativeArrayBuffer = ArrayBuffer;
    var isView = ArrayBuffer.isView;
    var toBase64 = btoa.bind(window), fromBase64 = atob.bind(window);
    var fromCharCode = String.fromCharCode;
    var defineProperty = Object.defineProperty;

    var MAX_BUFFER_SIZE = 16 * 1024 * 1024;

    var nextCall = 1;
    var calls = new Map();       /* call id -> {resolve, reject} */
    var ports = new Map();       /* port id -> SerialPort, one object per port */
    var serial;

    function call(op, args) {
        return new Promise(function (resolve, reject) {
            var id = nextCall++;
            var message = {id: id, op: op};
            Object.keys(args || {}).forEach(function (k) {
                message[k] = args[k];
            });
            calls.set(id, {resolve: resolve, reject: reject});
            dispatch.call(doc, new NativeCustomEvent('browser-webserial-request',
                                                     {detail: stringify(message)}));
        });
    }

    function domError(name, message) {
        return new DOMException(message, name);
    }

    function encode(bytes) {
        var text = '', i;
        for (i = 0; i < bytes.length; i += 0x8000) {
            text += fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
        }
        return toBase64(text);
    }

    function decode(text) {
        var binary = fromBase64(text), bytes = new NativeUint8Array(binary.length), i;
        for (i = 0; i < binary.length; i++) {
            bytes[i] = binary.charCodeAt(i);
        }
        return bytes;
    }

    /* on<event> attributes, as event handler IDL attributes behave. */
    function handlerAttribute(proto, type) {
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
                }
            }
        });
    }

    /* connect and disconnect go to the port and bubble to navigator.serial,
     * with the port as their target in both. */
    function announce(port, type) {
        var event = new NativeEvent(type, {bubbles: true});
        dispatch.call(port, event);
        if (!event.cancelBubble) {
            event = new NativeEvent(type, {bubbles: true});
            defineProperty(event, 'target', {value: port});
            dispatch.call(serial, event);
        }
    }

    /* [EnforceRange] octet / unsigned long, as WebIDL converts them. */
    function whole(value, name, max, absent) {
        var n;
        if (value === undefined) {
            return absent;
        }
        n = Number(value);
        if (!isFinite(n) || n < 0 || n > max) {
            throw new TypeError(name + ' is out of range');
        }
        return Math.trunc(n);
    }

    function enumValue(value, name, allowed) {
        if (value === undefined) {
            return allowed[0];
        }
        value = String(value);
        if (allowed.indexOf(value) < 0) {
            throw new TypeError("'" + value + "' is not a valid value for " + name);
        }
        return value;
    }

    function bytesOf(chunk) {
        if (chunk instanceof NativeArrayBuffer) {
            return new NativeUint8Array(chunk);
        }
        if (isView(chunk)) {
            return new NativeUint8Array(chunk.buffer, chunk.byteOffset, chunk.byteLength);
        }
        throw new TypeError('Can only write ArrayBuffer or ArrayBufferView chunks');
    }

    class SerialPort extends EventTarget {
        #id;
        #info;
        #state = 'closed';       /* opening, opened, closing, forgotten */
        #connected = true;
        #lost = null;            /* why the device went, while open */
        #bufferSize = 255;
        #readable = null;
        #writable = null;
        #pending = [];           /* chunks the page has not read */
        #pendingBytes = 0;
        #overrun = false;
        #wake = null;            /* a pull waiting for data */

        constructor(info) {
            super();
            this.#id = info.id;
            this.#info = info;
        }

        get connected() {
            return this.#connected;
        }

        getInfo() {
            var info = {};
            if (this.#info.usbVendorId !== undefined) {
                info.usbVendorId = this.#info.usbVendorId;
                info.usbProductId = this.#info.usbProductId;
            }
            return info;
        }

        get readable() {
            var self = this;
            if (this.#state !== 'opened' || this.#lost) {
                return this.#readable;
            }
            if (!this.#readable) {
                this.#readable = new NativeReadableStream({
                    pull: function (controller) {
                        return self._pull(controller);
                    },
                    cancel: function () {
                        self.#pending = [];
                        self.#pendingBytes = 0;
                        self.#readable = null;
                        self._wakeUp();
                    }
                }, {highWaterMark: 0});
            }
            return this.#readable;
        }

        get writable() {
            var self = this;
            if (this.#state !== 'opened' || this.#lost) {
                return this.#writable;
            }
            if (!this.#writable) {
                this.#writable = new NativeWritableStream({
                    write: function (chunk) {
                        var bytes = bytesOf(chunk);
                        return call('write', {port: self.#id, data: encode(bytes)}).catch(function (e) {
                            self.#writable = null;
                            throw e;
                        });
                    },
                    close: function () {
                        return call('drain', {port: self.#id}).then(function () {
                            self.#writable = null;
                        }, function (e) {
                            self.#writable = null;
                            throw e;
                        });
                    },
                    abort: function () {
                        self.#writable = null;
                    }
                }, {highWaterMark: this.#bufferSize, size: function (chunk) {
                    return chunk && chunk.byteLength !== undefined ? chunk.byteLength : 1;
                }});
            }
            return this.#writable;
        }

        _wakeUp() {
            if (this.#wake) {
                var wake = this.#wake;
                this.#wake = null;
                wake();
            }
        }

        _pull(controller) {
            var self = this;
            if (this.#overrun) {
                /* The page did not read fast enough: the data in between
                 * is gone, and the next readable starts afresh. */
                this.#overrun = false;
                this.#readable = null;
                controller.error(domError('BufferOverrunError', 'The receive buffer overflowed.'));
                return undefined;
            }
            if (this.#pending.length) {
                var chunk = this.#pending.shift();
                this.#pendingBytes -= chunk.length;
                controller.enqueue(chunk);
                /* Browser reads the device on only as the page takes what
                   it has, so nothing the device sends is lost. */
                call('taken', {port: this.#id, length: chunk.length}).catch(function () {});
                return undefined;
            }
            if (this.#lost) {
                this.#readable = null;
                controller.error(domError('NetworkError', this.#lost));
                return undefined;
            }
            if (this.#state !== 'opened') {
                this.#readable = null;
                controller.close();
                return undefined;
            }
            return new Promise(function (resolve) {
                self.#wake = resolve;
            }).then(function () {
                return self._pull(controller);
            });
        }

        _receive(bytes) {
            if (this.#state !== 'opened') {
                return;
            }
            if (this.#pendingBytes + bytes.length > this.#bufferSize) {
                this.#pending = [];
                this.#pendingBytes = 0;
                this.#overrun = true;
            } else {
                this.#pending.push(bytes);
                this.#pendingBytes += bytes.length;
            }
            this._wakeUp();
        }

        _lose(message) {
            var writable = this.#writable;
            if (this.#state !== 'opened') {
                return;
            }
            this.#lost = message;
            this._wakeUp();
            if (writable) {
                this.#writable = null;
                writable.abort(domError('NetworkError', message)).catch(function () {});
            }
        }

        _setConnected(connected) {
            if (connected !== this.#connected) {
                this.#connected = connected;
                announce(this, connected ? 'connect' : 'disconnect');
            }
        }

        _forgotten() {
            this.#connected = false;
            this._lose('The port was forgotten.');
            this.#state = 'forgotten';
            ports.delete(this.#id);
        }

        open(options) {
            var self = this, given;
            if (this.#state === 'forgotten') {
                return Promise.reject(domError('InvalidStateError', 'The port was forgotten.'));
            }
            if (this.#state !== 'closed') {
                return Promise.reject(domError('InvalidStateError', 'The port is already open.'));
            }
            try {
                if (!options || typeof options !== 'object' || options.baudRate === undefined) {
                    throw new TypeError("Failed to read the 'baudRate' property from 'SerialOptions': Required member is undefined.");
                }
                given = {
                    baudRate: whole(options.baudRate, 'baudRate', 4294967295),
                    dataBits: whole(options.dataBits, 'dataBits', 255, 8),
                    stopBits: whole(options.stopBits, 'stopBits', 255, 1),
                    parity: enumValue(options.parity, 'parity', ['none', 'even', 'odd']),
                    bufferSize: whole(options.bufferSize, 'bufferSize', 4294967295, 255),
                    flowControl: enumValue(options.flowControl, 'flowControl', ['none', 'hardware'])
                };
                if (given.bufferSize > MAX_BUFFER_SIZE) {
                    throw new TypeError('Requested buffer size is too large.');
                }
            } catch (e) {
                return Promise.reject(e);
            }
            this.#state = 'opening';
            return call('open', {port: this.#id, options: given}).then(function () {
                self.#state = 'opened';
                self.#lost = null;
                self.#bufferSize = given.bufferSize;
                self.#pending = [];
                self.#pendingBytes = 0;
                self.#overrun = false;
            }, function (e) {
                self.#state = 'closed';
                throw e;
            });
        }

        setSignals(signals) {
            var given = {};
            if (this.#state !== 'opened' || this.#lost) {
                return Promise.reject(domError('InvalidStateError', 'The port is closed.'));
            }
            ['dataTerminalReady', 'requestToSend', 'break'].forEach(function (k) {
                if (signals && signals[k] !== undefined) {
                    given[k] = !!signals[k];
                }
            });
            if (!Object.keys(given).length) {
                return Promise.reject(new TypeError('Signals dictionary must contain at least one member.'));
            }
            return call('setSignals', {port: this.#id, signals: given}).then(function () {});
        }

        getSignals() {
            if (this.#state !== 'opened' || this.#lost) {
                return Promise.reject(domError('InvalidStateError', 'The port is closed.'));
            }
            return call('getSignals', {port: this.#id});
        }

        close() {
            var self = this, waits = [];
            if (this.#state !== 'opened') {
                return Promise.reject(domError('InvalidStateError', 'The port is already closed.'));
            }
            if (this.#readable && this.#readable.locked) {
                return Promise.reject(new TypeError('Cannot cancel a locked stream'));
            }
            if (this.#writable && this.#writable.locked) {
                return Promise.reject(new TypeError('Cannot abort a locked stream'));
            }
            if (this.#readable) {
                waits.push(this.#readable.cancel());
            }
            if (this.#writable) {
                waits.push(this.#writable.abort());
            }
            this.#state = 'closing';
            return Promise.all(waits).then(function () {
                return call('close', {port: self.#id});
            }).then(function () {
                self.#state = 'closed';
                self.#readable = self.#writable = null;
                self.#lost = null;
            }, function (e) {
                self.#state = 'closed';
                throw e;
            });
        }

        forget() {
            var self = this;
            if (this.#state === 'forgotten') {
                return Promise.resolve();
            }
            return call('forget', {port: this.#id}).then(function () {
                self._forgotten();
            });
        }
    }
    handlerAttribute(SerialPort.prototype, 'connect');
    handlerAttribute(SerialPort.prototype, 'disconnect');

    function portFor(info) {
        var port = ports.get(info.id);
        if (!port) {
            port = new SerialPort(info);
            ports.set(info.id, port);
        }
        return port;
    }

    class Serial extends EventTarget {
        getPorts() {
            return call('getPorts').then(function (list) {
                return (list || []).map(portFor);
            });
        }

        requestPort(options) {
            var filters;
            if (options !== undefined && (options === null || typeof options !== 'object')) {
                return Promise.reject(new TypeError('options must be a SerialPortRequestOptions'));
            }
            filters = options && options.filters;
            if (filters !== undefined) {
                try {
                    filters = Array.from(filters, function (f) {
                        var copy = {};
                        if (!f || typeof f !== 'object') {
                            throw new TypeError('a filter must be a dictionary');
                        }
                        if (f.usbVendorId !== undefined) {
                            copy.usbVendorId = whole(f.usbVendorId, 'usbVendorId', 65535);
                        }
                        if (f.usbProductId !== undefined) {
                            copy.usbProductId = whole(f.usbProductId, 'usbProductId', 65535);
                        }
                        if (f.bluetoothServiceClassId !== undefined) {
                            copy.bluetoothServiceClassId = String(f.bluetoothServiceClassId);
                        }
                        if (copy.usbProductId !== undefined && copy.usbVendorId === undefined) {
                            throw new TypeError('A filter containing a usbProductId must also specify a usbVendorId.');
                        }
                        if (copy.usbVendorId === undefined && copy.bluetoothServiceClassId === undefined) {
                            throw new TypeError('A filter must provide a property to filter by.');
                        }
                        return copy;
                    });
                } catch (e) {
                    return Promise.reject(e);
                }
            }
            return call('requestPort', {filters: filters || []}).then(portFor);
        }
    }
    handlerAttribute(Serial.prototype, 'connect');
    handlerAttribute(Serial.prototype, 'disconnect');

    serial = new Serial();

    listen.call(doc, 'browser-webserial-reply', function (event) {
        var message, pending, port;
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
                pending.reject(message.error.name === 'TypeError'
                               ? new TypeError(message.error.message)
                               : domError(message.error.name, message.error.message));
            } else {
                pending.resolve(message.result);
            }
            return;
        }
        if (message.event === 'connect') {
            if (ports.has(message.port.id)) {
                ports.get(message.port.id)._setConnected(true);
            } else {
                announce(portFor(message.port), 'connect');
            }
            return;
        }
        port = ports.get(message.port);
        if (!port) {
            return;
        }
        if (message.event === 'data') {
            port._receive(decode(message.data));
        } else if (message.event === 'lost') {
            port._lose(message.message);
        } else if (message.event === 'disconnect') {
            port._setConnected(false);
        } else if (message.event === 'forgotten') {
            port._forgotten();
        }
    });

    [Serial, SerialPort].forEach(function (c) {
        defineProperty(window, c.name, {value: c, writable: true, configurable: true});
    });
    defineProperty(Navigator.prototype, 'serial', {
        get: function () {
            return serial;
        },
        configurable: true, enumerable: true
    });
})();
