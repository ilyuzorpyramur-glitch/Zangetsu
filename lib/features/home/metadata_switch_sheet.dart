import 'package:flutter/material.dart';

import '../../core/di/injector.dart';
import '../../core/mode/content_mode.dart';
import '../../core/mode/content_mode_cubit.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../l10n/l10n.dart';
import 'home_catalogue_prefs.dart';

/// Where Home's rows come from.
///
/// [metadata] is the app's own catalogue — empty in this skeleton build, and
/// where our catalogue will be plugged in. [source] is the installed sites'
/// catalogues, [stremio] the addon ones.
enum HomeCatalogueSelection { metadata, source, stremio }

enum _SheetAction { sourceCatalogue }

/// The sheet behind the Home wordmark: pick what fills Home.
///
/// The metadata-provider pairs (AniList / MyAnimeList, TMDB / Simkl) that used
/// to be here are gone with the providers themselves.
Future<HomeCatalogueSelection?> showMetadataSwitchSheet(
  BuildContext context, {
  bool? sourceCatalogueSelected,
  bool? stremioCatalogueSelected,
}) async {
  final stremioSelected =
      stremioCatalogueSelected ?? HomeCataloguePrefs.stremioSelected;
  final sourceSelected =
      sourceCatalogueSelected ?? HomeCataloguePrefs.sourceSelected;
  final sourceCatalogueActive = sourceSelected && !stremioSelected;

  final picked = await showModalBottomSheet<Object>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textTertiary.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.l10n.metadata, style: AppText.headline),
                const SizedBox(height: 1),
                Text(
                  context.l10n.metadataSubtitle,
                  style: AppText.caption.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.accentSoft,
              child: Icon(Icons.extension_outlined, color: AppColors.accent),
            ),
            title: Text(context.l10n.metadataSourceCatalogue),
            subtitle: Text(context.l10n.metadataSourceCatalogueHint),
            trailing: Switch(
              value: sourceCatalogueActive,
              activeThumbColor: AppColors.accent,
              onChanged: (selected) => Navigator.of(sheet).pop(
                selected
                    ? _SheetAction.sourceCatalogue
                    : HomeCatalogueSelection.metadata,
              ),
            ),
            onTap: () => Navigator.of(sheet).pop(
              sourceCatalogueActive
                  ? HomeCatalogueSelection.metadata
                  : _SheetAction.sourceCatalogue,
            ),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: AppColors.accentSoft,
              child: Icon(Icons.auto_awesome_outlined, color: AppColors.accent),
            ),
            title: const Text('Stremio'),
            subtitle: Text(
              stremioSelected
                  ? 'Showing installed addon catalogues'
                  : 'Browse with your installed addons',
            ),
            trailing: Switch(
              value: stremioSelected,
              activeThumbColor: AppColors.accent,
              onChanged: (selected) => Navigator.of(sheet).pop(
                selected
                    ? HomeCatalogueSelection.stremio
                    : HomeCatalogueSelection.metadata,
              ),
            ),
            onTap: () => Navigator.of(sheet).pop(
              stremioSelected
                  ? HomeCatalogueSelection.metadata
                  : HomeCatalogueSelection.stremio,
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );

  if (picked == null) return null;
  if (picked == _SheetAction.sourceCatalogue) {
    return HomeCatalogueSelection.source;
  }
  if (picked == HomeCatalogueSelection.stremio) {
    if (sl.isRegistered<ContentModeCubit>()) {
      await sl<ContentModeCubit>().setMode(ContentMode.anime);
    }
    return HomeCatalogueSelection.stremio;
  }
  return HomeCatalogueSelection.metadata;
}
