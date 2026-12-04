// MangaDex — the manga source for Hataru.
//
// MangaDex has an open read API, so the phone talks to it directly: the
// catalogue (AniList/Shikimori) gives the MangaDex uuid, and this provider
// asks MangaDex for the chapter list and the page images itself. There is no
// catalogue server in the chain any more.
//
//   mangadex://manga/<uuid>     title   → /manga/{uuid}/feed
//   mangadex://chapter/<uuid>   chapter → /at-home/server/{uuid}
//
// The chapter list is filtered to Russian first and English second, ordered by
// volume/chapter, so the reader just prints it.

var API = 'https://api.mangadex.org';
var SOURCE_ID = 'mangadex';
var PAGE_SIZE = 500;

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
  var a = (c && c.attributes) || {};
  var num = String(a.chapter || '').trim();
  var vol = String(a.volume || '').trim();
  var out = '';
  if (vol) out += 'Том ' + vol + ' · ';
  out += 'Глава ' + (num || '—');
  var name = String(a.title || '').trim();
  if (name) out += '. ' + name;
  return out;
}

function _groupName(c) {
  var rel = (c && c.relationships) || [];
  for (var i = 0; i < rel.length; i++) {
    if (rel[i] && rel[i].type === 'scanlation_group' && rel[i].attributes) {
      return rel[i].attributes.name || 'MangaDex';
    }
  }
  return 'MangaDex';
}

function getInfo() {
  return {
    name: 'MangaDex',
    lang: 'ru',
    baseUrl: 'https://mangadex.org',
    logo: 'https://mangadex.org/img/avatar.png',
    type: 'manga',
    version: '1.1.0',
  };
}

function _feedUrl(uuid, lang) {
  return API + '/manga/' + uuid + '/feed' +
    '?limit=' + PAGE_SIZE +
    '&translatedLanguage%5B%5D=' + lang +
    '&order%5Bvolume%5D=asc&order%5Bchapter%5D=asc' +
    '&includeExternalUrl=0' +
    '&includes%5B%5D=scanlation_group';
}

async function _chapters(uuid) {
  var ru = await _json(_feedUrl(uuid, 'ru')).catch(function () { return null; });
  var list = (ru && ru.data) || [];
  if (!list.length) {
    var en = await _json(_feedUrl(uuid, 'en'));
    list = (en && en.data) || [];
  }
  return list;
}

async function _mangaTitle(uuid) {
  try {
    var d = await _json(API + '/manga/' + uuid);
    var t = (d && d.data && d.data.attributes && d.data.attributes.title) || {};
    return t.ru || t.en || '';
  } catch (e) {
    return '';
  }
}

async function getDetail(url) {
  var comic = String(url || '').match(/^mangadex:\/\/comic\/([0-9a-f-]{36})/i);
  var uuid = comic ? comic[1] : _uuid(url, 'manga');
  if (!uuid) throw new Error('mangadex: bad url ' + url);
  var chapters = await _chapters(uuid);
  if (!chapters.length) throw new Error('MangaDex: нет глав');
  var episodes = [];
  for (var i = 0; i < chapters.length; i++) {
    var c = chapters[i];
    var a = c.attributes || {};
    var num = parseFloat(String(a.chapter || '').replace(',', '.'));
    episodes.push({
      id: c.id,
      title: _label(c),
      number: isNaN(num) ? null : num,
      url: 'mangadex://chapter/' + c.id,
      date: a.publishAt || null,
      scanlator: _groupName(c),
    });
  }
  return {
    id: uuid,
    title: await _mangaTitle(uuid),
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
  var d = await _json(API + '/at-home/server/' + uuid);
  var base = d.baseUrl || 'https://uploads.mangadex.org';
  var hash = (d.chapter && d.chapter.hash) || '';
  var files = (d.chapter && d.chapter.data) || [];
  var out = [];
  for (var i = 0; i < files.length; i++) {
    out.push({ url: base + '/data/' + hash + '/' + files[i] });
  }
  if (!out.length) {
    var saver = (d.chapter && d.chapter.dataSaver) || [];
    for (var j = 0; j < saver.length; j++) {
      out.push({ url: base + '/data-saver/' + hash + '/' + saver[j] });
    }
  }
  if (!out.length) throw new Error('MangaDex: нет страниц');
  return out;
}
