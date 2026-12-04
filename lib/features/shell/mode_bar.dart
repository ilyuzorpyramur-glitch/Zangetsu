import 'package:flutter/material.dart';

import '../../core/mode/content_mode.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/frosted_surface.dart';
import '../../core/zmode/zmode_prefs.dart';
import '../../l10n/l10n.dart';
import '../../l10n/ui_strings.dart';

typedef ModeChoice = ({
  String Function(BuildContext) label,
  IconData icon,
  ContentMode mode,
  StreamKind kind,
});

/// Every section the centre button can switch to, in the owner's order:
///
///   Аниме → Хентай → Порно → Фильмы/ТВ → Доramы → Манга → Комиксы →
///   Хентай манга → Порно комиксы → Ранобэ/Новелла → Книги/Аудио
///
/// «Фильмы/ТВ» shares the `anime` content mode and differs by [StreamKind];
/// everything else is its own [ContentMode]. The 18+ entries (`nsfw`) are
/// drawn pink and with a «+18» badge both here and in the section header.
final List<ModeChoice> modeChoices = [
  (
    label: (c) => c.l10n.modeAnime,
    icon: Icons.play_circle_outline_rounded,
    mode: ContentMode.anime,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeHentaiVideo,
    icon: Icons.animation_outlined,
    mode: ContentMode.hentaiVideo,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modePorn,
    icon: Icons.explicit_outlined,
    mode: ContentMode.porn,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeMovieTv,
    icon: Icons.movie_outlined,
    mode: ContentMode.anime,
    kind: StreamKind.movie,
  ),
  (
    label: (c) => c.l10n.modeDorama,
    icon: Icons.theater_comedy_outlined,
    mode: ContentMode.dorama,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeManga,
    icon: Icons.auto_stories_outlined,
    mode: ContentMode.manga,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeComics,
    icon: Icons.auto_stories_rounded,
    mode: ContentMode.comics,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeHentai,
    icon: Icons.local_fire_department_outlined,
    mode: ContentMode.hentai,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modePornComics,
    icon: Icons.import_contacts_rounded,
    mode: ContentMode.pornComics,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeNovel,
    icon: Icons.menu_book_outlined,
    mode: ContentMode.novel,
    kind: StreamKind.anime,
  ),
  (
    label: (c) => c.l10n.modeBooks,
    icon: Icons.library_books_outlined,
    mode: ContentMode.book,
    kind: StreamKind.anime,
  ),
];

IconData iconForMode(ContentMode mode, StreamKind kind) => modeChoices
    .firstWhere(
      (c) => c.mode == mode && (mode != ContentMode.anime || c.kind == kind),
    )
    .icon;

/// Icon of a top-level group in the switcher.
IconData iconForGroup(ContentGroup group) => switch (group) {
  ContentGroup.moviesTv => Icons.movie_outlined,
  ContentGroup.mangaComics => Icons.auto_stories_outlined,
  ContentGroup.novelsBooks => Icons.menu_book_outlined,
};



/// The floating bar above the dock. Hidden (and untappable) when [open] is
/// false; slides up when true.
///
/// Two rows: the three top-level groups (Movies/TV, Manga/Comics,
/// Novels/Books), then the open group's own sections as a horizontally
/// scrolling strip of chips. Ten sections on one row ran past the screen edge
/// and cut the labels off; grouping keeps every label readable and the bar
/// short, and the sections stay a tap away inside their group.
class ModeBar extends StatelessWidget {
  const ModeBar({
    super.key,
    required this.open,
    required this.current,
    required this.onPicked,
  });

  final bool open;
  final (ContentMode, StreamKind) current;

  final void Function(ContentMode mode, StreamKind kind) onPicked;

  @override
  Widget build(BuildContext context) {
    // The bar leads with three groups; the open group's sections are the
    // second row. Every section keeps its readable label — the ten-chip strip
    // that used to be here ran past the edge and cut the labels off.
    final group = contentGroupOf(current.$1);
    final choices = [
      for (final c in modeChoices)
        if (contentGroupOf(c.mode) == group) c,
    ];
    return IgnorePointer(
      ignoring: !open,
      child: AnimatedSlide(
        offset: open ? Offset.zero : const Offset(0, 0.35),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: open ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            // Match the bottom dock's glass while this selector is visible.
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: current.$1.isNsfw
                    ? Border.all(
                        color: AppColors.nsfwPink.withValues(alpha: 0.65),
                        width: 1.2,
                      )
                    : null,
              ),
              child: FakeFrost(
                borderRadius: BorderRadius.circular(20),
                opacity: 0.55,
                blur: true,
                blurSigma: 14,
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          for (final g in ContentGroup.values)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: _GroupChoice(
                                  label: contentGroupLabel(context.l10n, g),
                                  icon: iconForGroup(g),
                                  selected: g == group,
                                  // A group opens on its first section; the
                                  // video group remembers whether Anime or
                                  // Movies/TV was last open inside it.
                                  onTap: () {
                                    if (g == group) return;
                                    onPicked(
                                      g.defaultMode,
                                      g == ContentGroup.moviesTv
                                          ? ZModePrefs.streamKind
                                          : current.$2,
                                    );
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 62,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 0),
                        itemCount: choices.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 2),
                        itemBuilder: (context, i) {
                          final c = choices[i];
                          return _Choice(
                            label: c.label(context),
                            icon: c.icon,
                            nsfw: c.mode.isNsfw,
                            selected:
                                c.mode == current.$1 &&
                                (c.mode != ContentMode.anime ||
                                    c.kind == current.$2),
                            onTap: () => onPicked(c.mode, c.kind),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the three top-level group tabs: icon over a full label, filled with
/// the accent when its group is the one open.
class _GroupChoice extends StatelessWidget {
  const _GroupChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : AppColors.textSecondary;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surface2,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.nsfw,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final bool nsfw;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = nsfw ? AppColors.nsfwPink : AppColors.accent;
    final color = selected ? tint : AppColors.textSecondary;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        width: 84,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? tint.withValues(alpha: 0.12) : null,
          borderRadius: BorderRadius.circular(14),
          // The pink outline is what makes an 18+ section visible at a glance
          // in the switcher, even before its label is read.
          border: nsfw
              ? Border.all(
                  color: tint.withValues(alpha: selected ? 0.9 : 0.45),
                  width: 1,
                )
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 19, color: color),
                if (nsfw)
                  Positioned(
                    right: -16,
                    top: -6,
                    child: _NsfwBadge(compact: true),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                color: color,
                fontSize: 10,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The small pink «+18» pill used on a section tile and in its header.
class _NsfwBadge extends StatelessWidget {
  const _NsfwBadge({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 7,
        vertical: compact ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.nsfwPink,
        borderRadius: BorderRadius.circular(compact ? 5 : 8),
      ),
      child: Text(
        context.l10n.nsfwBadge,
        style: AppText.caption.copyWith(
          color: Colors.white,
          fontSize: compact ? 7.5 : 10.5,
          fontWeight: FontWeight.w800,
          height: 1.05,
        ),
      ),
    );
  }
}

/// The section-header mark: a pink outlined «+18» chip shown while an 18+
/// section is open, so the header itself says what kind of catalogue follows.
class NsfwSectionChip extends StatelessWidget {
  const NsfwSectionChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.nsfwPink.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.nsfwPink, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline_rounded,
              size: 12, color: AppColors.nsfwPink),
          const SizedBox(width: 4),
          Text(
            context.l10n.nsfwBadge,
            style: AppText.caption.copyWith(
              color: AppColors.nsfwPink,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// The same pink «+18» pill, public so a section header can wear it next to
/// the section's name.
class NsfwBadge extends StatelessWidget {
  const NsfwBadge({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => _NsfwBadge(compact: compact);
}

/// The fixed centre button. Rotates to a ✕ while the bar is open.
class ModeFab extends StatelessWidget {
  const ModeFab({
    super.key,
    required this.open,
    required this.icon,
    required this.onTap,
    this.nsfw = false,
  });
  final bool open;
  final IconData icon;
  final bool nsfw;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tint = nsfw ? AppColors.nsfwPink : AppColors.accent;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: tint,
          borderRadius: BorderRadius.circular(open ? 25 : 17),
          boxShadow: [
            BoxShadow(
              color: tint.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: AnimatedRotation(
          turns: open ? 0.125 : 0,
          duration: const Duration(milliseconds: 220),
          child: Icon(
            open ? Icons.add_rounded : icon,
            color: Colors.black,
            size: 24,
          ),
        ),
      ),
    );
  }
}
