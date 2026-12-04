import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/di/injector.dart';
import '../../core/metadata/people_service.dart';
import '../detail/open_related.dart';
import '../../core/models/person.dart';
import '../../core/zmode/zmode_ids.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/ui/app_toast.dart';
import '../../core/ui/states.dart';

/// A person page — an anime character or voice actor/staff (AniList), or a
/// movie/TV person (TMDB). Opened from the Detail screen's Cast tab. Metadata
/// only: it never touches a provider except to open a tapped title in the
/// active source (searched by title, like the Relations tab).
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.person, this.sourceId});

  final PersonRef person;

  /// The source to search when a title on this page is tapped. Null → active.
  final String? sourceId;

  static Route<void> route(PersonRef person, {String? sourceId}) =>
      MaterialPageRoute<void>(
        builder: (_) => PersonPage(person: person, sourceId: sourceId),
      );

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late Future<PersonProfile?> _future;
  bool _bioExpanded = false;

  @override
  void initState() {
    super.initState();
    _future = sl<PeopleService>().load(widget.person);
  }

  /// Open a title from this person's works.
  ///
  /// An author's page is mostly manga, and a voice actor's is mostly anime —
  /// so which source to ask depends on the work, not on where you came from.
  Future<void> _openWork(PersonWork w) {
    // A film/series has a TMDb id: open our own catalogue page for it rather
    // than searching a source by its Russian title. A credit we do not carry
    // stays informational — there is no page behind it.
    // A drama's row id is its identity in our catalogue; a work the catalogue
    // does not hold stays informational.
    if (w.catalogueTitleId != null) {
      return openCatalogueRow(
        context,
        title: w.title,
        cover: w.cover,
        kind: ZKind.dorama,
        rowId: w.catalogueTitleId!,
      );
    }
    if (w.tmdbId != null && !w.inCatalogue) {
      showAppToast(context, 'Этого тайтла нет в каталоге');
      return Future<void>.value();
    }
    if (w.tmdbId != null) {
      return openCatalogueTitle(
        context,
        title: w.title,
        cover: w.cover,
        tmdbId: w.tmdbId,
        tmdbIsTv: w.tmdbIsTv,
      );
    }
    return openRelatedTitle(
      context,
      title: w.title,
      romaji: w.romaji,
      cover: w.cover,
      isReading: w.isReading,
      malId: w.malId,
      anilistId: w.anilistId,
      sourceId: widget.sourceId,
      fromReadingPage: !w.isReading,
    );
  }

  void _openRelated(PersonRef ref) {
    Navigator.of(
      context,
    ).push(PersonPage.route(ref, sourceId: widget.sourceId));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        elevation: 0,
        title: Text(
          widget.person.name,
          style: AppText.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: FutureBuilder<PersonProfile?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            );
          }
          final p = snap.data;
          if (p == null) {
            return const EmptyState(
              icon: Icons.person_off_outlined,
              message: 'Не удалось загрузить профиль',
            );
          }
          return _content(p);
        },
      ),
    );
  }

  Widget _content(PersonProfile p) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _header(p)),
        if (p.socials.isNotEmpty)
          SliverToBoxAdapter(child: _socialRow(p.socials)),
        if (p.traits.isNotEmpty)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A film actor's block is «Характеристики» by the owner's
                // wording; the anime cards keep their unlabelled box.
                if (isFilmPerson) _sectionLabel('Характеристики'),
                _facts(p.traits),
              ],
            ),
          ),
        if (p.awards.isNotEmpty)
          SliverToBoxAdapter(child: PersonAwardsBlock(awards: p.awards))
        else if (isFilmPerson && (p.awardsNote ?? '').isNotEmpty)
          SliverToBoxAdapter(child: _awardsNote(p.awardsNote!)),
        if (p.seiyuu.isNotEmpty)
          SliverToBoxAdapter(child: _peopleRow('Сейю', p.seiyuu)),
        if (p.description != null && p.description!.isNotEmpty)
          SliverToBoxAdapter(child: _bio(p.description!)),
        if (p.related.isNotEmpty)
          SliverToBoxAdapter(
            child: _peopleRow(
              widget.person.source == PersonSource.anilistStaff
                  ? 'Озвучил'
                  : 'Voiced by',
              p.related,
            ),
          ),
        if (p.works.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _sectionLabel(
              widget.person.source == PersonSource.anilistStaff
                  ? 'Роли'
                  : 'Снимался в',
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 16,
                crossAxisSpacing: 12,
                childAspectRatio: 0.5,
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => _workCard(p.works[i]),
                childCount: p.works.length,
              ),
            ),
          ),
        ] else
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }

  /// A film/TV actor (TMDB) rather than an anime character or staff member:
  /// a few section names differ.
  bool get isFilmPerson =>
      widget.person.source == PersonSource.tmdb ||
      widget.person.source == PersonSource.dorama;

  /// TMDB has no awards at all and Wikidata does not always know the person;
  /// the section then says so in a line instead of disappearing or guessing.
  Widget _awardsNote(String note) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Награды', style: AppText.overline),
        const SizedBox(height: 6),
        Text(
          note,
          style: AppText.caption.copyWith(color: AppColors.textTertiary),
        ),
      ],
    ),
  );

  Widget _header(PersonProfile p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 118,
              height: 158,
              child: (p.photo != null && p.photo!.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: p.photo!,
                      fit: BoxFit.cover,
                      // 118x158 portrait: decode small, not full photo.
                      memCacheWidth: 354,
                      placeholder: (_, _) =>
                          Container(color: AppColors.surface2),
                      errorWidget: (_, _, _) => const _PortraitFallback(),
                    )
                  : const _PortraitFallback(),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(p.name, style: AppText.title),
                if (p.nativeName != null && p.nativeName!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(p.nativeName!, style: AppText.body),
                ],
                if (p.subtitle != null && p.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      p.subtitle!,
                      style: AppText.caption.copyWith(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A horizontal row of tappable people: a character's seiyuu with their
  /// photo (the card used to print a bare line of names), or a voice actor's
  /// characters. Tapping opens that person's own page.
  Widget _peopleRow(String label, List<PersonRef> people) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(label),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            itemCount: people.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final r = people[i];
              final tappable = r.id > 0;
              return GestureDetector(
                onTap: tappable ? () => _openRelated(r) : null,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 76,
                  child: Column(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 68,
                          height: 68,
                          child: (r.photo != null && r.photo!.isNotEmpty)
                              ? CachedNetworkImage(
                                  imageUrl: r.photo!,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 204,
                                  placeholder: (_, _) =>
                                      Container(color: AppColors.surface2),
                                  errorWidget: (_, _, _) =>
                                      const _PortraitFallback(),
                                )
                              : const _PortraitFallback(),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        r.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppText.caption.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _bio(String text) {
    return GestureDetector(
      onTap: () => setState(() => _bioExpanded = !_bioExpanded),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              maxLines: _bioExpanded ? null : 4,
              overflow: _bioExpanded ? null : TextOverflow.ellipsis,
              style: AppText.body,
            ),
            const SizedBox(height: 4),
            Text(
              _bioExpanded ? 'Свернуть' : 'Читать далее',
              style: AppText.caption.copyWith(color: AppColors.accent),
            ),
          ],
        ),
      ),
    );
  }

  /// The agency profile, Twitter, Instagram that used to be printed as one
  /// line of text ("ПРОФИЛЬ | TWITTER") — now a button each, opened outside.
  Widget _socialRow(List<PersonSocial> socials) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final s in socials)
            Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => launchUrl(
                  Uri.parse(s.url),
                  mode: LaunchMode.externalApplication,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        personSocialIcon(s.kind),
                        size: 16,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        s.label,
                        style: AppText.caption.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Birthday, height, weight, affiliation, abilities — whatever the wiki has.
  Widget _facts(List<PersonFact> facts) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            for (final f in facts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 116,
                      child: Text(
                        f.label,
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        f.value,
                        style: AppText.caption.copyWith(
                          color: AppColors.textPrimary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Text(text, style: AppText.overline),
  );

  Widget _workCard(PersonWork w) {
    final known =
        w.inCatalogue || (w.tmdbId == null && w.catalogueTitleId == null);
    return Opacity(
      // Not in our catalogue: still part of the filmography, but there is
      // nothing to open, so it reads a little quieter than the rest.
      opacity: known ? 1 : 0.55,
      child: GestureDetector(
        onTap: () => _openWork(w),
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: (w.cover != null && w.cover!.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: w.cover!,
                        fit: BoxFit.cover,
                        placeholder: (_, _) =>
                            Container(color: AppColors.surface2),
                        errorWidget: (_, _, _) =>
                            Container(color: AppColors.surface2),
                      )
                    : Container(color: AppColors.surface2),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              w.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.textPrimary),
            ),
            if (w.subtitle != null && w.subtitle!.isNotEmpty)
              Text(
                w.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }
}

/// Which badge picture an award gets (assets/icons/awards). The shapes come
/// from the category the server parsed: a trophy for a leading role, a star for
/// a newcomer, a medal for a supporting one, a microphone for singing, a globe
/// for an international prize.
String personAwardBadge(String? kind) => switch (kind) {
  'lead' => 'trophy',
  'newcomer' => 'star',
  'supporting' => 'medal',
  'music' => 'mic',
  'world' => 'globe',
  'popular' => 'award',
  _ => 'award',
};

/// Icon for a social button. No brand icon set in this app, so the generic
/// glyph that reads right at 16px.
IconData personSocialIcon(String? kind) => switch (kind) {
  'twitter' => Icons.alternate_email_rounded,
  'instagram' => Icons.photo_camera_outlined,
  'youtube' => Icons.play_circle_outline_rounded,
  'tiktok' || 'spotify' || 'soundcloud' => Icons.music_note_rounded,
  'facebook' => Icons.facebook_rounded,
  'imdb' => Icons.movie_outlined,
  'twitch' => Icons.live_tv_rounded,
  'weibo' || 'threads' || 'bluesky' => Icons.public_rounded,
  'line' => Icons.chat_bubble_outline_rounded,
  _ => Icons.link_rounded,
};

class _PortraitFallback extends StatelessWidget {
  const _PortraitFallback();
  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.surface2,
    alignment: Alignment.center,
    child: const Icon(
      Icons.person_rounded,
      color: AppColors.textTertiary,
      size: 34,
    ),
  );
}

/// The awards were a paragraph at the top of the biography ("Награды: …"),
/// which read as part of the text. Each one is a badge picture now, with its
/// caption under the picture: the name of the award, the ceremony, the year.
///
/// A widget of its own so the layout can be rendered in a test without a
/// network or the injector.
class PersonAwardsBlock extends StatelessWidget {
  const PersonAwardsBlock({super.key, required this.awards});

  final List<PersonAward> awards;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.of(context).size.width - 32 - 10) / 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text('Награды', style: AppText.overline),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final a in awards)
                SizedBox(width: width, child: _awardTile(a)),
            ],
          ),
        ),
      ],
    );
  }

  static Widget _awardTile(PersonAward a) {
    final details = [
      if ((a.event ?? '').isNotEmpty) a.event!,
      if (a.year != null) '${a.year}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // A transparent PNG, tinted with the app's own accent: the badge
          // follows the theme instead of fighting it.
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              'assets/icons/awards/${personAwardBadge(a.kind)}.png',
              width: 22,
              height: 22,
              color: AppColors.accent,
              colorBlendMode: BlendMode.srcIn,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            a.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              details,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}
