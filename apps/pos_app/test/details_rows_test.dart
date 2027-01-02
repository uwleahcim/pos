import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// How the rest of a to-go order's details share their rows (docs/order-details.md), in the letters a device
/// draws: the language of its papers and how it leaves are one row on a phone, and an offer that comes with
/// "Phone" stands at the end of a row, so nothing that was there moves for it.
void main() {
  setUpAll(deviceLetters);

  Finder key(String name) => find.byKey(ValueKey(name));

  /// Opens the details of a new to-go order on [look], presses what [press] names, one after the other, and gives
  /// back where each of [of] stood before the first press and after the last.
  Future<(Map<String, Rect>, Map<String, Rect>)> stand(
    WidgetTester tester,
    Look look,
    List<String> press,
    List<String> of,
  ) async {
    final order = boxes.firstWhere((scene) => scene.name == 'a new to-go order');
    Map<String, Rect> places() => {
      for (final name in of)
        if (key(name).evaluate().isNotEmpty) name: tester.getRect(key(name)),
    };
    late Map<String, Rect> before, after;
    final reported = await draw(
      tester,
      Scene(
        'a new to-go order, its details open',
        order.screen,
        fill: order.fill,
        service: true,
        then: (tester) async {
          await order.then!(tester);
          for (final name in ['details-more', 'channel:counter']) {
            await tester.tap(key(name));
            await rest(tester);
          }
          before = places();
          for (final name in press) {
            await tester.tap(key(name));
            await rest(tester);
          }
          after = places();
        },
      ),
      PosTheme.light(),
      look,
    );
    expect(reported, isEmpty);
    return (before, after);
  }

  const chips = [
    'channel:counter',
    'channel:phone',
    'channel:catering',
    'locale:en',
    'locale:zh',
    'handover:pickup',
    'handover:delivery',
  ];

  testWidgets('on a phone the language and how it leaves are one row under how it came in', (tester) async {
    for (final look in [phone, const (name: 'a narrow phone', size: Size(360, 780), type: 1.0)]) {
      final (at, _) = await stand(tester, look, const [], chips);
      expect(at.keys, chips, reason: look.name);
      expect(at['channel:catering']!.top, at['channel:counter']!.top, reason: look.name);
      final second = at['locale:en']!;
      expect(second.top, greaterThanOrEqualTo(at['channel:counter']!.bottom), reason: look.name);
      for (final name in ['locale:zh', 'handover:pickup', 'handover:delivery']) {
        expect(at[name]!.top, second.top, reason: '$name on ${look.name}');
      }
      // two groups, not one of four: more room between them than between the buttons of either
      expect(
        at['handover:pickup']!.left - at['locale:zh']!.right,
        greaterThan(at['locale:zh']!.left - second.right),
        reason: look.name,
      );
    }
  });

  /// That each of [now] stands where it stood, a lit button's bolder word aside.
  void still(Map<String, Rect> now, Map<String, Rect> then, {double down = 0, required String on}) {
    expect(now.keys, then.keys, reason: on);
    for (final name in now.keys) {
      expect(now[name]!.top - then[name]!.top, moreOrLessEquals(down, epsilon: 0.1), reason: '$name on $on');
      expect(now[name]!.left, moreOrLessEquals(then[name]!.left, epsilon: 2), reason: '$name on $on');
    }
  }

  testWidgets('a call offers a table at the end of a row, and nothing moves for it', (tester) async {
    for (final look in [phone, tabletUp, tabletSide, macWide]) {
      final (before, after) = await stand(tester, look, ['channel:phone'], [...chips, 'takeout-book']);
      expect(before.keys, chips, reason: look.name);
      expect(after.keys, [...chips, 'takeout-book'], reason: look.name);
      final table = after.remove('takeout-book')!;
      still(after, before, on: look.name);
      expect(
        after.values.any((chip) => table.center.dy > chip.top && table.center.dy < chip.bottom),
        isTrue,
        reason: 'a row of its own on ${look.name}',
      );
    }
  });

  testWidgets('Delivery opens its address right under the row', (tester) async {
    for (final look in [phone, tabletSide]) {
      final (before, after) = await stand(tester, look, ['handover:delivery'], [...chips, 'delivery-fields']);
      final fields = after.remove('delivery-fields')!, picked = after['handover:delivery']!;
      // (the line "Delivery · no address yet" comes over them all, as whoever tapped Delivery asked for)
      still(after, before, down: picked.top - before['handover:delivery']!.top, on: look.name);
      expect(fields.top, greaterThanOrEqualTo(picked.bottom), reason: look.name);
      expect(fields.top - picked.bottom, lessThanOrEqualTo(12), reason: look.name);
    }
  });
}
