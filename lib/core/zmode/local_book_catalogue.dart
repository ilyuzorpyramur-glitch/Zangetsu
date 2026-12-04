import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:html/parser.dart' as html_parser;

import '../models/home_section.dart';
import '../models/media_detail.dart';
import '../models/media_item.dart';
import '../models/provider_info.dart';
import 'zmode_ids.dart';

/// The «Книги» shelf, built on the phone from Flibusta itself.
///
/// The books tab used to be rows of our own server database, filled by an
/// importer that walked Flibusta. The catalogue VPS is gone, so the phone now
/// reads the same library directly:
///
///  * OPDS (`/opds/new/<page>/new`, `/opds/newgenres`, `/opds/search`) gives
///    cover art and pagination for the shelves and search — that is what the
///    home rows use;
///  * the book page (`/b/<id>`) gives the annotation, authors, series and the
///    genres for the detail screen;
///  * the text itself comes from the bundled `flibusta` provider, which reads
///    `/b/<id>/read` and splits the book into chapters on the device.
class LocalBookCatalogue {
  LocalBookCatalogue(this._dio);

  final Dio _dio;

  static const String base = 'https://flibusta.is';
  static const String coverScheme = 'http://opds-spec.org/image';

  /// How many genre shelves to show under «Новинки». Each holds the books
  /// added to that genre this week, so the rows stay small and fresh.
  static const int _genreRows = 8;

  Options _options({Duration timeout = const Duration(seconds: 25)}) => Options(
    headers: const {
      'Accept': 'application/atomsvc+xml,application/xml,text/html',
      'User-Agent': 'Mozilla/5.0 (Linux; Android 14) Hataru',
    },
    responseType: ResponseType.plain,
    receiveTimeout: timeout,
    validateStatus: (s) => s != null && s < 500,
  );

  Future<String> _get(
    String path, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final res = await _dio.get<dynamic>(
      '$base$path',
      options: _options(timeout: timeout),
    );
    if (res.statusCode != 200) {
      throw StateError('Flibusta: HTTP ${res.statusCode} для $path');
    }
    return '${res.data ?? ''}';
  }

  // ── shelves ──────────────────────────────────────────────────────────────

  Future<List<HomeSection>> home(ZKind kind) async {
    final rows = <HomeSection>[];
    final fresh = await _feed('/opds/new/0/new', title: 'Новинки');
    if (fresh != null && fresh.items.isNotEmpty) rows.add(fresh);

    final genres = await _newGenres();
    final loaded = await Future.wait([
      for (final g in genres.take(_genreRows))
        _feed(
          '/opds/new/0/newgenres/${g.id}',
          title: g.title,
          rowId: 'ng:${g.id}',
        ).catchError((Object e) {
          debugPrint('[books-local] row ${g.title} failed: $e');
          return null;
        }),
    ]);
    for (final row in loaded) {
      if (row != null && row.items.isNotEmpty) rows.add(row);
    }
    return rows;
  }

  Future<List<MediaItem>> browseRow(String rowId, int page) async {
    if (rowId == 'new') {
      final row = await _feed(
        '/opds/new/${page - 1}/new',
        title: 'Новинки',
        rowId: 'new',
      );
      return row?.items ?? const [];
    }
    if (rowId.startsWith('ng:')) {
      if (page > 1) return const [];
      final id = rowId.substring(3);
      final row = await _feed(
        '/opds/new/0/newgenres/$id',
        title: '',
        rowId: rowId,
      );
      return row?.items ?? const [];
    }
    return const [];
  }

  Future<List<MediaItem>> search(String query, ZKind kind) async {
    final q = query.trim();
    if (q.isEmpty) {
      final row = await _feed(
        '/opds/new/0/new',
        title: 'Новинки',
        rowId: 'new',
      );
      return row?.items ?? const [];
    }
    final path =
        '/opds/search?searchType=books&searchTerm=${Uri.encodeQueryComponent(q)}';
    final row = await _feed(path, title: 'Поиск');
    return row?.items ?? const [];
  }

  Future<HomeSection?> _feed(
    String path, {
    required String title,
    String? rowId,
  }) async {
    final body = await _get(path);
    final items = _parseFeed(body);
    if (items.isEmpty) return null;
    return HomeSection(
      title: title,
      items: items,
      more: rowId == null
          ? null
          : BrowseMore(
              sourceId: ZmodeIds.sourceId,
              kind: 'zm_books',
              categoryId: rowId,
            ),
    );
  }

  /// Genres that received books this week, most active first. That is a much
  /// better "what is in this tab" list than the full 200-genre index.
  Future<List<({String id, String title})>> _newGenres() async {
    try {
      final body = await _get('/opds/newgenres');
      final out = <({String id, String title})>[];
      for (final entry in _entries(body)) {
        final link = _link(entry, null);
        final m = RegExp(r'/opds/new/\d+/newgenres/(\d+)').firstMatch(link);
        if (m == null) continue;
        final title = _text(entry, 'title');
        if (title.isEmpty) continue;
        out.add((id: m.group(1)!, title: title));
      }
      return out;
    } catch (e) {
      debugPrint('[books-local] genres failed: $e');
      return const [];
    }
  }

  // ── OPDS parsing ─────────────────────────────────────────────────────────

  List<String> _entries(String body) {
    final out = <String>[];
    final re = RegExp(r'<entry>(.*?)</entry>', dotAll: true);
    for (final m in re.allMatches(body)) {
      out.add(m.group(1)!);
    }
    return out;
  }

  static String _text(String chunk, String tag) {
    final m = RegExp('<$tag[^>]*>(.*?)</$tag>', dotAll: true).firstMatch(chunk);
    return _plain(m?.group(1) ?? '');
  }

  static String _plain(String raw) => _entities(
    raw.replaceAll(RegExp(r'<[^>]+>'), ' '),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _link(String chunk, String? rel) {
    final re = RegExp(r'<link\s+([^>]*?)/?>', dotAll: true);
    for (final m in re.allMatches(chunk)) {
      final attrs = m.group(1) ?? '';
      if (rel != null) {
        final relM = RegExp(r'rel="([^"]*)"').firstMatch(attrs);
        if (relM == null || relM.group(1) != rel) continue;
      }
      final href = RegExp(r'href="([^"]*)"').firstMatch(attrs);
      if (href != null) return _entities(href.group(1) ?? '');
    }
    return '';
  }

  List<MediaItem> _parseFeed(String body) {
    final items = <MediaItem>[];
    for (final entry in _entries(body)) {
      final title = _text(entry, 'title');
      if (title.isEmpty) continue;
      // The acquisition link carries the book id: /b/<id>/fb2/opds.
      final acquisition = _link(
        entry,
        'http://opds-spec.org/acquisition/open-access',
      );
      final idMatch = RegExp(r'/b/(\d+)/').firstMatch(acquisition);
      if (idMatch == null) continue;
      final bookId = idMatch.group(1)!;
      final authors = <String>[];
      for (final a in RegExp(
        r'<author>(.*?)</author>',
        dotAll: true,
      ).allMatches(entry)) {
        final name = _text(a.group(1)!, 'name');
        if (name.isNotEmpty) authors.add(name);
      }
      final covers = RegExp(r'<link\s+([^>]*)/?>', dotAll: true)
          .allMatches(entry)
          .map((m) => m.group(1) ?? '')
          .where((a) => a.contains('rel="$coverScheme"'))
          .toList();
      String? cover;
      if (covers.isNotEmpty) {
        final href = RegExp(r'href="([^"]*)"').firstMatch(covers.first);
        if (href != null) cover = '$base${_entities(href.group(1) ?? '')}';
      }
      final canonical = ZCanonical(ZKind.book, 'fl:$bookId');
      items.add(
        MediaItem(
          id: canonical.id,
          title: title,
          cover: cover,
          url: ZmodeIds.showUrl(canonical),
          type: ProviderType.novel,
          sourceId: ZmodeIds.sourceId,
          genres: _categories(entry).take(3).toList(),
        ),
      );
    }
    return items;
  }

  static List<String> _categories(String entry) => [
    for (final m in RegExp(r'<category\s+term="([^"]*)"').allMatches(entry))
      _entities(m.group(1)!).trim(),
  ].where((s) => s.isNotEmpty).toList();

  // ── one book ─────────────────────────────────────────────────────────────

  Future<MediaDetail> detail(ZCanonical c) async {
    final bookId = c.id.startsWith('fl:') ? c.id.substring(3) : c.id;
    if (!RegExp(r'^\d+$').hasMatch(bookId)) {
      throw ArgumentError('books-local: bad id ${c.id}');
    }
    final body = await _get('/b/$bookId');
    final doc = html_parser.parse(body);
    final rawTitle = doc.querySelector('h1.title')?.text.trim() ?? '';
    final title = _cleanTitle(rawTitle);
    if (title.isEmpty) throw StateError('Flibusta: карточка не найдена');

    // Authors sit between the title and the file line (or the cover art);
    // the comment feed below the annotation also links authors, so cut the
    // region before parsing.
    var head = body;
    final titleAt = head.indexOf('<h1 class="title"');
    if (titleAt >= 0) head = head.substring(titleAt);
    final cut = [
      head.indexOf('Cover image'),
      head.indexOf('&nbsp; издание'),
      head.indexOf('Добавлена:'),
      head.indexOf('<h2>Аннотация</h2>'),
    ].where((i) => i > 0);
    if (cut.isNotEmpty) {
      head = head.substring(0, cut.reduce((a, b) => a < b ? a : b));
    }
    final authors = <String>[];
    for (final m in RegExp(r'<a href="/a/\d+">([^<]*)</a>').allMatches(head)) {
      final name = _plain(m.group(1) ?? '');
      if (name.isNotEmpty && !authors.contains(name)) authors.add(name);
    }

    final coverEl = doc.querySelector('img[alt="Cover image"]');
    final coverSrc = coverEl?.attributes['src'];
    final cover = coverSrc == null || coverSrc.isEmpty
        ? null
        : '$base$coverSrc';

    String? description;
    final paragraphs = <String>[];
    final nodes = doc.querySelectorAll('h2');
    for (final h2 in nodes) {
      if (!h2.text.trim().toLowerCase().startsWith('аннотация')) continue;
      var n = h2.nextElementSibling;
      while (n != null && n.localName != 'h2' && n.localName != 'hr') {
        final t = n.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t.isNotEmpty) paragraphs.add(t);
        n = n.nextElementSibling;
      }
      break;
    }
    if (paragraphs.isNotEmpty) description = paragraphs.join('\n\n');

    final genres = <String>[];
    for (final a in doc.querySelectorAll('a.genre')) {
      final t = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty && !genres.contains(t)) genres.add(t);
    }

    String? series;
    final seriesA = doc.querySelector('a[href^="/s/"]');
    if (seriesA != null) {
      final t = seriesA.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) series = t;
    }

    final readable = body.contains('href="/b/$bookId/read"');
    final canonical = ZCanonical(ZKind.book, 'fl:$bookId');
    return MediaDetail(
      id: canonical.id,
      title: title,
      cover: cover,
      url: ZmodeIds.showUrl(canonical),
      description: description,
      genres: genres,
      status: readable ? MediaStatus.completed : MediaStatus.unknown,
      type: ProviderType.novel,
      sourceId: 'flibusta',
      format: 'Книга',
      authors: authors,
      studios: [if (series != null) series],
    );
  }

  /// Flibusta appends the file format to the page title: «Толкиен (djvu)».
  static String _cleanTitle(String raw) => raw
      .replaceAll(
        RegExp(
          r'\s*\((fb2|epub|djvu|pdf|mobi|txt|doc|html)\)\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();

  static String _entities(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.tryParse(m.group(1)!) ?? 32),
      );
}
