import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('mangadex', new URL('../providers/mangadex.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) =>
  test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

const MANGA = 'mangadex://manga/a77742b1-befd-49a4-bff5-1ad4e6b0ef7b';

test('getInfo is a manga provider', async () => {
  const info = JSON.parse(await callProvider('mangadex', 'getInfo', []));
  assert.equal(info.name, 'MangaDex');
  assert.equal(info.type, 'manga');
  assert.equal(info.lang, 'ru');
});

live('getDetail returns an ordered chapter list from our server', async () => {
  const d = JSON.parse(await callProvider('mangadex', 'getDetail', [MANGA]));
  assert.equal(d.type, 'manga');
  assert.ok(d.episodes.length > 10, 'expected chapters');
  const first = d.episodes[0];
  assert.match(first.url, /^mangadex:\/\/chapter\/[0-9a-f-]{36}$/);
  assert.ok(first.title.startsWith('Том 1 · Глава 1'), first.title);
  assert.equal(typeof first.number, 'number');
  assert.ok(d.episodes[1].number > first.number, 'chapters must be ascending');
});

live('getPages returns real image urls', async () => {
  const d = JSON.parse(await callProvider('mangadex', 'getDetail', [MANGA]));
  const pages = JSON.parse(
    await callProvider('mangadex', 'getPages', [d.episodes[0].url]),
  );
  assert.ok(pages.length > 5, 'expected pages');
  assert.match(pages[0].url, /^https?:\/\//);
  const r = await fetch(pages[0].url);
  assert.equal(r.status, 200);
  assert.match(r.headers.get('content-type') || '', /image\//);
});
