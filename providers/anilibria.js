// AniLibria provider — https://anilibria.top (API: https://anilibria.top/api/v1)
// Russian anime catalogue with official Russian titles, descriptions and
// direct HLS streams per episode (cache.libria.fun).

var SITE = 'https://anilibria.top';
var API = SITE + '/api/v1';
var SOURCE_ID = 'anilibria';
var REFERER = SITE + '/';
var LIMIT = 30;

function _headers() {
  return {
    'Referer': REFERER,
    'Accept': 'application/json',
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
  };
}

function _abs(p) {
  if (!p) return null;
  return p.indexOf('http') === 0 ? p : SITE + p;
}

function _strip(s) {
  return String(s == null ? '' : s)
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/p>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .replace(/\r/g, '')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function _json(url) {
  return fetch(url, { headers: _headers(), timeoutMs: 15000 }).then(function (r) {
    if (!r.ok) throw new Error('AniLibria: HTTP ' + r.status);
    return r.json();
  });
}

function _item(r) {
  var poster = r.poster || {};
  var opt = poster.optimized || {};
  return {
    id: String(r.id),
    title: (r.name && r.name.main) || String(r.id),
    englishTitle: (r.name && r.name.english) || null,
    cover: _abs(poster.src),
    coverHeaders: { 'Referer': REFERER },
    banner: _abs(opt.src || poster.src),
    url: 'anilibria://' + r.id,
    type: 'anime',
    year: r.year ? String(r.year) : null,
    sourceId: SOURCE_ID,
  };
}

var ROWS = [
  { id: 'fresh', title: 'Новинки', q: 'f[sorting]=FRESH_AT_DESC' },
  { id: 'ongoing', title: 'Онгоинги', q: 'f[is_ongoing]=true&f[sorting]=FRESH_AT_DESC' },
  { id: 'top', title: 'Топ по рейтингу', q: 'f[sorting]=RATING_DESC' },
  { id: 'movies', title: 'Фильмы', q: 'f[types][]=MOVIE&f[sorting]=RATING_DESC' },
];

function _row(_id) {
  for (var i = 0; i < ROWS.length; i++) if (ROWS[i].id === _id) return ROWS[i];
  return ROWS[0];
}

function _catalog(rowId, page) {
  var row = _row(rowId);
  var url = API + '/anime/catalog/releases?limit=' + LIMIT + '&page=' + (page || 1) + '&' + row.q;
  return _json(url).then(function (j) {
    var data = (j && j.data) || [];
    var out = [];
    for (var i = 0; i < data.length; i++) out.push(_item(data[i]));
    return out;
  });
}

function getInfo() {
  return {
    name: 'AniLibria',
    lang: 'ru',
    baseUrl: SITE,
    logo: SITE + '/favicon.ico',
    type: 'anime',
    version: '1.0.0',
  };
}

function search(query, page, opts) {
  var q = String(query || '').trim();
  if (!q) return Promise.resolve([]);
  var url = API + '/app/search/releases?query=' + encodeURIComponent(q) +
    '&limit=' + LIMIT + '&page=' + (page || 1);
  return _json(url).then(function (list) {
    var out = [];
    for (var i = 0; i < (list || []).length; i++) out.push(_item(list[i]));
    return out;
  });
}

function getHome(opts) {
  var jobs = [];
  for (var i = 0; i < ROWS.length; i++) {
    jobs.push(_catalog(ROWS[i].id, 1).then(function (items) {
      return items;
    }).catch(function () { return []; }));
  }
  return Promise.all(jobs).then(function (all) {
    var out = [];
    for (var i = 0; i < ROWS.length; i++) {
      if (all[i] && all[i].length) {
        out.push({ title: ROWS[i].title, id: ROWS[i].id, items: all[i] });
      }
    }
    return out;
  });
}

function getHomePage(rowId, page, opts) {
  return _catalog(rowId, page || 2);
}

function _releaseId(u) {
  var s = String(u || '').replace('anilibria://', '');
  var m = s.split('/');
  return m[0];
}

function _episodesFrom(release) {
  var eps = (release.episodes || []).slice(0);
  // Ordinal is the site's own numbering (it continues across a franchise);
  // viewers expect 1..N inside one release, so sort by ordinal and renumber.
  eps.sort(function (a, b) {
    return (a.ordinal || 0) - (b.ordinal || 0);
  });
  var list = [];
  for (var i = 0; i < eps.length; i++) {
    var e = eps[i];
    var ordinal = e.ordinal != null ? e.ordinal : (i + 1);
    var prev = e.preview || {};
    list.push({
      id: String(e.id || ordinal),
      ordinal: ordinal,
      title: 'Серия ' + (i + 1),
      number: i + 1,
      url: 'anilibria://' + release.id + '/ep/' + ordinal,
      date: e.published_at ? String(e.published_at).slice(0, 10) : null,
      thumbnail: _abs(prev.thumbnail || prev.src || prev.preview),
      runtimeMinutes: e.duration ? Math.round(e.duration / 60) : null,
    });
  }
  return list;
}

function getDetail(url, opts) {
  var id = _releaseId(url);
  return _json(API + '/anime/releases/' + id).then(function (r) {
    if (!r || !r.id) throw new Error('AniLibria: release ' + id + ' not found');
    var genres = [];
    var g = r.genres || [];
    for (var i = 0; i < g.length; i++) {
      var gname = typeof g[i] === 'string' ? g[i] : (g[i] && (g[i].name || g[i].description));
      if (gname) genres.push(String(gname));
    }
    var studios = [];
    var mem = r.members || [];
    for (var k = 0; k < mem.length; k++) {
      var m = mem[k] || {};
      if (m.role && String(m.role.value || m.role).toLowerCase() === 'studio' && m.nickname) {
        studios.push(String(m.nickname));
      }
    }
    var poster = r.poster || {};
    var opt = poster.optimized || {};
    var item = _item(r);
    return {
      id: String(r.id),
      title: item.title,
      englishTitle: item.englishTitle,
      cover: item.cover,
      coverHeaders: { 'Referer': REFERER },
      banner: _abs(opt.src || poster.src),
      url: 'anilibria://' + r.id,
      description: _strip(r.description),
      status: r.is_ongoing ? 'ongoing' : 'completed',
      genres: genres,
      studios: studios,
      year: r.year ? String(r.year) : null,
      type: 'anime',
      sourceId: SOURCE_ID,
      format: r.type ? String(r.type.description || r.type.value || '') : null,
      episodes: _episodesFrom(r),
    };
  });
}

function getEpisodes(url, opts) {
  var id = _releaseId(url);
  return _json(API + '/anime/releases/' + id).then(function (r) {
    return _episodesFrom(r);
  });
}

function _pickHls(e) {
  if (e.hls_1080) return { url: e.hls_1080, quality: '1080p' };
  if (e.hls_720) return { url: e.hls_720, quality: '720p' };
  if (e.hls_480) return { url: e.hls_480, quality: '480p' };
  return null;
}

function _clean(u) {
  // Drop the ad flag the player API sets on anonymous links; keep country param.
  return String(u).replace('isWithVideoAds=1', 'isWithVideoAds=0');
}

function getVideoSources(episodeUrl, fast) {
  var s = String(episodeUrl || '').replace('anilibria://', '');
  var parts = s.split('/');
  var releaseId = parts[0];
  var ordinal = parts.length > 2 ? parts[2] : null;
  return _json(API + '/anime/releases/' + releaseId).then(function (r) {
    var eps = r.episodes || [];
    var ep = null;
    for (var i = 0; i < eps.length; i++) {
      if (String(eps[i].ordinal) === String(ordinal)) { ep = eps[i]; break; }
    }
    if (!ep) throw new Error('AniLibria: episode ' + ordinal + ' not found');
    var out = [];
    // Every quality the release has, best first — the player picks the default,
    // the rest show up in the quality list.
    var pairs = [
      [ep.hls_1080, '1080p'],
      [ep.hls_720, '720p'],
      [ep.hls_480, '480p'],
    ];
    for (var k = 0; k < pairs.length; k++) {
      if (!pairs[k][0]) continue;
      out.push({
        url: _clean(pairs[k][0]),
        quality: pairs[k][1],
        container: 'hls',
        headers: { 'Referer': REFERER },
        kind: 'sub',
        audioLang: 'ru',
        subtitles: [],
      });
    }
    if (!out.length) throw new Error('AniLibria: no playable sources');
    return out;
  });
}
