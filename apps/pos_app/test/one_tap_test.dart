import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/one_tap.dart';
import 'package:pos_app/screens/theme.dart';

import 'bag_test.dart' as bags show answered, forks, rolls, toGo;
import 'close_check_test.dart' as closing show closeButton, rules;
import 'comp_test.dart' as comps show rules;
import 'every_box.dart';
import 'every_look.dart';
import 'hub.dart';
import 'lot_test.dart' as lots show check, dropOn, pickUp;
import 'voids_test.dart' as voids show rules;

/// A button whose box has to ask the hub something first, pressed again before the box is up
/// (docs/a-second-tap.md): on slow Wi-Fi nothing shows for a moment, whoever saw nothing happen pressed again, and
/// the box came up twice, one over the other. What each of them asked for was then done twice.
///
/// And the moment itself is short (docs/taps-do-not-wait.md): what this device read before is what the box is drawn
/// with where the hub takes its time.
class Boxes extends NavigatorObserver {
  int up = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) up++;
  }
}

/// A moment, drawn as a screen draws it: a picture every 10 ms.
Future<void> wait(WidgetTester tester, int ms) async {
  for (var gone = 0; gone < ms; gone += 10) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// A button whose box asks the hub something first.
class Press {
  const Press(
    this.name, {
    required this.on,
    required this.asks,
    required this.by,
    this.also,
    this.says,
    this.keeps = true,
  });

  final String name;

  /// The scene or the box it is on (`every_look.dart`, `every_box.dart`), and what the hub has there besides.
  final String on;
  final void Function(Hub hub)? also;

  /// What it asks, and the answer where the pretend hub has none.
  final Set<String> asks;
  final String? says;

  final Future<void> Function(WidgetTester tester) by;

  /// Whether this device keeps the answer for the next time.
  final bool keeps;
}

Future<void> _tap(WidgetTester tester, Finder at) async {
  await tester.ensureVisible(at);
  await tester.pump();
  await tester.tap(at);
}

Finder _named(String key) => find.byKey(ValueKey(key));

/// The first dish of the check that the kitchen has, and the first of all.
const _sent = 'bin-L4', _first = 'price-L1';

final presses = <Press>[
  Press(
    'Discount',
    on: 'a check',
    asks: const {'/pricing/rules', '/orders/o1/points'},
    by: (tester) => tester.tap(find.text('Discount')),
  ),
  Press(
    'a dish the kitchen has, taken off',
    on: 'a check',
    also: (hub) => hub.voids = voids.rules,
    asks: const {'/settings/voids'},
    by: (tester) => _tap(tester, _named(_sent)),
  ),
  Press(
    'a comp, from the price of a dish',
    on: 'a check',
    asks: const {'/pricing/rules'},
    by: (tester) => tester.longPress(_named(_first)),
  ),
  Press(
    'another printer for the bill',
    on: 'a check',
    asks: const {'/settings/bill'},
    by: (tester) => tester.longPress(_named('bill')),
  ),
  Press(
    'Reopen, on a closed check',
    on: 'a check',
    also: (hub) => hub
      ..voids = voids.rules
      ..orders.first['status'] = 'closed',
    asks: const {'/settings/voids'},
    by: (tester) => tester.tap(find.text('Reopen')),
  ),
  Press(
    'Close, on a check with money owed',
    on: 'a check',
    also: (hub) => hub.voids = closing.rules,
    asks: const {'/settings/voids'},
    by: (tester) => tester.tap(closing.closeButton()),
  ),
  Press(
    'the gratuity of a big party, taken off',
    on: 'a check',
    also: (hub) => hub.check = {
      ...hub.check!,
      'charges': [
        {
          'charge_id': 'auto_gratuity',
          'name': 'Gratuity (18%)',
          'kind': 'percent',
          'value': '18',
          'amount': '18.00',
          'automatic': true,
        },
      ],
    },
    asks: const {'/pricing/rules'},
    by: (tester) => _tap(tester, _named('charge-auto_gratuity')),
  ),
  Press(
    'the table a reservation holds',
    on: 'a table booked',
    asks: const {'/floor'},
    by: (tester) => _tap(tester, _named('booking-table')),
  ),
  Press(
    'a shift written in',
    on: 'the time clock',
    asks: const {'/staff'},
    by: (tester) => _tap(tester, _named('shift-add')),
  ),
  Press(
    "the menu's history",
    on: 'the menu editor',
    asks: const {'/admin/menu/history'},
    keeps: false, // (it is asked for to see what is new in it)
    by: (tester) => tester.tap(find.byTooltip('History')),
  ),
];

/// The screen [press] is on, with a hub 10 ms away: what the hub answers, and the boxes that came up since.
Future<(Near, Boxes)> show(WidgetTester tester, Press press) async {
  final scene = [...scenes, ...boxes].firstWhere((one) => one.name == press.on);
  final near = Near();
  final t = await terminal(tester, near: near);
  scene.fill?.call(t.hub);
  press.also?.call(t.hub);
  for (final path in press.asks) {
    if (press.says case final says?) near.says[path] = http.Response(says, 200);
  }
  final seen = Boxes();
  await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), navigatorObservers: [seen], home: scene.screen(t)));
  await rest(tester);
  await scene.then?.call(tester);
  await rest(tester);
  seen.up = 0;
  return (near, seen);
}

/// From now on [asks] take nearly as long to answer as a call may.
void slow(Near near, Set<String> asks) => near.took = (path) => Duration(milliseconds: asks.contains(path) ? 1900 : 10);

/// [press], and once more before the hub has answered.
Future<void> twice(WidgetTester tester, Future<void> Function() press) async {
  await press();
  await wait(tester, 400);
  await press();
  await wait(tester, 3000);
}

void main() {
  group('one thing at a time', () {
    test('what is being seen to is not begun again, and is once it is done', () async {
      final once = OneTap();
      var begun = 0;
      final first = Future<void>.delayed(const Duration(milliseconds: 1));
      Future<int> does() async {
        begun++;
        await first;
        return begun;
      }

      final one = once('it', does), two = once('it', does);
      expect(await two, isNull);
      expect(await one, 1);
      expect(begun, 1);
      expect(await once('it', does), 2);
    });

    test('something else is begun meanwhile', () async {
      final once = OneTap();
      final one = once('one', () async => 'a'), two = once('two', () async => 'b');
      expect(await one, 'a');
      expect(await two, 'b');
    });

    test('what went wrong may be tried again', () async {
      final once = OneTap();
      var tries = 0;
      Future<int> does() async => ++tries == 1 ? throw StateError('no') : tries;
      await expectLater(once('it', does), throwsStateError);
      expect(await once('it', does), 2);
    });
  });

  group('one box, however often the button is pressed while the hub is asked:', () {
    for (final press in presses) {
      testWidgets(press.name, (tester) async {
        final (near, seen) = await show(tester, press);
        slow(near, press.asks);
        await twice(tester, () => press.by(tester));
        expect(seen.up, 1);
        await stop(tester);
      });
    }

    for (final (over, asks) in const [('comp', '/pricing/rules'), ('void', '/settings/voids')]) {
      testWidgets('dishes in hand, let go over "$over"', (tester) async {
        final near = Near();
        final t = await terminal(tester, near: near);
        t.hub
          ..voids = voids.rules
          ..rules = comps.rules
          ..check = lots.check
          ..orders.add(table('o1', {'L2': line('Peking Duck', fired: true), 'L3': line('Hot tea', fired: true)}));
        final seen = Boxes();
        await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), navigatorObservers: [seen], home: theCheck(t)));
        await wait(tester, 1000);
        slow(near, {asks});
        seen.up = 0;
        for (var n = 0; n < 2; n++) {
          final (gesture, from) = await lots.pickUp(tester, 'Hot tea');
          await lots.dropOn(tester, gesture, from, over);
          expect(seen.up, 0, reason: 'the hub has not answered yet');
        }
        await wait(tester, 2200);
        expect(seen.up, 1);
        await stop(tester);
      });
    }
  });

  group('nothing opens, and nothing goes wrong, where the screen was left while the hub is asked:', () {
    for (final press in presses) {
      testWidgets(press.name, (tester) async {
        final (near, seen) = await show(tester, press);
        slow(near, press.asks);
        await press.by(tester);
        await wait(tester, 400);
        tester.state<NavigatorState>(find.byType(Navigator)).popUntil((route) => route.isFirst); // (on a box too)
        await tester.pumpWidget(
          MaterialApp(theme: PosTheme.light(), navigatorObservers: [seen], home: const Text('Somewhere else')),
        );
        await wait(tester, 3000);
        expect(find.text('Somewhere else'), findsOneWidget);
        expect(seen.up, 0);
      });
    }
  });

  group('a box this device had before is up at once, however slow the hub is:', () {
    for (final press in presses.where((press) => press.keeps)) {
      testWidgets(press.name, (tester) async {
        final (near, seen) = await show(tester, press);
        await press.by(tester);
        await wait(tester, 600);
        expect(seen.up, 1);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await wait(tester, 600);
        slow(near, press.asks);
        near.asked.clear();
        await press.by(tester);
        await wait(tester, 200);
        expect(seen.up, 2);
        expect(near.asked.toSet(), containsAll(press.asks), reason: 'and the hub is asked for the next time');
        await wait(tester, 2200);
        expect(seen.up, 2, reason: 'its answer opens no other');
        await stop(tester);
      });
    }

    testWidgets('and an answer that comes in time is the one it is drawn with', (tester) async {
      final press = presses.firstWhere((press) => press.name == 'the table a reservation holds');
      final (near, seen) = await show(tester, press);
      await press.by(tester);
      await wait(tester, 600);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await wait(tester, 600);
      final floor = near.hub.floor ?? fixture('floor'), tables = floor['tables'] as List;
      near.hub.floor = {
        ...floor,
        'tables': [
          {...tables.first as Map<String, dynamic>, 'label': 'A0'},
          ...tables.skip(1),
        ],
      };
      near.took = (_) => const Duration(milliseconds: 120);
      await press.by(tester);
      await wait(tester, 600);
      expect(seen.up, 2);
      expect(find.text('A0'), findsOneWidget);
      await stop(tester);
    });
  });

  group('a to-go order', () {
    /// Linda's order on a hub that has not said yet what goes in the bag, over the page it goes back to.
    Future<(Terminal, Boxes)> linda(
      WidgetTester tester, {
      bool paid = true,
      bool asks = true,
      Map<String, dynamic>? answer,
    }) async {
      final near = Near();
      final t = await terminal(tester, near: near);
      t.hub
        ..bag = {...Hub.standardBag, 'enabled': asks}
        ..check = bags.rolls(paid: paid)
        ..orders.add(bags.toGo(paid: paid, bag: answer));
      final seen = Boxes();
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          navigatorObservers: [seen],
          home: const Scaffold(body: Center(child: Text('next customer'))),
        ),
      );
      slow(near, const {'/settings/bag'});
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute<void>(builder: (_) => theCheck(t))).ignore();
      await wait(tester, 1000);
      seen.up = 0;
      return (t, seen);
    }

    testWidgets('that is sent twice goes to the kitchen once, and one screen is closed', (tester) async {
      final (t, seen) = await linda(tester, asks: false);
      await twice(tester, () => tester.tap(find.widgetWithText(TextButton, 'Send')));
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['fire']);
      expect(find.text('next customer'), findsOneWidget, reason: 'the page it goes back to is still there');
      expect(seen.up, 0);
      await stop(tester);
    });

    testWidgets('that is sent twice is asked about once', (tester) async {
      final (_, seen) = await linda(tester);
      await twice(tester, () => tester.tap(find.widgetWithText(TextButton, 'Send')));
      expect(seen.up, 1);
      await stop(tester);
    });

    testWidgets('that is paid and sent is paid once, however often the button is pressed', (tester) async {
      final (_, seen) = await linda(tester, paid: false, asks: false);
      await twice(tester, () => tester.tap(find.widgetWithText(TextButton, 'Pay & send')));
      expect(seen.up, 1);
      await stop(tester);
    });

    testWidgets('has what goes in its bag changed in one box', (tester) async {
      final (_, seen) = await linda(tester, answer: bags.answered(const [bags.forks]));
      await twice(tester, () => tester.tap(find.byKey(const ValueKey('bag-row'))));
      expect(seen.up, 1);
      await stop(tester);
    });
  });
}
