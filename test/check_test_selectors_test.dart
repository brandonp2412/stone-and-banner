import 'package:flutter_test/flutter_test.dart';

import '../tool/check_test_selectors.dart';

void main() {
  test('rejects brittle direct and aliased widget finders', () {
    final errors = checkSelectors('fixture.dart', '''
void run() async {
  final finder = find.byTooltip('Save');
  await tester.tap(finder);
  await t.tap(find.text('Save'));
  await tester.tap(find.byKey(const Key('save')));
}
''');
    expect(errors, hasLength(2));
  });
  test('allows explicit exceptions and keyed scroll containers', () {
    final errors = checkSelectors('fixture.dart', '''
void run() async {
  // test-id-exception: test intentionally uses text.
  await tester.tap(find.text('Save'));
  await tester.drag(find.descendant(of: find.byKey(const Key('list')), matching: find.byType(Scrollable)), offset);
}
''');
    expect(errors, isEmpty);
  });
  test('browser test code must use stable browser harness IDs', () {
    expect(
      checkSelectors(
        'browser.dart',
        'void run() { driver.findElement(selector); }',
        browser: true,
      ),
      hasLength(1),
    );
    expect(
      checkSelectors(
        'browser.dart',
        "void run() { page.clickId('button'); }",
        browser: true,
      ),
      isEmpty,
    );
  });
}
