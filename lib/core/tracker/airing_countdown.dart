/// How long until [at]: `2d 3h` compact, or `2 days 3 hours` when [long].
///
/// Shared so the detail screen and the tracker sheet can't drift into two
/// different ways of saying the same thing. Compact stays the default because
/// the sheet's row is narrow — only the detail line, which has a whole row to
/// itself, asks for the written-out form.
///
/// Russian gets its own plural forms: "6 days 22 hours" leaking into a Russian
/// UI was exactly the "crooked" line on the episodes tab.
///
/// Coarse on purpose: the airing time is only accurate to the minute, so a
/// seconds countdown would tick smoothly and still be a minute out.
String airsIn(DateTime at, {bool long = false, String language = 'en'}) {
  final d = at.difference(DateTime.now());
  // Already aired but the tracker hasn't rolled over to the next episode yet,
  // which it does a little after broadcast.
  if (d.isNegative) return language == 'ru' ? 'сейчас' : 'now';
  final days = d.inDays;
  final hours = d.inHours % 24;
  final mins = d.inMinutes % 60;
  if (language == 'ru') return _airsInRu(days, hours, mins, long: long);
  if (!long) {
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }
  if (days > 0) return '${_plural(days, 'day')} ${_plural(hours, 'hour')}';
  if (hours > 0) return '${_plural(hours, 'hour')} ${_plural(mins, 'minute')}';
  return _plural(mins, 'minute');
}

/// `6 дней 22 часа` / `6 д 22 ч` — correct Russian plural endings.
String _airsInRu(int days, int hours, int mins, {required bool long}) {
  String adj(int n, String one, String few, String many) {
    final mod10 = n % 10, mod100 = n % 100;
    if (mod10 == 1 && mod100 != 11) return '$n $one';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$n $few';
    }
    return '$n $many';
  }

  if (!long) {
    if (days > 0) return '${adj(days, 'д', 'д', 'д')} '
        '${adj(hours, 'ч', 'ч', 'ч')}';
    if (hours > 0) return '${adj(hours, 'ч', 'ч', 'ч')} '
        '${adj(mins, 'м', 'м', 'м')}';
    return '${adj(mins, 'м', 'м', 'м')}';
  }
  if (days > 0) {
    return '${adj(days, 'день', 'дня', 'дней')} '
        '${adj(hours, 'час', 'часа', 'часов')}';
  }
  if (hours > 0) {
    return '${adj(hours, 'час', 'часа', 'часов')} '
        '${adj(mins, 'минута', 'минуты', 'минут')}';
  }
  return adj(mins, 'минута', 'минуты', 'минут');
}

String _plural(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
