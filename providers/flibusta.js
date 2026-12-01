// Flibusta — the book source for Hataru.
//
// The catalogue keeps the card (title, annotation, cover) and the server
// downloads the book once, parses it into chapters and translates a chapter
// that is not Russian. The phone only asks our API:
//
//   flibusta://title/<book>            title   → /api/v1/book/chapters
//   flibusta://chapter/<book>/<n>      chapter → /api/v1/book/chapter

var API = 'https://82-22-53-78.sslip.io';
var SOURCE_ID = 'flibusta';

function _json(url) {
  return fetch(url, {
    headers: { 'Accept': 'application/json' },
    // The first open of a book makes the server fetch and parse it from
    // Flibusta (10–40 s for a big novel); the phone must outwait that.
    timeoutMs: 120000,
  }).then(function (r) {
    if (!r.ok) throw new Error('Flibusta: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('Flibusta: bad JSON'); }
  });
}

function _book(url) {
  var m = String(url || '').match(/^flibusta:\/\/title\/(\d+)/);
  return m ? m[1] : null;
}

function getInfo() {
  return {
    name: 'Flibusta',
    lang: 'ru',
    baseUrl: 'https://flibusta.is',
    logo: 'https://flibusta.is/favicon.ico',
    type: 'novel',
    version: '1.0.0',
  };
}

async function getDetail(url) {
  var book = _book(url);
  if (!book) throw new Error('flibusta: bad url ' + url);
  var d = await _json(API + '/api/v1/book/chapters?book=' + encodeURIComponent(book));
  var chapters = d.chapters || [];
  if (!chapters.length) throw new Error('Flibusta: нет текста');
  var episodes = [];
  for (var i = 0; i < chapters.length; i++) {
    var c = chapters[i];
    episodes.push({
      id: String(c.n),
      title: (c.title || ('Глава ' + (c.n + 1))).trim(),
      number: c.n,
      url: 'flibusta://chapter/' + book + '/' + c.n,
      scanlator: 'Flibusta',
    });
  }
  return {
    id: book,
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
  var m = String(url || '').match(/^flibusta:\/\/chapter\/(\d+)\/(\d+)/);
  if (!m) throw new Error('flibusta: bad chapter url ' + url);
  var d = await _json(API + '/api/v1/book/chapter?book=' + m[1] + '&n=' + m[2] +
    '&translate=1&target=ru');
  var html = d.html || '';
  if (!html) throw new Error('Flibusta: пустая глава');
  return html;
}
