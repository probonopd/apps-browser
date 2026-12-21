/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loads Resources/Scriptlets.js into a fresh V8 context per test, with a
 * small fake window, DOM, clock, cookie jar, storage, fetch and XHR. */

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

const SOURCE_PATH = path.join(__dirname, '..', '..', 'Resources', 'Scriptlets.js');
const SOURCE = fs.readFileSync(SOURCE_PATH, 'utf8');

const EXPORTS = [
    'runScriptlets', 'parsePattern', 'parseRegexLiteral', 'makeReplacer',
    'setConstantValue', 'parseJsonPath', 'collectTargets', 'makePruner',
    'parseConditions', 'conditionsMatch', 'fetchRequestInfo', 'cookieValueAllowed',
    'storageValueAllowed', 'lookupScriptlet'
];

/* ---------------------------------------------------------------- */

function makeEnv() {
    const env = {};
    const listenerMap = new WeakMap();

    class FakeEvent {
        constructor(type, init) {
            this.type = type;
            this.defaultPrevented = false;
            Object.assign(this, init || {});
        }
        preventDefault() {
            this.defaultPrevented = true;
        }
    }

    // Methods are generic (listeners kept in a WeakMap) so the library can
    // also call them on the window object, which is not an instance.
    class FakeEventTarget {
        addEventListener(type, fn, options) {
            if (!listenerMap.has(this)) {
                listenerMap.set(this, []);
            }
            const once = typeof options === 'object' && options !== null && options.once === true;
            listenerMap.get(this).push({ type, fn, once });
        }
        removeEventListener(type, fn) {
            const list = listenerMap.get(this) || [];
            const i = list.findIndex((l) => l.type === type && l.fn === fn);
            if (i !== -1) {
                list.splice(i, 1);
            }
        }
        dispatchEvent(event) {
            if (event.target === undefined) {
                event.target = this;
            }
            const list = (listenerMap.get(this) || []).slice();
            for (const l of list) {
                if (l.type !== event.type) {
                    continue;
                }
                if (l.once) {
                    FakeEventTarget.prototype.removeEventListener.call(this, l.type, l.fn);
                }
                if (typeof l.fn === 'function') {
                    l.fn.call(this, event);
                } else {
                    l.fn.handleEvent(event);
                }
            }
            const prop = this['on' + event.type];
            if (typeof prop === 'function') {
                prop.call(this, event);
            }
            return !event.defaultPrevented;
        }
    }
    // Inside the context the library's window is the context's global
    // proxy, not this object, so events for the window go there.
    let contextGlobal = null;
    env.setContextGlobal = (g) => {
        contextGlobal = g;
    };
    const resolve = (target) => (target === env && contextGlobal !== null ? contextGlobal : target);
    env.listenerCount = (target, type) => (listenerMap.get(resolve(target)) || []).filter((l) => l.type === type).length;
    env.fire = (target, type, init) => FakeEventTarget.prototype.dispatchEvent.call(resolve(target), new FakeEvent(type, init));

    /* Clock */
    env.now = 0;
    env.timers = [];
    env.intervals = [];
    let nextTimerId = 1;
    env.setTimeout = function setTimeout(fn, delay) {
        const id = nextTimerId++;
        env.timers.push({ id, fn, delay, due: env.now + (Number(delay) || 0), args: [].slice.call(arguments, 2) });
        return id;
    };
    env.clearTimeout = function clearTimeout(id) {
        env.timers = env.timers.filter((t) => t.id !== id);
    };
    env.setInterval = function setInterval(fn, delay) {
        const id = nextTimerId++;
        env.intervals.push({ id, fn, delay });
        return id;
    };
    env.clearInterval = function clearInterval(id) {
        env.intervals = env.intervals.filter((t) => t.id !== id);
    };
    env.advance = (ms) => {
        const end = env.now + ms;
        for (;;) {
            const due = env.timers.filter((t) => t.due <= end).sort((a, b) => a.due - b.due || a.id - b.id);
            if (due.length === 0) {
                break;
            }
            const t = due[0];
            env.timers = env.timers.filter((x) => x !== t);
            env.now = Math.max(env.now, t.due);
            if (typeof t.fn === 'function') {
                t.fn.apply(null, t.args);
            }
        }
        env.now = end;
    };

    /* Mutation observers deliver in a microtask like the real ones. */
    env.observers = new Set();
    class FakeMutationObserver {
        constructor(callback) {
            this.callback = callback;
            this.queue = [];
            this.options = null;
        }
        observe(target, options) {
            this.options = options;
            env.observers.add(this);
        }
        disconnect() {
            env.observers.delete(this);
            this.queue = [];
        }
    }
    function notify(record) {
        for (const o of env.observers) {
            if (record.type === 'attributes') {
                if (!o.options.attributes) {
                    continue;
                }
                if (o.options.attributeFilter && !o.options.attributeFilter.includes(record.attributeName)) {
                    continue;
                }
            }
            o.queue.push(record);
            if (o.queue.length === 1) {
                queueMicrotask(() => {
                    const records = o.queue;
                    o.queue = [];
                    if (env.observers.has(o) && records.length) {
                        o.callback(records, o);
                    }
                });
            }
        }
    }

    /* DOM */
    function parseCompound(text) {
        const m = /^([a-zA-Z][\w-]*|\*)?((?:#[\w-]+|\.[\w-]+|\[[\w-]+(?:="[^"]*")?\])*)$/.exec(text);
        if (!m) {
            throw new SyntaxError('bad selector ' + text);
        }
        const parts = { tag: m[1] && m[1] !== '*' ? m[1].toLowerCase() : null, ids: [], classes: [], attrs: [] };
        const re = /#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]/g;
        let t;
        while ((t = re.exec(m[2])) !== null) {
            if (t[1]) {
                parts.ids.push(t[1]);
            } else if (t[2]) {
                parts.classes.push(t[2]);
            } else {
                parts.attrs.push({ name: t[3], value: t[4] });
            }
        }
        return parts;
    }
    function matchesCompound(el, p) {
        if (el.nodeType !== 1) {
            return false;
        }
        if (p.tag && el.nodeName.toLowerCase() !== p.tag) {
            return false;
        }
        for (const id of p.ids) {
            if (el.getAttribute('id') !== id) {
                return false;
            }
        }
        const classes = (el.getAttribute('class') || '').split(/\s+/);
        for (const c of p.classes) {
            if (!classes.includes(c)) {
                return false;
            }
        }
        for (const a of p.attrs) {
            if (!el.hasAttribute(a.name)) {
                return false;
            }
            if (a.value !== undefined && el.getAttribute(a.name) !== a.value) {
                return false;
            }
        }
        return true;
    }

    // Comma lists of descendant chains like "#cmp .settings".
    function parseSelector(selector) {
        return selector.split(',').map((s) => s.trim().split(/\s+/).map(parseCompound));
    }
    function matchesChain(el, chain) {
        if (!matchesCompound(el, chain[chain.length - 1])) {
            return false;
        }
        let i = chain.length - 2;
        let node = el.parentNode;
        while (i >= 0 && node) {
            if (matchesCompound(node, chain[i])) {
                i -= 1;
            }
            node = node.parentNode;
        }
        return i < 0;
    }

    class FakeNode extends FakeEventTarget {
        constructor(nodeName, nodeType) {
            super();
            this.nodeName = nodeName;
            this.nodeType = nodeType;
            this.childNodes = [];
            this.parentNode = null;
            this.data = '';
            this.attrs = new Map();
            this.clickCount = 0;
        }
        appendChild(child) {
            child.parentNode = this;
            this.childNodes.push(child);
            notify({ type: 'childList', target: this, addedNodes: [child] });
            return child;
        }
        get textContent() {
            if (this.nodeType === 3) {
                return this.data;
            }
            return this.childNodes.map((c) => c.textContent).join('');
        }
        set textContent(value) {
            if (this.nodeType === 3) {
                this.data = String(value);
                return;
            }
            this.childNodes = [];
            if (value !== '') {
                const text = new FakeNode('#text', 3);
                text.data = String(value);
                text.parentNode = this;
                this.childNodes.push(text);
            }
        }
        getAttribute(name) {
            return this.attrs.has(name) ? this.attrs.get(name) : null;
        }
        setAttribute(name, value) {
            this.attrs.set(name, String(value));
            notify({ type: 'attributes', target: this, attributeName: name });
        }
        hasAttribute(name) {
            return this.attrs.has(name);
        }
        removeAttribute(name) {
            if (this.attrs.delete(name)) {
                notify({ type: 'attributes', target: this, attributeName: name });
            }
        }
        get src() {
            return this.getAttribute('src') || '';
        }
        get href() {
            return this.getAttribute('href') || '';
        }
        click() {
            this.clickCount += 1;
            env.clicked.push(this);
        }
        matches(selector) {
            return parseSelector(selector).some((chain) => matchesChain(this, chain));
        }
        querySelectorAll(selector) {
            const chains = parseSelector(selector);
            const out = [];
            const walk = (node) => {
                for (const c of node.childNodes) {
                    if (chains.some((chain) => matchesChain(c, chain))) {
                        out.push(c);
                    }
                    walk(c);
                }
            };
            walk(this);
            return out;
        }
        querySelector(selector) {
            const all = this.querySelectorAll(selector);
            return all.length ? all[0] : null;
        }
    }

    class FakeDocumentPrototypeHolder extends FakeNode {
        // Lives on the prototype like the real Document.prototype.createElement.
        createElement(name) {
            return new FakeNode(name.toUpperCase(), 1);
        }
        createTextNode(text) {
            const n = new FakeNode('#text', 3);
            n.data = String(text);
            return n;
        }
    }
    const document = new FakeDocumentPrototypeHolder('#document', 9);
    document.readyState = 'loading';
    document.visibilityState = 'visible';
    document.currentScript = null;
    const html = document.appendChild(document.createElement('html'));
    document.documentElement = html;
    document.head = html.appendChild(document.createElement('head'));
    document.body = html.appendChild(document.createElement('body'));
    env.clicked = [];
    env.el = (tag, attrs, text) => {
        const e = document.createElement(tag);
        for (const [k, v] of Object.entries(attrs || {})) {
            e.attrs.set(k, v);
        }
        if (text !== undefined) {
            e.appendChild(document.createTextNode(text));
        }
        return e;
    };
    env.domReady = () => {
        document.readyState = 'interactive';
        env.fire(document, 'DOMContentLoaded');
    };
    env.loaded = () => {
        document.readyState = 'complete';
        env.fire(env, 'load');
    };

    /* Cookies */
    env.jar = new Map();
    env.cookieWrites = [];
    Object.defineProperty(document, 'cookie', {
        configurable: true,
        get() {
            return [...env.jar].map(([k, v]) => k + '=' + v).join('; ');
        },
        set(text) {
            env.cookieWrites.push(text);
            const parts = text.split(';').map((s) => s.trim());
            const eq = parts[0].indexOf('=');
            const name = parts[0].slice(0, eq);
            const value = parts[0].slice(eq + 1);
            const expired = parts.some((p) => /^max-age=0$/i.test(p)
                || (/^expires=/i.test(p) && Date.parse(p.slice(8)) < Date.now()));
            if (expired) {
                env.jar.delete(name);
            } else {
                env.jar.set(name, value);
            }
        }
    });

    /* Storage */
    class FakeStorage {
        constructor() {
            this.map = new Map();
        }
        getItem(k) {
            return this.map.has(k) ? this.map.get(k) : null;
        }
        setItem(k, v) {
            this.map.set(String(k), String(v));
        }
        removeItem(k) {
            this.map.delete(k);
        }
    }

    /* fetch */
    class FakeResponse extends Response {
    }
    env.fetchLog = [];
    env.fetchReply = () => ({ body: '{}', status: 200, statusText: 'OK' });
    env.fetch = async function fetch(input, init) {
        const url = typeof input === 'string' ? input : input.url;
        env.fetchLog.push({ url, init });
        const reply = env.fetchReply(url);
        const r = new FakeResponse(reply.body, {
            status: reply.status,
            statusText: reply.statusText,
            headers: reply.headers || { 'content-type': 'application/json' }
        });
        Object.defineProperty(r, 'url', { value: new URL(url, env.location.href).href });
        return r;
    };

    /* XMLHttpRequest */
    env.xhrLog = [];
    env.xhrReply = () => '{"a":1}';
    class FakeXHR extends FakeEventTarget {
        constructor() {
            super();
            this._state = 0;
            this._text = '';
            this.responseType = '';
        }
        open(method, url) {
            this._method = method;
            this._url = url;
            this._state = 1;
        }
        setRequestHeader() {
        }
        send(body) {
            env.xhrLog.push({ method: this._method, url: this._url, body });
            queueMicrotask(() => {
                this._text = env.xhrReply(this._url);
                this._state = 4;
                this.dispatchEvent(new FakeEvent('readystatechange'));
                this.dispatchEvent(new FakeEvent('load'));
            });
        }
        get readyState() {
            return this._state;
        }
        get status() {
            return this._state === 4 ? 200 : 0;
        }
        get responseText() {
            if (this.responseType !== '' && this.responseType !== 'text') {
                throw new Error('InvalidStateError');
            }
            return this._text;
        }
        get response() {
            if (this.responseType === 'json') {
                try {
                    return JSON.parse(this._text);
                } catch (e) {
                    return null;
                }
            }
            return this._text;
        }
    }

    Object.assign(env, {
        document,
        location: {
            href: 'https://www.example.com/page/index.html',
            hostname: 'www.example.com',
            pathname: '/page/index.html'
        },
        localStorage: new FakeStorage(),
        sessionStorage: new FakeStorage(),
        MutationObserver: FakeMutationObserver,
        URL,
        Response: FakeResponse,
        Headers,
        XMLHttpRequest: FakeXHR,
        Event: FakeEvent,
        EventTarget: FakeEventTarget,
        FakeNode
    });
    env.openLog = [];
    env.open = function open(url) {
        env.openLog.push(url);
        return { fakeWindow: true };
    };
    env.evalLog = [];
    env.eval = function eval_(code) {
        env.evalLog.push(code);
        return 'evaluated';
    };
    env.RTCPeerConnection = function RTCPeerConnection() {
        this.real = true;
    };
    return env;
}

/* Returns { env, ctx, lib } with the library's internals in lib. */
function load(env) {
    const theEnv = env || makeEnv();
    const ctx = vm.createContext(theEnv);
    theEnv.window = theEnv;
    const code = '(function () {\n' + SOURCE + '\n;return {'
        + EXPORTS.map((n) => n + ': ' + n).join(', ') + '};\n})()';
    theEnv.setContextGlobal(vm.runInContext('globalThis', ctx));
    const lib = vm.runInContext(code, ctx, { filename: SOURCE_PATH });
    return { env: theEnv, ctx, lib, run: (src) => vm.runInContext(src, ctx) };
}

/* The exact shape Browser injects. */
function inject(calls, env) {
    const theEnv = env || makeEnv();
    const ctx = vm.createContext(theEnv);
    theEnv.window = theEnv;
    theEnv.setContextGlobal(vm.runInContext('globalThis', ctx));
    const code = '(function () { ' + SOURCE + ' ; runScriptlets(' + JSON.stringify(calls) + '); })();';
    vm.runInContext(code, ctx, { filename: SOURCE_PATH });
    return { env: theEnv, ctx, run: (src) => vm.runInContext(src, ctx) };
}

function tick() {
    return new Promise((resolve) => setImmediate(resolve));
}

module.exports = { makeEnv, load, inject, tick, SOURCE };
