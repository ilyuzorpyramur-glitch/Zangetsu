// RanobeLib — the novel source for Hataru.
//
// The catalogue server keeps the title, the matched RanobeLib slug and the
// chapter text; the phone asks our API for the chapter list and for the
// chapter HTML, and never touches the site itself. The text comes back
// untranslated: the reader translates it paragraph by paragraph on the phone
// and keeps the result in a local cache.
//
//   ranobelib://title/<slug>                     title → /api/v1/ranobe/chapters
//   ranobelib://chapter/<slug>/<vol>/<num>:<br>  chapter → /api/v1/ranobe/chapter

var API = 'https://82-22-53-78.sslip.io';
var SOURCE_ID = 'ranobelib';

function _json(url) {
  return fetch(url, {
    headers: { 'Accept': 'application/json' },
    timeoutMs: 30000,
  }).then(function (r) {
    if (!r.ok) throw new Error('RanobeLib: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('RanobeLib: bad JSON'); }
  });
}

function _slug(url) {
  var s = String(url || '');
  var m = s.match(/^ranobelib:\/\/title\/([^/?#]+)/);
  return m ? m[1] : null;
}

function _label(c) {
  var out = '';
  if (c.volume && c.volume !== '0') out += 'Том ' + c.volume + ' · ';
  out += 'Глава ' + (c.number || '—');
  var name = (c.name || '').trim();
  if (name) out += '. ' + name;
  return out;
}

function _num(v) {
  var n = parseFloat(String(v == null ? '' : v).replace(',', '.'));
  return isNaN(n) ? null : n;
}

function getInfo() {
  return {
    name: 'RanobeLib',
    lang: 'ru',
    baseUrl: 'https://ranobelib.me',
    logo: 'https://ranobelib.me/favicon.ico',
    type: 'novel',
    version: '1.0.0',
  };
}

async function getDetail(url) {
  var slug = _slug(url);
  if (!slug) throw new Error('ranobelib: bad url ' + url);
  var d = await _json(API + '/api/v1/ranobe/chapters?slug=' + encodeURIComponent(slug));
  var chapters = d.chapters || [];
  if (!chapters.length) throw new Error('RanobeLib: нет глав');
  var episodes = [];
  for (var i = 0; i < chapters.length; i++) {
    var c = chapters[i];
    // Most titles have a single branch and the server reports its id as
    // null. Encoding that as the word "null" produced a url the chapter
    // parser could not read (every such chapter died with "Couldn't load
    // this chapter"), so a missing branch is simply left out.
    var branch = c.branch === null || c.branch === undefined ? '' : String(c.branch);
    episodes.push({
      id: c.id,
      title: _label(c),
      number: _num(c.number),
      url: 'ranobelib://chapter/' + slug + '/' + encodeURIComponent(c.volume) +
           '/' + encodeURIComponent(c.number) + (branch ? ':' + branch : ''),
      scanlator: c.team || 'RanobeLib',
    });
  }
  return {
    id: slug,
    title: d.title || '',
    url: url,
    type: 'novel',
    sourceId: SOURCE_ID,
    episodes: episodes,
  };
}

async function getEpisodes(url) {
  var d = await getDetail(url);
  return d.episodes;
}

async function getHtmlContent(name, url) {
  // The branch segment is optional: single-branch titles carry none.
  var m = String(url || '').match(/^ranobelib:\/\/chapter\/([^/?#]+)\/([^/?#]+)\/([^:/?#]+)(?::(\d+))?/);
  if (!m) throw new Error('ranobelib: bad chapter url ' + url);
  var slug = decodeURIComponent(m[1]);
  var volume = decodeURIComponent(m[2]);
  var number = decodeURIComponent(m[3]);
  var branch = m[4];
  var d = await _json(API + '/api/v1/ranobe/chapter?slug=' + encodeURIComponent(slug) +
    '&volume=' + encodeURIComponent(volume) +
    '&number=' + encodeURIComponent(number) +
    (branch ? '&branch=' + encodeURIComponent(branch) : '') +
    // Raw text: the reader translates paragraphs on the phone and caches
    // them locally. The server-side translator stays as the fallback for a
    // network where Google is unreachable.
    '&translate=0');
  var html = d.html || '';
  if (!html) throw new Error('RanobeLib: пустая глава');
  return html;
}
