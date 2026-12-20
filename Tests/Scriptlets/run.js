/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Unit tests for Resources/Scriptlets.js. Run: node Tests/Scriptlets/run.js */

'use strict';

const assert = require('assert');
const { makeEnv, load, inject, tick, SOURCE } = require('./harness');

const tests = [];
function test(name, fn) {
    tests.push({ name, fn });
}

// Values from the test context belong to another realm, so compare as JSON.
function sameJson(actual, expected) {
    assert.strictEqual(JSON.stringify(actual), JSON.stringify(expected));
}

function throwsReference(fn) {
    let error = null;
    try {
        fn();
    } catch (e) {
        error = e;
    }
    assert.ok(error !== null, 'expected a throw');
    assert.strictEqual(error.name, 'ReferenceError');
}

/* ---------------------------------------------------------------- */
/* Patterns                                                          */
/* ---------------------------------------------------------------- */

test('pattern: literal substring', () => {
    const { lib } = load();
    const m = lib.parsePattern('adblock');
    assert.ok(m('if (adblock) {}'));
    assert.ok(!m('if (ADBLOCK) {}'));
});

test('pattern: /regex/flags', () => {
    const { lib } = load();
    const m = lib.parsePattern('/ad(s|block)/i');
    assert.ok(m('ADS here'));
    assert.ok(m('AdBlock'));
    assert.ok(!m('advert'));
    const g = lib.parsePattern('/x/g');
    assert.ok(g('x') && g('x') && g('x'), 'global flag must not make test() stateful');
});

test('pattern: ! negation of literal and regex', () => {
    const { lib } = load();
    const m = lib.parsePattern('!adblock');
    assert.ok(!m('adblock'));
    assert.ok(m('other'));
    const r = lib.parsePattern('!/^https:/');
    assert.ok(r('http://x'));
    assert.ok(!r('https://x'));
});

test('pattern: empty matches everything, "!" alone nothing', () => {
    const { lib } = load();
    assert.ok(lib.parsePattern('')('anything'));
    assert.ok(lib.parsePattern(undefined)(''));
    assert.ok(!lib.parsePattern('!')('anything'));
});

test('pattern: slash text that is not a regex stays literal; invalid regex throws', () => {
    const { lib } = load();
    assert.ok(lib.parsePattern('/ads/banner')('x/ads/banner.js'));
    assert.throws(() => lib.parsePattern('/(/'));
});

test('replacer: literal replaces all, regex honors flags and $1', () => {
    const { lib } = load();
    assert.strictEqual(lib.makeReplacer('ad', 'X')('ad bad ad'), 'X bX X');
    assert.strictEqual(lib.makeReplacer('/(\\d+)px/g', '$1em')('1px 2px'), '1em 2em');
    assert.strictEqual(lib.makeReplacer('/a/', 'b')('aa'), 'ba');
});

/* ---------------------------------------------------------------- */
/* set-constant                                                      */
/* ---------------------------------------------------------------- */

test('set-constant: top-level property reads constant, writes ignored', () => {
    const { env } = inject([['set-constant', 'adsEnabled', 'false']]);
    assert.strictEqual(env.adsEnabled, false);
    env.adsEnabled = true;
    assert.strictEqual(env.adsEnabled, false);
});

test('set-constant: intermediate object assigned later', () => {
    const { env } = inject([['set', 'player.config.ads', 'emptyArr']]);
    env.player = { config: { ads: [1, 2], other: 1 } };
    sameJson(env.player.config.ads, []);
    assert.strictEqual(env.player.config.other, 1);
    env.player = {};
    env.player.config = { ads: [3] };
    sameJson(env.player.config.ads, []);
    env.player.config.ads = [9];
    sameJson(env.player.config.ads, []);
});

test('set-constant: existing object along the path is kept', () => {
    const env = makeEnv();
    env.app = { flags: { premium: false, theme: 'dark' } };
    inject([['set-constant.js', 'app.flags.premium', 'true']], env);
    assert.strictEqual(env.app.flags.premium, true);
    assert.strictEqual(env.app.flags.theme, 'dark');
});

test('set-constant: value table and refused values', () => {
    const { lib } = load();
    const v = lib.setConstantValue;
    assert.strictEqual(v('undefined'), undefined);
    assert.strictEqual(v('null'), null);
    assert.strictEqual(v('true'), true);
    assert.strictEqual(v('false'), false);
    assert.strictEqual(v(''), '');
    assert.strictEqual(v('emptyStr'), '');
    assert.strictEqual(v('0'), 0);
    assert.strictEqual(v('32767'), 32767);
    assert.strictEqual(v('-1'), -1);
    assert.strictEqual(v('noopFunc')(), undefined);
    assert.strictEqual(v('trueFunc')(), true);
    assert.strictEqual(v('falseFunc')(), false);
    sameJson(v('emptyArr'), []);
    sameJson(v('emptyObj'), {});
    assert.strictEqual(v('\'yes\''), 'yes');
    const sentinel = v('nope');
    assert.strictEqual(typeof sentinel, 'object');
    assert.strictEqual(v('32768'), sentinel);
    assert.strictEqual(v('-2'), sentinel);
    const { env } = inject([['set', 'x', 'arbitrary'], ['set', 'y', '1.5']]);
    assert.ok(!Object.prototype.hasOwnProperty.call(env, 'x'));
    assert.ok(!Object.prototype.hasOwnProperty.call(env, 'y'));
});

test('set-constant: overlapping chains from two filters', () => {
    const { env } = inject([['set', 'cfg.a', '1'], ['set', 'cfg.b', '2']]);
    env.cfg = { a: 0, b: 0, c: 3 };
    assert.strictEqual(env.cfg.a, 1);
    assert.strictEqual(env.cfg.b, 2);
    assert.strictEqual(env.cfg.c, 3);
});

test('set-constant: page cannot delete or redefine the leaf', () => {
    const { env } = inject([['set', 'blocked', 'true']]);
    assert.throws(() => {
        delete env.blocked;
    });
    assert.throws(() => Object.defineProperty(env, 'blocked', { value: false }));
    assert.strictEqual(env.blocked, true);
});

/* ---------------------------------------------------------------- */
/* abort-*                                                           */
/* ---------------------------------------------------------------- */

test('abort-on-property-read: reading throws ReferenceError', () => {
    const env = makeEnv();
    env.adLib = { show: 1 };
    env.other = 5;
    inject([['aopr', 'adLib']], env);
    throwsReference(() => env.adLib);
    assert.strictEqual(env.other, 5);
});

test('abort-on-property-read: nested chain on later object', () => {
    const { env } = inject([['abort-on-property-read.js', 'detector.check']]);
    env.detector = { check: 1, ok: 2 };
    assert.strictEqual(env.detector.ok, 2);
    throwsReference(() => env.detector.check);
});

test('abort-on-property-write: assignment throws, reads work', () => {
    const env = makeEnv();
    env.popunder = 'initial';
    inject([['aopw', 'popunder']], env);
    assert.strictEqual(env.popunder, 'initial');
    throwsReference(() => {
        env.popunder = 'x';
    });
});

test('abort-on-property: aborts are hidden from window error events', () => {
    const { env } = inject([['aopr', 'z']]);
    let message = '';
    try {
        env.z;
    } catch (e) {
        message = e.message;
    }
    const ok = env.fire(env, 'error', { message: 'Uncaught ReferenceError: ' + message });
    assert.strictEqual(ok, false, 'error event should be prevented');
    assert.strictEqual(env.fire(env, 'error', { message: 'other' }), true);
});

test('abort-current-script: only the matching current script aborts', () => {
    const env = makeEnv();
    inject([['acs', 'document.createElement', 'adsbygoogle']], env);
    const doc = env.document;
    const bad = env.el('script', {}, 'var s = document.createElement("adsbygoogle")');
    const good = env.el('script', {}, 'harmless()');
    const external = env.el('script', { src: 'https://cdn.example/adsbygoogle.js' });
    assert.strictEqual(doc.createElement('div').nodeName, 'DIV');
    doc.currentScript = bad;
    throwsReference(() => doc.createElement('x'));
    doc.currentScript = good;
    assert.strictEqual(doc.createElement('p').nodeName, 'P');
    doc.currentScript = external;
    throwsReference(() => doc.createElement('x'));
});

test('abort-current-script: writes abort too, empty needle matches any script', () => {
    const env = makeEnv();
    inject([['abort-current-script', 'bait']], env);
    env.bait = 1;
    env.document.currentScript = env.el('script', {}, 'x');
    throwsReference(() => {
        env.bait = 2;
    });
    env.document.currentScript = null;
    env.bait = 3;
    assert.strictEqual(env.bait, 3);
});

test('abort-on-stack-trace: aborts only when stack matches', () => {
    const { env } = inject([['aost', 'tracker', 'loadAdsNow']]);
    env.tracker = 7;
    assert.strictEqual(env.tracker, 7);
    function loadAdsNow() {
        return env.tracker;
    }
    throwsReference(loadAdsNow);
});

/* ---------------------------------------------------------------- */
/* Timers                                                            */
/* ---------------------------------------------------------------- */

test('no-setTimeout-if: matching callback not scheduled, id returned', () => {
    const env = makeEnv();
    const realTimer = env.setTimeout;
    const { run } = inject([['nostif', 'adblock']], env);
    let ran = 0;
    const id = env.setTimeout(function () {
        ran += 1; /* adblock */
    }, 500);
    assert.strictEqual(typeof id, 'number');
    env.setTimeout(function () {
        ran += 10;
    }, 500);
    env.advance(1000);
    assert.strictEqual(ran, 10);
    assert.strictEqual(run('String(setTimeout)'), Function.prototype.toString.call(realTimer));
    assert.strictEqual(run('setTimeout.name'), 'setTimeout');
    assert.strictEqual(run('Function.prototype.toString.toString()'), 'function toString() { [native code] }');
});

test('no-setTimeout-if: delay and !delay', () => {
    const { env } = inject([['no-setTimeout-if', 'ad', '1000'], ['nostif', 'bait', '!50']]);
    const hits = [];
    env.setTimeout(() => hits.push('ad1000'), 1000);
    env.setTimeout(() => hits.push('ad2000'), 2000);
    env.setTimeout(() => hits.push('bait50'), 50);
    env.setTimeout(() => hits.push('bait60'), 60);
    env.advance(3000);
    sameJson(hits.sort(), ['ad2000', 'bait50']);
});

test('no-setTimeout-if: string callbacks are matched too', () => {
    const { env } = inject([['nostif', '/^checkAd/']]);
    env.setTimeout('checkAdblock()', 10);
    env.setTimeout('other()', 10);
    assert.strictEqual(env.timers.filter((t) => typeof t.fn === 'string').length, 1);
});

test('no-setInterval-if: matching interval not registered', () => {
    const { env } = inject([['nosiif', 'adb']]);
    env.setInterval(function () {
        return 'adb';
    }, 100);
    env.setInterval(function () {
        return 'clock';
    }, 100);
    assert.strictEqual(env.intervals.length, 1);
    assert.ok(String(env.intervals[0].fn).includes('clock'));
});

test('adjust-setTimeout: boosts matching delay', () => {
    const { env } = inject([['nano-stb', 'countdown', '1000', '0.02'], ['adjust-setTimeout', 'other']]);
    env.setTimeout(function countdown() {}, 1000);
    env.setTimeout(function countdown() {}, 500);
    env.setTimeout(function other() {}, 1000);
    sameJson(env.timers.map((t) => t.delay), [20, 500, 50]);
});

test('adjust-setTimeout: boost clamped to 0.001..50', () => {
    const { env } = inject([['nano-stb', 'alpha', '100', '0'], ['nano-stb', 'bravo', '100', '0.00001'],
        ['nano-stb', 'zulu', '100', '999']]);
    env.setTimeout(function alpha() {}, 100);
    env.setTimeout(function bravo() {}, 100);
    env.setTimeout(function zulu() {}, 100);
    const delays = env.timers.map((t) => t.delay);
    assert.strictEqual(delays[0], 5);
    assert.ok(Math.abs(delays[1] - 0.1) < 1e-9);
    assert.strictEqual(delays[2], 5000);
});

test('adjust-setInterval: boosts matching interval', () => {
    const { env } = inject([['nano-sib', 'tick', '1000']]);
    env.setInterval(function tick() {}, 1000);
    assert.strictEqual(env.intervals[0].delay, 50);
});

/* ---------------------------------------------------------------- */
/* addEventListener-defuser                                          */
/* ---------------------------------------------------------------- */

test('addEventListener-defuser: matching registrations ignored', () => {
    const { env, run } = inject([['aeld', '/^(click|mousedown)$/', 'popunder']]);
    const el = env.el('div');
    el.addEventListener('click', function () {
        return 'popunder';
    });
    el.addEventListener('click', function () {
        return 'menu';
    });
    el.addEventListener('scroll', function () {
        return 'popunder';
    });
    el.addEventListener('mousedown', { handleEvent() {
        return 'popunder';
    } });
    assert.strictEqual(env.listenerCount(el, 'click'), 1);
    assert.strictEqual(env.listenerCount(el, 'scroll'), 1);
    assert.strictEqual(env.listenerCount(el, 'mousedown'), 0);
    assert.strictEqual(run('EventTarget.prototype.addEventListener.name'), 'addEventListener');
});

/* ---------------------------------------------------------------- */
/* Request conditions, no-fetch-if, no-xhr-if                        */
/* ---------------------------------------------------------------- */

test('conditions: bare value is url, key:value pairs, unknown key is url', () => {
    const { lib } = load();
    const c = lib.parseConditions('ads.example method:/POST|PUT/ foo:bar');
    sameJson(c.map((x) => x.key), ['url', 'method', 'url']);
    assert.ok(lib.conditionsMatch(c, { url: 'https://ads.example/foo:bar', method: 'POST' }));
    assert.ok(!lib.conditionsMatch(c, { url: 'https://ads.example/foo:bar', method: 'GET' }));
    assert.ok(lib.conditionsMatch(lib.parseConditions(''), { url: 'x' }));
});

test('fetch request info: relative url, Request-like input, init overrides', () => {
    const { lib } = load();
    const a = lib.fetchRequestInfo(['/api?x=1', { method: 'post', body: 'q=1', headers: { 'X-A': 'b' } }]);
    assert.strictEqual(a.url, 'https://www.example.com/api?x=1');
    assert.strictEqual(a.method, 'POST');
    assert.strictEqual(a.body, 'q=1');
    assert.strictEqual(a.headers, 'X-A: b');
    const b = lib.fetchRequestInfo([{ url: 'https://x.test/a', method: 'PUT', mode: 'cors' }]);
    assert.strictEqual(b.url, 'https://x.test/a');
    assert.strictEqual(b.method, 'PUT');
    assert.strictEqual(b.mode, 'cors');
});

test('no-fetch-if: matching request answered with empty 200 response', async () => {
    const { env } = inject([['no-fetch-if', 'pagead2 method:GET']]);
    const r = await env.fetch('https://pagead2.example/ads.js');
    assert.strictEqual(r.status, 200);
    assert.strictEqual(r.ok, true);
    assert.strictEqual(r.url, 'https://pagead2.example/ads.js');
    assert.strictEqual(await r.text(), '');
    assert.strictEqual(env.fetchLog.length, 0);
    await env.fetch('https://pagead2.example/x', { method: 'POST' });
    await env.fetch('https://cdn.example/app.js');
    assert.strictEqual(env.fetchLog.length, 2);
});

test('no-xhr-if: blocked request looks completed and fires events', async () => {
    const { env } = inject([['no-xhr-if', 'doubleclick']]);
    const xhr = new env.XMLHttpRequest();
    const events = [];
    xhr.onload = () => events.push('load');
    xhr.addEventListener('readystatechange', () => events.push('rs' + xhr.readyState));
    xhr.open('GET', 'https://ad.doubleclick.example/x');
    xhr.send();
    assert.strictEqual(env.xhrLog.length, 0);
    env.advance(10);
    sameJson(events, ['rs4', 'load']);
    assert.strictEqual(xhr.readyState, 4);
    assert.strictEqual(xhr.status, 200);
    assert.strictEqual(xhr.responseText, '');
    assert.strictEqual(xhr.responseURL, 'https://ad.doubleclick.example/x');

    const json = new env.XMLHttpRequest();
    json.responseType = 'json';
    json.open('GET', 'https://doubleclick.example/j');
    json.send();
    env.advance(10);
    assert.strictEqual(json.response, null);

    const ok = new env.XMLHttpRequest();
    ok.open('GET', 'https://cdn.example/app.json');
    ok.send();
    await tick();
    assert.strictEqual(env.xhrLog.length, 1);
    assert.strictEqual(ok.responseText, '{"a":1}');
});

/* ---------------------------------------------------------------- */
/* json-prune                                                        */
/* ---------------------------------------------------------------- */

test('json-prune path parsing', () => {
    const { lib } = load();
    sameJson(lib.parseJsonPath('a.b'), [{ key: 'a', deep: false }, { key: 'b', deep: false }]);
    sameJson(lib.parseJsonPath('..ads'), [{ key: 'ads', deep: true }]);
    sameJson(lib.parseJsonPath('a..b.c'), [{ key: 'a', deep: false }, { key: 'b', deep: true }, { key: 'c', deep: false }]);
    sameJson(lib.parseJsonPath('a.[].b'), [{ key: 'a', deep: false }, { key: '[]', deep: false }, { key: 'b', deep: false }]);
});

test('json-prune: JSON.parse prunes plain paths', () => {
    const { run } = inject([['json-prune', 'playerResponse.adPlacements adPlacements']]);
    const out = run('JSON.parse(\'{"playerResponse":{"adPlacements":[1],"video":2},"adPlacements":3,"x":4}\')');
    sameJson(out, { playerResponse: { video: 2 }, x: 4 });
    assert.strictEqual(run('JSON.parse.name'), 'parse');
    assert.ok(run('String(JSON.parse)').includes('[native code]'));
});

test('json-prune: required paths gate pruning', () => {
    const { lib } = load();
    const prune = lib.makePruner('ads', 'meta.kind');
    const a = { ads: 1, meta: { kind: 'video' } };
    const b = { ads: 1, meta: {} };
    assert.strictEqual(prune(a), true);
    assert.strictEqual(prune(b), false);
    sameJson(a, { meta: { kind: 'video' } });
    sameJson(b, { ads: 1, meta: {} });
});

test('json-prune: "[]" applies to every array element', () => {
    const { lib } = load();
    const o = { items: [{ ad: 1, id: 1 }, { id: 2 }, { ad: 3, id: 3 }] };
    assert.ok(lib.makePruner('items.[].ad', '')(o));
    sameJson(o, { items: [{ id: 1 }, { id: 2 }, { id: 3 }] });
    const p = { list: [1, 2, 3], keep: true };
    assert.ok(lib.makePruner('list.[]', '')(p));
    sameJson(p, { list: [], keep: true });
    const q = { list: { notArray: 1 } };
    assert.ok(!lib.makePruner('list.[]', '')(q));
});

test('json-prune: "*" applies to every own property', () => {
    const { lib } = load();
    const o = { slots: { top: { ad: 1, h: 1 }, side: { ad: 2, h: 2 } } };
    assert.ok(lib.makePruner('slots.*.ad', '')(o));
    sameJson(o, { slots: { top: { h: 1 }, side: { h: 2 } } });
    const p = { a: 1, b: 2 };
    lib.makePruner('*', '')(p);
    sameJson(p, {});
});

test('json-prune: "..key" searches at any depth', () => {
    const { lib } = load();
    const o = { adSlots: 0, a: { b: [{ adSlots: 1, c: 1 }, { d: { adSlots: 2 } }] } };
    assert.ok(lib.makePruner('..adSlots', '')(o));
    sameJson(o, { a: { b: [{ c: 1 }, { d: {} }] } });
    const p = { x: { y: { track: { url: 1, id: 2 } } } };
    lib.makePruner('x..track.url', '')(p);
    sameJson(p, { x: { y: { track: { id: 2 } } } });
    const r = { deep: { renderer: { ad: 1 } } };
    assert.ok(lib.makePruner('foo', '..renderer')({ deep: { renderer: 1 }, foo: 1 }));
    assert.ok(!lib.makePruner('foo', '..renderer2')(r));
});

test('json-prune: never creates or touches missing properties', () => {
    const { lib } = load();
    const o = { a: { b: 1 } };
    assert.strictEqual(lib.makePruner('a.c x.y.z [] *.q', '')(o), false);
    sameJson(o, { a: { b: 1 } });
    assert.strictEqual(lib.makePruner('a', '')(null), false);
    assert.strictEqual(lib.makePruner('a', '')('str'), false);
});

test('json-prune: Response.prototype.json is pruned', async () => {
    const { env } = inject([['json-prune', 'ads']]);
    const r = await env.fetch('https://x.example/data');
    env.fetchReply = () => ({ body: '{"ads":[1],"ok":true}', status: 200, statusText: 'OK' });
    const r2 = await env.fetch('https://x.example/data');
    sameJson(await r2.json(), { ok: true });
    sameJson(await r.json(), {});
});

test('json-prune-fetch-response: prunes only matching requests', async () => {
    const { env } = inject([['json-prune-fetch-response', 'adPlacements', '', 'propsToMatch', '/player']]);
    env.fetchReply = () => ({ body: '{"adPlacements":[1],"v":1}', status: 200, statusText: 'OK' });
    const a = await env.fetch('https://yt.example/player?x');
    sameJson(JSON.parse(await a.text()), { v: 1 });
    assert.strictEqual(a.url, 'https://yt.example/player?x');
    const b = await env.fetch('https://yt.example/next');
    sameJson(await b.json(), { adPlacements: [1], v: 1 });
    env.fetchReply = () => ({ body: 'not json', status: 200, statusText: 'OK' });
    const c = await env.fetch('https://yt.example/player');
    assert.strictEqual(await c.text(), 'not json');
});

test('json-prune-xhr-response: responseText and json response pruned', async () => {
    const { env } = inject([['json-prune-xhr-response', 'ads', 'v']]);
    env.xhrReply = () => '{"ads":1,"v":2}';
    const x = new env.XMLHttpRequest();
    x.open('GET', '/api');
    x.send();
    await tick();
    assert.strictEqual(x.responseText, '{"v":2}');
    assert.strictEqual(x.response, '{"v":2}');
    const j = new env.XMLHttpRequest();
    j.responseType = 'json';
    j.open('GET', '/api');
    j.send();
    await tick();
    sameJson(j.response, { v: 2 });
    env.xhrReply = () => '{"ads":1}';
    const n = new env.XMLHttpRequest();
    n.open('GET', '/api');
    n.send();
    await tick();
    assert.strictEqual(n.responseText, '{"ads":1}');
});

/* ---------------------------------------------------------------- */
/* Response replacing                                                */
/* ---------------------------------------------------------------- */

test('trusted-replace-fetch-response: keeps status, statusText, headers, url', async () => {
    const { env } = inject([['rpfr', '"adSlots":[1,2]', '"adSlots":[]', 'api.example']]);
    env.fetchReply = () => ({
        body: '{"adSlots":[1,2],"x":"adSlots"}',
        status: 203,
        statusText: 'Partial',
        headers: { 'content-type': 'application/json', 'x-keep': 'yes' }
    });
    const r = await env.fetch('https://api.example/feed');
    assert.strictEqual(await r.text(), '{"adSlots":[],"x":"adSlots"}');
    assert.strictEqual(r.status, 203);
    assert.strictEqual(r.statusText, 'Partial');
    assert.strictEqual(r.url, 'https://api.example/feed');
    assert.strictEqual(r.headers.get('x-keep'), 'yes');
    const other = await env.fetch('https://cdn.example/feed');
    assert.strictEqual(await other.text(), '{"adSlots":[1,2],"x":"adSlots"}');
});

test('trusted-replace-fetch-response: regex with $1, literal replaces all', async () => {
    const { env } = inject([
        ['trusted-replace-fetch-response', '/"duration":(\\d+)/g', '"len":$1', ''],
        ['trusted-replace-fetch-response.js', 'ad', 'XX', '/feed']
    ]);
    env.fetchReply = () => ({ body: '{"duration":5,"a":"ad ad","duration":7}', status: 200, statusText: 'OK' });
    const r = await env.fetch('https://x.example/feed');
    assert.strictEqual(await r.text(), '{"len":5,"a":"XX XX","len":7}');
});

test('trusted-replace-xhr-response: text and json response types', async () => {
    const { env } = inject([['trusted-replace-xhr-response', '"ad":true', '"ad":false', '/vast']]);
    env.xhrReply = () => '{"ad":true}';
    const x = new env.XMLHttpRequest();
    x.open('GET', 'https://x.example/vast.xml');
    x.send();
    await tick();
    assert.strictEqual(x.responseText, '{"ad":false}');
    const j = new env.XMLHttpRequest();
    j.responseType = 'json';
    j.open('GET', 'https://x.example/vast');
    j.send();
    await tick();
    sameJson(j.response, { ad: false });
    const o = new env.XMLHttpRequest();
    o.open('GET', 'https://x.example/other');
    o.send();
    await tick();
    assert.strictEqual(o.responseText, '{"ad":true}');
});

/* ---------------------------------------------------------------- */
/* Node text                                                         */
/* ---------------------------------------------------------------- */

test('remove-node-text: added and existing scripts emptied when matching', async () => {
    const env = makeEnv();
    const early = env.document.head.appendChild(env.el('script', {}, 'detectAdblock()'));
    inject([['rmnt', 'script', 'Adblock']], env);
    const late = env.document.body.appendChild(env.el('script', {}, 'if (detectAdblock()) nag()'));
    const fine = env.document.body.appendChild(env.el('script', {}, 'app()'));
    await tick();
    assert.strictEqual(late.textContent, '');
    assert.strictEqual(fine.textContent, 'app()');
    assert.strictEqual(early.textContent, 'detectAdblock()');
    env.domReady();
    assert.strictEqual(early.textContent, '');
});

test('remove-node-text: text node appended into a script and #text nodes', async () => {
    const env = makeEnv();
    inject([['remove-node-text', 'script', '/nag/'], ['rmnt', '#text', 'Sponsored']], env);
    const s = env.document.body.appendChild(env.el('script'));
    s.appendChild(env.document.createTextNode('nag()'));
    const t = env.document.body.appendChild(env.document.createTextNode('Sponsored post'));
    await tick();
    assert.strictEqual(s.textContent, '');
    assert.strictEqual(t.textContent, '');
});

test('replace-node-text: replaces in matching nodes, honors condition', async () => {
    const env = makeEnv();
    inject([
        ['rpnt', 'script', 'adsEnabled = true', 'adsEnabled = false'],
        ['replace-node-text', 'script', '/wait\\((\\d+)\\)/', 'wait(0)', 'condition', 'countdown']
    ], env);
    const a = env.document.body.appendChild(env.el('script', {}, 'var adsEnabled = true;'));
    const b = env.document.body.appendChild(env.el('script', {}, 'countdown(); wait(30)'));
    const c = env.document.body.appendChild(env.el('script', {}, 'wait(30)'));
    await tick();
    assert.strictEqual(a.textContent, 'var adsEnabled = false;');
    assert.strictEqual(b.textContent, 'countdown(); wait(0)');
    assert.strictEqual(c.textContent, 'wait(30)');
});

/* ---------------------------------------------------------------- */
/* remove-attr                                                       */
/* ---------------------------------------------------------------- */

test('remove-attr: now, on added elements, on attribute changes, then stops', async () => {
    const env = makeEnv();
    const a = env.document.body.appendChild(env.el('a', { class: 'ad', onclick: 'pop()', href: '#' }));
    const keep = env.document.body.appendChild(env.el('a', { onclick: 'x()' }));
    inject([['ra', 'onclick|target', 'a.ad']], env);
    assert.ok(!a.hasAttribute('onclick'));
    assert.ok(keep.hasAttribute('onclick'));
    const b = env.document.body.appendChild(env.el('a', { class: 'ad', target: '_blank' }));
    await tick();
    assert.ok(!b.hasAttribute('target'));
    a.setAttribute('onclick', 'again()');
    await tick();
    assert.ok(!a.hasAttribute('onclick'));
    env.domReady();
    env.loaded();
    env.advance(3000);
    a.setAttribute('onclick', 'late()');
    await tick();
    assert.ok(a.hasAttribute('onclick'), 'observer should be gone after load + grace');
});

test('remove-attr: empty selector targets every element with the attribute', () => {
    const env = makeEnv();
    const x = env.document.body.appendChild(env.el('div', { 'data-ad': '1' }));
    const y = env.document.body.appendChild(env.el('span', { 'data-ad': '2', id: 'k' }));
    inject([['remove-attr', 'data-ad']], env);
    assert.ok(!x.hasAttribute('data-ad'));
    assert.ok(!y.hasAttribute('data-ad'));
    assert.strictEqual(y.getAttribute('id'), 'k');
});

/* ---------------------------------------------------------------- */
/* Cookies                                                           */
/* ---------------------------------------------------------------- */

test('set-cookie: allowed value set with path, only if absent', () => {
    const env = makeEnv();
    env.jar.set('seen', '1');
    inject([['set-cookie', 'consent', 'Reject'], ['set-cookie', 'seen', 'yes'], ['set-cookie', 'n', '32767', 'none'],
        ['set-cookie', 'e', 'empty']], env);
    assert.strictEqual(env.jar.get('consent'), 'Reject');
    assert.strictEqual(env.jar.get('seen'), '1');
    assert.ok(env.cookieWrites.includes('consent=Reject; path=/'));
    assert.ok(env.cookieWrites.includes('n=32767'));
    assert.strictEqual(env.jar.get('e'), '');
});

test('set-cookie: arbitrary values and bad names refused', () => {
    const env = makeEnv();
    inject([['set-cookie', 'track', 'abc123'], ['set-cookie', 'big', '32768'], ['set-cookie', 'neg', '-5'],
        ['set-cookie', 'bad;name', 'yes'], ['set-cookie', 'inj', 'yes; domain=evil']], env);
    assert.strictEqual(env.cookieWrites.length, 0);
    const { lib } = load();
    assert.strictEqual(lib.cookieValueAllowed('abc'), undefined);
    assert.strictEqual(lib.cookieValueAllowed('-1'), '-1');
    assert.strictEqual(lib.cookieValueAllowed('denied'), 'denied');
});

test('trusted-set-cookie: any value, $now$, expiry and path', () => {
    const env = makeEnv();
    const before = Date.now();
    inject([['trusted-set-cookie', 'blob', '{"a":1}'], ['trusted-set-cookie', 'ts', '$now$', '86400', '/x'],
        ['trusted-set-cookie', 'day', '$currentDate$', '1day']], env);
    assert.strictEqual(env.jar.get('blob'), '{"a":1}');
    const ts = Number(env.jar.get('ts'));
    assert.ok(ts >= before && ts <= Date.now());
    const write = env.cookieWrites.find((w) => w.startsWith('ts='));
    assert.ok(/; expires=[^;]+ GMT; path=\/x$/.test(write), write);
    assert.ok(!Number.isNaN(Date.parse(env.jar.get('day'))));
});

test('remove-cookie: removes matching now and on pagehide/hidden', () => {
    const env = makeEnv();
    env.jar.set('_ga', '1');
    env.jar.set('_gid', '2');
    env.jar.set('session', '3');
    inject([['remove-cookie', '/^_g/']], env);
    sameJson([...env.jar.keys()], ['session']);
    assert.ok(env.cookieWrites.some((w) => w.includes('_ga=;') && w.includes('domain=.example.com')));
    env.jar.set('_gat', '4');
    env.fire(env, 'pagehide');
    sameJson([...env.jar.keys()], ['session']);
    env.jar.set('_gx', '5');
    env.document.visibilityState = 'hidden';
    env.fire(env.document, 'visibilitychange');
    sameJson([...env.jar.keys()], ['session']);
});

/* ---------------------------------------------------------------- */
/* Storage                                                           */
/* ---------------------------------------------------------------- */

test('set-local/session-storage-item: allowed values, refusal, $remove$', () => {
    const env = makeEnv();
    env.localStorage.setItem('old', 'x');
    inject([
        ['set-local-storage-item', 'consent', 'accepted'],
        ['set-local-storage-item', 'count', '42'],
        ['set-local-storage-item', 'empty', '\'\''],
        ['set-local-storage-item', 'evil', '<script>'],
        ['set-local-storage-item', 'big', '40000'],
        ['set-local-storage-item', 'old', '$remove$'],
        ['set-session-storage-item', 'shown', 'true']
    ], env);
    assert.strictEqual(env.localStorage.getItem('consent'), 'accepted');
    assert.strictEqual(env.localStorage.getItem('count'), '42');
    assert.strictEqual(env.localStorage.getItem('empty'), '');
    assert.strictEqual(env.localStorage.getItem('evil'), null);
    assert.strictEqual(env.localStorage.getItem('big'), null);
    assert.strictEqual(env.localStorage.getItem('old'), null);
    assert.strictEqual(env.sessionStorage.getItem('shown'), 'true');
});

test('trusted-set-*-storage-item: any value and $now$', () => {
    const env = makeEnv();
    inject([
        ['trusted-set-local-storage-item', 'cfg', '{"ads":false}'],
        ['trusted-set-session-storage-item', 'at', '$now$'],
        ['trusted-set-local-storage-item', 'date', '$currentDate$']
    ], env);
    assert.strictEqual(env.localStorage.getItem('cfg'), '{"ads":false}');
    assert.ok(/^\d+$/.test(env.sessionStorage.getItem('at')));
    assert.ok(!Number.isNaN(Date.parse(env.localStorage.getItem('date'))));
});

/* ---------------------------------------------------------------- */
/* trusted-click-element                                             */
/* ---------------------------------------------------------------- */

test('trusted-click-element: clicks each selector in order as it appears', async () => {
    const env = makeEnv();
    inject([['trusted-click-element', '#cmp .settings, button.reject-all', '', '100']], env);
    const reject = env.document.body.appendChild(env.el('button', { class: 'reject-all' }));
    await tick();
    env.advance(500);
    assert.strictEqual(env.clicked.length, 0, 'must wait for the first selector');
    const box = env.document.body.appendChild(env.el('div', { id: 'cmp' }));
    const settings = box.appendChild(env.el('a', { class: 'settings' }));
    await tick();
    env.advance(100);
    env.advance(100);
    assert.deepStrictEqual(env.clicked, [settings, reject]);
    reject.setAttribute('x', '1');
    await tick();
    env.advance(1000);
    assert.strictEqual(env.clicked.length, 2, 'each selector clicked once');
});

test('trusted-click-element: gives up 10 s after the page has loaded', async () => {
    const env = makeEnv();
    inject([['trusted-click-element', 'button.late']], env);
    env.loaded();
    env.advance(10000);
    env.document.body.appendChild(env.el('button', { class: 'late' }));
    await tick();
    env.advance(100);
    assert.strictEqual(env.clicked.length, 0);
});

test('trusted-click-element: a slow page load does not count against the 10 s', async () => {
    const env = makeEnv();
    inject([['trusted-click-element', 'button.late']], env);
    env.advance(15000);
    env.loaded();
    env.advance(5000);
    const late = env.document.body.appendChild(env.el('button', { class: 'late' }));
    await tick();
    env.advance(100);
    assert.deepStrictEqual(env.clicked, [late]);
});

test('trusted-click-element: extraMatch gates clicking', async () => {
    const env = makeEnv();
    env.document.body.appendChild(env.el('button', { id: 'ok' }));
    inject([['trusted-click-element', '#ok', 'cookie:cmp'], ['trusted-click-element', '#ok', '!cookie:cmp']], env);
    env.advance(10);
    assert.strictEqual(env.clicked.length, 1);
});

/* ---------------------------------------------------------------- */
/* window.open, eval, WebRTC, href-sanitizer                         */
/* ---------------------------------------------------------------- */

test('window.open-defuser: matching opens return null, others pass', () => {
    const { env, run } = inject([['nowoif', 'popads']]);
    assert.strictEqual(env.open('https://popads.example/x'), null);
    assert.strictEqual(env.open('https://news.example/').fakeWindow, true);
    sameJson(env.openLog, ['https://news.example/']);
    assert.strictEqual(run('window.open.name'), 'open');
});

test('window.open-defuser: negated pattern and decoy', () => {
    const { env } = inject([['window.open-defuser', '!example.com'], ['nowoif', 'pop', '2', 'obj']]);
    assert.strictEqual(env.open('https://other.test/'), null);
    const decoy = env.open('https://www.example.com/pop');
    assert.ok(decoy !== null && decoy.closed === false);
    env.advance(2000);
    assert.strictEqual(decoy.closed, true);
    assert.strictEqual(env.openLog.length, 0);
    assert.strictEqual(env.open('https://www.example.com/a').fakeWindow, true);
});

test('window.open-defuser: empty pattern blocks all', () => {
    const { env } = inject([['nowoif']]);
    assert.strictEqual(env.open('https://anything.example/'), null);
});

test('noeval-if: matching code not evaluated', () => {
    const { env } = inject([['noeval-if', 'adblock']]);
    assert.strictEqual(env.eval('detect(adblock)'), undefined);
    assert.strictEqual(env.eval('1 + 1'), 'evaluated');
    sameJson(env.evalLog, ['1 + 1']);
});

test('nowebrtc: inert constructor', async () => {
    const env = makeEnv();
    const original = env.RTCPeerConnection;
    const { run } = inject([['nowebrtc']], env);
    const pc = new env.RTCPeerConnection({ iceServers: [] });
    assert.strictEqual(pc.real, undefined);
    assert.strictEqual(pc.connectionState, 'closed');
    pc.createDataChannel('x').send('y');
    assert.strictEqual(await pc.createOffer(), undefined);
    pc.close();
    assert.ok(pc instanceof env.RTCPeerConnection);
    assert.strictEqual(run('String(RTCPeerConnection)'), Function.prototype.toString.call(original));
    assert.throws(() => env.RTCPeerConnection());
});

test('href-sanitizer: text and ?param sources once DOM is ready', () => {
    const env = makeEnv();
    const a = env.document.body.appendChild(env.el('a', { class: 'out', href: 'https://track.example/r?x=1' },
        ' https://real.example/page '));
    const b = env.document.body.appendChild(env.el('a', { class: 'go',
        href: 'https://track.example/r?url=https%3A%2F%2Fdest.example%2Fp%3Fq%3D1' }, 'Click'));
    const c = env.document.body.appendChild(env.el('a', { class: 'out', href: 'https://keep.example/' }, 'javascript:alert(1)'));
    inject([['href-sanitizer', 'a.out'], ['href-sanitizer', 'a.go', '?url']], env);
    assert.strictEqual(a.getAttribute('href'), 'https://track.example/r?x=1');
    env.domReady();
    assert.strictEqual(a.getAttribute('href'), 'https://real.example/page');
    assert.strictEqual(b.getAttribute('href'), 'https://dest.example/p?q=1');
    assert.strictEqual(c.getAttribute('href'), 'https://keep.example/');
});

/* ---------------------------------------------------------------- */
/* runScriptlets                                                     */
/* ---------------------------------------------------------------- */

test('runScriptlets: unknown names ignored, a failing call does not stop others', () => {
    const env = makeEnv();
    delete env.XMLHttpRequest;
    inject([['no-such-scriptlet', 'x'], 'not an array', [], ['no-xhr-if', 'x'], ['nostif', '/(/'],
        ['set', 'afterFailure', 'true']], env);
    assert.strictEqual(env.afterFailure, true);
});

test('runScriptlets: every name and alias resolves', () => {
    const { lib } = load();
    const names = ['set-constant', 'set', 'set-constant.js', 'abort-on-property-read', 'aopr', 'aopr.js',
        'abort-on-property-write', 'aopw', 'abort-current-script', 'acs', 'abort-on-stack-trace', 'aost',
        'no-setTimeout-if', 'nostif', 'no-setInterval-if', 'nosiif', 'adjust-setTimeout', 'nano-stb',
        'adjust-setInterval', 'nano-sib', 'addEventListener-defuser', 'aeld', 'no-fetch-if', 'no-xhr-if',
        'json-prune', 'json-prune.js', 'json-prune-fetch-response', 'json-prune-xhr-response',
        'trusted-replace-fetch-response', 'rpfr', 'trusted-replace-xhr-response', 'remove-node-text', 'rmnt',
        'replace-node-text', 'rpnt', 'remove-attr', 'ra', 'set-cookie', 'trusted-set-cookie', 'remove-cookie',
        'set-local-storage-item', 'set-session-storage-item', 'trusted-set-local-storage-item',
        'trusted-set-session-storage-item', 'trusted-click-element', 'window.open-defuser',
        'window.open-defuser.js', 'nowoif', 'noeval-if', 'nowebrtc', 'href-sanitizer'];
    for (const n of names) {
        assert.ok(lib.lookupScriptlet(n) !== null, n);
    }
    assert.strictEqual(lib.lookupScriptlet('.js'), null);
    assert.strictEqual(lib.lookupScriptlet('toString'), null);
});

test('injection wrapper leaks no globals', () => {
    const env = makeEnv();
    const before = new Set(Object.keys(env));
    const { run } = inject([['nostif', 'x']], env);
    const added = Object.keys(env).filter((k) => !before.has(k) && k !== 'window');
    sameJson(added, []);
    assert.strictEqual(run('typeof runScriptlets'), 'undefined');
    assert.ok(!/\bexport\b/.test(SOURCE.replace(/\/\*[\s\S]*?\*\//g, '')));
});

test('source style: no em dash, no tabs', () => {
    assert.ok(!SOURCE.includes('\u2014'));
    assert.ok(!SOURCE.includes('\t'));
});

/* ---------------------------------------------------------------- */

(async () => {
    let failed = 0;
    for (const t of tests) {
        try {
            await t.fn();
            console.log('ok   - ' + t.name);
        } catch (e) {
            failed += 1;
            console.log('FAIL - ' + t.name + '\n       ' + String(e && e.stack || e).split('\n').slice(0, 4).join('\n       '));
        }
    }
    console.log(`\n${tests.length - failed}/${tests.length} passed`);
    process.exit(failed === 0 ? 0 : 1);
})();
