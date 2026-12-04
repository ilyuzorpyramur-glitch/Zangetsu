import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/zmode/local_cards.dart';

void main() {
  group('LocalCardsService.interleave', () {
    test('round-robins the pools instead of appending them', () {
      final out = LocalCardsService.interleave([
        ['a1', 'a2', 'a3'],
        ['m1', 'm2'],
        ['t1'],
      ]);
      expect(out, ['a1', 'm1', 't1', 'a2', 'm2', 'a3']);
    });

    test('returns at once for the real shape (two full pools, one empty)', () {
      // The regression: [0, 59, 59] used to loop forever, because the old
      // `while (lists.any((l) => l.isNotEmpty))` never saw an empty list.
      // A test that only asserts the result also proves the call returns; a
      // hang fails it on the test timeout.
      final movies = [for (var i = 0; i < 59; i++) 'm$i'];
      final tv = [for (var i = 0; i < 59; i++) 't$i'];
      final out = LocalCardsService.interleave<String>([const [], movies, tv]);
      expect(out, hasLength(118));
      expect(out.first, 'm0');
      expect(out[1], 't0');
      expect(out.last, anyOf('m58', 't58'));
    });

    test('empty input is an empty deck, not a loop', () {
      expect(LocalCardsService.interleave<String>(const []), isEmpty);
      expect(
        LocalCardsService.interleave<String>(const [<String>[], <String>[]]),
        isEmpty,
      );
    });
  });
}
