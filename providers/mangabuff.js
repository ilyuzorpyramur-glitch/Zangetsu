// MangaBuff (mangabuff.ru) — Russian manga/manhwa/manhua source.
//
// Site structure ported from keiyoushi/extensions-source `src/ru/mangabuff`
// (MangaBuff.kt, v1.6.8), which is the maintained reference for the HTML:
//   catalog  /manga?sort=real_views|updated_at&page=N   .cards .cards__item
//   search   /search?type=manga&q=<q>&page=N            (min 3 chars)
//   details  /manga/<slug>                              h1, .manga__*
//   chapters a.chapters__item (+ POST /chapters/load when >100)
//   pages    .reader__pages .reader__item img           (src or data-src)
//
// The site is region-locked (DDoS-Guard serves "not available" outside RU), so
// it is fetched from the phone itself — never from our catalogue server.

var SOURCE_ID = 'mangabuff';
var SITE = 'https://mangabuff.ru';
var UA = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Mobile Safari/537.36';

// The one thing Dio's fetch does not do for us: keep cookies. The chapter
// "load more" POST is a Laravel form that needs the session cookie AND the
// CSRF token from the same page, so the jar lives here for the session.
var _jar = {};

function _absorbCookies(res) {
  try {
    var raw = '';
    var h = (res && res.headers) || {};
    for (var k in h) {
      if (!h.hasOwnProperty(k)) continue;
      if (String(k).toLowerCase() === 'set-cookie') raw += '; ' + h[k];
    }
    if (!raw) return;
    var m;
    // Headers arrive as one joined string, so cookies are separated by ", " as
    // well as by "; ". Values never contain either character here.
    var re = /(?:^|[;,])\s*([A-Za-z0-9_\-]+)=([^;,]*)/g;
    while ((m = re.exec(raw)) !== null) {
      var name = m[1], value = m[2];
      if (name === 'path' || name === 'expires' || name === 'domain' ||
          name === 'samesite' || name === 'max-age' || name === 'httponly') continue;
      _jar[name] = value;
    }
  } catch (e) { /* a broken cookie must never break a fetch */ }
}

function _cookieHeader() {
  var out = [];
  for (var k in _jar) {
    if (_jar.hasOwnProperty(k) && _jar[k]) out.push(k + '=' + _jar[k]);
  }
  return out.join('; ');
}

async function _get(url, extra) {
  var headers = {
    'User-Agent': UA,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
    'Referer': SITE + '/',
  };
  if (extra) for (var k in extra) if (extra.hasOwnProperty(k)) headers[k] = extra[k];
  var cookie = _cookieHeader();
  if (cookie) headers['Cookie'] = cookie;
  var res = await fetch(url, { headers: headers });
  _absorbCookies(res);
  return res;
}

async function _post(url, body, extra) {
  var headers = {
    'User-Agent': UA,
    'Accept': 'application/json, text/javascript, */*; q=0.01',
    'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8',
    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': SITE,
    'Referer': SITE + '/',
  };
  if (extra) for (var k in extra) if (extra.hasOwnProperty(k)) headers[k] = extra[k];
  var cookie = _cookieHeader();
  if (cookie) headers['Cookie'] = cookie;
  var res = await fetch(url, { method: 'POST', headers: headers, body: body });
  _absorbCookies(res);
  return res;
}

function _strip(s) {
  return htmlText(String(s || ''));
}

function _attr(tag, name) {
  var m = new RegExp(name + '\\s*=\\s*"([^"]*)"', 'i').exec(tag || '');
  if (!m) m = new RegExp(name + "\\s*=\\s*'([^']*)'", 'i').exec(tag || '');
  return m ? m[1] : '';
}

function _abs(url, base) {
  if (!url) return '';
  if (/^https?:\/\//i.test(url)) return url;
  return absUrl(url, base || SITE + '/');
}

// ── catalogue cards ────────────────────────────────────────────────────────
// <a href="https://mangabuff.ru/manga/<slug>" class="cards__item" data-id="…">
//   <div class="cards__img" style="background-image: url('/x180/img/…')">
//   <div class="cards__name">…</div><div class="cards__info">Манхва, Экшен</div>
function _parseCards(html) {
  var out = [];
  var re = /<a\s+href="([^"]+)"\s+class="cards__item"[^>]*>([\s\S]{0,900}?)<\/a>/g;
  var m;
  while ((m = re.exec(html)) !== null) {
    var href = m[1], chunk = m[2];
    var name = /class="cards__name"[^>]*>([\s\S]*?)<\/div>/.exec(chunk);
    var info = /class="cards__info"[^>]*>([\s\S]*?)<\/div>/.exec(chunk);
    var img = /background-image:\s*url\('([^']+)'\)/.exec(chunk);
    var slug = href.split('?')[0].replace(/\/$/, '').split('/').pop();
    if (!slug || slug === 'manga') continue;
    out.push({
      id: slug,
      title: _strip(name ? name[1] : slug),
      url: 'mangabuff://manga/' + slug,
      cover: img ? _abs(img[1]) : SITE + '/img/manga/posters/' + slug + '.jpg',
      type: 'manga',
      sourceId: SOURCE_ID,
      description: info ? _strip(info[1]) : null,
    });
  }
  return out;
}

function _hasNext(html) {
  return /pagination__button[^>]*>\s*<a[^>]*>\s*Вперёд/.test(html) ||
    /href="[^"]*page=[^"]*"[^>]*class="[^"]*pagination[^"]*"[^>]*>\s*Вперёд/.test(html);
}

// ── chapters ──────────────────────────────────────────────────────────────
function _chapterNumber(chunk, chapterAttr) {
  var n = chapterAttr || '';
  if (!n) {
    var v = /class="chapters__value"[^>]*>([\s\S]*?)<\/div>/.exec(chunk);
    n = v ? _strip(v[1]).replace(/^[^\d]*/, '') : '';
  }
  n = String(n).replace(',', '.').replace(/[^\d.]/g, '');
  var f = parseFloat(n);
  return isFinite(f) ? f : null;
}

function _parseChapters(html, baseUrl) {
  var out = [];
  var re = /<a\s+href="([^"]+)"\s+class="chapters__item"([^>]*)>([\s\S]*?)<\/a>/g;
  var m;
  while ((m = re.exec(html)) !== null) {
    var href = m[1], attrs = m[2], chunk = m[3];
    var url = _abs(href, baseUrl || SITE + '/');
    var nameM = /class="chapters__name"[^>]*>([\s\S]*?)<\/div>/.exec(chunk);
    var volM = /class="chapters__volume"[^>]*>([\s\S]*?)<\/div>/.exec(chunk);
    var num = _chapterNumber(chunk, _attr(attrs, 'data-chapter'));
    var vol = volM ? _strip(volM[1]).replace(/[^\d]/g, '') : '';
    var name = nameM ? _strip(nameM[1]) : '';
    var label = 'Глава ' + (num == null ? '' : num);
    if (vol) label = 'Том ' + vol + ' · ' + label;
    if (name) label += '. ' + name;
    out.push({
      id: url.replace(SITE, ''),
      title: label.trim(),
      name: label.trim(),
      number: num,
      url: url,
      date: _attr(attrs, 'data-chapter-date') || null,
      scanlator: 'MangaBuff',
    });
  }
  return out;
}

function _csrf(html) {
  var m = /name="csrf-token"\s+content="([^"]+)"/.exec(html) ||
    /content="([^"]+)"\s+name="csrf-token"/.exec(html);
  return m ? m[1] : '';
}

function _slugFromUrl(url) {
  var u = String(url || '');
  u = u.replace(/^mangabuff:\/\/manga\//, '').replace(/^\/?manga\//, '');
  return u.split('?')[0].split('#')[0].replace(/\/$/, '');
}

// ── provider contract ─────────────────────────────────────────────────────
function getInfo() {
  return {
    name: 'MangaBuff',
    lang: 'ru',
    baseUrl: SITE,
    logo: SITE + '/favicon.ico',
    type: 'manga',
    version: '1.0.0',
  };
}

async function popular(page, opts) {
  var p = page || 1;
  var url = SITE + '/manga?sort=real_views' + (p > 1 ? '&page=' + p : '');
  var res = await _get(url);
  var html = await res.text();
  return _parseCards(html);
}

async function search(query, page, opts) {
  var q = String(query || '').trim();
  if (q.length < 3) return [];
  var p = page || 1;
  var url = SITE + '/search?type=manga&q=' + encodeURIComponent(q) +
    (p > 1 ? '&page=' + p : '');
  var res = await _get(url);
  var html = await res.text();
  return _parseCards(html);
}

// Chapters of a title page. HTML carries the newest 100; the rest comes from a
// XHR form ($baseUrl/chapters/load, manga_id from .manga[data-id]) that needs
// the page's CSRF token and session cookie.
async function _loadChapters(pageUrl, html) {
  var chapters = _parseChapters(html, pageUrl);
  if (!/load-chapters-trigger/.test(html)) return chapters;

  async function fetchMore(pageHtml) {
    var idM = /<div[^>]*class="manga"[^>]*data-id="(\d+)"/.exec(pageHtml);
    var token = _csrf(pageHtml);
    if (!idM || !token) return null;
    var res = await _post(SITE + '/chapters/load', 'manga_id=' + idM[1], {
      'X-CSRF-TOKEN': token,
      'Referer': pageUrl,
    });
    if (res.status === 419) return { expired: true }; // session/token mismatch
    var body = await res.text();
    var payload = null;
    try { payload = JSON.parse(body); } catch (e) { payload = null; }
    return payload && payload.content ? payload : null;
  }

  var more = await fetchMore(html);
  if (more && more.expired) {
    // Laravel rotated the session between the two requests: take a fresh page
    // (which also refreshes the cookies) and try exactly once more.
    var again = await _get(pageUrl);
    more = await fetchMore(await again.text());
  }
  if (!more || !more.content) return chapters;
  return chapters.concat(_parseChapters(more.content, pageUrl));
}

async function getEpisodes(url) {
  var slug = _slugFromUrl(url);
  if (!slug) return [];
  var pageUrl = SITE + '/manga/' + slug;
  var res = await _get(pageUrl);
  if (res.status === 404) return [];
  var html = await res.text();
  return _loadChapters(pageUrl, html);
}

async function getDetail(url) {
  var slug = _slugFromUrl(url);
  if (!slug) throw new Error('mangabuff: bad url ' + url);
  var pageUrl = SITE + '/manga/' + slug;
  var res = await _get(pageUrl);
  var html = await res.text();
  if (res.status === 404) throw new Error('MangaBuff: нет такого тайтла (' + slug + ')');

  var h1 = /<h1[^>]*>([\s\S]*?)<\/h1>/.exec(html);
  var title = h1 ? _strip(h1[1]) : slug;
  var desc = /class="manga__description"[^>]*>([\s\S]*?)<\/div>/.exec(html);
  // Poster: the mobile block always carries a plain <img> (the desktop one is
  // a CSS background), so it is the reliable one to read.
  var cover = /<img[^>]*class="manga-mobile__image"[^>]*(?:data-src|src)="([^"]+)"/.exec(html) ||
    /<img[^>]*(?:data-src|src)="([^"]+)"[^>]*class="manga-mobile__image"/.exec(html);

  // The info strip holds «Манга · 2026 · Завершен» on the page as separate
  // links; genres are the /genres/… tag links.
  var infoIdx = html.indexOf('manga-mobile__info');
  var info = infoIdx >= 0 ? html.substr(infoIdx, 2500) : '';
  var status = 'unknown';
  if (/Завершен/i.test(info)) status = 'completed';
  else if (/Продолжается/i.test(info)) status = 'ongoing';
  else if (/Заморожен/i.test(info)) status = 'hiatus';
  else if (/Заброшен/i.test(info)) status = 'cancelled';

  // The same strip carries the year («Манга · 2026 · Завершен»); the app uses
  // it to refuse a same-name title from another year.
  var yearM = /(?:19|20)\d{2}/.exec(info);

  var genres = [];
  var gRe = /<a[^>]+href="(?:https?:\/\/mangabuff\.ru)?\/genres\/[^"]*"[^>]*>([\s\S]*?)<\/a>/g, gm;
  while ((gm = gRe.exec(html)) !== null) {
    var g = _strip(gm[1]);
    if (g && genres.indexOf(g) === -1 && genres.length < 12) genres.push(g);
  }

  var chapters = await _loadChapters(pageUrl, html);
  return {
    id: slug,
    title: title,
    url: 'mangabuff://manga/' + slug,
    cover: cover ? _abs(cover[1]) : SITE + '/img/manga/posters/' + slug + '.jpg',
    description: desc ? _strip(desc[1]) : undefined,
    status: status,
    year: yearM ? yearM[0] : null,
    genres: genres,
    studios: [],
    type: 'manga',
    sourceId: SOURCE_ID,
    episodes: chapters,
  };
}

async function getPages(chapterUrl) {
  var url = String(chapterUrl || '');
  if (!/^https?:\/\//i.test(url)) url = SITE + '/' + url.replace(/^\/+/, '');
  var res = await _get(url, { 'Referer': SITE + '/' });
  var html = await res.text();
  var pages = [];
  var scope = /class="reader__pages"([\s\S]*)/.exec(html);
  var body = scope ? scope[1] : html;
  var re = /<div[^>]*class="reader__item[^"]*"[^>]*>[\s\S]{0,400}?<img([^>]*)>/g;
  var m;
  while ((m = re.exec(body)) !== null) {
    var tag = m[1];
    var src = _attr(tag, 'data-src') || _attr(tag, 'src');
    if (!src) continue;
    var abs = _abs(src, url);
    if (!/^https?:\/\//i.test(abs)) continue;
    if (/\/assets\//.test(abs)) continue; // placeholder art, not a page
    pages.push({ url: abs, headers: { 'User-Agent': UA, 'Referer': SITE + '/' } });
  }
  return pages;
}
