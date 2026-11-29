import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart' as preview;

/// Boot marker for the video intro.
///
/// The splash plays the owner's clip before the shell appears, but the boot
/// work behind it can finish sooner. The shell route therefore waits on this
/// gate — completed when the clip ends, fails, or the splash runs out of time.
class SplashIntroGate {
  SplashIntroGate._();

  static final Completer<void> _done = Completer<void>();

  static bool get finished => _done.isCompleted;

  static Future<void> get done => _done.future;

  static void finish() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// The launch clip itself: the Hataru mark's glow animation, black background,
/// played once. `BoxFit.contain` keeps the whole artwork on screen — a cover
/// fit cut the logo's brush circle at the edges on tall phones.
class SplashIntroVideo extends StatefulWidget {
  const SplashIntroVideo({super.key});

  static const String assetPath = 'assets/brand/hataru_intro.mp4';

  /// Hard stop, so a stuck decoder can never hold the splash forever.
  static const Duration maxHold = Duration(milliseconds: 6000);

  @override
  State<SplashIntroVideo> createState() => _SplashIntroVideoState();
}

class _SplashIntroVideoState extends State<SplashIntroVideo> {
  preview.VideoPlayerController? _player;
  Timer? _guard;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _guard = Timer(SplashIntroVideo.maxHold, SplashIntroGate.finish);
    _open();
  }

  Future<void> _open() async {
    final player = preview.VideoPlayerController.asset(
      SplashIntroVideo.assetPath,
    );
    _player = player;
    try {
      await player.initialize();
      if (!mounted) return;
      await player.setVolume(0);
      await player.setLooping(false);
      player.addListener(_onTick);
      setState(() {});
      await player.play();
    } catch (_) {
      // No decoder (or the asset is missing): fall back to the still mark and
      // let boot continue — an intro is never worth a stuck splash.
      if (!mounted) return;
      setState(() => _failed = true);
      SplashIntroGate.finish();
    }
  }

  void _onTick() {
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    final value = player.value;
    if (value.isCompleted || value.hasError) {
      SplashIntroGate.finish();
    }
  }

  @override
  void dispose() {
    _guard?.cancel();
    _player?.removeListener(_onTick);
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final ready = player != null && player.value.isInitialized && !_failed;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: ready
            ? FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: player.value.size.width,
                  height: player.value.size.height,
                  child: preview.VideoPlayer(player),
                ),
              )
            : Image.asset(
                'assets/icon/app_icon.png',
                fit: BoxFit.contain,
              ),
      ),
    );
  }
}
