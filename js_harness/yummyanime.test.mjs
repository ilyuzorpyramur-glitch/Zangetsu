import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('yummyanime', new URL('../providers/yummyanime.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) => test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo reports a Russian anime provider with a site logo', async () => {
  const info = JSON.parse(await callProvider('yummyanime', 'getInfo', []));
  assert.equal(info.type, 'anime');
  assert.equal(info.name, 'YummyAnime');
  assert.equal(info.lang, 'ru');
  assert.equal(info.logo, 'https://yummyanime.tv/favicon.ico');
});

live('getHome returns non-empty rows', async () => {
  const rows = JSON.parse(await callProvider('yummyanime', 'getHome', [{}]));
  assert.ok(rows.length >= 2, 'expected several rows');
  assert.ok(rows.some((r) => r.items.length >= 5), 'expected a populated row');
  const first = rows[0].items[0];
  assert.ok(first.id && first.title && first.url.startsWith('yummy://'));
});

live('search "наруто" returns results', async () => {
  const rows = JSON.parse(await callProvider('yummyanime', 'search', ['наруто', 1, {}]));
  assert.ok(rows.length > 0, 'expected results');
  assert.ok(rows.some((r) => /наруто/i.test(r.title)));
});

live('getDetail/getEpisodes return description, poster and Kodik episodes', async () => {
  const detail = JSON.parse(await callProvider('yummyanime', 'getDetail', ['yummy://70-naruto-m4.html']));
  assert.match(detail.title, /наруто/i);
  assert.match(detail.cover, /^https:\/\/yummyanime\.tv\/static\/posters\//);
  assert.ok(detail.description.length > 100, 'expected a description');
  assert.ok(detail.genres.length > 0, 'expected genres');
  assert.ok(detail.episodes.length > 0, 'expected episodes');
  assert.equal(detail.episodes[0].number, 1);
  assert.ok(detail.episodes[0].url.startsWith('yummy://ep/'));
  const eps = JSON.parse(await callProvider('yummyanime', 'getEpisodes', ['yummy://70-naruto-m4.html']));
  assert.equal(eps.length, detail.episodes.length);
});

live('getVideoSources returns a live Kodik stream for episode 1', async () => {
  const detail = JSON.parse(await callProvider('yummyanime', 'getDetail', ['yummy://70-naruto-m4.html']));
  const ep1 = detail.episodes.find((e) => e.number === 1) || detail.episodes[0];
  const sources = JSON.parse(await callProvider('yummyanime', 'getVideoSources', [ep1.url]));
  assert.ok(sources.length > 0, 'expected sources');
  const r = await fetch(sources[0].url, { headers: { Referer: 'https://kodikplayer.com/' } });
  assert.equal(r.status, 200, 'GET ' + sources[0].url);
  const body = await r.text();
  assert.match(body, /#EXTM3U/);
});
