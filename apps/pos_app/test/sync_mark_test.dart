import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'move_lines_test.dart' show dragRow, dropBefore, inCheck;

/// The little cloud at the left of a line's count says one thing: what was just changed on the line has not
/// reached a hub yet. It goes the moment the hub has taken the change, whatever else is still on its way.
///
/// A real hub, having taken a change, tells the screens on its feed before it answers the call that brought
/// it (`feed.poke()` in `append_ops`, "before the tickets print"). So the screen that made the change is
/// often already reading the order again when the answer comes in. That read began before the answer, so
/// the outbox does not count the change as shown by it (`Outbox.seen`), and it stays laid over the check
/// until a later read. A dish that was added does not show that: the read has the dish, and the screen
/// keeps the hub's. A changed count and a changed place are laid over again whatever the read says, and the
/// cloud stayed on such a line until the next read, half a minute later (Mike, 2026-12-01: "moving the item
/// order around", "going 12x to 11x", "going from 2x to 3x").
void main() {
  Finder mark(String lineId) => find.byKey(ValueKey('sending-$lineId'));
  Finder count(String lineId) => find.byKey(ValueKey('qty-$lineId'));

  Future<(_ToldFirst, Terminal)> openCheck(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = Hub();
    final told = _ToldFirst(LiveHub(hub));
    final api = PosApi(settings, client: told.client);
    final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
    final outbox = Outbox(api, settings, store: MemoryStore());
    final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
    tester.view
      ..physicalSize = const Size(1100, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.live.start(); // as the app does when it starts
    // the check of the screenshots: a held order, nothing of it sent to the kitchen
    hub.orders.add(
      table('o1', {
        'L1': {...line('Vegetable Spring Rolls (2)', course: '1', rank: 1), 'qty': 12},
        'L2': {...line('Spring Rolls with Shrimp (2)', course: '1', rank: 2), 'qty': 2},
        'L3': line('Scallion Pancake', course: '1', rank: 3),
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: OrderScreen(api: api, outbox: outbox, photos: photos, orderId: 'o1'),
      ),
    );
    await tester.pumpAndSettle();
    // the feed comes up: the hub greets the screen and writes its heartbeat from then on
    told.live.hello();
    told.live.beats();
    await tester.pumpAndSettle();
    expect(api.live.isLive, isTrue);
    await tester.pump(const Duration(seconds: 1)); // connected, the screen reads once
    await tester.pump();
    return (told, Terminal(hub, api, outbox, photos, session, settings));
  }

  Future<void> finish(WidgetTester tester, _ToldFirst told, Terminal t) async {
    await stop(tester);
    told.live.close();
    t.api.dispose();
    await tester.pump();
  }

  /// One change the way it goes at a real hub whose feed is quicker than its answer: the hub has the change
  /// and says so on the feed, the screen reads the order again, the answer to the change comes in while that
  /// read is still under way, and then the read comes back. [line] is the line that was changed.
  Future<void> toldBeforeAnswered(
    WidgetTester tester,
    _ToldFirst told,
    Terminal t, {
    required String line,
    required Future<void> Function() change,
  }) async {
    final answer = told.answer = Completer<void>();
    final check = told.check = Completer<void>();
    final readsBefore = t.hub.requests.where((r) => r == 'GET /orders/o1').length;
    await change();
    await tester.pump();
    await tester.pump();
    // on its way, and the screen says so: the hub's answer is not back
    expect(t.outbox.pending, 1);
    expect(mark(line), findsOneWidget);
    // told by the feed, the screen is reading the order again already
    expect(t.hub.requests.where((r) => r == 'GET /orders/o1').length, readsBefore + 1);

    answer.complete(); // the hub's answer: it has the change
    await tester.pump();
    await tester.pump();
    expect(t.outbox.pending, 0);
    // nothing of it is on its way any more, and the screen says so at once: it waits for no read
    expect(mark(line), findsNothing, reason: 'the hub has answered that it took the change');
    check.complete(); // and the read that began before that answer comes back
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets('one fewer of an unsent dish: the cloud goes once the hub has it, though the feed told first', (
    tester,
  ) async {
    final (told, t) = await openCheck(tester);
    expect(mark('L1'), findsNothing);
    final place = tester.getTopLeft(find.text('Vegetable Spring Rolls (2)'));

    await toldBeforeAnswered(
      tester,
      told,
      t,
      line: 'L1',
      change: () => tester.tap(find.byKey(const ValueKey('bin-L1'))),
    );

    expect(t.hub.opsFor('o1').single['data'], containsPair('qty', 11)); // 12x to 11x, at the hub
    expect(find.descendant(of: count('L1'), matching: find.text('11×')), findsOneWidget);
    expect(mark('L1'), findsNothing, reason: 'the hub has taken the change: nothing of it is still on its way');
    expect(tester.getTopLeft(find.text('Vegetable Spring Rolls (2)')), place); // the mark came and went: nothing moved
    await finish(tester, told, t);
  });

  testWidgets('one more of an unsent dish: the cloud goes once the hub has it', (tester) async {
    final (told, t) = await openCheck(tester);

    await toldBeforeAnswered(tester, told, t, line: 'L2', change: () => tester.tap(count('L2')));

    expect(t.hub.opsFor('o1').single['data'], containsPair('qty', 3)); // 2x to 3x, at the hub
    expect(find.descendant(of: count('L2'), matching: find.text('3×')), findsOneWidget);
    expect(mark('L2'), findsNothing, reason: 'the hub has taken the change');
    await finish(tester, told, t);
  });

  testWidgets('a dish dragged to another place on the check: the cloud goes once the hub has it', (tester) async {
    final (told, t) = await openCheck(tester);

    // the last dish, carried up to the top of the check
    await toldBeforeAnswered(
      tester,
      told,
      t,
      line: 'L3',
      change: () => dragRow(
        tester,
        inCheck('Scallion Pancake'),
        dropBefore(tester, inCheck('Scallion Pancake'), inCheck('Vegetable Spring Rolls (2)')),
      ),
    );

    final op = t.hub.opsFor('o1').single;
    expect(op['kind'], 'set_line');
    expect(op['data'], {'line_id': 'L3', 'rank': 0.0}); // its new place, at the hub
    expect(
      tester.getCenter(inCheck('Scallion Pancake')).dy < tester.getCenter(inCheck('Vegetable Spring Rolls (2)')).dy,
      isTrue,
    );
    expect(mark('L3'), findsNothing, reason: 'the hub has taken the move');
    for (final other in const ['L1', 'L2']) {
      expect(mark(other), findsNothing);
    }
    await finish(tester, told, t);
  });

  testWidgets('the total is the hub\'s own again as soon as it can be, though the feed told first', (tester) async {
    final (told, t) = await openCheck(tester);
    t.hub.check = {
      'lines': [
        {'line_id': 'L1', 'name': 'Vegetable Spring Rolls (2)', 'qty': 11, 'total': '33.00'},
        {'line_id': 'L2', 'name': 'Spring Rolls with Shrimp (2)', 'qty': 2, 'total': '8.00'},
        {'line_id': 'L3', 'name': 'Scallion Pancake', 'qty': 1, 'total': '6.00'},
      ],
      'subtotal': '47.00',
      'tax_rate_pct': '7.00',
      'tax': '3.29',
      'total': '50.29',
    };
    final reads = t.hub.requests.where((r) => r == 'GET /orders/o1').length;

    await toldBeforeAnswered(
      tester,
      told,
      t,
      line: 'L1',
      change: () => tester.tap(find.byKey(const ValueKey('bin-L1'))),
    );

    // the read that was under way when the answer came is not known to show the change, so one more follows it:
    // the total said "(updating)" until the next read, half a minute later
    expect(t.hub.requests.where((r) => r == 'GET /orders/o1').length, reads + 2);
    expect(t.outbox.localOps('o1'), isEmpty);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('50.29'), findsOneWidget);
    await finish(tester, told, t);
  });

  testWidgets('while no hub has the change the cloud stays, and it goes when one takes it', (tester) async {
    final (told, t) = await openCheck(tester);
    told.live.down = true; // the cable is out: nothing is taken, nothing is told
    await tester.tap(count('L2'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(t.outbox.pending, 1);
    expect(find.descendant(of: count('L2'), matching: find.text('3×')), findsOneWidget); // shown at once all the same
    expect(mark('L2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10)); // and for as long as it takes
    expect(mark('L2'), findsOneWidget);

    told.live.down = false; // back: what waited is sent again by itself
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(t.outbox.pending, 0);
    expect(t.hub.opsFor('o1').single['data'], containsPair('qty', 3));
    expect(mark('L2'), findsNothing);
    await finish(tester, told, t);
  });
}

/// A hub that, like the real one, tells the screens of a change on its feed before it answers the call that
/// brought the change. The answer to that call and the answer to a read of the check can each be held, so a
/// test puts them in the order it means.
class _ToldFirst {
  _ToldFirst(this.live);

  final LiveHub live;

  /// While set, the answer to a batch of operations waits for it: the hub has them, and has said so.
  Completer<void>? answer;

  /// While set, the answer to a read of the check waits for it: that read of the order is under way.
  Completer<void>? check;

  http.Client get client => MockClient.streaming((request, body) async {
    final path = request.url.path;
    if (request.method == 'POST' && path.endsWith('/ops')) {
      final answered = await live.handle(request, body);
      live.changed(orders: [path.split('/')[2]]);
      final held = answer;
      answer = null;
      await held?.future;
      return answered;
    }
    if (request.method == 'GET' && path.endsWith('/check')) {
      final held = check;
      check = null;
      await held?.future;
    }
    return live.handle(request, body);
  });
}
