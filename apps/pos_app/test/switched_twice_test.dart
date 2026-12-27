// A button that changes what a screen shows, tapped twice quickly (docs/motion.md, "What makes way for
// something else"). The first tap's picture is still coming up and the one before it still fading out when
// the second brings that one back: two of one thing, which the toolkit does not take ("Duplicate keys
// found"). Random taps on the list of checks met it.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/floor_view.dart';

import 'counter_test.dart' show pumpOrders, stop;
import 'repeat_taps_test.dart' show finish, mike, pumpHome;
import 'to_go_stages_test.dart' show evening;

void main() {
  /// Taps [what] and lets the picture come up for a twentieth of a second: it takes four times that.
  Future<void> quickly(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
  }

  testWidgets('the map and the list of checks, back and forth before either has come up', (tester) async {
    final (_, wire) = await pumpHome(tester, mike);
    final before = tester.state(find.byType(FloorView));
    for (var n = 0; n < 3; n++) {
      await quickly(tester, find.byTooltip('List of checks'));
      await quickly(tester, find.byTooltip('Floor map'));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.state(find.byType(FloorView)), same(before)); // the one map, with what was done on it
    await finish(tester, wire);
  });

  testWidgets('a kind of check nobody has, picked and put back before either has come up', (tester) async {
    await pumpOrders(tester, [evening().first]); // one to-go order, for later: nothing is cooking
    final cooking = find.byKey(const ValueKey('chip:cooking'));
    for (var n = 0; n < 2; n++) {
      await quickly(tester, cooking);
      await quickly(tester, cooking);
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Rosa · phone'), findsOneWidget); // put back: every check
    expect(find.byKey(const ValueKey('empty-chip:cooking')), findsNothing);
    await quickly(tester, cooking);
    await quickly(tester, cooking);
    await quickly(tester, cooking);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('empty-chip:cooking')), findsOneWidget); // picked: it says there is none
    expect(find.text('Rosa · phone'), findsNothing);
    await stop(tester);
  });

  test('every switcher in lib/ that fades its pictures by itself shows one of each', () {
    final twice = <String>[];
    for (final entry in Directory('lib').listSync(recursive: true)) {
      if (entry is! File || !entry.path.endsWith('.dart')) continue;
      for (final part in entry.readAsStringSync().split('AnimatedSwitcher(').skip(1)) {
        // (what a switcher says of itself stands before its child; one with a move of its own numbers them)
        final said = part.split(RegExp(r'\n\s*child: ')).first;
        if (!said.contains('transitionBuilder:') && !said.contains('layoutBuilder: oneOfEach(')) {
          twice.add(entry.path.replaceAll(r'\', '/'));
        }
      }
    }
    expect(twice, isEmpty);
  });
}
