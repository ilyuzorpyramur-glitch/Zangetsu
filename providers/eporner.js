// Eporner — the adult video source for Hataru.
//
// The catalogue server keeps one card per clip (title, cover, tags, views)
// and resolves the stream on demand: the phone asks our API for a direct mp4
// and plays it itself, so no video ever passes through the 1 GB catalogue
// VPS. Two schemes:
//
//   eporner://video/<id>  title  → one playable episode
//   eporner://play/<id>   stream → /api/v1/porn/stream?id=<id>
//
// The same provider serves «Порно» (live-action clips) and «Хентай» (the
// hentai/animation half of the same catalogue).

var API = 'https://82-22-53-78.sslip.io';
var SOURCE_ID = 'eporner';

function _json(url) {
  return fetch(url, {
    headers: { 'Accept': 'application/json' },
    timeoutMs: 30000,
  }).then(function (r) {
    if (!r.ok) throw new Error('Eporner: HTTP ' + r.status);
    var body = r.body || '';
    try { return JSON.parse(body); }
    catch (e) { throw new Error('Eporner: bad JSON'); }
  });
}

function _id(url, kind) {
  var s = String(url || '');
  var m = s.match(new RegExp('^eporner://' + kind + '/([A-Za-z0-9]+)', 'i'));
  return m ? m[1] : null;
}

function getInfo() {
  return {
    name: 'Eporner',
    lang: 'ru',
    baseUrl: 'https://www.eporner.com',
    logo: 'https://www.eporner.com/favicon.ico',
    type: 'movie',
    version: '1.0.0',
  };
}

async function getDetail(url) {
  var id = _id(url, 'video');
  if (!id) throw new Error('eporner: bad url ' + url);
  return {
    id: id,
    title: '',
    url: url,
    type: 'movie',
    sourceId: SOURCE_ID,
    // One clip is one episode. The player asks getVideoSources for its file.
    episodes: [{
      id: id,
      title: 'Видео',
      number: 1,
      url: 'eporner://play/' + id,
      scanlator: 'Eporner',
    }],
  };
}

async function getEpisodes(url) {
  var d = await getDetail(url);
  return d.episodes;
}

async function getVideoSources(episodeUrl) {
  var id = _id(episodeUrl, 'play');
  if (!id) throw new Error('eporner: bad episode url ' + episodeUrl);
  var d = await _json(API + '/api/v1/porn/stream?id=' + id);
  if (!d.url) throw new Error('Eporner: no stream');
  return [{
    url: d.url,
    quality: 'HD',
    container: 'mp4',
    label: 'Eporner · mp4',
  }];
}
