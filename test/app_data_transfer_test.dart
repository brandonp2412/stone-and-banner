import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stone_and_banner/app_data_transfer.dart';

void main() {
  test(
    'round-trips every preference type and replaces existing data',
    () async {
      SharedPreferences.setMockInitialValues({
        'a': 'text',
        'b': true,
        'c': 3,
        'd': 2.5,
        'e': ['x', 'y'],
      });
      final source = await SharedPreferences.getInstance();
      final raw = AppDataTransfer.export(source);

      SharedPreferences.setMockInitialValues({'stale': 'gone'});
      final target = await SharedPreferences.getInstance();
      expect(await AppDataTransfer.import(target, raw), 5);
      expect(target.containsKey('stale'), isFalse);
      expect(target.getString('a'), 'text');
      expect(target.getBool('b'), isTrue);
      expect(target.getInt('c'), 3);
      expect(target.getDouble('d'), 2.5);
      expect(target.getStringList('e'), ['x', 'y']);
    },
  );

  test('rejects invalid files without touching data', () async {
    SharedPreferences.setMockInitialValues({'keep': 'me'});
    final prefs = await SharedPreferences.getInstance();
    for (final bad in ['nope', '{"format":"x"}', '[]']) {
      await expectLater(
        AppDataTransfer.import(prefs, bad),
        throwsFormatException,
      );
    }
    expect(prefs.getString('keep'), 'me');
  });
}
