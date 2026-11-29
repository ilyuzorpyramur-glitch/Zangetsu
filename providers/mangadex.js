// MangaDex — the manga source for Hataru.
//
// Unlike MangaBuff, nothing here is parsed: MangaDex has an open API, so the
// catalogue server resolves the title, keeps the chapter list and asks
// MangaDex for image links; this provider only relays those answers. The phone
// talks to our catalogue, never to the site.
//
//   mangadex://manga/<uuid>     title  → our /api/v1/manga/chapters
//   mangadex://chapter/<uuid>   chapter → our /api/v1/manga/pages
//
// The chapter list arrives ordered (volume, chapter) and already filtered to
// one language, so the reader just prints it.

var API = 'https://82-22-53-78.sslip.io';
var SOURCE_ID = 'mangadex';

function _json(url) {
  return fetch(url, {
    headers: { 'Accept': 'application/json' },
    timeoutMs: 25000,
  }).then(function (r) {
    if (!r.ok) throw new Error('MangaDex: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('MangaDex: bad JSON'); }
  });
}

function _uuid(url, kind) {
  var s = String(url || '');
  var m = s.match(new RegExp('^mangadex://' + kind + '/([0-9a-f-]{36})', 'i'));
  return m ? m[1] : null;
}

function _label(c) {
  var num = (c.number || '').trim();
  var vol = (c.volume || '').trim();
  var out = '';
  if (vol) out += 'Том ' + vol + ' · ';
  out += 'Глава ' + (num || '—');
  var name = (c.title || '').trim();
  if (name) out += '. ' + name;
  return out;
}

function getInfo() {
  return {
    name: 'MangaDex',
    lang: 'ru',
    baseUrl: 'https://mangadex.org',
    logo: 'https://mangadex.org/img/avatar.png',
    type: 'manga',
    version: '1.0.0',
  };
}

async function getDetail(url) {
  var uuid = _uuid(url, 'manga');
  if (!uuid) throw new Error('mangadex: bad url ' + url);
  var d = await _json(API + '/api/v1/manga/chapters?uuid=' + uuid);
  var chapters = d.chapters || [];
  if (!chapters.length) throw new Error('MangaDex: нет глав');
  var episodes = [];
  for (var i = 0; i < chapters.length; i++) {
    var c = chapters[i];
    var num = parseFloat(String(c.number || '').replace(',', '.'));
    episodes.push({
      id: c.id,
      title: _label(c),
      number: isNaN(num) ? null : num,
      url: 'mangadex://chapter/' + c.id,
      date: c.date || null,
      scanlator: c.group || 'MangaDex',
    });
  }
  return {
    id: uuid,
    title: d.title || '',
    url: url,
    type: 'manga',
    sourceId: SOURCE_ID,
    episodes: episodes,
  };
}

async function getEpisodes(url) {
  var d = await getDetail(url);
  return d.episodes;
}

async function getPages(chapterUrl) {
  var uuid = _uuid(chapterUrl, 'chapter');
  if (!uuid) throw new Error('mangadex: bad chapter url ' + chapterUrl);
  var d = await _json(API + '/api/v1/manga/pages?chapter=' + uuid);
  var out = [];
  for (var i = 0; i < (d.pages || []).length; i++) {
    out.push({ url: d.pages[i].url });
  }
  return out;
}
