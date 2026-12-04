// MangaLib — the largest Russian manga base (manga, manhwa, manhua).
//
// The site geoblocks our catalogue server (DDoS-Guard answers "is not
// available" from an Icelandic IP, and Russian sources ban server IPs), so —
// exactly like Alloha for films — the phone is what talks to it. Everything
// below is an API call, no HTML is parsed:
//
//   search   GET api.mangalib.me/api/manga?q=&limit=20&site_id[]=1
//   details  GET api.mangalib.me/api/manga/<slug>/chapters
//   pages    GET api.mangalib.me/api/manga/<slug>/chapter?volume=&number=
//   images   https://img2.mixlib.me + the page's own relative url
//
// The API needs the site's Referer/Origin (without them DDoS-Guard answers
// 403), and answers JSON to a normal browser User-Agent. Requests are made one
// at a time — a reader never needs a burst, and bursts are what get a phone
// banned.
//
// Chapters sold as early access (`bundle_id`) are left out: Hataru does not
// buy chapters, and a chapter that cannot be opened must not be listed.

var SOURCE_ID = 'mangalib';
var SITE = 'https://mangalib.me';
var API = 'https://api.mangalib.me/api';
var IMG = 'https://img2.mixlib.me';
var UA = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

function _headers() {
  return {
    'User-Agent': UA,
    'Accept': 'application/json, text/plain, */*',
    'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
    'Referer': SITE + '/',
    'Origin': SITE,
    'X-Requested-With': 'XMLHttpRequest',
  };
}

function _json(url) {
  return fetch(url, { headers: _headers(), timeoutMs: 20000 }).then(function (r) {
    if (r.status === 403) throw new Error('MangaLib: сайт закрыт для этого IP (403)');
    if (!r.ok) throw new Error('MangaLib: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('MangaLib: bad JSON'); }
  });
}

function _year(s) {
  var m = /(?:19|20)\d{2}/.exec(String(s || ''));
  return m ? parseInt(m[0], 10) : null;
}

function _slugOf(url) {
  var s = String(url || '');
  var m = s.match(/^mangalib:\/\/manga\/([^\/?#]+)/);
  if (m) return decodeURIComponent(m[1]);
  m = s.match(/mangalib\.me\/ru\/manga\/([^\/?#]+)/);
  return m ? decodeURIComponent(m[1]) : null;
}

function _cover(c) {
  if (!c) return null;
  return c.md || c.default || c.thumbnail || null;
}

function _item(r) {
  var poster = _cover(r.cover);
  return {
    id: r.slug,
    title: r.rus_name || r.name || r.slug,
    englishTitle: r.eng_name || (r.name !== r.rus_name ? r.name : null),
    cover: poster,
    coverHeaders: poster ? { 'Referer': SITE + '/' } : null,
    url: 'mangalib://manga/' + r.slug,
    type: 'manga',
    year: _year(r.releaseDateString) == null ? null : String(_year(r.releaseDateString)),
    sourceId: SOURCE_ID,
  };
}

function getInfo() {
  return {
    name: 'MangaLib',
    lang: 'ru',
    baseUrl: SITE,
    logo: SITE + '/favicon.ico',
    type: 'manga',
    version: '1.0.0',
  };
}

// By name. The app calls this with the Russian title first, then the
// original/English ones, so the query is whatever the catalogue knows.
async function search(query, page) {
  var q = String(query || '').trim();
  if (q.length < 2) return [];
  var p = page || 1;
  var url = API + '/manga?q=' + encodeURIComponent(q) + '&limit=20' +
    (p > 1 ? '&page=' + p : '') + '&site_id%5B%5D=1';
  var j = await _json(url);
  var data = (j && j.data) || [];
  var out = [];
  for (var i = 0; i < data.length; i++) out.push(_item(data[i]));
  return out;
}

function _label(c) {
  var num = String(c.number || '').trim();
  var vol = String(c.volume == null ? '' : c.volume).trim();
  var out = '';
  if (vol && vol !== '0') out += 'Том ' + vol + ' · ';
  out += 'Глава ' + (num || '—');
  var name = String(c.name || '').trim();
  if (name) out += '. ' + name;
  return out;
}

function _team(c) {
  var b = (c.branches || [])[0] || {};
  var t = (b.teams || [])[0] || {};
  return t.name || 'MangaLib';
}

async function getDetail(url) {
  var slug = _slugOf(url);
  if (!slug) throw new Error('mangalib: bad url ' + url);
  // The card's own fields (Russian name, year) come first: the app compares
  // them with its catalogue entry before trusting this slug, and a same-name
  // sequel from another year must be caught here.
  var meta = null;
  try {
    var mj = await _json(API + '/manga/' + encodeURIComponent(slug));
    meta = (mj && mj.data) || null;
  } catch (e) { meta = null; }
  var j = await _json(API + '/manga/' + encodeURIComponent(slug) + '/chapters');
  var data = (j && j.data) || [];
  var episodes = [];
  for (var i = 0; i < data.length; i++) {
    var c = data[i];
    // Bought-only chapters: no reading without paying, so they are not listed.
    if (c.bundle_id) continue;
    var vol = String(c.volume == null ? '' : c.volume).replace(/^0$/, '');
    var num = String(c.number == null ? '' : c.number);
    var fnum = parseFloat(num.replace(',', '.'));
    episodes.push({
      id: String(c.id),
      title: _label(c),
      number: isFinite(fnum) ? fnum : null,
      url: 'mangalib://chapter/' + slug + '/' + (vol || '0') + '/' + num,
      date: (c.branches && c.branches[0] && c.branches[0].created_at) || null,
      scanlator: _team(c),
    });
  }
  if (!episodes.length) throw new Error('MangaLib: нет глав');
  var poster = meta ? _cover(meta.cover) : null;
  return {
    id: slug,
    title: (meta && (meta.rus_name || meta.name)) || slug,
    url: 'mangalib://manga/' + slug,
    cover: poster,
    coverHeaders: poster ? { 'Referer': SITE + '/' } : null,
    description: meta ? String(meta.description || '').replace(/<[^>]+>/g, '').trim() : undefined,
    year: (meta && _year(meta.releaseDateString)) ? String(_year(meta.releaseDateString)) : null,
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
  var m = String(chapterUrl || '').match(
    /^mangalib:\/\/chapter\/([^\/?#]+)\/([^\/?#]*)\/(.*)$/);
  if (!m) throw new Error('mangalib: bad chapter url ' + chapterUrl);
  var slug = decodeURIComponent(m[1]);
  var vol = m[2] && m[2] !== '0' ? m[2] : '0';
  var num = decodeURIComponent(m[3]);
  var url = API + '/manga/' + encodeURIComponent(slug) + '/chapter?number=' +
    encodeURIComponent(num) + '&volume=' + encodeURIComponent(vol);
  var j = await _json(url);
  var pages = (j && j.data && j.data.pages) || [];
  var out = [];
  for (var i = 0; i < pages.length; i++) {
    var p = pages[i] || {};
    var src = String(p.url || '');
    if (!src) continue;
    // `//manga/…` is the CDN path, not a host — img2 serves the pictures.
    if (src.indexOf('//') === 0) src = IMG + src.substring(1);
    else if (src.charAt(0) === '/') src = IMG + src;
    if (!/^https?:\/\//i.test(src)) continue;
    out.push({ url: src, headers: { 'User-Agent': UA, 'Referer': SITE + '/' } });
  }
  if (!out.length) throw new Error('MangaLib: пустая глава');
  return out;
}
