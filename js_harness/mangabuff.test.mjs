import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('mangabuff', new URL('../providers/mangabuff.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) =>
  test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

test('getInfo is a Russian manga provider', async () => {
  const info = JSON.parse(await callProvider('mangabuff', 'getInfo', []));
  assert.equal(info.name, 'MangaBuff');
  assert.equal(info.type, 'manga');
  assert.equal(info.lang, 'ru');
  assert.equal(info.baseUrl, 'https://mangabuff.ru');
});

live('popular returns catalogue cards with posters', async () => {
  const rows = JSON.parse(await callProvider('mangabuff', 'popular', [1, {}]));
  assert.ok(rows.length > 10, 'expected a full page of cards');
  for (const r of rows) {
    assert.match(r.url, /^mangabuff:\/\/manga\/[\w-]+$/);
    assert.ok(r.title.length > 0);
    assert.match(r.cover, /^https?:\/\//);
    assert.equal(r.type, 'manga');
    assert.equal(r.sourceId, 'mangabuff');
  }
});

live('search finds a title by Russian name', async () => {
  const rows = JSON.parse(await callProvider('mangabuff', 'search', ['Магическая битва', 1, {}]));
  assert.ok(rows.length > 0, 'expected search results');
  assert.ok(rows.some((r) => /магическ/i.test(r.title)));
});

live('getDetail returns chapters (and loads past the first 100)', async () => {
  const d = JSON.parse(await callProvider('mangabuff', 'getDetail', ['mangabuff://manga/magicheskaya-bitva-modul']));
  assert.equal(d.type, 'manga');
  assert.ok(d.title.length > 0);
  assert.ok(d.episodes.length > 0, 'expected chapters');
  const first = d.episodes[0];
  assert.match(first.url, /^https:\/\/mangabuff\.ru\/manga\//);
  assert.equal(typeof first.number, 'number');

  // A 100+ chapter title exercises the /chapters/load POST (CSRF + cookies).
  const long = JSON.parse(await callProvider('mangabuff', 'getDetail', ['mangabuff://manga/klinok-rassekayushchii-demonov']));
  assert.ok(long.episodes.length > 100, 'expected the load-more branch, got ' + long.episodes.length);
});

live('getPages returns real image urls', async () => {
  const pages = JSON.parse(await callProvider('mangabuff', 'getPages', [
    'https://mangabuff.ru/manga/magicheskaya-bitva-modul/1/1',
  ]));
  assert.ok(pages.length > 5, 'expected pages');
  for (const p of pages.slice(0, 3)) {
    assert.match(p.url, /^https?:\/\/c\d+\.mangabuff\.ru\/chapters\//);
    const r = await fetch(p.url, { headers: p.headers || {} });
    assert.equal(r.status, 200);
    assert.match(r.headers.get('content-type') || '', /image\//);
  }
});
