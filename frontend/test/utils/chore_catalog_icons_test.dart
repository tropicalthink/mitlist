import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/chore_catalog.dart';
import 'package:mitlist/widgets/icons.dart';

void main() {
  test('every chore and room the app recognises has an icon to show', () {
    final names = {
      for (final kind in ChoreCatalog.kinds) kind.icon,
      for (final room in ChoreRoom.values) ChoreCatalog.roomIcon(room),
    };
    for (final name in names) {
      expect(AppIcons.resolve(name), isNotNull, reason: name);
    }
  });
}
