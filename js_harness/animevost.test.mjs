import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('animevost', new URL('../providers/animevost.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) => test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo reports a Russian anime provider with a site logo', async () => {
  const info = JSON.parse(await callProvider('animevost', 'getInfo', []));
  assert.equal(info.type, 'anime');
  assert.equal(info.name, 'AnimeVost');
  assert.equal(info.lang, 'ru');
  assert.match(info.logo, /^https:\/\/animevost\.org\/.+\.(ico|png|svg)$/);
});

live('getHome returns non-empty rows', async () => {
  const rows = JSON.parse(await callProvider('animevost', 'getHome', [{}]));
  assert.ok(rows.length >= 2, 'expected several rows');
  assert.ok(rows.every((r) => typeof r.title === 'string' && Array.isArray(r.items)));
  assert.ok(rows.some((r) => r.items.length >= 5), 'expected a populated row');
  const first = rows[0].items[0];
  assert.ok(first.id && first.title && first.url.startsWith('animevost://'));
  assert.equal(first.type, 'anime');
});

live('search "наруто" returns results', async () => {
  const rows = JSON.parse(await callProvider('animevost', 'search', ['наруто', 1, {}]));
  assert.ok(rows.length > 0, 'expected results');
  assert.ok(rows.some((r) => /наруто/i.test(r.title)));
  assert.ok(rows[0].url.startsWith('animevost://'));
});

live('getDetail/getEpisodes return description, poster and episode list', async () => {
  const rows = JSON.parse(await callProvider('animevost', 'search', ['наруто', 1, {}]));
  const naruto = rows.find((r) => r.url.includes('/tv/7-naruto1.html')) || rows[0];
  const detail = JSON.parse(await callProvider('animevost', 'getDetail', [naruto.url]));
  assert.ok(detail.title && /наруто/i.test(detail.title));
  assert.match(detail.cover, /^https:\/\/animevost\.org\/uploads\//);
  assert.ok(detail.description.length > 100, 'expected a description');
  assert.ok(detail.episodes.length > 0, 'expected episodes');
  const eps = JSON.parse(await callProvider('animevost', 'getEpisodes', [naruto.url]));
  assert.equal(eps.length, detail.episodes.length);
  assert.ok(eps[0].number === 1 && eps[0].url.startsWith('animevost://ep/'));
});

live('getVideoSources returns a live mp4 for episode 1', async () => {
  const rows = JSON.parse(await callProvider('animevost', 'search', ['наруто', 1, {}]));
  const naruto = rows.find((r) => r.url.includes('/tv/7-naruto1.html')) || rows[0];
  const detail = JSON.parse(await callProvider('animevost', 'getDetail', [naruto.url]));
  const ep1 = detail.episodes.find((e) => e.number === 1) || detail.episodes[0];
  const sources = JSON.parse(await callProvider('animevost', 'getVideoSources', [ep1.url]));
  assert.ok(sources.length > 0, 'expected sources');
  for (const s of sources) {
    assert.match(s.url, /^https?:\/\/.+\.mp4\?/);
    assert.equal(s.container, 'mp4');
    assert.equal(s.headers.Referer, 'https://animevost.org/');
    const head = await fetch(s.url, { method: 'HEAD', headers: { Referer: 'https://animevost.org/' } });
    assert.equal(head.status, 200, 'HEAD ' + s.url);
    assert.match(head.headers.get('content-type') || '', /video\/mp4/);
  }
});

live('getHomePage serves page 2 of a row', async () => {
  const rows = JSON.parse(await callProvider('animevost', 'getHome', [{}]));
  const page2 = JSON.parse(await callProvider('animevost', 'getHomePage', [rows[0].id, 2, {}]));
  assert.ok(page2.length > 0);
  assert.notEqual(page2[0].url, rows[0].items[0].url);
});
