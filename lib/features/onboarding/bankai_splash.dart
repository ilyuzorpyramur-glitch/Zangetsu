

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The app mark arriving on the splash: the Hataru logo scales up with a
/// short fade and a soft glow in the bow's violet. Drawn with a plain image +
/// transforms — no sprite sheet, nothing to pre-render.
class BankaiSplash extends StatelessWidget {
  const BankaiSplash({super.key, required this.progress, this.size = 220});

  /// 0 → invisible, 1 → the finished mark. Drive it with a controller.
  final double progress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final appear = _ease(_seg(t, 0.0, 0.55));
    final settle = _ease(_seg(t, 0.45, 0.95));
    final scale = 0.86 + 0.14 * settle;
    final glow = 0.55 * (1 - settle) + 0.18;
    return SizedBox(
      width: size,
      height: size,
      child: Transform.scale(
        scale: scale,
        child: Opacity(
          opacity: appear,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(size * 0.22),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF7B4DFF).withValues(alpha: glow * 0.45),
                  blurRadius: size * 0.35,
                  spreadRadius: size * 0.02,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.22),
              child: Image.asset(
                'assets/icon/logo_tile.png',
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _ease(double t) => 1 - math.pow(1 - t, 3).toDouble();
double _seg(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
