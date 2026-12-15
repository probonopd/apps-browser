/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Scriptlets of the content blocker. Browser injects this file at document
 * start into the page's own JS world of each frame of a matching site as
 *     (function () { <this file> ; runScriptlets(CALLS); })();
 * so everything below stays local to that function. CALLS is an array of
 * [name, arg, ...] entries taken from the filter lists.
 *
 * The page runs after us in the same world and may patch built-ins, so the
 * ones used while the page runs are captured here first. */

'use strict';

const win = window;
const doc = win.document;
const loc = win.location;

const defineProperty = Object.defineProperty;
const getOwnPropertyDescriptor = Object.getOwnPropertyDescriptor;
const getPrototypeOf = Object.getPrototypeOf;
const objectKeys = Object.keys;
const objectHasOwn = Object.prototype.hasOwnProperty;
const reflectApply = Reflect.apply;
const isArray = Array.isArray;
const arraySlice = Array.prototype.slice;
const arrayPush = Array.prototype.push;
const arrayJoin = Array.prototype.join;
const arraySplice = Array.prototype.splice;
const arraySort = Array.prototype.sort;
const NativeRegExp = RegExp;
const regexpTest = RegExp.prototype.test;
const regexpExec = RegExp.prototype.exec;
const stringIndexOf = String.prototype.indexOf;
const stringReplace = String.prototype.replace;
const stringSplit = String.prototype.split;
const stringSlice = String.prototype.slice;
const stringToLowerCase = String.prototype.toLowerCase;
const stringToUpperCase = String.prototype.toUpperCase;
const stringTrim = String.prototype.trim;
const NativeString = String;
const NativeNumber = Number;
const NativeError = Error;
const NativeReferenceError = ReferenceError;
const NativeTypeError = TypeError;
const NativeWeakMap = WeakMap;
const weakMapGet = WeakMap.prototype.get;
const weakMapSet = WeakMap.prototype.set;
const weakMapHas = WeakMap.prototype.has;
const NativeMap = Map;
const NativeSet = Set;
const NativePromise = Promise;
const promiseResolve = Promise.resolve.bind(Promise);
const promiseThen = Promise.prototype.then;
const NativeDate = Date;
const dateNow = Date.now;
const mathMin = Math.min;
const mathMax = Math.max;
const mathRandom = Math.random;
const fnToString = Function.prototype.toString;
const FunctionPrototype = Function.prototype;
const jsonParse = JSON.parse;
const jsonStringify = JSON.stringify;
const NativeJSON = JSON;

const nativeSetTimeout = win.setTimeout;
const nativeClearTimeout = win.clearTimeout;
const NativeMutationObserver = win.MutationObserver;
const NativeURL = win.URL;
const NativeResponse = win.Response;
const NativeHeaders = win.Headers;
const NativeXMLHttpRequest = win.XMLHttpRequest;
const NativeEvent = win.Event;
const eventTargetProto = win.EventTarget ? win.EventTarget.prototype : null;
const nativeAddEventListener = eventTargetProto ? eventTargetProto.addEventListener : null;
const nativeDispatchEvent = eventTargetProto ? eventTargetProto.dispatchEvent : null;

/* ------------------------------------------------------------------ */
/* Small helpers                                                       */
/* ------------------------------------------------------------------ */

function noop() {
}

function isObjectLike(value) {
    return value !== null && (typeof value === 'object' || typeof value === 'function');
}

function toStr(value) {
    return value === undefined || value === null ? '' : NativeString(value);
}

function split(text, separator) {
    return reflectApply(stringSplit, text, [separator]);
}

function contains(text, needle) {
    return reflectApply(stringIndexOf, text, [needle]) !== -1;
}

function lower(text) {
    return reflectApply(stringToLowerCase, text, []);
}

function trim(text) {
    return reflectApply(stringTrim, text, []);
}

function push(list, item) {
    reflectApply(arrayPush, list, [item]);
}

function splitList(text) {
    const out = [];
    const parts = split(toStr(text), /\s+/);
    for (let i = 0; i < parts.length; i++) {
        if (parts[i] !== '') {
            push(out, parts[i]);
        }
    }
    return out;
}

function findDescriptor(object, prop) {
    let current = object;
    while (current !== null && current !== undefined) {
        const desc = getOwnPropertyDescriptor(current, prop);
        if (desc !== undefined) {
            return desc;
        }
        current = getPrototypeOf(current);
    }
    return undefined;
}

function addListener(target, type, listener, options) {
    reflectApply(nativeAddEventListener, target, [type, listener, options]);
}

function runWhenReady(fn) {
    if (doc.readyState === 'loading') {
        addListener(doc, 'DOMContentLoaded', fn, { once: true });
    } else {
        fn();
    }
}

function runAfterLoad(fn) {
    if (doc.readyState === 'complete') {
        fn();
    } else {
        addListener(win, 'load', fn, { once: true });
    }
}

function resolveUrl(url) {
    try {
        return new NativeURL(NativeString(url), loc.href).href;
    } catch (e) {
        return NativeString(url);
    }
}

/* Extra arguments come in name/value pairs after the fixed ones, e.g.
 * json-prune-fetch-response's ("propsToMatch", "url:/ads"). */
function parseNamedArgs(args, start) {
    const out = {};
    for (let i = start; i + 1 < args.length; i += 2) {
        out[args[i]] = args[i + 1];
    }
    return out;
}

/* ------------------------------------------------------------------ */
/* Hiding replaced functions                                           */
/* ------------------------------------------------------------------ */

const replacedFunctions = new NativeWeakMap();
let toStringPatched = false;

function originalOf(fn) {
    let current = fn;
    while (reflectApply(weakMapHas, replacedFunctions, [current])) {
        current = reflectApply(weakMapGet, replacedFunctions, [current]);
    }
    return current;
}

function patchToString() {
    if (toStringPatched) {
        return;
    }
    toStringPatched = true;
    const replacement = {
        toString() {
            return reflectApply(fnToString, originalOf(this), arguments);
        }
    }.toString;
    reflectApply(weakMapSet, replacedFunctions, [replacement, fnToString]);
    defineProperty(FunctionPrototype, 'toString', {
        value: replacement,
        writable: true,
        configurable: true,
        enumerable: false
    });
}

/* Makes a replacement look like the function it replaces: same source text,
 * name and length. */
function disguise(replacement, original) {
    if (typeof original !== 'function') {
        return replacement;
    }
    reflectApply(weakMapSet, replacedFunctions, [replacement, original]);
    try {
        defineProperty(replacement, 'name', { value: original.name, configurable: true });
        defineProperty(replacement, 'length', { value: original.length, configurable: true });
    } catch (e) {
        // Purely cosmetic.
    }
    patchToString();
    return replacement;
}

/* ------------------------------------------------------------------ */
/* Patterns                                                            */
/* ------------------------------------------------------------------ */

const regexLiteral = /^\/(.+)\/([dgimsuvy]*)$/;

/* Returns a RegExp for a "/source/flags" argument, null for anything else.
 * An invalid expression throws, so the scriptlet is skipped rather than
 * silently matching the wrong things. */
function parseRegexLiteral(text, keepStateFlags) {
    const m = reflectApply(regexpExec, regexLiteral, [toStr(text)]);
    if (m === null) {
        return null;
    }
    let flags = m[2];
    if (!keepStateFlags) {
        // g and y make test() stateful through lastIndex.
        flags = reflectApply(stringReplace, flags, [/[gy]/g, '']);
    }
    return new NativeRegExp(m[1], flags);
}

/* Pattern argument: literal substring or /regex/flags, "" matches
 * everything, a leading "!" negates. Returns a predicate on strings. */
function parsePattern(pattern) {
    let text = toStr(pattern);
    let negate = false;
    if (text.charAt(0) === '!') {
        negate = true;
        text = reflectApply(stringSlice, text, [1]);
    }
    const re = parseRegexLiteral(text, false);
    let test;
    if (text === '') {
        test = function () {
            return true;
        };
    } else if (re !== null) {
        test = function (subject) {
            return reflectApply(regexpTest, re, [subject]);
        };
    } else {
        test = function (subject) {
            return contains(subject, text);
        };
    }
    return function (subject) {
        const result = test(toStr(subject));
        return negate ? !result : result;
    };
}

/* Replacement for rpnt, rpfr and the like: a literal pattern replaces every
 * occurrence, a regex follows its own flags. */
function makeReplacer(pattern, replacement) {
    const text = toStr(pattern);
    const with_ = toStr(replacement);
    if (text === '') {
        return function (subject) {
            return subject;
        };
    }
    const re = parseRegexLiteral(text, true);
    if (re !== null) {
        return function (subject) {
            re.lastIndex = 0;
            return reflectApply(stringReplace, subject, [re, with_]);
        };
    }
    return function (subject) {
        return reflectApply(arrayJoin, split(subject, text), [with_]);
    };
}

/* ------------------------------------------------------------------ */
/* Property chain traps                                                */
/* ------------------------------------------------------------------ */

/* Several scriptlets may trap the same property, so each trapped leaf keeps
 * a list of hook sets that run like middleware around the original value,
 * and each trapped intermediate link keeps the chains to re-apply to every
 * object the page assigns to it. */
const leafTraps = new NativeWeakMap();
const linkTraps = new NativeWeakMap();

function trapEntry(registry, owner, prop) {
    const map = reflectApply(weakMapGet, registry, [owner]);
    return map === undefined ? undefined : map.get(prop);
}

function setTrapEntry(registry, owner, prop, entry) {
    let map = reflectApply(weakMapGet, registry, [owner]);
    if (map === undefined) {
        map = new NativeMap();
        reflectApply(weakMapSet, registry, [owner, map]);
    }
    map.set(prop, entry);
}

function trapLeaf(owner, prop, hooks) {
    const existing = trapEntry(leafTraps, owner, prop);
    if (existing !== undefined) {
        if (reflectApply(Array.prototype.indexOf, existing.hooks, [hooks]) === -1) {
            push(existing.hooks, hooks);
        }
        return;
    }
    const own = getOwnPropertyDescriptor(owner, prop);
    if (own !== undefined && !own.configurable) {
        return;
    }
    const desc = own !== undefined ? own : findDescriptor(owner, prop);
    const isAccessor = desc !== undefined && (desc.get !== undefined || desc.set !== undefined);
    const originalGet = isAccessor ? desc.get : undefined;
    const originalSet = isAccessor ? desc.set : undefined;
    let value = desc !== undefined && !isAccessor ? desc.value : undefined;
    const entry = { hooks: [hooks] };

    function readOriginal() {
        if (isAccessor) {
            return originalGet !== undefined ? reflectApply(originalGet, owner, []) : undefined;
        }
        return value;
    }
    function writeOriginal(newValue) {
        if (isAccessor) {
            if (originalSet !== undefined) {
                reflectApply(originalSet, owner, [newValue]);
            }
            return;
        }
        value = newValue;
    }
    function runGet(index) {
        if (index >= entry.hooks.length) {
            return readOriginal();
        }
        const hook = entry.hooks[index];
        if (hook.get === undefined) {
            return runGet(index + 1);
        }
        return hook.get(function () {
            return runGet(index + 1);
        });
    }
    function runSet(index, newValue) {
        if (index >= entry.hooks.length) {
            writeOriginal(newValue);
            return;
        }
        const hook = entry.hooks[index];
        if (hook.set === undefined) {
            runSet(index + 1, newValue);
            return;
        }
        hook.set(newValue, function (v) {
            runSet(index + 1, v);
        });
    }

    // Not configurable, so the page can neither delete nor redefine it.
    defineProperty(owner, prop, {
        configurable: false,
        enumerable: desc !== undefined ? !!desc.enumerable : true,
        get: function () {
            return runGet(0);
        },
        set: function (newValue) {
            runSet(0, newValue);
        }
    });
    setTrapEntry(leafTraps, owner, prop, entry);
}

function applyTrap(owner, rest, hooks) {
    try {
        trapChain(owner, rest, hooks);
    } catch (e) {
        // A frozen or exotic object the page assigned: nothing to trap.
    }
}

function trapChain(owner, chain, hooks) {
    const dot = reflectApply(stringIndexOf, chain, ['.']);
    if (dot === -1) {
        trapLeaf(owner, chain, hooks);
        return;
    }
    const prop = reflectApply(stringSlice, chain, [0, dot]);
    const rest = reflectApply(stringSlice, chain, [dot + 1]);
    const existing = trapEntry(linkTraps, owner, prop);
    if (existing !== undefined) {
        let known = false;
        for (let i = 0; i < existing.subscribers.length; i++) {
            if (existing.subscribers[i].hooks === hooks && existing.subscribers[i].rest === rest) {
                known = true;
            }
        }
        if (!known) {
            push(existing.subscribers, { rest: rest, hooks: hooks });
        }
        if (isObjectLike(existing.value)) {
            applyTrap(existing.value, rest, hooks);
        }
        return;
    }
    const own = getOwnPropertyDescriptor(owner, prop);
    const inherited = own === undefined && prop in owner;
    const fixed = own !== undefined && (own.get !== undefined || own.set !== undefined || !own.configurable);
    if (inherited || fixed) {
        // Built-ins such as window.document: their value cannot change, so
        // only the current object needs the trap.
        const current = owner[prop];
        if (isObjectLike(current)) {
            trapChain(current, rest, hooks);
        }
        return;
    }
    const entry = {
        value: own !== undefined ? own.value : undefined,
        subscribers: [{ rest: rest, hooks: hooks }]
    };
    // Stays configurable: page code often defines its namespaces itself.
    defineProperty(owner, prop, {
        configurable: true,
        enumerable: own !== undefined ? !!own.enumerable : true,
        get: function () {
            return entry.value;
        },
        set: function (newValue) {
            entry.value = newValue;
            if (isObjectLike(newValue)) {
                for (let i = 0; i < entry.subscribers.length; i++) {
                    applyTrap(newValue, entry.subscribers[i].rest, entry.subscribers[i].hooks);
                }
            }
        }
    });
    setTrapEntry(linkTraps, owner, prop, entry);
    if (isObjectLike(entry.value)) {
        trapChain(entry.value, rest, hooks);
    }
}

/* ------------------------------------------------------------------ */
/* Aborting scripts                                                    */
/* ------------------------------------------------------------------ */

const abortMessage = 'Script aborted ' + reflectApply(stringSlice, NativeString(mathRandom()), [2, 10]);
let abortErrorsHidden = false;

function abortScript() {
    if (!abortErrorsHidden) {
        abortErrorsHidden = true;
        // Keeps our own aborts out of the console and the page's error
        // reporting.
        addListener(win, 'error', function (event) {
            const message = event.error ? event.error.message : event.message;
            if (typeof message === 'string' && contains(message, abortMessage)) {
                event.preventDefault();
            }
        }, true);
    }
    throw new NativeReferenceError(abortMessage);
}

const currentScriptDescriptor = doc ? findDescriptor(doc, 'currentScript') : undefined;

function currentScript() {
    if (currentScriptDescriptor !== undefined && currentScriptDescriptor.get !== undefined) {
        return reflectApply(currentScriptDescriptor.get, doc, []);
    }
    return doc.currentScript;
}

/* ------------------------------------------------------------------ */
/* set-constant                                                        */
/* ------------------------------------------------------------------ */

const NO_CONSTANT = {};

function setConstantValue(text) {
    switch (text) {
        case 'undefined':
            return undefined;
        case 'null':
            return null;
        case 'true':
            return true;
        case 'false':
            return false;
        case '':
        case 'emptyStr':
            return '';
        case 'noopFunc':
            return function () {
            };
        case 'trueFunc':
            return function () {
                return true;
            };
        case 'falseFunc':
            return function () {
                return false;
            };
        case 'emptyArr':
            return [];
        case 'emptyObj':
            return {};
        default:
            break;
    }
    if (text === '-1') {
        return -1;
    }
    if (reflectApply(regexpTest, /^\d{1,5}$/, [text])) {
        const n = NativeNumber(text);
        return n <= 32767 ? n : NO_CONSTANT;
    }
    if (text.length >= 2 && text.charAt(0) === '\'' && text.charAt(text.length - 1) === '\'') {
        return reflectApply(stringSlice, text, [1, -1]);
    }
    return NO_CONSTANT;
}

function setConstant(chain, valueText) {
    if (!chain || valueText === undefined) {
        return;
    }
    const value = setConstantValue(valueText);
    if (value === NO_CONSTANT) {
        return;
    }
    trapChain(win, chain, {
        get: function () {
            return value;
        },
        set: noop
    });
}

/* ------------------------------------------------------------------ */
/* abort-on-property-read/write, abort-current-script, aost            */
/* ------------------------------------------------------------------ */

function abortOnPropertyRead(chain) {
    if (!chain) {
        return;
    }
    trapChain(win, chain, {
        get: function () {
            return abortScript();
        }
    });
}

function abortOnPropertyWrite(chain) {
    if (!chain) {
        return;
    }
    trapChain(win, chain, {
        set: function () {
            abortScript();
        }
    });
}

function abortCurrentScript(chain, needle) {
    if (!chain) {
        return;
    }
    const match = parsePattern(needle);
    function check() {
        const script = currentScript();
        if (!script) {
            return;
        }
        const src = toStr(script.src);
        if (match(src !== '' ? src : toStr(script.textContent))) {
            abortScript();
        }
    }
    trapChain(win, chain, {
        get: function (next) {
            check();
            return next();
        },
        set: function (value, next) {
            check();
            next(value);
        }
    });
}

function abortOnStackTrace(chain, needle) {
    if (!chain) {
        return;
    }
    const match = parsePattern(needle);
    function check() {
        if (match(toStr(new NativeError().stack))) {
            abortScript();
        }
    }
    trapChain(win, chain, {
        get: function (next) {
            check();
            return next();
        },
        set: function (value, next) {
            check();
            next(value);
        }
    });
}

/* ------------------------------------------------------------------ */
/* Timers                                                              */
/* ------------------------------------------------------------------ */

function makeDelayMatcher(spec) {
    let text = toStr(spec);
    if (text === '' || text === '*') {
        return function () {
            return true;
        };
    }
    let negate = false;
    if (text.charAt(0) === '!') {
        negate = true;
        text = reflectApply(stringSlice, text, [1]);
    }
    const wanted = NativeNumber(text);
    return function (delay) {
        const actual = delay === undefined ? 0 : NativeNumber(delay);
        return negate ? actual !== wanted : actual === wanted;
    };
}

/* decide(callback, delay) returns "block", a new delay, or undefined. */
function wrapTimer(name, decide) {
    const original = win[name];
    if (typeof original !== 'function') {
        return;
    }
    win[name] = disguise(function (callback, delay) {
        let verdict;
        try {
            verdict = decide(callback, delay);
        } catch (e) {
            verdict = undefined;
        }
        if (verdict === 'block') {
            // The page still gets a real timer id to clear later.
            return reflectApply(nativeSetTimeout, win, [noop, 0]);
        }
        const args = reflectApply(arraySlice, arguments, []);
        if (typeof verdict === 'number') {
            args[1] = verdict;
        }
        return reflectApply(original, this, args);
    }, original);
}

function noTimerIf(name) {
    return function (needle, delay) {
        const match = parsePattern(needle);
        const delayMatches = makeDelayMatcher(delay);
        wrapTimer(name, function (callback, actualDelay) {
            if (match(NativeString(callback)) && delayMatches(actualDelay)) {
                return 'block';
            }
            return undefined;
        });
    };
}

function adjustTimer(name) {
    return function (needle, delay, boost) {
        const match = parsePattern(needle);
        const delayMatches = makeDelayMatcher(toStr(delay) === '' ? '1000' : delay);
        let factor = parseFloat(toStr(boost));
        if (!(factor > 0)) {
            factor = 0.05;
        }
        factor = mathMin(mathMax(factor, 0.001), 50);
        wrapTimer(name, function (callback, actualDelay) {
            if (match(NativeString(callback)) && delayMatches(actualDelay)) {
                return (actualDelay === undefined ? 0 : NativeNumber(actualDelay)) * factor;
            }
            return undefined;
        });
    };
}

/* ------------------------------------------------------------------ */
/* addEventListener-defuser                                            */
/* ------------------------------------------------------------------ */

function handlerSource(handler) {
    if (typeof handler === 'function') {
        return NativeString(handler);
    }
    if (isObjectLike(handler) && typeof handler.handleEvent === 'function') {
        return NativeString(handler.handleEvent);
    }
    return toStr(handler);
}

function addEventListenerDefuser(type, needle) {
    if (eventTargetProto === null) {
        return;
    }
    const typeMatches = parsePattern(type);
    const handlerMatches = parsePattern(needle);
    const original = eventTargetProto.addEventListener;
    eventTargetProto.addEventListener = disguise(function (eventType, handler) {
        let blocked = false;
        try {
            blocked = typeMatches(toStr(eventType)) && handlerMatches(handlerSource(handler));
        } catch (e) {
            blocked = false;
        }
        if (blocked) {
            return undefined;
        }
        return reflectApply(original, this, arguments);
    }, original);
}

/* ------------------------------------------------------------------ */
/* Request conditions (no-fetch-if, no-xhr-if, ...)                    */
/* ------------------------------------------------------------------ */

const requestKeys = ['url', 'method', 'body', 'mode', 'headers', 'credentials', 'cache',
    'redirect', 'referrer', 'referrerPolicy', 'integrity', 'keepalive', 'priority'];

function parseConditions(text) {
    const out = [];
    const tokens = splitList(text);
    for (let i = 0; i < tokens.length; i++) {
        let key = 'url';
        let value = tokens[i];
        const m = reflectApply(regexpExec, /^([A-Za-z]+):(.*)$/, [value]);
        if (m !== null && reflectApply(Array.prototype.indexOf, requestKeys, [m[1]]) !== -1) {
            key = m[1];
            value = m[2];
        }
        push(out, { key: key, match: parsePattern(value) });
    }
    return out;
}

function conditionsMatch(conditions, info) {
    for (let i = 0; i < conditions.length; i++) {
        if (!conditions[i].match(toStr(info[conditions[i].key]))) {
            return false;
        }
    }
    return true;
}

function headersToString(headers) {
    if (!isObjectLike(headers)) {
        return '';
    }
    const parts = [];
    if (isArray(headers)) {
        for (let i = 0; i < headers.length; i++) {
            push(parts, toStr(headers[i][0]) + ': ' + toStr(headers[i][1]));
        }
    } else if (typeof headers.forEach === 'function') {
        headers.forEach(function (value, name) {
            push(parts, toStr(name) + ': ' + toStr(value));
        });
    } else {
        const keys = objectKeys(headers);
        for (let i = 0; i < keys.length; i++) {
            push(parts, keys[i] + ': ' + toStr(headers[keys[i]]));
        }
    }
    return reflectApply(arrayJoin, parts, ['\n']);
}

function fetchRequestInfo(args) {
    const input = args[0];
    const init = args[1];
    const info = { url: '', method: 'GET' };
    // A Request carries its own url; a URL object only has href.
    if (isObjectLike(input) && typeof input.url === 'string') {
        for (let i = 0; i < requestKeys.length; i++) {
            const key = requestKeys[i];
            if (key !== 'body' && input[key] !== undefined) {
                info[key] = input[key];
            }
        }
    } else {
        info.url = toStr(input);
    }
    if (isObjectLike(init)) {
        for (let i = 0; i < requestKeys.length; i++) {
            const key = requestKeys[i];
            if (key !== 'url' && init[key] !== undefined) {
                info[key] = init[key];
            }
        }
    }
    info.url = resolveUrl(info.url);
    info.method = reflectApply(stringToUpperCase, toStr(info.method), []);
    info.headers = headersToString(info.headers);
    info.body = typeof info.body === 'string' ? info.body : toStr(info.body);
    return info;
}

/* ------------------------------------------------------------------ */
/* fetch                                                               */
/* ------------------------------------------------------------------ */

const nullBodyStatuses = [101, 103, 204, 205, 304];

function copyResponseIdentity(from, to) {
    defineProperty(to, 'url', { value: from.url, configurable: true });
    defineProperty(to, 'type', { value: from.type, configurable: true });
    defineProperty(to, 'redirected', { value: from.redirected, configurable: true });
}

function rebuildResponse(original, body) {
    let headers = original.headers;
    if (typeof NativeHeaders === 'function') {
        headers = new NativeHeaders(original.headers);
        // The body length changed.
        headers.delete('content-length');
    }
    const response = new NativeResponse(body, {
        status: original.status,
        statusText: original.statusText,
        headers: headers
    });
    copyResponseIdentity(original, response);
    return response;
}

function makeEmptyResponse(url) {
    const response = new NativeResponse('', { status: 200, statusText: 'OK' });
    defineProperty(response, 'url', { value: url, configurable: true });
    defineProperty(response, 'type', { value: 'basic', configurable: true });
    defineProperty(response, 'redirected', { value: false, configurable: true });
    return response;
}

function wrapFetch(intercept) {
    const original = win.fetch;
    if (typeof original !== 'function') {
        return;
    }
    win.fetch = disguise(function () {
        let info = null;
        try {
            info = fetchRequestInfo(arguments);
        } catch (e) {
            info = null;
        }
        const self = this;
        const args = arguments;
        return intercept(info, function () {
            return reflectApply(original, self, args);
        });
    }, original);
}

/* transform(text, info) returns the new body text, or undefined to keep the
 * original response untouched. */
function transformFetchResponses(matches, transform) {
    wrapFetch(function (info, proceed) {
        const pending = proceed();
        if (info === null || !matches(info)) {
            return pending;
        }
        return reflectApply(promiseThen, pending, [function (response) {
            if (response.type === 'opaque' || response.type === 'opaqueredirect'
                || reflectApply(Array.prototype.indexOf, nullBodyStatuses, [response.status]) !== -1) {
                return response;
            }
            let copy;
            try {
                copy = response.clone();
            } catch (e) {
                return response;
            }
            return reflectApply(promiseThen, copy.text(), [function (text) {
                let body;
                try {
                    body = transform(text, info);
                } catch (e) {
                    body = undefined;
                }
                if (body === undefined || body === text) {
                    return response;
                }
                return rebuildResponse(response, body);
            }, function () {
                return response;
            }]);
        }]);
    });
}

function noFetchIf(conditionText) {
    const conditions = parseConditions(conditionText);
    wrapFetch(function (info, proceed) {
        if (info !== null && conditionsMatch(conditions, info)) {
            return promiseResolve(makeEmptyResponse(info.url));
        }
        return proceed();
    });
}

/* ------------------------------------------------------------------ */
/* XMLHttpRequest                                                      */
/* ------------------------------------------------------------------ */

const xhrRequests = new NativeWeakMap();
let xhrOpenHooked = false;
const xhrOverriddenProps = ['readyState', 'status', 'statusText', 'responseText', 'response',
    'responseURL', 'responseXML'];

function xhrProto() {
    if (typeof NativeXMLHttpRequest !== 'function') {
        throw new NativeTypeError('no XMLHttpRequest');
    }
    return NativeXMLHttpRequest.prototype;
}

function hookXhrOpen() {
    if (xhrOpenHooked) {
        return;
    }
    xhrOpenHooked = true;
    const proto = xhrProto();
    const originalOpen = proto.open;
    proto.open = disguise(function (method, url) {
        try {
            reflectApply(weakMapSet, xhrRequests, [this, {
                method: reflectApply(stringToUpperCase, toStr(method), []),
                url: resolveUrl(url),
                headers: '',
                body: ''
            }]);
            // A reused object must not keep the overrides of its last request.
            for (let i = 0; i < xhrOverriddenProps.length; i++) {
                if (reflectApply(objectHasOwn, this, [xhrOverriddenProps[i]])) {
                    delete this[xhrOverriddenProps[i]];
                }
            }
        } catch (e) {
            // Never stand in the way of the request itself.
        }
        return reflectApply(originalOpen, this, arguments);
    }, originalOpen);
    const originalSetHeader = proto.setRequestHeader;
    if (typeof originalSetHeader === 'function') {
        proto.setRequestHeader = disguise(function (name, value) {
            const info = reflectApply(weakMapGet, xhrRequests, [this]);
            if (info !== undefined) {
                info.headers += (info.headers === '' ? '' : '\n') + toStr(name) + ': ' + toStr(value);
            }
            return reflectApply(originalSetHeader, this, arguments);
        }, originalSetHeader);
    }
}

/* intercept(xhr, info, proceed) decides what send does. */
function wrapXhrSend(intercept) {
    hookXhrOpen();
    const proto = xhrProto();
    const originalSend = proto.send;
    proto.send = disguise(function (body) {
        const info = reflectApply(weakMapGet, xhrRequests, [this]);
        const self = this;
        const args = arguments;
        function proceed() {
            return reflectApply(originalSend, self, args);
        }
        if (info === undefined) {
            return proceed();
        }
        info.body = typeof body === 'string' ? body : toStr(body);
        return intercept(this, info, proceed);
    }, originalSend);
}

function emptyXhrResponse(type) {
    switch (type) {
        case '':
        case 'text':
            return '';
        case 'arraybuffer':
            return new ArrayBuffer(0);
        case 'blob':
            return typeof win.Blob === 'function' ? new win.Blob([]) : null;
        default:
            return null;
    }
}

function fireEvent(target, type) {
    const event = new NativeEvent(type);
    reflectApply(nativeDispatchEvent, target, [event]);
}

function completeXhrEmpty(xhr, info) {
    const type = xhr.responseType;
    const values = {
        readyState: 4,
        status: 200,
        statusText: 'OK',
        responseURL: info.url,
        responseText: '',
        response: emptyXhrResponse(type),
        responseXML: null
    };
    // Asynchronous like a real network reply.
    reflectApply(nativeSetTimeout, win, [function () {
        const keys = objectKeys(values);
        for (let i = 0; i < keys.length; i++) {
            defineProperty(xhr, keys[i], { value: values[keys[i]], configurable: true, enumerable: true });
        }
        fireEvent(xhr, 'readystatechange');
        fireEvent(xhr, 'load');
        fireEvent(xhr, 'loadend');
    }, 1]);
}

function noXhrIf(conditionText) {
    const conditions = parseConditions(conditionText);
    wrapXhrSend(function (xhr, info, proceed) {
        if (conditionsMatch(conditions, info)) {
            completeXhrEmpty(xhr, info);
            return undefined;
        }
        return proceed();
    });
}

/* transformText(text) returns the new text or undefined; transformObject(obj)
 * returns the object to hand out for responseType "json". */
function overrideXhrResponse(xhr, transformText, transformObject) {
    const textDesc = findDescriptor(xhr, 'responseText');
    const responseDesc = findDescriptor(xhr, 'response');
    const cache = { haveText: false, textIn: undefined, textOut: undefined,
        haveObject: false, objectIn: undefined, objectOut: undefined };

    function readPrevious(desc) {
        if (desc === undefined) {
            return undefined;
        }
        return desc.get !== undefined ? reflectApply(desc.get, xhr, []) : desc.value;
    }
    function transformed(text) {
        if (cache.haveText && cache.textIn === text) {
            return cache.textOut;
        }
        let out;
        try {
            out = transformText(text);
        } catch (e) {
            out = undefined;
        }
        cache.haveText = true;
        cache.textIn = text;
        cache.textOut = out === undefined ? text : out;
        return cache.textOut;
    }
    defineProperty(xhr, 'responseText', {
        configurable: true,
        enumerable: true,
        get: function () {
            const text = readPrevious(textDesc);
            if (xhr.readyState !== 4 || typeof text !== 'string') {
                return text;
            }
            return transformed(text);
        }
    });
    defineProperty(xhr, 'response', {
        configurable: true,
        enumerable: true,
        get: function () {
            const value = readPrevious(responseDesc);
            if (xhr.readyState !== 4) {
                return value;
            }
            const type = xhr.responseType;
            if ((type === '' || type === 'text') && typeof value === 'string') {
                return transformed(value);
            }
            if (type === 'json' && isObjectLike(value)) {
                if (!cache.haveObject || cache.objectIn !== value) {
                    cache.haveObject = true;
                    cache.objectIn = value;
                    try {
                        cache.objectOut = transformObject(value);
                    } catch (e) {
                        cache.objectOut = value;
                    }
                }
                return cache.objectOut;
            }
            return value;
        }
    });
}

function transformXhrResponses(matches, transformText, transformObject) {
    wrapXhrSend(function (xhr, info, proceed) {
        if (matches(info)) {
            overrideXhrResponse(xhr, transformText, transformObject);
        }
        return proceed();
    });
}

/* ------------------------------------------------------------------ */
/* json-prune                                                          */
/* ------------------------------------------------------------------ */

/* "a.b", "a.[].b", "a.*.b", "..b" (b at any depth), "a..b". */
function parseJsonPath(path) {
    const segments = [];
    const chunks = split(toStr(path), '..');
    for (let i = 0; i < chunks.length; i++) {
        if (chunks[i] === '') {
            continue;
        }
        const keys = split(chunks[i], '.');
        for (let j = 0; j < keys.length; j++) {
            push(segments, { key: keys[j], deep: i > 0 && j === 0 });
        }
    }
    return segments;
}

const indexPattern = /^\d+$/;

function matchingKeys(node, key) {
    if (key === '[]') {
        if (!isArray(node)) {
            return [];
        }
        const indices = [];
        for (let i = 0; i < node.length; i++) {
            push(indices, NativeString(i));
        }
        return indices;
    }
    if (key === '*') {
        return objectKeys(node);
    }
    return reflectApply(objectHasOwn, node, [key]) ? [key] : [];
}

function visitDeep(root, visit) {
    const seen = new NativeSet();
    function walk(node) {
        if (!isObjectLike(node) || seen.has(node)) {
            return;
        }
        seen.add(node);
        visit(node);
        const keys = objectKeys(node);
        for (let i = 0; i < keys.length; i++) {
            walk(node[keys[i]]);
        }
    }
    walk(root);
}

/* Returns [owner, key] pairs the path resolves to. */
function collectTargets(root, segments) {
    const out = [];
    function descend(owner, index) {
        const segment = segments[index];
        const last = index === segments.length - 1;
        const keys = matchingKeys(owner, segment.key);
        for (let i = 0; i < keys.length; i++) {
            if (last) {
                push(out, [owner, keys[i]]);
            } else {
                step(owner[keys[i]], index + 1);
            }
        }
    }
    function step(node, index) {
        if (!isObjectLike(node)) {
            return;
        }
        if (segments[index].deep) {
            visitDeep(node, function (owner) {
                descend(owner, index);
            });
        } else {
            descend(node, index);
        }
    }
    if (segments.length > 0) {
        step(root, 0);
    }
    return out;
}

function deleteTargets(targets) {
    // Array elements are spliced from the highest index down so the other
    // indices stay valid and no holes are left behind.
    const arrays = new NativeMap();
    let count = 0;
    for (let i = 0; i < targets.length; i++) {
        const owner = targets[i][0];
        const key = targets[i][1];
        if (isArray(owner) && reflectApply(regexpTest, indexPattern, [key])) {
            let list = arrays.get(owner);
            if (list === undefined) {
                list = [];
                arrays.set(owner, list);
            }
            const index = NativeNumber(key);
            if (reflectApply(Array.prototype.indexOf, list, [index]) === -1) {
                push(list, index);
            }
            continue;
        }
        try {
            if (reflectApply(objectHasOwn, owner, [key]) && delete owner[key]) {
                count += 1;
            }
        } catch (e) {
            // Non-configurable property: leave it.
        }
    }
    arrays.forEach(function (indices, array) {
        reflectApply(arraySort, indices, [function (a, b) {
            return b - a;
        }]);
        for (let i = 0; i < indices.length; i++) {
            if (indices[i] < array.length) {
                reflectApply(arraySplice, array, [indices[i], 1]);
                count += 1;
            }
        }
    });
    return count;
}

/* Returns a function that prunes an object in place and says whether it
 * removed anything. */
function makePruner(prunePaths, requiredPaths) {
    const prune = [];
    const required = [];
    const pruneList = splitList(prunePaths);
    const requiredList = splitList(requiredPaths);
    for (let i = 0; i < pruneList.length; i++) {
        push(prune, parseJsonPath(pruneList[i]));
    }
    for (let i = 0; i < requiredList.length; i++) {
        push(required, parseJsonPath(requiredList[i]));
    }
    return function (object) {
        if (!isObjectLike(object) || prune.length === 0) {
            return false;
        }
        for (let i = 0; i < required.length; i++) {
            if (collectTargets(object, required[i]).length === 0) {
                return false;
            }
        }
        const targets = [];
        for (let i = 0; i < prune.length; i++) {
            const found = collectTargets(object, prune[i]);
            for (let j = 0; j < found.length; j++) {
                push(targets, found[j]);
            }
        }
        return deleteTargets(targets) > 0;
    };
}

function jsonPrune(prunePaths, requiredPaths) {
    const prune = makePruner(prunePaths, requiredPaths);
    const originalParse = NativeJSON.parse;
    NativeJSON.parse = disguise(function () {
        const result = reflectApply(originalParse, this, arguments);
        try {
            prune(result);
        } catch (e) {
            // Hand out the parsed value as is.
        }
        return result;
    }, originalParse);
    if (typeof NativeResponse === 'function') {
        const proto = NativeResponse.prototype;
        const originalJson = proto.json;
        proto.json = disguise(function () {
            return reflectApply(promiseThen, reflectApply(originalJson, this, arguments), [function (result) {
                try {
                    prune(result);
                } catch (e) {
                    // Hand out the parsed value as is.
                }
                return result;
            }]);
        }, originalJson);
    }
}

function pruneJsonText(prune) {
    return function (text) {
        let object;
        try {
            object = jsonParse(text);
        } catch (e) {
            return undefined;
        }
        return prune(object) ? jsonStringify(object) : undefined;
    };
}

function jsonPruneFetchResponse(prunePaths, requiredPaths) {
    const prune = makePruner(prunePaths, requiredPaths);
    const named = parseNamedArgs(arguments, 2);
    const conditions = parseConditions(named.propsToMatch);
    transformFetchResponses(function (info) {
        return conditionsMatch(conditions, info);
    }, pruneJsonText(prune));
}

function jsonPruneXhrResponse(prunePaths, requiredPaths) {
    const prune = makePruner(prunePaths, requiredPaths);
    const named = parseNamedArgs(arguments, 2);
    const conditions = parseConditions(named.propsToMatch);
    transformXhrResponses(function (info) {
        return conditionsMatch(conditions, info);
    }, pruneJsonText(prune), function (object) {
        prune(object);
        return object;
    });
}

/* ------------------------------------------------------------------ */
/* Response replacing                                                  */
/* ------------------------------------------------------------------ */

function trustedReplaceFetchResponse(pattern, replacement, urlPattern) {
    if (toStr(pattern) === '') {
        return;
    }
    const replace = makeReplacer(pattern, replacement);
    const conditions = parseConditions(urlPattern);
    transformFetchResponses(function (info) {
        return conditionsMatch(conditions, info);
    }, function (text) {
        return replace(text);
    });
}

function trustedReplaceXhrResponse(pattern, replacement, urlPattern) {
    if (toStr(pattern) === '') {
        return;
    }
    const replace = makeReplacer(pattern, replacement);
    const conditions = parseConditions(urlPattern);
    transformXhrResponses(function (info) {
        return conditionsMatch(conditions, info);
    }, function (text) {
        return replace(text);
    }, function (object) {
        const before = jsonStringify(object);
        const after = replace(before);
        if (after === before) {
            return object;
        }
        try {
            return jsonParse(after);
        } catch (e) {
            return object;
        }
    });
}

/* ------------------------------------------------------------------ */
/* Node text                                                           */
/* ------------------------------------------------------------------ */

function nodeNameOf(node) {
    return node && typeof node.nodeName === 'string' ? lower(node.nodeName) : '';
}

function forEachDescendant(node, visit) {
    const children = node.childNodes;
    if (!children) {
        return;
    }
    for (let i = 0; i < children.length; i++) {
        visit(children[i]);
        forEachDescendant(children[i], visit);
    }
}

/* Calls handler(node) for every node named nodeName as it is added, and for
 * those present once the DOM is ready. Text added to an already inserted
 * element (the parser does that for long scripts) is handled through the
 * element. */
function watchNodes(nodeName, handler) {
    const name = lower(toStr(nodeName));
    if (name === '') {
        return;
    }
    function consider(node) {
        if (nodeNameOf(node) === name) {
            handler(node);
        } else if (node.nodeType === 3 && nodeNameOf(node.parentNode) === name) {
            handler(node.parentNode);
        }
    }
    function considerTree(node) {
        consider(node);
        forEachDescendant(node, consider);
    }
    const observer = new NativeMutationObserver(function (records) {
        for (let i = 0; i < records.length; i++) {
            const added = records[i].addedNodes;
            for (let j = 0; j < added.length; j++) {
                considerTree(added[j]);
            }
        }
    });
    observer.observe(doc, { childList: true, subtree: true });
    runWhenReady(function () {
        forEachDescendant(doc, consider);
    });
}

function removeNodeText(nodeName, condition) {
    const match = parsePattern(condition);
    watchNodes(nodeName, function (node) {
        const text = toStr(node.textContent);
        if (text !== '' && match(text)) {
            node.textContent = '';
        }
    });
}

function replaceNodeText(nodeName, pattern, replacement) {
    if (toStr(pattern) === '') {
        return;
    }
    const replace = makeReplacer(pattern, replacement);
    const named = parseNamedArgs(arguments, 3);
    const condition = parsePattern(named.condition);
    watchNodes(nodeName, function (node) {
        const text = toStr(node.textContent);
        if (text === '' || !condition(text)) {
            return;
        }
        const replaced = replace(text);
        if (replaced !== text) {
            node.textContent = replaced;
        }
    });
}

/* ------------------------------------------------------------------ */
/* remove-attr                                                         */
/* ------------------------------------------------------------------ */

const REMOVE_ATTR_GRACE_MS = 3000;

function removeAttr(attrText, selector) {
    // "|" is accepted as well since filter lists commonly use it.
    const parts = split(toStr(attrText), /[\s|]+/);
    const attrs = [];
    for (let i = 0; i < parts.length; i++) {
        if (parts[i] !== '') {
            push(attrs, parts[i]);
        }
    }
    if (attrs.length === 0) {
        return;
    }
    let query = toStr(selector);
    if (query === '') {
        const each = [];
        for (let i = 0; i < attrs.length; i++) {
            push(each, '[' + attrs[i] + ']');
        }
        query = reflectApply(arrayJoin, each, [',']);
    }
    function sweep() {
        let elements;
        try {
            elements = doc.querySelectorAll(query);
        } catch (e) {
            return;
        }
        for (let i = 0; i < elements.length; i++) {
            for (let j = 0; j < attrs.length; j++) {
                if (elements[i].hasAttribute(attrs[j])) {
                    elements[i].removeAttribute(attrs[j]);
                }
            }
        }
    }
    const observer = new NativeMutationObserver(sweep);
    observer.observe(doc, { childList: true, subtree: true, attributes: true, attributeFilter: attrs });
    sweep();
    runWhenReady(sweep);
    runAfterLoad(function () {
        sweep();
        reflectApply(nativeSetTimeout, win, [function () {
            observer.disconnect();
        }, REMOVE_ATTR_GRACE_MS]);
    });
}

/* ------------------------------------------------------------------ */
/* Cookies                                                             */
/* ------------------------------------------------------------------ */

const cookieDescriptor = doc ? findDescriptor(doc, 'cookie') : undefined;

function readCookies() {
    if (cookieDescriptor !== undefined && cookieDescriptor.get !== undefined) {
        return toStr(reflectApply(cookieDescriptor.get, doc, []));
    }
    return toStr(doc.cookie);
}

function writeCookie(text) {
    if (cookieDescriptor !== undefined && cookieDescriptor.set !== undefined) {
        reflectApply(cookieDescriptor.set, doc, [text]);
        return;
    }
    doc.cookie = text;
}

function cookieList() {
    const out = [];
    const parts = split(readCookies(), ';');
    for (let i = 0; i < parts.length; i++) {
        const part = trim(parts[i]);
        if (part === '') {
            continue;
        }
        const eq = reflectApply(stringIndexOf, part, ['=']);
        push(out, {
            name: eq === -1 ? part : reflectApply(stringSlice, part, [0, eq]),
            value: eq === -1 ? '' : reflectApply(stringSlice, part, [eq + 1])
        });
    }
    return out;
}

function findCookie(name) {
    const list = cookieList();
    for (let i = 0; i < list.length; i++) {
        if (list[i].name === name) {
            return list[i];
        }
    }
    return undefined;
}

const safeCookieValues = ['true', 'false', 'yes', 'no', 'y', 'n', 'on', 'off', 'ok',
    'accept', 'reject', 'allow', 'deny', 'accepted', 'rejected', 'allowed', 'denied',
    '0', '1', '-1'];

/* Returns the value to store, or undefined when the value is refused. */
function cookieValueAllowed(value) {
    const text = toStr(value);
    const key = lower(text);
    if (key === 'empty') {
        return '';
    }
    if (reflectApply(Array.prototype.indexOf, safeCookieValues, [key]) !== -1) {
        return text;
    }
    if (reflectApply(regexpTest, /^\d{1,5}$/, [text]) && NativeNumber(text) <= 32767) {
        return text;
    }
    return undefined;
}

const invalidCookieName = /[\s;=,]|^$/;

function cookiePathAttribute(path) {
    const text = toStr(path);
    if (text === 'none') {
        return '';
    }
    if (text === '' || text === '/') {
        return '; path=/';
    }
    if (text.charAt(0) !== '/' || contains(text, ';')) {
        throw new NativeTypeError('bad cookie path');
    }
    return '; path=' + text;
}

function setCookie(name, value, path) {
    const cookieName = toStr(name);
    if (reflectApply(regexpTest, invalidCookieName, [cookieName])) {
        return;
    }
    const allowed = cookieValueAllowed(value);
    if (allowed === undefined) {
        return;
    }
    if (findCookie(cookieName) !== undefined) {
        return;
    }
    writeCookie(cookieName + '=' + encodeURIComponent(allowed) + cookiePathAttribute(path));
}

function expandTimeTokens(value) {
    const text = toStr(value);
    if (text === '$now$') {
        return NativeString(dateNow());
    }
    if (text === '$currentDate$') {
        return new NativeDate().toUTCString();
    }
    return text;
}

function expirySeconds(text) {
    const value = toStr(text);
    if (value === '') {
        return undefined;
    }
    if (value === '1day') {
        return 86400;
    }
    if (value === '1year') {
        return 31536000;
    }
    const n = NativeNumber(value);
    if (!(n === n) || n <= 0) {
        throw new NativeTypeError('bad cookie expiry');
    }
    return n;
}

function trustedSetCookie(name, value, offsetExpiresSec, path) {
    const cookieName = toStr(name);
    if (reflectApply(regexpTest, invalidCookieName, [cookieName])) {
        return;
    }
    let text = cookieName + '=' + expandTimeTokens(value);
    const seconds = expirySeconds(offsetExpiresSec);
    if (seconds !== undefined) {
        text += '; expires=' + new NativeDate(dateNow() + seconds * 1000).toUTCString();
    }
    writeCookie(text + cookiePathAttribute(path));
}

function expireCookie(name) {
    const host = toStr(loc.hostname);
    const domains = [''];
    if (host !== '') {
        push(domains, host);
        const labels = split(host, '.');
        for (let i = 0; i < labels.length - 1; i++) {
            push(domains, '.' + reflectApply(arrayJoin, reflectApply(arraySlice, labels, [i]), ['.']));
        }
    }
    const paths = ['', '/'];
    for (let i = 0; i < domains.length; i++) {
        for (let j = 0; j < paths.length; j++) {
            let text = name + '=; max-age=0; expires=Thu, 01 Jan 1970 00:00:00 GMT';
            if (paths[j] !== '') {
                text += '; path=' + paths[j];
            }
            if (domains[i] !== '') {
                text += '; domain=' + domains[i];
            }
            writeCookie(text);
        }
    }
}

function removeCookie(needle) {
    const match = parsePattern(needle);
    function sweep() {
        const list = cookieList();
        for (let i = 0; i < list.length; i++) {
            if (match(list[i].name)) {
                expireCookie(list[i].name);
            }
        }
    }
    sweep();
    addListener(doc, 'visibilitychange', function () {
        if (doc.visibilityState === 'hidden') {
            sweep();
        }
    });
    addListener(win, 'pagehide', sweep);
    addListener(win, 'beforeunload', sweep);
}

/* ------------------------------------------------------------------ */
/* Web storage                                                         */
/* ------------------------------------------------------------------ */

const safeStorageValues = ['undefined', 'false', 'true', 'null', 'yes', 'no', 'on', 'off',
    'accept', 'reject', 'accepted', 'rejected'];

function storageValueAllowed(value) {
    const text = toStr(value);
    if (text === '' || text === '\'\'' || text === 'emptyStr') {
        return '';
    }
    if (reflectApply(Array.prototype.indexOf, safeStorageValues, [lower(text)]) !== -1) {
        return text;
    }
    if (reflectApply(regexpTest, /^\d{1,5}$/, [text]) && NativeNumber(text) <= 32767) {
        return text;
    }
    return undefined;
}

function setStorageItem(storageName, trusted) {
    return function (key, value) {
        const itemKey = toStr(key);
        if (itemKey === '') {
            return;
        }
        const storage = win[storageName];
        if (toStr(value) === '$remove$') {
            storage.removeItem(itemKey);
            return;
        }
        const stored = trusted ? expandTimeTokens(value) : storageValueAllowed(value);
        if (stored === undefined) {
            return;
        }
        storage.setItem(itemKey, stored);
    };
}

/* ------------------------------------------------------------------ */
/* trusted-click-element                                               */
/* ------------------------------------------------------------------ */

const CLICK_GIVE_UP_MS = 10000;

/* extraMatch: comma-separated "cookie:name", "cookie:name=value",
 * "localStorage:key" or "localStorage:key=value", each optionally negated
 * with "!"; all must hold for any click to happen. */
function extraMatchHolds(text) {
    const items = split(toStr(text), /\s*,\s*/);
    for (let i = 0; i < items.length; i++) {
        let item = trim(items[i]);
        if (item === '') {
            continue;
        }
        let negate = false;
        if (item.charAt(0) === '!') {
            negate = true;
            item = reflectApply(stringSlice, item, [1]);
        }
        const m = reflectApply(regexpExec, /^(cookie|localStorage):([^=]+)(?:=(.*))?$/, [item]);
        if (m === null) {
            return false;
        }
        let actual;
        if (m[1] === 'cookie') {
            const cookie = findCookie(m[2]);
            actual = cookie === undefined ? null : cookie.value;
        } else {
            actual = win.localStorage.getItem(m[2]);
        }
        let holds = actual !== null;
        if (holds && m[3] !== undefined) {
            holds = actual === m[3];
        }
        if (holds === negate) {
            return false;
        }
    }
    return true;
}

function trustedClickElement(selectors, extraMatch, delay) {
    const list = split(toStr(selectors), ', ');
    const queue = [];
    for (let i = 0; i < list.length; i++) {
        const selector = trim(list[i]);
        if (selector !== '') {
            push(queue, selector);
        }
    }
    if (queue.length === 0) {
        return;
    }
    let pause = parseInt(toStr(delay), 10);
    if (!(pause >= 0)) {
        pause = 1;
    }
    let index = 0;
    let waiting = false;
    let finished = false;
    let observer = null;
    let giveUpTimer = null;

    function finish() {
        finished = true;
        if (observer !== null) {
            observer.disconnect();
        }
        if (giveUpTimer !== null) {
            reflectApply(nativeClearTimeout, win, [giveUpTimer]);
        }
    }
    function advance() {
        if (finished || waiting) {
            return;
        }
        if (index >= queue.length) {
            finish();
            return;
        }
        if (toStr(extraMatch) !== '' && !extraMatchHolds(extraMatch)) {
            return;
        }
        if (doc.querySelector(queue[index]) === null) {
            return;
        }
        waiting = true;
        reflectApply(nativeSetTimeout, win, [function () {
            waiting = false;
            if (finished) {
                return;
            }
            const element = doc.querySelector(queue[index]);
            if (element === null) {
                return;
            }
            index += 1;
            element.click();
            advance();
        }, pause]);
    }
    observer = new NativeMutationObserver(advance);
    observer.observe(doc, { childList: true, subtree: true, attributes: true });
    /* Counted from the end of the page's load, not from its start: on a
       slow computer a page such as YouTube is still loading ten seconds
       in, and its consent dialog only comes after that. */
    runAfterLoad(function () {
        if (!finished) {
            giveUpTimer = reflectApply(nativeSetTimeout, win, [finish, CLICK_GIVE_UP_MS]);
        }
    });
    advance();
    runWhenReady(advance);
}

/* ------------------------------------------------------------------ */
/* window.open, eval, WebRTC                                           */
/* ------------------------------------------------------------------ */

function makeDecoyWindow(url, seconds) {
    const decoy = {
        closed: false,
        opener: win,
        location: { href: url },
        close: function () {
            decoy.closed = true;
        },
        focus: noop,
        blur: noop,
        postMessage: noop
    };
    reflectApply(nativeSetTimeout, win, [function () {
        decoy.closed = true;
    }, seconds * 1000]);
    return decoy;
}

function windowOpenDefuser(pattern, delay, decoy) {
    const match = parsePattern(pattern);
    const original = win.open;
    let seconds = parseFloat(toStr(delay));
    if (!(seconds >= 0)) {
        seconds = 10;
    }
    win.open = disguise(function (url) {
        if (match(toStr(url))) {
            return toStr(decoy) === '' ? null : makeDecoyWindow(toStr(url), seconds);
        }
        return reflectApply(original, this, arguments);
    }, original);
}

function noevalIf(needle) {
    const match = parsePattern(needle);
    const original = win.eval;
    win.eval = disguise(function (code) {
        if (typeof code === 'string' && match(code)) {
            return undefined;
        }
        return reflectApply(original, win, arguments);
    }, original);
}

function makeInertDataChannel() {
    return {
        label: '',
        readyState: 'closed',
        send: noop,
        close: noop,
        addEventListener: noop,
        removeEventListener: noop
    };
}

function nowebrtc() {
    const names = ['RTCPeerConnection', 'webkitRTCPeerConnection'];
    for (let i = 0; i < names.length; i++) {
        const original = win[names[i]];
        if (typeof original !== 'function') {
            continue;
        }
        const Inert = function () {
            if (!(this instanceof Inert)) {
                throw new NativeTypeError('Illegal constructor');
            }
            this.localDescription = null;
            this.remoteDescription = null;
            this.signalingState = 'closed';
            this.iceConnectionState = 'closed';
            this.iceGatheringState = 'complete';
            this.connectionState = 'closed';
        };
        const resolved = function () {
            return promiseResolve(undefined);
        };
        Inert.prototype = {
            constructor: Inert,
            close: noop,
            createDataChannel: makeInertDataChannel,
            createOffer: resolved,
            createAnswer: resolved,
            setLocalDescription: resolved,
            setRemoteDescription: resolved,
            addIceCandidate: resolved,
            getStats: function () {
                return promiseResolve(new NativeMap());
            },
            addTrack: noop,
            removeTrack: noop,
            addStream: noop,
            removeStream: noop,
            getSenders: function () {
                return [];
            },
            getReceivers: function () {
                return [];
            },
            getTransceivers: function () {
                return [];
            },
            getConfiguration: function () {
                return {};
            },
            setConfiguration: noop,
            restartIce: noop,
            addEventListener: noop,
            removeEventListener: noop,
            dispatchEvent: function () {
                return true;
            }
        };
        win[names[i]] = disguise(Inert, original);
    }
}

/* ------------------------------------------------------------------ */
/* href-sanitizer                                                      */
/* ------------------------------------------------------------------ */

function validWebUrl(text) {
    try {
        const url = new NativeURL(text);
        return url.protocol === 'http:' || url.protocol === 'https:' ? url.href : null;
    } catch (e) {
        return null;
    }
}

function hrefSanitizer(selector, source) {
    const query = toStr(selector);
    if (query === '') {
        return;
    }
    const from = toStr(source) === '' ? 'text' : toStr(source);
    function sanitize() {
        const links = doc.querySelectorAll(query);
        for (let i = 0; i < links.length; i++) {
            const link = links[i];
            let candidate = null;
            if (from === 'text') {
                candidate = trim(toStr(link.textContent));
            } else if (from.charAt(0) === '?') {
                try {
                    candidate = new NativeURL(toStr(link.getAttribute('href')), loc.href)
                        .searchParams.get(reflectApply(stringSlice, from, [1]));
                } catch (e) {
                    candidate = null;
                }
            } else if (from.charAt(0) === '[' && from.charAt(from.length - 1) === ']') {
                candidate = link.getAttribute(reflectApply(stringSlice, from, [1, -1]));
            }
            const url = candidate === null ? null : validWebUrl(candidate);
            if (url !== null) {
                link.setAttribute('href', url);
            }
        }
    }
    runWhenReady(sanitize);
}

/* ------------------------------------------------------------------ */
/* Registry                                                            */
/* ------------------------------------------------------------------ */

const scriptlets = new NativeMap();

function register(fn, names) {
    for (let i = 0; i < names.length; i++) {
        scriptlets.set(names[i], fn);
    }
}

register(setConstant, ['set-constant', 'set']);
register(abortOnPropertyRead, ['abort-on-property-read', 'aopr']);
register(abortOnPropertyWrite, ['abort-on-property-write', 'aopw']);
register(abortCurrentScript, ['abort-current-script', 'acs']);
register(abortOnStackTrace, ['abort-on-stack-trace', 'aost']);
register(noTimerIf('setTimeout'), ['no-setTimeout-if', 'nostif']);
register(noTimerIf('setInterval'), ['no-setInterval-if', 'nosiif']);
register(adjustTimer('setTimeout'), ['adjust-setTimeout', 'nano-stb']);
register(adjustTimer('setInterval'), ['adjust-setInterval', 'nano-sib']);
register(addEventListenerDefuser, ['addEventListener-defuser', 'aeld']);
register(noFetchIf, ['no-fetch-if']);
register(noXhrIf, ['no-xhr-if']);
register(jsonPrune, ['json-prune']);
register(jsonPruneFetchResponse, ['json-prune-fetch-response']);
register(jsonPruneXhrResponse, ['json-prune-xhr-response']);
register(trustedReplaceFetchResponse, ['trusted-replace-fetch-response', 'rpfr']);
register(trustedReplaceXhrResponse, ['trusted-replace-xhr-response']);
register(removeNodeText, ['remove-node-text', 'rmnt']);
register(replaceNodeText, ['replace-node-text', 'rpnt']);
register(removeAttr, ['remove-attr', 'ra']);
register(setCookie, ['set-cookie']);
register(trustedSetCookie, ['trusted-set-cookie']);
register(removeCookie, ['remove-cookie']);
register(setStorageItem('localStorage', false), ['set-local-storage-item']);
register(setStorageItem('sessionStorage', false), ['set-session-storage-item']);
register(setStorageItem('localStorage', true), ['trusted-set-local-storage-item']);
register(setStorageItem('sessionStorage', true), ['trusted-set-session-storage-item']);
register(trustedClickElement, ['trusted-click-element']);
register(windowOpenDefuser, ['window.open-defuser', 'nowoif']);
register(noevalIf, ['noeval-if']);
register(nowebrtc, ['nowebrtc']);
register(hrefSanitizer, ['href-sanitizer']);

function lookupScriptlet(name) {
    let key = toStr(name);
    if (key.length > 3 && reflectApply(stringSlice, key, [-3]) === '.js') {
        key = reflectApply(stringSlice, key, [0, -3]);
    }
    const fn = scriptlets.get(key);
    return fn === undefined ? null : fn;
}

function runScriptlets(calls) {
    if (!isArray(calls)) {
        return;
    }
    for (let i = 0; i < calls.length; i++) {
        const call = calls[i];
        if (!isArray(call) || call.length === 0) {
            continue;
        }
        const fn = lookupScriptlet(call[0]);
        if (fn === null) {
            continue;
        }
        const args = [];
        for (let j = 1; j < call.length; j++) {
            push(args, toStr(call[j]));
        }
        try {
            reflectApply(fn, undefined, args);
        } catch (e) {
            // One broken filter must not keep the others from running.
        }
    }
}
