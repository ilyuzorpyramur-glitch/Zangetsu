import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('anilib', new URL('../providers/anilib.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) => test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo reports a Russian anime provider with a site logo', async () => {
  const info = JSON.parse(await callProvider('anilib', 'getInfo', []));
  assert.equal(info.type, 'anime');
  assert.equal(info.name, 'AnimeLib');
  assert.equal(info.lang, 'ru');
  assert.match(info.logo, /^https:\/\/animelib\.org\/.+\.(ico|png|svg)$/);
});

live('getHome returns non-empty rows', async () => {
  const rows = JSON.parse(await callProvider('anilib', 'getHome', [{}]));
  assert.ok(rows.length >= 2, 'expected several rows');
  assert.ok(rows.every((r) => typeof r.title === 'string' && Array.isArray(r.items)));
  assert.ok(rows.some((r) => r.items.length >= 20), 'expected a populated row');
  const first = rows[0].items[0];
  assert.ok(first.id && first.title && first.url.startsWith('anilib://'));
  assert.equal(first.type, 'anime');
});

live('search "наруто" returns results', async () => {
  const rows = JSON.parse(await callProvider('anilib', 'search', ['наруто', 1, {}]));
  assert.ok(rows.length > 0, 'expected results');
  assert.ok(rows.some((r) => /наруто/i.test(r.title)));
});

live('getDetail/getEpisodes return description, poster and episode list', async () => {
  const rows = JSON.parse(await callProvider('anilib', 'search', ['наруто', 1, {}]));
  const naruto = rows.find((r) => /naruto-anime$/.test(r.url)) || rows[0];
  const detail = JSON.parse(await callProvider('anilib', 'getDetail', [naruto.url]));
  assert.ok(detail.title && /наруто/i.test(detail.title));
  assert.match(detail.cover, /^https:\/\/cover\./);
  assert.ok(detail.description.length > 100, 'expected a description');
  assert.ok(detail.genres.length > 0, 'expected genres');
  assert.ok(detail.episodes.length > 0, 'expected episodes');
  const eps = JSON.parse(await callProvider('anilib', 'getEpisodes', [naruto.url]));
  assert.equal(eps.length, detail.episodes.length);
  assert.ok(eps[0].number === 1 && eps[0].url.startsWith('anilib://ep/'));
});

live('getVideoSources returns a live Kodik stream for episode 1', async () => {
  const rows = JSON.parse(await callProvider('anilib', 'getDetail', ['anilib://11--naruto-anime']));
  const ep1 = rows.episodes.find((e) => e.number === 1) || rows.episodes[0];
  const sources = JSON.parse(await callProvider('anilib', 'getVideoSources', [ep1.url]));
  assert.ok(sources.length > 0, 'expected sources');
  for (const s of sources) {
    assert.match(s.url, /^https?:\/\//);
    assert.equal(s.headers.Referer, 'https://kodikplayer.com/');
  }
  const s = sources[0];
  const r = await fetch(s.url, { headers: { Referer: 'https://kodikplayer.com/' } });
  assert.equal(r.status, 200, 'GET ' + s.url);
  assert.match(r.headers.get('content-type') || '', /mpegurl|text\/plain|video\//);
  const body = await r.text();
  assert.match(body, /#EXTM3U/, 'expected an HLS playlist');
});

live('getHomePage serves page 2 of a row', async () => {
  const rows = JSON.parse(await callProvider('anilib', 'getHome', [{}]));
  const page2 = JSON.parse(await callProvider('anilib', 'getHomePage', [rows[0].id, 2, {}]));
  assert.ok(page2.length > 0);
  assert.notEqual(page2[0].url, rows[0].items[0].url);
});
