import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/features/player/player_controls_config.dart';

void main() {
  test('a saved bar gains separate dubbing and subtitles buttons', () {
    const saved = PlayerControlsConfig(
      top: ['cast', 'info'],
      left: ['speed', 'tracks', 'more'],
      right: ['episodes', 'rotate', 'fit'],
    );
    final migrated = PlayerControlsConfig.withDubbing(saved);
    expect(migrated.top, saved.top);
    expect(migrated.left, contains('dubs'));
    expect(migrated.left, contains('subs'));
    expect(migrated.left, contains('quality'));
    // The three everyday choices lead the row.
    expect(migrated.left.take(3), ['quality', 'dubs', 'subs']);
    expect(migrated.right, saved.right);
  });

  test('the old sources id becomes the dubbing button, not a second one', () {
    const saved = PlayerControlsConfig(top: [], left: ['sources'], right: []);
    final migrated = PlayerControlsConfig.withDubbing(saved);
    expect(migrated.left.contains('sources'), isFalse);
    expect(migrated.left.where((id) => id == 'dubs'), hasLength(1));
  });

  test('running the migration twice changes nothing', () {
    const saved = PlayerControlsConfig(
      top: ['cast'],
      left: ['quality', 'dubs', 'subs', 'tracks', 'speed', 'more'],
      right: ['episodes'],
    );
    final once = PlayerControlsConfig.withDubbing(saved);
    final twice = PlayerControlsConfig.withDubbing(once);
    expect(twice.left, once.left);
    expect(twice.top, once.top);
    expect(twice.right, once.right);
  });
}
