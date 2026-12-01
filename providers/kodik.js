// Kodik provider — the aggregator behind almost every Russian anime dub.
//
// One `kodik-api.com/search` call by MAL id returns every translation the
// catalogue holds (AniDUB, AniLibria, Studio Band, SHIZA, 2x2, subtitles …),
// and `kodikplayer.com/ftor` answers per translation with every quality
// (240p … 1080p) as an HLS playlist. The player's Sources sheet then lists
// each dub × quality, so the viewer gets the full set, not one studio.
//
// Episode urls:
//   kodik://mal/<mal_id>                     title
//   kodik://id/<kodik_id>                    title without a MAL/Shikimori id
//   kodik://mdl/<mydramalist slug>           drama/lakorn (MDL id, as Kodik's
//                                            own `mdl_id` field)
//   kodik://mal/<mal_id>/s<season>/e<number> episode
//
// The API token belongs to the AniLabX client (a reverse-engineered copy of
// its Kodik token); it is the same credential every Kodik embed ships with.

var API = 'https://kodik-api.com/search';
var PLAYER = 'https://kodikplayer.com';
var TOKEN = ['54eb773d', '434f45f4', 'c9bb462b', 'c3ce0342'].join('');
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36';
var SOURCE_ID = 'kodik';
var CACHE_TTL = 10 * 60 * 1000;      // catalogue answers, ms
var LINK_TTL = 25 * 60 * 1000;       // signed stream urls, ms
var CONCURRENCY = 6;

var _searchCache = {};   // key -> { at, results }
var _linkCache = {};     // type:id:hash -> { at, links }

function _now() { return new Date().getTime(); }

function _q(obj) {
  var parts = [];
  for (var k in obj) {
    if (obj[k] == null) continue;
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(obj[k])));
  }
  return parts.join('&');
}

function _json(url, headers) {
  var h = { 'User-Agent': UA, 'Accept': 'application/json' };
  if (headers) for (var k in headers) h[k] = headers[k];
  return fetch(url, { headers: h, timeoutMs: 25000 }).then(function (r) {
    if (!r.ok) throw new Error('Kodik: HTTP ' + r.status);
    try { return JSON.parse(r.body || 'null'); }
    catch (e) { throw new Error('Kodik: bad JSON'); }
  });
}

function _decodeTarget(url) {
  var s = String(url || '');
  var m = s.match(/^kodik:\/\/mdl\/([A-Za-z0-9._-]+)/i);
  if (m) return { mal: null, kodikId: null, mdl: m[1] };
  m = s.match(/^kodik:\/\/mal\/(\d+)/i);
  if (m) return { mal: m[1], kodikId: null };
  m = s.match(/^kodik:\/\/id\/([a-z]+-\d+)/i);
  if (m) return { mal: null, kodikId: m[1] };
  m = s.match(/kodik-\/\/mal\/(\d+)/i);
  if (m) return { mal: m[1], kodikId: null };
  return null;
}

function _decodeEpisode(url) {
  var s = String(url || '');
  var m = s.match(/\/s(\d+)\/e(\d+)\s*$/i);
  var base = m ? s.substring(0, s.length - m[0].length) : s;
  var t = _decodeTarget(base);
  if (!t) return null;
  t.season = m ? parseInt(m[1], 10) : 1;
  t.number = m ? parseInt(m[2], 10) : 1;
  return t;
}

/// Every catalogue record for one title (one per translation + season cut).
function _records(target, withEpisodes) {
  var key = (target.mdl ? 'mdl:' + target.mdl
    : target.mal ? 'mal:' + target.mal : 'id:' + target.kodikId) +
    (withEpisodes ? ':eps' : '');
  var hit = _searchCache[key];
  if (hit && _now() - hit.at < CACHE_TTL) return Promise.resolve(hit.results);
  var params = { token: TOKEN, limit: 100, with_episodes: withEpisodes ? 'true' : 'false' };
  if (target.mdl) params.mdl_id = target.mdl;
  else if (target.mal) params.shikimori_id = target.mal;
  else params.id = target.kodikId;
  return _json(API + '?' + _q(params)).then(function (j) {
    var rs = (j && j.results) || [];
    _searchCache[key] = { at: _now(), results: rs };
    return rs;
  });
}

function _title(r) {
  return String((r && (r.title || r.title_orig)) || '').trim();
}

function _episodeLabel(season, number, movie) {
  if (movie) return 'Фильм';
  return 'Серия ' + number;
}

function _episodes(records, target) {
  var seen = {}, list = [], specials = [];
  // Kodik ships a handful of stills per catalogue record, not per episode, so
  // every row used to show the same frame. Rotating them across the episode
  // list at least makes each row a different still — the only per-episode
  // imagery any of our sources has.
  var shots = [], shotSeen = {};
  for (var si = 0; si < records.length; si++) {
    var sl = (records[si] && records[si].screenshots) || [];
    for (var sj = 0; sj < sl.length; sj++) {
      var u = String(sl[sj] || '');
      if (!u || shotSeen[u]) continue;
      shotSeen[u] = 1;
      shots.push(u.indexOf('//') === 0 ? 'https:' + u : u);
    }
  }
  function add(s, n, movie) {
    var k = s + ':' + n;
    if (seen[k]) return;
    seen[k] = 1;
    list.push({ s: s, n: n, movie: !!movie });
  }
  for (var i = 0; i < records.length; i++) {
    var r = records[i] || {};
    var seasons = r.seasons || null;
    var anySeason = false;
    if (seasons) {
      for (var sk in seasons) {
        anySeason = true;
        var season = parseInt(sk, 10);
        if (isNaN(season)) season = 1;
        var eps = (seasons[sk] && seasons[sk].episodes) || {};
        for (var ek in eps) {
          var n = parseInt(ek, 10);
          if (isNaN(n)) continue;
          // Kodik numbers seasons across the whole franchise, so "season 2"
          // here is this title's own season; "season 0" holds specials and
          // would otherwise become episode 1 of the show.
          if (season <= 0) specials.push({ s: season, n: n });
          else add(season, n);
        }
      }
    }
    if (!anySeason && r.link) {
      // Only a single-file record can be played without an episode map; a
      // serial that came back without one would only offer a dead row.
      var isMovie = r.type !== 'anime-serial' && r.type !== 'serial';
      if (isMovie) add(1, 1, true);
    }
  }
  // A title that only ships specials still has to be watchable.
  if (!list.length) {
    for (var j = 0; j < specials.length; j++) add(specials[j].s, specials[j].n);
  }
  list.sort(function (a, b) { return a.s - b.s || a.n - b.n; });
  var base = target.mdl ? 'kodik://mdl/' + target.mdl
    : target.mal ? 'kodik://mal/' + target.mal : 'kodik://id/' + target.kodikId;
  var out = [];
  for (var j = 0; j < list.length; j++) {
    var e = list[j];
    // Kodik's season and episode keys are franchise-absolute (a record for one
    // MAL entry can sit in "season 2", and long shows number episodes 1123+).
    // The app keys progress and scrobbles to THIS entry, so it gets a plain
    // 1..N list; the real keys live on only in the url, which is what the
    // player hands back to getVideoSources.
    out.push({
      id: 's' + e.s + 'e' + e.n,
      title: e.movie ? 'Фильм' : ('Серия ' + (j + 1)),
      number: j + 1,
      season: 1,
      url: base + '/s' + e.s + '/e' + e.n,
      thumbnail: shots.length ? shots[j % shots.length] : null,
    });
  }
  return out;
}

/// The signed player link for one translation at one episode.
function _episodeLink(r, season, number) {
  if (!r) return null;
  var seasons = r.seasons || null;
  if (seasons) {
    var eps = (seasons[String(season)] && seasons[String(season)].episodes) || {};
    return eps[String(number)] || null;
  }
  // No episode map at all: only a single-file record (a movie) can be played.
  var isMovie = r.type !== 'anime-serial' && r.type !== 'serial';
  if (isMovie && r.link && season === 1 && number === 1) return r.link;
  return null;
}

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

function _src(item) {
  var src = String((item && item.src) || '');
  if (!src) return null;
  if (src.indexOf('//') !== 0 && src.indexOf('http') !== 0) src = _b64(_unrot(src));
  if (src.indexOf('//') === 0) src = 'https:' + src;
  if (!/^https?:\/\//.test(src)) return null;
  return src;
}

/// All qualities of one translation's signed link.
function _streams(link) {
  var s = String(link || '');
  if (s.indexOf('//') === 0) s = 'https:' + s;
  var m = s.match(/\/(seria|serial|video|episode|season)\/(\d+)\/([0-9a-f]+)/i);
  if (!m) return Promise.resolve([]);
  var type = m[1].toLowerCase();
  var id = m[2];
  var hash = m[3];
  var ck = type + ':' + id + ':' + hash;
  var hit = _linkCache[ck];
  if (hit && _now() - hit.at < LINK_TTL) return Promise.resolve(hit.links);
  var url = PLAYER + '/ftor?' + _q({ type: type, id: id, hash: hash });
  return _json(url, {
    'Referer': PLAYER + '/',
    'X-Requested-With': 'XMLHttpRequest',
  }).then(function (j) {
    var out = [];
    var links = (j && j.links) || {};
    var order = ['1080', '720', '480', '360', '240'];
    for (var i = 0; i < order.length; i++) {
      var arr = links[order[i]];
      if (!arr || !arr.length) continue;
      for (var a = 0; a < arr.length; a++) {
        var src = _src(arr[a]);
        if (!src) continue;
        var isHls = /\.m3u8/.test(src) ||
          String((arr[a] && arr[a].type) || '').indexOf('mpegURL') >= 0;
        out.push({
          url: src,
          quality: order[i] + 'p',
          container: isHls ? 'hls' : 'mp4',
          headers: { 'Referer': PLAYER + '/', 'User-Agent': UA },
        });
      }
    }
    if (!out.length && j && j.link) {
      var u = String(j.link).indexOf('//') === 0 ? 'https:' + j.link : String(j.link);
      if (/^https?:\/\//.test(u)) {
        out.push({
          url: u,
          quality: 'auto',
          container: 'hls',
          headers: { 'Referer': PLAYER + '/', 'User-Agent': UA },
        });
      }
    }
    _linkCache[ck] = { at: _now(), links: out };
    return out;
  });
}

/// Runs `fn` over `items` with at most `limit` in flight; never rejects.
function _pool(items, limit, fn) {
  return new Promise(function (resolve) {
    var out = new Array(items.length);
    var next = 0, live = 0, done = 0;
    if (!items.length) return resolve(out);
    function launch() {
      while (live < limit && next < items.length) {
        (function (i) {
          live++;
          Promise.resolve()
            .then(function () { return fn(items[i], i); })
            .then(function (v) { out[i] = v; }, function () { out[i] = null; })
            .then(function () {
              live--; done++;
              if (done === items.length) resolve(out);
              else launch();
            });
        })(next++);
      }
    }
    launch();
  });
}

function getInfo() {
  return {
    name: 'Kodik',
    lang: 'ru',
    baseUrl: 'https://kodik-api.com',
    logo: 'https://kodikplayer.com/',
    type: 'anime',
    version: '1.0.0',
  };
}

function getHome(opts) {
  return null;
}

function popular(opts) {
  return Promise.resolve([]);
}

function search(query, page, opts) {
  var q = String(query || '').trim();
  if (!q) return Promise.resolve([]);
  var params = { token: TOKEN, title: q, limit: 30, with_episodes: 'false' };
  return _json(API + '?' + _q(params)).then(function (j) {
    var rs = (j && j.results) || [];
    var seen = {}, out = [];
    for (var i = 0; i < rs.length; i++) {
      var r = rs[i] || {};
      var key = r.shikimori_id ? 'mal:' + r.shikimori_id : 'id:' + r.id;
      if (seen[key]) continue;
      seen[key] = 1;
      var mal = r.shikimori_id ? parseInt(r.shikimori_id, 10) : null;
      var mdl = r.mdl_id ? String(r.mdl_id) : null;
      out.push({
        id: String(r.id || key),
        title: _title(r),
        englishTitle: r.title_orig || null,
        cover: mal ? 'https://shikimori.one/system/animes/original/' + mal + '.jpg' : null,
        coverHeaders: mal ? { 'Referer': 'https://shikimori.one/' } : null,
        url: mdl ? 'kodik://mdl/' + mdl
          : mal ? 'kodik://mal/' + mal : 'kodik://id/' + r.id,
        type: 'anime',
        year: r.year ? String(r.year) : null,
        malId: mal,
        sourceId: SOURCE_ID,
      });
    }
    return out;
  });
}

function getDetail(url, opts) {
  var t = _decodeTarget(url);
  if (!t) return Promise.reject(new Error('Kodik: bad title url ' + url));
  return _records(t, true).then(function (rs) {
    var first = rs[0] || {};
    var mal = t.mal ? parseInt(t.mal, 10) : (first.shikimori_id ? parseInt(first.shikimori_id, 10) : null);
    return {
      id: String(first.id || url),
      title: _title(first) || 'Kodik',
      englishTitle: first.title_orig || null,
      cover: mal ? 'https://shikimori.one/system/animes/original/' + mal + '.jpg' : null,
      coverHeaders: mal ? { 'Referer': 'https://shikimori.one/' } : null,
      url: url,
      description: null,
      genres: [],
      studios: [],
      cast: [],
      year: first.year ? String(first.year) : null,
      type: 'anime',
      sourceId: SOURCE_ID,
      episodes: _episodes(rs, t),
    };
  });
}

function getEpisodes(url, opts) {
  return getDetail(url).then(function (d) { return d.episodes; });
}

function getVideoSources(episodeUrl, fast) {
  var t = _decodeEpisode(episodeUrl);
  if (!t) return Promise.reject(new Error('Kodik: bad episode url ' + episodeUrl));
  var base = t.mdl ? { mdl: t.mdl, mal: null, kodikId: null }
    : t.mal ? { mal: t.mal, kodikId: null } : { mal: null, kodikId: t.kodikId };
  return _records(base, true).then(function (rs) {
    var jobs = [], seen = {};
    for (var i = 0; i < rs.length; i++) {
      var r = rs[i] || {};
      var link = _episodeLink(r, t.season, t.number);
      if (!link) continue;
      var tr = r.translation || {};
      var key = String(tr.id || tr.title || '') + '|' + link;
      if (seen[key]) continue;
      seen[key] = 1;
      jobs.push({ link: link, translation: tr });
    }
    if (!jobs.length) return [];
    return _pool(jobs, CONCURRENCY, function (job) {
      return _streams(job.link).then(function (streams) {
        var tr = job.translation || {};
        var label = String(tr.title || '').trim() || 'Озвучка';
        // Kodik answers with two kinds of records: voice dubs and hard-subbed
        // files ("Субтитры" in its own UI). The player shows them in separate
        // pickers, so the kind has to survive this far.
        var type = String(tr.type || '').toLowerCase();
        var isSub = type.indexOf('subtit') >= 0;
        var out = [];
        for (var k = 0; k < streams.length; k++) {
          var s = streams[k];
          out.push({
            url: s.url,
            quality: s.quality,
            label: label,
            container: s.container,
            headers: s.headers,
            kind: isSub ? 'sub' : 'dub',
            audioLang: 'ru',
            subtitles: [],
          });
        }
        return out;
      });
    }).then(function (groups) {
      var out = [];
      for (var i = 0; i < groups.length; i++) {
        var g = groups[i];
        if (!g) continue;
        for (var k = 0; k < g.length; k++) out.push(g[k]);
      }
      // Highest quality of the first-listed studio first: that is what opens
      // when the episode is tapped; the sheet sorts the rest itself.
      var rank = { '1080p': 5, '720p': 4, '480p': 3, '360p': 2, '240p': 1, 'auto': 0 };
      out.sort(function (a, b) {
        var ra = rank[a.quality] == null ? 0 : rank[a.quality];
        var rb = rank[b.quality] == null ? 0 : rank[b.quality];
        return rb - ra;
      });
      return out;
    });
  });
}
