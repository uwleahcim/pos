// What a hub refused by one of its rules is kept, and listed by check (audit of 2026-12-24, part 3, finding
// 4; docs/outbox.md, "What a hub did not add").
//
// Until now a step a hub refused left the queue with one passing line: "Not added: " and the reason of the
// first step of the answer. No check was named, the next refusal took the words of the last, nothing was
// said while the PIN pad was up, and a restart forgot all of it. After an outage that is the evening's
// taps on a check somebody voided or closed at another screen meanwhile.

import 'dart:convert';
import 'dart:io';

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

const voided = 'This check was voided: nothing more goes on it.';
const closed = 'This check is closed. Reopen it to add to it.';

/// A hub with the checks it is given, that names its answers. What is rung in on a check in [noMore] it
/// refuses by a rule, each step with that check's words (a check voided at another screen meanwhile), and
/// a step of a kind in [never] with that kind's words; the rest it takes.
class Back {
  final orders = <String, Map<String, dynamic>>{};
  final noMore = <String, String>{};
  final never = <String, String>{};
  final taken = <Map<String, dynamic>>[];
  final unknown = <String>{}; // kinds this hub is too old to know: the whole call is a 422
  final again = <String, Object?>{}; // by check, what the answer says of one it opened again (`reopened`)
  final shut = <String, Object?>{}; // and of one of an earlier day, which stays closed (`stays_closed`)
  var up = true;
  var calls = 0; // calls that carried steps

  http.Response _named(http.Request request, Object body) {
    final text = jsonEncode(body);
    final tag = '"${text.hashCode}"';
    if (request.headers['if-none-match'] == tag) return http.Response('', 304, headers: {'etag': tag});
    return http.Response(text, 200, headers: {'etag': tag, 'content-type': 'application/json'});
  }

  http.Client client() => MockClient((request) async {
    if (!up) throw http.ClientException('connection refused', request.url);
    final path = request.url.path;
    if (request.method == 'POST' && path.endsWith('/ops')) {
      calls += 1;
      final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
      for (final op in ops) {
        if (unknown.contains(op['kind'])) {
          return http.Response(
            jsonEncode({
              'detail': {'error': 'unknown_kind', 'op_id': op['op_id']},
            }),
            422,
            headers: {'content-type': 'application/json'},
          );
        }
      }
      String? why(Map<String, dynamic> op) => noMore[op['order_id']] ?? never[op['kind']];
      taken.addAll(ops.where((op) => why(op) == null));
      return http.Response(
        jsonEncode({
          'accepted': [
            for (final op in ops)
              if (why(op) == null) op['op_id'],
          ],
          'refused': [
            for (final op in ops)
              if (why(op) case final words?)
                {
                  'op_id': op['op_id'],
                  'error': 'invalid_operation',
                  'problems': [
                    {'code': 'voided', 'message': words},
                  ],
                },
          ],
          'cursor': taken.length,
          'reopened': ?again[path.split('/')[2]],
          'stays_closed': ?shut[path.split('/')[2]],
        }),
        202,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/orders') return _named(request, {'orders': orders.values.toList()});
    if (path.startsWith('/orders/')) {
      final order = orders[path.substring('/orders/'.length)];
      if (order != null) return _named(request, order);
      return http.Response('{"detail":"Not Found"}', 404, headers: {'content-type': 'application/json'});
    }
    return http.Response('{}', 200, headers: {'content-type': 'application/json'});
  });
}

Map<String, dynamic> check(String id, Map<String, dynamic> fields) => {
  'order_id': id,
  'status': 'open',
  'fields': fields,
  'lines': <String, dynamic>{},
  'fired': <String, dynamic>{},
  'payments': <String, dynamic>{},
};

class Desk {
  Desk(this.settings, this.api, this.back, this.store, this.log);
  final Settings settings;
  final PosApi api;
  final Back back;
  final QueueStore store;
  final QueueStore log;
  var now = 1000;

  /// An outbox as the app builds one, with the file for what was not added.
  Outbox outbox() => Outbox(api, settings, store: store, notAddedLog: log, now: () => now);
}

Future<Desk> desk({QueueStore? store, QueueStore? log}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(
    device: 't1',
    endpoints: const ['http://hub1:8000'],
    prefs: await SharedPreferences.getInstance(),
  );
  final back = Back()
    ..orders['a1'] = check('a1', {'table': 'A1', 'order_type': 'dine_in', 'guests': 2, 'phone': '555-0100'})
    ..orders['b4'] = check('b4', {'table': 'B4', 'order_type': 'dine_in', 'guests': 4});
  final api = PosApi(settings, client: back.client(), timeout: const Duration(milliseconds: 200));
  return Desk(settings, api, back, store ?? MemoryStore(), log ?? MemoryStore());
}

Map<String, dynamic> dish(String name, {int qty = 1}) => {'line_id': 'l-$name-$qty', 'item': name, 'qty': qty};

/// What the entries say, each as (check, kind, reason).
List<(Object?, Object?, Object?)> said(Outbox outbox) => [
  for (final op in outbox.notAdded) (op['order_id'], op['kind'], (op['refused'] as Map)['reason']),
];

/// A screen with the cloud in its bar, as the home screen and a check have it.
Widget screen(Desk d, Outbox outbox, {Widget? body}) => Scaffold(
  appBar: AppBar(
    actions: [StatusIcon(api: d.api, outbox: outbox)],
  ),
  body: body,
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

void main() {
  group('what a hub refused by a rule is kept', () {
    test('a refused step is kept as it was rung in, with why and when', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      d.now = 5000;
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(outbox.pending, 0, reason: 'refused by a rule: it leaves the queue, as it always has');
      final kept = outbox.notAdded.single;
      expect(kept['order_id'], 'a1');
      expect(kept['kind'], 'add_line');
      expect((kept['data'] as Map)['item'], 'Hot tea');
      expect(kept['refused'], {'at_ms': 5000, 'reason': voided});
      expect(outbox.lastRefusal, voided);
      outbox.dispose();
    });

    test('every refused step of an answer is kept, each with its own reason: not the first only', () async {
      final d = await desk();
      d.back.never['pay'] = 'Nothing is owed on this check.';
      d.back.never['fire'] = 'Nothing waits to be sent.';
      final outbox = d.outbox();
      await outbox.addAll('a1', [
        ('add_line', dish('Hot tea')),
        ('fire', {'course': '*'}),
        ('pay', {'payment_id': 'p1', 'method': 'cash', 'amount': '4.00'}),
      ]);
      await outbox.flush();
      expect(said(outbox), [
        ('a1', 'fire', 'Nothing waits to be sent.'),
        ('a1', 'pay', 'Nothing is owed on this check.'),
      ]);
      expect([for (final op in d.back.taken) op['kind']], ['add_line'], reason: 'what the hub took is not listed');
      outbox.dispose();
    });

    test('the refusals of one check do not take the place of another check\'s', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      d.back.up = false; // an outage: both wait
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      d.back.up = true;
      await outbox.flush();
      expect(said(outbox), [('a1', 'add_line', voided), ('b4', 'add_line', closed)]);
      outbox.dispose();
    });

    test('it is on the disk: after a restart the list is as it was', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final first = d.outbox();
      await first.add('a1', 'add_line', dish('Hot tea'));
      await first.flush();
      first.dispose();
      final outbox = d.outbox(); // the app starts again
      await outbox.restore();
      expect(said(outbox), [('a1', 'add_line', voided)]);
      outbox.dispose();
    });

    test(
      'on a device it is a file beside the queue\'s, and what was dismissed is not back at the next start',
      () async {
        final dir = await Directory.systemTemp.createTemp('not_added');
        addTearDown(() => dir.delete(recursive: true));
        JournalStore log() => JournalStore(File('${dir.path}/${Outbox.notAddedFile}'), id: Outbox.idField);
        final d = await desk(log: log());
        d.back.noMore['a1'] = voided;
        d.back.noMore['b4'] = closed;
        final first = d.outbox();
        await first.add('a1', 'add_line', dish('Hot tea'));
        await first.add('b4', 'add_line', dish('Egg roll'));
        await first.flush();
        await first.dismiss([first.notAdded.first[Outbox.idField]]);
        first.dispose();
        expect(Outbox.notAddedFile, 'outbox_not_added.log');
        final next = await desk(log: log());
        final outbox = next.outbox();
        await outbox.restore();
        expect(said(outbox), [('b4', 'add_line', closed)]);
        outbox.dispose();
      },
    );

    test('only the newest are kept: the oldest go first, off the list and out of its file', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.addAll('a1', [for (var n = 0; n < 3; n++) ('add_line', dish('Old $n'))]);
      await outbox.flush();
      expect(await d.log.load(), hasLength(3));
      await outbox.addAll('a1', [for (var n = 0; n < Outbox.notAddedMost - 1; n++) ('add_line', dish('Dish $n'))]);
      await outbox.flush();
      expect(Outbox.notAddedMost, 500, reason: 'the number docs/outbox.md gives');
      expect(outbox.notAdded, hasLength(Outbox.notAddedMost));
      expect((outbox.notAdded.first['data'] as Map)['item'], 'Old 2');
      expect((outbox.notAdded.last['data'] as Map)['item'], 'Dish ${Outbox.notAddedMost - 2}');
      final file = await d.log.load();
      expect(file, hasLength(Outbox.notAddedMost), reason: 'what left the list left its file');
      expect((file.first['data'] as Map)['item'], 'Old 2');
      outbox.dispose();
    });

    test('more in one answer than the list holds: the newest of them', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.addAll('a1', [for (var n = 0; n < Outbox.notAddedMost + 3; n++) ('add_line', dish('Dish $n'))]);
      await outbox.flush();
      expect(outbox.notAdded, hasLength(Outbox.notAddedMost));
      expect((outbox.notAdded.first['data'] as Map)['item'], 'Dish 3');
      expect(await d.log.load(), hasLength(Outbox.notAddedMost), reason: 'and the file holds no more');
      expect(outbox.takeNews(), hasLength(Outbox.notAddedMost), reason: 'nor does what is still to be said');
      outbox.dispose();
    });

    test('a refusal is written down before the step leaves the queue\'s file', () async {
      final order = <String>[];
      final d = await desk(store: _Told('queue', order), log: _Told('list', order));
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      // (a crash between the two leaves the step in both files, and it is waiting: the next test)
      expect(order, ['queue add', 'list add', 'queue remove']);
      outbox.dispose();
    });

    test('a step refused twice is listed once, with the later word', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final first = d.outbox();
      await first.add('a1', 'add_line', dish('Hot tea'));
      await first.flush();
      first.dispose();
      // The app closed after the refusal was written down and before the step left the queue's file: at the
      // next start it is found waiting, and is sent again.
      final again = (await d.log.load()).single;
      await d.store.add([
        {...again}
          ..remove('refused')
          ..remove('check'),
      ]);
      final outbox = d.outbox();
      await outbox.restore();
      expect(outbox.notAdded, isEmpty, reason: 'found waiting: it is waiting, and only that');
      d.back.noMore['a1'] = closed;
      await outbox.flush();
      expect(said(outbox), [('a1', 'add_line', closed)]);
      expect(await d.log.load(), hasLength(1));
      outbox.dispose();
    });

    test('a disk that takes no write loses no word: the list is in memory, and the trouble is said', () async {
      final d = await desk(log: _NoDisk());
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(said(outbox), [('a1', 'add_line', voided)]);
      expect(outbox.diskTrouble, isNotNull);
      outbox.dispose();
    });
  });

  group('which check it was', () {
    test('a check this device read keeps the name the hub gave it', () async {
      final d = await desk();
      await d.api.order('a1'); // the check was open on this screen before
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(whereWords(outbox.notAdded.single['check']), 'Table A1');
      outbox.dispose();
    });

    test('a check only the list of checks showed is named from the list', () async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = closed;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(whereWords(outbox.notAdded.single['check']), 'Table A1');
      outbox.dispose();
    });

    test('only what names the check is kept with the step: not its guests, not a phone number', () async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(outbox.notAdded.single['check'], {'table': 'A1', 'order_type': 'dine_in'});
      expect((await d.log.load()).single['check'], {'table': 'A1', 'order_type': 'dine_in'});
      outbox.dispose();
    });

    test('a check opened on this device is named as it was opened', () async {
      final d = await desk();
      d.back.never['add_line'] = 'Hot tea is sold out.';
      final outbox = d.outbox();
      await outbox.add('n1', 'create', {'order_type': 'takeout', 'customer_name': 'Linda'});
      await outbox.flush(); // taken
      await outbox.add('n1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(whereWords(outbox.notAdded.single['check']), 'Linda\'s order');
      outbox.dispose();
    });

    test('and one whose opening went in the same call', () async {
      final d = await desk();
      d.back.never['add_line'] = 'Hot tea is sold out.';
      final outbox = d.outbox();
      await outbox.addAll('n1', [
        ('create', {'table': 'C2', 'order_type': 'dine_in'}),
        ('add_line', dish('Hot tea')),
      ]);
      await outbox.flush();
      expect(d.back.calls, 1, reason: 'the opening and the dish went in one call');
      expect(whereWords(outbox.notAdded.single['check']), 'Table C2');
      outbox.dispose();
    });

    test('a check this device knows nothing of is listed all the same, with no name', () async {
      final d = await desk();
      d.back.noMore['zz'] = voided;
      final outbox = d.outbox();
      await outbox.add('n1', 'create', {'order_type': 'takeout', 'customer_name': 'Linda'}); // another check
      await outbox.flush();
      await outbox.add('zz', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(said(outbox), [('zz', 'add_line', voided)]);
      expect(whereWords(outbox.notAdded.single['check']), '');
      outbox.dispose();
    });

    test('the words for a check', () {
      expect(whereWords({'table': 'A1', 'order_type': 'dine_in'}), 'Table A1');
      expect(whereWords({'order_type': 'takeout', 'order_no': 12, 'customer_name': 'Linda'}), '#12 Linda');
      expect(whereWords({'order_type': 'takeout', 'order_no': 12}), '#12');
      expect(whereWords({'order_type': 'takeout', 'customer_name': ' Linda '}), 'Linda\'s order');
      expect(whereWords({'order_type': 'takeout'}), 'a to-go order');
      expect(whereWords({'order_type': 'dine_in', 'tab': true, 'customer_name': 'Kim'}), 'Kim\'s tab');
      expect(whereWords({'tab': true}), 'a tab');
      expect(whereWords({'order_type': 'dine_in', 'customer_name': 'Kim'}), 'Kim\'s order', reason: 'not a tab');
      expect(whereWords({'order_type': 'takeout', 'tab': true, 'customer_name': 'Kim'}), 'Kim\'s order');
      expect(whereWords(const <String, dynamic>{}), '');
      expect(whereWords(null), '');
      expect(whereWords('A1'), '', reason: 'a file somebody damaged stops nothing');
    });
  });

  group('what the status card is given', () {
    Map<String, dynamic> entry(
      String id,
      String order,
      String kind,
      Map<String, dynamic> data,
      String reason, {
      Map<String, dynamic>? where,
    }) => {
      'op_id': id,
      'order_id': order,
      'kind': kind,
      'data': data,
      'refused': {'at_ms': 1, 'reason': reason},
      'check': where ?? {'table': order.toUpperCase()},
    };

    test('one row a check, in the order they were first refused, with every step and why', () {
      final rows = notAddedByCheck([
        entry('1', 'a1', 'add_line', dish('Hot tea'), voided),
        entry('2', 'b4', 'add_line', dish('Egg roll', qty: 2), closed),
        entry('3', 'a1', 'pay', {'method': 'cash', 'amount': '12.50'}, voided),
      ]);
      expect([for (final row in rows) row.orderId], ['a1', 'b4']);
      expect(rows[0].title, 'Not added to Table A1');
      expect(rows[0].ids, ['1', '3']);
      expect(rows[0].lines, ['Hot tea, a payment of 12.50 in cash. $voided']);
      expect(rows[1].title, 'Not added to Table B4');
      expect(rows[1].lines, ['2 × Egg roll. $closed']);
    });

    test('steps refused for different reasons are said apart', () {
      final rows = notAddedByCheck([
        entry('1', 'a1', 'add_line', dish('Hot tea'), 'Hot tea is sold out.'),
        entry('2', 'a1', 'fire', {'course': '*'}, 'Nothing waits to be sent.'),
        entry('3', 'a1', 'add_line', dish('Iced tea'), 'Hot tea is sold out.'),
      ]);
      expect(rows.single.lines, [
        'Hot tea, Iced tea. Hot tea is sold out.',
        'The send to the kitchen. Nothing waits to be sent.',
      ]);
    });

    test('the same dish rung twice is counted, and a long list is cut short', () {
      final rows = notAddedByCheck([
        entry('1', 'a1', 'add_line', dish('Egg roll'), voided),
        entry('2', 'a1', 'add_line', dish('Egg roll', qty: 2), voided),
        entry('3', 'a1', 'set_line', {'line_id': 'x', 'qty': 2}, voided),
        entry('4', 'a1', 'set_line', {'line_id': 'y', 'qty': 3}, voided),
        for (var n = 0; n < 8; n++) entry('d$n', 'a1', 'add_line', dish('Dish $n'), voided),
      ]);
      expect(rows.single.lines, [
        '3 × Egg roll, a change to a dish (2), Dish 0, Dish 1, Dish 2, Dish 3 and 4 more. $voided',
      ]);
    });

    test('a check with no name, and a reason the hub left out', () {
      final rows = notAddedByCheck([entry('1', 'zz', 'add_line', dish('Hot tea'), '', where: const {})]);
      expect(rows.single.title, 'Not added');
      expect(rows.single.lines, ['Hot tea.']);
    });

    test('a step in words, whatever its kind', () {
      String words(String kind, [Map<String, dynamic> data = const {}]) => stepWords({'kind': kind, 'data': data});
      expect(words('add_line', dish('Hot tea')), 'Hot tea');
      expect(words('add_line', dish('Hot tea', qty: 3)), '3 × Hot tea');
      expect(words('add_line'), 'a dish');
      expect(words('set_line'), 'a change to a dish');
      expect(words('void_line'), 'a dish taken off');
      expect(words('move_line'), 'a dish moved');
      expect(words('fire'), 'the send to the kitchen');
      expect(words('pay', {'method': 'cash', 'amount': '12.50'}), 'a payment of 12.50 in cash');
      expect(words('pay', {'method': 'card', 'amount': '12.50'}), 'a payment of 12.50');
      expect(words('pay'), 'a payment');
      expect(words('discount'), 'a discount');
      expect(words('remove_discount'), 'a discount taken off');
      expect(words('charge'), 'a charge');
      expect(words('remove_charge'), 'a charge taken off');
      expect(words('close'), 'closing the check');
      expect(words('reopen'), 'opening the check again');
      expect(words('void_order'), 'voiding the check');
      expect(words('create'), 'opening the check');
      expect(words('set_field'), 'a change to the check');
      expect(words('done'), 'a dish marked done');
      expect(words('allergy'), 'an allergy note');
      expect(words('something_new'), 'a change');
      expect(stepWords({'kind': 'add_line', 'data': 'not a map'}), 'a dish', reason: 'a damaged file stops nothing');
    });

    test('the one line said as it happens', () {
      final tea = entry('1', 'a1', 'add_line', dish('Hot tea'), voided);
      final roll = entry('2', 'a1', 'add_line', dish('Egg roll'), voided);
      final other = entry('3', 'b4', 'add_line', dish('Egg roll'), closed);
      final nameless = entry('4', 'zz', 'add_line', dish('Egg roll'), closed, where: const {});
      expect(newsWords([tea]), 'Not added to Table A1: $voided');
      expect(newsWords([nameless]), 'Not added: $closed');
      expect(newsWords([tea, roll]), '2 not added to Table A1');
      expect(newsWords([nameless, nameless]), '2 not added');
      expect(newsWords([tea, roll, other]), '3 not added, on 2 checks');
    });
  });

  group('the status card', () {
    testWidgets('lists what was not added by check, with what and why', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      await outbox.addAll('a1', [('add_line', dish('Hot tea')), ('add_line', dish('Egg roll', qty: 2))]);
      await outbox.add('b4', 'pay', {'payment_id': 'p1', 'method': 'cash', 'amount': '31.40'});
      await outbox.flush();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await openCard(tester);
      expect(title(tester, 'not-added:a1'), 'Not added to Table A1');
      expect(under(tester, 'not-added:a1'), 'Hot tea, 2 × Egg roll. $voided');
      expect(title(tester, 'not-added:b4'), 'Not added to Table B4');
      expect(under(tester, 'not-added:b4'), 'A payment of 31.40 in cash. $closed');
      expect(find.textContaining('Not added:'), findsNothing, reason: 'the one line of before is the list now');
      outbox.dispose();
    });

    testWidgets('what one check was refused for two reasons is on two lines', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.never['add_line'] = 'Hot tea is sold out.';
      d.back.never['discount'] = 'A manager gives this discount.';
      final outbox = d.outbox();
      await outbox.addAll('a1', [
        ('add_line', dish('Hot tea')),
        ('discount', {'discount_id': 'd1'}),
      ]);
      await outbox.flush();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await openCard(tester);
      expect(
        under(tester, 'not-added:a1'),
        'Hot tea. Hot tea is sold out.\nA discount. A manager gives this discount.',
      );
      outbox.dispose();
    });

    testWidgets('Dismiss takes one check\'s row away and leaves the other; the red mark goes with the last', (
      tester,
    ) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      await outbox.flush();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      expect(mark, findsOneWidget);
      await openCard(tester);
      await tester.tap(find.byKey(const ValueKey('not-added-dismiss:a1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('not-added:a1')), findsNothing);
      expect(find.byKey(const ValueKey('not-added:b4')), findsOneWidget);
      expect(mark, findsOneWidget, reason: 'one check is still to be read');
      expect(await d.log.load(), hasLength(1), reason: 'gone from the disk too');
      await tester.tap(find.byKey(const ValueKey('not-added-dismiss:b4')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('not-added:b4')), findsNothing);
      expect(mark, findsNothing);
      outbox.dispose();
    });

    testWidgets('the red mark and the rows are there after a restart', (tester) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final first = d.outbox();
      await first.add('a1', 'add_line', dish('Hot tea'));
      await first.flush();
      first.dispose();
      final outbox = d.outbox();
      await outbox.restore();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await tester.pump();
      expect(mark, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing, reason: 'what an earlier run said is not said again');
      await openCard(tester);
      expect(under(tester, 'not-added:a1'), 'Hot tea. $voided');
      outbox.dispose();
    });

    testWidgets('with nothing refused the card has no such row and the cloud no mark', (tester) async {
      final d = await desk();
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      expect(mark, findsNothing);
      await openCard(tester);
      expect(find.byIcon(Icons.block), findsNothing);
      expect(find.text('Dismiss'), findsNothing);
      outbox.dispose();
    });

    testWidgets('a row fits a phone held upright', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.addAll('a1', [
        for (final name in ['Hot and sour soup', 'General Tso\'s chicken', 'Peking duck', 'Egg roll'])
          ('add_line', dish(name)),
      ]);
      await outbox.flush();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await openCard(tester);
      expect(tester.takeException(), isNull);
      final row = tester.getRect(find.byKey(const ValueKey('not-added:a1')));
      final button = tester.getRect(find.byKey(const ValueKey('not-added-dismiss:a1')));
      expect(row.right, lessThanOrEqualTo(320));
      expect(button.right, lessThanOrEqualTo(row.right));
      expect(button.height, greaterThanOrEqualTo(40), reason: 'a finger finds it');
      outbox.dispose();
    });
  });

  group('the line said as it happens', () {
    testWidgets('one refused step names its check, and Dismiss takes it off the list', (tester) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      expect(find.text('Not added to Table A1: $voided'), findsOneWidget);
      expect(mark, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 750)); // the message has come up
      await tester.tap(find.widgetWithText(SnackBarAction, 'Dismiss'));
      await tester.pumpAndSettle();
      expect(outbox.notAdded, isEmpty);
      expect(mark, findsNothing);
      outbox.dispose();
    });

    testWidgets('the same reason for another check is said again', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = voided;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.widgetWithText(SnackBarAction, 'Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      // before, a line with the words of the one before it was not said at all
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      await outbox.flush();
      await tester.pump();
      expect(find.text('Not added to Table B4: $voided'), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('several at once are counted, and Show opens the card that lists them', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      d.back.up = false;
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.add('a1', 'add_line', dish('Egg roll'));
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      d.back.up = true;
      await outbox.flush();
      await tester.pump();
      // one line for the whole of what waited, said when nothing waits any more: not one a check
      expect(find.text('3 not added, on 2 checks'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.widgetWithText(SnackBarAction, 'Show'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('not-added:a1')), findsOneWidget);
      expect(find.byKey(const ValueKey('not-added:b4')), findsOneWidget);
      expect(outbox.notAdded, hasLength(3), reason: 'Show dismisses nothing');
      outbox.dispose();
    });

    testWidgets('a tap on the cloud takes the line away: the card says all of it', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await outbox.addAll('a1', [('add_line', dish('Hot tea')), ('add_line', dish('Egg roll'))]);
      await outbox.flush();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('2 not added to Table A1'), findsOneWidget);
      await openCard(tester);
      expect(find.byType(SnackBar), findsNothing, reason: 'not left standing behind the card, and after it');
      expect(find.byKey(const ValueKey('not-added:a1')), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('said on the list of checks, it goes at a tap on the cloud of the check opened over it', (
      tester,
    ) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: screen(d, outbox)));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('Not added to Table A1: $voided'), findsOneWidget);
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => screen(d, outbox)));
      await tester.pumpAndSettle();
      expect(find.text('Not added to Table A1: $voided'), findsOneWidget, reason: 'the line stays across screens');
      await openCard(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(under(tester, 'not-added:a1'), 'Hot tea. $voided');
      outbox.dispose();
    });

    testWidgets('a line that is not this one is left alone by a tap on the cloud', (tester) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      // (this one has been and gone)
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.widgetWithText(SnackBarAction, 'Dismiss'));
      await tester.pumpAndSettle();
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .showSnackBar(const SnackBar(content: Text('Egg roll taken off'), persist: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await openCard(tester);
      expect(find.text('Egg roll taken off'), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('it goes with what it says when that is dismissed in another place, and no other line does', (
      tester,
    ) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('Not added to Table A1: $voided'), findsOneWidget);
      // (as the box that says what goes back to a guest does, at its Done)
      await outbox.dismiss([outbox.notAdded.single[Outbox.idField]]);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(mark, findsNothing);
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .showSnackBar(const SnackBar(content: Text('Egg roll taken off'), persist: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      await outbox.flush();
      await tester.pumpAndSettle();
      expect(find.text('Egg roll taken off'), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('it is said once, with a check open over the list of checks', (tester) async {
      final d = await desk();
      await d.api.order('a1');
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: screen(d, outbox)));
      nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => screen(d, outbox)));
      await tester.pumpAndSettle();
      expect(find.byType(StatusIcon, skipOffstage: false), findsNWidgets(2));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await tester.pump();
      expect(find.text('Not added to Table A1: $voided'), findsOneWidget);
      // the message is swiped away, unread: no second one was waiting behind it
      await tester.pump(const Duration(milliseconds: 750));
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(outbox.notAdded, hasLength(1), reason: 'it is still on the list: the cloud keeps its mark');
      // and going back to the list of checks says nothing again, whatever the outbox tells its screens next
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      await outbox.flush();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      expect(mark, findsOneWidget);
      outbox.dispose();
    });

    testWidgets('what was refused with no cloud on the screen is said when one comes up', (tester) async {
      final d = await desk();
      await d.api.listOrders(status: 'open');
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      // the PIN pad is up while what waited goes: no bar, no cloud
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('PIN'))));
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.add('b4', 'add_line', dish('Egg roll'));
      await outbox.flush();
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      // somebody signs in
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await tester.pump();
      await tester.pump();
      expect(find.text('2 not added, on 2 checks'), findsOneWidget);
      expect(mark, findsOneWidget);
      outbox.dispose();
    });

    testWidgets('a step the hub can never take is said as before, and Show opens the card', (tester) async {
      final d = await desk();
      d.back.unknown.add('send_course');
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      await outbox.add('a1', 'send_course', {'course': 2});
      await outbox.flush();
      await tester.pump();
      expect(find.text('Not added: unknown_kind'), findsOneWidget);
      expect(outbox.notAdded, isEmpty, reason: 'it is in the pile that is sent again, not in this list');
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.widgetWithText(SnackBarAction, 'Show'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('set-aside')), findsOneWidget);
      outbox.dispose();
    });

    testWidgets('a table that turned out to have a check is not listed: its screen shows that check', (tester) async {
      final d = await desk();
      final outbox = d.outbox();
      await tester.pumpWidget(MaterialApp(home: screen(d, outbox)));
      outbox.willOpen('n1');
      // (the hub's answer for a table taken meanwhile: docs/one-tap-one-check.md)
      final api = PosApi(
        d.settings,
        client: MockClient((request) async {
          final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
          return http.Response(
            jsonEncode({
              'accepted': <String>[],
              'refused': [
                {
                  'op_id': ops.single['op_id'],
                  'error': 'table_taken',
                  'order_id': 'a1',
                  'problems': [
                    {'code': 'table_taken', 'message': 'This table already has an open check.'},
                  ],
                },
              ],
            }),
            202,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final taken = Outbox(api, d.settings, store: MemoryStore(), notAddedLog: MemoryStore());
      taken.willOpen('n1');
      await taken.add('n1', 'create', {'table': 'A1', 'free': true});
      await taken.flush();
      expect(taken.tableHas('n1'), 'a1');
      expect(taken.notAdded, isEmpty);
      expect(taken.takeNews(), isEmpty);
      taken.dispose();
      outbox.dispose();
    });
  });

  group('news', () {
    test('what was refused is news once, whoever asks', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      expect(outbox.takeNews(), hasLength(1));
      expect(outbox.takeNews(), isEmpty);
      outbox.dispose();
    });

    test('what no screen ever says does not pile up: the newest, as many as the list holds', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      d.back.noMore['b4'] = closed;
      final outbox = d.outbox();
      await outbox.addAll('a1', [for (var n = 0; n < Outbox.notAddedMost - 2; n++) ('add_line', dish('Dish $n'))]);
      await outbox.flush();
      await outbox.addAll('b4', [for (var n = 0; n < 5; n++) ('add_line', dish('Late $n'))]);
      await outbox.flush();
      final news = outbox.takeNews();
      expect(news, hasLength(Outbox.notAddedMost));
      expect((news.first['data'] as Map)['item'], 'Dish 3');
      expect((news.last['data'] as Map)['item'], 'Late 4');
      outbox.dispose();
    });

    test('what was dismissed before anybody said it is no news', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      await outbox.dismiss([outbox.notAdded.single[Outbox.idField]]);
      expect(outbox.takeNews(), isEmpty);
      outbox.dispose();
    });

    test('what was set aside and went after all is no news', () async {
      final d = await desk();
      d.back.unknown.add('send_course');
      final outbox = d.outbox();
      await outbox.add('a1', 'send_course', {'course': 2});
      await outbox.flush();
      d.back.unknown.clear(); // the hub was updated
      await outbox.sendAgain();
      await outbox.flush();
      expect(outbox.setAside, isEmpty);
      expect(outbox.takeNews(), isEmpty);
      outbox.dispose();
    });

    test('the app gives the outbox the file for it', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(
        main,
        contains("notAddedLog: JournalStore(File('\$support/\${Outbox.notAddedFile}'), id: Outbox.idField)"),
      );
    });

    test('screens are told when the list changes', () async {
      final d = await desk();
      d.back.noMore['a1'] = voided;
      final outbox = d.outbox();
      await outbox.add('a1', 'add_line', dish('Hot tea'));
      await outbox.flush();
      var told = 0;
      outbox.addListener(() => told++);
      await outbox.dismiss([outbox.notAdded.single[Outbox.idField]]);
      expect(told, 1);
      await outbox.dismiss(['no such step']);
      expect(told, 1, reason: 'nothing changed: nobody is told');
      outbox.dispose();
    });
  });
}

/// A store that says what was asked of it, in the order it was asked.
class _Told extends MemoryStore {
  _Told(this.name, this.order);
  final String name;
  final List<String> order;

  @override
  Future<void> add(List<Map<String, dynamic>> added) {
    order.add('$name add');
    return super.add(added);
  }

  @override
  Future<void> remove(List<Map<String, dynamic>> removed, {required bool empty}) {
    order.add('$name remove');
    return super.remove(removed, empty: empty);
  }
}

/// A disk that takes no write.
class _NoDisk implements QueueStore {
  @override
  Future<List<Map<String, dynamic>>> load() async => [];

  @override
  Future<void> add(List<Map<String, dynamic>> items) async => throw const FileSystemException('No space left');

  @override
  Future<void> remove(List<Map<String, dynamic>> items, {required bool empty}) async =>
      throw const FileSystemException('No space left');

  @override
  Future<void> replace(List<Map<String, dynamic>> items) async => throw const FileSystemException('No space left');
}
