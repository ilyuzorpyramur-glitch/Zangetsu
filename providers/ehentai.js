// E-Hentai — the 18+ manga source for Hataru.
//
// Nothing is parsed on the phone. The catalogue server keeps the galleries,
// resolves a gallery's image pages on E-Hentai (the /s/ pages that carry the
// full picture) and caches the links; this provider only relays two answers:
//
//   ehentai://gallery/<gid>/<token>   title   → /api/v1/hentai/info
//   ehentai://chapter/<gid>/<token>   gallery → /api/v1/hentai/pages
//
// One gallery is one chapter: E-Hentai publishes doujinshi as a single work
// with no volume structure, so the reader opens it as «Галерея · N стр.».

var API = 'https://82-22-53-78.sslip.io';
var SOURCE_ID = 'ehentai';

function _json(url) {
  return fetch(url, {
    headers: { 'Accept': 'application/json' },
    timeoutMs: 120000,
  }).then(function (r) {
    if (!r.ok) throw new Error('E-Hentai: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('E-Hentai: bad JSON'); }
  });
}

function _parts(url, kind) {
  var s = String(url || '');
  var m = s.match(new RegExp('^ehentai://' + kind + '/([0-9]+)/([0-9a-z]+)', 'i'));
  return m ? { gid: m[1], token: m[2] } : null;
}

function _langName(code) {
  if (code === 'ru') return 'русский';
  if (code === 'en') return 'английский';
  return 'другой язык';
}

function getInfo() {
  return {
    name: 'E-Hentai',
    lang: 'ru',
    baseUrl: 'https://e-hentai.org',
    logo: 'https://e-hentai.org/favicon.ico',
    type: 'manga',
    version: '1.0.0',
  };
}

async function getDetail(url) {
  var p = _parts(url, 'gallery');
  if (!p) throw new Error('ehentai: bad url ' + url);
  var d = await _json(API + '/api/v1/hentai/info?gid=' + p.gid);
  var pages = d.pages || 0;
  var episodes = [{
    id: p.gid + '-' + p.token,
    title: 'Галерея · ' + pages + ' стр. · ' + _langName(d.lang),
    number: 1,
    url: 'ehentai://chapter/' + p.gid + '/' + p.token,
    scanlator: 'E-Hentai',
  }];
  return {
    id: p.gid,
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
  var p = _parts(chapterUrl, 'chapter');
  if (!p) throw new Error('ehentai: bad chapter url ' + chapterUrl);
  var d = await _json(API + '/api/v1/hentai/pages?gid=' + p.gid +
    '&token=' + p.token);
  var out = [];
  for (var i = 0; i < (d.pages || []).length; i++) {
    out.push({ url: d.pages[i].url });
  }
  return out;
}
