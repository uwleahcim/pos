import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'repeat_taps_test.dart' show answered, checkScreens, finish, holly, lag, mike, opened, pumpHome, tapTable;

/// A floor map is as old as its last reading. On a hub that lags it shows a table free that another screen
/// opened a moment ago, and a tap there made a second check at the table. The check a tap opens on a table
/// the map showed free says so (`free`), the hub does not open it when the table has one and names that
/// one (`table_taken`), and the screen shows the table's check (docs/one-tap-one-check.md).

/// The check another screen opened at A8 since this screen read its map.
const theirs = 'o9';

/// The hub has a check at A8 that the map does not show yet.
void seated(Hub hub) {
  hub.orders.add(table(theirs, {'L1': line('Tea')}));
  hub.seatedSince['A8'] = theirs;
}

/// The checks whose screens are up, the ones under another screen too.
List<String> shown(WidgetTester tester) => [
  for (final screen in tester.widgetList<OrderScreen>(checkScreens())) screen.orderId,
];

/// What each `create` the hub was sent said of its table: true where the screen's map showed it free.
List<bool> saidFree(Hub hub) => [
  for (final (_, op) in hub.sent)
    if (op['kind'] == 'create') (op['data'] as Map)['free'] == true,
];

/// An outbox with the pretend hub behind it, and a gate: while it is shut, what is sent waits at the hub's
/// door.
Future<(Outbox, Hub, void Function() open)> outboxAt({bool held = false}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final hub = Hub();
  final gate = Completer<void>();
  if (!held) gate.complete();
  final client = MockClient((http.Request request) async {
    if (request.method == 'POST') await gate.future;
    return hub.handle(request);
  });
  final outbox = Outbox(PosApi(settings, client: client), settings, store: MemoryStore());
  addTearDown(outbox.dispose);
  return (outbox, hub, () => gate.isCompleted ? null : gate.complete());
}

const tapped = {'table': 'A8', 'order_type': 'dine_in', 'free': true};

void main() {
  group('the outbox', () {
    test('a check the hub did not open because its table has one: which one, and no refusal said', () async {
      final (outbox, hub, _) = await outboxAt();
      hub.seatedSince['A8'] = theirs;
      outbox.willOpen('n1');
      await outbox.add('n1', 'create', tapped);
      await outbox.flush();
      expect(outbox.tableHas('n1'), theirs);
      expect(outbox.lastRefusal, isNull);
      expect(outbox.pending, 0);
      expect(outbox.localOps('n1'), isEmpty); // it never was a check: nothing of it is laid over anything
      expect(outbox.tableHas('o1'), isNull);
    });

    test('a table that is free is opened as it always was', () async {
      final (outbox, hub, _) = await outboxAt();
      outbox.willOpen('n1');
      await outbox.add('n1', 'create', tapped);
      await outbox.flush();
      expect(outbox.tableHas('n1'), isNull);
      expect(outbox.lastRefusal, isNull);
      expect(hub.sent.single.$2['data'], containsPair('free', true));
    });

    test('with no screen about to show the check, it is said like any other refusal', () async {
      // a host seated the party for a server and stayed at the map: nobody is shown another check
      final (outbox, hub, _) = await outboxAt();
      hub.seatedSince['A8'] = theirs;
      await outbox.add('n1', 'create', tapped);
      await outbox.flush();
      expect(outbox.lastRefusal, 'This table already has an open check.');
      expect(outbox.tableHas('n1'), isNull);
      expect(outbox.pending, 0);
    });

    test('a hub that went away as it was asked, and says so later: said like any other refusal', () async {
      // whoever seated the party stayed at the map, asked the hub, and went on when nothing answered
      final (outbox, hub, _) = await outboxAt();
      hub.seatedSince['A8'] = theirs;
      outbox.willOpen('n1');
      outbox.wontOpen('n1');
      await outbox.add('n1', 'create', tapped);
      await outbox.flush();
      expect(outbox.lastRefusal, 'This table already has an open check.');
      expect(outbox.tableHas('n1'), isNull);
    });

    test('something rung in on it before the hub answered: it is a check after all, asked for', () async {
      final (outbox, hub, open) = await outboxAt(held: true);
      hub.seatedSince['A8'] = theirs;
      outbox.willOpen('n1');
      await outbox.add('n1', 'create', tapped);
      await outbox.add('n1', 'set_field', {'guests': 3}); // while the check is still at the hub's door
      open();
      await outbox.flush();
      expect(outbox.pending, 0);
      expect(outbox.lastRefusal, isNull);
      expect(outbox.tableHas('n1'), isNull); // nobody is taken to the table's other check
      // sent alone and not opened, then again with what was rung in and without the word, and taken
      expect(
        [for (final batch in hub.batches) batch.map((op) => op['kind']).toList()],
        [
          ['create'],
          ['create', 'set_field'],
        ],
      );
      expect((hub.batches[1].first['data'] as Map).containsKey('free'), isFalse);
      expect(hub.batches[1].first['op_id'], hub.batches[0].first['op_id']);
      expect(hub.batches[1].first['hlc'], hub.batches[0].first['hlc']); // it is still the first thing said of it
    });

    test('something rung in on it after the hub answered: the same', () async {
      final (outbox, hub, _) = await outboxAt();
      hub.seatedSince['A8'] = theirs;
      outbox.willOpen('n1');
      await outbox.add('n1', 'create', tapped);
      await outbox.flush();
      expect(outbox.tableHas('n1'), theirs);
      await outbox.add('n1', 'set_field', {'guests': 3});
      await outbox.flush();
      expect(outbox.tableHas('n1'), isNull);
      expect(outbox.pending, 0);
      expect(outbox.lastRefusal, isNull);
      expect(hub.batches.last.map((op) => op['kind']), ['create', 'set_field']);
      expect((hub.batches.last.first['data'] as Map).containsKey('free'), isFalse);
      expect(hub.batches.last.first['op_id'], hub.batches.first.first['op_id']);
    });
  });

  group('the floor map', () {
    testWidgets('a free table tapped says its map showed it free, and opens as before', (tester) async {
      final (t, wire) = await pumpHome(tester, mike);
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await answered(tester);
      expect(saidFree(t.hub), [true]);
      expect(shown(tester), opened(t.hub));
      await finish(tester, wire);
    });

    testWidgets('a table another screen opened since the map was read: the tap shows the check it has', (tester) async {
      final (t, wire) = await pumpHome(tester, mike, hub: seated);
      wire.lagging = true;
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await answered(tester);
      expect(shown(tester), [theirs]); // one screen, the table's own check
      expect(find.text('Tea'), findsOneWidget); // with what the other screen rang in
      expect(saidFree(t.hub), [true]);
      expect(t.outbox.pending, 0);
      expect(t.outbox.lastRefusal, isNull); // nothing went wrong: nothing is said in the top bar
      await finish(tester, wire);
    });

    testWidgets('told once the new check is already on the screen: it gives way to the one the table has', (
      tester,
    ) async {
      // the hub is quick to say how tables are taken here and slow to take the check
      final (t, wire) = await pumpHome(tester, mike, hub: seated, slow: (request) => request.method == 'POST');
      wire.lagging = true;
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pump(const Duration(milliseconds: 300));
      final mine = shown(tester).single; // the new check is up, and the hub has not heard of it yet
      expect(mine, isNot(theirs));
      expect(opened(t.hub), isEmpty);
      await tester.pump(lag);
      await answered(tester);
      expect(opened(t.hub), [mine]);
      expect(shown(tester), [theirs]);
      expect(find.text('Tea'), findsOneWidget);
      expect(t.outbox.lastRefusal, isNull);
      // back at the map nothing is left of the check that never was
      await tester.pageBack();
      await answered(tester);
      expect(shown(tester), isEmpty);
      expect(opened(t.hub), hasLength(1));
      await finish(tester, wire);
    });

    testWidgets('told before the new check is on the screen: only the table\'s own check ever is', (tester) async {
      // the hub takes what it is sent at once and is slow to say how tables are taken here
      final (t, wire) = await pumpHome(tester, mike, hub: seated, slow: (request) => request.method == 'GET');
      wire.lagging = true;
      await tapTable(tester, tester.getCenter(find.text('A8')));
      final ever = <String>{};
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        ever.addAll(shown(tester));
      }
      await answered(tester);
      expect(shown(tester), [theirs]);
      expect(ever, {theirs}); // the check that never was has never been on the screen
      expect(opened(t.hub), hasLength(1));
      await finish(tester, wire);
    });

    testWidgets('told in the moment between the two: the new check gives way as soon as it is up', (tester) async {
      // the hub's word comes after the home screen last looked and before the check's screen listens
      final (t, wire) = await pumpHome(tester, mike, hub: seated);
      wire
        ..takes = ((request) => request.method == 'POST' ? lag + const Duration(milliseconds: 1) : lag)
        ..lagging = true;
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pump(const Duration(seconds: 4)); // every answer in one step, the check's last
      await answered(tester);
      expect(shown(tester), [theirs]);
      expect(find.text('Tea'), findsOneWidget);
      expect(opened(t.hub), hasLength(1));
      expect(t.outbox.lastRefusal, isNull);
      await finish(tester, wire);
    });

    testWidgets('told while something is open over the new check: nothing closes, and the check is opened', (
      tester,
    ) async {
      final (t, wire) = await pumpHome(tester, mike, hub: seated, slow: (request) => request.method == 'POST');
      wire.lagging = true;
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pump(const Duration(milliseconds: 300));
      final mine = shown(tester).single;
      // somebody is in the middle of something on it (a dish's choices, say) when the hub answers
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(OrderScreen)),
          builder: (_) => const AlertDialog(title: Text('Choosing')),
        ),
      );
      await tester.pump(lag);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Choosing'), findsOneWidget); // nothing was closed under their finger
      expect(shown(tester), [mine]);
      // and the check they are at work on is one after all, the table's second: sent again as asked for
      expect(t.outbox.tableHas(mine), isNull);
      expect(t.outbox.pending, 0);
      expect(t.outbox.lastRefusal, isNull);
      expect(
        [for (final batch in t.hub.batches) batch.map((op) => op['kind']).toList()],
        [
          ['create'],
          ['create'],
        ],
      );
      expect(saidFree(t.hub), [true, false]);
      await finish(tester, wire);
    });

    testWidgets('a host who seats a walk-in for a server at such a table is told, in the hub\'s words', (tester) async {
      final (t, wire) = await pumpHome(tester, holly, hub: seated);
      await tapTable(tester, tester.getCenter(find.text('A8')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('server:s1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seat'));
      await answered(tester);
      expect(saidFree(t.hub), [true]);
      expect(shown(tester), isEmpty); // a host stays at the map: no check is shown in its place
      expect(t.outbox.lastRefusal, 'This table already has an open check.');
      expect(t.outbox.pending, 0);
      await finish(tester, wire);
    });

    testWidgets('a second check somebody asks for says nothing of a free table', (tester) async {
      final (t, wire) = await pumpHome(
        tester,
        mike,
        hub: (hub) {
          final floor = fixture('floor');
          final first = ((floor['status'] as Map)['A7'] as List).single as Map<String, dynamic>;
          hub.floor = {
            ...floor,
            'status': {
              'A7': [
                first,
                {...first, 'order_id': 'o2'},
              ],
            },
          };
          hub.seatedSince['A7'] = 'o1';
        },
      );
      await tapTable(tester, tester.getCenter(find.text('A7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New check at this table'));
      await answered(tester);
      expect(saidFree(t.hub), [false]);
      expect(shown(tester), opened(t.hub)); // and it is opened, beside the two the table has
      await finish(tester, wire);
    });
  });
}
