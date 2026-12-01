/// Which book cards can also be listened to, and under which audiobook id.
///
/// The catalogue answers a book's detail with an `audio` block when «Книга в
/// ухе» has the same work (or with the audiobook card itself). Neither is a
/// field of [MediaDetail] — a video-shaped model — so the answer is parked
/// here by [RemoteCatalogue.detail] for the detail screen to pick up. Nothing
/// is persisted: it is per-process, per-session state that the next detail
/// call refreshes.
class BookAudio {
  BookAudio._();

  static final Map<String, ({int titleId, List<String> narrators, int? seconds})>
      _byBook = {};

  static void put(
    String bookId, {
    required int titleId,
    List<String> narrators = const [],
    int? seconds,
  }) {
    _byBook[bookId] = (titleId: titleId, narrators: narrators, seconds: seconds);
  }

  static ({int titleId, List<String> narrators, int? seconds})? get(
    String bookId,
  ) => _byBook[bookId];

  static void clear() => _byBook.clear();
}
