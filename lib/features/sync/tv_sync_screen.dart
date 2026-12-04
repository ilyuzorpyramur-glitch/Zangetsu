import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_mode.dart';
import '../../core/di/injector.dart';
import '../../core/lansync/lan_sync.dart';
import '../../core/profiles/profile_lock_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/tv/tv_alert_dialog.dart';
import '../../core/tv/tv_back_button.dart';

/// TV half of the local sync. Shows a QR that a phone on the same Wi-Fi scans
/// to send its library/settings over, or to unlock a profile on the TV.
class TvSyncScreen extends StatelessWidget {
  const TvSyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        leading: const TvBackButton(),
        title: const Text('Синхронизация с телефоном'),
      ),
      body: const Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(28),
          child: TvQrPanel(),
        ),
      ),
    );
  }
}

/// The QR block itself: starts the LAN server while mounted and stops it on
/// dispose, so the code on screen is the only key that ever works.
class TvQrPanel extends StatefulWidget {
  const TvQrPanel({
    super.key,
    this.unlockProfileId,
    this.unlockProfileName,
    this.onUnlocked,
    this.compact = false,
  });

  /// When set, a scanned phone can only ask to unlock this profile.
  final String? unlockProfileId;
  final String? unlockProfileName;
  final ValueChanged<String>? onUnlocked;
  final bool compact;

  @override
  State<TvQrPanel> createState() => TvQrPanelState();
}

class TvQrPanelState extends State<TvQrPanel> {
  late final LanSyncServer _server = LanSyncServer(
    deviceName: sl.isRegistered<AppMode>() && sl<AppMode>().isTv
        ? 'Телевизор'
        : 'Устройство',
    onUnlock: _onUnlock,
    onEvent: _onEvent,
  );

  LanSyncEndpoint? _endpoint;
  String? _error;
  String _status = 'Ждём телефон…';
  bool _starting = true;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    unawaited(_server.stop());
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _error = null;
      _status = 'Готовим QR…';
    });
    try {
      final endpoint = await _server.start();
      if (!mounted) return;
      setState(() {
        _endpoint = endpoint;
        _starting = false;
        _status = widget.unlockProfileId != null
            ? 'Наведите камеру телефона на код'
            : 'Ждём телефон…';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Не удалось открыть приём по Wi-Fi: $error';
      });
    }
  }

  void _onEvent(String message) {
    if (!mounted) return;
    setState(() => _status = message);
  }

  /// A phone that scanned the code asks to open the profile. Scanning proves
  /// presence in the room, not that this is the owner's phone, so the TV asks
  /// first and remembers the answer only for this QR session.
  Future<bool> _onUnlock(String profileId, String? deviceName) async {
    if (widget.unlockProfileId == null || profileId != widget.unlockProfileId) {
      return false;
    }
    if (_confirming) return false;
    _confirming = true;
    var confirmed = false;
    try {
      final name = (deviceName == null || deviceName.trim().isEmpty)
          ? 'Телефон'
          : deviceName.trim();
      final profileName = widget.unlockProfileName ?? 'этот профиль';
      confirmed =
          await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => TvAlertDialog(
              title: 'Разблокировать профиль?',
              body: Text(
                '$name просит открыть «$profileName» на телевизоре. '
                'Разрешить только своему телефону.',
                textAlign: TextAlign.center,
              ),
              actions: [
                TvAlertAction(
                  label: 'Отклонить',
                  onTap: () => Navigator.of(dialogContext).pop(false),
                ),
                TvAlertAction(
                  label: 'Разрешить',
                  primary: true,
                  autofocus: true,
                  onTap: () => Navigator.of(dialogContext).pop(true),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      _confirming = false;
    }
    if (!confirmed || !mounted) return false;
    final locks = sl.isRegistered<ProfileLockStore>()
        ? sl<ProfileLockStore>()
        : null;
    locks?.markUnlocked(profileId);
    widget.onUnlocked?.call(profileId);
    setState(() => _status = 'Профиль разблокирован с телефона');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final endpoint = _endpoint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.unlockProfileName != null) ...[
          Text(
            'Разблокировать «${widget.unlockProfileName}»',
            style: AppText.headline,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
        ],
        Text(
          widget.unlockProfileId != null
              ? 'Отсканируйте код в Hataru на телефоне, который в той же '
                    'Wi-Fi сети, — профиль откроется без пина.'
              : 'Отсканируйте код в Hataru на телефоне: «Мой список», прогресс, '
                    'профили и настройки переедут на телевизор или обратно.',
          style: AppText.body.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
          ),
          child: endpoint == null
              ? SizedBox(
                  width: widget.compact ? 200 : 260,
                  height: widget.compact ? 200 : 260,
                  child: Center(
                    child: _error != null
                        ? Text(
                            _error!,
                            style: AppText.caption.copyWith(
                              color: Colors.black87,
                            ),
                            textAlign: TextAlign.center,
                          )
                        : const CircularProgressIndicator(),
                  ),
                )
              : QrImageView(
                  data: endpoint.qrData,
                  size: widget.compact ? 200 : 260,
                  gapless: true,
                  backgroundColor: Colors.white,
                ),
        ),
        const SizedBox(height: 18),
        Text(
          _starting ? 'Готовим QR…' : _status,
          style: AppText.body.copyWith(color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
        if (endpoint != null && !widget.compact) ...[
          const SizedBox(height: 8),
          Text(
            endpoint.baseUrl,
            style: AppText.caption.copyWith(color: AppColors.textTertiary),
          ),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: _starting ? null : _start,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Обновить QR'),
        ),
      ],
    );
  }
}
