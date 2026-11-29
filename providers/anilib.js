// AnimeLib provider — https://animelib.org (SPA + JSON API hapi.hentaicdn.org).
// Russian catalogue of anime: search, cover/description on the server-rendered
// SEO page, episode list from the API and per-episode Kodik embeds, which are
// resolved to m3u8/mp4 by the small Kodik client below.
//
// NOTE: anilib.top, named in the brief, is a dead parked host (it answers with
// nginx "index default" from 2020 and 404s /api/*). The live site behind the
// same "AnimeLib" brand is animelib.org; this provider targets it.

var SITE = 'https://animelib.org';
var API = 'https://hapi.hentaicdn.org/api';
var SITE_ID = '5';
var SOURCE_ID = 'anilib';
var REFERER = SITE + '/';
var UA = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';
var PER_PAGE = 30;

function _headers(extra) {
  var h = {
    'User-Agent': UA,
    'Referer': REFERER,
    'Site-Id': SITE_ID,
    'Accept': 'application/json, text/html;q=0.9',
  };
  if (extra) for (var k in extra) h[k] = extra[k];
  return h;
}

function _json(url) {
  return fetch(url, { headers: _headers(), timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('AnimeLib: HTTP ' + r.status + ' for ' + url);
    return r.json();
  });
}

function _get(url, headers) {
  return fetch(url, { headers: headers || _headers({ 'Accept': 'text/html' }), timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('AnimeLib: HTTP ' + r.status + ' for ' + url);
    return r.body || '';
  });
}

function _abs(p) {
  if (!p) return null;
  return /^https?:\/\//i.test(p) ? p : SITE + (p.charAt(0) === '/' ? '' : '/') + p;
}

function _strip(s) {
  return String(s == null ? '' : s)
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/p>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/\r/g, '')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function _year(s) {
  var m = String(s || '').match(/(\d{4})/);
  return m ? m[1] : null;
}

function _item(r) {
  var cover = r.cover || {};
  return {
    id: String(r.id),
    title: r.rus_name || r.name || String(r.id),
    englishTitle: r.name || r.eng_name || null,
    cover: cover.default || cover.thumbnail || cover.md || null,
    coverHeaders: { 'Referer': REFERER },
    url: 'anilib://' + (r.slug_url || r.slug || r.id),
    type: 'anime',
    year: _year(r.releaseDateString),
    status: r.status ? String(r.status.label || '') : null,
    sourceId: SOURCE_ID,
  };
}

var ROWS = [
  { id: 'popular', title: 'Популярное', q: 'sort_by=views' },
  { id: 'fresh', title: 'Свежие серии', q: 'sort_by=last_episode_at' },
  { id: 'new', title: 'Новинки каталога', q: 'sort_by=created_at' },
];

function _row(id) {
  for (var i = 0; i < ROWS.length; i++) if (ROWS[i].id === id) return ROWS[i];
  return ROWS[0];
}

function _catalog(rowId, page) {
  var row = _row(rowId);
  var url = API + '/anime?page=' + (page || 1) + '&' + row.q;
  return _json(url).then(function (j) {
    var data = (j && j.data) || [];
    var out = [];
    for (var i = 0; i < data.length; i++) out.push(_item(data[i]));
    return out;
  });
}

function getInfo() {
  return {
    name: 'AnimeLib',
    lang: 'ru',
    baseUrl: SITE,
    logo: SITE + '/static/images/logo/al/favicon.ico',
    type: 'anime',
    version: '1.0.0',
  };
}

function search(query, page, opts) {
  var q = String(query || '').trim();
  if (!q) return Promise.resolve([]);
  var url = API + '/anime?q=' + encodeURIComponent(q) + '&page=' + (page || 1);
  return _json(url).then(function (j) {
    var data = (j && j.data) || [];
    var out = [];
    for (var i = 0; i < data.length; i++) out.push(_item(data[i]));
    return out;
  });
}

function getHome(opts) {
  var jobs = [];
  for (var i = 0; i < ROWS.length; i++) {
    jobs.push(_catalog(ROWS[i].id, 1).catch(function () { return []; }));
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
  return _catalog(rowId, page);
}

function _slug(url) {
  return String(url || '').replace(/^anilib:\/\//, '').replace(/^https?:\/\/[^\/]+\/ru\/anime\//, '').replace(/\/+$/, '');
}

function _releaseId(slug) {
  var m = String(slug).match(/^(\d+)/);
  return m ? m[1] : null;
}

function _status(label) {
  var s = String(label || '').toLowerCase();
  if (s.indexOf('заверш') >= 0) return 'completed';
  if (s.indexOf('выход') >= 0 || s.indexOf('онгоинг') >= 0) return 'ongoing';
  if (s.indexOf('анонс') >= 0) return 'announced';
  return 'unknown';
}

function _episodes(list) {
  var out = [];
  for (var i = 0; i < (list || []).length; i++) {
    var e = list[i] || {};
    var n = e.item_number != null ? Number(e.item_number) : (out.length + 1);
    out.push({
      id: String(e.id),
      title: 'Серия ' + n + (e.name ? ': ' + _strip(e.name) : ''),
      number: n,
      url: 'anilib://ep/' + e.id,
      date: e.created_at ? String(e.created_at).slice(0, 10) : null,
    });
  }
  out.sort(function (a, b) { return a.number - b.number; });
  return out;
}

function _episodeList(animeId, page) {
  var url = API + '/episodes?anime_id=' + animeId + (page ? '&page=' + page : '');
  return _json(url).then(function (j) { return _episodes((j && j.data) || []); });
}

function _dl(html, label) {
  var re = new RegExp('<dt>\\s*' + label + '\\s*</dt>\\s*<dd>([\\s\\S]*?)</dd>');
  var m = html.match(re);
  return m ? _strip(m[1]) : null;
}

function getDetail(url, opts) {
  var slug = _slug(url);
  var id = _releaseId(slug);
  if (!id) return Promise.reject(new Error('AnimeLib: bad release url ' + url));
  var apiUrl = API + '/anime/' + encodeURIComponent(slug);
  var pageUrl = SITE + '/ru/anime/' + slug;
  var jobs = [ _json(apiUrl), _get(pageUrl), _episodeList(id) ];
  return Promise.all(jobs).then(function (res) {
    var r = (res[0] && res[0].data) || {};
    var html = res[1] || '';
    var base = _item(r);
    var titleM = html.match(/<h1>([\s\S]*?)<\/h1>/);
    var coverM = html.match(/<img src="(https:\/\/cover\.[^"]+)"/);
    var descM = html.match(/<h2>\s*Описание\s*<\/h2>\s*<p>([\s\S]*?)<\/p>/);
    var genres = _dl(html, 'Жанры');
    return {
      id: String(r.id || id),
      title: titleM ? _strip(titleM[1]) : base.title,
      englishTitle: base.englishTitle,
      cover: coverM ? coverM[1].replace(/&amp;/g, '&') : base.cover,
      coverHeaders: { 'Referer': REFERER },
      url: 'anilib://' + slug,
      description: descM ? _strip(descM[1]) : '',
      status: _status(_dl(html, 'Статус')),
      genres: genres ? genres.split(',').map(function (g) { return g.trim(); }).filter(function (g) { return g.length > 0; }) : [],
      studios: [],
      year: _dl(html, 'Год выпуска') || base.year,
      format: _dl(html, 'Тип'),
      type: 'anime',
      sourceId: SOURCE_ID,
      episodes: res[2] || [],
    };
  });
}

function getEpisodes(url, opts) {
  var slug = _slug(url);
  if (slug.indexOf('ep/') === 0) return Promise.resolve([]);
  var id = _releaseId(slug);
  if (!id) return Promise.reject(new Error('AnimeLib: bad release url ' + url));
  return _episodeList(id);
}

// ---------------------------------------------------------------------------
// Kodik client. AnimeLib stores one Kodik embed per dub/sub; the embed page
// signs the request, and POST /ftor answers with obfuscated (ROT18 + base64)
// stream URLs. No shared extractor is available for kodikplayer.com, so the
// small protocol lives here (and in yummyanime.js, kept self-contained).
// ---------------------------------------------------------------------------

var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function _b64(str) {
  var s = String(str).replace(/[^A-Za-z0-9+\/]/g, '');
  var out = '', i, b;
  for (i = 0; i + 3 < s.length; i += 4) {
    b = (B64.indexOf(s.charAt(i)) << 18) | (B64.indexOf(s.charAt(i + 1)) << 12) |
        (B64.indexOf(s.charAt(i + 2)) << 6) | B64.indexOf(s.charAt(i + 3));
    out += String.fromCharCode((b >> 16) & 255, (b >> 8) & 255, b & 255);
  }
  var rest = s.length - i;
  if (rest >= 2) {
    b = (B64.indexOf(s.charAt(i)) << 18) | (B64.indexOf(s.charAt(i + 1)) << 12) |
        (rest === 3 ? B64.indexOf(s.charAt(i + 2)) << 6 : 0);
    out += String.fromCharCode((b >> 16) & 255);
    if (rest === 3) out += String.fromCharCode((b >> 8) & 255);
  }
  return out;
}

function _unrot(s) {
  return String(s).replace(/[a-zA-Z]/g, function (c) {
    var code = c.charCodeAt(0) + 18;
    var limit = c <= 'Z' ? 90 : 122;
    return String.fromCharCode(code <= limit ? code : code - 26);
  });
}

function _form(obj) {
  var parts = [];
  for (var k in obj) {
    if (obj[k] == null) continue;
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(obj[k])));
  }
  return parts.join('&');
}

function _kodikExtract(embedUrl) {
  var embed = String(embedUrl || '');
  if (embed.indexOf('//') === 0) embed = 'https:' + embed;
  var path = embed.match(/\/(seria|serial|video|episode|season)\/(\d+)\/([0-9a-f]+)/i);
  if (!path) return Promise.reject(new Error('AnimeLib: unsupported Kodik url ' + embedUrl));
  var embedType = path[1].toLowerCase();
  var mediaId = path[2];
  var hash = path[3];
  var pageType = embedType === 'serial' || embedType === 'season' ? 'serial' : (embedType === 'video' ? 'video' : 'seria');
  var headers = { 'User-Agent': UA, 'Referer': REFERER };
  return fetch(embed, { headers: headers, timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('AnimeLib: Kodik HTTP ' + r.status);
    var html = r.body || '';
    var up = html.match(/var\s+urlParams\s*=\s*'(\{[\s\S]*?\})'/);
    if (!up) throw new Error('AnimeLib: Kodik page has no urlParams');
    var params;
    try { params = JSON.parse(up[1].replace(/\\'/g, "'")); }
    catch (e) { throw new Error('AnimeLib: bad Kodik urlParams'); }
    var tm = html.match(/var\s+type\s*=\s*"([^"]+)"/);
    var body = _form({
      d: params.d,
      d_sign: params.d_sign,
      pd: params.pd,
      pd_sign: params.pd_sign,
      ref: params.ref ? decodeURIComponent(params.ref) : REFERER,
      ref_sign: params.ref_sign,
      bad_user: 'false',
      cdn_is_working: '1',
      type: tm ? tm[1] : pageType,
      hash: hash,
      id: mediaId,
    });
    return fetch('https://kodikplayer.com/ftor', {
      method: 'POST',
      headers: {
        'User-Agent': UA,
        'Referer': embed,
        'Origin': 'https://kodikplayer.com',
        'X-Requested-With': 'XMLHttpRequest',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json, text/javascript, */*; q=0.01',
      },
      body: body,
      timeoutMs: 20000,
    });
  }).then(function (r) {
    var j;
    try { j = JSON.parse(r.body || 'null'); } catch (e) { j = null; }
    if (!j) throw new Error('AnimeLib: Kodik returned no JSON');
    var out = [], order = ['1080', '720', '480', '360', '240'];
    var links = j.links || {};
    for (var i = 0; i < order.length; i++) {
      var arr = links[order[i]];
      if (!arr || !arr.length) continue;
      var src = arr[0].src || '';
      if (src.indexOf('//') !== 0 && src.indexOf('http') !== 0) src = _b64(_unrot(src));
      if (src.indexOf('//') === 0) src = 'https:' + src;
      if (!/^https?:\/\//.test(src)) continue;
      out.push({
        url: src,
        quality: order[i] + 'p',
        container: /\.m3u8/.test(src) || (arr[0].type || '').indexOf('mpegURL') >= 0 ? 'hls' : 'mp4',
        headers: { 'Referer': 'https://kodikplayer.com/', 'User-Agent': UA },
        kind: 'dub',
        audioLang: 'ru',
        subtitles: [],
      });
    }
    if (!out.length && j.link) {
      var u = String(j.link).replace(/^\/\//, 'https://');
      out.push({ url: u, quality: 'auto', container: 'hls',
        headers: { 'Referer': 'https://kodikplayer.com/', 'User-Agent': UA },
        kind: 'dub', audioLang: 'ru', subtitles: [] });
    }
    if (!out.length) throw new Error('AnimeLib: Kodik returned no streams');
    return out;
  });
}

function _bestPlayer(players) {
  var best = null, bestScore = -1;
  for (var i = 0; i < (players || []).length; i++) {
    var p = players[i] || {};
    if (!p.src || String(p.src).indexOf('kodikplayer') < 0) continue;
    var kind = p.translation_type && String(p.translation_type.label || '');
    var team = p.team && String(p.team.slug || p.team.name || '');
    var score = Number(p.views || 0);
    if (kind.indexOf('Озвуч') >= 0) score += 1000000;
    if (team.toLowerCase().indexOf('anilibria') >= 0) score += 500000;
    if (score > bestScore) { bestScore = score; best = p; }
  }
  return best;
}

function getVideoSources(episodeUrl, fast) {
  var m = String(episodeUrl || '').match(/anilib:\/\/ep\/(\d+)/);
  if (!m) return Promise.reject(new Error('AnimeLib: bad episode url ' + episodeUrl));
  var epId = m[1];
  return _json(API + '/episodes/' + epId).then(function (j) {
    var ep = (j && j.data) || {};
    var p = _bestPlayer(ep.players);
    if (!p) throw new Error('AnimeLib: episode ' + epId + ' has no Kodik player');
    return _kodikExtract(p.src.indexOf('//') === 0 ? 'https:' + p.src : p.src);
  });
}
