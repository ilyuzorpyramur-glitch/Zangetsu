import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/tv/tv_alert_dialog.dart';
import 'tv_sync_screen.dart';

/// TV PIN screen companion: shows a QR the owner's phone scans to unlock the
/// profile over the local Wi-Fi. Returns true once the phone unlocked it.
Future<bool> showTvQrUnlockDialog(
  BuildContext context, {
  required String profileId,
  required String profileName,
}) async {
  final unlocked = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => TvAlertDialog(
      title: 'Разблокировка с телефона',
      body: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Откройте Hataru на телефоне в той же Wi-Fi сети, зайдите в '
                '«Синхронизация с ТВ» и отсканируйте код.',
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TvQrPanel(
                unlockProfileId: profileId,
                unlockProfileName: profileName,
                compact: true,
                onUnlocked: (_) {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TvAlertAction(
          label: 'Ввести пин',
          onTap: () => Navigator.of(dialogContext).pop(false),
          autofocus: true,
        ),
      ],
    ),
  );
  return unlocked == true;
}
