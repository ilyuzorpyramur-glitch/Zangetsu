import 'package:flutter/foundation.dart' show debugPrint;

/// One block of a story: a paragraph, or a picture with its caption.
///
/// The server keeps the article's own order, so the picture of the person or
/// the show the story is about sits exactly where the author put it.
class NewsBlock {
  const NewsBlock.paragraph(this.text, {this.lead = false})
    : image = null,
      caption = null;

  const NewsBlock.image(this.image, {this.caption})
    : text = null,
      lead = false;

  final String? text;
  final bool lead;
  final String? image;
  final String? caption;

  bool get isImage => image != null && image!.isNotEmpty;

  factory NewsBlock.fromJson(Map<String, dynamic> j) {
    final t = (j['t'] as String?) ?? 'p';
    if (t == 'img') {
      return NewsBlock.image(
        (j['u'] as String?) ?? '',
        caption: (j['c'] as String?)?.trim(),
      );
    }
    return NewsBlock.paragraph(
      (j['x'] as String?)?.trim() ?? '',
      lead: j['lead'] == true,
    );
  }
}

/// One item of the «Новости» feed.
///
/// The server pulls Anime News Network's RSS, opens the article once, keeps its
/// paragraphs and pictures, and translates the text to Russian on the VPS
/// (Google, Gemini as backup). [body] is filled only when the full story was
/// requested — the feed itself stays a headline and a picture.
class NewsItem {
  const NewsItem({
    required this.id,
    required this.title,
    required this.url,
    this.titleOriginal,
    this.summary,
    this.image,
    this.videoId,
    this.category,
    this.section,
    this.source,
    this.author,
    this.publishedAt,
    this.translated = false,
    this.hasBody = false,
    this.body = const [],
  });

  final int id;
  final String title;
  final String url;

  /// The English headline, shown as a small line when the translation exists.
  final String? titleOriginal;
  final String? summary;
  final String? image;

  /// 11-character YouTube id; the phone resolves the stream itself, so the
  /// server never stores or serves video.
  final String? videoId;

  /// Russian label of the story's section: «Аниме», «Манга», «Игры»…
  final String? category;

  /// Machine name of the section (`anime`, `manga`, `novel`, `dorama`, `movie`,
  /// `tv`…): the feed is filtered by it.
  final String? section;

  /// Where the story comes from: «Anime News Network» or «Variety».
  final String? source;
  final String? author;
  final DateTime? publishedAt;
  final bool translated;

  /// True when the server already has the whole story in Russian.
  final bool hasBody;

  /// Paragraphs and pictures of the story, in the author's order.
  final List<NewsBlock> body;

  bool get hasVideo => videoId != null && videoId!.isNotEmpty;

  bool get hasImages =>
      (image ?? '').isNotEmpty || body.any((b) => b.isImage);

  /// The picture to lead with: the feed's cover, else the first one inside
  /// the story (a piece about a person often has only that one).
  String? get cover {
    if ((image ?? '').isNotEmpty) return image;
    for (final b in body) {
      if (b.isImage && (b.image ?? '').isNotEmpty) return b.image;
    }
    return null;
  }

  factory NewsItem.fromJson(Map<String, dynamic> j) {
    DateTime? when;
    final raw = j['published_at'];
    if (raw is String && raw.isNotEmpty) {
      when = DateTime.tryParse(raw)?.toLocal();
    }
    final blocks = <NewsBlock>[
      for (final b in ((j['body'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>())
        NewsBlock.fromJson(b),
    ].where((b) => b.isImage || (b.text ?? '').isNotEmpty).toList();
    return NewsItem(
      id: (j['id'] as num?)?.toInt() ?? 0,
      title: (j['title'] as String?)?.trim() ?? '',
      titleOriginal: (j['title_original'] as String?)?.trim(),
      url: (j['url'] as String?) ?? '',
      summary: (j['summary'] as String?)?.trim(),
      image: (j['image'] as String?)?.trim(),
      videoId: (j['video'] as String?)?.trim(),
      category: (j['category'] as String?)?.trim(),
      section: (j['section'] as String?)?.trim(),
      source: (j['source'] as String?)?.trim(),
      author: (j['author'] as String?)?.trim(),
      publishedAt: when,
      translated: j['translated'] == true,
      hasBody: j['has_body'] == true,
      body: blocks,
    );
  }

  @override
  String toString() => 'NewsItem($id, $title)';
}

/// "5 минут назад" style stamp for the feed rows.
String newsAge(DateTime? at, {DateTime? now}) {
  if (at == null) return '';
  final ref = now ?? DateTime.now();
  final d = ref.difference(at);
  if (d.inMinutes < 1) return 'только что';
  if (d.inMinutes < 60) return '${d.inMinutes} мин назад';
  if (d.inHours < 24) return '${d.inHours} ч назад';
  if (d.inDays == 1) return 'вчера';
  if (d.inDays < 7) return '${d.inDays} дн назад';
  final local = at.toLocal();
  const months = ['янв', 'фев', 'мар', 'апр', 'мая', 'июн',
                  'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];
  return '${local.day} ${months[local.month - 1]}';
}

void debugNews(Object e) => debugPrint('news: $e');
