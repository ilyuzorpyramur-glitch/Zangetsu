import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/di/injector.dart';
import '../../core/models/media_item.dart';
import '../../core/playback/my_list.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/zmode/catalogue_card.dart';
import '../../core/zmode/local_cards.dart';
import '../../core/zmode/remote_catalogue.dart';
import '../../l10n/l10n.dart';
import '../detail/detail_screen.dart';

/// «Карточки» — a Tinder-style feed over the whole catalogue.
///
/// One title fills the screen: poster, name, description, genres. When the
/// server has a trailer for the title, the poster cuts to it three seconds
/// after the card comes up, so the feed reads like a shelf of double features
/// rather than a stack of stills. Swipe right (or the heart button) adds the
/// title to My List, swipe left moves on.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, this.remote});

  /// Injected by tests so the deck can be rendered from fixed cards.
  final RemoteCatalogue? remote;

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  late final LocalCardsService _local = LocalCardsService();

  /// A deck from the phone's own sources; tests may still inject a fixed one.
  Future<List<CatalogueCard>> _deck({required int limit, int? seed}) =>
      widget.remote?.cards(limit: limit, seed: seed) ??
      _local.cards(limit: limit, seed: seed);
  final List<CatalogueCard> _cards = [];
  bool _loading = true;
  bool _appending = false;
  String? _error;
  int _seed = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _seed = DateTime.now().millisecondsSinceEpoch % 100000;
      final list = await _deck(limit: 16, seed: _seed);
      if (!mounted) return;
      setState(() {
        _cards
          ..clear()
          ..addAll(list);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.l10n.cardsLoadFailed;
      });
    }
  }

  /// The stack is pulled one card at a time, so a long session needs more.
  Future<void> _append() async {
    if (_appending) return;
    _appending = true;
    try {
      final list = await _deck(
        limit: 16,
        seed: _seed + 1 + _cards.length,
      );
      if (!mounted) return;
      setState(() {
        final seen = {for (final c in _cards) c.item.id};
        _cards.addAll(list.where((c) => seen.add(c.item.id)));
      });
    } catch (_) {
      // A failed refill keeps the cards already in hand.
    } finally {
      _appending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.cards,
                      style: AppText.title,
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.cardsRefresh,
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
  }

  Widget _body() {
    if (_loading) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }
    if (_error != null) {
      return _Message(
        text: _error!,
        actionLabel: context.l10n.cardsRefresh,
        onAction: _load,
      );
    }
    if (_cards.isEmpty) {
      return _Message(
        text: context.l10n.cardsEmpty,
        actionLabel: context.l10n.cardsRefresh,
        onAction: _load,
      );
    }
    return _CardStack(
      cards: _cards,
      onNeedMore: _append,
      onLike: _addToList,
      onOpen: (card) => Navigator.of(context).push(
        DetailScreen.route(card.item),
      ),
    );
  }

  void _addToList(CatalogueCard card) {
    if (!sl.isRegistered<MyListStore>()) return;
    unawaited(sl<MyListStore>().add(card.item));
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final String text;
  final String actionLabel;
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
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

/// The deck itself: the cards under the top one are peeled off with a drag.
class _CardStack extends StatefulWidget {
  const _CardStack({
    required this.cards,
    required this.onNeedMore,
    required this.onLike,
    required this.onOpen,
  });

  final List<CatalogueCard> cards;
  final VoidCallback onNeedMore;
  final void Function(CatalogueCard) onLike;
  final void Function(CatalogueCard) onOpen;

  @override
  State<_CardStack> createState() => _CardStackState();
}

class _CardStackState extends State<_CardStack>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  Offset _drag = Offset.zero;
  bool _flying = false;
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Offset _flightFrom = Offset.zero;
  Offset _flightTo = Offset.zero;
  bool _liked = false;

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  CatalogueCard get _top => widget.cards[_index];

  void _advance({required bool liked}) {
    final card = _top;
    if (liked) widget.onLike(card);
    setState(() {
      _index += 1;
      _drag = Offset.zero;
      _flying = false;
    });
    if (widget.cards.length - _index <= 3) widget.onNeedMore();
    if (_index >= widget.cards.length) {
      widget.onNeedMore();
    }
  }

  Future<void> _fly(bool liked) async {
    if (_flying || _index >= widget.cards.length) return;
    _liked = liked;
    _flightFrom = _drag;
    _flightTo = Offset(liked ? 520 : -520, _drag.dy - 40);
    _flying = true;
    _flight
      ..reset()
      ..forward();
    await _flight.forward().orCancel.catchError((_) {});
    if (!mounted) return;
    _advance(liked: liked);
  }

  @override
  Widget build(BuildContext context) {
    if (_index >= widget.cards.length) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }
    final size = MediaQuery.sizeOf(context);
    return Column(
      children: [
        Expanded(
          child: AnimatedBuilder(
            animation: _flight,
            builder: (context, _) {
              final t = Curves.easeOutCubic.transform(_flight.value);
              final offset = _flying
                  ? Offset.lerp(_flightFrom, _flightTo, t)!
                  : _drag;
              final angle = _flying
                  ? (offset.dx / size.width) * 0.5
                  : (_drag.dx / size.width) * 0.10;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (_index + 1 < widget.cards.length)
                    Transform.scale(
                      scale: 0.94,
                      child: Opacity(
                        opacity: 0.6,
                        child: _CardFace(
                          key: ValueKey(widget.cards[_index + 1].item.id),
                          card: widget.cards[_index + 1],
                          interactive: false,
                          onOpen: null,
                        ),
                      ),
                    ),
                  GestureDetector(
                    onPanUpdate: (d) {
                      if (_flying) return;
                      setState(() => _drag += d.delta);
                    },
                    onPanEnd: (_) {
                      if (_flying) return;
                      if (_drag.dx.abs() > size.width * 0.28) {
                        _fly(_drag.dx > 0);
                      } else {
                        setState(() => _drag = Offset.zero);
                      }
                    },
                    onTap: () => widget.onOpen(_top),
                    child: Transform.translate(
                      offset: offset,
                      child: Transform.rotate(
                        angle: angle,
                        child: _CardFace(
                          key: ValueKey(_top.item.id),
                          card: _top,
                          interactive: true,
                          onOpen: () => widget.onOpen(_top),
                          likeHint: _drag.dx > 24
                              ? (_drag.dx / (size.width * 0.28)).clamp(0.0, 1.0)
                              : 0,
                          skipHint: _drag.dx < -24
                              ? (-_drag.dx / (size.width * 0.28)).clamp(0.0, 1.0)
                              : 0,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _RoundAction(
                icon: Icons.close_rounded,
                tooltip: context.l10n.cardsSkip,
                onTap: () => _fly(false),
              ),
              _RoundAction(
                icon: Icons.favorite_rounded,
                tooltip: context.l10n.cardsLike,
                highlighted: _liked,
                onTap: () => _fly(true),
              ),
              _RoundAction(
                icon: Icons.info_outline_rounded,
                tooltip: context.l10n.cardsDetails,
                onTap: () => widget.onOpen(_top),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted ? AppColors.accent : AppColors.surface2,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Icon(
              icon,
              size: 26,
              color: highlighted ? Colors.white : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// A single card: artwork, then — three seconds in — the trailer.
class _CardFace extends StatefulWidget {
  const _CardFace({
    super.key,
    required this.card,
    required this.interactive,
    this.onOpen,
    this.likeHint = 0,
    this.skipHint = 0,
  });

  final CatalogueCard card;
  final bool interactive;
  final VoidCallback? onOpen;
  final double likeHint;
  final double skipHint;

  @override
  State<_CardFace> createState() => _CardFaceState();
}

class _CardFaceState extends State<_CardFace> {
  static const Duration _posterHold = Duration(seconds: 3);

  Timer? _cut;
  Player? _player;
  VideoController? _controller;
  bool _showTrailer = false;
  bool _videoReady = false;
  bool _muted = true;

  @override
  void initState() {
    super.initState();
    final url = widget.card.trailerUrl;
    if (url != null && url.isNotEmpty) {
      _cut = Timer(_posterHold, _startTrailer);
    }
  }

  Future<void> _startTrailer() async {
    final url = widget.card.trailerUrl;
    if (!mounted || url == null) return;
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
        _showTrailer = true;
      });
      player.stream.width.listen((_) {
        if (mounted && !_videoReady) setState(() => _videoReady = true);
      });
    } catch (_) {
      // A broken trailer keeps the poster; nothing to report to the viewer.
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
    _cut?.cancel();
    unawaited(_player?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final item = card.item;
    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.interactive ? 16 : 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          width: width - 32,
          height: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Poster(item: item),
              if (_showTrailer && _controller != null)
                AnimatedOpacity(
                  opacity: _videoReady ? 1 : 0,
                  duration: const Duration(milliseconds: 450),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: 1280,
                      height: 720,
                      child: Video(
                        controller: _controller!,
                        controls: NoVideoControls,
                        fill: Colors.black,
                      ),
                    ),
                  ),
                ),
              const _Shade(),
              Positioned(
                left: 18,
                right: 18,
                bottom: 18,
                child: _CardText(card: card),
              ),
              if (_showTrailer)
                Positioned(
                  right: 14,
                  top: 14,
                  child: _GlassCircle(
                    icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                    onTap: _toggleMute,
                  ),
                ),
              if (widget.likeHint > 0)
                _SwipeHint(
                  label: context.l10n.cardsLike,
                  opacity: widget.likeHint,
                  color: const Color(0xFF3ED598),
                  alignment: Alignment.topLeft,
                  angle: -0.25,
                ),
              if (widget.skipHint > 0)
                _SwipeHint(
                  label: context.l10n.cardsSkip,
                  opacity: widget.skipHint,
                  color: AppColors.accent,
                  alignment: Alignment.topRight,
                  angle: 0.25,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final url = item.cover;
    if (url == null || url.isEmpty) {
      return ColoredBox(color: AppColors.surface2);
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => ColoredBox(color: AppColors.surface2),
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : ColoredBox(color: AppColors.surface2),
    );
  }
}

class _Shade extends StatelessWidget {
  const _Shade();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.35, 0.62, 1.0],
          colors: [
            Color(0x66000000),
            Color(0x00000000),
            Color(0xAA000000),
            Color(0xF20B0B0F),
          ],
        ),
      ),
    );
  }
}

class _CardText extends StatelessWidget {
  const _CardText({required this.card});

  final CatalogueCard card;

  String? get _meta {
    final parts = <String>[];
    if (card.format != null && card.format!.isNotEmpty) parts.add(card.format!);
    if (card.year != null && card.year! > 0) parts.add('${card.year}');
    if (card.country != null && card.country!.isNotEmpty) {
      parts.add(card.country!);
    }
    if (card.score != null && card.score! > 0) {
      parts.add('★ ${card.score!.toStringAsFixed(1)}');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final genres = card.item.genres;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          card.item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.largeTitle.copyWith(color: Colors.white),
        ),
        if (_meta != null) ...[
          const SizedBox(height: 4),
          Text(
            _meta!,
            style: AppText.caption.copyWith(color: Colors.white70),
          ),
        ],
        if (genres.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final g in genres.take(3))
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    g,
                    style: AppText.caption.copyWith(color: Colors.white),
                  ),
                ),
            ],
          ),
        ],
        if (card.description != null) ...[
          const SizedBox(height: 10),
          Text(
            card.description!,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: Colors.white.withValues(alpha: 0.86)),
          ),
        ],
      ],
    );
  }
}

class _GlassCircle extends StatelessWidget {
  const _GlassCircle({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(icon, size: 20, color: Colors.white),
        ),
      ),
    );
  }
}

class _SwipeHint extends StatelessWidget {
  const _SwipeHint({
    required this.label,
    required this.opacity,
    required this.color,
    required this.alignment,
    required this.angle,
  });

  final String label;
  final double opacity;
  final Color color;
  final Alignment alignment;
  final double angle;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Opacity(
          opacity: opacity,
          child: Transform.rotate(
            angle: angle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                border: Border.all(color: color, width: 3),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                label.toUpperCase(),
                style: AppText.button.copyWith(color: color, fontSize: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
