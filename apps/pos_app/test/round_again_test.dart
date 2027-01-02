import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/dish_names.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/rounds.dart';
import 'package:pos_app/screens/landed.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/round_sheet.dart';
import 'package:pos_app/session.dart';

import 'hub.dart';
import 'lot_test.dart' show dataOf;
import 'seat_move_test.dart' show said, tap;
import 'tabs_test.dart' show tab, toGo;

/// "Same round again" on the Fire button's menu (docs/round-again.md): the drinks a check had last are rung in once
/// more, with their seats, choices and notes, to wait on the check or to go at once. What makes a round is in
/// rounds_test.dart.

/// 8:37 PM, on the clock of the screen.
final now = DateTime(2026, 11, 16, 20, 37).millisecondsSinceEpoch;
const minute = 60000;

const amy = Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');

Map<String, dynamic> _tile(
  String item,
  String name, {
  String tax = 'alcohol',
  String? zh,
  String? course,
  bool out = false,
}) => {
  'entry_id': 'm:$item',
  'item': item,
  'name': name,
  'second_name': ?zh,
  'tax_class': tax,
  'course': ?course,
  'variants': [
    {
      'variant_id': '$item:regular',
      'name': 'Regular',
      'price': '6.50',
      'price_source': 'variant_base',
      'status': out ? 'sold_out' : 'available',
    },
  ],
  'contains': <String>[],
  'tags': <String>[],
  'has_options': false,
  'needs_choice': false,
};

Map<String, dynamic> _menu(String code, String name, List<Map<String, dynamic>> dishes) => {
  'menu': code,
  'name': name,
  'priority': 0,
  'sections': [
    {'section_id': '$code/all', 'name': 'All', 'entries': dishes, 'sections': <dynamic>[]},
  ],
};

/// The menus: two dishes and a Coke to eat with, and the drinks on a menu of their own, the Coke among them. [out]
/// are sold out, and with [course] the drinks are served in it.
Map<String, dynamic> barMenus({Set<String> out = const {}, String? course}) => {
  'menus': [
    _menu('food', 'Food', [
      _tile('EGGROLL', 'Egg Roll', tax: 'prepared_food'),
      _tile('DUCK', 'Peking Duck', tax: 'prepared_food'),
      _tile('COKE', 'Coke', tax: 'prepared_food', course: course),
    ]),
    _menu('drinks', 'Drinks', [
      for (final (item, name, zh) in const [
        ('TSING', 'Tsingtao', '青岛啤酒'),
        ('MAITAI', 'Mai Tai', null),
        ('ZOMBIE', 'Zombie', null),
      ])
        _tile(item, name, zh: zh, course: course, out: out.contains(item)),
      _tile('COKE', 'Coke', tax: 'prepared_food', course: course, out: out.contains('COKE')),
    ]),
  ],
};

/// A line of the check, priced by the hub: the dish [item], sent [ago] minutes before 8:37 PM, or waiting.
Map<String, dynamic> dish(
  String item,
  String name, {
  int? ago,
  int qty = 1,
  int? seat,
  String? course,
  String note = '',
  String? zh,
  List<int>? checks,
  String status = 'active',
  bool onHold = false,
  List<Map<String, String>> choices = const [],
  Map<String, Object?> more = const {},
}) => {
  'item': name,
  'qty': qty,
  'seat': seat,
  'course': ?course,
  'status': status,
  'fired': ago != null,
  if (ago != null) 'sent_ms': now - ago * minute,
  'note': note,
  'on_hold': onHold,
  'checks': ?checks,
  'request': {'variant_id': '$item:regular', 'entry_id': 'm:$item', 'selections': choices},
  'priced': {
    'item': item,
    'entry_id': 'm:$item',
    'unit_price': '6.50',
    'name': name,
    if (zh != null) 'names': {'en': name, 'zh': zh},
  },
  'by': 'Ben',
  'by_id': 's2',
  ...more,
};

/// The lines of a check, in the order they were rung in.
Map<String, dynamic> lines(List<Map<String, dynamic>> dishes) => {
  for (final (n, dish) in dishes.indexed) 'L${n + 1}': {...dish, 'rank': n + 1},
};

/// Linda's tab: a beer and a cocktail 38 minutes ago, two beers and a Zombie 12 minutes ago, and a plate to eat
/// beside them.
List<Map<String, dynamic>> evening() => [
  dish('TSING', 'Tsingtao', ago: 38, zh: '青岛啤酒'),
  dish('MAITAI', 'Mai Tai', ago: 38),
  dish('TSING', 'Tsingtao', ago: 12, qty: 2, zh: '青岛啤酒'),
  dish('ZOMBIE', 'Zombie', ago: 12, note: 'light ice'),
  dish('EGGROLL', 'Egg Roll', ago: 12),
];

Map<String, dynamic> lindasTab(List<Map<String, dynamic>> dishes) => tab('o1', 'Linda', lines: lines(dishes));

/// Table 12, a party of four.
Map<String, dynamic> table12(List<Map<String, dynamic>> dishes, {Map<String, Object?> more = const {}}) => {
  'order_id': 'o1',
  'status': 'open',
  'fields': {'table': '12', 'guests': 4, 'order_type': 'dine_in', ...more},
  'lines': lines(dishes),
  'fired': <String, dynamic>{},
};

/// The screen of [order], with Amy signed in; [fromTables], opened from there, for a test that leaves it.
Future<Terminal> pump(
  WidgetTester tester,
  Map<String, dynamic> order, {
  Map<String, dynamic>? menu,
  Size? size,
  bool chinese = false,
  bool fromTables = false,
  Terminal? on,
}) async {
  final t = on ?? await terminal(tester);
  if (size != null) tester.view.physicalSize = size;
  t.session.staff = amy;
  t.hub
    ..menu = menu ?? barMenus()
    ..orders.clear()
    ..orders.add(order)
    ..check = {
      'lines': [
        for (final MapEntry(:key, :value) in (order['lines'] as Map<String, dynamic>).entries)
          {
            'line_id': key,
            'name': (value as Map)['item'],
            'qty': value['qty'],
            'total': '6.50',
            'unit_price': '6.50',
            // the Coke is food to the tax, as on the real menu: only the menu it stands on makes it a drink
            'tax_class': const {'Coke', 'Egg Roll', 'Peking Duck'}.contains(value['item'])
                ? 'prepared_food'
                : 'alcohol',
            'modifiers': [
              for (final choice in (value['request'] as Map?)?['selections'] as List? ?? const [])
                {
                  'label': const {'none': 'No ice'}[(choice as Map)['option_id']] ?? choice['option_id'],
                },
            ],
          },
      ],
      'subtotal': '26.00',
      'tax_rate_pct': '7.00',
      'tax': '1.82',
      'total': '27.82',
      'moves': true,
      'on_hold': true,
    };
  final screen = DishLanguage(
    chinese: chinese,
    child: OrderScreen(
      api: t.api,
      outbox: t.outbox,
      photos: t.photos,
      orderId: 'o1',
      session: t.session,
      now: () => now,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: !fromTables
          ? screen
          : Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
                child: const Text('the tables'),
              ),
            ),
    ),
  );
  if (fromTables) await tester.tap(find.text('the tables'));
  await tester.pumpAndSettle();
  return t;
}

/// A device that was started again while no hub answers: what it has of the menu is its own copy.
class _StartedAgain extends PosApi {
  _StartedAgain(super.settings, {super.client});

  @override
  (int, Menus)? menusHeld({String channel = 'pos', String locale = 'en'}) => null;

  @override
  Future<(int, Menus)> menus({String channel = 'pos', String locale = 'en'}) async => (3, Menus.fromJson(barMenus()));
}

/// The list of rounds alone, over nothing, on a screen of [size] with the letters [type] times as large. [waiting]
/// dishes go along with any of its drinks.
Future<void> pumpList(
  WidgetTester tester,
  List<Map<String, dynamic>> dishes, {
  required Size size,
  required double type,
  int waiting = 0,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final order = Order.fromJson(lindasTab(dishes));
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModalBottomSheet<RoundAgain>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            useSafeArea: true,
            builder: (_) => RoundSheet(
              rounds: roundsOf(order.activeLines, isDrink: (_) => true),
              nameOf: (line) => line.item,
              wordsOf: (line) => ['seat ${line.seat ?? 1}', if (line.note.isNotEmpty) line.note],
              alongside: (picked) => picked.isEmpty ? 0 : waiting,
              nowMs: now,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tap(tester, find.text('open'));
}

Finder key(String name) => find.byKey(ValueKey(name));
Finder inside(String name, Finder what) => find.descendant(of: key(name), matching: what);

/// The line of the Fire button's menu that has the last round again.
Finder get again => key('round-again');

Future<void> openFire(WidgetTester tester) => tap(tester, find.byTooltip('Fire'));

Future<void> openRounds(WidgetTester tester) async {
  await openFire(tester);
  await tap(tester, again);
}

/// What the words under "Same round again" are.
String named(WidgetTester tester) => tester.widgetList<Text>(inside('round-again', find.byType(Text))).last.data!;

/// How many of the drink [id] the list has picked, and null while it is not: lit, with its minus, and told so to a
/// screen reader, or none of the three.
int? picked(WidgetTester tester, String id) {
  final row = key('round-drink:$id');
  final count = tester.widgetList<Text>(inside('round-drink:$id', find.byType(Text))).first.data!.replaceAll('×', '');
  final told = tester.widget<Semantics>(find.ancestor(of: row, matching: find.byType(Semantics)).first).properties;
  final lit = tester.widget<Ink>(row).decoration != null;
  expect(
    (find.byKey(ValueKey('round-fewer:$id')).evaluate().isNotEmpty, told.value == '$count picked'),
    (lit, lit),
    reason: '$id, which says ${told.value}',
  );
  return lit ? int.parse(count) : null;
}

/// What a button of the list reads: the last of its words, which stand in the room of the longest it may say.
String reads(WidgetTester tester, String button) =>
    tester.widgetList<Text>(inside(button, find.byType(Text))).last.data!;

/// The two buttons at the foot of the list, as they read.
(String, String) foot(WidgetTester tester) => (reads(tester, 'round-add'), reads(tester, 'round-fire'));

/// What each of the lines [ops] ring in, without the id the screen made for it.
List<Map<String, dynamic>> rungIn(List<Map<String, dynamic>> ops) => [
  for (final op in ops)
    if (op['kind'] == 'add_line') {...dataOf(op)}..remove('line_id'),
];

Map<String, dynamic> asked(String item, {List<Map<String, String>> choices = const []}) => {
  'variant_id': '$item:regular',
  'entry_id': 'm:$item',
  'selections': choices,
};

void main() {
  testWidgets('the Fire menu names the last round of a tab, and the list opens with that round picked', (tester) async {
    await pump(tester, lindasTab(evening()));
    await openFire(tester);
    expect(inside('round-again', find.text('Same round again')), findsOneWidget);
    expect(named(tester), '2 × Tsingtao, Zombie');

    await tap(tester, again);
    expect(key('round-sheet'), findsOneWidget);
    expect(inside('round:0', find.text('Sent 20:25, 12 min ago')), findsOneWidget);
    expect(inside('round:1', find.text('Sent 19:59, 38 min ago')), findsOneWidget);
    expect(key('round:2'), findsNothing); // the egg roll is no drink, and of no round
    expect(inside('round-sheet', find.text('Egg Roll')), findsNothing);
    expect(
      [
        for (final id in const ['L3', 'L4', 'L1', 'L2']) picked(tester, id),
      ],
      [2, 1, null, null],
    );
    expect(inside('round-drink:L4', find.text('light ice')), findsOneWidget); // (a tab has no seats to name)
    expect(foot(tester), ('Add 3', 'Add 3 and fire'));
    await stop(tester);
  });

  testWidgets('"Add 3 and fire" rings the round in as it was and sends it, in one change', (tester) async {
    final t = await pump(tester, lindasTab(evening()));
    await openRounds(tester);
    await tap(tester, key('round-fire'));

    expect(key('round-sheet'), findsNothing);
    expect(t.hub.batches, hasLength(1)); // one change: the bar gets one ticket
    final ops = t.hub.batches.single;
    expect(ops.map((op) => op['kind']), ['add_line', 'add_line', 'fire']);
    expect(rungIn(ops), [
      {'item': 'Tsingtao', 'qty': 2, 'by': 'Amy', 'by_id': 's1', 'request': asked('TSING')},
      {
        'item': 'Zombie',
        'qty': 1,
        'by': 'Amy', // who rang it in now, not who did before
        'by_id': 's1',
        'note': 'light ice',
        'request': asked('ZOMBIE'),
      },
    ]);
    expect(dataOf(ops.last), {'course': '*'});
    expect(said(tester), 'Same round again: 3 dishes fired.');

    // it is the last round now, and the one before stands under it
    await openRounds(tester);
    for (final n in const [0, 1, 2]) {
      expect(inside('round:$n', find.text('Tsingtao')), findsOneWidget);
    }
    expect(inside('round:0', find.text('Zombie')), findsOneWidget);
    expect(inside('round:1', find.text('Zombie')), findsOneWidget);
    expect(inside('round:2', find.text('Mai Tai')), findsOneWidget);
    expect(foot(tester), ('Add 3', 'Add 3 and fire'));
    await stop(tester);
  });

  testWidgets('"Add 3" leaves the drinks to wait on the check like any dish just rung in', (tester) async {
    final t = await pump(tester, lindasTab(evening()));
    await openRounds(tester);
    await tap(tester, key('round-add'));

    expect(t.hub.batches.single.map((op) => op['kind']), ['add_line', 'add_line']);
    expect(said(tester), 'Same round again: 3 dishes added.');
    expect(find.text('Fire (2 to send)'), findsOneWidget);

    // what waits went to nobody yet: the last round is the one before it still
    await openFire(tester);
    expect(named(tester), '2 × Tsingtao, Zombie');
    await tap(tester, again);
    expect(key('round:2'), findsNothing);
    expect(foot(tester), ('Add 3', 'Add 3 and fire all 6')); // the three that wait go along, and it says so
    await stop(tester);
  });

  testWidgets('a tap is one more of a drink, the minus one fewer, and none of it is not had again', (tester) async {
    final t = await pump(tester, lindasTab(evening()));
    await openRounds(tester);
    final name = tester.getTopLeft(inside('round-drink:L1', find.text('Tsingtao')));
    await tap(tester, key('round-drink:L4')); // two Zombies now
    await tap(tester, key('round-fewer:L3')); // and one beer
    expect((picked(tester, 'L3'), picked(tester, 'L4')), (1, 2));
    await tap(tester, key('round-fewer:L3')); // no beer after all
    expect(picked(tester, 'L3'), isNull);
    expect(inside('round-drink:L3', find.text('2×')), findsOneWidget); // it says how many were sent again
    expect(key('round-fewer:L3'), findsNothing);

    // a drink of a round before: as many as were sent then, and one more
    await tap(tester, key('round-drink:L1'));
    expect(picked(tester, 'L1'), 1);
    expect(tester.getTopLeft(inside('round-drink:L1', find.text('Tsingtao'))), name); // nothing moved for its minus
    await tap(tester, key('round-drink:L1'));
    expect(foot(tester), ('Add 4', 'Add 4 and fire'));

    await tap(tester, key('round-fire'));
    expect(
      [for (final line in rungIn(t.hub.batches.single)) (line['item'], line['qty'])],
      [('Zombie', 2), ('Tsingtao', 2)],
    );
    await stop(tester);
  });

  testWidgets('a drink of an older round comes with as many as were sent then, and no drink goes past 99', (
    tester,
  ) async {
    await pump(
      tester,
      lindasTab([
        dish('TSING', 'Tsingtao', ago: 38, qty: 3),
        dish('ZOMBIE', 'Zombie', ago: 12),
        dish('MAITAI', 'Mai Tai', ago: 12, qty: 99), // the wedding next door
      ]),
    );
    await openRounds(tester);
    await tap(tester, key('round-drink:L1'));
    expect(picked(tester, 'L1'), 3);
    await tap(tester, key('round-drink:L1'));
    expect(picked(tester, 'L1'), 4);
    await tap(tester, key('round-drink:L3'));
    expect(picked(tester, 'L3'), 99);
    await stop(tester);
  });

  testWidgets('a round is picked whole or put back with its own button, and with nothing picked nothing goes', (
    tester,
  ) async {
    final t = await pump(tester, lindasTab(evening()));
    await openRounds(tester);
    String button(int n) => reads(tester, 'round-all:$n');
    expect((button(0), button(1)), ('Put back', 'Pick all'));
    await tap(tester, key('round-drink:L3')); // three beers of the last round

    await tap(tester, key('round-all:1'));
    expect(
      [
        for (final id in const ['L3', 'L4', 'L1', 'L2']) picked(tester, id),
      ],
      [3, 1, 1, 1],
    );
    expect((button(0), button(1)), ('Put back', 'Put back'));

    await tap(tester, key('round-all:0'));
    expect(
      [
        for (final id in const ['L3', 'L4', 'L1', 'L2']) picked(tester, id),
      ],
      [null, null, 1, 1],
    );
    await tap(tester, key('round-drink:L4')); // half of it picked: the button picks the rest, and leaves that one
    await tap(tester, key('round-drink:L4'));
    expect(button(0), 'Pick all');
    await tap(tester, key('round-all:0'));
    expect((picked(tester, 'L3'), picked(tester, 'L4')), (2, 2));

    await tap(tester, key('round-all:0'));
    await tap(tester, key('round-all:1'));
    expect(foot(tester), ('Add', 'Add and fire'));
    for (final button in const ['round-add', 'round-fire']) {
      expect(tester.widget<ButtonStyleButton>(key(button)).onPressed, isNull);
    }
    await tester.tapAt(const Offset(20, 20)); // and away: nobody picked
    await tester.pumpAndSettle();
    expect(key('round-sheet'), findsNothing);
    expect(t.hub.batches, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await stop(tester);
  });

  testWidgets("at a table each drink keeps its seat and its course, and only the drinks' course is fired", (
    tester,
  ) async {
    const ice = [
      {'group_id': 'ice', 'option_id': 'none'},
    ];
    final t = await pump(
      tester,
      table12([
        dish('MAITAI', 'Mai Tai', ago: 25, seat: 1, course: 'drinks'),
        dish('COKE', 'Coke', ago: 25, seat: 3, course: 'drinks', choices: ice),
        dish('TSING', 'Tsingtao', ago: 25, course: 'drinks'),
        dish('DUCK', 'Peking Duck', course: '2'), // waits, and goes on waiting
        dish('EGGROLL', 'Egg Roll', ago: 20, seat: 1, course: '1'),
      ]),
    );
    await openFire(tester);
    expect(named(tester), 'Tsingtao, Mai Tai, Coke'); // the table's own first, then by seat
    await tap(tester, again);
    expect(inside('round-drink:L3', find.text('table')), findsOneWidget);
    expect(inside('round-drink:L1', find.text('seat 1')), findsOneWidget);
    expect(inside('round-drink:L2', find.text('seat 3 · No ice')), findsOneWidget);
    expect(foot(tester), ('Add 3', 'Add 3 and fire'));
    await tap(tester, key('round-fire'));

    final ops = t.hub.batches.single;
    expect(
      [
        for (final line in rungIn(ops)) [line['item'], line['seat'], line['course'], line['request']],
      ],
      [
        ['Tsingtao', null, 'drinks', asked('TSING')],
        ['Mai Tai', 1, 'drinks', asked('MAITAI')],
        ['Coke', 3, 'drinks', asked('COKE', choices: ice)],
      ],
    );
    expect(
      [
        for (final op in ops)
          if (op['kind'] == 'fire') dataOf(op),
      ],
      [
        {'course': 'drinks'},
      ],
    );
    await stop(tester);
  });

  testWidgets('what waits in the same course goes along, and the button counts it; what is on hold stays', (
    tester,
  ) async {
    await pump(
      tester,
      table12([
        dish('TSING', 'Tsingtao', ago: 25, seat: 1, course: 'drinks'),
        dish('MAITAI', 'Mai Tai', ago: 25, seat: 2, course: '1'), // rung in under the appetizers
        dish('ZOMBIE', 'Zombie', qty: 2, seat: 3, course: 'drinks'),
        dish('COKE', 'Coke', seat: 4, course: 'drinks', onHold: true),
        dish('EGGROLL', 'Egg Roll', qty: 4, course: '1'),
        dish('DUCK', 'Peking Duck', course: '2'),
      ]),
    );
    await openRounds(tester);
    expect(foot(tester), ('Add 2', 'Add 2 and fire all 8')); // the Zombies and the egg rolls: two courses
    await tap(tester, key('round-fewer:L2'));
    expect(foot(tester), ('Add 1', 'Add 1 and fire all 3'));
    await tap(tester, key('round-fewer:L1'));
    expect(foot(tester), ('Add', 'Add and fire'));
    await stop(tester);
  });

  testWidgets('the check goes to the drinks that came onto it, and on a phone its count says so', (tester) async {
    final long = [
      dish('TSING', 'Tsingtao', ago: 12),
      for (var n = 1; n <= 30; n++) dish('EGGROLL', 'Egg Roll $n', ago: 12),
    ];
    await pump(tester, lindasTab(long));
    expect(find.text('Egg Roll 1').hitTestable(), findsOneWidget);
    expect(find.text('Egg Roll 30').hitTestable(), findsNothing);
    await openRounds(tester);
    await tap(tester, key('round-add'));
    expect(find.text('Egg Roll 30').hitTestable(), findsOneWidget); // the new beer stands under it
    expect(find.text('Egg Roll 1').hitTestable(), findsNothing);
    await stop(tester);

    await pump(tester, lindasTab(evening()), size: const Size(390, 844));
    Arrival? landing() => tester.widget<Landed>(find.byType(Landed).first).landing;
    await tap(tester, find.byKey(const ValueKey('check-tab-count')));
    expect(landing(), isNull);
    await openRounds(tester);
    await tap(tester, key('round-add'));
    expect(landing(), isNotNull);
    await stop(tester);
  });

  testWidgets('on a screen that goes back to sign-in after a send, a round that was fired is one', (tester) async {
    final t = await terminal(tester);
    await t.settings.saveSignOutAfterSend(true);
    await pump(tester, lindasTab(evening()), on: t, fromTables: true);
    await openRounds(tester);
    await tap(tester, key('round-add'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(t.session.signedIn, isTrue); // nothing was sent yet: whoever it is goes on

    await tap(tester, find.text('the tables'));
    await openRounds(tester);
    await tap(tester, key('round-fire'));
    expect(t.session.signedIn, isTrue); // not while the check is up
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(t.session.signedIn, isFalse);
    await stop(tester);
  });

  testWidgets('a round that went in two courses is fired in both', (tester) async {
    final t = await pump(
      tester,
      table12([
        dish('TSING', 'Tsingtao', ago: 25, seat: 1, course: 'drinks'),
        dish('MAITAI', 'Mai Tai', ago: 25, seat: 2, course: '1'),
      ]),
    );
    await openRounds(tester);
    await tap(tester, key('round-fire'));
    expect(
      [
        for (final op in t.hub.batches.single)
          if (op['kind'] == 'fire') dataOf(op)['course'],
      ],
      ['drinks', '1'],
    );
    await stop(tester);
  });

  testWidgets('what is on hold stays back from a round that goes in two courses as well', (tester) async {
    final check = table12([
      dish('TSING', 'Tsingtao', ago: 25, seat: 1, course: 'drinks'),
      dish('MAITAI', 'Mai Tai', ago: 25, seat: 2, course: '1'),
      dish('EGGROLL', 'Egg Roll', course: '1', onHold: true),
      dish('COKE', 'Coke', seat: 4, course: 'drinks', onHold: true),
      dish('DUCK', 'Peking Duck', course: '2', onHold: true),
    ]);
    final before = Order.fromJson(check); // (the pretend hub writes on the check it is given)
    final t = await pump(tester, check);
    await openRounds(tester);
    expect(foot(tester), ('Add 2', 'Add 2 and fire')); // none of the three goes along
    await tap(tester, key('round-fire'));
    final ops = t.hub.batches.single;
    // the first fire ends every hold of the check: what the second would send is on hold again before it
    expect(
      [
        for (final op in ops)
          if (op['kind'] != 'add_line')
            (op['kind'], dataOf(op)['course'] ?? dataOf(op)['line_id'], dataOf(op)['on_hold']),
      ],
      [('fire', 'drinks', null), ('set_line', 'L3', true), ('fire', '1', null)],
    );
    // as the hub reads it, and this screen until it answers: the two drinks went, and the holds are over
    final read = withLocalOps(before, ops).lines;
    expect(
      [
        for (final line in read)
          if (!line.fired) line.item,
      ],
      ['Egg Roll', 'Coke', 'Peking Duck'],
    );
    expect([
      for (final line in read)
        if (line.onHold) line.item,
    ], isEmpty);
    await stop(tester);
  });

  testWidgets('a drink of a tab that sat down goes in the course the menu serves it in, whatever is picked', (
    tester,
  ) async {
    final t = await pump(tester, {
      ...table12(
        [dish('TSING', 'Tsingtao', ago: 25), dish('ZOMBIE', 'Zombie', ago: 25)],
        more: {'customer_name': 'Linda'},
      ),
    }, menu: barMenus(course: 'drinks'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Entrees').hitTestable());
    await openRounds(tester);
    await tap(tester, key('round-fire'));
    final ops = t.hub.batches.single;
    expect([for (final line in rungIn(ops)) line['course']], ['drinks', 'drinks']);
    expect(dataOf(ops.last), {'course': 'drinks'});
    await stop(tester);
  });

  testWidgets('a drink that is sold out is shown with its 86, and the rest of the round is had without it', (
    tester,
  ) async {
    final t = await pump(tester, lindasTab(evening()), menu: barMenus(out: {'TSING'}));
    await openRounds(tester);
    expect(inside('round-drink:L3', find.text('86')), findsOneWidget);
    expect((picked(tester, 'L3'), picked(tester, 'L4')), (null, 1));
    expect(key('round-all:0'), findsNothing); // one drink of it is left to pick: a tap on it does
    await tap(tester, key('round-drink:L3'));
    expect(picked(tester, 'L3'), isNull);
    expect(foot(tester), ('Add 1', 'Add 1 and fire'));
    await tap(tester, key('round-fire'));
    expect([for (final line in rungIn(t.hub.batches.single)) line['item']], ['Zombie']);
    expect(said(tester), 'Same round again: 1 dish fired.');
    await stop(tester);
  });

  testWidgets('a drink with something on it that is sold out is not had again, and one without it is', (tester) async {
    Map<String, String> lime([String? word]) => {'group_id': 'fruit', 'option_id': 'fruit:lime', 'prefix': ?word};
    final t = await pump(
      tester,
      lindasTab([
        dish('MAITAI', 'Mai Tai', ago: 12, choices: [lime()]),
        dish('ZOMBIE', 'Zombie', ago: 12, choices: [lime('no')]),
      ]),
      menu: {
        ...barMenus(),
        'choices': [
          {'option_id': 'fruit:lime', 'name': 'Lime', 'group': 'Fruit', 'status': 'sold_out', 'until': null},
        ],
      },
    );
    await openRounds(tester);
    expect(inside('round-drink:L1', find.text('86')), findsOneWidget);
    expect(inside('round-drink:L2', find.text('86')), findsNothing);
    expect((picked(tester, 'L1'), picked(tester, 'L2')), (null, 1));
    await tap(tester, key('round-fire'));
    expect([for (final line in rungIn(t.hub.batches.single)) line['item']], ['Zombie']);
    await stop(tester);
  });

  testWidgets('what ran out while the check was up is known as the Fire menu opens', (tester) async {
    final t = await pump(tester, lindasTab(evening()), size: const Size(390, 844));
    await tap(tester, find.byKey(const ValueKey('check-tab-count'))); // the check alone: no menu is up to follow it
    t.hub.menu = barMenus(out: {'ZOMBIE'});
    await openRounds(tester);
    expect(inside('round-drink:L4', find.text('86')), findsOneWidget);
    expect(picked(tester, 'L4'), isNull);
    await stop(tester);
  });

  testWidgets('a check that had no drinks has no round: not food, nor a drink voided, moved away or still to go', (
    tester,
  ) async {
    await pump(
      tester,
      table12([
        dish('EGGROLL', 'Egg Roll', ago: 25, course: '1'),
        dish('TSING', 'Tsingtao', ago: 25, course: 'drinks', status: 'void'),
        dish('ZOMBIE', 'Zombie', ago: 25, course: 'drinks', status: 'removed'),
        dish('MAITAI', 'Mai Tai', course: 'drinks'),
      ]),
    );
    await openFire(tester);
    expect(find.text('Fire everything'), findsOneWidget);
    expect(again, findsNothing);
    await stop(tester);
  });

  testWidgets('a drink the old register typed in has nothing to ring it in by, and is left out', (tester) async {
    await pump(
      tester,
      lindasTab([
        {...dish('ZOMBIE', 'Zombie', ago: 12)}..remove('request'),
        dish('TSING', 'Tsingtao', ago: 12),
      ]),
    );
    await openFire(tester);
    expect(named(tester), 'Tsingtao');
    await stop(tester);
  });

  testWidgets('a to-go order has no round, and neither has a check that is closed', (tester) async {
    await pump(tester, {...toGo('o1', 'Lee', 7), 'lines': lines(evening())});
    expect(find.byTooltip('Fire'), findsNothing);
    await stop(tester);
    await pump(tester, {...lindasTab(evening()), 'status': 'closed'});
    expect(find.byTooltip('Fire'), findsNothing);
    await stop(tester);
  });

  testWidgets('a check that was closed on another screen while the list was up takes nothing', (tester) async {
    final t = await pump(tester, lindasTab(evening()));
    await openRounds(tester);
    t.hub.orders.single['status'] = 'closed';
    await tester.pump(const Duration(seconds: 3)); // the check is read again
    await tester.pumpAndSettle();
    await tap(tester, key('round-fire'));
    expect(t.hub.batches, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await stop(tester);
  });

  testWidgets('a round of a split table goes back on the checks it was put on', (tester) async {
    final t = await pump(
      tester,
      table12(
        [
          dish('TSING', 'Tsingtao', ago: 25, seat: 1, course: 'drinks', checks: [2]),
          dish('ZOMBIE', 'Zombie', ago: 25, seat: 2, course: 'drinks', checks: [1, 2]),
          dish('MAITAI', 'Mai Tai', ago: 25, seat: 3, course: 'drinks'),
        ],
        more: {
          'split': {'by': 'seat'},
        },
      ),
    );
    await openRounds(tester);
    await tap(tester, key('round-add'));
    final rung = rungIn(t.hub.batches.single);
    expect(
      [for (final line in rung) line['checks']],
      [
        [2],
        [1, 2],
        null,
      ],
    );
    expect(rung.last.containsKey('checks'), isFalse); // the split's own rule places it
    await stop(tester);
  });

  testWidgets('what only belonged to the first one stays with it: a comp, points, more of a dish, an offer', (
    tester,
  ) async {
    final t = await pump(
      tester,
      lindasTab([
        dish(
          'TSING',
          'Tsingtao',
          ago: 12,
          more: {'more_of': 'L9', 'went_with': 'DUCK', 'replaces': 'L8', 'modified_after_fire': true},
        ),
      ]),
    );
    await openRounds(tester);
    await tap(tester, key('round-add'));
    expect(rungIn(t.hub.batches.single), [
      {'item': 'Tsingtao', 'qty': 1, 'by': 'Amy', 'by_id': 's1', 'request': asked('TSING')},
    ]);
    await stop(tester);
  });

  testWidgets('a bottle whose price and name were typed in is had again at that price, under that name', (
    tester,
  ) async {
    final bottle = {...asked('WINE'), 'price': '85.00', 'name': 'Barolo 2010'};
    final t = await pump(
      tester,
      lindasTab([
        dish('WINE', 'Barolo 2010', ago: 12, more: {'request': bottle}),
      ]),
    );
    await openRounds(tester);
    await tap(tester, key('round-add'));
    expect(rungIn(t.hub.batches.single), [
      {'item': 'Barolo 2010', 'qty': 1, 'by': 'Amy', 'by_id': 's1', 'request': bottle},
    ]);
    await stop(tester);
  });

  testWidgets('beers rung in one by one stand once on the list, and are rung in one by one again', (tester) async {
    final t = await pump(
      tester,
      lindasTab([
        dish('TSING', 'Tsingtao', ago: 12),
        dish('TSING', 'Tsingtao', ago: 12),
        dish('ZOMBIE', 'Zombie', ago: 12),
      ]),
    );
    await openRounds(tester);
    expect((picked(tester, 'L1'), picked(tester, 'L3')), (2, 1));
    expect(key('round-drink:L2'), findsNothing);
    await tap(tester, key('round-drink:L1')); // three now
    await tap(tester, key('round-add'));
    expect(
      [for (final line in rungIn(t.hub.batches.single)) (line['item'], line['qty'])],
      [('Tsingtao', 1), ('Tsingtao', 2), ('Zombie', 1)],
    );
    expect(said(tester), 'Same round again: 4 dishes added.');
    await stop(tester);
  });

  testWidgets('somebody who reads the dishes in Chinese reads the drinks so here', (tester) async {
    final t = await pump(tester, lindasTab(evening()), chinese: true);
    await openFire(tester);
    expect(named(tester), '2 × 青岛啤酒, Zombie');
    await tap(tester, again);
    expect(inside('round-drink:L3', find.text('青岛啤酒')), findsOneWidget);
    await tap(tester, key('round-add'));
    expect(rungIn(t.hub.batches.single).first['item'], 'Tsingtao'); // what it is recorded as
    await stop(tester);
  });

  testWidgets('with no hub answering a round is had again all the same, and is the last one at once', (tester) async {
    final t = await pump(tester, lindasTab(evening()));
    t.hub.down = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await openRounds(tester);
    await tap(tester, key('round-drink:L4'));
    await tap(tester, key('round-fire'));
    expect(said(tester), 'Same round again: 4 dishes fired.');
    expect(t.hub.batches, isEmpty);
    expect(t.outbox.localOps('o1').map((op) => op['kind']), ['add_line', 'add_line', 'fire']);

    await openFire(tester);
    expect(named(tester), '2 × Tsingtao, 2 × Zombie');
    await tap(tester, again);
    expect(inside('round:0', find.textContaining('just now')), findsOneWidget);
    await tap(tester, key('round-drink:${t.outbox.localOps('o1').first['data']['line_id']}')); // its own new line
    expect(foot(tester), ('Add 5', 'Add 5 and fire'));
    await stop(tester);
    t.outbox.dispose(); // it would try the hub again in three seconds
  });

  testWidgets('a device started again during an outage still knows a Coke for a drink, from its own copy', (
    tester,
  ) async {
    final made = await terminal(tester);
    final api = _StartedAgain(made.settings, client: MockClient(made.hub.handle))..offThread = atOnce;
    final session = Session(api);
    final t = Terminal(
      made.hub,
      api,
      Outbox(api, made.settings, store: MemoryStore()),
      PhotoQueue(api, made.settings, NoCamera(), session, store: MemoryStore()),
      session,
      made.settings,
    );
    List<Map<String, dynamic>> drinks() => [dish('ZOMBIE', 'Zombie', ago: 12), dish('COKE', 'Coke', ago: 12)];
    await pump(tester, lindasTab(drinks()), on: t); // the check was read, and then the hub went
    await stop(tester);
    t.hub.down = true;
    await expectLater(api.menuRevision(), throwsA(isA<ApiException>()));

    await pump(tester, lindasTab(drinks()), on: t);
    await openFire(tester);
    expect(named(tester), 'Zombie, Coke');
    await stop(tester);
    t.outbox.dispose();
  });

  testWidgets('where no menu can be read at all a drink is known by its tax, and a Coke is not', (tester) async {
    await pump(
      tester,
      lindasTab([dish('ZOMBIE', 'Zombie', ago: 12), dish('COKE', 'Coke', ago: 12)]),
      menu: {'menus': <dynamic>[]},
    );
    await openFire(tester);
    expect(named(tester), 'Zombie');
    await stop(tester);
  });

  testWidgets('with the largest letters on the smallest phone the buttons stay in reach and nothing is cut', (
    tester,
  ) async {
    await pumpList(
      tester,
      [
        for (var seat = 1; seat <= 8; seat++)
          dish('MAITAI', 'Mai Tai, the one with two umbrellas', ago: 25, seat: seat),
      ],
      size: const Size(320, 568),
      type: 1.6,
      waiting: 4,
    );
    expect(tester.takeException(), isNull);
    expect(foot(tester), ('Add 8', 'Add 8 and fire all 12'));
    for (final name in const ['round-add', 'round-fire']) {
      final box = tester.getRect(key(name));
      expect((box.left, box.right, box.bottom <= 568, box.height >= 44), (16, 304, true, true), reason: name);
    }
    final list = tester.getRect(inside('round-sheet', find.byType(SingleChildScrollView)));
    expect(list.height, greaterThan(120)); // there is a list left to read over them
    await tester.scrollUntilVisible(key('round-drink:L8'), 80, scrollable: find.byType(Scrollable).last);
    await tap(tester, key('round-drink:L8'));
    expect(foot(tester).$1, 'Add 9');
    await stop(tester);
  });

  testWidgets('the buttons, the rounds and their drinks keep their places whatever is picked', (tester) async {
    for (final (size, type, waiting, abreast) in const [
      (Size(320, 568), 1.3, 0, false),
      (Size(320, 568), 1.3, 5, false),
      (Size(390, 844), 1.0, 0, false), // (the letters of a test are wider than a phone's)
      (Size(390, 844), 1.0, 5, false),
      (Size(480, 800), 1.0, 0, true),
      (
        Size(480, 800),
        1.0,
        5,
        false,
      ), // "Add 16 and fire all 21" has more to say, and that room is known from the start
      (Size(844, 390), 1.0, 5, true),
      (Size(1440, 900), 1.0, 5, true),
    ]) {
      await pumpList(tester, evening(), size: size, type: type, waiting: waiting);
      List<Rect> places() => [
        for (final name in const ['round-add', 'round-fire', 'round:0', 'round:1', 'round-drink:L3', 'round-drink:L2'])
          tester.getRect(key(name)),
      ];
      final before = places();
      // next to each other where the longest they come to fits, one under the other where it does not
      final [add, fire, ...] = before;
      expect(abreast ? fire.left > add.right && fire.top == add.top : fire.top > add.bottom, isTrue, reason: '$size');
      // (the letters of a test are all as wide, so what a round's button says next is looked for, not measured)
      expect(inside('round-all:1', find.text('Put back')), findsOneWidget);
      final last = find.byKey(const ValueKey('round-drink:L3'));
      for (var n = 0; n < 12; n++) {
        await tester.tap(last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final all = waiting == 0 ? '' : ' all ${16 + waiting}';
      expect(foot(tester), ('Add 16', 'Add 16 and fire$all'));
      expect(places(), before, reason: '$size, letters $type: 16 picked');
      await tester.ensureVisible(key('round-all:0'));
      await tap(tester, key('round-all:0'));
      await tester.ensureVisible(key('round-drink:L3'));
      await tester.pumpAndSettle();
      expect(foot(tester), ('Add', 'Add and fire'));
      expect(
        [for (final box in places()) box.size],
        [for (final box in before) box.size],
        reason: '$size: none picked',
      );
      await stop(tester);
    }
  });

  testWidgets('a name does not step aside when its drink is picked, however long it is', (tester) async {
    const name = 'Scorpion Bowl for Two or More Guests';
    await pumpList(
      tester,
      [for (var n = 10; n <= name.length; n++) dish('SCORPION', name.substring(0, n), ago: 12, seat: n)],
      size: const Size(390, 1800),
      type: 1,
    );
    List<double> rows() => [for (var n = 1; n <= name.length - 9; n++) tester.getSize(key('round-drink:L$n')).height];
    final picked = rows();
    expect(picked.toSet(), hasLength(greaterThan(1))); // some names take two lines
    await tap(tester, key('round-all:0'));
    expect(foot(tester).$1, 'Add');
    expect(rows(), picked);
    await stop(tester);
  });

  testWidgets('a screen reader hears each drink as a button, with what it is, who it is for and whether it is picked', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, table12([dish('ZOMBIE', 'Zombie', ago: 12, seat: 2, course: 'drinks', note: 'light ice')]));
    await openRounds(tester);
    SemanticsNode node() => tester.getSemantics(key('round-drink:L1'));
    expect(node().label.replaceAll('\n', ' '), contains('1× Zombie seat 2 · light ice'));
    expect(node().flagsCollection.isButton, isTrue);
    expect(node().value, '1 picked');
    // another tap is one more, and not the way back: it says how many, never that it is selected
    expect(node().flagsCollection.isSelected, Tristate.none);
    await tap(tester, key('round-drink:L1'));
    expect(node().value, '2 picked');
    await tap(tester, key('round-fewer:L1'));
    await tap(tester, key('round-fewer:L1'));
    expect(node().value, 'not picked');
    handle.dispose();
    await stop(tester);
  });
}
