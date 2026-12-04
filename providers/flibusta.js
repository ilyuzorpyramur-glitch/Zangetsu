// Flibusta — the book source for Hataru, read straight from the library.
//
// There is no Hataru server any more: the phone asks Flibusta itself for the
// book text and splits it into chapters on the device.
//
//   flibusta://title/<book>            title   → the book's chapter list
//   flibusta://chapter/<book>/<n>      chapter → that chapter's HTML
//
// The whole book arrives on one page (`/b/<id>/read`, a few hundred KB to a
// couple of MB); chapter headings are `<h3 class=book>`. We fetch that page
// once per book, keep the cuts in memory, and answer every chapter from it.

var BASE = 'https://flibusta.is';
var SOURCE_ID = 'flibusta';
var HEADING = /<h3\s+class=["']?book["']?\s*>/gi;

// Last few books, so prev/next chapter does not refetch the whole novel.
var _cache = {};
var _order = [];

function _html(path) {
  return fetch(BASE + path, {
    headers: { 'Accept': 'text/html', 'User-Agent': 'Mozilla/5.0 Hataru' },
    timeoutMs: 120000,
  }).then(function (r) {
    if (!r.ok) throw new Error('Flibusta: HTTP ' + r.status);
    var body = r.body || '';
    if (!body) throw new Error('Flibusta: пустой ответ');
    return body;
  });
}

function _entities(s) {
  return String(s || '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#0?39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&');
}

function _plain(s) {
  return _entities(String(s || '').replace(/<[^>]*>/g, ' '))
    .replace(/\s+/g, ' ')
    .trim();
}

function _book(url) {
  var m = String(url || '').match(/^flibusta:\/\/title\/(\d+)/);
  return m ? m[1] : null;
}

function _remember(book, prepared) {
  _cache[book] = prepared;
  _order.push(book);
  while (_order.length > 3) {
    var old = _order.shift();
    if (old !== book) delete _cache[old];
  }
}

// Fetch the book once and record where every chapter starts.
function _prepare(book) {
  if (_cache[book]) return Promise.resolve(_cache[book]);
  return _html('/b/' + book + '/read').then(function (html) {
    var marks = [];
    var m;
    HEADING.lastIndex = 0;
    while ((m = HEADING.exec(html)) !== null) {
      marks.push(m.index);
    }
    // A heading with almost no text under it is a part title or a divider,
    // not a chapter: its title is carried into the next real chapter instead
    // of becoming an almost empty page.
    var cuts = [];
    var titles = [];
    var prefix = '';
    for (var i = 0; i < marks.length; i++) {
      var end = i + 1 < marks.length ? marks[i + 1] : html.length;
      var block = html.slice(marks[i], end);
      var open = block.indexOf('>');
      var close = block.indexOf('</h3>');
      var name = close > open ? _plain(block.slice(open + 1, close)) : '';
      var body = _plain(block.slice(close > 0 ? close + 5 : 0));
      if (body.length < 400) {
        if (name) prefix = prefix ? prefix + '. ' + name : name;
        continue;
      }
      cuts.push(marks[i]);
      titles.push(prefix ? prefix + '. ' + (name || ('Глава ' + (i + 1))) : (name || ('Глава ' + (i + 1))));
      prefix = '';
    }
    var prepared = { html: html, cuts: cuts, titles: titles };
    _remember(book, prepared);
    return prepared;
  });
}

function getInfo() {
  return {
    name: 'Флибуста',
    lang: 'ru',
    baseUrl: BASE,
    logo: BASE + '/sites/default/files/bluebreeze_favicon.ico',
    type: 'novel',
    version: '2.0.0',
  };
}

async function getDetail(url) {
  var book = _book(url);
  if (!book) throw new Error('flibusta: bad url ' + url);
  var d = await _prepare(book);
  if (!d.cuts.length) throw new Error('Flibusta: нет текста');
  var episodes = [];
  for (var i = 0; i < d.cuts.length; i++) {
    episodes.push({
      id: String(i),
      title: d.titles[i],
      number: i,
      url: 'flibusta://chapter/' + book + '/' + i,
      scanlator: 'Флибуста',
    });
  }
  return {
    id: book,
    title: '',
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
  var d = await _prepare(m[1]);
  var n = parseInt(m[2], 10);
  if (!d.cuts.length || n < 0 || n >= d.cuts.length) {
    throw new Error('Flibusta: глава не найдена');
  }
  var start = d.cuts[n];
  var end = n + 1 < d.cuts.length ? d.cuts[n + 1] : d.html.length;
  var html = d.html.slice(start, end).trim();
  if (!html) throw new Error('Flibusta: пустая глава');
  return '<div class="book">' + html + '</div>';
}
