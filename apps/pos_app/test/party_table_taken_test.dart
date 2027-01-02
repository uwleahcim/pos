import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart' show Staff;

import 'hub.dart';
import 'repeat_taps_test.dart' show Wire, answered, finish, lag, opened, pumpHome, tapTable;
import 'table_moves_test.dart' show byHolly, byMike, checkAt, floorThatMoves, sentTo;
import 'table_servers_test.dart' show amy, holly, mike;
import 'table_taken_test.dart' show saidFree, shown;
import 'waitlist_test.dart' show key, pumpFloorWith, seatFromList, seatingBar, tapKey, three;

/// Two parties for one table in the same moment (docs/one-tap-one-check.md, "A party from the list").
///
/// Two hosts each seat a party off the waitlist at A8, which both their maps show free. Each party used to
/// get a check of its own there, and neither host was told (the shift test of 2026-12-25: three checks at
/// one table, 45 rounds of 45). A map that shows the table seated has the app ask whether the party joins
/// it, so that is asked here too, and the list hears of a party's table once the hub has taken its check.

/// Another screen seated two guests at A8 since this one read its map, on the check o9.
void someoneAtA8(Hub hub) {
  hub.orders.add(checkAt('o9', 'A8', {'M1': line('Egg roll', rank: 1)}));
  hub.seatedSince['A8'] = 'o9';
}

/// A host taps the free table [at] for the party being seated, and gives it to Amy.
Future<void> giveToAmy(WidgetTester tester, String at) async {
  await tester.tap(find.text(at));
  await tester.pumpAndSettle();
  await tester.tap(key('server:s1'));
  await tester.pump();
  await tapKey(tester, 'seat');
}

/// What the waitlist was told of who sat down where, in order.
List<Map<String, dynamic>> toldTheList(Hub hub) => [
  for (final (call, body) in hub.waitPosts)
    if (call.endsWith('/seat')) {...body},
];

final justSeated = find.text('A8 was just seated');

void main() {
  testWidgets('a host whose table was seated a moment ago is asked, and can take another table', (tester) async {
    final t = await pumpFloorWith(tester, holly, hub: someoneAtA8);
    await seatFromList(tester, 'p1');
    await giveToAmy(tester, 'A8');
    expect(justSeated, findsOneWidget);
    expect(
      find.text(
        'Does Garcia, party of 2, join the table? Its check then counts 4 guests. For a table of their own, tap a '
        'free one.',
      ),
      findsOneWidget,
    );
    expect(saidFree(t.hub), [true]);
    expect(toldTheList(t.hub), isEmpty, reason: 'they are not at A8, and nobody said that they are');
    expect(find.text("A8 is Amy's"), findsNothing);
    expect(t.outbox.lastRefusal, isNull, reason: 'the question says it');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Seating Garcia, party of 2. Tap their table.'), findsOneWidget);
    await giveToAmy(tester, 'A9');
    expect(find.text("A9 is Amy's"), findsOneWidget);
    expect(seatingBar(), findsNothing);
    expect(toldTheList(t.hub), [
      {'staff_id': 's4', 'table': 'A9', 'order_id': opened(t.hub).last},
    ]);
    await stop(tester);
  });

  testWidgets('or has the party join it: its guests go on that table\'s check, and the list says so', (tester) async {
    final t = await pumpFloorWith(tester, holly, hub: someoneAtA8);
    await seatFromList(tester, 'p1');
    await tester.tap(find.text('A8'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add)); // one more turned up at the door
    await tester.pump();
    await tester.tap(key('server:s1'));
    await tester.pump();
    await tapKey(tester, 'seat');
    expect(find.textContaining('Its check then counts 5 guests.'), findsOneWidget);
    await tapKey(tester, 'party-join');
    expect(sentTo(t.hub).skip(1), [
      [
        'o9',
        'set_field',
        {'guests': 5, ...byHolly},
      ],
    ]);
    expect(toldTheList(t.hub), [
      {'staff_id': 's4', 'table': 'A8', 'order_id': 'o9'},
    ]);
    expect(find.text('Garcia joined A8'), findsOneWidget);
    expect(seatingBar(), findsNothing);
    await stop(tester);
  });

  testWidgets('a server who takes the table is asked the same, with no check on the screen', (tester) async {
    final t = await pumpFloorWith(tester, mike, hub: someoneAtA8);
    await seatFromList(tester, 'p1');
    await tester.tap(find.text('A8'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderScreen), findsNothing);
    expect(justSeated, findsOneWidget);
    expect(toldTheList(t.hub), isEmpty);
    await tapKey(tester, 'party-join');
    expect(sentTo(t.hub).skip(1), [
      [
        'o9',
        'set_field',
        {'guests': 4, ...byMike},
      ],
    ]);
    expect(toldTheList(t.hub).single, {'staff_id': 's3', 'table': 'A8', 'order_id': 'o9'});
    await stop(tester);
  });

  testWidgets('a check nobody can read is joined without a word of how many it then counts', (tester) async {
    final t = await pumpFloorWith(tester, holly, hub: (hub) => hub.seatedSince['A8'] = 'o9');
    await seatFromList(tester, 'p1');
    await giveToAmy(tester, 'A8');
    expect(justSeated, findsOneWidget);
    expect(find.text('Does Garcia join the table? For a table of their own, tap a free one.'), findsOneWidget);
    await tapKey(tester, 'party-join');
    expect(sentTo(t.hub), hasLength(1), reason: 'the check that was not opened: no count is made up');
    expect(toldTheList(t.hub).single['order_id'], 'o9');
    await stop(tester);
  });

  testWidgets('where the table is free the list hears of it once the hub has taken the check', (tester) async {
    final t = await pumpFloorWith(tester, holly);
    await seatFromList(tester, 'p1');
    await giveToAmy(tester, 'A8');
    final calls = [
      for (final call in t.hub.requests)
        if (call.startsWith('POST /orders/') || call.startsWith('POST /waitlist/')) call,
    ];
    expect(calls, ['POST /orders/${opened(t.hub).single}/ops', 'POST /waitlist/p1/seat?bonus=true']);
    expect(find.text("A8 is Amy's"), findsOneWidget);
    await stop(tester);
  });

  group('on a hub that is slow to take the check', () {
    // the map is read at full speed, and the party is Garcia's
    Future<(Terminal, Wire)> waitingAt(WidgetTester tester, Staff who, {void Function(Hub hub)? hub}) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final (t, wire) = await pumpHome(
        tester,
        who,
        slow: (request) => request.method == 'POST' && request.url.path.endsWith('/ops'),
        hub: (pretend) {
          pretend
            ..clockNow = now
            ..floor = floorThatMoves()
            ..parties = three(now);
          hub?.call(pretend);
        },
      );
      await seatFromList(tester, 'p1');
      wire.lagging = true;
      return (t, wire);
    }

    testWidgets('the new check gives way to the question once the hub has said so', (tester) async {
      final (t, wire) = await waitingAt(tester, amy, hub: someoneAtA8);
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shown(tester), hasLength(1)); // hers is up, and the hub has not heard of it yet
      expect(toldTheList(t.hub), isEmpty);
      await answered(tester);
      expect(shown(tester), isEmpty);
      expect(justSeated, findsOneWidget);
      expect(toldTheList(t.hub), isEmpty);
      await finish(tester, wire);
    });

    testWidgets('with something open over the new check it is opened after all, and the list is told of it', (
      tester,
    ) async {
      final (t, wire) = await waitingAt(tester, amy, hub: someoneAtA8);
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pump(const Duration(milliseconds: 300));
      final mine = shown(tester).single;
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(OrderScreen)),
          builder: (_) => const AlertDialog(title: Text('Choosing')),
        ),
      );
      await tester.pump(lag);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Choosing'), findsOneWidget);
      expect(justSeated, findsNothing);
      expect(shown(tester), [mine]);
      expect(saidFree(t.hub), [true, false]); // the table's second check, as it always was
      expect(toldTheList(t.hub), [
        {'staff_id': 's1', 'table': 'A8', 'order_id': mine},
      ]);
      await finish(tester, wire);
    });

    testWidgets('a host sees the table outlined until the hub has taken it, and then whose it is', (tester) async {
      final (t, wire) = await waitingAt(tester, holly);
      await tester.tap(find.text('A8'));
      await tester.pumpAndSettle();
      await tester.tap(key('server:s1'));
      await tester.pump();
      await tester.tap(key('seat'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text("A8 is Amy's"), findsNothing);
      expect(toldTheList(t.hub), isEmpty);
      await answered(tester);
      expect(find.text("A8 is Amy's"), findsOneWidget);
      expect(toldTheList(t.hub).single['table'], 'A8');
      await finish(tester, wire);
    });
  });
}
