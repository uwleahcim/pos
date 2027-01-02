import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'kitchen_screen_test.dart' show ago, away, button, dish, marks, pumpScreen, standing, ticket;
import 'location_rows.dart';

/// Ready by itself (docs/kitchen-screens.md): where the location has the kitchen mark to-go orders Ready, the
/// last mark on a to-go order at the takeout station's screen, or the pass sending it out, marks the order
/// Ready as a tap on Ready at a POS screen does. The hub does it; the app has the switch under Location, and
/// a ticket's button says when the tap marks the order Ready, since that texts the customer.

/// A phone order whose bag the packer has to pack, a second order rung in two sends, and a table.
List<Map<String, dynamic>> bags() => [
  ticket(
    'o1',
    9,
    [
      dish('a', 'General Tso Chicken', stations: ['wok', 'takeout']),
      dish('b', 'Egg Roll', qty: 2, stations: ['fryer', 'takeout']),
    ],
    orderNo: 14,
    customer: 'Linda',
    channel: 'phone',
  ),
  ticket(
    'o2',
    6,
    [
      dish('a', 'Beef Lo Mein', stations: ['wok', 'takeout']),
    ],
    orderNo: 15,
    customer: 'Sam',
    channel: 'counter',
  ),
  ticket(
    'o2',
    2,
    [
      dish('b', 'Crab Rangoon', stations: ['fryer', 'takeout']),
    ],
    orderNo: 15,
    customer: 'Sam',
    channel: 'counter',
  ),
  ticket('o3', 4, [dish('a', 'Kung Pao Shrimp')], table: '12', server: 'Amy', guests: 2),
];

/// What the one large button of each ticket still to make reads, in the order the tickets stand.
List<String> buttons(WidgetTester tester) => [
  for (final found in find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-done:')).evaluate())
    tester.widget<Text>(find.descendant(of: find.byWidget(found.widget), matching: find.bySubtype<Text>())).data!,
];

Future<Terminal> pumpBags(
  WidgetTester tester, {
  List<String> stations = const ['takeout'],
  bool pass = false,
  bool? marksReady = true,
  Size? size,
}) async {
  final t = await pumpScreen(tester, stations: stations, pass: pass, kitchen: [], size: size);
  t.hub.kitchenMinutes = {'warn': 10, 'late': 20, 'marks_ready': ?marksReady};
  t.hub.kitchen = bags();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
  return t;
}

void main() {
  group('what the hub says', () {
    test('a ticket reads whether finishing it marks the order Ready', () {
      Map<String, dynamic> said(Object? readies) => {
        ...ticket('o1', 3, [dish('a', 'Egg Roll'), dish('b', 'Lo Mein')], orderNo: 14, customer: 'Linda'),
        'id': 'o1:${ago(3)}',
        'readies': ?readies,
      };
      expect(KitchenTicket.fromJson(said(true)).readies, isTrue);
      expect(KitchenTicket.fromJson(said(null)).readies, isFalse); // a hub older than the switch
      expect(KitchenTicket.fromJson(said(false)).readies, isFalse);
      expect(KitchenTicket.fromJson(said('yes')).readies, isFalse);
      // a dish this screen just marked is laid over the hub's picture: the ticket still says it
      final board = KitchenBoard.fromJson({
        'stations': [
          {'code': 'wok', 'name': 'Wok'},
        ],
        'tickets': [said(true)],
        'recent': const <Object>[],
      });
      final laid = board.withLocal(
        (orderId) => [
          {
            'kind': 'done',
            'hlc': '${ago(0)}-0000-k1',
            'data': {
              'station': 'wok',
              'line_ids': ['a'],
            },
          },
        ],
        nowMs: ago(0),
      );
      expect(laid.tickets.single.lines.first.done, isTrue);
      expect(laid.tickets.single.readies, isTrue);
    });

    test('the setting reads the switch, and sends it only where the hub has one', () {
      final on = KitchenMinutes.fromJson({'warn': 8, 'late': 15, 'marks_ready': true});
      expect((on.warn, on.late, on.marksReady), (8, 15, true));
      expect(on.toJson(), {'warn': 8, 'late': 15, 'marks_ready': true});
      expect(on.readyWords, ' The kitchen marks to-go orders Ready.');
      final off = KitchenMinutes.fromJson({'warn': 8, 'late': 15, 'marks_ready': false});
      expect(off.marksReady, isFalse);
      expect(off.toJson(), {'warn': 8, 'late': 15, 'marks_ready': false});
      expect(off.readyWords, '');
      // a hub older than the switch, and one that answers something that is no yes or no
      for (final said in [
        {'warn': 8, 'late': 15},
        {'warn': 8, 'late': 15, 'marks_ready': 'on'},
        {'warn': 8, 'late': 15, 'marks_ready': 1},
      ]) {
        final older = KitchenMinutes.fromJson(said);
        expect(older.marksReady, isNull);
        expect(older.toJson(), {'warn': 8, 'late': 15});
        expect(older.readyWords, '');
      }
      expect(const KitchenMinutes().marksReady, isNull);
    });
  });

  group('the ticket says what its button does', () {
    testWidgets('at the takeout station, the ticket whose last marks finish the order', (tester) async {
      await pumpBags(tester);
      // Linda's one ticket finishes her order; neither of Sam's two does by itself; a table's is no bag
      expect(standing(tester), ['o1', 'o2', 'o2']);
      expect(buttons(tester), ['Done · Ready', 'Done', 'Done']);
      await away(tester);
    });

    testWidgets('a cook\'s screen says Done, whatever the location has', (tester) async {
      await pumpBags(tester, stations: const ['wok']);
      expect(standing(tester), ['o1', 'o2', 'o3']);
      expect(buttons(tester), ['Done', 'Done', 'Done']);
      await away(tester);
    });

    testWidgets('at the pass, beside Sent out', (tester) async {
      // (a pass that watches every station: the table's ticket stands there too, and never says it)
      await pumpBags(tester, stations: const [], pass: true);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o2']);
      expect(buttons(tester), ['Sent out · Ready', 'Sent out', 'Sent out', 'Sent out']);
      await away(tester);
    });

    testWidgets('nothing says it while the location has the staff tap Ready, or on an older hub', (tester) async {
      await pumpBags(tester, marksReady: false);
      expect(buttons(tester), ['Done', 'Done', 'Done']);
      await away(tester);
      await pumpBags(tester, marksReady: null);
      expect(buttons(tester), ['Done', 'Done', 'Done']);
      await away(tester);
    });

    testWidgets('the last of two tickets says it once the first is done', (tester) async {
      final t = await pumpBags(tester);
      final first = find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-done:o2:${ago(6)}'));
      final size = tester.getSize(first);
      await tester.tap(first);
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o2 takeout a made']);
      expect(t.hub.kitchenReadied, isEmpty); // the rangoon is still to pack
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(standing(tester), ['o1', 'o2']);
      expect(buttons(tester), ['Done · Ready', 'Done · Ready']);
      // the button is the size it was, whichever it reads: nothing on the ticket moved for the words
      final last = find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-done:o2:${ago(2)}'));
      expect(tester.getSize(last), size);
      await away(tester);
    });

    testWidgets('on a phone every word of the button is drawn, smaller if it must be', (tester) async {
      await pumpBags(tester, stations: const [], pass: true, size: const Size(360, 780));
      addTearDown(tester.view.resetPhysicalSize);
      final ready = button('done', 'o1');
      final words = find.descendant(of: ready, matching: find.text('Sent out · Ready'));
      expect(words, findsOneWidget);
      // laid out whole on its one line (a test's letters are wider than a device's)...
      final drawn = tester.renderObject<RenderParagraph>(words);
      expect(drawn.didExceedMaxLines, isFalse);
      expect(drawn.size.width, moreOrLessEquals(drawn.getMaxIntrinsicWidth(double.infinity), epsilon: 1));
      // ...and shown inside the button, which is as tall as every ticket's
      final box = tester.getRect(find.ancestor(of: words, matching: find.byType(FittedBox)).first);
      final room = tester.getRect(ready);
      expect(box.left, greaterThanOrEqualTo(room.left));
      expect(box.right, lessThanOrEqualTo(room.right));
      expect(room.height, tester.getSize(button('done', 'o3')).height);
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  });

  group('the tap', () {
    testWidgets('Done on the ticket that finishes the order: the hub marks it Ready and it is gone', (tester) async {
      final t = await pumpBags(tester);
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 takeout a,b made']);
      expect(t.hub.kitchenReadied, ['o1']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(standing(tester), ['o2', 'o2']);
      // it is the counter's now: not among the last ones finished, to be brought back
      expect(find.byKey(const ValueKey('kitchen-recall')), findsNothing);
      expect(t.outbox.localOps('o1'), isEmpty);
      await away(tester);
    });

    testWidgets('a dish at a time marks it with the last dish', (tester) async {
      final t = await pumpBags(tester);
      final chicken = find.byWidgetPredicate((w) => RegExp(r'kitchen-line:o1:\d+:a:0\b').hasMatch('${w.key}'));
      final rolls = find.byWidgetPredicate((w) => RegExp(r'kitchen-line:o1:\d+:b:1\b').hasMatch('${w.key}'));
      await tester.tap(chicken);
      await tester.pump();
      await tester.pump();
      expect(t.hub.kitchenReadied, isEmpty);
      expect(buttons(tester).first, 'Done · Ready'); // the rest of it still does
      await tester.tap(rolls);
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 takeout a made', 'o1 takeout b made']);
      expect(t.hub.kitchenReadied, ['o1']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await away(tester);
    });

    testWidgets('the pass sending it out marks it too', (tester) async {
      final t = await pumpBags(tester, pass: true);
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 *pass a,b made']);
      expect(t.hub.kitchenReadied, ['o1']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await away(tester);
    });

    testWidgets('with the switch off a finished bag stays among the last ones, as before', (tester) async {
      final t = await pumpBags(tester, marksReady: false);
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 takeout a,b made']);
      expect(t.hub.kitchenReadied, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('kitchen-recall')), findsOneWidget);
      await away(tester);
    });
  });

  group('the switch under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {Map<String, dynamic>? kept}) async {
      final t = await terminal(tester);
      if (kept != null) t.hub.kitchenMinutes = kept;
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'kitchen-screens');
      return t;
    }

    String rowWords(WidgetTester tester) =>
        ((tester.widget<ListTile>(find.byKey(const ValueKey('kitchen-screens'))).subtitle!) as Text).data!;

    const marksReady = ValueKey('kitchen-marks-ready');
    SwitchListTile theSwitch(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(marksReady));

    testWidgets('it is off to start, and a manager turns it on', (tester) async {
      final t = await pumpLocation(tester);
      expect(
        rowWords(tester),
        'Amber after 10 min, red after 20 min. A device becomes a station\'s screen in its own Settings.',
      );
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      expect(theSwitch(tester).value, isFalse);
      expect((theSwitch(tester).title! as Text).data, 'The kitchen marks to-go orders Ready');
      expect(
        (theSwitch(tester).subtitle! as Text).data,
        'The staff tap Ready on a to-go order: a mark on a kitchen screen marks no order Ready and texts no '
        'customer',
      );
      final off = tester.getSize(find.byType(AlertDialog));
      await tester.tap(find.byKey(marksReady));
      await tester.pumpAndSettle();
      expect(theSwitch(tester).value, isTrue);
      expect(
        (theSwitch(tester).subtitle! as Text).data,
        'A to-go order is marked Ready when its last dish is marked at the takeout station, or sent out at '
        'the pass: the customer gets the ready text',
      );
      // the words of on and off take about the same room: the box, and Save in it, stay where they were
      expect((tester.getSize(find.byType(AlertDialog)).height - off.height).abs(), lessThanOrEqualTo(24));
      expect(t.hub.kitchenMinutesAuth, isNull); // nothing is saved until Save
      expect(t.hub.kitchenMinutes['marks_ready'], isFalse);
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(t.hub.kitchenMinutesAuth, 'Bearer tok-admin');
      expect(t.hub.kitchenMinutes, {'warn': 10, 'late': 20, 'marks_ready': true});
      expect(find.text('Kitchen screens saved'), findsOneWidget);
      expect(
        rowWords(tester),
        'Amber after 10 min, red after 20 min. The kitchen marks to-go orders Ready. A device becomes a '
        'station\'s screen in its own Settings.',
      );
    });

    testWidgets('it opens as the hub has it, and turning it off is saved with the minutes', (tester) async {
      final t = await pumpLocation(tester, kept: {'warn': 8, 'late': 15, 'marks_ready': true});
      expect(rowWords(tester), contains('The kitchen marks to-go orders Ready.'));
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      expect(theSwitch(tester).value, isTrue);
      await tester.tap(find.byKey(marksReady));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('kitchen-late')), '18');
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(t.hub.kitchenMinutes, {'warn': 8, 'late': 18, 'marks_ready': false});
      expect(rowWords(tester), startsWith('Amber after 8 min, red after 18 min. A device'));
    });

    testWidgets('Cancel leaves it as it was', (tester) async {
      final t = await pumpLocation(tester);
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(marksReady));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.kitchenMinutes['marks_ready'], isFalse);
      expect(t.hub.kitchenMinutesAuth, isNull);
      expect(rowWords(tester), isNot(contains('marks to-go orders')));
    });

    testWidgets('a hub older than the switch offers none, and is sent the minutes alone', (tester) async {
      final t = await pumpLocation(tester, kept: {'warn': 10, 'late': 20});
      expect(rowWords(tester), isNot(contains('marks to-go orders')));
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      expect(find.byKey(marksReady), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('kitchen-warn')), '8');
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(t.hub.kitchenMinutes, {'warn': 8, 'late': 20});
    });

    testWidgets('a hub that refuses the save leaves the switch as it was tapped, with the hub\'s words', (
      tester,
    ) async {
      final t = await pumpLocation(tester);
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(marksReady));
      await tester.pumpAndSettle();
      t.hub.refuseKitchenMinutes = 'this hub only reads';
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(find.text('this hub only reads'), findsOneWidget);
      expect(theSwitch(tester).value, isTrue);
      expect(theSwitch(tester).onChanged, isNotNull); // and can be tapped again
      expect(t.hub.kitchenMinutes['marks_ready'], isFalse);
    });

    test('the search under Location finds it by what it does', () {
      final found = [
        for (final entry in locationSettings)
          if (entry.title == 'The kitchen marks to-go orders Ready') entry,
      ];
      expect(found, hasLength(1));
      expect(found.single.row, 'kitchen-screens');
      expect('${found.single.spot}', 'Spot.key(kitchen-marks-ready)');
      for (final typed in ['ready', 'pass', 'takeout', 'text', 'expo']) {
        final titles = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(titles, contains(found.single.title), reason: typed);
      }
    });
  });

  group('the test hub', () {
    testWidgets('a kitchen screen is told the minutes and which tickets finish an order', (tester) async {
      final t = await terminal(tester);
      t.hub.kitchen = bags();
      t.hub.kitchenMinutes = {'warn': 5, 'late': 9, 'marks_ready': true};
      final api = t.api;
      final board = await api.kitchenScreen(['takeout']);
      expect((board!.warn, board.late), (5, 9));
      expect(
        [for (final ticket in board.tickets) (ticket.orderId, ticket.readies)],
        [('o1', true), ('o2', false), ('o2', false)],
      );
      final wok = await api.kitchenScreen(['wok']);
      expect(wok!.tickets.any((ticket) => ticket.readies), isFalse);
    });
  });
}
