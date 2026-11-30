import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('ehentai', new URL('../providers/ehentai.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) =>
  test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

const GALLERY = 'ehentai://gallery/4308461/0f84bcd24a';

test('getInfo is an 18+ manga provider', async () => {
  const info = JSON.parse(await callProvider('ehentai', 'getInfo', []));
  assert.equal(info.name, 'E-Hentai');
  assert.equal(info.type, 'manga');
});

live('getDetail turns a gallery into one chapter from our server', async () => {
  const d = JSON.parse(await callProvider('ehentai', 'getDetail', [GALLERY]));
  assert.equal(d.type, 'manga');
  assert.equal(d.episodes.length, 1);
  assert.match(d.episodes[0].url, /^ehentai:\/\/chapter\/4308461\//);
  assert.match(d.episodes[0].title, /Галерея · \d+ стр\./);
});

live('getPages returns real image urls', async () => {
  const pages = JSON.parse(
    await callProvider('ehentai', 'getPages', [
      'ehentai://chapter/4308461/0f84bcd24a',
    ]),
  );
  assert.ok(pages.length > 5, 'expected pages');
  const r = await fetch(pages[0].url);
  assert.equal(r.status, 200);
  assert.match(r.headers.get('content-type') || '', /image\//);
});
