import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/metadata/people_service.dart';

/// The badge under a person's name. The author Kasumi Yasuda's page said
/// «Сэйю» because every Japanese profile was labelled a voice actor.
void main() {
  test('роль приходит с сервера', () {
    expect(
      personRoleLabel({'role': 'Мангака', 'language': 'Japanese'}),
      'Мангака',
    );
    expect(personRoleLabel({'role': 'Сэйю'}), 'Сэйю');
    expect(personRoleLabel({'role': 'Автор'}), 'Автор');
  });

  test('старый сервер без поля role', () {
    expect(personRoleLabel({'language': 'Japanese'}), 'Сэйю');
    expect(personRoleLabel({'language': 'English'}), 'Создатель');
    expect(personRoleLabel({'role': '  ', 'language': 'English'}), 'Создатель');
    expect(personRoleLabel(const {}), 'Создатель');
  });
}
