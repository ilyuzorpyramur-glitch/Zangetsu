import 'package:flutter/material.dart';

import '../../core/reading/novel_translation/novel_translation_client.dart';
import '../../core/reading/reader_prefs.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'reader_chrome.dart';

/// Ranobe translation settings, shared by Settings → Reader and the novel
/// reader's own sheet.
///
/// Translation runs through Google: the chapter is sent to our API, translated
/// there and the finished text comes back at once, cached both on the server
/// and on the phone. That is why this sheet has no provider/key fields — only
/// what the reader needs to decide when to ask.
void showNovelTranslationSettings(BuildContext context, ReaderPrefs prefs) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        void apply(VoidCallback change) {
          change();
          setSheetState(() {});
        }

        return readerSheetBody(
          context: ctx,
          title: 'Перевод ранобэ/новеллы',
          subtitle: 'Google переводит главу по запросу, текст приходит готовым',
          children: [
            readerSheetSection('Перевод'),
            readerSheetGroup([
              readerSheetRow(
                icon: Icons.translate_rounded,
                label: 'Переводить при открытии',
                trailing: Switch(
                  value: prefs.novelTranslationAuto,
                  activeThumbColor: AppColors.accent,
                  onChanged: (v) =>
                      apply(() => prefs.setNovelTranslationAuto(v)),
                ),
              ),
              readerSheetRow(
                icon: Icons.language_rounded,
                label: 'Язык перевода',
                child: ReaderSegmentedControl(
                  options: [
                    for (final t in novelTranslationTargets)
                      (value: t.code, label: t.label),
                  ],
                  selected: prefs.novelTranslationTarget,
                  onSelect: (v) =>
                      apply(() => prefs.setNovelTranslationTarget(v)),
                ),
              ),
              readerSheetRow(
                icon: Icons.cloud_outlined,
                label: 'Где переводится',
                trailing: Text(
                  'Google',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                'Глава переводится через Google по нажатию кнопки «перевод» в '
                'верхней панели читалки, готовый текст приходит сразу и '
                'остаётся на телефоне: повторное открытие работает без сети.',
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
