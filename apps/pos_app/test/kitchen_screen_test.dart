import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/idle_lock.dart';
import 'package:pos_app/kitchen_bell.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/screens/grow_in.dart';
import 'package:pos_app/screens/kitchen_screen.dart';
import 'package:pos_app/screens/landed.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/moment.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'phone_test.dart' show FakeStack;

/// A station's screen (docs/kitchen-screens.md): a device set to be one lists, while nobody is signed in on
/// it, the tickets its stations still have to make, the longest in the kitchen first, in the words the paper
/// uses and coloured by how long they have waited. A tap marks a dish made, Done the whole ticket; Recall
/// brings one of the last ones back. The mark is the kitchen's own word on the order and nothing else of it.

final six = DateTime(2026, 11, 17, 18);
int ago(int minutes) => six.subtract(Duration(minutes: minutes)).millisecondsSinceEpoch;

/// A dish on the hub's list of the kitchen: the order line it stands for and the stations that make it.
Map<String, dynamic> dish(
  String lineId,
  String label, {
  int qty = 1,
  List<String> stations = const ['wok'],
  List<String> made = const [],
  List<String> modifiers = const [],
  List<int>? depths,
  String note = '',
  int? seat,
  String header = '',
  String allergy = '',
  bool isVoid = false,
  bool changed = false,
}) => {
  'line_id': lineId,
  'stations': stations,
  'made': [...made],
  'qty': qty,
  'label': label,
  'modifiers': modifiers,
  'depths': depths ?? [for (final _ in modifiers) 0],
  'note': note,
  'seat': seat,
  'header': header,
  'allergy': allergy,
  'void': isVoid,
  'changed': changed,
  'done_ms': made.isEmpty ? null : ago(0),
};

/// One send of an order, in the kitchen for [minutes].
Map<String, dynamic> ticket(
  String orderId,
  int minutes,
  List<Map<String, dynamic>> lines, {
  String table = '',
  String tab = '',
  int? orderNo,
  String customer = '',
  String channel = '',
  int? promisedMs,
  String server = '',
  int? guests,
  String course = '',
  List<String> allergies = const [],
  List<String> alsoAt = const [],
}) => {
  'order_id': orderId,
  'since_ms': ago(minutes),
  'table': table,
  'tab': tab,
  'order_no': orderNo,
  'customer': customer,
  'to_go': orderNo != null || customer.isNotEmpty,
  'channel': channel,
  'promised_ms': promisedMs,
  'server': server,
  'guests': guests,
  'course': course,
  'allergies': allergies,
  'also_at': alsoAt,
  'lines': lines,
};

/// The kitchen at six: a table that has waited long, a phone order with an allergy, a table just sent with
/// sushi too, and a bar tab's food.
List<Map<String, dynamic>> evening() => [
  ticket(
    'o1',
    22,
    [
      dish('a', 'General Tso Chicken', qty: 2, modifiers: ['Extra spicy', 'Brown rice'], seat: 1),
      dish('b', 'Beef Lo Mein', note: 'no onions', seat: 2),
    ],
    table: '12',
    server: 'Amy',
    guests: 4,
    course: 'Entrees',
  ),
  ticket(
    'o2',
    12,
    [
      dish('a', 'Kung Pao Shrimp', modifiers: ['No peanuts'], allergy: 'Peanuts'),
      dish('b', 'Egg Roll', qty: 4, stations: ['fryer']),
    ],
    orderNo: 14,
    customer: 'Linda',
    channel: 'phone',
    promisedMs: six.add(const Duration(minutes: 20)).millisecondsSinceEpoch,
    allergies: ['Order: Peanuts'],
    alsoAt: ['Fryer'],
  ),
  ticket(
    'o3',
    3,
    [
      dish('a', 'Crab Rangoon', header: 'Pu Pu Platter', stations: ['fryer']),
      dish('a', 'Beef Teriyaki', header: 'Pu Pu Platter', qty: 2),
      dish('b', 'California Roll', stations: ['sushi']),
    ],
    table: '7',
    server: 'Ben',
    guests: 2,
    alsoAt: ['Sushi bar'],
  ),
  ticket('o4', 1, [
    dish('a', 'Chicken Wings', modifiers: ['Sauce', 'Hot'], depths: [0, 1]),
  ], tab: 'Priya'),
];

const names = {
  'stations': [
    {'code': 'wok', 'name': 'Wok'},
    {'code': 'fryer', 'name': 'Fryer'},
    {'code': 'sushi', 'name': 'Sushi bar'},
    {'code': 'takeout', 'name': 'Takeout'},
  ],
  'missing': <String>[],
  'takeout_station': 'takeout',
};

/// The screen of [stations], with the hub's kitchen as [kitchen] (the evening's when none is given).
Future<Terminal> pumpScreen(
  WidgetTester tester, {
  List<String> stations = const ['wok'],
  bool pass = false,
  List<Map<String, dynamic>>? kitchen,
  bool older = false,
  Size? size,
  DateTime Function()? now,
  KitchenBell? bell,
  bool sound = true,
}) async {
  final t = await terminal(tester);
  t.session.signOut();
  t.hub.stations = {...names};
  t.hub.kitchen = older ? null : (kitchen ?? evening());
  if (size != null) tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      home: KitchenScreen(
        api: t.api,
        outbox: t.outbox,
        stations: stations,
        pass: pass,
        bell: bell,
        sound: sound,
        now: now ?? () => six,
        onStaff: () {},
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return t;
}

/// The orders whose tickets stand on the screen, as they are read: across, then down. (Each column packs its
/// own tickets, so a ticket's place is its column and how many stand above it there.)
List<String> standing(WidgetTester tester) {
  final cards = find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:'));
  final placed = [
    for (final card in cards.evaluate())
      (
        '${card.widget.key}'.split('kitchen-ticket:').last.split(':').first,
        tester.getTopLeft(find.byWidget(card.widget)),
      ),
  ];
  int above((String, Offset) card) => placed.where((o) => o.$2.dx == card.$2.dx && o.$2.dy < card.$2.dy).length;
  placed.sort((a, b) => above(a) != above(b) ? above(a).compareTo(above(b)) : a.$2.dx.compareTo(b.$2.dx));
  return [for (final (orderId, _) in placed) orderId];
}

/// Every word of one ticket, top to bottom.
List<String> words(WidgetTester tester, String orderId) => [
  for (final text
      in find
          .descendant(
            of: find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:$orderId:')),
            matching: find.bySubtype<Text>(),
          )
          .evaluate())
    if ((text.widget as Text).data case final said? when said.isNotEmpty) said,
];

Finder head(String orderId, String age) =>
    find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-head:$orderId:') && '${w.key}'.contains(':$age'));

Finder row(String orderId, String lineId, [int index = 0]) =>
    find.byWidgetPredicate((w) => RegExp('kitchen-line:$orderId:\\d+:$lineId:$index\\b').hasMatch('${w.key}'));

Finder button(String kind, String orderId) =>
    find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-$kind:$orderId:'));

/// The marks the hub was sent, in words: "o1 wok a,b made", "o1 wok a not made".
List<String> marks(Hub hub) => [
  for (final (orderId, op) in hub.sent)
    if (op['kind'] == 'done')
      [
        orderId,
        (op['data'] as Map)['station'],
        ((op['data'] as Map)['line_ids'] as List).join(','),
        (op['data'] as Map)['done'] == false ? 'not made' : 'made',
      ].join(' '),
];

Future<void> away(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
}

KitchenBoard board(List<Map<String, dynamic>> tickets, {List<Map<String, dynamic>> recent = const []}) =>
    KitchenBoard.fromJson({
      'stations': [
        {'code': 'wok', 'name': 'Wok'},
        {'code': 'fryer', 'name': 'Fryer'},
      ],
      'warn': 10,
      'late': 20,
      'tickets': [
        for (final t in tickets) {...t, 'id': '${t['order_id']}:${t['since_ms']}'},
      ],
      'recent': [
        for (final t in recent) {...t, 'id': '${t['order_id']}:${t['since_ms']}', 'done_ms': ago(0)},
      ],
    });

void main() {
  group('what a screen reads', () {
    test('a ticket says whose it is as the head of the paper does', () {
      final read = board(evening());
      expect(read.title, 'Wok · Fryer');
      expect([for (final t in read.tickets) t.title], ['Table 12', '#14 Linda', 'Table 7', 'Tab Priya']);
      expect(read.tickets[0].detail, 'Amy · 4 guests · Entrees');
      expect(read.tickets[1].detail, 'Phone · ready 6:20 PM');
      expect(read.tickets[3].detail, '');
      expect(
        board([
          ticket('x', 1, [dish('a', 'Soup')]),
        ]).tickets.single.title,
        'No table',
      );
      expect(
        board([
          ticket('x', 1, [dish('a', 'Soup')], customer: 'Sam', guests: 1),
        ]).tickets.single.title,
        'Sam',
      );
    });

    test('its minutes are whole and never below zero, and they give it its colour', () {
      final read = board(evening());
      expect([for (final t in read.tickets) t.minutes(six)], [22, 12, 3, 1]);
      expect(
        [for (final t in read.tickets) read.age(t, six)],
        [TicketAge.late, TicketAge.warn, TicketAge.fresh, TicketAge.fresh],
      );
      // a terminal whose clock is behind the one that sent the dish
      expect(read.tickets[3].minutes(six.subtract(const Duration(minutes: 5))), 0);
      // 0 is never
      final plain = KitchenBoard(warn: 0, late: 0, tickets: read.tickets);
      expect(plain.age(read.tickets[0], six), TicketAge.fresh);
      final amberOnly = KitchenBoard(warn: 10, late: 0, tickets: read.tickets);
      expect(amberOnly.age(read.tickets[0], six), TicketAge.warn);
    });

    test('a mark names each station once with its dishes, and only what would change', () {
      final lines = board([
        ticket('o', 1, [
          dish('a', 'Wings', stations: ['fryer', 'wok'], made: ['wok']),
          dish('b', 'Rice'),
          dish('b', 'Rice, part two'),
          dish('c', 'Soup', made: ['wok']),
        ]),
      ]).tickets.single.lines;
      List<String> said(bool made) => [for (final (kind, data) in markOps(lines, made: made)) '$kind $data'];
      expect(said(true), ['done {station: fryer, line_ids: [a]}', 'done {station: wok, line_ids: [b]}']);
      expect(said(false), ['done {station: wok, line_ids: [a, c], done: false}']);
      expect(markOps(const [], made: true), isEmpty);
    });

    test('its own marks are laid over what the hub said until the hub shows them', () {
      final read = board([
        ticket('o1', 5, [dish('a', 'Soup'), dish('b', 'Rice')]),
        ticket('o2', 2, [dish('a', 'Wings')]),
      ]);
      Map<String, dynamic> made(List<String> ids, {bool done = true}) => {
        'kind': 'done',
        'data': {'station': 'wok', 'line_ids': ids, if (!done) 'done': false},
      };
      // nothing of its own: the very same board
      expect(identical(read.withLocal((_) => const [], nowMs: ago(0)), read), isTrue);
      final one = read.withLocal(
        (id) => id == 'o1'
            ? [
                made(['a']),
              ]
            : const [],
        nowMs: ago(0),
      );
      expect([for (final t in one.tickets) t.orderId], ['o1', 'o2']);
      expect([for (final l in one.tickets.first.lines) l.done], [true, false]);
      // the last dish of a ticket: among the finished at once
      final all = read.withLocal(
        (id) => id == 'o1'
            ? [
                made(['a']),
                made(['b']),
              ]
            : const [],
        nowMs: ago(0),
      );
      expect([for (final t in all.tickets) t.orderId], ['o2']);
      expect([for (final t in all.recent) (t.orderId, t.doneMs)], [('o1', ago(0))]);
      // and taken back, in the order it was said
      final back = read.withLocal(
        (id) => id == 'o1'
            ? [
                made(['a', 'b']),
                made(['a'], done: false),
              ]
            : const [],
        nowMs: ago(0),
      );
      expect([for (final t in back.tickets) t.orderId], ['o1', 'o2']);
      // other kinds of operation, and a mark that says nothing usable, change nothing
      final odd = read.withLocal(
        (_) => [
          {
            'kind': 'set_field',
            'data': {'stage': 'ready'},
          },
          {
            'kind': 'done',
            'data': {
              'station': 'sushi',
              'line_ids': ['a'],
            },
          },
          {'kind': 'done', 'data': <String, dynamic>{}},
        ],
        nowMs: ago(0),
      );
      expect(identical(odd, read), isTrue);
    });

    test('the location\'s minutes say themselves in a line', () {
      expect(const KitchenMinutes().summary, 'Amber after 10 min, red after 20 min');
      expect(const KitchenMinutes(warn: 0, late: 15).summary, 'Red after 15 min');
      expect(const KitchenMinutes(warn: 8, late: 0).summary, 'Amber after 8 min');
      expect(const KitchenMinutes(warn: 0, late: 0).summary, 'Tickets keep one color however long they wait');
      expect(KitchenMinutes.fromJson(const {'warn': 5, 'late': 9}).toJson(), {'warn': 5, 'late': 9});
    });
  });

  group('the screen of a station', () {
    testWidgets('lists its tickets, the longest in the kitchen first, in the words of the paper', (tester) async {
      final t = await pumpScreen(tester);
      expect(t.hub.requests, contains('GET /kitchen/screen?stations=wok'));
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-title'))).data, 'Wok');
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-count'))).data, '4 tickets');
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(words(tester, 'o1'), [
        'Table 12',
        'Amy · 4 guests · Entrees',
        '22 min',
        '2 × General Tso Chicken',
        'Extra spicy',
        'Brown rice',
        'Seat 1',
        '1 × Beef Lo Mein',
        'no onions',
        'Seat 2',
        'Done',
      ]);
      // the allergy before anything else, who else cooks for it, and only the wok's own dishes
      expect(words(tester, 'o2'), [
        '#14 Linda',
        'Phone · ready 6:20 PM',
        '12 min',
        'Allergy · Order: Peanuts',
        'Also at: Fryer',
        '1 × Kung Pao Shrimp',
        'No peanuts',
        'Allergy: Peanuts',
        'Done',
      ]);
      expect(words(tester, 'o3'), [
        'Table 7',
        'Ben · 2 guests',
        '3 min',
        'Also at: Sushi bar',
        '2 × Beef Teriyaki',
        'with Pu Pu Platter',
        'Done',
      ]);
      // a choice on a choice stands further in
      final sauce = tester.getTopLeft(find.text('Sauce')).dx, hot = tester.getTopLeft(find.text('Hot')).dx;
      expect(hot - sauce, 12);
      await away(tester);
    });

    testWidgets('a ticket turns amber and then red by its minutes, and the clock alone moves it on', (tester) async {
      var now = six;
      await pumpScreen(tester, now: () => now);
      expect(head('o1', 'late'), findsOneWidget);
      expect(head('o2', 'warn'), findsOneWidget);
      expect(head('o3', 'fresh'), findsOneWidget);
      expect(find.text('3 min'), findsOneWidget);
      now = six.add(const Duration(minutes: 7, seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(find.text('10 min'), findsOneWidget);
      expect(head('o3', 'warn'), findsOneWidget);
      expect(head('o2', 'warn'), findsOneWidget); // 19 minutes: not red yet
      now = six.add(const Duration(minutes: 8));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(head('o2', 'late'), findsOneWidget);
      await away(tester);
    });

    testWidgets('the location\'s own minutes colour it', (tester) async {
      final t = await terminal(tester);
      t.hub.kitchenMinutes = {'warn': 2, 'late': 0};
      t.hub.kitchen = evening();
      await tester.pumpWidget(
        MaterialApp(
          home: KitchenScreen(api: t.api, outbox: t.outbox, stations: const ['wok'], now: () => six),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(head('o1', 'warn'), findsOneWidget); // red is off: amber however long
      expect(head('o3', 'warn'), findsOneWidget);
      expect(head('o4', 'fresh'), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-staff')), findsNothing); // nowhere to go: no button
      await away(tester);
    });

    testWidgets('a tap marks a dish made and another takes it back; the ticket stays until its last dish', (
      tester,
    ) async {
      final t = await pumpScreen(tester);
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 wok a made']);
      // the kitchen's own word: no name on it, and nothing else of the order is said
      final op = t.hub.sent.single.$2;
      expect((op['data'] as Map).keys, ['station', 'line_ids']);
      expect(op['device'], 't1');
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(find.byKey(const ValueKey('kitchen-recall')), findsNothing);

      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub).last, 'o1 wok a not made');
      expect(find.byIcon(Icons.check_circle), findsNothing);

      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.tap(row('o1', 'b', 1));
      await tester.pump();
      await tester.pump();
      expect(standing(tester), ['o2', 'o3', 'o4']);
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-count'))).data, '3 tickets');
      expect(find.byKey(const ValueKey('kitchen-recall')), findsOneWidget);
      await away(tester);
    });

    testWidgets('Done marks the whole ticket in one change, and Recall brings it back', (tester) async {
      final t = await pumpScreen(tester);
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 wok a,b made']);
      expect(t.hub.batches.last, hasLength(1));
      expect(standing(tester), ['o2', 'o3', 'o4']);

      await tester.tap(find.byKey(const ValueKey('kitchen-recall')));
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-title'))).data, 'Finished at Wok');
      expect(standing(tester), ['o1']);
      expect(words(tester, 'o1'), containsAll(['Table 12', '2 × General Tso Chicken', 'Bring back']));
      expect(find.text('22 min'), findsNothing); // a finished ticket counts no minutes
      // looking is not changing: a dish there takes no tap
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      expect(marks(t.hub), hasLength(1));

      await tester.tap(button('bring-back', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub).last, 'o1 wok a,b not made');
      // nothing finished is left: back among the tickets, the one brought back where it was
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-title'))).data, 'Wok');
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(find.byKey(const ValueKey('kitchen-recall')), findsNothing);
      await away(tester);
    });

    testWidgets('Back leaves the finished ones as they are', (tester) async {
      await pumpScreen(tester);
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('kitchen-recall')));
      await tester.pump();
      expect(standing(tester), ['o4']);
      await tester.tap(find.byKey(const ValueKey('kitchen-back')));
      await tester.pump();
      expect(standing(tester), ['o1', 'o2', 'o3']);
      expect(find.byKey(const ValueKey('kitchen-recall')), findsOneWidget);
      await away(tester);
    });

    testWidgets('a screen for two stations says each station\'s word, and a dish of parts is one dish', (tester) async {
      final t = await pumpScreen(tester, stations: const ['wok', 'fryer']);
      expect(t.hub.requests, contains('GET /kitchen/screen?stations=wok%2Cfryer'));
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-title'))).data, 'Fryer · Wok');
      // one screen for two stations: each dish says whose it is
      expect(
        words(tester, 'o3'),
        containsAllInOrder(['1 × Crab Rangoon', 'with Pu Pu Platter', 'Fryer', '2 × Beef Teriyaki', 'Wok']),
      );
      // the platter is one line of the order: a tap on either part marks it at both stations
      await tester.tap(row('o3', 'a', 1));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o3 fryer a made', 'o3 wok a made']);
      expect(t.hub.batches.last, hasLength(2)); // together, as one change
      expect(standing(tester), ['o1', 'o2', 'o4']); // the roll is the sushi bar's: nothing of o3 is left here
      await tester.tap(button('done', 'o2'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub).sublist(2), ['o2 wok a made', 'o2 fryer b made']);
      await away(tester);
    });

    testWidgets('a dish voided while it cooks stays struck until the cook has seen it', (tester) async {
      final t = await pumpScreen(
        tester,
        kitchen: [
          ticket('o1', 4, [
            dish('a', 'Beef Lo Mein', isVoid: true),
            dish('b', 'Fried Rice', changed: true),
          ], table: '3'),
        ],
      );
      expect(words(tester, 'o1'), containsAllInOrder(['VOID', '1 × Beef Lo Mein', 'CHANGED', '1 × Fried Rice']));
      final struck = tester.widget<Text>(find.text('1 × Beef Lo Mein')).style!.decoration;
      expect(struck, TextDecoration.lineThrough);
      expect(tester.widget<Text>(find.text('1 × Fried Rice')).style!.decoration, isNot(TextDecoration.lineThrough));
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2)); // the next read: the hub has dropped the void that was seen
      await tester.pump();
      expect(marks(t.hub), ['o1 wok a made']);
      expect(find.text('1 × Beef Lo Mein'), findsNothing);
      expect(standing(tester), ['o1']);
      await away(tester);
    });

    testWidgets('a ticket that comes in while it stands shows on the next read', (tester) async {
      final t = await pumpScreen(tester);
      t.hub.kitchen!.add(ticket('o9', 0, [dish('a', 'Hot and Sour Soup')], table: '21'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4', 'o9']);
      // and a read that brings nothing new costs a "nothing new"
      final before = t.hub.unchanged;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(t.hub.unchanged, greaterThan(before));
      await away(tester);
    });

    testWidgets('with the hub away it keeps its picture, says so, and a tap is not lost', (tester) async {
      final t = await pumpScreen(tester);
      t.hub.down = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const ValueKey('kitchen-away')), findsOneWidget);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      expect(standing(tester), ['o1', 'o2', 'o3']); // drawn at once
      expect(marks(t.hub), isEmpty);
      expect(t.outbox.pending, 1);
      t.hub.down = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(marks(t.hub), ['o4 wok a made']);
      expect(t.outbox.pending, 0);
      expect(find.byKey(const ValueKey('kitchen-away')), findsNothing);
      expect(standing(tester), ['o1', 'o2', 'o3']);
      expect(t.outbox.localOps('o4'), isEmpty); // the hub shows it: no longer this screen's to lay over
      await away(tester);
    });

    testWidgets('a mark the hub refuses is taken back: the dish is to make again', (tester) async {
      final t = await pumpScreen(tester);
      t.hub.refuseMarks = 'this hub only reads';
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o4 wok a made']); // it was sent
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']); // and is back where it was
      expect(find.byKey(const ValueKey('kitchen-recall')), findsNothing);
      expect(t.outbox.localOps('o4'), isEmpty);
      await away(tester);
    });

    testWidgets('nothing to make says so; a hub older than the screens says to update it', (tester) async {
      await pumpScreen(tester, kitchen: []);
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-none'))).data, 'Nothing to make right now.');
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-count'))).data, '0 tickets');
      await away(tester);
      await pumpScreen(tester, older: true);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('kitchen-none'))).data,
        startsWith('This hub is older than the kitchen screens.'),
      );
      await away(tester);
    });

    testWidgets('on a phone the tickets stand one under the other, on a wide screen side by side', (tester) async {
      await pumpScreen(tester, size: const Size(390, 844));
      Offset at(String orderId) =>
          tester.getTopLeft(find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:$orderId:')));
      expect(at('o2').dx, at('o1').dx);
      expect(at('o2').dy, greaterThan(at('o1').dy));
      expect(tester.takeException(), isNull);
      await away(tester);
      await pumpScreen(tester, size: const Size(1180, 820));
      expect(at('o2').dy, at('o1').dy);
      expect(at('o2').dx, greaterThan(at('o1').dx));
      expect(at('o3').dy, at('o1').dy); // three across, the fourth under the first
      expect(at('o4').dx, at('o1').dx);
      await away(tester);
    });

    testWidgets('a small phone with large text still fits every word', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpScreen(tester, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(button('done', 'o4')); // the list scrolls: the last ticket's button is reached
      await tester.pump();
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      // an icon where there is no room for the word
      expect(tester.widget(find.byKey(const ValueKey('kitchen-recall'))), isA<IconButton>());
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('kitchen-count'))).data,
        '3',
      ); // and a number for "3 tickets"
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  });

  group('the look, and what moves for a tap', () {
    // (one theme for every pump of a test: a new one is itself an animation)
    final light = PosTheme.light(), dark = PosTheme.dark();

    Future<Terminal> pumpLook(
      WidgetTester tester, {
      List<Map<String, dynamic>>? kitchen,
      Size? size,
      bool reduce = false,
      bool large = false,
      ThemeData? theme,
      DateTime Function()? now,
    }) async {
      final t = await terminal(tester);
      t.session.signOut();
      t.hub.stations = {...names};
      t.hub.kitchen = kitchen ?? evening();
      if (size != null) tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme ?? light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: child!,
          ),
          home: KitchenScreen(
            api: t.api,
            outbox: t.outbox,
            stations: const ['wok'],
            large: large,
            now: now ?? () => six,
            onStaff: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return t;
    }

    Finder card(String orderId) => find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:$orderId:'));
    Finder pill(String orderId, String news) =>
        find.byWidgetPredicate((w) => RegExp('kitchen-age-pill:$orderId:\\d+:$news\\b').hasMatch('${w.key}'));

    /// How far from its place a ticket is drawn: nothing, unless it glides there after a tap.
    Offset glides(WidgetTester tester, String orderId) {
      final id = '${card(orderId).evaluate().single.widget.key}'.split('kitchen-ticket:').last.split("'").first;
      return tester.renderObject<RenderClosingUp>(find.byType(ClosingUp)).awayOf(id);
    }

    double jump(WidgetTester tester, Finder of) =>
        tester.widget<ScaleTransition>(find.ancestor(of: of, matching: find.byType(ScaleTransition)).first).scale.value;

    /// The most [of] is drawn larger than itself over the next third of a second.
    Future<double> mostJump(WidgetTester tester, Finder of) async {
      var most = jump(tester, of);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (jump(tester, of) > most) most = jump(tester, of);
      }
      return most;
    }

    /// Three dishes of the wok on one ticket, and a second ticket.
    List<Map<String, dynamic>> three() => [
      ticket('o1', 5, [dish('a', 'Orange Chicken'), dish('b', 'Beef Lo Mein'), dish('c', 'Egg Drop Soup')], table: '3'),
      ticket('o2', 2, [dish('a', 'Fried Rice')], table: '4'),
    ];

    testWidgets('tickets are bright cards on a tinted ground, by day and in the dark', (tester) async {
      for (final theme in [light, dark]) {
        await pumpLook(tester, theme: theme);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          isDark ? scheme.surface : scheme.surfaceContainer,
        );
        final paper = tester.widget<Container>(find.descendant(of: card('o3'), matching: find.byType(Container)).first);
        expect(
          (paper.decoration! as BoxDecoration).color,
          isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
        );
        // no rule under the bar, none around a ticket whose minutes ask for nothing
        expect(find.byType(Divider), findsNothing);
        expect((paper.foregroundDecoration! as BoxDecoration).border!.top.color, Colors.transparent);
        // the head of a ticket that waits too long is its colour, and so is the edge drawn around it
        final late = tester.widget<Container>(find.descendant(of: card('o1'), matching: find.byType(Container)).first);
        expect(
          (late.foregroundDecoration! as BoxDecoration).border!.top.color,
          PosColors.of(tester.element(card('o1'))).timerLate,
        );
        await away(tester);
      }
    });

    testWidgets('a ticket that turns amber is where it was and as large: its edge is drawn over it', (tester) async {
      var now = six;
      await pumpLook(tester, now: () => now);
      final before = {
        for (final id in ['o1', 'o2', 'o3', 'o4']) id: tester.getRect(card(id)),
      };
      expect(head('o3', 'fresh'), findsOneWidget);
      // the minutes have the room of three figures from the start: 1 min is as wide as 22 min
      final minutes = {for (final id in before.keys) id: tester.getRect(pill(id, 'old'))};
      expect({for (final at in minutes.values) at.width}, hasLength(1));
      now = six.add(const Duration(minutes: 7, seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(head('o3', 'warn'), findsOneWidget);
      expect(words(tester, 'o3'), contains('10 min'));
      for (final id in before.keys) {
        expect(tester.getRect(card(id)), before[id], reason: '$id has not moved or grown');
        expect(tester.getRect(pill(id, 'old')), minutes[id], reason: 'nor have its minutes');
      }
      // nor when a ticket nobody looked at passes its hundredth minute
      now = six.add(const Duration(minutes: 99, seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(words(tester, 'o4'), contains('100 min'));
      for (final id in before.keys) {
        expect(tester.getRect(card(id)), before[id], reason: '$id has not moved or grown');
        expect(tester.getRect(pill(id, 'old')), minutes[id]);
      }
      await away(tester);
    });

    testWidgets('each ticket says what it is by a mark: a table, a bag to pack, a bar tab', (tester) async {
      await pumpLook(tester);
      Finder sign(String orderId, IconData icon) => find.descendant(of: card(orderId), matching: find.byIcon(icon));
      expect(sign('o1', Icons.table_restaurant_rounded), findsOneWidget);
      expect(sign('o2', Icons.shopping_bag_rounded), findsOneWidget);
      expect(sign('o3', Icons.table_restaurant_rounded), findsOneWidget);
      expect(sign('o4', Icons.local_bar_rounded), findsOneWidget);
      // the mark adds no word: the ticket still reads as its paper does
      expect(words(tester, 'o1').take(3), ['Table 12', 'Amy · 4 guests · Entrees', '22 min']);
      expect(words(tester, 'o4').take(2), ['Tab Priya', '1 min']);
      await away(tester);
    });

    testWidgets('a ticket in its first minute wears the theme\'s colour on its minutes: a mark, and no move', (
      tester,
    ) async {
      var now = six;
      final t = await pumpLook(tester, now: () => now);
      expect(pill('o4', 'old'), findsOneWidget); // a minute old: no news
      final before = {
        for (final id in ['o1', 'o2', 'o3', 'o4']) id: tester.getRect(card(id)),
      };
      t.hub.kitchen!.add(ticket('o9', 0, [dish('a', 'Hot and Sour Soup')], table: '21'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      // it comes in at the end, where nothing stood: no ticket moves for it, and it does not glide in
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4', 'o9']);
      for (final id in before.keys) {
        expect(tester.getRect(card(id)), before[id]);
        expect(glides(tester, id), Offset.zero);
      }
      expect(glides(tester, 'o9'), Offset.zero);
      expect(tester.hasRunningAnimations, isFalse);
      final scheme = light.colorScheme;
      final news = tester.widget<Container>(pill('o9', 'new'));
      expect((news.decoration! as BoxDecoration).color, scheme.primary);
      expect(
        tester.widget<Text>(find.descendant(of: pill('o9', 'new'), matching: find.bySubtype<Text>())).data,
        '0 min',
      );
      // a minute on, the mark is gone and the minutes stand where they stood
      final stood = tester.getRect(pill('o9', 'new')), whole = tester.getRect(card('o9'));
      now = six.add(const Duration(minutes: 1, seconds: 1));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(pill('o9', 'new'), findsNothing);
      expect(tester.getRect(pill('o9', 'old')), stood);
      expect(tester.getRect(card('o9')), whole);
      await away(tester);
    });

    testWidgets('Done: the tickets left glide to where they now stand, and a tap finds each one there', (tester) async {
      final t = await pumpLook(tester);
      final stood = {
        for (final id in ['o2', 'o3', 'o4']) id: tester.getTopLeft(card(id)),
      };
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      // each is laid out in its new place at once, as it was before there was a glide
      expect(standing(tester), ['o2', 'o3', 'o4']);
      expect(tester.getTopLeft(card('o2')).dx, lessThan(stood['o2']!.dx));
      // and drawn where it stood, to begin with
      for (final id in stood.keys) {
        expect(tester.getTopLeft(card(id)) + glides(tester, id), stood[id], reason: '$id sets out from where it was');
        expect(glides(tester, id), isNot(Offset.zero));
      }
      await tester.pump(const Duration(milliseconds: 120));
      expect(glides(tester, 'o2').dx, greaterThan(0));
      expect(glides(tester, 'o2').dy, 0, reason: 'along its row');
      // a tap during the glide marks the ticket that stands under the finger, not one drawn passing by
      await tester.tap(button('done', 'o2'));
      await tester.pump();
      await tester.pump();
      expect(marks(t.hub), ['o1 wok a,b made', 'o2 wok a made']);
      expect(standing(tester), ['o3', 'o4']);
      await tester.pump(const Duration(milliseconds: 600));
      for (final id in ['o3', 'o4']) {
        expect(glides(tester, id), Offset.zero);
      }
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
    });

    testWidgets('on a screen that stood still between two tickets, the tap is answered all the same', (tester) async {
      // (a screen nothing moves on draws no frames: the last one is most of a minute old when the cook taps)
      await pumpLook(tester, kitchen: three());
      await tester.binding.delayed(const Duration(seconds: 40));
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(await mostJump(tester, find.byIcon(Icons.check_circle)), inExclusiveRange(1.2, 1.4));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.binding.delayed(const Duration(seconds: 40));
      final stood = tester.getTopLeft(card('o2'));
      await tester.tap(button('done', 'o1'));
      await tester.pump();
      await tester.pump();
      expect(standing(tester), ['o2']);
      expect(tester.getTopLeft(card('o2')) + glides(tester, 'o2'), stood, reason: 'it sets out from where it was');
      expect(glides(tester, 'o2'), isNot(Offset.zero));
      expect(await mostJump(tester, find.byKey(const ValueKey('kitchen-recall'))), inExclusiveRange(1.2, 1.4));
      await tester.pump(const Duration(milliseconds: 600));
      expect(glides(tester, 'o2'), Offset.zero);
      await away(tester);
    });

    testWidgets('a ticket the hub takes away moves the others at once, with no glide', (tester) async {
      final t = await pumpLook(tester);
      t.hub.kitchen!.removeAt(0);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(standing(tester), ['o2', 'o3', 'o4']);
      for (final id in ['o2', 'o3', 'o4']) {
        expect(glides(tester, id), Offset.zero);
      }
      expect(tester.hasRunningAnimations, isFalse);
      // and a ticket another screen finished, a moment after a dish was tapped here
      await tester.tap(row('o3', 'a'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      t.hub.kitchen!.removeAt(0);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(glides(tester, 'o4'), Offset.zero);
      await away(tester);
    });

    testWidgets('a dish tapped made: its tick jumps once; a tick the hub brings stands still', (tester) async {
      final t = await pumpLook(tester, kitchen: three());
      final ticks = find.byIcon(Icons.check_circle);
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(ticks, findsOneWidget);
      final rows = {
        for (final id in ['a', 'b', 'c']) id: tester.getRect(row('o1', id, ['a', 'b', 'c'].indexOf(id))),
      };
      expect(await mostJump(tester, ticks), inExclusiveRange(1.2, 1.4));
      await tester.pump(const Duration(milliseconds: 400));
      expect(jump(tester, ticks), 1);
      for (final id in rows.keys) {
        expect(tester.getRect(row('o1', id, ['a', 'b', 'c'].indexOf(id))), rows[id], reason: 'no row moved for it');
      }
      // another screen of the station marks the second dish
      ((t.hub.kitchen![0]['lines'] as List)[1] as Map)['made'] = ['wok'];
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(ticks, findsNWidgets(2));
      expect(await mostJump(tester, ticks.last), 1);
      expect(await mostJump(tester, ticks.first), 1, reason: 'the first tick has had its jump');
      // taken back, the ring it was does not jump either
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(ticks, findsOneWidget);
      expect(await mostJump(tester, find.byIcon(Icons.radio_button_unchecked).first), 1);
      await away(tester);
    });

    testWidgets('Recall jumps for a ticket finished here, and not for one the hub finished', (tester) async {
      final t = await pumpLook(tester);
      final recall = find.byKey(const ValueKey('kitchen-recall'));
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      expect(recall, findsOneWidget);
      expect(await mostJump(tester, recall), inExclusiveRange(1.2, 1.4));
      await tester.pump(const Duration(milliseconds: 400));
      // a dish tapped made finishes no ticket: Recall stands still
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(await mostJump(tester, recall), 1);
      await tester.pump(const Duration(seconds: 1));
      // the pass sends out table 7's food: the ticket leaves this screen by the hub's word
      for (final line in (t.hub.kitchen![2]['lines'] as List).cast<Map<String, dynamic>>()) {
        line['made'] = line['stations'];
        line['done_ms'] = ago(0) + 1000;
      }
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(standing(tester), ['o1', 'o2']);
      expect(await mostJump(tester, recall), 1);
      await away(tester);
    });

    testWidgets('the last ticket finished here: the mark of everything made springs in', (tester) async {
      await pumpLook(tester, kitchen: three().sublist(1));
      final made = find.byKey(const ValueKey('kitchen-all-made'));
      expect(made, findsNothing);
      await tester.tap(button('done', 'o2'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const ValueKey('kitchen-none'))).data, 'Nothing to make right now.');
      expect(tester.widget<ShapeBadge>(made).color, PosColors.of(tester.element(made)).fired);
      final sign = find.byIcon(Icons.done_all_rounded);
      final room = tester.getSize(made), words = tester.getRect(find.byKey(const ValueKey('kitchen-none')));
      expect(tester.hasRunningAnimations, isTrue);
      final small = tester.getRect(sign).width;
      expect(small, lessThan(42 * 0.7), reason: 'it comes from small');
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(sign).width, greaterThan(small));
      expect(tester.getSize(made), room, reason: 'it is drawn smaller as it comes, never laid out smaller');
      expect(tester.getRect(find.byKey(const ValueKey('kitchen-none'))), words);
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.getRect(sign).size, const Size(42, 42));
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
      // a screen that comes up with nothing to make has the mark, standing still
      await pumpLook(tester, kitchen: []);
      expect(made, findsOneWidget);
      expect(tester.getRect(sign).size, const Size(42, 42));
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
      // so has one the hub emptied: nobody at this screen finished its last ticket
      final hubs = await pumpLook(tester, kitchen: three().sublist(1));
      hubs.hub.kitchen!.clear();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(made, findsOneWidget);
      expect(tester.getRect(sign).size, const Size(42, 42));
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
      // and a hub older than the screens has nothing made to say
      final t = await terminal(tester);
      t.hub.kitchen = null;
      await tester.pumpWidget(
        MaterialApp(
          theme: light,
          home: KitchenScreen(api: t.api, outbox: t.outbox, stations: const ['wok'], now: () => six),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('kitchen-none')), findsOneWidget);
      expect(made, findsNothing);
      await away(tester);
    });

    testWidgets('All day: each row is tinted by its share of the most wanted, and the tints grow in once', (
      tester,
    ) async {
      final t = await pumpLook(
        tester,
        kitchen: [
          ticket('o1', 5, [dish('a', 'Egg Roll', qty: 4), dish('b', 'Fried Rice')], table: '3'),
          ticket('o2', 2, [dish('a', 'Fried Rice')], table: '4'),
        ],
      );
      Finder fill(String label) => find.byKey(ValueKey('kitchen-count-fill:$label'));
      await tester.tap(find.byKey(const ValueKey('kitchen-all-day')));
      await tester.pump();
      expect(tester.widget<MeterFill>(fill('Egg Roll')).share, 1);
      expect(tester.widget<MeterFill>(fill('Fried Rice')).share, 0.5);
      // as tall as a row with no tint, and nothing on it has moved when the tint is whole
      final row = tester.getRect(find.byKey(const ValueKey('kitchen-count-of:Fried Rice')));
      final words = tester.getRect(find.text('Fried Rice'));
      expect(row.height, 44);
      final grown = GrowIn.of(tester.element(fill('Fried Rice')));
      expect(grown.value, 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(grown.value, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 400));
      expect(grown.value, 1);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.getRect(find.byKey(const ValueKey('kitchen-count-of:Fried Rice'))), row);
      expect(tester.getRect(find.text('Fried Rice')), words);
      expect(
        tester.renderObject(fill('Fried Rice')),
        paints..rrect(
          rrect: RRect.fromRectAndCorners(
            Offset.zero & Size(row.width / 2, 44),
            topRight: const Radius.circular(14),
            bottomRight: const Radius.circular(14),
          ),
        ),
      );
      // a count the hub changes is the new length at once: the growing was the open's
      t.hub.kitchen!.add(ticket('o3', 0, [dish('a', 'Fried Rice', qty: 2)], table: '5'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(tester.widget<MeterFill>(fill('Fried Rice')).share, 1);
      expect(GrowIn.of(tester.element(fill('Fried Rice'))).value, 1);
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
    });

    testWidgets('on a device set to reduce motion nothing of it moves', (tester) async {
      await pumpLook(tester, reduce: true);
      await tester.tap(row('o1', 'a'));
      await tester.pump();
      await tester.pump();
      expect(await mostJump(tester, find.byIcon(Icons.check_circle)), 1);
      await tester.tap(find.byKey(const ValueKey('kitchen-all-day')));
      await tester.pump();
      expect(GrowIn.of(tester.element(find.byKey(const ValueKey('kitchen-count-fill:Beef Lo Mein')))).value, 1);
      await tester.tap(find.byKey(const ValueKey('kitchen-back')));
      await tester.pump();
      await tester.tap(button('done', 'o2'));
      await tester.pump();
      await tester.pump();
      expect(standing(tester), ['o1', 'o3', 'o4']);
      for (final id in ['o1', 'o3', 'o4']) {
        expect(glides(tester, id), Offset.zero);
      }
      expect(await mostJump(tester, find.byKey(const ValueKey('kitchen-recall'))), 1);
      for (final id in ['o1', 'o3', 'o4']) {
        await tester.tap(button('done', id));
        await tester.pump();
        await tester.pump();
      }
      expect(find.byKey(const ValueKey('kitchen-all-made')), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
    });

    testWidgets('Larger text: the tickets are a third larger, and fewer stand side by side', (tester) async {
      await pumpLook(tester, size: const Size(1920, 1080));
      // (a line of one word: the test's letters are wider than the app's, so a long line breaks elsewhere
      // in a wider ticket and says nothing of its size)
      final seat = find.text('Seat 1');
      final plain = tester.getSize(seat);
      final tick = tester.getSize(find.byIcon(Icons.radio_button_unchecked).first);
      final title = tester.getSize(find.byKey(const ValueKey('kitchen-title')));
      expect(tester.getSize(card('o1')).width, 308, reason: 'six tickets side by side on a television');
      await away(tester);
      await pumpLook(tester, size: const Size(1920, 1080), large: true);
      expect(tester.getSize(card('o1')).width, 467, reason: 'four of them, each wider');
      expect(tester.getSize(seat).height, closeTo(plain.height * kitchenLargeScale, 1));
      expect(tester.getSize(seat).width, closeTo(plain.width * kitchenLargeScale, 1));
      expect(tester.getSize(find.byIcon(Icons.radio_button_unchecked).first), tick * kitchenLargeScale);
      // the bar is not what is read from across the kitchen: it is as it was
      expect(tester.getSize(find.byKey(const ValueKey('kitchen-title'))), title);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(tester.takeException(), isNull);
      await away(tester);
      // a small phone whose own text is large too: one column, and every word still fits
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpLook(tester, size: const Size(320, 568), large: true);
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(card('o2')).dx, tester.getTopLeft(card('o1')).dx);
      await tester.tap(find.byKey(const ValueKey('kitchen-all-day')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  });

  group('the device that is a kitchen screen', () {
    Future<Terminal> pumpDevice(
      WidgetTester tester, {
      List<String> stations = const ['wok'],
      int lockMinutes = 0,
    }) async {
      final t = await terminal(tester);
      t.session.signOut();
      await t.settings.saveKitchenStations(stations);
      await t.settings.saveLockMinutes(lockMinutes);
      t.hub.stations = {...names};
      t.hub.kitchen = evening();
      final lock = IdleLock(t.settings, t.session)..start();
      addTearDown(lock.dispose);
      await tester.pumpWidget(
        PosApp(
          settings: t.settings,
          api: t.api,
          outbox: t.outbox,
          session: t.session,
          camera: NoCamera(),
          photos: t.photos,
          relay: PrintRelay(t.api, t.settings),
          phone: PhoneClient(FakeStack()),
          deskPhones: DeskPhoneWatcher(t.api, t.settings),
          idleLock: lock,
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    Future<void> pin(WidgetTester tester, String digits) async {
      for (final digit in digits.split('')) {
        await tester.tap(find.widgetWithText(FilledButton, digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('a device with no station shows the sign-in pad, as before', (tester) async {
      await pumpDevice(tester, stations: const []);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(KitchenScreen), findsNothing);
      expect(find.byKey(const ValueKey('board-back')), findsNothing);
      await away(tester);
    });

    testWidgets('the screen stands while nobody is signed in; Staff brings the pad, and a PIN the orders', (
      tester,
    ) async {
      final t = await pumpDevice(tester);
      expect(find.byType(KitchenScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      await tester.tap(find.byKey(const ValueKey('kitchen-staff')));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(KitchenScreen), findsNothing);
      expect(find.widgetWithText(TextButton, 'Kitchen screen'), findsOneWidget); // the way back, by its name
      await pin(tester, '1111');
      expect(t.session.staff?.name, 'Amy');
      expect(find.byType(OrdersScreen), findsOneWidget);
      t.session.signOut();
      await tester.pumpAndSettle();
      expect(find.byType(KitchenScreen), findsOneWidget);
      await away(tester);
    });

    testWidgets('the pad goes back to the screen from its bar, and by itself when left alone', (tester) async {
      await pumpDevice(tester);
      await tester.tap(find.byKey(const ValueKey('kitchen-staff')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('board-back')));
      await tester.pumpAndSettle();
      expect(find.byType(KitchenScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-staff')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byType(KitchenScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      await away(tester);
    });

    testWidgets('a mark from the standing screen names nobody: nobody is signed in', (tester) async {
      final t = await pumpDevice(tester);
      await tester.tap(button('done', 'o4'));
      await tester.pumpAndSettle();
      expect(marks(t.hub), ['o4 wok a made']);
      expect((t.hub.sent.single.$2['data'] as Map).containsKey('by'), isFalse);
      await away(tester);
    });

    testWidgets('a screen that locked itself shows its tickets over the lock, and a tap still marks', (tester) async {
      final t = await pumpDevice(tester, lockMinutes: 5);
      await tester.tap(find.byKey(const ValueKey('kitchen-staff')));
      await tester.pumpAndSettle();
      await pin(tester, '1111');
      expect(find.byType(OrdersScreen), findsOneWidget);
      t.session.lock(); // nobody touched it for five minutes
      await tester.pumpAndSettle();
      expect(t.session.locked, isTrue);
      expect(find.byType(KitchenScreen), findsOneWidget);
      await tester.tap(button('done', 'o1'));
      await tester.pumpAndSettle();
      expect(marks(t.hub), ['o1 wok a,b made']);
      // (the lock keeps who was signed in, but the kitchen's word is still nobody's)
      await tester.tap(find.byKey(const ValueKey('kitchen-recall')));
      await tester.pumpAndSettle();
      expect(standing(tester), ['o1']); // Recall opens nothing over the lock: it is the screen itself
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('kitchen-staff')));
      await tester.pumpAndSettle();
      await pin(tester, '1111');
      expect((t.session.signedIn, t.session.locked), (true, false));
      expect(find.byType(KitchenScreen), findsNothing);
      t.session.signOut();
      await tester.pumpAndSettle();
      await away(tester);
    });

    testWidgets('the stations are picked in the device\'s Settings, none to start, and kept with Save', (tester) async {
      final t = await terminal(tester);
      t.hub.stations = {...names};
      expect(t.settings.kitchenStations, isEmpty);
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      final line = find.byKey(const ValueKey('kitchen-screen-line'));
      expect(tester.widget<Text>(line).data, startsWith('For a screen at a station in the kitchen: while nobody'));
      await tester.tap(find.byKey(const ValueKey('kitchen-station:wok')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(line).data, startsWith('While nobody is signed in, this screen lists what Wok has'));
      await tester.tap(find.byKey(const ValueKey('kitchen-station:fryer')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(line).data, contains('what Wok and Fryer have to make'));
      expect(t.settings.kitchenStations, isEmpty); // not before Save
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(t.settings.kitchenStations, ['wok', 'fryer']);
      expect((await SharedPreferences.getInstance()).getStringList('kitchen_stations'), ['wok', 'fryer']);
    });

    testWidgets('Larger text is a switch of the device, off to start, kept with Save and over a restart', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.stations = {...names};
      expect(t.settings.kitchenLarge, isFalse);
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      final large = find.byKey(const ValueKey('kitchen-large-switch'));
      expect(large, findsNothing); // a device that is no kitchen screen has nothing to enlarge
      await tester.tap(find.byKey(const ValueKey('kitchen-station:wok')));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(large).value, isFalse);
      // it stands over the sound, whose button to play it comes and goes: that never moves this switch
      final sound = find.byKey(const ValueKey('kitchen-sound-switch'));
      expect(tester.getTopLeft(large).dy, lessThan(tester.getTopLeft(sound).dy));
      final stood = tester.getRect(large);
      await tester.tap(sound);
      await tester.pumpAndSettle();
      expect(tester.getRect(large), stood);
      await tester.tap(sound);
      await tester.pumpAndSettle();
      await tester.tap(large);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(large).value, isTrue);
      expect(t.settings.kitchenLarge, isFalse); // not before Save
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(t.settings.kitchenLarge, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('kitchen_large'), isTrue);
      expect((await Settings.load()).kitchenLarge, isTrue);
      // the stations picked at the screen itself leave it as it was, and so does the sound
      await t.settings.saveKitchenStations(const ['wok', 'fryer']);
      await t.settings.saveKitchenStations(const ['wok'], sound: false);
      expect(t.settings.kitchenLarge, isTrue);
      // off again: the device is as one that was never asked
      await t.settings.saveKitchenStations(const ['wok'], large: false);
      expect(prefs.containsKey('kitchen_large'), isFalse);
      expect((await Settings.load()).kitchenLarge, isFalse);
    });

    testWidgets('the device\'s screen is drawn larger where it was told so', (tester) async {
      final t = await pumpDevice(tester);
      expect(tester.widget<KitchenScreen>(find.byType(KitchenScreen)).large, isFalse);
      await t.settings.saveKitchenStations(const ['wok'], large: true);
      await tester.pumpAndSettle();
      expect(tester.widget<KitchenScreen>(find.byType(KitchenScreen)).large, isTrue);
      await away(tester);
    });

    testWidgets('a screen is a kitchen screen or the pickup board, never both', (tester) async {
      final t = await terminal(tester);
      t.hub.stations = {...names};
      await t.settings.savePickupBoard(true);
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      bool boardOn() => tester.widget<SwitchListTile>(find.byKey(const ValueKey('pickup-board-switch'))).value;
      bool picked(String code) => tester.widget<FilterChip>(find.byKey(ValueKey('kitchen-station:$code'))).selected;
      expect(boardOn(), isTrue);
      await tester.tap(find.byKey(const ValueKey('kitchen-station:sushi')));
      await tester.pumpAndSettle();
      expect((boardOn(), picked('sushi')), (false, true));
      await tester.tap(find.byKey(const ValueKey('pickup-board-switch')));
      await tester.pumpAndSettle();
      expect((boardOn(), picked('sushi')), (true, false));
      await tester.tap(find.byKey(const ValueKey('kitchen-station:sushi')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(t.settings.pickupBoard, isFalse);
      expect(t.settings.kitchenStations, ['sushi']);
      // and the device keeps it so, whichever was saved last
      await t.settings.savePickupBoard(true);
      expect((t.settings.pickupBoard, t.settings.stands), (true, true));
      expect(t.settings.kitchenStations, isEmpty);
      await t.settings.saveKitchenStations(const [' wok ', 'wok', '']);
      expect(t.settings.pickupBoard, isFalse);
      expect(t.settings.kitchenStations, ['wok']);
      await t.settings.saveKitchenStations(const []);
      expect(t.settings.stands, isFalse);
    });

    testWidgets('a device keeps its stations from one start to the next, and a hub that does not answer loses none', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'device': 't1',
        'endpoints': ['http://hub:8000'],
        'kitchen_stations': ['wok', 'grill'],
      });
      final kept = await Settings.load();
      expect(kept.kitchenStations, ['wok', 'grill']);
      final t = await terminal(tester);
      await t.settings.saveKitchenStations(const ['wok', 'grill']);
      t.hub.down = true;
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      // the stations it has are offered by their codes, to take one off
      expect(find.byKey(const ValueKey('kitchen-station:wok')), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-station:grill')), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-station:sushi')), findsNothing);
    });
  });

  group('the colours under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {bool older = false}) async {
      final t = await terminal(tester);
      if (older) t.hub.kitchen = null;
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

    testWidgets('a manager sets when a ticket turns amber and red', (tester) async {
      final t = await pumpLocation(tester);
      expect(rowWords(tester), startsWith('Amber after 10 min, red after 20 min.'));
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      // red before amber is caught here, and what the hub refuses is shown in its words
      await tester.enterText(find.byKey(const ValueKey('kitchen-warn')), '25');
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(find.text('Red must come after amber'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('kitchen-warn')), 'soon');
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(find.text('The minutes must be whole numbers, 0 for never'), findsOneWidget);
      expect(t.hub.kitchenMinutesAuth, isNull);
      await tester.enterText(find.byKey(const ValueKey('kitchen-warn')), '8');
      await tester.enterText(find.byKey(const ValueKey('kitchen-late')), '15');
      t.hub.refuseKitchenMinutes = 'the red time is 0 (never) to 1440 minutes';
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(find.text('the red time is 0 (never) to 1440 minutes'), findsOneWidget);
      t.hub.refuseKitchenMinutes = null;
      await tester.tap(find.byKey(const ValueKey('kitchen-minutes-save')));
      await tester.pumpAndSettle();
      expect(t.hub.kitchenMinutesAuth, 'Bearer tok-admin');
      expect(t.hub.kitchenMinutes, {'warn': 8, 'late': 15, 'marks_ready': false});
      expect(find.text('Kitchen screens saved'), findsOneWidget);
      expect(rowWords(tester), startsWith('Amber after 8 min, red after 15 min.'));
    });

    testWidgets('a hub older than the screens says so and has nothing to open', (tester) async {
      await pumpLocation(tester, older: true);
      expect(rowWords(tester), 'This hub is older than the kitchen screens: update it (sudo hubctl update)');
      await tester.tap(find.byKey(const ValueKey('kitchen-screens')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('kitchen-minutes-save')), findsNothing);
    });
  });
}
