// AnimeVost provider — https://animevost.org (DataLife Engine, HTML).
// Russian dub catalogue: continuous releases, one page per title and a
// per-episode player. The player page (frame5.php) embeds signed direct MP4
// links (miskuzi.link / trn.su); older titles use the same host with SD links.
// Those links carry a short-lived md5 + expiry, so they are resolved on every
// getVideoSources call and never cached here.

var SITE = 'https://animevost.org';
var SOURCE_ID = 'animevost';
var REFERER = SITE + '/';
// Desktop UA on purpose: animevost serves a stripped mobile theme (class "post",
// no episode player script) to Android clients; the desktop page is the one the
// parser below is written against.
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

function _headers(extra) {
  var h = { 'User-Agent': UA, 'Referer': REFERER, 'Accept': 'text/html,application/xhtml+xml' };
  if (extra) for (var k in extra) h[k] = extra[k];
  return h;
}

function _get(url, headers) {
  return fetch(url, { headers: headers || _headers(), timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('AnimeVost: HTTP ' + r.status + ' for ' + url);
    return r.body || '';
  });
}

function _abs(p) {
  if (!p) return null;
  if (/^https?:\/\//i.test(p)) return p;
  if (p.indexOf('//') === 0) return 'https:' + p;
  return SITE + (p.charAt(0) === '/' ? '' : '/') + p;
}

function _text(s) {
  return htmlText(s || '').replace(/\s+/g, ' ').trim();
}

function _num(id) {
  return String(id == null ? '' : id).replace(/[^0-9]/g, '');
}

// "animevost://tip/tv/4052-....html" -> absolute page URL.
function _pageUrl(url) {
  var s = String(url || '').replace(/^animevost:\/\//, '');
  if (/^https?:\/\//i.test(s)) return s;
  return SITE + '/' + s.replace(/^\/+/, '');
}

// One DLE "shortstory" block -> catalogue item.
function _blockItem(block) {
  var link = block.match(/<h2>\s*<a href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/);
  if (!link) return null;
  var href = _abs(link[1]);
  var title = _text(link[2]);
  if (!href || !title) return null;
  var idm = href.match(/\/(\d+)-[^\/]*\.html/);
  var img = block.match(/<img class="imgRadius" src="([^"]+)"/);
  var year = block.match(/Год выхода:\s*<\/strong>\s*(\d{4})/);
  var desc = block.match(/Описание:\s*<\/strong>([\s\S]*?)<\/p>/);
  return {
    id: idm ? idm[1] : href,
    title: title,
    cover: img ? _abs(img[1].replace(/&amp;/g, '&')) : null,
    coverHeaders: { 'Referer': REFERER },
    url: 'animevost://' + (idm ? href.replace(SITE + '/', '') : href),
    type: 'anime',
    year: year ? year[1] : null,
    description: desc ? _text(desc[1]) : null,
    sourceId: SOURCE_ID,
  };
}

function _items(html) {
  var out = [];
  var parts = String(html || '').split('<div class="shortstory">');
  for (var i = 1; i < parts.length; i++) {
    var item = _blockItem(parts[i]);
    if (item) out.push(item);
  }
  return out;
}

var ROWS = [
  { id: 'fresh', title: 'Новинки', path: '/' },
  { id: 'ongoing', title: 'Онгоинги', path: '/ongoing/' },
  { id: 'tv', title: 'ТВ-сериалы', path: '/tip/tv/' },
  { id: 'movies', title: 'Полнометражные фильмы', path: '/tip/polnometrazhnyy-film/' },
];

function _row(id) {
  for (var i = 0; i < ROWS.length; i++) if (ROWS[i].id === id) return ROWS[i];
  return ROWS[0];
}

function _rowPage(rowId, page) {
  var row = _row(rowId);
  var p = Number(page || 1);
  var url = SITE + row.path + (p > 1 ? 'page/' + p + '/' : '');
  return _get(url).then(_items);
}

function getInfo() {
  return {
    name: 'AnimeVost',
    lang: 'ru',
    baseUrl: SITE,
    logo: SITE + '/apple-touch-icon.png',
    type: 'anime',
    version: '1.0.0',
  };
}

function getHome(opts) {
  var jobs = [];
  for (var i = 0; i < ROWS.length; i++) {
    jobs.push(_rowPage(ROWS[i].id, 1).catch(function () { return []; }));
  }
  return Promise.all(jobs).then(function (all) {
    var out = [];
    for (var i = 0; i < ROWS.length; i++) {
      if (all[i] && all[i].length) out.push({ title: ROWS[i].title, id: ROWS[i].id, items: all[i] });
    }
    return out;
  });
}

function getHomePage(rowId, page, opts) {
  return _rowPage(rowId, page);
}

function search(query, page, opts) {
  var q = String(query || '').trim();
  if (!q) return Promise.resolve([]);
  // DLE search has a single page of ~10 results; the site ignores &page.
  var url = SITE + '/index.php?do=search&subaction=search&story=' + encodeURIComponent(q);
  return _get(url).then(_items);
}

function _episodesFrom(html) {
  var m = html.match(/var\s+data\s*=\s*\{([\s\S]*?)\};/);
  if (!m) return [];
  var re = /"([^"]*?(\d+)\s*серия[^"]*)"\s*:\s*"(\d+)"/g;
  var out = [], seen = {}, hit;
  while ((hit = re.exec(m[1])) !== null) {
    var label = hit[1];
    var num = Number(hit[2]);
    var epId = hit[3];
    if (seen[epId]) continue;
    seen[epId] = 1;
    out.push({
      id: epId,
      title: label,
      number: num,
      url: 'animevost://ep/' + epId + '/' + num,
    });
  }
  out.sort(function (a, b) { return a.number - b.number; });
  return out;
}

function _dl(html, label) {
  var re = new RegExp('<dt>\\s*' + label + '\\s*</dt>\\s*<dd>([\\s\\S]*?)</dd>');
  var m = html.match(re);
  return m ? _text(m[1]) : null;
}

function _genreList(s) {
  if (!s) return [];
  return String(s).split(',').map(function (x) { return x.trim(); }).filter(function (x) { return x.length > 0; });
}

function getDetail(url, opts) {
  var page = _pageUrl(url);
  return _get(page).then(function (html) {
    var titleM = html.match(/<div class="shortstoryHead">\s*<h1>\s*([\s\S]*?)<\/h1>/);
    var title = titleM ? _text(titleM[1]) : null;
    if (!title) throw new Error('AnimeVost: title page not recognised');
    var img = html.match(/<img class="imgRadius" src="([^"]+)"/);
    var yearM = html.match(/Год выхода:\s*<\/strong>\s*(\d{4})/);
    var genreM = html.match(/Жанр:\s*<\/strong>\s*([^<]+)</);
    var typeM = html.match(/Тип:\s*<\/strong>\s*([^<]+)</);
    var descM = html.match(/itemprop="description"[^>]*>([\s\S]*?)<\/span>/);
    var status = /ongoing/.test(page) ? 'ongoing' : 'completed';
    var idm = page.match(/\/(\d+)-[^\/]*\.html/);
    return {
      id: idm ? idm[1] : page,
      title: title,
      cover: img ? _abs(img[1].replace(/&amp;/g, '&')) : null,
      coverHeaders: { 'Referer': REFERER },
      url: 'animevost://' + page.replace(SITE + '/', ''),
      description: descM ? htmlText(descM[1]).replace(/\s*\n\s*/g, '\n').trim() : '',
      status: status,
      genres: _genreList(genreM ? _text(genreM[1]) : null),
      studios: [],
      year: yearM ? yearM[1] : null,
      format: typeM ? _text(typeM[1]) : null,
      type: 'anime',
      sourceId: SOURCE_ID,
      episodes: _episodesFrom(html),
    };
  });
}

function getEpisodes(url, opts) {
  return getDetail(url, opts).then(function (d) { return d.episodes; });
}

// frame5.php holds the signed MP4 list. New releases expose `WEBSEEDS`, older
// ones build a Playerjs `file` string with "[SD (480p)]url or url" pairs. Both
// carry a per-request md5/expiry and an optional ip= pin to the caller.
function _mp4Urls(html) {
  var h = String(html || '').replace(/&amp;/g, '&');
  var re = /https?:\/\/[^\s"'<>,\]]+\.mp4\?[^\s"'<>,\]]+/g;
  var seen = {}, out = [], m;
  while ((m = re.exec(h)) !== null) {
    var u = m[0];
    var base = u.replace(/[&?](ip|wsn)=[^&]*/g, '');
    if (seen[base]) continue;
    seen[base] = 1;
    out.push({ url: u, quality: /\/720\//.test(base) ? '720p' : '480p', base: base });
  }
  return out;
}

function _pick(cands, quality) {
  for (var i = 0; i < cands.length; i++) {
    if (cands[i].quality !== quality) continue;
    var withIp = cands[i].url.indexOf('ip=') >= 0;
    // Prefer the ip-pinned variant: the site hands out both and the pinned one
    // is the one its own player probes first.
    for (var k = 0; k < cands.length; k++) {
      if (cands[k].base === cands[i].base && cands[k].url.indexOf('ip=') >= 0) return cands[k];
    }
    if (withIp) return cands[i];
    return cands[i];
  }
  return null;
}

function _probe(url) {
  return fetch(url, { method: 'HEAD', headers: { 'User-Agent': UA, 'Referer': REFERER }, timeoutMs: 10000 })
    .then(function (r) { return r.ok; })
    .catch(function () { return false; });
}

function getVideoSources(episodeUrl, fast) {
  var m = String(episodeUrl || '').match(/animevost:\/\/ep\/(\d+)/);
  var epId = m ? m[1] : _num(episodeUrl);
  if (!epId) return Promise.reject(new Error('AnimeVost: bad episode url ' + episodeUrl));
  var frame = SITE + '/frame5.php?play=' + epId;
  return _get(frame, _headers({ 'Referer': REFERER })).then(function (html) {
    var cands = _mp4Urls(html);
    if (!cands.length) {
      // getlink.php is the old fallback; its host may be gone, so only try when
      // the player page gave us nothing.
      return _get(SITE + '/getlink.php?id=' + epId, _headers({ 'Referer': REFERER })).then(_mp4Urls);
    }
    return cands;
  }).then(function (all) {
    if (!all || !all.length) throw new Error('AnimeVost: no mp4 links for episode ' + epId);
    var picks = [];
    var q720 = _pick(all, '720p'), q480 = _pick(all, '480p');
    if (q720) picks.push(q720);
    if (q480 && (!q720 || q480.base !== q720.base)) picks.push(q480);
    // Keep the first live link of each quality; HEAD is cheap and drops the
    // stale-hd links the old player still advertises.
    var checks = picks.map(function (p) {
      return _probe(p.url).then(function (ok) { return ok ? p : null; });
    });
    return Promise.all(checks);
  }).then(function (checked) {
    var out = [];
    for (var i = 0; i < checked.length; i++) {
      var p = checked[i];
      if (!p) continue;
      out.push({
        url: p.url,
        quality: p.quality,
        container: 'mp4',
        headers: { 'Referer': REFERER, 'User-Agent': UA },
        kind: 'dub',
        audioLang: 'ru',
        subtitles: [],
      });
    }
    if (!out.length) throw new Error('AnimeVost: no playable mp4 for this episode');
    return out;
  });
}
