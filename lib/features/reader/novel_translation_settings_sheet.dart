import 'package:flutter/material.dart';

import '../../core/reading/novel_translation/novel_translation_client.dart';
import '../../core/reading/reader_prefs.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import 'reader_chrome.dart';

/// Ranobe translation settings, shared by Settings → Reader and the novel
/// reader's own sheet.
///
/// Translation runs on the VPS: the chapter is sent to our API, Gemini
/// translates it there and the result is cached, so the phone never stores an
/// AI key. That is why this sheet has no provider/key fields — only what the
/// reader needs to decide when to ask the server.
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
          title: 'Перевод ранобэ',
          subtitle: 'Выполняется на сервере Hataru',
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
                  'сервер · Gemini',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                'Главу переводит сервер и запоминает результат: повторное '
                'открытие не тратит время. Кнопка перевода — значок «перевод» '
                'в верхней панели читалки ранобэ.',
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
