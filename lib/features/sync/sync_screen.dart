import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/lansync/lan_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

/// Phone half of the local Wi-Fi sync: scan the QR the TV shows, then push
/// this phone's library/settings to it, pull the TV's copy back, or unlock a
/// profile on the TV with this phone.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, this.server});

  /// Tests inject a server that is already running.
  final LanSyncServer? server;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

enum _Phase { idle, working, done, error }

class _SyncScreenState extends State<SyncScreen> {
  LanSyncClient? _client;
  LanSyncHello? _hello;
  _Phase _phase = _Phase.idle;
  String _status = '';
  String? _message;

  Future<void> _scan() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        fullscreenDialog: true,
        builder: (_) => const _QrScanPage(),
      ),
    );
    if (!mounted || raw == null) return;
    final endpoint = LanSyncEndpoint.parse(raw);
    if (endpoint == null) {
      setState(() {
        _phase = _Phase.error;
        _message = 'Это не QR-код синхронизации Hataru';
      });
      return;
    }
    setState(() {
      _phase = _Phase.working;
      _status = 'Соединяемся с телевизором…';
      _message = null;
      _client = LanSyncClient(endpoint);
    });
    try {
      final hello = await _client!.hello();
      if (!mounted) return;
      setState(() {
        _hello = hello;
        _phase = _Phase.idle;
        _status = '';
      });
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (!mounted) return;
    setState(() {
      _phase = _Phase.error;
      _status = '';
      _message = error is LanSyncException
          ? error.message
          : 'Не удалось синхронизироваться: $error';
    });
  }

  Future<void> _push() async {
    final client = _client;
    if (client == null || _phase == _Phase.working) return;
    setState(() {
      _phase = _Phase.working;
      _status = 'Отправляем «Мой список», прогресс и настройки…';
      _message = null;
    });
    try {
      await client.push();
      if (!mounted) return;
      setState(() {
        _phase = _Phase.done;
        _status = '';
        _message =
            'Данные отправлены на телевизор. Откройте Hataru на телевизоре — '
            '«Мой список», прогресс и настройки уже там.';
      });
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _pull() async {
    final client = _client;
    if (client == null || _phase == _Phase.working) return;
    setState(() {
      _phase = _Phase.working;
      _status = 'Забираем данные с телевизора…';
      _message = null;
    });
    try {
      final payload = await client.pull();
      await LanSyncPayload.apply(payload);
      if (!mounted) return;
      setState(() {
        _phase = _Phase.done;
        _status = '';
        _message =
            'Данные с телевизора добавлены. «Мой список», прогресс и настройки '
            'объединены с телефоном.';
      });
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _unlock(String profileId) async {
    final client = _client;
    if (client == null || _phase == _Phase.working) return;
    setState(() {
      _phase = _Phase.working;
      _status = 'Разблокируем профиль на телевизоре…';
      _message = null;
    });
    try {
      final ok = await client.unlock(profileId);
      if (!mounted) return;
      setState(() {
        _phase = ok ? _Phase.done : _Phase.error;
        _status = '';
        _message = ok
            ? 'Профиль разблокирован на телевизоре.'
            : 'Телевизор не принял разблокировку. Попробуйте ещё раз.';
      });
    } catch (error) {
      _fail(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hello = _hello;
    final locked = hello?.profiles.where((p) => p.locked).toList() ?? const [];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        title: const Text('Синхронизация с ТВ'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          Text(
            'Телефон и телевизор обмениваются данными напрямую по Wi-Fi — '
            'без интернета и без сервера.',
            style: AppText.body.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _phase == _Phase.working ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: Text(
              hello == null ? 'Сканировать QR с телевизора' : 'Сканировать другой QR',
            ),
          ),
          if (_phase == _Phase.working) ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(minHeight: 3),
            const SizedBox(height: 10),
            Text(_status, style: AppText.body),
          ],
          if (_message != null) ...[
            const SizedBox(height: 16),
            _Note(text: _message!, error: _phase == _Phase.error),
          ],
          if (hello != null) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Телевизор на связи', style: AppText.headline),
                  const SizedBox(height: 6),
                  Text(
                    hello.profiles.isEmpty
                        ? 'Профилей на телевизоре нет'
                        : 'Профили: ${hello.profileSummary}',
                    style: AppText.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (hello.appVersion.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Версия ${hello.appVersion}',
                      style: AppText.caption.copyWith(
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _phase == _Phase.working ? null : _push,
              icon: const Icon(Icons.upload_rounded),
              label: const Text('Отправить данные на телевизор'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _phase == _Phase.working ? null : _pull,
              icon: const Icon(Icons.download_rounded),
              label: const Text('Забрать данные с телевизора'),
            ),
            for (final profile in locked) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _phase == _Phase.working
                    ? null
                    : () => _unlock(profile.id),
                icon: const Icon(Icons.lock_open_rounded),
                label: Text('Разблокировать «${profile.name}» на телевизоре'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.error});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: error
            ? const Color(0x332F0000)
            : AppColors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: error ? const Color(0xFFB0453E) : AppColors.accent,
          width: 0.8,
        ),
      ),
      child: Text(text, style: AppText.body),
    );
  }
}

/// Full-screen camera scanner for the pairing QR.
class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      if (LanSyncEndpoint.parse(raw) == null) continue;
      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Наведите камеру на QR'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => _CameraError(error: error),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.accent, width: 3),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Держите телефон ровно, чтобы рамка совпала с кодом на экране '
                'телевизора.',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: Colors.white70),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown instead of the viewfinder when the camera cannot be used — most
/// often because the permission was denied. Without this the page is a black
/// rectangle and the user has no way to tell what went wrong.
class _CameraError extends StatelessWidget {
  const _CameraError({required this.error});

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              denied ? Icons.no_photography_outlined : Icons.videocam_off_outlined,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              denied
                  ? 'Нет доступа к камере. Разрешите камеру для Hataru в '
                        'настройках Android и вернитесь сюда.'
                  : 'Камера недоступна на этом устройстве. Откройте экран '
                        'синхронизации на телевизоре и повторите попытку.',
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
