import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('kodik', new URL('../providers/kodik.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) => test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo is a Russian anime provider', async () => {
  const info = JSON.parse(await callProvider('kodik', 'getInfo', []));
  assert.equal(info.type, 'anime');
  assert.equal(info.name, 'Kodik');
  assert.equal(info.lang, 'ru');
});

live('search by Russian title finds the MAL id', async () => {
  const rows = JSON.parse(await callProvider('kodik', 'search', ['Наруто', 1, {}]));
  assert.ok(rows.length > 0, 'expected results');
  assert.ok(rows.some((r) => /наруто/i.test(r.title)));
  const first = rows[0];
  assert.match(first.url, /^kodik:\/\/mal\/\d+$/);
  assert.equal(typeof first.malId, 'number');
});

live('getDetail returns every translation episode as s1e1', async () => {
  const d = JSON.parse(await callProvider('kodik', 'getDetail', ['kodik://mal/20']));
  assert.ok(d.episodes.length >= 200, 'expected Naruto episode list');
  assert.equal(d.episodes[0].number, 1);
  assert.equal(d.episodes[0].season, 1);
  assert.match(d.episodes[0].url, /^kodik:\/\/mal\/20\/s1\/e1$/);
});

live('getVideoSources gives all dubs x all qualities, all playable', async () => {
  const src = JSON.parse(await callProvider('kodik', 'getVideoSources', ['kodik://mal/16498/s1/e1']));
  const dubs = new Set(src.filter((s) => s.kind === 'dub').map((s) => s.label));
  const qualities = new Set(src.map((s) => s.quality));
  assert.ok(dubs.size >= 5, 'expected many Russian dubs, got ' + [...dubs].join(', '));
  assert.ok(qualities.size >= 2, 'expected several qualities, got ' + [...qualities].join(', '));
  for (const s of src) {
    assert.match(s.url, /^https?:\/\//);
    assert.ok(s.kind === 'dub' || s.kind === 'sub');
    assert.equal(s.headers.Referer, 'https://kodikplayer.com/');
  }
  const s = src[0];
  const r = await fetch(s.url, { headers: s.headers });
  assert.equal(r.status, 200);
  assert.match(await r.text(), /#EXTM3U/);
});

live('a movie resolves through the video branch', async () => {
  const d = JSON.parse(await callProvider('kodik', 'getDetail', ['kodik://mal/2472']));
  const ep = d.episodes[0];
  const src = JSON.parse(await callProvider('kodik', 'getVideoSources', [ep.url]));
  assert.ok(src.length > 0);
});
