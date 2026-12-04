// Cast, Relations and Details tabs.
part of 'detail_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Cast tab — chips of cast members; graceful empty state.
// ─────────────────────────────────────────────────────────────────────────────

/// [EmptyState] wrapped so it can sit in a [TabBarView] body inside a
/// [NestedScrollView]: scrollable (so the header can still collapse) and
/// centered via a min-height box, which avoids the bottom overflow when the
/// collapsed viewport is shorter than the icon + text.
Widget _emptyTab(IconData icon, String message) => LayoutBuilder(
  builder: (context, constraints) => SingleChildScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: constraints.maxHeight),
      child: EmptyState(icon: icon, message: message),
    ),
  ),
);

/// A tap target that visibly reacts, the same 0.97 squeeze [PosterCard] uses.
///
/// These grids were bare [GestureDetector]s over static art, so a tap looked
/// like nothing had happened — and opening a relation runs a source search
/// first, so "nothing" lasted about a second before the page changed.
class _PressableCard extends StatefulWidget {
  const _PressableCard({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<_PressableCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.onTap,
    onTapDown: (_) => setState(() => _down = true),
    onTapUp: (_) => setState(() => _down = false),
    onTapCancel: () => setState(() => _down = false),
    behavior: HitTestBehavior.opaque,
    child: AnimatedScale(
      scale: _down ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

class _CastTab extends StatelessWidget {
  const _CastTab({
    required this.cast,
    this.onOpenPerson,
    this.loading = false,
    this.tvFocus = false,
  });
  final List<CastMember> cast;

  /// Still fetching. Cast arrives on its own request after the detail does, so
  /// without this the tab claimed "No cast information" for a second and then
  /// filled — a wrong answer, not a slow one.
  final bool loading;

  /// Tapping a card with a resolved [CastMember.person] opens their page
  /// (character/actor). Cards without a person id (source-supplied cast) stay
  /// non-tappable.
  final void Function(PersonRef)? onOpenPerson;

  /// When true, each card is wrapped in [TvFocusable] so D-pad can navigate the
  /// grid and OK opens the person — same treatment [_RelationsTab.tvFocus]
  /// gives the relations grid. Defaults to false: no phone caller passes it, so
  /// the phone render stays byte-identical.
  final bool tvFocus;

  @override
  Widget build(BuildContext context) {
    if (cast.isEmpty) {
      if (loading) return const _CardGridSkeleton();
      return _emptyTab(
        Icons.people_outline_rounded,
        context.l10n.noCastInformation,
      );
    }
    // Split characters from the people who MADE the thing. On a manga the tab
    // holds both, and side by side in one unlabelled grid there's nothing to
    // say which is which — an author reads as just another character with an
    // odd subtitle. Everything else (anime, TMDB, source-supplied cast) has no
    // staff entries, so it falls through as a single unlabelled grid exactly
    // as before.
    final seiyuu = [
      for (final m in cast)
        if (m.roleType == 'Сэйю') m,
    ];
    final staff = [
      for (final m in cast)
        if (m.person?.source == PersonSource.anilistStaff &&
            m.roleType != 'Сэйю')
          m,
    ];
    if (seiyuu.isNotEmpty ||
        (staff.isNotEmpty && staff.length != cast.length)) {
      final people = [
        for (final m in cast)
          if (!seiyuu.contains(m) && !staff.contains(m)) m,
      ];
      return ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          if (people.isNotEmpty) _castSection(context.l10n.characters, people),
          if (seiyuu.isNotEmpty) _castSection('Сэйю', seiyuu),
          if (staff.isNotEmpty) _castSection(context.l10n.creators, staff),
        ],
      );
    }
    return _grid(
      cast,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
      nested: false,
    );
  }

  Widget _castSection(String label, List<CastMember> members) {
    if (members.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
          child: Text(
            label.toUpperCase(),
            style: AppText.overline.copyWith(color: AppColors.textTertiary),
          ),
        ),
        _grid(members, padding: const EdgeInsets.fromLTRB(16, 8, 16, 4)),
      ],
    );
  }

  /// [nested] grids sit inside the sectioned ListView and must not scroll
  /// themselves; the single-grid path is the scroll view.
  Widget _grid(
    List<CastMember> members, {
    required EdgeInsets padding,
    bool nested = true,
  }) {
    return GridView.builder(
      shrinkWrap: nested,
      physics: nested ? const NeverScrollableScrollPhysics() : null,
      padding: padding,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        // A film's card carries three lines under the portrait (name,
        // character, «главная роль»), so the cell is a little taller than the
        // anime one that only ever had two.
        childAspectRatio: 0.58,
      ),
      itemCount: members.length,
      itemBuilder: (_, i) {
        final m = members[i];
        final card = Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 1,
                child: (m.photo != null && m.photo!.isNotEmpty)
                    ? CachedNetworkImage(
                        imageUrl: m.photo!,
                        fit: BoxFit.cover,
                        // Small avatar cell — decode it small, not full-res.
                        memCacheWidth: 200,
                        placeholder: (_, _) =>
                            Container(color: AppColors.surface2),
                        errorWidget: (_, _, _) => _AvatarFallback(name: m.name),
                      )
                    : _AvatarFallback(name: m.name),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              m.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (m.role != null && m.role!.isNotEmpty)
              Text(
                MetaRu.instance.text(m.role),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                ),
              ),
            if (m.roleType != null && m.roleType!.isNotEmpty)
              Text(
                m.roleType!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(
                  color: AppColors.accent,
                  fontSize: 10,
                ),
              ),
          ],
        );
        final ref = m.person;
        final open = onOpenPerson;
        if (tvFocus) {
          // A card with no person has nothing to open, so it stays out of the
          // focus order — the same reason it isn't tappable on the phone. A
          // card that CAN open still gets focus, which is what makes the tab
          // reachable by remote at all.
          if (ref == null || open == null) return card;
          return TvFocusable(
            key: ValueKey('tv-cast-${m.name}-$i'),
            variant: TvFocusVariant.float,
            scale: 1.04,
            borderRadius: 12,
            onTap: () => open(ref),
            semanticLabel: (m.role != null && m.role!.isNotEmpty)
                ? '${m.name}, ${MetaRu.instance.text(m.role)}'
                : m.name,
            child: ExcludeSemantics(child: card),
          );
        }
        if (ref == null || open == null) return card;
        return _PressableCard(onTap: () => open(ref), child: card);
      },
    );
  }
}

/// A portrait placeholder that at least says who it is: the person's initials.
///
/// TMDb has no photo for a lot of working actors, and seven identical grey
/// silhouettes in a row told the reader nothing. Columbia/Commons portraits
/// fill most of the gap on the server; the initials carry the rest.
class _AvatarFallback extends StatelessWidget {
  const _AvatarFallback({this.name = ''});

  final String name;

  static String _initials(String name) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .toList();
    if (words.isEmpty) return '';
    return words.map((w) => w.substring(0, 1).toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final initials = _initials(name);
    return Container(
      color: AppColors.surface2,
      alignment: Alignment.center,
      child: initials.isEmpty
          ? const Icon(
              Icons.person_rounded,
              color: AppColors.textTertiary,
              size: 30,
            )
          : Text(
              initials,
              style: AppText.title.copyWith(
                color: AppColors.textTertiary,
                fontSize: 26,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Relation labels — the catalogue answers in English ("Recommended", "Sequel",
// "Side story"…). Same rule as the rest of the Russian metadata layer: only
// when the interface is Russian, otherwise the original wording stands.
// ─────────────────────────────────────────────────────────────────────────────

const Map<String, String> _relationVocab = {
  'recommended': 'Рекомендации',
  'recommendation': 'Рекомендации',
  'related': 'Связанное',
  'sequel': 'Продолжение',
  'prequel': 'Предыстория',
  'side story': 'Ответвление',
  'parent story': 'Основная история',
  'full story': 'Полная история',
  'alternative setting': 'Альтернативная версия',
  'alternative version': 'Альтернативная версия',
  'alternative': 'Альтернатива',
  'spin off': 'Спин-офф',
  'spinoff': 'Спин-офф',
  'summary': 'Краткое содержание',
  'character': 'Персонаж',
  'adaptation': 'Адаптация',
  'other': 'Другое',
  'series': 'Сериал',
  'movie': 'Фильм',
};

/// Russian wording for a relation tag, or [raw] when the language is not
/// Russian / the tag is something new.
String relationLabel(String raw) {
  if (!MetaRu.isRussian) return raw;
  final key = raw.trim().toLowerCase().replaceAll(RegExp(r'[_\-]+'), ' ');
  return _relationVocab[key] ?? raw;
}

// ─────────────────────────────────────────────────────────────────────────────
// Relations tab — related/recommended titles; tap searches the active source.
// ─────────────────────────────────────────────────────────────────────────────

class _RelationsTab extends StatelessWidget {
  const _RelationsTab({
    this.loading = false,
    required this.relations,
    required this.onOpen,
    this.seasons = const [],
    this.tvFocus = false,
  });
  final List<MediaRelation> relations;

  /// The franchise's seasons in order. Empty for most titles — and then this
  /// tab renders exactly as it always did, one grid of relations.
  final List<SeasonEntry> seasons;
  final void Function(MediaRelation) onOpen;

  /// See [_CastTab.loading] — same request, same reason.
  final bool loading;

  /// When true, each card is wrapped in [TvFocusable] so D-pad can navigate
  /// and select relation cards on TV.  Defaults to false — no phone caller
  /// passes this flag, so the phone render is byte-identical to the original.
  final bool tvFocus;

  /// A season drawn as a relation card. Reusing [MediaRelation] is the whole
  /// trick: the card, the accent label and the tap handler are then the ones
  /// the tab already has, so a season behaves exactly like every other poster
  /// here — including opening its OWN title, with its own tracking.
  static MediaRelation _asRelation(
    BuildContext context,
    SeasonEntry s,
  ) => MediaRelation(
    title: s.title,
    cover: s.cover,
    relation: s.isCurrent
        ? '${context.l10n.seasonNumber(s.number)} · ${context.l10n.statusWatching}'
        : context.l10n.seasonNumber(s.number),
    malId: s.malId,
    anilistId: s.anilistId,
  );

  /// The relations left once the seasons have been lifted out.
  ///
  /// A prequel is also season 2; showing it in both places is the same title
  /// twice on one screen. Everything that is NOT a season — films, the source
  /// manga, side stories, recaps — is untouched.
  List<MediaRelation> get _rest {
    if (seasons.isEmpty) return relations;
    final taken = {
      for (final s in seasons) ...[
        if (s.anilistId != null) 'a:${s.anilistId}',
        if (s.malId != null) 'm:${s.malId}',
      ],
    };
    return [
      for (final r in relations)
        if (!taken.contains('a:${r.anilistId}') &&
            !taken.contains('m:${r.malId}'))
          r,
    ];
  }

  SliverGridDelegate _grid(BuildContext context) =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: posterGridColumns(context),
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        childAspectRatio: posterLayout(context) == PosterCardLayout.wide
            ? 0.95
            : 0.47,
      );

  @override
  Widget build(BuildContext context) {
    if (relations.isEmpty && seasons.isEmpty) {
      if (loading) return const _CardGridSkeleton();
      return _emptyTab(
        Icons.account_tree_outlined,
        context.l10n.noRelatedTitles,
      );
    }
    // One grid and no headings when there are no seasons — byte-identical to
    // what this tab rendered before seasons existed.
    if (seasons.isEmpty) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 40),
        gridDelegate: _grid(context),
        itemCount: relations.length,
        itemBuilder: (_, i) => _card(context, relations[i], i),
      );
    }
    final rest = _rest;
    return CustomScrollView(
      slivers: [
        _header(context, context.l10n.seasons),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          sliver: SliverGrid(
            gridDelegate: _grid(context),
            delegate: SliverChildBuilderDelegate(
              (_, i) => _card(context, _asRelation(context, seasons[i]), i),
              childCount: seasons.length,
            ),
          ),
        ),
        if (rest.isNotEmpty) ...[
          _header(context, context.l10n.relations),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
            sliver: SliverGrid(
              gridDelegate: _grid(context),
              delegate: SliverChildBuilderDelegate(
                (_, i) => _card(context, rest[i], seasons.length + i),
                childCount: rest.length,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, String text) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
      child: Text(
        text.toUpperCase(),
        style: AppText.caption.copyWith(
          color: AppColors.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    ),
  );

  Widget _card(BuildContext context, MediaRelation r, int i) {
    {
      final visual = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: posterLayout(context) == PosterCardLayout.wide
                  ? 16 / 9
                  : 2 / 3,
              child: (r.cover != null && r.cover!.isNotEmpty)
                  ? CachedNetworkImage(
                      imageUrl: r.cover!,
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
          if (r.relation != null && r.relation!.isNotEmpty)
            Text(
              // «АДАПТАЦИЯ (ЯПОНИЯ) · 2005» — a card can list five remakes of
              // one drama, and the year is what tells them apart.
              (r.year != null
                      ? '${relationLabel(r.relation!)} · ${r.year}'
                      : relationLabel(r.relation!))
                  .toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(
                color: AppColors.accent,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          RuTitleText(
            r.title,
            malId: r.malId,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: AppColors.textPrimary),
          ),
        ],
      );
      // TV path: D-pad-navigable TvFocusable wrapper.
      if (tvFocus) {
        final tag = (r.relation != null && r.relation!.isNotEmpty)
            ? relationLabel(r.relation!)
            : null;
        return TvFocusable(
          key: ValueKey('tv-rel-$i'),
          onTap: () => onOpen(r),
          semanticLabel: tag != null
              ? '$tag, ${TitleRu.instance.display(r.title)}'
              : TitleRu.instance.display(r.title),
          // visual is shared with the phone branch below — exclude it here
          // instead of touching it.
          child: ExcludeSemantics(child: visual),
        );
      }
      return _PressableCard(onTap: () => onOpen(r), child: visual);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Details tab — source / status / genres / studios / episode count / synopsis.
// ─────────────────────────────────────────────────────────────────────────────

class DetailsCard extends StatelessWidget {
  const DetailsCard({
    required this.statusStr,
    required this.genres,
    required this.studios,
    required this.episodeCount,
    required this.year,
    this.detail,
    this.reading = false,
    this.isMovie = false,
    this.studioCredits = const [],
    this.authorPeople = const [],
    this.onOpenPerson,
  });

  final String statusStr;
  final List<String> genres;
  final List<String> studios;
  final int episodeCount;
  final String? year;

  /// The whole record, for the provider extras below. Optional: a
  /// source-only title has none of them, and the rows simply do not appear.
  final MediaDetail? detail;

  /// Manga/novel: the count row reads "Chapters". Display wording only.
  final bool reading;
  final bool isMovie;

  /// The same companies and authors as [studios] / `detail.authors`, but with
  /// a picture each: a studio's logo, an author's photo.
  final List<StudioCredit> studioCredits;
  final List<CreditPerson> authorPeople;

  /// A tapped author opens their own page (works and socials behind it).
  final void Function(PersonRef ref)? onOpenPerson;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (statusStr.isNotEmpty)
            _DetailRow(label: context.l10n.status, value: statusStr),
          if ((year ?? '').isNotEmpty)
            _DetailRow(label: context.l10n.year, value: year!),
          if (!isMovie)
            _DetailRow(
              label: reading ? context.l10n.chapters : context.l10n.episodes,
              value: '$episodeCount',
            ),
          if (studios.isNotEmpty) _studios(context),
          if (authorPeople.isNotEmpty) _authors(context),
          ..._providerRows(context),
          if (genres.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              context.l10n.genres,
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: MetaRu.instance,
              builder: (context, _) => Wrap(
                spacing: 6,
                runSpacing: 6,
                children: genres
                    .map(
                      (g) => _FilterChip(
                        text: MetaRu.instance.text(g),
                        onTap: detail?.sourceId == ZmodeIds.sourceId
                            ? () => _browseBy(context, MetaFilters(genres: [g]))
                            : null,
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
          ..._tagChips(context),
        ],
      ),
    );
  }

  /// One row per company with its logo — "STUDIO A-CAT" read as bare text
  /// before, which said nothing about who it is.
  Widget _studios(BuildContext context) {
    final byName = {for (final s in studioCredits) s.name: s};
    final rows = studioCredits.isNotEmpty
        ? studioCredits
        : [for (final n in studios) StudioCredit(name: n)];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.studio,
            style: AppText.caption.copyWith(color: AppColors.textTertiary),
          ),
          const SizedBox(height: 6),
          for (final s in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  _Logo(url: (byName[s.name]?.logo) ?? s.logo, radius: 11),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.name,
                      style: AppText.caption.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The author's face plus the name; a tap opens their page, where their
  /// other works and their social links live.
  Widget _authors(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.author,
            style: AppText.caption.copyWith(color: AppColors.textTertiary),
          ),
          const SizedBox(height: 6),
          for (final a in authorPeople)
            Builder(
              builder: (context) {
                final row = Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      _Logo(url: a.photo, radius: 15, person: true),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.name,
                              style: AppText.caption.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if ((a.role ?? '').isNotEmpty)
                              Text(
                                a.role!,
                                style: AppText.caption.copyWith(fontSize: 11),
                              ),
                          ],
                        ),
                      ),
                      if (a.openable)
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: AppColors.textTertiary,
                        ),
                    ],
                  ),
                );
                if (!a.openable || onOpenPerson == null) return row;
                return GestureDetector(
                  onTap: () => onOpenPerson!(
                    PersonRef(
                      id: a.anilistId!,
                      source: PersonSource.anilistStaff,
                      name: a.name,
                      photo: a.photo,
                    ),
                  ),
                  behavior: HitTestBehavior.opaque,
                  child: row,
                );
              },
            ),
        ],
      ),
    );
  }

  /// Everything a metadata provider knows that the header has no room for.
  List<Widget> _providerRows(BuildContext context) {
    final d = detail;
    if (d == null) return const [];
    final l10n = context.l10n;
    String? dates() {
      final ready = (d.airedLabel ?? '').trim();
      if (ready.isNotEmpty) return ready;
      final from = d.startDate, to = d.endDate;
      if (from == null) return null;
      final f = _ymd(from);
      if (to == null) return d.status == MediaStatus.ongoing ? '$f  —' : f;
      if (to == from) return f;
      return '$f  —  ${_ymd(to)}';
    }

    final aired = dates();
    return [
      if (d.format != null)
        _DetailRow(label: l10n.format, value: MetaRu.instance.text(d.format)),
      if (d.durationMins != null)
        _DetailRow(label: l10n.duration, value: '${d.durationMins} мин'),
      if (d.score != null)
        _DetailRow(label: l10n.score, value: '${d.score! / 10} / 10'),
      if (d.popularity != null)
        _DetailRow(label: l10n.popularity, value: _thousands(d.popularity!)),
      if (d.favourites != null)
        _DetailRow(label: l10n.favourites, value: _thousands(d.favourites!)),
      if (d.sourceMaterial != null)
        _DetailRow(
          label: l10n.sourceMaterial,
          value: MetaRu.instance.text(d.sourceMaterial),
        ),
      if (d.country != null)
        _DetailRow(label: l10n.country, value: _countryName(d.country!)),
      if (aired != null) _DetailRow(label: l10n.aired, value: aired),
      if ((d.nextEpisodeLabel ?? '').isNotEmpty)
        _DetailRow(label: l10n.nextEpisode, value: d.nextEpisodeLabel!),
      if ((d.nativeTitle ?? '').isNotEmpty)
        _DetailRow(label: l10n.nativeTitle, value: d.nativeTitle!),
      if (d.synonyms.isNotEmpty)
        _DetailRow(
          label: l10n.alsoKnownAs,
          value: d.synonyms.take(5).join(' · '),
        ),
    ];
  }

  List<Widget> _tagChips(BuildContext context) {
    final tags = detail?.tags ?? const <MediaTag>[];
    if (tags.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      Text(
        context.l10n.tags,
        style: AppText.caption.copyWith(color: AppColors.textTertiary),
      ),
      const SizedBox(height: 10),
      _SpoilerTags(tags: tags),
    ];
  }

  static String _ymd(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String _countryName(String code) => switch (code.toUpperCase()) {
    'JP' => 'Япония',
    'KR' => 'Южная Корея',
    'CN' => 'Китай',
    'TW' => 'Тайвань',
    'US' => 'США',
    _ => MetaRu.instance.text(code),
  };

  static String _thousands(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }
}

/// A round picture for a details row: a studio's logo or a person's face.
/// Falls back to an initial-letter tile when the catalogue has no picture.
class _Logo extends StatelessWidget {
  const _Logo({this.url, required this.radius, this.person = false});

  final String? url;
  final double radius;
  final bool person;

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.surface2,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.hairline),
      ),
      child: Icon(
        person ? Icons.person_rounded : Icons.apartment_rounded,
        size: radius,
        color: AppColors.textTertiary,
      ),
    );
    if ((url ?? '').isEmpty) return fallback;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: Container(
          color: AppColors.surface2,
          child: Image.network(
            url!,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => fallback,
          ),
        ),
      ),
    );
  }
}

/// Tag chips where the spoilers stay covered until asked for.
class _SpoilerTags extends StatefulWidget {
  const _SpoilerTags({required this.tags});
  final List<MediaTag> tags;

  @override
  State<_SpoilerTags> createState() => _SpoilerTagsState();
}

class _SpoilerTagsState extends State<_SpoilerTags> {
  bool _showSpoilers = false;

  /// Tag name in Russian, with AniList's rank kept as-is. The raw English
  /// name still drives the browse filter.
  String _tagLabel(MediaTag t) {
    MetaRu.instance.request(t.name);
    final name = MetaRu.instance.text(t.name);
    return t.rank == null ? name : '$name  ${t.rank}%';
  }

  @override
  Widget build(BuildContext context) {
    final safe = widget.tags.where((t) => !t.isSpoiler).toList();
    final spoilers = widget.tags.where((t) => t.isSpoiler).toList();
    final shown = _showSpoilers ? widget.tags : safe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: MetaRu.instance,
          builder: (context, _) => Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in shown)
                _FilterChip(
                  text: _tagLabel(t),
                  accent: t.isSpoiler,
                  onTap: () => _browseBy(context, MetaFilters(tags: [t.name])),
                ),
            ],
          ),
        ),
        if (spoilers.isNotEmpty && !_showSpoilers)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: GestureDetector(
              onTap: () => setState(() => _showSpoilers = true),
              child: Text(
                context.l10n.showSpoilerTags(spoilers.length),
                style: AppText.caption.copyWith(color: AppColors.accent),
              ),
            ),
          ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: AppText.caption.copyWith(color: AppColors.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: AppText.caption.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small outlined chip beside the meta line — "4K", "HD", "18+".
///
/// No countdown chip here: the episode list already carries one, fed by the
/// tracker, and two of them on one page is one too many.
class _MetaBadge extends StatelessWidget {
  const _MetaBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.textTertiary),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: AppText.caption.copyWith(
          color: AppColors.textTertiary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// A genre or tag chip that opens a filtered browse.
///
/// Looks like [TagBadge] because it IS one — only the tap is new.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.text,
    required this.onTap,
    this.accent = false,
  });

  final String text;

  /// Null leaves the chip as plain information — see the genre chips, which
  /// are only tappable when a metadata provider is behind them.
  final VoidCallback? onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: TagBadge(
      text: text,
      color: accent ? AppColors.accent : AppColors.textSecondary,
    ),
  );
}

/// Open Search on everything matching [filters].
///
/// Only AniList and TMDB actually narrow a catalogue. MAL accepts a `genres`
/// parameter and answers with the same unfiltered list, and Simkl ignores its
/// own `genre` the same way — so on those the tap would look like it worked
/// and quietly show the wrong titles. It says so instead.
void _browseBy(BuildContext context, MetaFilters filters) {
  if (!sl<MetadataRepository>().supportsFilters) {
    final kind = browseKindFor(
      sl<ContentModeCubit>().state,
      ZModePrefs.streamKind,
    );
    final needed = (kind == ZKind.movie || kind == ZKind.tv)
        ? 'TMDB'
        : 'AniList';
    showAppToast(context, context.l10n.filtersNeedProvider(needed));
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SearchScreen(initialFilters: filters),
    ),
  );
}

/// Poster-shaped placeholders for a grid that has not arrived yet.
///
/// Shares the shimmer with the page skeleton, so a tab that fills late looks
/// like the same app rather than a different loading state.
class _CardGridSkeleton extends StatelessWidget {
  const _CardGridSkeleton();

  @override
  Widget build(BuildContext context) {
    final cell = posterGridCellWidth(context);
    final wide = posterLayout(context) == PosterCardLayout.wide;
    return _Shimmer(
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: posterGridColumns(context),
          childAspectRatio: wide ? 0.95 : 0.47,
          crossAxisSpacing: 12,
          mainAxisSpacing: 16,
        ),
        // Enough to fill the fold and no more — rows nobody can see still
        // cost a frame to lay out.
        itemCount: 9,
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bone(cell, cell * (wide ? 9 / 16 : 1.5), 12),
            const SizedBox(height: 8),
            _bone(cell * 0.75, 11),
          ],
        ),
      ),
    );
  }
}
