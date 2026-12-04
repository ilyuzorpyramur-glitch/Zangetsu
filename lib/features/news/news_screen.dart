import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/di/injector.dart';
import '../../core/mode/content_mode.dart';
import '../../core/mode/content_mode_cubit.dart';
import '../../core/trailer/trailer_service.dart';
import '../../core/zmode/local_news.dart';
import '../../core/zmode/news_item.dart';
import '../../core/zmode/remote_catalogue.dart';
import '../../core/zmode/zmode_prefs.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// «Новости» — Anime News Network, translated on the server.
///
/// The feed follows the tab the reader is in: the Anime tab gets anime news
/// only, the Manga tab manga news only, and so on. The top is a horizontal
/// carousel of the main stories, the rest is the feed in publication order.
/// A story opens with its pictures in place — the photo of the person or the
/// show it is about sits where the author put it — and its YouTube clip plays
/// inside the app, resolved on the phone.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, this.remote});

  /// Injected by tests so the feed can be rendered from fixed items.
  final RemoteCatalogue? remote;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

/// Which chunk of the news the current tab asks for.
///
/// «Фильмы/ТВ» is not a [ContentMode] of its own — it is the Streaming half
/// switched by [StreamKind]. In that half the same «Новости» tab shows Variety
/// film news, exactly as the anime half shows Anime News Network. Series
/// stories carry their own kind on the server and stay out of the film feed.
String newsKindFor(ContentMode? mode, {StreamKind? stream}) => switch (mode) {
  ContentMode.anime =>
    (stream ?? ZModePrefs.streamKind) == StreamKind.movie ? 'movie' : 'anime',
  ContentMode.dorama => 'dorama',
  ContentMode.manga => 'manga',
  ContentMode.hentai => 'manga',
  ContentMode.hentaiVideo => 'manga',
  ContentMode.porn => 'manga',
  ContentMode.comics => 'manga',
  ContentMode.pornComics => 'manga',
  ContentMode.novel => 'novel',
  ContentMode.book => 'novel',
  null => 'all',
};

String newsKindLabel(ContentMode? mode, {StreamKind? stream}) => switch (mode) {
  ContentMode.anime =>
    (stream ?? ZModePrefs.streamKind) == StreamKind.movie
        ? 'Только кино · Variety'
        : 'Только аниме',
  ContentMode.dorama => 'Только дорамы',
  ContentMode.manga => 'Только манга',
  ContentMode.hentai => 'Только манга',
  ContentMode.hentaiVideo => 'Только манга',
  ContentMode.porn => 'Только манга',
  ContentMode.comics => 'Только манга',
  ContentMode.pornComics => 'Только манга',
  ContentMode.novel => 'Только ранобэ',
  ContentMode.book => 'Только ранобэ',
  null => 'Все новости',
};

class _NewsScreenState extends State<NewsScreen> {
  /// The app reads the feeds itself; the widget's [remote] stays only so a
  /// test can inject a canned feed.
  late final LocalNewsService _local = LocalNewsService();
  final List<NewsItem> _items = [];
  bool _loading = true;
  String? _error;
  String _kind = 'all';

  ContentModeCubit? get _modes =>
      sl.isRegistered<ContentModeCubit>() ? sl<ContentModeCubit>() : null;

  @override
  void initState() {
    super.initState();
    _kind = newsKindFor(_modes?.state);
    // The «Фильмы/ТВ» half lives in ZModePrefs, not in ContentMode: switching
    // the Streaming catalogue must switch the feed too.
    ZModePrefs.revision.addListener(_onPrefs);
    _load();
  }

  @override
  void dispose() {
    ZModePrefs.revision.removeListener(_onPrefs);
    super.dispose();
  }

  /// The Streaming half changed (anime ↔ movies): another feed.
  void _onPrefs() {
    if (!mounted) return;
    final kind = newsKindFor(_modes?.state);
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _items.clear();
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = widget.remote != null
          ? await widget.remote!.news(limit: 40, kind: _kind)
          : await _local.feed(limit: 40, kind: _kind);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(list);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось загрузить новости';
      });
    }
  }

  /// The tab changed: another section, another feed.
  void _onMode(ContentMode mode) {
    final kind = newsKindFor(mode);
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      _items.clear();
    });
    _load();
  }

  /// The carousel: the newest stories that actually have artwork, so the top
  /// of the screen never shows an empty rectangle.
  List<NewsItem> get _featured {
    final withArt = _items
        .where((n) => (n.cover ?? '').isNotEmpty)
        .take(8)
        .toList();
    return withArt.isEmpty ? _items.take(6).toList() : withArt;
  }

  @override
  Widget build(BuildContext context) {
    final modes = _modes;
    final body = Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Новости', style: AppText.title),
                        const SizedBox(height: 2),
                        Text(
                          newsKindLabel(modes?.state),
                          style: AppText.caption,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Обновить',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
    if (modes == null) return body;
    return BlocListener<ContentModeCubit, ContentMode>(
      bloc: modes,
      listener: (_, mode) => _onMode(mode),
      child: body,
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }
    if (_error != null && _items.isEmpty) {
      return _Message(text: _error!, onAction: _load);
    }
    if (_items.isEmpty) {
      return _Message(text: 'Новостей пока нет', onAction: _load);
    }
    final featured = _featured;
    final featuredIds = {for (final n in featured) n.id};
    final feed = _items.where((n) => !featuredIds.contains(n.id)).toList();
    return RefreshIndicator(
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (featured.isNotEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 268,
                child: PageView.builder(
                  controller: PageController(viewportFraction: 0.86),
                  padEnds: false,
                  itemCount: featured.length,
                  itemBuilder: (context, i) => Padding(
                    padding: EdgeInsets.fromLTRB(
                      i == 0 ? 16 : 6,
                      8,
                      i == featured.length - 1 ? 16 : 6,
                      8,
                    ),
                    child: _FeatureCard(
                      item: featured[i],
                      onTap: () => _open(featured[i]),
                    ),
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            sliver: SliverList.separated(
              itemCount: feed.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) => _FeedRow(
                item: feed[i],
                onTap: () => _open(feed[i]),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  void _open(NewsItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NewsArticleScreen(item: item, remote: widget.remote),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.onAction});

  final String text;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: AppText.body),
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: const Text('Обновить')),
          ],
        ),
      ),
    );
  }
}

/// A big card in the top carousel: picture, category, headline.
class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.item, required this.onTap});

  final NewsItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = item.cover;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Material(
        color: AppColors.surface,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image != null && image.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: image,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => ColoredBox(color: AppColors.surface2),
                  errorWidget: (_, _, _) => ColoredBox(color: AppColors.surface2),
                )
              else
                ColoredBox(color: AppColors.surface2),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 1],
                    colors: [Color(0x00000000), Color(0xE6000000)],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (item.hasVideo)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(Icons.play_circle_fill_rounded,
                                size: 16, color: AppColors.accent),
                          ),
                        Flexible(
                          child: Text(
                            [item.category, newsAge(item.publishedAt)]
                                .where((s) => s != null && s.isNotEmpty)
                                .join(' · ')
                                .toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.overline.copyWith(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.headline.copyWith(height: 1.2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row of the vertical feed: thumbnail, headline, source line.
///
/// A story with no picture at all (a licence note, a schedule change) is shown
/// without the grey box — the headline simply takes the whole row width.
class _FeedRow extends StatelessWidget {
  const _FeedRow({required this.item, required this.onTap});

  final NewsItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = item.cover;
    final hasArt = image != null && image.isNotEmpty;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasArt) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 96,
                    height: 68,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: image,
                          fit: BoxFit.cover,
                          placeholder: (_, _) =>
                              ColoredBox(color: AppColors.surface2),
                          errorWidget: (_, _, _) =>
                              ColoredBox(color: AppColors.surface2),
                        ),
                        if (item.hasVideo)
                          const Center(
                            child: Icon(Icons.play_circle_fill_rounded,
                                size: 26, color: Colors.white),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: hasArt ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.headline.copyWith(fontSize: 15, height: 1.25),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [item.category, newsAge(item.publishedAt)]
                          .where((s) => s != null && s.isNotEmpty)
                          .join(' · '),
                      style: AppText.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One story in full: the cover, the headline, the body with its pictures in
/// place, the video under it.
class NewsArticleScreen extends StatefulWidget {
  const NewsArticleScreen({super.key, required this.item, this.remote});

  final NewsItem item;
  final RemoteCatalogue? remote;

  @override
  State<NewsArticleScreen> createState() => _NewsArticleScreenState();
}

class _NewsArticleScreenState extends State<NewsArticleScreen> {
  late NewsItem _item = widget.item;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // The feed carries no body: the whole story is read on opening.
    if (!_item.hasBody || _item.body.isEmpty) _loadFull();
  }

  Future<void> _loadFull() async {
    setState(() => _loading = true);
    try {
      final full = widget.remote != null
          ? await widget.remote!.newsDetail(_item.id)
          : await LocalNewsService().article(_item);
      if (!mounted) return;
      setState(() {
        _item = full;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final cover = item.cover;
    final body = item.body;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: Text(item.category ?? 'Новость', style: AppText.barTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (cover != null && cover.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: CachedNetworkImage(
                  imageUrl: cover,
                  fit: BoxFit.cover,
                  placeholder: (_, _) => ColoredBox(color: AppColors.surface2),
                  errorWidget: (_, _, _) =>
                      ColoredBox(color: AppColors.surface2),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(item.title, style: AppText.title.copyWith(height: 1.25)),
          const SizedBox(height: 8),
          Text(
            [
              newsAge(item.publishedAt),
              item.source ?? 'Anime News Network',
              if ((item.author ?? '').isNotEmpty) item.author!,
            ].where((s) => s.isNotEmpty).join(' · '),
            style: AppText.caption,
          ),
          const SizedBox(height: 16),
          if (body.isNotEmpty)
            ..._bodyBlocks(body)
          else if ((item.summary ?? '').isNotEmpty)
            Text(
              item.summary!,
              style: AppText.body.copyWith(
                color: AppColors.textPrimary,
                height: 1.45,
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ),
          if (item.hasVideo) ...[
            const SizedBox(height: 18),
            _NewsVideo(youtubeId: item.videoId!),
          ],
          if ((item.titleOriginal ?? '').isNotEmpty &&
              item.titleOriginal != item.title) ...[
            const SizedBox(height: 22),
            Text('Оригинал', style: AppText.overline),
            const SizedBox(height: 4),
            Text(item.titleOriginal!, style: AppText.caption),
          ],
        ],
      ),
    );
  }

  /// Paragraphs and pictures in the author's order. A picture keeps its
  /// caption — "©LiSA", "Image courtesy of MangaPlaza" — so the reader knows
  /// who is on it.
  List<Widget> _bodyBlocks(List<NewsBlock> blocks) {
    final out = <Widget>[];
    // The cover already opened the story; do not print the same picture twice.
    final seen = <String>{if ((_item.image ?? '').isNotEmpty) _item.image!};
    for (final b in blocks) {
      if (b.isImage) {
        final url = b.image!;
        if (seen.contains(url)) continue;
        seen.add(url);
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                placeholder: (_, _) => AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(color: AppColors.surface2),
                ),
                errorWidget: (_, _, _) => AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(color: AppColors.surface2),
                ),
              ),
            ),
          ),
        );
        if ((b.caption ?? '').isNotEmpty) {
          out.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(b.caption!, style: AppText.caption),
            ),
          );
        }
        continue;
      }
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            b.text!,
            style: b.lead
                ? AppText.body.copyWith(
                    color: AppColors.textPrimary,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  )
                : AppText.body.copyWith(
                    color: AppColors.textPrimary,
                    height: 1.45,
                  ),
          ),
        ),
      );
    }
    return out;
  }
}

/// The story's YouTube clip, played inside the app.
///
/// The stream URL is resolved on the phone (youtube_explode), so the server
/// keeps no video: only the 11-character id travels in the feed. Where YouTube
/// itself is unreachable, the card says so.
class _NewsVideo extends StatefulWidget {
  const _NewsVideo({required this.youtubeId});

  final String youtubeId;

  @override
  State<_NewsVideo> createState() => _NewsVideoState();
}

class _NewsVideoState extends State<_NewsVideo> {
  Player? _player;
  VideoController? _controller;
  bool _muted = true;
  bool _failed = false;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    String? url;
    if (sl.isRegistered<TrailerService>()) {
      url = await sl<TrailerService>().streamUrl(widget.youtubeId);
    }
    if (!mounted) return;
    if (url == null || url.isEmpty) {
      setState(() {
        _failed = true;
        _busy = false;
      });
      return;
    }
    try {
      final player = Player(
        configuration: const PlayerConfiguration(muted: true),
      );
      final controller = VideoController(player);
      await player.open(Media(url), play: true);
      if (!mounted) {
        await player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _controller = controller;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _busy = false;
      });
    }
  }

  void _toggleMute() {
    final player = _player;
    if (player == null) return;
    final next = !_muted;
    player.setVolume(next ? 0 : 100);
    setState(() => _muted = next);
  }

  @override
  void dispose() {
    unawaited(_player?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: const [
            Icon(Icons.videocam_off_rounded, color: AppColors.textTertiary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Видео не открылось (YouTube недоступен)',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }
    if (_busy || _controller == null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
          color: AppColors.surface2,
          child: Center(
            child: SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.accent,
              ),
            ),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          children: [
            Video(controller: _controller!, controls: NoVideoControls),
            Positioned(
              right: 8,
              top: 8,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _toggleMute,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      _muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
