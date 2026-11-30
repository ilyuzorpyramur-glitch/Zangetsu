import { test } from 'node:test';
import assert from 'node:assert/strict';
import { loadProvider, callProvider } from './host.mjs';

loadProvider('ranobelib', new URL('../providers/ranobelib.js', import.meta.url));

const LIVE = process.env.RUN_LIVE === '1';
const live = (name, fn) =>
  test(name, { skip: LIVE ? false : 'set RUN_LIVE=1 to run network test' }, fn);

const TITLE = 'ranobelib://title/omniscient-readers-viewpoint-novel';

test('getInfo is a novel provider', async () => {
  const info = JSON.parse(await callProvider('ranobelib', 'getInfo', []));
  assert.equal(info.name, 'RanobeLib');
  assert.equal(info.type, 'novel');
  assert.equal(info.lang, 'ru');
});

live('getDetail returns the chapter list from our server', async () => {
  const d = JSON.parse(await callProvider('ranobelib', 'getDetail', [TITLE]));
  assert.equal(d.type, 'novel');
  assert.ok(d.episodes.length > 100, 'expected chapters');
  const first = d.episodes[0];
  assert.match(first.url, /^ranobelib:\/\/chapter\/[^/]+\/[^/]+\/[^:]+:\d+$/);
  assert.ok(first.title.includes('Глава'), first.title);
});

live('getHtmlContent returns chapter HTML', async () => {
  const d = JSON.parse(await callProvider('ranobelib', 'getDetail', [TITLE]));
  const ch = d.episodes[5];
  const html = await callProvider('ranobelib', 'getHtmlContent', [ch.title, ch.url]);
  assert.ok(html.length > 500, 'chapter text expected');
  assert.ok(html.includes('<p>'), 'paragraphs expected');
});
