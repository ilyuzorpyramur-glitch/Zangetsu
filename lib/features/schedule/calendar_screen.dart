import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/zmode/catalogue_card.dart';
import '../../core/zmode/local_calendar.dart';
import '../../core/zmode/remote_catalogue.dart';
import '../../l10n/l10n.dart';
import 'schedule_screen.dart' show openCanonical;

/// Release calendar: every dated thing in the catalogue, one month at a time.
///
/// The server builds the month (anime air times, manga chapters and the start
/// dates of films, series, dramas, manga, ranobe and books) and prints the
/// labels in Russian; this screen only lays them out. It replaced the old
/// week rail that lived as a card inside Search.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, this.initialMonth, this.remote});

  /// Any day inside the month to open on. Defaults to today's month.
  final DateTime? initialMonth;

  /// Injected by tests so the grid can be rendered from a fixed month.
  final RemoteCatalogue? remote;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late final LocalCalendarService _local = LocalCalendarService();
  static final DateFormat _key = DateFormat('yyyy-MM-dd');
  static final DateFormat _monthKey = DateFormat('yyyy-MM');

  late DateTime _month;
  late DateTime _selected;
  CatalogueCalendar _calendar = CatalogueCalendar.empty;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final seed = widget.initialMonth ?? now;
    _month = DateTime(seed.year, seed.month, 1);
    _selected = (seed.year == now.year && seed.month == now.month)
        ? DateTime(now.year, now.month, now.day)
        : _month;
    _load();
  }

  Future<void> _load() async {
    final key = _monthKey.format(_month);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cal = widget.remote != null
          ? await widget.remote!.calendar(key)
          : await _local.month(key);
      if (!mounted) return;
      setState(() {
        _calendar = cal;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.l10n.calendarLoadFailed;
      });
    }
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta, 1);
    setState(() {
      _month = next;
      _selected = next;
    });
    _load();
  }

  void _today() {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month, 1);
    setState(() {
      _selected = DateTime(now.year, now.month, now.day);
      if (month != _month) {
        _month = month;
        _load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final monthLabel = DateFormat.yMMMM(locale).format(_month);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            _header(monthLabel),
            _weekdays(locale),
            _grid(locale),
            const SizedBox(height: 6),
            Expanded(child: _dayList(locale)),
          ],
        ),
      ),
    );
  }

  Widget _header(String monthLabel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
            color: AppColors.textPrimary,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          ),
          Expanded(
            child: Text(
              monthLabel,
              style: AppText.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: _today,
            child: Text(
              context.l10n.relativeToday,
              style: AppText.caption.copyWith(color: AppColors.accent),
            ),
          ),
          IconButton(
            onPressed: () => _shiftMonth(-1),
            icon: const Icon(Icons.chevron_left_rounded),
            color: AppColors.textSecondary,
          ),
          IconButton(
            onPressed: () => _shiftMonth(1),
            icon: const Icon(Icons.chevron_right_rounded),
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _weekdays(String locale) {
    // Monday-first, matching the rest of the app's Russian calendar.
    final monday = DateTime(2024, 1, 1); // a Monday
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Center(
                child: Text(
                  DateFormat.E(locale)
                      .format(monday.add(Duration(days: i)))
                      .toUpperCase(),
                  style: AppText.overline.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _grid(String locale) {
    final firstWeekday = _month.weekday; // 1 = Monday
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = firstWeekday - 1;
    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }
    final today = DateTime.now();
    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(_month.year, _month.month, day);
      final key = _key.format(date);
      final events = _calendar.eventsOn(key);
      final isToday =
          date.year == today.year &&
          date.month == today.month &&
          date.day == today.day;
      final isSelected = date == _selected;
      cells.add(
        _DayCell(
          day: day,
          isToday: isToday,
          isSelected: isSelected,
          events: events,
          onTap: () => setState(() => _selected = date),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 0.86,
        children: cells,
      ),
    );
  }

  Widget _dayList(String locale) {
    final key = _key.format(_selected);
    final events = _calendar.eventsOn(key);
    final header = DateFormat.MMMMEEEEd(locale).format(_selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  header,
                  style: AppText.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (events.isNotEmpty)
                Text(
                  '${events.length}',
                  style: AppText.caption.copyWith(color: AppColors.textSecondary),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(color: AppColors.accent),
                )
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center, style: AppText.body),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(context.l10n.cardsRefresh),
                        ),
                      ],
                    ),
                  ),
                )
              : events.isEmpty
              ? Center(
                  child: Text(
                    context.l10n.calendarEmptyDay,
                    style: AppText.caption,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: events.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) => _EventRow(event: events[i]),
                ),
        ),
      ],
    );
 }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isToday,
    required this.isSelected,
    required this.events,
    required this.onTap,
  });

  final int day;
  final bool isToday;
  final bool isSelected;
  final List<CalendarEvent> events;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dots = <Color>[];
    for (final e in events) {
      final c = kindColor(e.kind);
      if (!dots.contains(c) && dots.length < 3) dots.add(c);
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.accent.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? AppColors.accent
                : isToday
                ? AppColors.textSecondary.withValues(alpha: 0.55)
                : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$day',
              style: AppText.body.copyWith(
                color: isSelected ? AppColors.accent : AppColors.textPrimary,
                fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 6,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final c in dots)
                    Container(
                      width: 4.5,
                      height: 4.5,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final CalendarEvent event;

  @override
  Widget build(BuildContext context) {
    final cover = event.cover;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        final id = event.canonicalId;
        if (id == null) return;
        openCanonical(
          context,
          kind: event.zkind,
          id: id,
          title: event.title,
          coverUrl: cover,
        );
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 46,
                height: 64,
                child: cover == null || cover.isEmpty
                    ? ColoredBox(color: AppColors.surface2)
                    : Image.network(
                        cover,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: AppColors.surface2),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: kindColor(event.kind),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          [
                            if (event.time != null) event.time!,
                            event.label,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// One colour per tab, shared by the day dots and the event rows so a day's
/// makeup is readable at a glance.
Color kindColor(String kind) => switch (kind) {
  'anime' => AppColors.accent,
  'manga' => const Color(0xFFB07CFF),
  'ranobe' => const Color(0xFF3ED598),
  'movie' => const Color(0xFF4DA3FF),
  'tv' => const Color(0xFF37C8C3),
  'dorama' => const Color(0xFFFFA24D),
  'book' => const Color(0xFFD8B36A),
  _ => AppColors.textSecondary,
};
