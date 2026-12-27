// The send queue does not let one check, or one damaged record, hold everything back in silence (shift test
// of 2026-12-25, findings 4 and 7; docs/outbox.md, "A check the hub fails on" and "What could not be read
// back").
//
// Until now the queue stopped at the first check a hub answered 500 for, and at the first record of its file
// that was no operation any more: nothing behind either was sent, the cloud stayed green, and no word was
// said. Now such a check is passed over and the others go, it is set aside after a few tries and said, and it
// is sent again by itself and at a tap; and what cannot be read back is kept, said, and stands in nobody's way.

import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/not_added.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const base = 'http://hub1:8000';
const json = {'content-type': 'application/json'};

/// A hub that takes steps as the real one does (each once, by its id; a dish that changes checks by the
/// hub's rule for it), and that a test can make fail on the steps of some checks.
class Hub {
  /// The checks whose steps it answers 500 for.
  final failsOn = <String>{};

  /// Whether it keeps those steps before it fails: the answer was lost on the hub's side, the work was not.
  var keepsThenFails = false;

  /// Whether it answers its health, and whether anything listens at its address at all.
  var healthy = true;
  var up = true;

  /// Whether its order log is stuck: it answers what is read and takes no step of any check (503 `not_written`).
  var stuck = false;

  /// What a door in front of it answers every send with, where the hub behind it is not there (502).
  int? door;

  /// Every send that reached it: the check, and the kinds of the steps sent.
  final sends = <(String, List<String>)>[];
  static const sendsAtMost = 400;

  /// What it took, in the order it took it, and what it refused by a rule.
  final taken = <Map<String, dynamic>>[];
  final refused = <String>[];
  var healthAsked = 0;

  List<(String, String)> get steps => [for (final op in taken) (op['order_id'] as String, op['kind'] as String)];

  int sendsOf(String orderId) => sends.where((send) => send.$1 == orderId).length;

  bool _has(Object? orderId, Object? lineId) => taken.any(
    (op) => op['kind'] == 'add_line' && op['order_id'] == orderId && (op['data'] as Map)['line_id'] == lineId,
  );

  /// The hub's rule for a dish that changes checks (`pos.orders.moves`): the check that lets it go is
  /// refused while the check that takes it has not got it, and the one that takes it is refused a dish the
  /// hub does not know.
  String? _rule(Map<String, dynamic> op) {
    final data = op['data'] as Map? ?? const {};
    if (op['kind'] == 'move_line') {
      final to = data['to'] as Map;
      if (!_has(to['order_id'], to['line_id'])) return 'The dish has not arrived on the other check.';
    }
    if (op['kind'] == 'add_line' && data['from'] is Map) {
      final from = data['from'] as Map;
      if (!_has(from['order_id'], from['line_id'])) return 'The dish it takes over is not on the other check.';
    }
    return null;
  }

  http.Client client() => MockClient((request) async {
    if (!up) throw http.ClientException('Connection refused', request.url);
    final path = request.url.path;
    if (path == '/health') {
      healthAsked += 1;
      return healthy ? http.Response('{"status":"ok"}', 200, headers: json) : http.Response('no database', 503);
    }
    final ops = RegExp(r'^/orders/([^/]+)/ops$').firstMatch(path);
    if (request.method != 'POST' || ops == null) return http.Response('{}', 200, headers: json);
    final orderId = ops.group(1)!;
    final batch = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
    sends.add((orderId, [for (final op in batch) op['kind'] as String]));
    // A queue that sends without end in one turn would hang a test instead of failing it. Past what any
    // test here sends, this hub stops answering, the turn ends, and the counts say what went wrong.
    if (sends.length > sendsAtMost) throw http.ClientException('Sent without end', request.url);
    if (door != null) return http.Response('<html>Bad Gateway</html>', door!);
    if (stuck) return http.Response('{"detail":{"error":"not_written","message":"Not now."}}', 503, headers: json);
    final fails = failsOn.contains(orderId);
    if (fails && !keepsThenFails) return http.Response('Internal Server Error', 500);
    final accepted = <String>[];
    final turnedDown = <Map<String, dynamic>>[];
    for (final op in batch) {
      if (taken.any((had) => had['op_id'] == op['op_id'])) continue; // taken once, by its id
      final why = _rule(op);
      if (why != null) {
        refused.add(op['kind'] as String);
        turnedDown.add({
          'op_id': op['op_id'],
          'error': 'invalid_operation',
          'problems': [
            {'code': 'not_arrived', 'message': why},
          ],
        });
        continue;
      }
      taken.add(op);
      accepted.add(op['op_id'] as String);
    }
    if (fails) return http.Response('Internal Server Error', 500);
    return http.Response(
      jsonEncode({'accepted': accepted, 'refused': turnedDown, 'cursor': taken.length}),
      202,
      headers: json,
    );
  });
}

class Bench {
  Bench(this.settings, this.api, this.hub, this.store, this.aside);
  final Settings settings;
  final PosApi api;
  final Hub hub;
  final QueueStore store;
  final QueueStore aside;
  var now = 1000;

  /// An outbox as the app builds one (main.dart).
  Outbox outbox() => Outbox(api, settings, store: store, aside: aside, now: () => now);
}

Future<Bench> bench({QueueStore? store, QueueStore? aside}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: const [base], prefs: await SharedPreferences.getInstance());
  final hub = Hub();
  final api = PosApi(settings, client: hub.client());
  return Bench(settings, api, hub, store ?? MemoryStore(), aside ?? MemoryStore());
}

/// Lets everything happen that needs no time to pass: a pretend hub's answers, a store's writes.
Future<void> settle() async {
  for (var turn = 0; turn < 30; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// What [future] gives, inside a test whose time is moved by hand.
T got<T>(FakeAsync async, Future<T> future) {
  late T value;
  future.then((got) => value = got);
  async.flushMicrotasks();
  return value;
}

Map<String, dynamic> table(String name) => {'table': name, 'order_type': 'dine_in'};
Map<String, dynamic> dish(String name, {String? id}) => {'line_id': id ?? 'l-$name', 'item': name, 'qty': 1};

/// Three checks rung in while the hub fails on the first: A1 (opened, a dish), B4 (opened, a dish), C2.
Future<void> ringThree(Outbox outbox) async {
  await outbox.add('a1', 'create', table('A1'));
  await outbox.add('a1', 'add_line', dish('Hot tea'));
  await outbox.add('b4', 'create', table('B4'));
  await outbox.add('b4', 'add_line', dish('Egg roll'));
  await outbox.add('c2', 'create', table('C2'));
}

List<String> kindsOf(Iterable<Map<String, dynamic>> ops) => [for (final op in ops) op['kind'] as String];

/// The records of a queue's file, a line each (the file leaves a line empty between two).
List<String> linesOf(File file) => [
  for (final line in const LineSplitter().convert(file.readAsStringSync()))
    if (line.isNotEmpty) line,
];

/// A screen with the cloud in its bar.
Widget screen(Bench b, Outbox outbox) => MaterialApp(
  home: Scaffold(
    appBar: AppBar(
      actions: [StatusIcon(api: b.api, outbox: outbox)],
    ),
  ),
);

Future<void> openCard(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('status')).last);
  await tester.pumpAndSettle();
}

String under(WidgetTester tester, String key) =>
    (tester.widget<ListTile>(find.byKey(ValueKey(key))).subtitle! as Text).data!;

String title(WidgetTester tester, String key) =>
    (tester.widget<ListTile>(find.byKey(ValueKey(key))).title! as Text).data!;

final mark = find.descendant(of: find.byType(AppBar), matching: find.text('!'));

/// The hub fails on A1 until the check is set aside: [Outbox.asideAfter] sends, [Outbox.soon] apart.
void untilSetAside(FakeAsync async, Outbox outbox) {
  async.elapse(Outbox.soon * (Outbox.asideAfter - 1) + const Duration(milliseconds: 100));
  expect(outbox.held, isNotEmpty, reason: 'set aside after ${Outbox.asideAfter} tries');
}

void main() {
  group('a check the hub fails on', () {
    test('does not hold the other checks back: they go in the same turn, and its own steps wait as they '
        'were rung in', () async {
      final b = await bench();
      b.hub.failsOn.add('a1');
      final outbox = b.outbox();
      await ringThree(outbox);
      await outbox.flush();
      expect(b.hub.steps, [('b4', 'create'), ('b4', 'add_line'), ('c2', 'create')]);
      expect(kindsOf(outbox.pendingOps), ['create', 'add_line'], reason: 'nothing of A1 is lost or out of order');
      expect(outbox.pendingOps.every((op) => op['order_id'] == 'a1'), isTrue);
      expect(b.api.connection.value.isOnline, isTrue, reason: 'the hub is there: the bar is not turned');
      expect(b.api.connection.value.error, isNull);
      outbox.dispose();
    });

    test('is sent again by itself, set aside at the third failure in a row, and from then on asked every '
        'half minute', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.failsOn.add('a1');
        final outbox = b.outbox();
        var told = 0;
        outbox.addListener(() => told += 1);
        got(async, ringThree(outbox));
        expect(b.hub.sendsOf('a1'), 1);
        expect(outbox.held, isEmpty, reason: 'one failure is not said: the hub often takes it at the next try');
        async.elapse(Outbox.soon);
        expect(b.hub.sendsOf('a1'), 2);
        expect(outbox.held, isEmpty);
        told = 0;
        async.elapse(Outbox.soon);
        expect(b.hub.sendsOf('a1'), Outbox.asideAfter);
        // set aside: named, with its steps, and the screens are told
        final held = outbox.held.single;
        expect((held.orderId, held.behind), ('a1', null));
        expect(kindsOf(held.steps), ['create', 'add_line']);
        expect(whereWords(held.check), 'Table A1');
        expect(outbox.heldBack, 2);
        expect(told, greaterThan(0), reason: 'the screens are told when it is set aside');
        expect(outbox.pending, 2, reason: 'it is kept where it was: nothing is thrown away');
        expect(b.api.connection.value.isOnline, isTrue);
        // and asked again by itself, every half minute and not every three seconds
        async.elapse(Outbox.asideRetry - const Duration(seconds: 1));
        expect(b.hub.sendsOf('a1'), 3);
        async.elapse(const Duration(seconds: 1));
        expect(b.hub.sendsOf('a1'), 4);
        async.elapse(Outbox.asideRetry);
        expect(b.hub.sendsOf('a1'), 5);
        // the hub is mended: at the next asking it goes, in order, and nothing is said of it any more
        b.hub.failsOn.clear();
        async.elapse(Outbox.asideRetry);
        expect(b.hub.steps.sublist(3), [('a1', 'create'), ('a1', 'add_line')]);
        expect(outbox.held, isEmpty);
        expect(outbox.pending, 0);
        expect(outbox.takeNews(), isEmpty, reason: 'it went: there is nothing left to say');
        outbox.dispose();
      });
    });

    test('is said once when it is set aside, in words that name it', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.failsOn.add('a1');
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        untilSetAside(async, outbox);
        final news = outbox.takeNews();
        expect(newsWords(news), 'Table A1 is not sent yet: the hub could not take it');
        async.elapse(Outbox.asideRetry * 3);
        expect(outbox.takeNews(), isEmpty, reason: 'said once, not at every try');
        outbox.dispose();
      });
    });

    test('goes at a tap on Try again, without waiting for its half minute', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.failsOn.add('a1');
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        untilSetAside(async, outbox);
        // a tap while the hub still fails on it: one more send, and it stays set aside
        outbox.tryAgain('a1');
        async.flushMicrotasks();
        expect(b.hub.sendsOf('a1'), 4);
        expect(outbox.held, hasLength(1));
        // the hub is mended, and somebody taps again
        b.hub.failsOn.clear();
        outbox.tryAgain('a1');
        async.flushMicrotasks();
        expect(b.hub.steps.sublist(3), [('a1', 'create'), ('a1', 'add_line')]);
        expect(outbox.held, isEmpty);
        expect(outbox.pending, 0);
        outbox.dispose();
      });
    });

    test('what is rung in on it afterwards waits behind it, and all of it goes in order', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.failsOn.add('a1');
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        untilSetAside(async, outbox);
        got(async, outbox.add('a1', 'add_line', dish('Egg roll')));
        got(async, outbox.add('b4', 'add_line', dish('Hot tea')));
        expect(b.hub.sendsOf('a1'), 3, reason: 'not sent ahead of what waits before it');
        expect(b.hub.steps.last, ('b4', 'add_line'), reason: 'the other checks go on as before');
        expect(kindsOf(outbox.held.single.steps), ['create', 'add_line', 'add_line']);
        b.hub.failsOn.clear();
        async.elapse(Outbox.asideRetry);
        expect(b.hub.sends.last.$1, 'a1');
        expect(b.hub.sends.last.$2, ['create', 'add_line', 'add_line']);
        expect(outbox.pending, 0);
        outbox.dispose();
      });
    });

    test('a dish on its way to that check waits with it, and is on one check in the end', () {
      fakeAsync((async) {
        final b = got(async, bench());
        final outbox = b.outbox();
        got(async, outbox.add('a1', 'create', table('A1')));
        got(async, outbox.add('a1', 'add_line', dish('Hot tea', id: 'L1')));
        got(async, outbox.add('b4', 'create', table('B4')));
        b.hub.failsOn.add('b4');
        // the tea goes from A1 to B4: B4 takes it, then A1 lets it go (lib/moves.dart)
        got(
          async,
          outbox.add('b4', 'add_line', {
            ...dish('Hot tea', id: 'L9'),
            'from': {'order_id': 'a1', 'line_id': 'L1'},
          }),
        );
        got(
          async,
          outbox.add('a1', 'move_line', {
            'line_id': 'L1',
            'to': {'order_id': 'b4', 'line_id': 'L9'},
          }),
        );
        got(async, outbox.add('c2', 'create', table('C2')));
        expect(b.hub.steps.last, ('c2', 'create'), reason: 'a check that has nothing to do with it goes');
        expect(b.hub.refused, isEmpty, reason: 'A1 did not let the dish go before B4 had it');
        expect(outbox.notAdded, isEmpty);
        untilSetAside(async, outbox);
        // both are listed: the one the hub fails on, and the one that waits for it
        expect([for (final check in outbox.held) (check.orderId, check.behind)], [('b4', null), ('a1', 'b4')]);
        b.hub.failsOn.clear();
        outbox.tryAgain('b4');
        async.flushMicrotasks();
        expect(b.hub.steps.sublist(4), [('b4', 'add_line'), ('a1', 'move_line')]);
        expect(b.hub.refused, isEmpty);
        expect(outbox.pending, 0);
        expect(outbox.held, isEmpty);
        outbox.dispose();
      });
    });

    test('a dish on its way from that check waits with it too', () {
      fakeAsync((async) {
        final b = got(async, bench());
        final outbox = b.outbox();
        got(async, outbox.add('a1', 'create', table('A1')));
        got(async, outbox.add('b4', 'create', table('B4')));
        b.hub.failsOn.add('a1');
        got(async, outbox.add('a1', 'add_line', dish('Hot tea', id: 'L1')));
        got(
          async,
          outbox.add('b4', 'add_line', {
            ...dish('Hot tea', id: 'L9'),
            'from': {'order_id': 'a1', 'line_id': 'L1'},
          }),
        );
        got(
          async,
          outbox.add('a1', 'move_line', {
            'line_id': 'L1',
            'to': {'order_id': 'b4', 'line_id': 'L9'},
          }),
        );
        async.elapse(Outbox.soon);
        expect(b.hub.refused, isEmpty, reason: 'B4 was not sent a dish the hub does not know yet');
        expect(outbox.pending, 3);
        b.hub.failsOn.clear();
        async.elapse(Outbox.soon);
        expect(b.hub.steps.sublist(2), [('a1', 'add_line'), ('b4', 'add_line'), ('a1', 'move_line')]);
        expect(b.hub.refused, isEmpty);
        expect(outbox.notAdded, isEmpty);
        expect(outbox.pending, 0);
        outbox.dispose();
      });
    });

    test('steps the hub kept before it failed are sent again and taken once', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub
          ..failsOn.add('a1')
          ..keepsThenFails = true;
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        untilSetAside(async, outbox);
        expect(outbox.pending, 2, reason: 'no answer said they were taken: they wait');
        b.hub.failsOn.clear();
        async.elapse(Outbox.asideRetry);
        expect(outbox.pending, 0);
        final ids = [for (final op in b.hub.taken) op['op_id']];
        expect(ids.toSet(), hasLength(ids.length), reason: 'no step is two steps on the hub');
        expect(b.hub.steps.where((step) => step.$1 == 'a1'), [('a1', 'create'), ('a1', 'add_line')]);
        outbox.dispose();
      });
    });

    test('a hub that fails and does not answer its health is an outage: everything waits, nothing is set '
        'aside', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub
          ..failsOn.add('a1')
          ..healthy = false;
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        async.elapse(Outbox.soon * 6);
        expect(outbox.held, isEmpty);
        expect(outbox.pending, 5);
        expect(b.hub.taken, isEmpty, reason: 'in order, behind the first: as through any outage');
        expect(b.api.connection.value.error, hubAway);
        b.hub
          ..failsOn.clear()
          ..healthy = true;
        async.elapse(Outbox.soon);
        expect(outbox.pending, 0);
        expect(kindsOf(b.hub.taken), ['create', 'add_line', 'create', 'add_line', 'create']);
        outbox.dispose();
      });
    });

    test('a door that answers 502 for a hub that is not there is an outage too', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.door = 502;
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        async.elapse(Outbox.soon * 6);
        expect(outbox.held, isEmpty);
        expect(b.hub.healthAsked, 0, reason: 'only a hub\'s own 500 is asked after');
        expect(b.hub.sends.every((send) => send.$1 == 'a1'), isTrue);
        expect(b.api.connection.value.error, hubAway);
        outbox.dispose();
      });
    });

    test('nothing is said of a check that fails once and goes at the next try', () {
      fakeAsync((async) {
        final b = got(async, bench());
        b.hub.failsOn.add('a1');
        final outbox = b.outbox();
        got(async, ringThree(outbox));
        b.hub.failsOn.clear();
        async.elapse(Outbox.soon);
        expect(outbox.pending, 0);
        expect(outbox.takeNews(), isEmpty);
        // and the count starts over: two more failures later on do not set it aside
        b.hub.failsOn.add('a1');
        got(async, outbox.add('a1', 'add_line', dish('Egg roll')));
        async.elapse(Outbox.soon);
        expect(b.hub.sendsOf('a1'), 4);
        expect(outbox.held, isEmpty);
        outbox.dispose();
      });
    });
  });

  group('the status card and the cloud', () {
    testWidgets('a check that was set aside has a row that names it and what waits, and the cloud a red mark', (
      tester,
    ) async {
      final b = await bench();
      b.hub.failsOn.add('a1');
      final outbox = b.outbox();
      await ringThree(outbox);
      await tester.pumpWidget(screen(b, outbox));
      expect(mark, findsNothing, reason: 'not said before it is set aside');
      await outbox.tryAgain();
      await outbox.tryAgain();
      await tester.pump();
      expect(outbox.held, hasLength(1));
      expect(mark, findsOneWidget);
      expect(find.text('Table A1 is not sent yet: the hub could not take it'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 750)); // the line has come up
      await tester.tap(find.widgetWithText(SnackBarAction, 'Show'));
      await tester.pumpAndSettle();
      expect(title(tester, 'not-sent:a1'), 'Not sent yet: Table A1');
      expect(
        under(tester, 'not-sent:a1'),
        'Opening the check, Hot tea. The hub could not take them. It is asked again every half minute.',
      );
      expect(title(tester, 'waiting'), 'Everything else is sent');
      expect(find.text('Connected: $base'), findsOneWidget, reason: 'the hub is there, and the card says so');
      // what still works is not everything: the kitchen has not got it, and nobody else would say so
      expect(find.text('Everything works'), findsNothing);
      expect(find.byKey(const ValueKey('runbook:waits')), findsOneWidget);
      expect(find.textContaining('tell the kitchen by hand'), findsOneWidget);
      // Try again, with the hub mended: the row goes, and the mark with it
      b.hub.failsOn.clear();
      await tester.tap(find.byKey(const ValueKey('not-sent-again:a1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('not-sent:a1')), findsNothing);
      expect(title(tester, 'waiting'), 'Everything is sent');
      expect(find.text('Everything works'), findsOneWidget);
      expect(outbox.pending, 0);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(mark, findsNothing);
      outbox.dispose();
    });

    testWidgets('the row fits a small phone with large type, and its button is big enough for a finger', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final b = await bench();
      b.hub.failsOn.add('a1');
      final outbox = b.outbox();
      await outbox.add('a1', 'create', table('A1'));
      for (final name in ['Hot and sour soup', 'General Tso\'s chicken', 'Peking duck', 'Egg roll']) {
        await outbox.add('a1', 'add_line', dish(name));
      }
      await outbox.tryAgain();
      await outbox.tryAgain();
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      expect(tester.takeException(), isNull);
      final row = tester.getRect(find.byKey(const ValueKey('not-sent:a1')));
      final button = tester.getRect(find.byKey(const ValueKey('not-sent-again:a1')));
      expect(row.right, lessThanOrEqualTo(320));
      expect(button.right, lessThanOrEqualTo(row.right));
      expect(button.height, greaterThanOrEqualTo(40));
      // the words have the row to themselves: beside the button they had 70 across, a word to a line
      final words = tester.getRect(find.textContaining('The hub could not take them'));
      expect(words.width, greaterThan(150));
      expect(button.top, greaterThanOrEqualTo(words.bottom), reason: 'the button stands under them');
      outbox.dispose();
    });

    testWidgets('on a phone of the usual size the button stays beside the words', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final b = await bench();
      b.hub.failsOn.add('a1');
      final outbox = b.outbox();
      await ringThree(outbox);
      await outbox.tryAgain();
      await outbox.tryAgain();
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      final words = tester.getRect(find.textContaining('The hub could not take them'));
      final button = tester.getRect(find.byKey(const ValueKey('not-sent-again:a1')));
      expect(button.left, greaterThanOrEqualTo(words.right));
      outbox.dispose();
    });

    testWidgets('a check that waits for another says which', (tester) async {
      final b = await bench();
      final outbox = b.outbox();
      await outbox.add('a1', 'create', table('A1'));
      await outbox.add('a1', 'add_line', dish('Hot tea', id: 'L1'));
      await outbox.add('b4', 'create', table('B4'));
      await outbox.flush();
      b.hub.failsOn.add('b4');
      await outbox.add('b4', 'add_line', {
        ...dish('Hot tea', id: 'L9'),
        'from': {'order_id': 'a1', 'line_id': 'L1'},
      });
      await outbox.add('a1', 'move_line', {
        'line_id': 'L1',
        'to': {'order_id': 'b4', 'line_id': 'L9'},
      });
      await outbox.tryAgain();
      await outbox.tryAgain();
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      expect(under(tester, 'not-sent:a1'), 'A dish moved. It waits for Table B4: a dish goes between the two.');
      expect(under(tester, 'not-sent:b4'), 'Hot tea. The hub could not take it. It is asked again every half minute.');
      // Try again on the row of the check that waits asks for the one it waits for: both go, in order
      b.hub.failsOn.clear();
      await tester.tap(find.byKey(const ValueKey('not-sent-again:a1')));
      await tester.pumpAndSettle();
      expect(b.hub.steps.sublist(3), [('b4', 'add_line'), ('a1', 'move_line')]);
      expect(find.textContaining('Not sent yet'), findsNothing);
      outbox.dispose();
    });

    testWidgets('a hub that takes nothing down just now: the card says so, and to tell the kitchen', (tester) async {
      final b = await bench();
      await b.api.health();
      b.hub.stuck = true;
      final outbox = b.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      expect(title(tester, 'waiting'), '1 waiting to send');
      expect(under(tester, 'waiting'), 'The hub cannot write anything down just now. It is asked again by itself.');
      expect(find.text('Everything works'), findsNothing);
      expect(find.byKey(const ValueKey('runbook:waits')), findsOneWidget);
      b.hub.stuck = false;
      await outbox.flush();
      await tester.pumpAndSettle();
      expect(title(tester, 'waiting'), 'Everything is sent');
      expect(find.text('Everything works'), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('when nothing answers any more, the card is the one of an outage, whatever was held back', (
      tester,
    ) async {
      final b = await bench();
      b.hub.failsOn.add('a1');
      final outbox = b.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      for (var tries = 0; tries < Outbox.asideAfter; tries++) {
        await outbox.tryAgain();
      }
      expect(outbox.held, hasLength(1));
      b.hub.up = false;
      await expectLater(b.api.health(), throwsA(isA<ApiException>()));
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      expect(find.byKey(const ValueKey('runbook:waits')), findsNothing);
      expect(find.byKey(const ValueKey('runbook:lost')), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('a step on its way is no trouble: everything works', (tester) async {
      final b = await bench();
      final outbox = b.outbox();
      b.hub.failsOn.add('a1');
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush(); // failed once: it is tried again by itself, and nothing is said of it yet
      await tester.pumpWidget(screen(b, outbox));
      await openCard(tester);
      expect(title(tester, 'waiting'), '1 waiting to send');
      expect(find.text('Everything works'), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('with nothing set aside the card and the cloud are as they were', (tester) async {
      final b = await bench();
      final outbox = b.outbox();
      await ringThree(outbox);
      await outbox.flush();
      await tester.pumpWidget(screen(b, outbox));
      expect(mark, findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await openCard(tester);
      expect(title(tester, 'waiting'), 'Everything is sent');
      expect(find.byKey(const ValueKey('unreadable')), findsNothing);
      expect(find.textContaining('Not sent yet'), findsNothing);
      outbox.dispose();
    });
  });

  group('what could not be read back', () {
    late Directory folder;
    late File queue, pile;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('pos_send_queue');
      queue = File('${folder.path}/outbox.log');
      pile = File('${folder.path}/${Outbox.asideFile}');
    });
    tearDown(() => folder.delete(recursive: true));

    /// An outbox over the two files, as the app builds it at a start (main.dart).
    Future<(Bench, Outbox)> start() async {
      final b = await bench(
        store: JournalStore(queue, id: Outbox.idField, saysUnread: true),
        aside: JournalStore(pile, id: Outbox.idField),
      );
      final outbox = b.outbox();
      await outbox.restore();
      await outbox.flush();
      await settle();
      return (b, outbox);
    }

    /// Rings three checks in with no hub, and leaves the queue's file as a run that ended there left it.
    Future<void> leaveThree() async {
      final b = await bench(store: JournalStore(queue, id: Outbox.idField, saysUnread: true));
      b.hub.up = false;
      final outbox = b.outbox();
      await ringThree(outbox);
      await settle();
      outbox.dispose();
    }

    test('a record that is no operation any more is set aside, kept and said, and what is behind it goes', () async {
      await leaveThree();
      // a byte went bad in the first record: its `order_id` reads `order_ie`
      final text = queue.readAsStringSync();
      queue.writeAsStringSync(text.replaceFirst('"order_id"', '"order_ie"'));
      final (b, outbox) = await start();
      expect(b.hub.steps, [('a1', 'add_line'), ('b4', 'create'), ('b4', 'add_line'), ('c2', 'create')]);
      expect(outbox.pending, 0, reason: 'before, nothing was sent from this screen again, and nothing said so');
      final kept = outbox.unreadable.single;
      expect(kept['damaged'], contains('"order_ie":"a1"'));
      expect((kept['refused'] as Map)['reason'], Outbox.unreadReason);
      expect(pile.readAsStringSync(), contains('order_ie'), reason: 'kept on the disk, not only in memory');
      expect(queue.readAsStringSync(), isNot(contains('order_ie')), reason: 'and out of the queue\'s file');
      expect(newsWords(outbox.takeNews()), '1 could not be read back from this screen');
      outbox.dispose();
    });

    test('it is there after another start, said once more by the cloud, and not sent', () async {
      await leaveThree();
      queue.writeAsStringSync(queue.readAsStringSync().replaceFirst('"order_id"', '"order_ie"'));
      final (_, first) = await start();
      first.dispose();
      final (b, outbox) = await start();
      expect(outbox.unreadable, hasLength(1), reason: 'kept until somebody has read it');
      expect(b.hub.sends, isEmpty);
      expect(outbox.takeNews(), isEmpty, reason: 'news once; the cloud\'s mark and the card keep it after that');
      outbox.dispose();
    });

    test('a start cut short between the two files finds it in both, and it is kept once and said once', () async {
      await leaveThree();
      final damaged = queue.readAsStringSync().replaceFirst('"order_id"', '"order_ie"');
      queue.writeAsStringSync(damaged);
      final (_, first) = await start();
      first.dispose();
      // the power went when the pile's file had it and the queue's was not written anew yet
      queue.writeAsStringSync(damaged);
      final (b, outbox) = await start();
      expect(outbox.unreadable, hasLength(1));
      expect(outbox.takeNews(), isEmpty);
      expect(b.hub.sends, isNotEmpty, reason: 'what is behind it goes again, and the hub takes each step once');
      expect(queue.readAsStringSync(), isNot(contains('order_ie')), reason: 'now it is out of the queue\'s file');
      outbox.dispose();
    });

    test('a record whose values are of the wrong kind is set aside the same way', () async {
      await leaveThree();
      final lines = linesOf(queue);
      final first = (jsonDecode(lines.first) as List).single as Map<String, dynamic>;
      for (final (field, value) in [('kind', 7), ('hlc', null), ('data', 'none'), ('op_id', 12)]) {
        queue.writeAsStringSync(
          [
            jsonEncode([
              {...first, field: value},
            ]),
            ...lines.skip(1),
            '',
          ].join('\n'),
        );
        if (pile.existsSync()) pile.deleteSync();
        final (b, outbox) = await start();
        expect(outbox.unreadable, hasLength(1), reason: '$field: $value');
        expect(b.hub.taken, hasLength(4), reason: '$field: $value');
        expect(outbox.pending, 0);
        outbox.dispose();
      }
    });

    test('a line that is no record and a last line cut short are kept and said, and the rest goes', () async {
      await leaveThree();
      final lines = linesOf(queue);
      expect(lines, hasLength(5), reason: 'a tap a line');
      // the second line is a block of zeroes now, and the last one was cut by a power cut
      final cut = lines[4].substring(0, lines[4].length ~/ 2);
      queue.writeAsStringSync('${lines[0]}\n${'\x00' * 40}\n${lines[2]}\n${lines[3]}\n$cut');
      final (b, outbox) = await start();
      expect(b.hub.steps, [('a1', 'create'), ('b4', 'create'), ('b4', 'add_line')]);
      expect([for (final entry in outbox.unreadable) entry['damaged']], ['\x00' * 40, cut]);
      expect(pile.readAsStringSync(), contains(jsonEncode(cut).substring(1, 30)));
      expect(newsWords(outbox.takeNews()), '2 could not be read back from this screen');
      // and the queue's file is the queue again: the next start finds nothing new to say
      outbox.dispose();
      final (_, again) = await start();
      expect(again.unreadable, hasLength(2));
      expect(again.takeNews(), isEmpty);
      again.dispose();
    });

    test('Dismiss takes it off the card and leaves it in the file; Try again does not send it', () async {
      await leaveThree();
      queue.writeAsStringSync(queue.readAsStringSync().replaceFirst('"order_id"', '"order_ie"'));
      final (b, outbox) = await start();
      final sent = b.hub.sends.length;
      await outbox.sendAgain();
      await outbox.tryAgain();
      await settle();
      expect(b.hub.sends, hasLength(sent), reason: 'what is no operation is never sent');
      expect(outbox.unreadable, hasLength(1));
      await outbox.dismissUnreadable();
      expect(outbox.unreadable, isEmpty);
      expect(pile.readAsStringSync(), contains('order_ie'), reason: 'nothing a person rang in is deleted');
      outbox.dispose();
      final (_, again) = await start();
      expect(again.unreadable, isEmpty, reason: 'dismissed for good');
      expect(pile.readAsStringSync(), contains('order_ie'));
      again.dispose();
    });

    test('a queue file with nothing wrong reads as before, and nothing is said', () async {
      await leaveThree();
      final (b, outbox) = await start();
      expect(kindsOf(b.hub.taken), ['create', 'add_line', 'create', 'add_line', 'create']);
      expect(outbox.unreadable, isEmpty);
      expect(pile.existsSync() ? pile.readAsStringSync() : '', isEmpty);
      outbox.dispose();
    });

    testWidgets('the card says what it was where that can still be made out, and Dismiss takes the row away', (
      tester,
    ) async {
      final b = await bench(
        store: MemoryStore()
          ..items.addAll([
            {
              'op_id': 'x1',
              'order_ie': 'a1',
              'kind': 'add_line',
              'hlc': '1-0-t1',
              'data': {'item': 'Hot tea', 'qty': 1},
            },
          ]),
      );
      final outbox = b.outbox();
      await outbox.restore();
      await tester.pumpWidget(screen(b, outbox));
      await tester.pump();
      expect(mark, findsOneWidget);
      expect(find.text('1 could not be read back from this screen'), findsOneWidget);
      await openCard(tester);
      expect(title(tester, 'unreadable'), '1 could not be read back, kept here');
      expect(
        under(tester, 'unreadable'),
        'This screen\'s disk damaged what it had written down, so it was not sent: Hot tea. '
        'Ring it in again where a check is short.',
      );
      await tester.tap(find.byKey(const ValueKey('unreadable-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unreadable')), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(mark, findsNothing);
      outbox.dispose();
    });
  });

  test('the app asks its queue\'s file for what it could not read', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains("store: JournalStore(File('\$support/outbox.log'), id: Outbox.idField, saysUnread: true)"));
  });

  group('the queue\'s file', () {
    late Directory folder;
    setUp(() async => folder = await Directory.systemTemp.createTemp('pos_send_queue_file'));
    tearDown(() => folder.delete(recursive: true));

    Map<String, dynamic> item(int n) => {'op_id': 'op$n', 'order_id': 'o', 'kind': 'add_line', 'hlc': '$n-0-t1'};

    test('written out anew, every item is a line of its own: one bad byte costs one item', () async {
      final file = File('${folder.path}/q.log');
      final store = JournalStore(file, id: 'op_id', saysUnread: true);
      await store.replace([for (var n = 0; n < 4; n++) item(n)]);
      expect(linesOf(file), hasLength(4));
      file.writeAsStringSync(file.readAsStringSync().replaceFirst('"op1"', '"op1'));
      final again = JournalStore(file, id: 'op_id', saysUnread: true);
      expect([for (final got in await again.load()) got['op_id']], ['op0', 'op2', 'op3']);
      expect(again.unread, hasLength(1));
    });

    test('a store that is not asked to say what it could not read drops it as before', () async {
      final file = File('${folder.path}/q.log');
      file.writeAsStringSync('${jsonEncode([item(0)])}\nnot a record\n${jsonEncode([item(1)])}\n');
      final store = JournalStore(file, id: 'op_id');
      expect(await store.load(), hasLength(2));
      expect(store.unread, isEmpty);
      expect(file.readAsStringSync(), isNot(contains('not a record')));
    });

    test('what could not be read stays in the file until the queue is written anew', () async {
      final file = File('${folder.path}/q.log');
      file.writeAsStringSync('${jsonEncode([item(0)])}\nnot a record\n${jsonEncode([item(1)])}\n');
      final store = JournalStore(file, id: 'op_id', saysUnread: true);
      final items = await store.load();
      expect(store.unread, ['not a record']);
      expect(file.readAsStringSync(), contains('not a record'), reason: 'its owner has not kept it yet');
      await store.replace(items);
      expect(file.readAsStringSync(), isNot(contains('not a record')));
      expect(await JournalStore(file, id: 'op_id', saysUnread: true).load(), hasLength(2));
    });
  });
}
