// Alloha provider — films and series from api.alloha.tv, played as direct HLS.
//
// The catalogue API (api.alloha.tv) answers by Kinopoisk / IMDb / TMDb id or by
// name and hands out a `token_movie` plus an iframe link. The iframe host the
// API still returns (`*.stravers.live`) is dead; the same player lives on
// `alloha.yani.tv`, and it is the page that carries the real protocol:
//
//   player page → <meta name="viewporti"> + `const fileList` + `userParam`
//   Borth       = fingerprint | decode(viewporti)      (three reorder passes)
//   POST /bnsi/movies/<active id> → hlsSource[]         (dub × quality urls)
//
// Two important facts, measured 2026-11-30:
//   * the player page and /bnsi answer only to a Russian IP (404 elsewhere),
//     so this resolution is deliberately done in the app, on the phone;
//   * the CDN urls from /bnsi (`userplay.live`) play from anywhere, so the
//     segments need no proxy.
//
// Episode urls:
//   alloha://kp/<id>                    film
//   alloha://kp/<id>/s<season>/e<ep>    series episode
//   alloha://name/<url-encoded title>   last resort (a drama MDL has no IMDb id
//                                       for): Alloha's `name` search
// (tmdb/<id> and imdb/<id> are accepted anywhere kp is.)
//
// The API token is the public one that circulates in open projects
// (anime-dl-core). Like Kodik's, it is someone else's credential: it works
// today and may be revoked later.

// Our own TMDB showcase (same server the app's catalogue reads). Alloha has no
// browse API, so rows and search come from here and every card resolves to an
// Alloha title by its TMDb id.
var CATALOG = 'https://82-22-53-78.sslip.io/api/v1';
// Alloha's own API lives on a domain Russian DNS refuses (the whole
// `alloha.tv` suffix is on ad lists), so the app asks our server, which proxies
// the lookup. Only the player page + /bnsi stay on the phone.
var API = CATALOG + '/alloha/title';
var PLAYER = 'https://alloha.yani.tv/';
var TOKEN = '04941a9a3ca3ac16e2b4327347bbc1';
var REFERER = 'https://ru.yummyani.me/';
var UA = 'Mozilla/5.0 (Linux; Android 14; 2312DRA50G) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Version/4.0 Chrome/133.0.0.0 Mobile Safari/537.36';
var FINGERPRINT = 'd2c8a63ca1d2ac9885ddce7c8478f780d67a6bd9268d39342c35a19b6641260b';
var SOURCE_ID = 'alloha';
var CACHE_TTL = 10 * 60 * 1000;   // catalogue answers, ms
var SESSION_TTL = 15 * 60 * 1000; // resolved stream urls, ms

var _lookupCache = {};
var _sessionCache = {};

function _now() { return new Date().getTime(); }

function _json(url, headers) {
  var h = { 'User-Agent': UA, 'Accept': 'application/json' };
  if (headers) for (var k in headers) h[k] = headers[k];
  return fetch(url, { headers: h, timeoutMs: 25000 }).then(function (r) {
    if (!r.ok) throw new Error('Alloha: HTTP ' + r.status);
    try { return JSON.parse(r.body || 'null'); }
    catch (e) { throw new Error('Alloha: bad JSON'); }
  });
}

// --- protocol helpers -------------------------------------------------------

function _reorderByBitWidth(source) {
  var length = source.length;
  if (length <= 0) return source;
  var u = 0;
  while ((1 << u) < length) u++;
  function bucketIndex(index) {
    if (index === 0) return u;
    var g = 0, value = index;
    while ((1 & value) === 0) { g++; value >>= 1; }
    return g;
  }
  var aj = new Array(u + 1), i;
  for (i = 0; i <= u; i++) aj[i] = 0;
  for (i = 0; i < length; i++) aj[bucketIndex(i)]++;
  var buckets = new Array(u + 1), pos = 0;
  for (i = 0; i <= u; i++) { buckets[i] = source.slice(pos, pos + aj[i]); pos += aj[i]; }
  var pointers = new Array(u + 1), res = new Array(length);
  for (i = 0; i <= u; i++) pointers[i] = 0;
  for (i = 0; i < length; i++) {
    var b = bucketIndex(i);
    res[i] = buckets[b][pointers[b]++];
  }
  return res.join('');
}

function _reorderByBitDepth(source) {
  var length = source.length;
  if (length <= 0) return source;
  var u = 0;
  while ((1 << u) < length) u++;
  function bucketIndex(index) {
    if (index === 0) return 0;
    var d = 0, value = index;
    while (value > 0) { d++; value >>= 1; }
    return d;
  }
  var aj = new Array(u + 1), i;
  for (i = 0; i <= u; i++) aj[i] = 0;
  for (i = 0; i < length; i++) aj[bucketIndex(i)]++;
  var buckets = new Array(u + 1), pos = 0;
  for (i = u; i >= 0; i--) { buckets[i] = source.slice(pos, pos + aj[i]); pos += aj[i]; }
  var pointers = new Array(u + 1), res = new Array(length);
  for (i = 0; i <= u; i++) pointers[i] = 0;
  for (i = 0; i < length; i++) {
    var b = bucketIndex(i);
    res[i] = buckets[b][pointers[b]++];
  }
  return res.join('');
}

function _isPrime(n) {
  if (n < 2) return false;
  if (n % 2 === 0) return n === 2;
  for (var i = 3; i * i <= n; i += 2) if (n % i === 0) return false;
  return true;
}

function _nextPrimeAtOrAbove(value) {
  var c = Math.max(1, value);
  while (!_isPrime(c)) c++;
  return c;
}

function _unscramble(source) {
  var length = source.length;
  if (length <= 1) return source;
  var modulus = _nextPrimeAtOrAbove(length + 1);
  var visited = new Array(length), indexes = new Array(length);
  var i, filled = 0, current = 0;
  for (i = 0; i < length; i++) visited[i] = false;
  while (filled < length) {
    current = (current + 2) % modulus;
    if (current < length && !visited[current]) {
      indexes[filled++] = current;
      visited[current] = true;
    }
  }
  var decoded = new Array(length);
  for (i = 0; i < length; i++) decoded[indexes[i]] = source[i];
  return decoded.join('');
}

function _borth(seed) {
  return FINGERPRINT + '|' + _unscramble(
    _reorderByBitWidth(_reorderByBitDepth(String(seed))));
}

// --- catalogue --------------------------------------------------------------

function _api(params) {
  var q = [];
  for (var k in params) {
    if (params[k] == null || params[k] === '') continue;
    q.push(encodeURIComponent(k) + '=' + encodeURIComponent(String(params[k])));
  }
  var url = API + '?' + q.join('&');
  var hit = _lookupCache[url];
  if (hit && _now() - hit.at < CACHE_TTL) return Promise.resolve(hit.data);
  return _json(url).then(function (j) {
    if (!j || j.status !== 'success') {
      var info = (j && (j.error_info || j.error)) || 'nothing found';
      throw new Error('Alloha: ' + info);
    }
    var d = j.data;
    if (Array.isArray(d)) d = d[0];
    _lookupCache[url] = { at: _now(), data: d };
    return d;
  });
}

function _cover(d) {
  var p = String(d.poster || '');
  if (!p) return null;
  return p.indexOf('//') === 0 ? 'https:' + p : p;
}

function _linkOf(d) {
  if (d.id_kp) return 'alloha://kp/' + d.id_kp;
  if (d.id_tmdb) return 'alloha://tmdb/' + d.id_tmdb;
  if (d.id_imdb) return 'alloha://imdb/' + d.id_imdb;
  return null;
}

function _isSeries(d) {
  var c = parseInt(d.category, 10);
  return c === 2 || c === 3 || c === 4; // мультсериал / мультфильм-сериал / сериал
}

function _item(d) {
  var url = _linkOf(d);
  if (!url) return null;
  return {
    id: url,
    title: String(d.name || d.original_name || url),
    url: url,
    cover: _cover(d),
    type: 'movie',
    sourceId: SOURCE_ID,
    year: d.year ? String(d.year) : null,
  };
}

function getInfo() {
  return {
    name: 'Alloha',
    lang: 'ru',
    baseUrl: 'https://alloha.tv',
    logo: 'https://alloha.tv/favicon.ico',
    type: 'movie',
    version: '1.0.0',
  };
}

function _serverItem(j) {
  // TMDb numbers films and series separately, so one `tmdb` id can name both
  // (155 = «Тёмный рыцарь» and «Третья планета от Солнца»). The catalogue
  // carries the IMDb id, which is unique across both, so it is the address;
  // TMDb is only the fallback for the few rows that have none.
  var imdb = j.imdb_id ? String(j.imdb_id) : '';
  var tmdb = j.tmdb_id;
  if (!imdb && !tmdb) return null;
  var url = imdb ? ('alloha://imdb/' + imdb) : ('alloha://tmdb/' + tmdb);
  return {
    id: url,
    title: String(j.title || j.title_original || url),
    englishTitle: j.title_original ? String(j.title_original) : null,
    url: url,
    cover: j.cover ? String(j.cover) : null,
    banner: j.banner ? String(j.banner) : null,
    type: 'movie',
    sourceId: SOURCE_ID,
    year: j.year ? String(j.year) : null,
    score: j.score != null ? Math.round(Number(j.score) * 10) : null,
    genres: j.genres || [],
  };
}

function _serverJson(path) {
  return _json(CATALOG + path, { 'Accept': 'application/json' }).catch(function () {
    return null;
  });
}

function _serverRow(kind, row, prefix) {
  var items = [];
  var list = (row && row.items) || [];
  for (var i = 0; i < list.length; i++) {
    var it = _serverItem(list[i]);
    if (it) items.push(it);
  }
  return { title: prefix + String((row && row.title) || ''), items: items };
}

function getHome(opts) {
  return Promise.all([
    _serverJson('/home?kind=movie'),
    _serverJson('/home?kind=tv'),
  ]).then(function (both) {
    var out = [];
    var groups = [
      { data: both[0], prefix: '' },
      { data: both[1], prefix: 'Сериалы · ' },
    ];
    for (var g = 0; g < groups.length; g++) {
      var data = groups[g].data;
      var rows = (data && data.rows) || [];
      for (var i = 0; i < rows.length; i++) {
        var sec = _serverRow('', rows[i], groups[g].prefix);
        if (sec.items.length) out.push(sec);
      }
    }
    return out;
  });
}

function popular(opts) {
  return Promise.resolve([]);
}

function search(query, page, opts) {
  var q = String(query || '').trim();
  if (!q) return Promise.resolve([]);
  // The TMDB showcase knows both halves and gives exact ids; Alloha's own
  // `name` lookup is the fallback when the server is unreachable.
  var enc = encodeURIComponent(q);
  return Promise.all([
    _serverJson('/catalog?kind=movie&search=' + enc + '&per_page=20'),
    _serverJson('/catalog?kind=tv&search=' + enc + '&per_page=20'),
  ]).then(function (both) {
    var out = [], seen = {};
    for (var b = 0; b < both.length; b++) {
      var items = (both[b] && (both[b].items || both[b].results)) || [];
      for (var i = 0; i < items.length; i++) {
        var it = _serverItem(items[i]);
        if (!it || seen[it.url]) continue;
        seen[it.url] = 1;
        out.push(it);
      }
    }
    if (out.length) return out;
    return _api({ name: q }).then(function (d) {
      var one = d ? _item(d) : null;
      return one ? [one] : [];
    }).catch(function () { return []; });
  });
}

function _showLink(url) {
  var s = String(url || '');
  var m = s.match(/^alloha:\/\/name\/(.+?)(?:\/s\d+\/e\d+)?$/i);
  if (m) {
    var q = decodeURIComponent(m[1]);
    return { kind: 'name', id: q, base: 'alloha://name/' + encodeURIComponent(q) };
  }
  m = s.match(/^alloha:\/\/(kp|tmdb|imdb)\/([A-Za-z0-9]+)/i);
  if (!m) throw new Error('Alloha: bad title url ' + url);
  return { kind: m[1].toLowerCase(), id: m[2], base: 'alloha://' + m[1].toLowerCase() + '/' + m[2] };
}

function _decodeEpisode(url) {
  var show = _showLink(url);
  show.season = null;
  show.episode = null;
  var m = String(url || '').match(/\/s(\d+)\/e(\d+)\s*$/i);
  if (m) {
    show.season = parseInt(m[1], 10);
    show.episode = parseInt(m[2], 10);
  }
  return show;
}

function _lookupFor(show) {
  var p = {};
  p[show.kind] = show.id;
  return _api(p);
}

function _seasonNumbers(d) {
  var out = [], seasons = d.seasons || {};
  for (var k in seasons) {
    if (!Object.prototype.hasOwnProperty.call(seasons, k)) continue;
    var n = parseInt(k, 10);
    if (!isNaN(n)) out.push(n);
  }
  out.sort(function (a, b) { return a - b; });
  return out;
}

function _episodeNumbers(d, season) {
  var seasons = d.seasons || {};
  var node = seasons[String(season)] || seasons[season];
  var eps = (node && node.episodes) || {};
  var out = [];
  for (var k in eps) {
    if (!Object.prototype.hasOwnProperty.call(eps, k)) continue;
    var n = parseInt(k, 10);
    if (!isNaN(n)) out.push(n);
  }
  out.sort(function (a, b) { return a - b; });
  return out;
}

function _sameTitle(a, b) {
  function norm(x) {
    return String(x || '').toLowerCase()
      .replace(/[^a-z0-9а-яё]+/gi, ' ')
      .replace(/\s+/g, ' ')
      .trim();
  }
  var x = norm(a), y = norm(b);
  if (!x || !y) return false;
  if (x === y) return true;
  // Alloha answers a name search with its closest hit even when nothing
  // matches — «The Crown Princess» came back as an unrelated Korean drama.
  // A token-prefix match is the loosest thing worth trusting.
  return y.indexOf(x) === 0 || x.indexOf(y) === 0;
}

function getDetail(url, opts) {
  var show = _showLink(url);
  return _lookupFor(show).then(function (d) {
    if (!d || !d.name) throw new Error('Alloha: title not found');
    // A name lookup is a guess; refuse a guess that does not look like the
    // title we asked for, so the player does not silently open another show.
    if (show.kind === 'name' &&
        !_sameTitle(show.id, d.name) && !_sameTitle(show.id, d.original_name)) {
      throw new Error('Alloha: name lookup found a different title');
    }
    var episodes = [];
    if (_isSeries(d)) {
      var seasons = _seasonNumbers(d);
      // Number episodes across the whole run, the way the catalogue does: the
      // app owns episode numbering and a per-season restart reads as an
      // unreliable source, which would fall back to position anyway.
      var ordinal = 0;
      for (var i = 0; i < seasons.length; i++) {
        var s = seasons[i];
        var eps = _episodeNumbers(d, s);
        for (var j = 0; j < eps.length; j++) {
          var n = eps[j];
          ordinal++;
          episodes.push({
            id: show.base + '/s' + s + '/e' + n,
            number: ordinal,
            season: s,
            title: seasons.length > 1 ? ('Сезон ' + s + ' · Серия ' + n) : ('Серия ' + n),
            url: show.base + '/s' + s + '/e' + n,
          });
        }
      }
    }
    if (!episodes.length) {
      episodes.push({ id: show.base, number: 1, title: 'Фильм', url: show.base });
    }
    return {
      id: show.base,
      title: String(d.name || ''),
      englishTitle: d.original_name ? String(d.original_name) : null,
      cover: _cover(d),
      banner: _cover(d),
      url: show.base,
      description: d.description ? String(d.description) : null,
      status: _isSeries(d) ? 'completed' : 'completed',
      genres: d.genre ? String(d.genre).split(/,\s*/) : [],
      studios: [],
      year: d.year ? String(d.year) : null,
      type: 'movie',
      sourceId: SOURCE_ID,
      episodes: episodes,
    };
  });
}

function getEpisodes(url, opts) {
  return getDetail(url, opts).then(function (d) { return d.episodes; });
}

// --- playback ---------------------------------------------------------------

function _playerUrl(d, show) {
  // The API still returns an iframe on the dead *.stravers.live host; the same
  // player is served by alloha.yani.tv with the same token_movie + token.
  var tm = d.token_movie;
  if (!tm) throw new Error('Alloha: no token_movie for this title');
  var u = PLAYER + '?token_movie=' + encodeURIComponent(tm) +
    '&token=' + encodeURIComponent(TOKEN);
  if (show.season != null && show.episode != null) {
    u += '&season=' + show.season + '&episode=' + show.episode;
  }
  return u + '&hidden=translation,season,episode';
}

function _field(block, name) {
  var m = block.match(new RegExp('\\b' + name + "\\s*:\\s*['\"]([^'\"]*)['\"]"));
  return m ? m[1] : null;
}

function _parsePage(html) {
  var seed = null;
  var m = html.match(/<meta[^>]+name=["']viewporti["'][^>]*content=["']([^"']+)["']/i);
  if (!m) m = html.match(/<meta[^>]+content=["']([^"']+)["'][^>]*name=["']viewporti["']/i);
  if (m) seed = m[1];
  if (!seed) throw new Error('Alloha: player page has no viewporti');
  var fl = html.match(/const\s+fileList\s*=\s*JSON\.parse\(\s*(['"`])([\s\S]*?)\1\s*\)/);
  if (!fl) throw new Error('Alloha: player page has no fileList');
  var raw = fl[2].replace(/\\"/g, '"').replace(/\\\\/g, '\\');
  var activeId = JSON.parse(raw).active.id;
  var up = html.match(/const\s+userParam\s*=\s*\{([\s\S]*?)\};/);
  var block = up ? up[1] : '';
  return {
    seed: seed,
    activeId: activeId,
    token: _field(block, 'token'),
    domain: _field(block, 'domain'),
  };
}

function _langOf(label) {
  var s = String(label || '').toLowerCase();
  if (s.indexOf('субтитр') >= 0 || s.indexOf('subtitle') >= 0) return 'ru';
  if (s.indexOf('english') >= 0 || s.indexOf('original') >= 0) return 'en';
  return 'ru';
}

function _isSub(label) {
  var s = String(label || '').toLowerCase();
  return s.indexOf('субтитр') >= 0 || s.indexOf('subtitle') >= 0;
}

function _qualityUrls(src) {
  var q = (src && src.quality) || {};
  var keys = [];
  for (var k in q) {
    if (!Object.prototype.hasOwnProperty.call(q, k)) continue;
    var n = parseInt(k, 10);
    if (!isNaN(n)) keys.push(n);
  }
  keys.sort(function (a, b) { return b - a; });
  var out = [];
  for (var i = 0; i < keys.length; i++) {
    var u = String(q[String(keys[i])] || '').split(' or ')[0].trim();
    if (u) out.push({ quality: keys[i] + 'p', url: u.indexOf('//') === 0 ? 'https:' + u : u });
  }
  return out;
}

function _resolve(show) {
  var key = (show.season == null ? '' : show.season + ':' + (show.episode || '')) +
    '|' + show.base;
  var hit = _sessionCache[key];
  if (hit && _now() - hit.at < SESSION_TTL) return Promise.resolve(hit.sources);
  return _lookupFor(show).then(function (d) {
    if (!d || !d.name) throw new Error('Alloha: title not found');
    var page = _playerUrl(d, show);
    var ph = {
      'User-Agent': UA,
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
      'Referer': REFERER,
    };
    function openPage(tries) {
      return fetch(page, { headers: ph, timeoutMs: 25000 }).then(function (r) {
        if (r.ok) return r;
        // The player answers 404 for two different reasons — a non-Russian IP
        // (it is geo-locked to Russia, so a phone whose traffic exits through
        // a VPN abroad cannot open it at all) and its per-IP throttle after a
        // burst. Two slow retries separate them: a throttled IP recovers, a
        // geo-blocked one answers 404 every time.
        if (tries > 0) {
          return new Promise(function (resolve) {
            setTimeout(function () {
              resolve(openPage(tries - 1));
            }, tries === 2 ? 2500 : 5000);
          });
        }
        throw new Error('Alloha: плеер не открылся (HTTP ' + r.status +
          '). Alloha пускает только российские IP: выключите VPN или добавьте ' +
          'alloha.yani.tv в исключения');
      });
    }
    return openPage(2).then(function (r) {
      var info = _parsePage(r.body || '');
      var token = info.token || TOKEN;
      var borth = _borth(info.seed);
      var body = 'token=' + encodeURIComponent(token) +
        '&av1=false&autoplay=0&audio=&subtitle=';
      var bh = {
        'User-Agent': UA,
        'Accept': '*/*',
        'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
        'Referer': page,
        'Origin': 'https://alloha.yani.tv',
        'Borth': borth,
        'X-Requested-With': 'XMLHttpRequest',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
      };
      return fetch('https://alloha.yani.tv/bnsi/movies/' + info.activeId, {
        method: 'POST', headers: bh, body: body, timeoutMs: 25000,
      }).then(function (br) {
        if (!br.ok) throw new Error('Alloha: bnsi HTTP ' + br.status);
        var dto;
        try { dto = JSON.parse(br.body || 'null'); }
        catch (e) { throw new Error('Alloha: bad bnsi JSON'); }
        var srcs = (dto && dto.hlsSource) || [];
        // The UHD tiers are AV1 (`av01.0.12M.08`): Alloha's `av1=false` only
        // turns off AV1 *audio*, not the video codec. A phone whose AV1
        // decoder stops at 1080p (this TECNO ships only a software one,
        // 1920x1080) cannot open a 2160p AV1 master at all — and the player
        // starts on the highest quality, so the whole source failed and the
        // sweep fell through to another one. Drop those tiers before they
        // reach the player: probe each quality above 1080 once (codecs are the
        // same for every audio track) and keep the rest untouched.
        return _dropUndecodableTiers(srcs).then(function (drop) {
          var out = [];
          for (var i = 0; i < srcs.length; i++) {
            var s = srcs[i] || {};
            var label = String(s.label || s.audioId || '');
            var qs = _qualityUrls(s);
            var kept = 0;
            for (var j = 0; j < qs.length; j++) {
              if (drop[parseInt(qs[j].quality, 10)]) continue;
              kept++;
              out.push({
                url: qs[j].url,
                quality: qs[j].quality,
                label: label + ' · ' + qs[j].quality,
                container: 'hls',
                // The CDN refuses a request without this Origin (403), for the
                // master playlist and the segments alike. Referer is not needed.
                headers: { 'Origin': 'https://alloha.yani.tv' },
                kind: _isSub(label) ? 'sub' : 'dub',
                audioLang: _langOf(label),
                subtitles: [],
              });
            }
            if (!kept) _qualityUrls(s).forEach(function (q) {
              out.push({
                url: q.url,
                quality: q.quality,
                label: label + ' · ' + q.quality,
                container: 'hls',
                headers: { 'Origin': 'https://alloha.yani.tv' },
                kind: _isSub(label) ? 'sub' : 'dub',
                audioLang: _langOf(label),
                subtitles: [],
              });
            });
          }
          if (!out.length) throw new Error('Alloha: no playable sources');
          _sessionCache[key] = { at: _now(), sources: out };
          return out;
        });
      });
    });
  });
}

/// Highest AV1 tier a phone without a 4K AV1 decoder can still play. AV1 up
/// to 1080p is what every software decoder covers; above it, a device either
/// has a 4K AV1 decoder or cannot open the stream at all.
var _AV1_MAX_HEIGHT = 1080;

/// Which quality tiers to drop for this title: `{2160: true}` when the 2160
/// master is AV1, and so on. One tiny master playlist per tier (>1080 only,
/// so at most two), resolved in order and cached with the session.
function _dropUndecodableTiers(srcs) {
  var first = srcs && srcs[0];
  if (!first) return Promise.resolve({});
  var q = first.quality || {};
  var keys = [];
  for (var k in q) {
    if (!Object.prototype.hasOwnProperty.call(q, k)) continue;
    var n = parseInt(k, 10);
    if (!isNaN(n)) keys.push(n);
  }
  keys.sort(function (a, b) { return b - a; });
  var drop = {};
  var i = 0;
  function probeNext() {
    if (i >= keys.length || keys[i] <= _AV1_MAX_HEIGHT) return Promise.resolve(drop);
    var height = keys[i++];
    var url = String(q[String(height)] || '').split(' or ')[0].trim();
    if (!url) return probeNext();
    return fetch(url, {
      headers: {
        'Origin': 'https://alloha.yani.tv',
        'User-Agent': UA,
        'Accept': '*/*',
      },
      timeoutMs: 8000,
    }).then(function (r) {
      if (!r.ok) return;
      var text = String(r.body || '');
      var codecs = text.match(/CODECS="([^"]*)"/i);
      var res = text.match(/RESOLUTION=\d+x(\d+)/i);
      var px = res ? parseInt(res[1], 10) : height;
      if (codecs && codecs[1].toLowerCase().indexOf('av01') >= 0 &&
          px > _AV1_MAX_HEIGHT) {
        drop[height] = true;
      }
    }).catch(function () {}).then(probeNext);
  }
  return probeNext();
}

function getVideoSources(episodeUrl, fast) {
  var show = _decodeEpisode(episodeUrl);
  return _resolve(show);
}
