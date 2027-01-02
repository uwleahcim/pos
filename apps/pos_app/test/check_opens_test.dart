import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/local_order.dart' show LocalLine;
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/order_ops.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'every_look.dart' show Look, Scene, phone, tabletSide, theNight, tonightAt;
import 'hub.dart';
import 'opens_test.dart' show homeHasRead, opened, standing, until;
import 'pin_no_hub_test.dart' show deviceLetters;

/// How a check opens (docs/nothing-shifts.md, "How a screen opens"): the screen opened most, and always from the
/// list of checks or the floor map, which know already whose check it is. Its name, its buttons and the seats
/// stand there from the first frame; its dishes and their sum come with one trip to the hub, and with them
/// whatever hangs on the check.
void main() {
  const linda = '7815550142';
  const eggRoll = 'e:dinner:1:EGGROLL'; // the dish's button in the menu

  Map<String, dynamic> dish(String item, double rank, {bool fired = false, int? place, String? course}) => {
    'item': item,
    'qty': 1,
    'seat': ?place,
    'course': ?course,
    'status': 'active',
    'fired': fired,
    'rank': rank,
  };

  /// A check of three dishes: on two seats and in two courses at a table, in no bag or in two ([bagged]) to go.
  Map<String, dynamic> order(
    String id,
    Map<String, dynamic> fields, {
    List<Map<String, dynamic>> allergies = const [],
    String status = 'open',
    List<String>? seated,
    bool bagged = false,
    String? due,
  }) {
    final table = fields.containsKey('table');
    final placed = table || bagged;
    return {
      'order_id': id,
      'status': status,
      'fields': fields,
      'lines': {
        'L1': dish('Egg Roll', 1, fired: table, place: placed ? 1 : null, course: table ? '1' : null),
        'L2': dish('Orange Beef', 2, place: placed ? 1 : null, course: table ? '2' : null),
        'L3': dish('Hot Tea', 3, place: placed ? 2 : null, course: table ? '2' : null),
      },
      'fired': <String, dynamic>{},
      'allergies': allergies,
      'seated': ?seated,
      'due': ?due,
    };
  }

  Map<String, dynamic> atTable([Map<String, dynamic> more = const {}]) => {
    'table': 'A7',
    'guests': 4,
    'order_type': 'dine_in',
    ...more,
  };

  Map<String, dynamic> toGo([Map<String, dynamic> more = const {}]) => {
    'order_type': 'takeout',
    'order_no': 62,
    'channel': 'counter',
    'stage': 'new',
    'promised_at': tonightAt(19, 30),
    'quoted_minutes': 20,
    'locale': 'en',
    ...more,
  };

  /// What a hub of today says of every check beside its sums: it splits one, moves a dish to another, keeps a dish
  /// back from a fire, marks one tax exempt and knows the bags of a to-go order.
  const hubDoes = {'checks': <Object>[], 'moves': true, 'on_hold': true, 'exempts': true, 'bags': true};

  /// What the hub's check says of [lines] dishes at eight dollars.
  Map<String, dynamic> check(int lines) => {
    'lines': [
      for (final (n, item) in const ['Egg Roll', 'Orange Beef', 'Hot Tea'].take(lines).indexed)
        {'line_id': 'L${n + 1}', 'item': item, 'name': item, 'qty': 1, 'total': '8.00', 'discount': '0.00'},
    ],
    'subtotal': '24.00',
    'tax_lines': [
      {'name': 'Tax', 'rate_pct': '7.00', 'amount': '1.68'},
    ],
    'tax': '1.68',
    'total': '25.68',
    'due': '25.68',
    ...hubDoes,
  };

  /// A guest the restaurant knows: a note, a tag and points.
  Map<String, dynamic> known() => {
    'phone': linda,
    'known': true,
    'name': 'Linda Chen',
    'note': 'no MSG',
    'tags': ['VIP'],
    'orders': 3,
    'points': 240,
    'recent': <dynamic>[],
  };

  Widget screen(Terminal t, {String id = 'o1', Changed? opening}) => OrderScreen(
    api: t.api,
    outbox: t.outbox,
    photos: t.photos,
    orderId: id,
    session: t.session,
    opening: opening,
    coursing: t.api.coursingHeld ?? Coursing.defaults,
    seats: t.api.seatsHeld ?? true,
    now: () => theNight().millisecondsSinceEpoch,
  );

  /// Every kind of check, each with what hangs on it, on a hub that keeps a waitlist ([Hub.parties]).
  final kinds = <String, void Function(Hub hub)>{
    'a walk-in\'s table': (hub) => hub.orders.add(order('o1', atTable())),
    'a table with an allergy told': (hub) => hub.orders.add(
      order(
        'o1',
        atTable(),
        allergies: [
          {
            'seat': 2,
            'allergens': ['peanut'],
            'note': 'severe',
          },
        ],
      ),
    ),
    'a table with a party from the book': (hub) => hub
      ..orders.add(order('o1', atTable(), seated: ['Chen']))
      ..ringTags = {
        linda: ['VIP'],
      }
      ..parties = [
        Hub.waitParty('p1', 'Chen', 4, atMs: tonightAt(18), phone: linda, note: 'Window table, birthday')
          ..addAll({'status': 'seated', 'order_id': 'o1', 'seated_ms': tonightAt(18, 10)}),
      ],
    'a table whose guest left a number': (hub) => hub
      ..orders.add(order('o1', atTable({'phone': '781 555 0142', 'customer_name': 'Linda'})))
      ..customers[linda] = known(),
    'a bar tab': (hub) => hub.orders.add(order('o1', {'order_type': 'dine_in', 'tab': true, 'customer_name': 'Lee'})),
    'a bar tab with a number': (hub) => hub
      ..orders.add(order('o1', {'order_type': 'dine_in', 'tab': true, 'customer_name': 'Lee', 'phone': '781 555 0142'}))
      ..customers[linda] = known(),
    'a counter order': (hub) => hub.orders.add(order('o1', toGo())),
    'a phone order of somebody known': (hub) => hub
      ..orders.add(order('o1', toGo({'channel': 'phone', 'customer_name': 'Linda', 'phone': '781 555 0142'})))
      ..customers[linda] = known()
      ..textThreads = []
      ..calls!['o1'] = [Hub.recorded('c1', tonightAt(18, 40), opened: true)],
    'an order in bags': (hub) => hub.orders.add(
      order(
        'o1',
        toGo({
          'bag_names': {'2': 'Office'},
        }),
        bagged: true,
      ),
    ),
    'a delivery for later': (hub) => hub.orders.add(
      order(
        'o1',
        toGo({
          'channel': 'phone',
          'customer_name': 'Linda',
          'phone': '781 555 0142',
          'handover': 'delivery',
          'address': '12 Elm St, Winchester',
          'for_later': true,
        }),
      ),
    ),
    'an order for later that is paid already': (hub) => hub
      ..orders.add(
        order('o1', toGo({'customer_name': 'Linda', 'for_later': true, 'promised_at': tonightAt(20)}), due: '0.00'),
      )
      ..check = {...check(3), 'due': '0.00'},
    'a check that is closed': (hub) => hub.orders.add(order('o1', atTable(), status: 'closed')),
  };

  /// What the terminal has read before: the home screen's part, and what a check opened earlier says of the hub.
  Future<void> workedOn(Terminal t) => Future.wait([
    homeHasRead(t),
    t.api.listOrders(within: const Duration(hours: 24)), // (the closed ones too, for the one that is)
    t.api.check('earlier'),
    t.api.orderCalls('earlier'),
  ]);

  for (final look in <Look>[phone, tabletSide]) {
    testWidgets('nothing on a check steps aside as it opens, whatever hangs on it: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      for (final MapEntry(key: name, value: fill) in kinds.entries) {
        final scene = Scene(
          name,
          screen,
          fill: (hub) {
            hub
              ..parties = []
              ..check = check(3);
            fill(hub);
          },
        );
        final off = await opened(tester, scene, look, before: workedOn);
        if (off.isNotEmpty) found[name] = off;
      }
      expect(found, isEmpty, reason: found.entries.map((e) => '${e.key}:\n  ${e.value.join('\n  ')}').join('\n'));
    });
  }

  const trip = Duration(milliseconds: 10); // to the hub and back

  /// A terminal that has worked for a while on a hub with [kind] of check, and the way to that hub.
  Future<(Terminal, Near)> worked(WidgetTester tester, String kind) async {
    final near = Near();
    final t = await terminal(tester, near: near);
    near.hub
      ..parties = []
      ..check = check(3);
    kinds[kind]!(near.hub);
    await until(tester, workedOn(t));
    near.asked.clear();
    return (t, near);
  }

  Future<void> open(WidgetTester tester, Widget screen) =>
      tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: screen));

  /// The hub's answers to what was asked so far are here, and drawn.
  Future<void> answered(WidgetTester tester) async {
    await tester.pump(trip);
    await tester.pump();
  }

  /// The screen is left, and what it still asked for is answered.
  Future<void> leave(WidgetTester tester) async {
    await stop(tester);
    await tester.pump(const Duration(seconds: 3));
  }

  /// What the bar calls the check.
  Finder title(String words) =>
      find.descendant(of: find.byKey(const ValueKey('order-title')), matching: find.textContaining(words));

  final note = find.textContaining('no MSG');

  /// A dish more, as a tap in the menu writes it.
  (String, Map<String, dynamic>) wontons() => addLineOp(
    lineId: 'L9',
    item: 'Wonton Soup',
    qty: 1,
    course: '1',
    request: const {'variant_id': 'WS:pint', 'entry_id': 'dinner:9', 'selections': <dynamic>[]},
  );

  testWidgets('one trip to the hub, and the check is whole: its dishes, their sum and what is known of its guest', (
    tester,
  ) async {
    final (t, near) = await worked(tester, 'a table whose guest left a number');
    await open(tester, screen(t));
    expect(title('Table A7'), findsOneWidget);
    expect(find.text('Egg Roll'), findsNothing);
    await answered(tester);
    expect(find.text('Egg Roll'), findsWidgets);
    expect(find.textContaining('25.68'), findsWidgets);
    expect(note, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    final twice = near.asked.where((path) => near.asked.where((other) => other == path).length > 1).toSet();
    expect(twice, isEmpty, reason: 'asked for with what the list says, and again with the check');
    await leave(tester);
  });

  testWidgets('a to-go order offers all it has from the first frame', (tester) async {
    final (t, _) = await worked(tester, 'an order for later that is paid already');
    await open(tester, screen(t));
    for (final words in ['Allergy', 'Pickup', 'Bags', 'Send', 'Discount']) {
      expect(find.text(words), findsOneWidget, reason: words);
    }
    expect(find.text('Pay & send'), findsNothing, reason: 'the list says that nothing is due');
    await leave(tester);
  });

  testWidgets('what is kept about the customer is waited for where it takes longer than the check', (tester) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    near.took = (path) => path.startsWith('/customers') ? const Duration(milliseconds: 150) : trip;
    await open(tester, screen(t));
    final menu = find.byType(MenuPanel);
    await answered(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(menu, findsNothing, reason: 'the line about the customer would push it down');
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump();
    expect(menu, findsOneWidget);
    expect(note, findsOneWidget);
    await leave(tester);
  });

  testWidgets('an answer about the customer that this app cannot read keeps nobody from the check', (tester) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    near.hub.customers[linda] = {
      ...known(),
      'note': ['no MSG'],
    };
    await open(tester, screen(t));
    await answered(tester);
    expect(find.text('Egg Roll'), findsWidgets);
    await leave(tester);
  });

  testWidgets('a check that was left with a dish just sent does not come back with that dish alone', (tester) async {
    final (t, near) = await worked(tester, 'a walk-in\'s table');
    await t.outbox.addAll(
      'o1',
      [wontons()],
      known: {'L9': const LocalLine(unitPrice: '4.50').toJson()},
    ); // (as a screen does)
    await tester.pump(trip);
    await tester.pump(trip);
    expect(t.outbox.pendingOps, isEmpty, reason: 'the hub has it, and this screen has not read the check since');
    await open(tester, screen(t));
    expect(find.text('Wonton Soup'), findsNothing, reason: 'one dish of four, and its price for the sum');
    expect(title('Table A7'), findsOneWidget);
    near.hub.orders.single['lines']['L9'] = dish('Wonton Soup', 4, course: '1');
    await answered(tester);
    expect(find.text('Wonton Soup'), findsWidgets);
    expect(find.text('Egg Roll'), findsWidgets);
    await leave(tester);
  });

  testWidgets('and its lines are waited for as any other\'s are', (tester) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    await t.outbox.addAll('o1', [wontons()]);
    await tester.pump(trip);
    await tester.pump(trip);
    near.took = (_) => const Duration(milliseconds: 100);
    await open(tester, screen(t));
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(MenuPanel), findsNothing, reason: 'the line about the customer would push it down');
    await answered(tester);
    expect(find.byType(MenuPanel), findsOneWidget);
    expect(note, findsOneWidget);
    await leave(tester);
  });

  testWidgets('a dish rung in before the check was read shows at the tap, and nothing known of the check goes', (
    tester,
  ) async {
    final (t, near) = await worked(tester, 'a table with an allergy told');
    near.took = (path) => path.startsWith('/orders/o1') ? const Duration(seconds: 1) : trip;
    await open(tester, screen(t));
    await answered(tester); // the menu
    if (find.byKey(const ValueKey(eggRoll)).evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('s:dinner/apps')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    final told = find.textContaining('severe'), menu = find.byType(MenuPanel);
    final onCheck = find.descendant(of: find.byKey(const ValueKey('check-list')), matching: find.text('Egg roll'));
    expect(told, findsOneWidget);
    expect(onCheck, findsNothing);
    final there = tester.getRect(menu);
    await tester.tap(find.byKey(const ValueKey(eggRoll)));
    await tester.pump();
    expect(onCheck, findsOneWidget);
    expect(told, findsOneWidget, reason: 'what the list of checks knows of it stands until the check is here');
    expect(tester.getRect(menu), there);
    await tester.pump(const Duration(seconds: 1));
    await leave(tester);
  });

  testWidgets('what is done to a check is offered at once, and waits until the check was read', (tester) async {
    final (t, near) = await worked(tester, 'a walk-in\'s table');
    near.took = (path) => path.startsWith('/orders/o1') ? const Duration(milliseconds: 500) : trip;
    await open(tester, screen(t));
    await answered(tester);
    final close = find.widgetWithText(TextButton, 'Close');
    expect(close, findsOneWidget);
    final there = tester.getRect(close);
    final focus = Focus.of(tester.element(find.descendant(of: close, matching: find.text('Close'))));
    await tester.tap(close, warnIfMissed: false);
    await tester.pump();
    expect(t.outbox.localOps('o1'), isEmpty, reason: 'a check that nobody here has seen yet was closed');
    focus.requestFocus(); // (as Tab does)
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(t.outbox.localOps('o1'), isEmpty, reason: 'closed with the keyboard');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Egg Roll'), findsWidgets);
    expect(tester.getRect(close), there);
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await answered(tester); // (money is owed on it: the hub is asked what a close needs first)
    expect([for (final op in t.outbox.localOps('o1')) op['kind']], ['close']);
    await leave(tester);
  });

  testWidgets('a seat is picked and an allergy told from the first frame', (tester) async {
    final (t, _) = await worked(tester, 'a walk-in\'s table');
    await open(tester, screen(t));
    final second = find.widgetWithText(ChoiceChip, '2');
    await tester.tap(second);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(second).selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('allergy-chip')));
    await answered(tester);
    expect(find.text('Seat 2 cannot have'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(second).selected, isTrue, reason: 'the check came, and the seat stays picked');
    await tester.pumpAndSettle();
    await leave(tester);
  });

  testWidgets('a hub that takes its time is not waited for: the menu is there after 400 ms', (tester) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    near.took = (_) => const Duration(milliseconds: 1500);
    await open(tester, screen(t));
    final menu = find.byType(MenuPanel);
    await tester.pump(const Duration(milliseconds: 390));
    expect(menu, findsNothing, reason: 'the line about the customer would push it down');
    await tester.pump(trip);
    expect(menu, findsOneWidget);
    expect(note, findsNothing);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(note, findsOneWidget);
    await leave(tester);
  });

  testWidgets('a new order for a caller comes in one step with what is known of them', (tester) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    await open(
      tester,
      screen(
        t,
        id: 'new',
        opening: Changed([Fields.orderType('takeout'), Fields.channel('phone'), Fields.phone('(781) 555-0142')]),
      ),
    );
    final menu = find.byType(MenuPanel);
    expect(menu, findsNothing);
    expect(note, findsNothing);
    await answered(tester);
    expect(menu, findsOneWidget);
    expect(note, findsWidgets);
    expect(near.asked.where((path) => path.startsWith('/orders/new')), isEmpty, reason: 'no hub has it yet');
    await leave(tester);
  });

  testWidgets('with no hub in reach nothing is waited for: the order of a call that is picked up is there at once', (
    tester,
  ) async {
    final (t, near) = await worked(tester, 'a phone order of somebody known');
    near.hub.down = true;
    await until(tester, t.api.listOrders().then<void>((_) {}, onError: (Object _) {}));
    await until(tester, t.api.listOrders().then<void>((_) {}, onError: (Object _) {}));
    expect(t.api.connection.value.isOnline, isFalse);
    await open(
      tester,
      screen(
        t,
        id: 'new',
        opening: Changed([Fields.orderType('takeout'), Fields.channel('phone'), Fields.phone('(781) 555-0142')]),
      ),
    );
    expect(find.byType(MenuPanel), findsOneWidget);
    await leave(tester);
  });

  testWidgets('one for nobody known is there at once: nothing is waited for', (tester) async {
    final (t, _) = await worked(tester, 'a counter order');
    await open(
      tester,
      screen(t, id: 'new', opening: Changed([Fields.orderType('takeout'), Fields.channel('counter')])),
    );
    expect(find.byType(MenuPanel), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a new order has the button for its bags from its first frame, before any hub has it', (tester) async {
    final (t, _) = await worked(tester, 'a counter order');
    await open(
      tester,
      screen(t, id: 'new', opening: Changed([Fields.orderType('takeout'), Fields.channel('counter')])),
    );
    expect(find.text('Bags'), findsOneWidget, reason: 'it came in before "Pickup" once the first dish was sent');
    await leave(tester);
  });

  testWidgets('a to-go order keeps the button for its bags where nobody says what it comes to', (tester) async {
    final (t, near) = await worked(tester, 'a counter order');
    near.hub.failsOn.add('/orders/o1/check');
    await open(tester, screen(t));
    expect(find.text('Bags'), findsOneWidget);
    final pickup = tester.getTopLeft(find.text('Pickup'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Egg Roll'), findsWidgets);
    expect(find.text('Bags'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Pickup')), pickup);
    await leave(tester);
  });

  testWidgets('a check on no list here says nothing of itself until it was read', (tester) async {
    final (t, near) = await worked(tester, 'a walk-in\'s table');
    near.hub.orders.add(order('o2', atTable({'table': 'B2'}), status: 'closed'));
    await open(tester, screen(t, id: 'o2'));
    expect(find.text('Order'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '2'), findsNothing);
    expect(find.byType(MenuPanel), findsNothing, reason: 'a closed check has none');
    await answered(tester); // the check
    await answered(tester); // and then who sits there
    expect(title('Table B2 · closed'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('an allergen the menu names since is offered on the check that is open', (tester) async {
    final (t, near) = await worked(tester, 'a walk-in\'s table');
    near.hub.allergens = [
      ...near.hub.allergens!,
      {'code': 'kiwi', 'name': 'Kiwi'},
    ];
    await open(tester, screen(t));
    await answered(tester);
    await tester.tap(find.byKey(const ValueKey('allergy-chip')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Kiwi'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the home screen hands over the check as it has it, and what the menu names was read before', (
    tester,
  ) async {
    final near = Near();
    final t = await terminal(tester, near: near);
    t.hub
      ..orders.add(order('o1', atTable()))
      ..parties = []
      ..check = check(3);
    t.settings.opensOn = Settings.listOfChecks;
    await open(
      tester,
      OrdersScreen(
        api: t.api,
        outbox: t.outbox,
        settings: t.settings,
        session: t.session,
        camera: NoCamera(),
        photos: t.photos,
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    near.took = (path) => path == '/menu/allergens' ? const Duration(milliseconds: 100) : trip;
    await tester.tap(find.byKey(const ValueKey('order-row:o1')));
    final check1 = find.byType(OrderScreen);
    for (var ms = 0; ms < 200 && check1.evaluate().isEmpty; ms += 10) {
      await tester.pump(trip);
    }
    expect(tester.widget<OrderScreen>(check1).known?.table, 'A7');
    expect(title('Table A7'), findsOneWidget);
    expect(find.byKey(const ValueKey('allergy-chip')), findsOneWidget, reason: 'the seats would step right as it came');
    await tester.pumpAndSettle();
    await leave(tester);
  });

  group('with letters as wide as a device\'s,', () {
    setUpAll(deviceLetters);

    for (final (name, opening) in [
      ('a new table', Changed([Fields.orderType('dine_in'), Fields.table('B2'), Fields.guests(2)])),
      ('a new to-go order', Changed([Fields.orderType('takeout'), Fields.channel('counter')])),
    ]) {
      testWidgets('$name has every button of a check with its first dish: none steps aside as the hub answers', (
        tester,
      ) async {
        final (t, near) = await worked(tester, 'a counter order');
        await open(tester, screen(t, id: 'new', opening: opening));
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.byKey(const ValueKey('s:dinner/apps')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // the hub that takes the dish says of its check what it says of every one
        near.hub
          ..sellsNewAt = '3.50'
          ..check = null
          ..retold = (path, body) => path == '/orders/new/check'
              ? jsonEncode({...jsonDecode(body) as Map<String, dynamic>, ...hubDoes})
              : body;
        near.took = (_) => const Duration(milliseconds: 1500);
        await tester.tap(find.byKey(const ValueKey('e:dinner:1:EGGROLL')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500)); // the dish is on the check, and its motion is over
        final before = standing(tester).places;
        expect(near.asked.where((path) => path == '/orders/new/check'), isEmpty);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 1000));
        }
        expect(near.asked, contains('/orders/new/check'));
        expect(find.text('updating'), findsNothing, reason: 'the hub gave the check');
        final after = standing(tester).places;
        expect(after.keys, contains('#split'));
        expect([
          for (final MapEntry(key: id, value: here) in after.entries)
            if (before[id] case final was? when (here.topLeft - was.topLeft).distance > 0.6) '$id from $was to $here',
        ], isEmpty);
        near.took = (_) => trip;
        await leave(tester);
      });
    }
  });
}
