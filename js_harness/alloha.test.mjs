import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('alloha', new URL('../providers/alloha.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) => test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo is a Russian film/series provider', async () => {
  const info = JSON.parse(await callProvider('alloha', 'getInfo', []));
  assert.equal(info.type, 'movie');
  assert.equal(info.name, 'Alloha');
  assert.equal(info.lang, 'ru');
});

// TMDb numbers films and series separately: id 615 is both «Страсти Христовы»
// (film) and «Футурама» (series). The catalogue's IMDb id is what keeps them
// apart — before it, one half of every such pair played the other's video.
live('a series is addressed by its IMDb id, not the shared TMDb number', async () => {
  const rows = JSON.parse(await callProvider('alloha', 'search', ['Футурама', 1, {}]));
  const hit = rows.find((r) => /футурама/i.test(r.title));
  assert.ok(hit, 'expected a Futurama card');
  assert.equal(hit.url, 'alloha://imdb/tt0149460');
  const d = JSON.parse(await callProvider('alloha', 'getDetail', [hit.url]));
  assert.ok(d.episodes.length > 0, 'expected a season listing');
  assert.match(d.title, /футурама/i);
});

live('the film sharing that TMDb number resolves to the film', async () => {
  const rows = JSON.parse(await callProvider('alloha', 'search', ['Страсти Христовы', 1, {}]));
  const hit = rows.find((r) => /страсти христовы/i.test(r.title));
  assert.ok(hit, 'expected the film card');
  assert.equal(hit.url, 'alloha://imdb/tt0335345');
  const d = JSON.parse(await callProvider('alloha', 'getDetail', [hit.url]));
  assert.match(d.title, /страсти христовы/i);
});
