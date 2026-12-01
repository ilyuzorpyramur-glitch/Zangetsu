import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/zmode/remote_catalogue.dart';

/// The audiobook player: «Книга в ухе» gives us the card and the direct mp3 of
/// every track, so the phone streams the sound itself. No video surface, no
/// mirror — one track at a time, the whole book as a playlist.
/// "3 ч 12 мин" / "48 мин" — shared by the player and its chapter list.
String audiobookDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  if (h > 0) return '$h ч ${m.toString().padLeft(2, '0')} мин';
  return '$m мин';
}

class AudiobookPlayerScreen extends StatefulWidget {
  const AudiobookPlayerScreen({
    super.key,
    required this.initial,
    this.startFraction = 0,
  });

  /// The catalogue card this screen was opened from (`id`, `title`, `cover`,
  /// `authors`, `narrators`, `audio_seconds`).
  final Map<String, dynamic> initial;

  /// Where to start, 0–1 of the whole book. Set when the listener comes from
  /// the text: the story resumes where reading stopped, not from the prologue.
  final double startFraction;

  @override
  State<AudiobookPlayerScreen> createState() => _AudiobookPlayerScreenState();
}

class _AudiobookPlayerScreenState extends State<AudiobookPlayerScreen> {
  final Player _player = Player();
  final _api = RemoteCatalogue();

  List<Map<String, dynamic>> _tracks = const [];
  bool _loadingTracks = true;
  String? _tracksError;
  int _index = 0;
  double _rate = 1.0;
  Timer? _sleep;
  Duration? _sleepLeft;
  Duration? _pendingSeek;

  int get _titleId => (widget.initial['id'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _player.stream.completed.listen((done) {
      if (done) _next(auto: true);
    });
    _loadTracks();
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _loadTracks() async {
    try {
      var tracks = await _api.audiobookTracks(_titleId);
      if (tracks.isEmpty) {
        tracks = await _api.audiobookTracks(_titleId, refresh: true);
      }
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _loadingTracks = false;
      });
      if (tracks.isNotEmpty) {
        final index = _startIndex();
        await _open(index);
      } else {
        setState(() => _tracksError = 'Не удалось получить треки');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingTracks = false;
        _tracksError = 'Не удалось получить треки';
      });
    }
  }

  /// The track the reader's position falls in, and how far into it.
  int _startIndex() {
    if (widget.startFraction <= 0) {
      _pendingSeek = null;
      return 0;
    }
    final total = _tracks.fold<int>(
        0, (sum, t) => sum + ((t['seconds'] as num?)?.toInt() ?? 0));
    if (total <= 0) {
      _pendingSeek = null;
      return 0;
    }
    var want = (total * widget.startFraction).round();
    for (var i = 0; i < _tracks.length; i++) {
      final len = (_tracks[i]['seconds'] as num?)?.toInt() ?? 0;
      if (want < len) {
        _pendingSeek = Duration(seconds: want);
        return i;
      }
      want -= len;
    }
    _pendingSeek = null;
    return _tracks.length - 1;
  }

  Future<void> _open(int i, {bool play = true}) async {
    if (i < 0 || i >= _tracks.length) return;
    setState(() => _index = i);
    final url = _tracks[i]['url'] as String? ?? '';
    if (url.isEmpty) return;
    await _player.open(Media(url), play: play);
    await _player.setRate(_rate);
    final seek = _pendingSeek;
    if (seek != null) {
      _pendingSeek = null;
      await _player.seek(seek);
    }
  }

  void _next({bool auto = false}) {
    if (_index + 1 < _tracks.length) {
      _open(_index + 1);
    } else if (auto) {
      _player.pause();
    }
  }

  void _prev() {
    if (_index > 0) {
      _open(_index - 1);
    } else {
      _player.seek(Duration.zero);
    }
  }

  void _cycleRate() {
    const rates = [1.0, 1.25, 1.5, 2.0, 0.75];
    final i = rates.indexOf(_rate);
    setState(() => _rate = rates[(i + 1) % rates.length]);
    _player.setRate(_rate);
  }

  void _setSleep(Duration? d) {
    _sleep?.cancel();
    setState(() {
      _sleepLeft = d;
      _sleep = d == null
          ? null
          : Timer(d, () {
              _player.pause();
              if (mounted) setState(() => _sleepLeft = null);
            });
    });
  }

  Future<void> _showSleepSheet() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, minutes) in [
              ('15 минут', 15),
              ('30 минут', 30),
              ('45 минут', 45),
              ('1 час', 60),
              ('Выключить', 0),
            ])
              ListTile(
                title: Text(label, style: AppText.body),
                onTap: () => Navigator.pop(context, minutes),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    _setSleep(choice == 0 ? null : Duration(minutes: choice));
  }

  Future<void> _showChapters() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (context, controller) => ListView.builder(
          controller: controller,
          itemCount: _tracks.length,
          itemBuilder: (context, i) {
            final t = _tracks[i];
            final selected = i == _index;
            return ListTile(
              selected: selected,
              leading: Icon(
                selected ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                color: selected ? AppColors.accent : AppColors.textSecondary,
              ),
              title: Text(
                (t['title'] ?? 'Часть ${i + 1}') as String,
                style: AppText.body.copyWith(
                  color: selected ? AppColors.accent : AppColors.textPrimary,
                ),
              ),
              trailing: Text(
                audiobookDuration((t['seconds'] as num?)?.toInt()),
                style: AppText.caption
                    .copyWith(color: AppColors.textTertiary, fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(context);
                _open(i);
              },
            );
          },
        ),
      ),
    );
  }

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.initial;
    final cover = item['cover'] as String?;
    final title = (item['title'] ?? '') as String;
    final authors = ((item['authors'] as List?) ?? const [])
        .map((e) => e is Map ? (e['name'] ?? '') : e)
        .where((e) => (e as String).isNotEmpty)
        .join(', ');
    final narrators = ((item['narrators'] as List?) ?? const [])
        .map((e) => e is Map ? (e['name'] ?? '') : e)
        .where((e) => (e as String).isNotEmpty)
        .join(', ');
    final total = audiobookDuration((item['audio_seconds'] as num?)?.toInt());

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
        title: Text('Аудиокнига', style: AppText.barTitle),
        actions: [
          IconButton(
            tooltip: 'Главы',
            onPressed: _tracks.isEmpty ? null : _showChapters,
            icon: const Icon(Icons.list_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: cover == null || cover.isEmpty
                          ? Container(color: AppColors.surface2)
                          : CachedNetworkImage(
                              imageUrl: cover,
                              fit: BoxFit.cover,
                              placeholder: (_, __) =>
                                  Container(color: AppColors.surface2),
                              errorWidget: (_, __, ___) =>
                                  Container(color: AppColors.surface2),
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.title.copyWith(fontSize: 20),
              ),
              if (authors.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    authors,
                    textAlign: TextAlign.center,
                    style: AppText.body
                        .copyWith(color: AppColors.textSecondary, fontSize: 14),
                  ),
                ),
              if (narrators.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'Читает $narrators${total.isEmpty ? '' : ' · $total'}',
                    textAlign: TextAlign.center,
                    style: AppText.caption.copyWith(
                        color: AppColors.textTertiary, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 18),
              if (_loadingTracks)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: CircularProgressIndicator(color: AppColors.accent),
                )
              else if (_tracksError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    children: [
                      Text(
                        _tracksError!,
                        style: AppText.body
                            .copyWith(color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _loadingTracks = true;
                            _tracksError = null;
                          });
                          _loadTracks();
                        },
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                )
              else
                StreamBuilder<Duration>(
                  stream: _player.stream.position,
                  initialData: Duration.zero,
                  builder: (context, posSnap) {
                    return StreamBuilder<Duration>(
                      stream: _player.stream.duration,
                      initialData: Duration.zero,
                      builder: (context, durSnap) {
                        final pos = posSnap.data ?? Duration.zero;
                        final dur = durSnap.data ?? Duration.zero;
                        final max = dur.inMilliseconds.toDouble();
                        return Column(
                          children: [
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2.5,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6),
                                overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 14),
                                activeTrackColor: AppColors.accent,
                                inactiveTrackColor: AppColors.surface2,
                                thumbColor: AppColors.accent,
                              ),
                              child: Slider(
                                min: 0,
                                max: max <= 0 ? 1 : max,
                                value: pos.inMilliseconds
                                    .clamp(0, max <= 0 ? 1 : max)
                                    .toDouble(),
                                onChanged: (v) => _player
                                    .seek(Duration(milliseconds: v.round())),
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(_clock(pos),
                                      style: AppText.caption.copyWith(
                                          color: AppColors.textTertiary,
                                          fontSize: 11)),
                                  Text(_clock(dur),
                                      style: AppText.caption.copyWith(
                                          color: AppColors.textTertiary,
                                          fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              if (_tracks.isNotEmpty && _tracksError == null)
                Text(
                  'Часть ${_index + 1} из ${_tracks.length}'
                  '${_tracks[_index]['title'] == null ? '' : ' · ${_tracks[_index]['title']}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption
                      .copyWith(color: AppColors.textSecondary, fontSize: 12),
                ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: _cycleRate,
                    tooltip: 'Скорость',
                    icon: Text(
                      '${_rate.toStringAsFixed(_rate == 1 ? 1 : 2)}×',
                      style: AppText.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    iconSize: 32,
                    onPressed: _prev,
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  const SizedBox(width: 8),
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: false,
                    builder: (context, snap) {
                      final playing = snap.data ?? false;
                      return GestureDetector(
                        onTap: () => _player.playOrPause(),
                        child: Container(
                          width: 66,
                          height: 66,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 38,
                            color: Colors.black,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    iconSize: 32,
                    onPressed: () => _next(),
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _showSleepSheet,
                    tooltip: 'Таймер сна',
                    icon: Icon(
                      _sleepLeft == null
                          ? Icons.bedtime_outlined
                          : Icons.bedtime_rounded,
                      color: _sleepLeft == null
                          ? AppColors.textSecondary
                          : AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              StreamBuilder<bool>(
                stream: _player.stream.buffering,
                initialData: false,
                builder: (context, snap) => Text(
                  snap.data == true ? 'Загрузка…' : 'Звук идёт напрямую с «Книги в ухе»',
                  style: AppText.caption.copyWith(
                      color: AppColors.textTertiary, fontSize: 10.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
