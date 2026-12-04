import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import 'news_item.dart';

/// The «Новости» feed, built on the phone.
///
/// The server used to pull the feeds, open every article and translate it.
/// This does the same work in the app: RSS from Anime News Network for the
/// anime/manga/novel tabs, Variety + Deadline for films and TV, and Google's
/// public translate endpoint for Russian. Nothing here needs a key or a
/// server, and answers are memoised for the session.
class LocalNewsService {
  LocalNewsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
              headers: {'Accept': '*/*'},
            ),
          );

  final Dio _dio;
  final List<NewsItem> _feed = [];
  String _feedKind = '';
  final Map<int, NewsItem> _byId = {};
  final Map<String, String> _trCache = {};

  static const _ann =
      'https://www.animenewsnetwork.com/news/rss.xml?ann-edition=us';
  static const _variety = 'https://variety.com/feed/';
  static const _deadlineFilm = 'https://deadline.com/v/film/feed/';
  static const _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Hataru';

  Future<List<NewsItem>> feed({int limit = 40, String kind = 'all'}) async {
    if (_feedKind == kind && _feed.isNotEmpty) {
      return _feed.take(limit).toList();
    }
    _feedKind = kind;
    _feed.clear();
    _byId.clear();
    final urls = switch (kind) {
      'movie' || 'tv' => [_variety, _deadlineFilm],
      _ => [_ann],
    };
    final items = <NewsItem>[];
    for (final url in urls) {
      try {
        items.addAll(await _parseFeed(url, kind));
      } catch (e) {
        debugPrint('news: $url failed: $e');
      }
    }
    items.sort((a, b) {
      final x = a.publishedAt, y = b.publishedAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
    // Translate the headlines first — they are what the feed shows.
    final out = <NewsItem>[];
    var done = 0;
    for (final it in items) {
      if (out.length >= limit) break;
      done++;
      final title = await _ru(it.title);
      final summary = it.summary == null ? null : await _ru(it.summary!);
      final translated = NewsItem(
        id: it.id,
        title: title,
        titleOriginal: it.title,
        url: it.url,
        summary: summary,
        image: it.image,
        category: it.category,
        section: it.section,
        source: it.source,
        author: it.author,
        publishedAt: it.publishedAt,
        translated: title != it.title,
      );
      out.add(translated);
      _byId[translated.id] = translated;
      // Keep the user in the loop without flooding: translate serially but
      // stop early when the tab is already full.
      if (done >= limit) break;
    }
    _feed
      ..clear()
      ..addAll(out);
    return out;
  }

  Future<NewsItem> article(NewsItem item) async {
    final known = _byId[item.id] ?? item;
    if (known.hasBody && known.body.isNotEmpty) return known;
    try {
      final res = await _dio.get<String>(
        known.url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'User-Agent': _ua},
        ),
      );
      final doc = html_parser.parse(res.data ?? '');
      var image = known.image;
      if (image == null || image.isEmpty) {
        final og = doc.querySelector('meta[property="og:image"]');
        image = og?.attributes['content'];
      }
      final container = _articleRoot(doc);
      final blocks = <Map<String, dynamic>>[];
      var paragraphs = 0;
      for (final el in container.querySelectorAll('p, img')) {
        if (paragraphs >= 14) break;
        if (el.localName == 'img') {
          final src =
              el.attributes['src'] ??
              el.attributes['data-src'] ??
              el.attributes['data-lazy-src'];
          if (src != null && src.startsWith('http')) {
            blocks.add({'t': 'img', 'u': src});
          }
          continue;
        }
        final text = el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.length < 40) continue;
        if (RegExp(r'(advertisement|subscribe|sign up|all rights reserved)',
                caseSensitive: false)
            .hasMatch(text)) {
          continue;
        }
        blocks.add({'t': 'p', 'x': await _ru(text), 'lead': paragraphs == 0});
        paragraphs++;
      }
      if (blocks.isEmpty && (known.summary ?? '').isNotEmpty) {
        blocks.add({'t': 'p', 'x': known.summary, 'lead': true});
      }
      final full = NewsItem(
        id: known.id,
        title: known.title,
        titleOriginal: known.titleOriginal,
        url: known.url,
        summary: known.summary,
        image: image,
        category: known.category,
        section: known.section,
        source: known.source,
        author: known.author,
        publishedAt: known.publishedAt,
        translated: true,
        hasBody: blocks.isNotEmpty,
        body: [
          for (final b in blocks)
            NewsBlock.fromJson(Map<String, dynamic>.from(b)),
        ],
      );
      _byId[full.id] = full;
      return full;
    } catch (e) {
      debugPrint('news: article failed: $e');
      return known;
    }
  }

  // ── feeds ─────────────────────────────────────────────────────────────────

  Future<List<NewsItem>> _parseFeed(String url, String kind) async {
    final res = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'User-Agent': _ua},
      ),
    );
    final doc = XmlDocument.parse(res.data ?? '');
    final isAnn = url.contains('animenewsnetwork');
    final source = isAnn
        ? 'Anime News Network'
        : url.contains('deadline')
        ? 'Deadline'
        : 'Variety';
    final out = <NewsItem>[];
    for (final node in doc.findAllElements('item')) {
      final title = _text(node, 'title');
      final link = _text(node, 'link');
      if (title.isEmpty || link.isEmpty) continue;
      final desc = html_parser
          .parseFragment(_text(node, 'description'))
          .text
          ?.replaceAll(RegExp(r'\s+'), ' ')
          .trim() ??
          '';
      final cats = [
        for (final c in node.findElements('category'))
          if (c.innerText.trim().isNotEmpty) c.innerText.trim(),
      ];
      final section = isAnn
          ? _annSection(cats)
          : (kind == 'tv' ? 'tv' : 'movie');
      out.add(
        NewsItem(
          id: _stableId(link),
          title: title,
          url: link,
          summary: desc.isEmpty ? null : desc,
          category: _sectionLabel(section),
          section: section,
          source: source,
          author: _text(node, 'dc:creator').isEmpty
              ? null
              : _text(node, 'dc:creator'),
          publishedAt: _date(_text(node, 'pubDate')),
        ),
      );
    }
    return out;
  }

  static String _text(XmlElement node, String name) {
    final el = node.findElements(name).firstOrNull;
    return el?.innerText.trim() ?? '';
  }

  static DateTime? _date(String raw) {
    if (raw.isEmpty) return null;
    // RFC 822: "Thu, 03 Dec 2026 14:15:00 -0500".
    const months = {
      'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
      'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
    };
    final m = RegExp(
      r'(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4})?',
    ).firstMatch(raw);
    if (m == null) return DateTime.tryParse(raw);
    final month = months[m.group(2)!];
    if (month == null) return null;
    var dt = DateTime.utc(
      int.parse(m.group(3)!),
      month,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6) ?? '0'),
    );
    final off = m.group(7);
    if (off != null && off.length == 5) {
      final sign = off.startsWith('-') ? -1 : 1;
      final minutes =
          int.parse(off.substring(1, 3)) * 60 + int.parse(off.substring(3, 5));
      dt = dt.subtract(Duration(minutes: sign * minutes));
    }
    return dt.toLocal();
  }

  static int _stableId(String link) {
    var h = 5381;
    for (final c in link.codeUnits) {
      h = ((h << 5) + h + c) & 0x3fffffff;
    }
    return h;
  }

  static String _annSection(List<String> cats) {
    for (final c in cats) {
      final l = c.toLowerCase();
      if (l.contains('manga') || l.contains('comic')) return 'manga';
      if (l.contains('novel')) return 'novel';
      if (l.contains('game')) return 'game';
      if (l.contains('anime')) return 'anime';
    }
    return 'anime';
  }

  static String _sectionLabel(String section) => switch (section) {
    'manga' => 'Манга',
    'novel' => 'Ранобэ',
    'game' => 'Игры',
    'movie' => 'Кино',
    'tv' => 'Сериалы',
    _ => 'Аниме',
  };

  static dynamic _articleRoot(dynamic doc) {
    dynamic best;
    var bestLen = 0;
    for (final sel in [
      'article',
      '#content-block',
      '.article-body',
      '.entry-content',
      'main',
    ]) {
      final el = doc.querySelector(sel);
      if (el == null) continue;
      final len = el.querySelectorAll('p').length;
      if (len > bestLen) {
        bestLen = len;
        best = el;
      }
    }
    return best ?? doc.body ?? doc.documentElement;
  }

  // ── translation ───────────────────────────────────────────────────────────

  Future<String> _ru(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return clean;
    final hit = _trCache[clean];
    if (hit != null) return hit;
    try {
      final res = await _dio.get<dynamic>(
        'https://translate.googleapis.com/translate_a/single',
        queryParameters: {
          'client': 'gtx',
          'sl': 'en',
          'tl': 'ru',
          'dt': 't',
          'q': clean,
        },
        options: Options(responseType: ResponseType.json),
      );
      final data = res.data;
      final buf = StringBuffer();
      if (data is List && data.isNotEmpty && data.first is List) {
        for (final part in data.first as List) {
          if (part is List && part.isNotEmpty && part.first is String) {
            buf.write(part.first);
          }
        }
      }
      final out = buf.isEmpty ? clean : buf.toString();
      _trCache[clean] = out;
      return out;
    } catch (e) {
      debugPrint('news: translate failed: $e');
      return clean;
    }
  }
}
