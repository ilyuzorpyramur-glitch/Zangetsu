// YummyAnime provider — https://yummyanime.tv (DataLife Engine, HTML).
// Russian dub catalogue: SSR catalogue rows, DLE search, per-title page with
// description/genres and a Kodik serial player. Episode list and streams come
// from the Kodik embed the page hands out (its own protocol, inline below).
//
// jut.su was the other candidate for this slot, but it serves windows-1251
// pages and the host fetch decodes bodies as UTF-8, so every Russian title
// arrives as U+FFFD garbage — the catalogue is unusable without a charset
// aware fetch. YummyAnime is UTF-8 and works end to end.

var SITE = 'https://yummyanime.tv';
var SOURCE_ID = 'yummyanime';
var REFERER = SITE + '/';
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

function _headers(extra) {
  var h = { 'User-Agent': UA, 'Referer': REFERER, 'Accept': 'text/html,application/xhtml+xml' };
  if (extra) for (var k in extra) h[k] = extra[k];
  return h;
}

function _get(url, headers) {
  return fetch(url, { headers: headers || _headers(), timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('YummyAnime: HTTP ' + r.status + ' for ' + url);
    return r.body || '';
  });
}

function _abs(p) {
  if (!p) return null;
  if (/^https?:\/\//i.test(p)) return p;
  return SITE + (p.charAt(0) === '/' ? '' : '/') + p;
}

function _text(s) {
  return htmlText(s || '').replace(/\s+/g, ' ').trim();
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

function _pageUrl(url) {
  var s = String(url || '').replace(/^yummy:\/\//, '');
  if (/^https?:\/\//i.test(s)) return s;
  return SITE + '/' + s.replace(/^\/+/, '');
}

function _slug(url) {
  return _pageUrl(url).replace(SITE + '/', '');
}

function _item(block) {
  var link = block.match(/class="movie-item__link"\s+href="([^"]+)"/) ||
             block.match(/class="movie-item__link hover"\s+href="([^"]+)"/);
  if (!link) return null;
  var titleM = block.match(/class="movie-item__title"[^>]*title="([^"]*)"/) ||
               block.match(/class="movie-item__title"[^>]*>([\s\S]*?)<\/div>/);
  if (!titleM) return null;
  var img = block.match(/<img[^>]+src="([^"]+)"/);
  var year = block.match(/<span>\((\d{4})\)<\/span>/);
  var rating = block.match(/class="movie-item__rating"><span[^>]*><\/span>\s*([\d.]+)/);
  return {
    id: _slug(link[1]),
    title: _text(titleM[1]),
    cover: img ? _abs(img[1]) : null,
    coverHeaders: { 'Referer': REFERER },
    url: 'yummy://' + _slug(link[1]),
    type: 'anime',
    year: year ? year[1] : null,
    rating: rating ? rating[1] : null,
    sourceId: SOURCE_ID,
  };
}

function _items(html) {
  var out = [];
  var parts = String(html || '').split('<div class="movie-item">');
  for (var i = 1; i < parts.length; i++) {
    var it = _item(parts[i]);
    if (it) out.push(it);
  }
  return out;
}

var ROWS = [
  { id: 'ongoing', title: 'Онгоинги', path: '/ongoing/' },
  { id: 'series', title: 'Сериалы', path: '/series/' },
  { id: 'top', title: 'Топ-100', path: '/top-100/' },
];

function _row(id) {
  for (var i = 0; i < ROWS.length; i++) if (ROWS[i].id === id) return ROWS[i];
  return ROWS[0];
}

function _rowPage(rowId, page) {
  var row = _row(rowId);
  // DLE paging on these sections is /<section>/page/N/
  var p = Number(page || 1);
  var url = SITE + row.path + (p > 1 ? 'page/' + p + '/' : '');
  return _get(url).then(_items);
}

function getInfo() {
  return {
    name: 'YummyAnime',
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
  var url = SITE + '/index.php?do=search&subaction=search&story=' + encodeURIComponent(q);
  return _get(url).then(_items);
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

// --- Kodik (same protocol as anilib.js; kept inline so the file stands alone) ---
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

function _kodikEmbed(url) {
  var e = _pageUrl(url);
  if (e.indexOf('//') === 0) e = 'https:' + e;
  return e;
}

function _kodikStreams(embedUrl) {
  var embed = _kodikEmbed(embedUrl);
  var path = embed.match(/\/(seria|serial|video|episode|season)\/(\d+)\/([0-9a-f]+)/i);
  if (!path) return Promise.reject(new Error('YummyAnime: unsupported Kodik url ' + embedUrl));
  var kind = path[1].toLowerCase();
  var mediaId = path[2], hash = path[3];
  var pageType = kind === 'video' ? 'video' : (kind === 'seria' || kind === 'episode') ? 'seria' : 'serial';
  return fetch(embed, { headers: _headers({ 'Referer': REFERER }), timeoutMs: 20000 }).then(function (r) {
    if (!r.ok) throw new Error('YummyAnime: Kodik HTTP ' + r.status);
    var html = r.body || '';
    var up = html.match(/var\s+urlParams\s*=\s*'(\{[\s\S]*?\})'/);
    if (!up) throw new Error('YummyAnime: Kodik page has no urlParams');
    var params;
    try { params = JSON.parse(up[1].replace(/\\'/g, "'")); }
    catch (e2) { throw new Error('YummyAnime: bad Kodik urlParams'); }
    var tm = html.match(/var\s+type\s*=\s*"([^"]+)"/);
    var body = _form({
      d: params.d, d_sign: params.d_sign, pd: params.pd, pd_sign: params.pd_sign,
      ref: params.ref ? decodeURIComponent(params.ref) : REFERER, ref_sign: params.ref_sign,
      bad_user: 'false', cdn_is_working: '1',
      type: tm ? tm[1] : pageType, hash: hash, id: mediaId,
    });
    return fetch('https://kodikplayer.com/ftor', {
      method: 'POST',
      headers: {
        'User-Agent': UA, 'Referer': embed, 'Origin': 'https://kodikplayer.com',
        'X-Requested-With': 'XMLHttpRequest',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Accept': 'application/json, text/javascript, */*; q=0.01',
      },
      body: body, timeoutMs: 20000,
    });
  }).then(function (r) {
    var j;
    try { j = JSON.parse(r.body || 'null'); } catch (e3) { j = null; }
    if (!j) throw new Error('YummyAnime: Kodik returned no JSON');
    var out = [], order = ['1080', '720', '480', '360', '240'], links = j.links || {};
    for (var i = 0; i < order.length; i++) {
      var arr = links[order[i]];
      if (!arr || !arr.length) continue;
      var src = arr[0].src || '';
      if (src.indexOf('//') !== 0 && src.indexOf('http') !== 0) src = _b64(_unrot(src));
      if (src.indexOf('//') === 0) src = 'https:' + src;
      if (!/^https?:\/\//.test(src)) continue;
      out.push({
        url: src, quality: order[i] + 'p',
        container: /\.m3u8/.test(src) || (arr[0].type || '').indexOf('mpegURL') >= 0 ? 'hls' : 'mp4',
        headers: { 'Referer': 'https://kodikplayer.com/', 'User-Agent': UA },
        kind: 'dub', audioLang: 'ru', subtitles: [],
      });
    }
    if (!out.length && j.link) {
      out.push({ url: String(j.link).replace(/^\/\//, 'https://'), quality: 'auto', container: 'hls',
        headers: { 'Referer': 'https://kodikplayer.com/', 'User-Agent': UA },
        kind: 'dub', audioLang: 'ru', subtitles: [] });
    }
    if (!out.length) throw new Error('YummyAnime: Kodik returned no streams');
    return out;
  });
}

function _kodikPlayer(animeId) {
  var url = SITE + '/engine/ajax/controller.php?mod=player&id=' + encodeURIComponent(animeId) + '&slot=0';
  return fetch(url, { headers: _headers({ 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }), timeoutMs: 20000 })
    .then(function (r) {
      var j;
      try { j = JSON.parse(r.body || 'null'); } catch (e) { j = null; }
      if (!j || j.status !== true || !j.data || !j.data.src) throw new Error('YummyAnime: no player for ' + animeId);
      return String(j.data.src);
    });
}

function _kodikEpisodes(serialUrl) {
  var embed = _kodikEmbed(serialUrl);
  return fetch(embed, { headers: _headers({ 'Referer': REFERER }), timeoutMs: 30000 }).then(function (r) {
    if (!r.ok) throw new Error('YummyAnime: Kodik serial HTTP ' + r.status);
    var html = r.body || '';
    var re = /data-id="(\d+)"\s+data-hash="([0-9a-f]+)"\s+data-title="([^"]+)"/g;
    var out = [], seen = {}, m;
    while ((m = re.exec(html)) !== null) {
      if (seen[m[1]]) continue;
      seen[m[1]] = 1;
      var num = Number((m[3].match(/(\d+)/) || [])[1] || (out.length + 1));
      out.push({
        id: m[1],
        title: _text(m[3]),
        number: num,
        url: 'yummy://ep/' + m[1] + '/' + m[2],
      });
    }
    return out;
  });
}

function _episodesFor(pageHtml) {
  var idm = pageHtml.match(/data-player-anime-id="(\d+)"/);
  if (!idm) return Promise.resolve([]);
  return _kodikPlayer(idm[1]).then(function (src) {
    if (!/\/serial\//.test(src)) {
      // A film/single-video embed: one episode pointing at the player itself.
      var m = src.match(/\/(seria|video)\/(\d+)\/([0-9a-f]+)/i);
      if (!m) return [];
      return [{
        id: m[2], title: 'Фильм', number: 1,
        url: 'yummy://ep/' + m[2] + '/' + m[3],
      }];
    }
    return _kodikEpisodes(src);
  });
}

function getDetail(url, opts) {
  var page = _pageUrl(url);
  return _get(page).then(function (html) {
    var t = html.match(/<h1[^>]*itemprop="name"[^>]*>([\s\S]*?)<\/h1>/);
    if (!t) throw new Error('YummyAnime: title page not recognised');
    var title = _strip(t[1]);
    var alt = html.match(/itemprop="alternativeHeadline"[^>]*>([\s\S]*?)<\/div>/);
    var img = html.match(/itemprop="image"[\s\S]*?<img[^>]+src="([^"]+)"/);
    var desc = html.match(/itemprop="description"[^>]*>([\s\S]*?)<\/div>/);
    var year = html.match(/Год выхода:[\s\S]*?<a[^>]*>(\d{4})<\/a>/);
    var genres = [];
    var gl = html.match(/itemprop="genre">([\s\S]*?)<\/span>/);
    if (gl) {
      var gs = gl[1].match(/<a[^>]*>([\s\S]*?)<\/a>/g) || [];
      for (var i = 0; i < gs.length; i++) {
        var g = _strip(gs[i]);
        if (g) genres.push(g);
      }
    }
    var st = html.match(/Статус:<\/span>\s*<span[^>]*>([\s\S]*?)<\/span>/);
    var count = html.match(/movie-item__label">(\d+)\s+серий/);
    return _episodesFor(html).then(function (episodes) {
      return {
        id: _slug(page),
        title: title,
        englishTitle: alt ? _strip(alt[1]) : null,
        cover: img ? _abs(img[1].replace(/&amp;/g, '&')) : null,
        coverHeaders: { 'Referer': REFERER },
        url: 'yummy://' + _slug(page),
        description: desc ? _strip(desc[1]) : '',
        status: st ? (/онгоинг|выходит/i.test(st[1]) ? 'ongoing' : 'completed') : 'unknown',
        genres: genres,
        studios: [],
        year: year ? year[1] : null,
        episodeCount: count ? Number(count[1]) : null,
        type: 'anime',
        sourceId: SOURCE_ID,
        episodes: episodes,
      };
    });
  });
}

function getEpisodes(url, opts) {
  var s = String(url || '');
  if (s.indexOf('yummy://ep/') === 0) return Promise.resolve([]);
  return getDetail(url, opts).then(function (d) { return d.episodes; });
}

function getVideoSources(episodeUrl, fast) {
  var m = String(episodeUrl || '').match(/yummy:\/\/ep\/(\d+)\/([0-9a-f]+)/i);
  if (!m) return Promise.reject(new Error('YummyAnime: bad episode url ' + episodeUrl));
  return _kodikStreams('https://kodikplayer.com/seria/' + m[1] + '/' + m[2] + '/720p');
}
