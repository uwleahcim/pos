import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/face_signin.dart';
import 'package:pos_app/guest_display.dart';
import 'package:pos_app/idle_lock.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/guest_display_dialog.dart';
import 'package:pos_app/screens/guest_display_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/moment.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/pickup_board_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'phone_test.dart' show FakeStack;

/// The guest display (docs/guest-display.md): a device linked to another screen shows, while nobody is
/// signed in on it, the order open on that screen as the bill would say it, turned to the customer. The
/// screen where the order is taken says which order it has open; the display reads what the hub makes of it.

/// A counter order as the hub words it for a guest: two dishes, one with choices.
Map<String, dynamic> counterOrder({
  String id = 'o7',
  List<Map<String, dynamic>>? lines,
  String total = '42.80',
  List<Map<String, dynamic>> paid = const [],
  String? due,
  bool paidInFull = false,
}) => {
  'order_id': id,
  'where': 'Order #7',
  'detail': 'Linda',
  'lines':
      lines ??
      [
        {'qty': 2, 'name': 'Jasmine Tea', 'amount': '20.00', 'notes': <dynamic>[]},
        {
          'qty': 1,
          'name': "General Gao's Chicken (Qt)",
          'amount': '20.00',
          'notes': [
            {'text': 'Brown rice +1.00', 'depth': 0},
            {'text': 'Spicy mayo', 'depth': 1},
          ],
        },
      ],
  'sums': [
    {'label': 'Subtotal', 'amount': '40.00'},
    {'label': 'Sales tax 7%', 'amount': '2.80'},
  ],
  'total': total,
  'paid': paid,
  'due': due,
  'paid_in_full': paidInFull,
};

/// The same order paid in cash, with the change.
Map<String, dynamic> paidOrder() => counterOrder(
  paid: [
    {'label': 'Paid cash', 'amount': '-42.80'},
    {'label': '50.00 handed over, 7.20 change', 'amount': ''},
  ],
  due: '0.00',
  paidInFull: true,
);

/// The tips the hub suggests for the counter order: 18%, 20% and 25% of its 40.00 before tax.
Map<String, dynamic> tipsOf40() => {
  'base': 'before_tax',
  'of': '40.00',
  'rows': [
    {'percent': 18, 'amount': '7.20'},
    {'percent': 20, 'amount': '8.00'},
    {'percent': 25, 'amount': '10.00'},
  ],
};

/// The same tips where the guest taps one, with a "No tip" button or without.
Map<String, dynamic> tapTips({bool noTip = true, List<int> percents = const [18, 20, 25]}) => {
  'base': 'before_tax',
  'of': '40.00',
  'rows': [
    for (final percent in percents) {'percent': percent, 'amount': (40 * percent / 100).toStringAsFixed(2)},
  ],
  'tap': true,
  'no_tip': noTip,
};

/// A tea to go, where a percentage would be cents: the hub suggests dollar amounts.
Map<String, dynamic> smallOrder({bool tap = true}) => {
  ...counterOrder(lines: [dish(1, 'Jasmine Tea', '3.50')], total: '3.75'),
  'sums': [
    {'label': 'Subtotal', 'amount': '3.50'},
    {'label': 'Sales tax 7%', 'amount': '0.25'},
  ],
  'tips': {
    'base': 'before_tax',
    'of': '3.50',
    'rows': [
      {'percent': null, 'amount': '1.00'},
      {'percent': null, 'amount': '2.50'},
      {'percent': null, 'amount': '3.00'},
    ],
    'tap': tap,
    'no_tip': false,
  },
};

/// A hub that does with a tap what the real one does: the tip goes on the check, "No tip" puts the
/// suggestions away, Change brings them back.
void takesTaps(Hub hub, {Map<String, dynamic>? tips}) {
  final offered = tips ?? tapTips();
  hub.onGuestTap = (tap) {
    final id = tap['order_id'] as String;
    if (tap['change'] == true) {
      hub.guestViews[id] = {...counterOrder(id: id), 'tips': offered};
    } else if (tap['none'] == true) {
      hub.guestViews[id] = {
        ...counterOrder(id: id),
        'tip': {'amount': null},
      };
    } else {
      final amount = (40 * (tap['percent'] as int) / 100).toStringAsFixed(2);
      hub.guestViews[id] = {
        ...counterOrder(id: id, total: (42.8 + double.parse(amount)).toStringAsFixed(2)),
        'sums': [
          {'label': 'Subtotal', 'amount': '40.00'},
          {'label': 'Tip', 'amount': amount},
          {'label': 'Sales tax 7%', 'amount': '2.80'},
        ],
        'tip': {'amount': amount},
      };
    }
    return 200;
  };
}

/// The setting as the hub keeps it once the app saved it.
Map<String, dynamic> rulesKept({
  bool tips = false,
  List<int> percents = const [18, 20, 25],
  List<int> roundUps = const [],
  String base = 'before_tax',
  bool tap = false,
  bool noTip = false,
  String under = '10.00',
  List<String> amounts = const ['1.00', '2.00', '3.00'],
  Map<String, dynamic> devices = const {},
}) => {
  'tips': tips,
  'tip_percents': percents,
  'tip_round_ups': roundUps,
  'tip_base': base,
  'tip_tap': tap,
  'no_tip': noTip,
  'small_under': under,
  'small_amounts': amounts,
  'devices': devices,
};

/// One display's own set, as it is saved inside the setting.
Map<String, dynamic> ownKept({
  bool tips = false,
  List<int> percents = const [18, 20, 25],
  List<int> roundUps = const [],
  String base = 'before_tax',
  bool tap = false,
  bool noTip = false,
  String under = '10.00',
  List<String> amounts = const ['1.00', '2.00', '3.00'],
}) => rulesKept(
  tips: tips,
  percents: percents,
  roundUps: roundUps,
  base: base,
  tap: tap,
  noTip: noTip,
  under: under,
  amounts: amounts,
)..remove('devices');

/// The hub knows whose order this is: what to call them, and whether they have been here before.
void known(Hub hub, String name, {bool back = false, String order = 'o7'}) =>
    hub.guestHosts[order] = {'name': name, 'back': back};

Map<String, dynamic> dish(int qty, String name, String amount) => {
  'qty': qty,
  'name': name,
  'amount': amount,
  'notes': <dynamic>[],
};

/// The screen `mac1` has this order open, and the hub words it for a guest like this.
void opens(Hub hub, Map<String, dynamic> view, {String screen = 'mac1'}) {
  hub.screenShows(screen, view['order_id'] as String);
  hub.guestViews[view['order_id'] as String] = view;
}

/// The screen `mac1` went back to its list of checks: it has no order open.
void leaves(Hub hub, {String screen = 'mac1'}) => hub.screenShows(screen, null);

Future<Terminal> pumpDisplay(WidgetTester tester, {Size? size, void Function(Hub hub)? hub}) async {
  final t = await terminal(tester);
  hub?.call(t.hub);
  if (size != null) tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      home: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300)); // the greeting has made way for what was read
  return t;
}

/// Takes the display's timers down with the screen, so no test leaves one running.
Future<void> away(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

/// The next time the display asks by itself (it does every two seconds while no feed tells it).
Future<void> nextRead(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Every word on the screen, top to bottom.
List<String> words(WidgetTester tester) => [
  for (final text in find.bySubtype<Text>().evaluate())
    if ((text.widget as Text).data case final said? when said.isNotEmpty) said,
];

String note(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('guest-note'))).data!;

void main() {
  group('what the hub answers', () {
    test('an order as a guest reads it', () {
      final view = GuestDisplay.fromJson({
        'of': 'mac1',
        'known': true,
        'head': ['China Sky', 'Winchester'],
        'showing': 'o7',
        'order': paidOrder(),
      });
      expect((view.name, view.showing, view.known), ('China Sky', 'o7', true));
      final order = view.order!;
      expect(
        (order.where, order.detail, order.total, order.due, order.paidInFull),
        ('Order #7', 'Linda', '42.80', '0.00', true),
      );
      expect(
        [for (final line in order.lines) (line.qty, line.name, line.amount)],
        [(2, 'Jasmine Tea', '20.00'), (1, "General Gao's Chicken (Qt)", '20.00')],
      );
      expect(order.lines.last.notes, [(text: 'Brown rice +1.00', depth: 0), (text: 'Spicy mayo', depth: 1)]);
      expect(
        [for (final row in order.sums) (row.label, row.amount)],
        [('Subtotal', '40.00'), ('Sales tax 7%', '2.80')],
      );
      expect(
        [for (final row in order.paid) (row.label, row.amount)],
        [('Paid cash', '-42.80'), ('50.00 handed over, 7.20 change', '')],
      );
    });

    test('nothing open, and a restaurant that never gave its name', () {
      final view = GuestDisplay.fromJson({'of': 'mac1', 'known': false, 'head': <dynamic>[], 'showing': null});
      expect((view.name, view.showing, view.order, view.left, view.known), ('', null, null, null, false));
    });

    test('the order the screen left, and whether it is paid', () {
      final view = GuestDisplay.fromJson({
        'of': 'mac1',
        'head': ['China Sky'],
        'showing': null,
        'order': null,
        'left': {'order_id': 'o7', 'paid_in_full': true},
      });
      expect(view.left, (orderId: 'o7', paidInFull: true, name: ''));
      expect(GuestDisplay.fromJson({'of': 'mac1', 'left': null}).left, isNull);
      final named = GuestDisplay.fromJson({
        'of': 'mac1',
        'left': {'order_id': 'o7', 'paid_in_full': true, 'name': 'Linda'},
      });
      expect(named.left, (orderId: 'o7', paidInFull: true, name: 'Linda'));
    });

    test('whose order it is, and how they are greeted', () {
      GuestDisplay of(Object? guest) => GuestDisplay.fromJson({'of': 'mac1', 'showing': 'o7', 'guest': guest});
      expect(of({'name': 'Linda', 'back': true}).guest, (name: 'Linda', back: true));
      expect(of(null).guest, isNull); // nobody to name, or a hub older than the greeting
      expect(guestGreeting((name: 'Linda', back: true)), 'Welcome back, Linda');
      expect(guestGreeting((name: 'Linda', back: false)), 'Welcome, Linda');
      expect(guestGreeting((name: 'Mr. Wong', back: true)), 'Welcome back, Mr. Wong');
      // a number that ordered before with no name on it: known, and not named
      expect(guestGreeting((name: '', back: true)), 'Welcome back');
      expect(guestGreeting((name: '', back: false)), '');
      expect(guestGreeting(null), '');
    });

    test('the tips the hub suggests', () {
      final order = GuestDisplay.fromJson({
        'of': 'mac1',
        'showing': 'o7',
        'order': {...counterOrder(), 'tips': tipsOf40()},
      }).order!;
      final tips = order.tips!;
      expect((tips.base, tips.of), ('before_tax', '40.00'));
      expect(tips.rows, [
        (percent: 18, roundUp: null, to: null, amount: '7.20'),
        (percent: 20, roundUp: null, to: null, amount: '8.00'),
        (percent: 25, roundUp: null, to: null, amount: '10.00'),
      ]);
      expect(tips.basis, r'On $40.00 before tax');
      expect(
        GuestTips.fromJson({
          'base': 'after_tax',
          'of': '42.80',
          'rows': [
            {'percent': 20, 'amount': '8.56'},
          ],
        })!.basis,
        r'On the total of $42.80',
      );
      // none suggested: the location turned it off, a gratuity is on the check, an older hub
      expect(GuestDisplay.fromJson({'of': 'mac1', 'showing': 'o7', 'order': counterOrder()}).order!.tips, isNull);
      expect(GuestTips.fromJson({'base': 'before_tax', 'of': '40.00', 'rows': <dynamic>[]}), isNull);
    });

    test('what the location set for its guest displays', () {
      const start = GuestDisplayRules();
      expect((start.tips, start.base), (false, 'before_tax'));
      expect(start.percents, [18, 20, 25]);
      expect(start.summary, 'No tip is suggested');
      final rules = GuestDisplayRules.fromJson({
        'tips': true,
        'tip_percents': [15, 20],
        'tip_base': 'after_tax',
      });
      expect((rules.tips, rules.base), (true, 'after_tax'));
      expect(rules.percents, [15, 20]);
      expect(rules.summary, 'Suggests a tip of 15% and 20% of the total');
      expect(rules.roundUps, isEmpty); // a hub from before round-ups
      final rounding = GuestDisplayRules.fromJson({
        ...rulesKept(tips: true, percents: [20]),
        'tip_round_ups': [1, 5],
      });
      expect(rounding.roundUps, [1, 5]);
      expect(rounding.summary, r'Suggests a tip of 20% before tax, or rounding up to the next $1 and $5');
      expect(rounding.toJson(), rulesKept(tips: true, percents: [20], roundUps: [1, 5]));
      // a hub from before the newer rules: they are as a hub starts with them
      expect(rules.toJson(), rulesKept(tips: true, percents: [15, 20], base: 'after_tax'));
      expect((rules.tap, rules.noTip, rules.small), (false, false, true));
      expect(rules.smallAmounts, ['1.00', '2.00', '3.00']);
      // a display with rules of its own follows those, whatever the case of its name; another the location's
      final both = GuestDisplayRules.fromJson(
        rulesKept(
          tips: true,
          tap: true,
          under: '0.00',
          devices: {
            'ipad1': ownKept(tips: true, percents: [10], noTip: true),
          },
        ),
      );
      expect(both.small, isFalse);
      expect(both.of(' iPad1 ').percents, [10]);
      expect(both.of('bar').percents, [18, 20, 25]);
      expect(both.toJson()['devices'], {
        'ipad1': ownKept(tips: true, percents: [10], noTip: true),
      });
      expect(both.summary, 'Suggests a tip of 18%, 20% and 25% before tax, tapped by the guest; 1 display has its own');
      expect(
        const GuestDisplayRules(devices: {'a': GuestDisplayRules(), 'b': GuestDisplayRules()}).summary,
        'No tip is suggested; 2 displays have their own',
      );
      // a dollar amount as a button says it
      expect(
        (GuestTips.dollar('2.00'), GuestTips.dollar('2.50'), GuestTips.dollar('1,000.00')),
        (r'$2', r'$2.50', r'$1,000'),
      );
      expect(const GuestDisplayRules(tips: true).summary, 'Suggests a tip of 18%, 20% and 25% before tax');
      expect(GuestDisplayRules.listed([20]), '20%');
    });
    test('the letters a restaurant is known by, for the mark over its welcome', () {
      expect(monogram('China Sky'), 'CS');
      expect(monogram('Bamboo'), 'B');
      expect(monogram('  the golden   wok '), 'TG'); // its first two words, however it was typed
      expect(monogram('Salt & Pepper'), 'SP'); // a sign between them is not a word
      expect(monogram('8 Immortals'), '8I');
      expect(monogram('中华楼'), '中');
      expect(monogram('Élan'), 'É');
      expect(monogram(''), '');
      expect(monogram('& ...'), ''); // nothing to call it by: the mark is drawn without letters
    });
  });

  group('the screen', () {
    testWidgets('greets with the restaurant\'s name while no order is open', (tester) async {
      final t = await pumpDisplay(tester);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(words(tester), ['CS', 'China Sky', 'Welcome', 'Linked to mac1', 'Staff']);
      expect(t.hub.requests, contains('GET /guest-display?of=mac1&by=t1'));
      await away(tester);
    });

    testWidgets('greets without a name where the location never gave one', (tester) async {
      await pumpDisplay(tester, hub: (hub) => hub.guestHead = const []);
      expect(words(tester), ['Welcome', 'Linked to mac1', 'Staff']);
      await away(tester);
    });

    testWidgets('shows the order as the bill would say it, and nothing else', (tester) async {
      await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      expect(find.byKey(const ValueKey('guest-order')), findsOneWidget);
      expect(words(tester), [
        'Order #7 · Linda',
        '2',
        'Jasmine Tea',
        '20.00',
        '1',
        "General Gao's Chicken (Qt)",
        'Brown rice +1.00',
        'Spicy mayo',
        '20.00',
        'Subtotal',
        '40.00',
        'Sales tax 7%',
        '2.80',
        'Total',
        r'$42.80',
        'Linked to mac1',
        'Staff',
      ]);
      // nothing was paid: nothing is said about paying
      expect(find.byKey(const ValueKey('guest-due')), findsNothing);
      expect(find.byKey(const ValueKey('guest-paid-in-full')), findsNothing);
      await away(tester);
    });

    testWidgets('a dish rung in on the linked screen is on the display at its next read', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      expect(find.text('Crab Rangoon'), findsNothing);
      final more = counterOrder(total: '51.90');
      (more['lines'] as List).add(dish(1, 'Crab Rangoon', '8.50'));
      opens(t.hub, more);
      await nextRead(tester);
      expect(find.text('Crab Rangoon'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$51.90');
      await away(tester);
    });

    testWidgets('a hub with nothing new costs no redraw', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      final before = t.hub.unchanged;
      await nextRead(tester);
      await nextRead(tester);
      expect(t.hub.unchanged, before + 2); // answered "the one you have", twice
      expect(find.text('Jasmine Tea'), findsOneWidget);
      await away(tester);
    });

    testWidgets('part paid says what is due; paid in full says so, with the change', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) => opens(
          hub,
          counterOrder(
            paid: [
              {'label': 'Paid cash', 'amount': '-20.00'},
            ],
            due: '22.80',
          ),
        ),
      );
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-due'))).data, r'$22.80');
      expect(find.text('Paid cash'), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-paid-in-full')), findsNothing);
      opens(t.hub, paidOrder());
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-paid-in-full')), findsOneWidget);
      expect(find.text('Paid in full.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-paid-thanks'))).data, 'Thank you!');
      expect(find.text('50.00 handed over, 7.20 change'), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-due')), findsNothing);
      await away(tester);
    });

    testWidgets('a paid order that is left gets a thank you, then the next guest is greeted', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, paidOrder()));
      expect(find.byKey(const ValueKey('guest-order')), findsOneWidget);
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      expect(words(tester).take(3), ['Thank you!', 'We hope to see you again soon.', 'China Sky']);
      expect(find.text('Jasmine Tea'), findsNothing);
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      await away(tester);
    });

    testWidgets('an order paid and left in one tap is thanked for, though it was never seen paid', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      expect(find.byKey(const ValueKey('guest-paid-in-full')), findsNothing);
      // a card, or the exact cash: the payment closes the order screen, and the display reads once
      t.hub.guestViews['o7'] = paidOrder();
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      expect(find.text('Jasmine Tea'), findsNothing);
      // and once only: the reads after it greet
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 300));
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      await away(tester);
    });

    testWidgets('a payment that reaches the hub a moment after the order was left is still thanked for', (
      tester,
    ) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      t.hub.guestViews['o7'] = paidOrder(); // the payment and the word that the order was left are two calls
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      await away(tester);
    });

    testWidgets('an order paid long after it was left (from another screen) says nothing here', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      leaves(t.hub);
      await nextRead(tester);
      await tester.pump(const Duration(seconds: 6));
      t.hub.guestViews['o7'] = paidOrder();
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      await away(tester);
    });

    testWidgets('a paid order left for the next one, not yet rung up, is thanked for until its first dish', (
      tester,
    ) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, paidOrder()));
      t.hub.screenShows('mac1', 'o8'); // straight on to the next guest
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      opens(t.hub, counterOrder(id: 'o8', lines: [dish(1, 'Egg Roll', '2.50')], total: '2.68'));
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      expect(find.text('Egg Roll'), findsOneWidget);
      await away(tester);
    });

    testWidgets('a display that comes up after a paid order was left says no thank you for it', (tester) async {
      await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, paidOrder());
          leaves(hub);
        },
      );
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      await away(tester);
    });

    testWidgets('the next order cuts the thank you short', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, paidOrder()));
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      opens(t.hub, counterOrder(id: 'o8', lines: [dish(1, 'Egg Roll', '2.50')], total: '2.68'));
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      expect(find.text('Egg Roll'), findsOneWidget);
      await away(tester);
    });

    testWidgets('an order left unpaid just goes: no thank you', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-thanks')), findsNothing);
      await away(tester);
    });

    testWidgets('an order open on the linked screen with no dish yet still greets', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => hub.showing['mac1'] = 'o9');
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      // its first dish is rung in
      opens(t.hub, counterOrder(id: 'o9', lines: [dish(1, 'Egg Roll', '2.50')], total: '2.68'));
      await nextRead(tester);
      expect(find.text('Egg Roll'), findsOneWidget);
      await away(tester);
    });

    testWidgets('a hub that stops answering leaves the order up for ten seconds and no longer', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      t.hub.down = true;
      await nextRead(tester);
      expect(find.text('Jasmine Tea'), findsOneWidget); // a hub that restarts is back within seconds
      expect(note(tester), 'The hub is not answering.');
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 300));
      // a guest is not shown a total that may be behind
      expect(find.text('Jasmine Tea'), findsNothing);
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(words(tester).take(2), ['CS', 'China Sky']); // the name stays, under its mark
      // the hub is back: so is the order
      t.hub.down = false;
      await nextRead(tester);
      expect(find.text('Jasmine Tea'), findsOneWidget);
      expect(note(tester), 'Linked to mac1');
      await away(tester);
    });

    testWidgets('a hub that stops answering takes the guest\'s name off as it takes the order off', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          hub.screenShows('mac1', 'o7'); // opened, no dish yet: greeted by name
          known(hub, 'Linda', back: true);
        },
      );
      expect(words(tester).first, 'Welcome back, Linda');
      t.hub.down = true;
      await nextRead(tester);
      expect(words(tester).first, 'Welcome back, Linda'); // a hub that restarts is back within seconds
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 300));
      // whose order is open there now is not known: the next guest is not greeted as Linda
      expect(words(tester), ['CS', 'China Sky', 'Welcome', 'The hub is not answering.', 'Staff']);
      t.hub.down = false;
      await nextRead(tester);
      expect(words(tester).first, 'Welcome back, Linda');
      await away(tester);
    });

    testWidgets('a hub back within the ten seconds never took the order off', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      t.hub.down = true;
      await nextRead(tester);
      t.hub.down = false;
      await nextRead(tester);
      await tester.pump(const Duration(seconds: 12));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Jasmine Tea'), findsOneWidget);
      expect(note(tester), 'Linked to mac1');
      await away(tester);
    });

    testWidgets('says in its corner when the linked screen is not on, or the hub is older', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => hub.screensOff.add('mac1'));
      expect(note(tester), 'Linked to mac1, which is not on.');
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      t.hub.guestDisplays = false; // a hub from before guest displays
      await nextRead(tester);
      expect(note(tester), 'The hub is older than guest displays: update the hub.');
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      await away(tester);
    });

    testWidgets('Staff is the only thing to tap', (tester) async {
      final t = await terminal(tester);
      opens(t.hub, counterOrder());
      var staff = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () => staff++),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Jasmine Tea'));
      await tester.tap(find.byKey(const ValueKey('guest-total')));
      await tester.pump();
      expect(staff, 0);
      await tester.tap(find.byKey(const ValueKey('guest-staff')));
      expect(staff, 1);
      expect(find.byType(Dialog), findsNothing);
      await away(tester);
    });

    testWidgets('greets the guest by name over their order, and does not say the name twice', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, counterOrder());
          known(hub, 'Linda', back: true);
        },
      );
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-hello'))).data, 'Welcome back, Linda');
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-where'))).data, 'Order #7');
      expect(words(tester).take(3), ['Welcome back, Linda', 'Order #7', '2']);
      // the name stands over the order number, and larger
      final hello = tester.getRect(find.byKey(const ValueKey('guest-hello')));
      final where = tester.getRect(find.byKey(const ValueKey('guest-where')));
      expect(hello.bottom, lessThanOrEqualTo(where.top));
      expect(hello.height, greaterThan(where.height));
      // a first visit is welcomed, not welcomed back
      known(t.hub, 'Linda');
      await nextRead(tester);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-hello'))).data, 'Welcome, Linda');
      await away(tester);
    });

    testWidgets('a guest the hub knows by number alone is welcomed back; one it cannot name is not greeted', (
      tester,
    ) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, counterOrder());
          known(hub, '', back: true);
        },
      );
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-hello'))).data, 'Welcome back');
      // what was typed on the order still tells them it is theirs
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-where'))).data, 'Order #7 · Linda');
      t.hub.guestHosts.clear();
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-hello')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-where'))).data, 'Order #7 · Linda');
      await away(tester);
    });

    testWidgets('greets by name the moment the order is opened, before its first dish', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          hub.screenShows('mac1', 'o7'); // opened from the caller's card: no dish on it yet
          known(hub, 'Linda', back: true);
        },
      );
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      expect(words(tester), ['Welcome back, Linda', 'China Sky', 'Linked to mac1', 'Staff']);
      // the first dish: the order, under the same greeting
      opens(t.hub, counterOrder());
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-order')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-hello'))).data, 'Welcome back, Linda');
      // the order is left unpaid: the next guest is not greeted as Linda
      leaves(t.hub);
      await nextRead(tester);
      expect(words(tester), ['CS', 'China Sky', 'Welcome', 'Linked to mac1', 'Staff']);
      await away(tester);
    });

    testWidgets('thanks the guest by name: when the order is paid, and when it is left', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, paidOrder());
          known(hub, 'Linda', back: true);
        },
      );
      expect(find.text('Paid in full.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-paid-thanks'))).data, 'Thank you, Linda!');
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      expect(words(tester).take(3), ['Thank you, Linda!', 'We hope to see you again soon.', 'China Sky']);
      // and the next guest is greeted as anyone is
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 300));
      expect(words(tester), ['CS', 'China Sky', 'Welcome', 'Linked to mac1', 'Staff']);
      await away(tester);
    });

    testWidgets('an order paid and left in one tap is thanked for by name too', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, counterOrder());
          known(hub, 'Mr. Wong');
        },
      );
      t.hub.guestViews['o7'] = paidOrder();
      leaves(t.hub);
      await nextRead(tester);
      expect(words(tester).first, 'Thank you, Mr. Wong!');
      await away(tester);
    });

    testWidgets('suggests the tips the hub worked out, under the total, and takes none', (tester) async {
      var staff = 0;
      final t = await terminal(tester);
      opens(t.hub, {...counterOrder(), 'tips': tipsOf40()});
      await tester.pumpWidget(
        MaterialApp(
          home: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () => staff++),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-tips')), findsOneWidget);
      final said = words(tester);
      expect(said.sublist(said.indexOf('Total')), [
        'Total',
        r'$42.80',
        'Suggested tip',
        '18%',
        r'$7.20',
        '20%',
        r'$8.00',
        '25%',
        r'$10.00',
        r'On $40.00 before tax',
        'Linked to mac1',
        'Staff',
      ]);
      // under the total, side by side
      final total = tester.getRect(find.byKey(const ValueKey('guest-total')));
      final first = tester.getRect(find.byKey(const ValueKey('guest-tip:18')));
      final last = tester.getRect(find.byKey(const ValueKey('guest-tip:25')));
      expect(first.top, greaterThanOrEqualTo(total.bottom));
      expect((first.top, first.bottom), (last.top, last.bottom));
      expect(last.width, closeTo(first.width, 0.01));
      expect(last.left, greaterThan(first.right));
      // an amount is read, not tapped: nothing happens, and the total stays what it was
      final before = t.hub.requests.length;
      await tester.tap(find.byKey(const ValueKey('guest-tip:20')));
      await tester.pump();
      expect((staff, t.hub.requests.length), (0, before));
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$42.80');
      await away(tester);
    });

    testWidgets('says what the tips are a percentage of, and nothing where the hub suggests none', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) => opens(hub, {
          ...counterOrder(),
          'tips': {
            'base': 'after_tax',
            'of': '42.80',
            'rows': [
              {'percent': 20, 'amount': '8.56'},
            ],
          },
        }),
      );
      expect(find.text(r'On the total of $42.80'), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-tip:20')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-tip:18')), findsNothing);
      // the location turned the suggestion off, or the check now carries a gratuity
      opens(t.hub, counterOrder());
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-tips')), findsNothing);
      expect(find.text('Suggested tip'), findsNothing);
      await away(tester);
    });

    testWidgets('part paid, the tips stand under what is still due; paid in full, they are gone', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) => opens(hub, {
          ...counterOrder(
            paid: [
              {'label': 'Paid cash', 'amount': '-20.00'},
            ],
            due: '22.80',
          ),
          'tips': tipsOf40(),
        }),
      );
      final due = tester.getRect(find.byKey(const ValueKey('guest-due')));
      expect(tester.getRect(find.byKey(const ValueKey('guest-tips'))).top, greaterThanOrEqualTo(due.bottom));
      opens(t.hub, paidOrder()); // the hub suggests none on a check paid in full
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-tips')), findsNothing);
      expect(find.byKey(const ValueKey('guest-paid-in-full')), findsOneWidget);
      await away(tester);
    });

    testWidgets('a greeting and the tips on a small phone with large type overflow nothing', (tester) async {
      final t = await terminal(tester);
      opens(t.hub, {
        ...counterOrder(total: '1,042.80'),
        'tips': {
          'base': 'before_tax',
          'of': '1,000.00',
          'rows': [
            {'percent': 18, 'amount': '180.00'},
            {'percent': 20, 'amount': '200.00'},
            {'percent': 25, 'amount': '250.00'},
          ],
        },
      });
      known(t.hub, 'Bartholomew-Alexander', back: true);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
            child: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('guest-hello')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-tips')), findsOneWidget);
      expect(tester.takeException(), isNull);
      // the total is still in view: the tips never push it off
      final screen = tester.getRect(find.byType(GuestDisplayScreen));
      // and so are the tips: on a screen this small the sums may take a little more of it
      expect(screen.contains(tester.getRect(find.byKey(const ValueKey('guest-tip:25'))).bottomRight), isTrue);
      expect(screen.contains(tester.getRect(find.byKey(const ValueKey('guest-total'))).bottomRight), isTrue);
      await away(tester);
    });

    testWidgets('where guests tap, a tap on a suggestion asks the hub to put that tip on the check', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, {...counterOrder(), 'tips': tapTips()});
          takesTaps(hub);
        },
      );
      // the display says its own name as it reads: it may have suggestions of its own
      expect(t.hub.guestReadBy, everyElement('t1'));
      final said = words(tester);
      expect(said.sublist(said.indexOf('Total')), [
        'Total',
        r'$42.80',
        'Add a tip?',
        '18%',
        r'$7.20',
        '20%',
        r'$8.00',
        '25%',
        r'$10.00',
        'No tip',
        r'On $40.00 before tax',
        'Linked to mac1',
        'Staff',
      ]);
      // a button is tall enough for a thumb
      for (final key in ['guest-tip:18', 'guest-tip:20', 'guest-tip:25', 'guest-no-tip']) {
        expect(tester.getSize(find.byKey(ValueKey(key))).height, greaterThanOrEqualTo(48), reason: key);
      }
      await tester.tap(find.byKey(const ValueKey('guest-tip:20')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps, [
        {'of': 'mac1', 'by': 't1', 'order_id': 'o7', 'percent': 20},
      ]);
      // the tip is a line of the check now, the total with it, and the guest is thanked
      expect(find.byKey(const ValueKey('guest-tips')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-tip-added'))).data,
        r'Tip of $8.00 added. Thank you!',
      );
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$50.80');
      expect(words(tester), containsAllInOrder(['Tip', '8.00', 'Total']));
      // a slip of the thumb: Change takes it off again and the suggestions are back
      expect(find.text('Change'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('guest-tip-change')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps.last, {'of': 'mac1', 'by': 't1', 'order_id': 'o7', 'change': true});
      expect(find.byKey(const ValueKey('guest-tips')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$42.80');
      await away(tester);
    });

    testWidgets('"No tip" puts the suggestions away without a word, and "Add a tip" brings them back', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, {...counterOrder(), 'tips': tapTips()});
          takesTaps(hub);
        },
      );
      await tester.tap(find.byKey(const ValueKey('guest-no-tip')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps, [
        {'of': 'mac1', 'by': 't1', 'order_id': 'o7', 'none': true},
      ]);
      expect(find.byKey(const ValueKey('guest-tips')), findsNothing);
      expect(find.byKey(const ValueKey('guest-tip-added')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$42.80');
      // nothing is said of it: only a quiet way back
      expect(find.text('Add a tip'), findsOneWidget);
      expect(find.textContaining('No tip'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('guest-tip-change')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-tips')), findsOneWidget);
      // a display whose rules have no such button shows none
      opens(t.hub, {...counterOrder(), 'tips': tapTips(noTip: false)});
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-no-tip')), findsNothing);
      expect(find.byKey(const ValueKey('guest-tip:20')), findsOneWidget);
      await away(tester);
    });

    testWidgets('a small check suggests dollar amounts, and a tap sends the amount', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, smallOrder()));
      final said = words(tester);
      // no percentage, no "of": whole dollars without their cents
      expect(said.sublist(said.indexOf('Total')), [
        'Total',
        r'$3.75',
        'Add a tip?',
        r'$1',
        r'$2.50',
        r'$3',
        'Linked to mac1',
        'Staff',
      ]);
      await tester.tap(find.byKey(const ValueKey(r'guest-tip:$2.50')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps, [
        {'of': 'mac1', 'by': 't1', 'order_id': 'o7', 'amount': '2.50'},
      ]);
      // to read only, they are the same boxes and nothing is asked of the hub
      opens(t.hub, smallOrder(tap: false));
      await nextRead(tester);
      expect(words(tester), containsAllInOrder(['Suggested tip', r'$1', r'$2.50', r'$3']));
      await tester.tap(find.byKey(const ValueKey(r'guest-tip:$1.00')));
      await tester.pump();
      expect(t.hub.guestTaps, hasLength(1));
      await away(tester);
    });

    testWidgets('a round-up stands after the percentages, says the total it comes to, and a tap sends it', (
      tester,
    ) async {
      final tips = {
        ...tapTips(noTip: false, percents: [18]),
        'rows': [
          {'percent': 18, 'amount': '7.20'},
          {'percent': null, 'round_up': 1, 'to': '43.00', 'amount': '0.20'},
          {'percent': null, 'round_up': 5, 'to': '45.00', 'amount': '2.20'},
        ],
      };
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, {...counterOrder(), 'tips': tips}));
      final said = words(tester);
      expect(said.sublist(said.indexOf('Add a tip?'), said.indexOf('Add a tip?') + 7), [
        'Add a tip?',
        '18%',
        r'$7.20',
        r'To $43',
        r'$0.20',
        r'To $45',
        r'$2.20',
      ]);
      await tester.tap(find.byKey(const ValueKey('guest-tip:up:5')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps, [
        {'of': 'mac1', 'by': 't1', 'order_id': 'o7', 'round_up': 5},
      ]);
      await away(tester);
    });

    testWidgets('a tap the hub does not take leaves the suggestions as the hub has them', (tester) async {
      final t = await pumpDisplay(
        tester,
        hub: (hub) {
          opens(hub, {...counterOrder(), 'tips': tapTips()});
          hub.onGuestTap = (_) => 409; // the suggestions changed meanwhile
        },
      );
      opens(t.hub, {
        ...counterOrder(),
        'tips': tapTips(percents: [15, 20]),
      });
      await tester.tap(find.byKey(const ValueKey('guest-tip:25')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps, hasLength(1));
      expect(find.byKey(const ValueKey('guest-tip:25')), findsNothing);
      expect(find.byKey(const ValueKey('guest-tip:15')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-tip-added')), findsNothing);
      // and the buttons work again
      t.hub.onGuestTap = null;
      await tester.tap(find.byKey(const ValueKey('guest-tip:15')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(t.hub.guestTaps.last['percent'], 15);
      await away(tester);
    });

    testWidgets('up to four suggestions stand in one row, five or six in rows of three', (tester) async {
      Rect box(int percent) => tester.getRect(find.byKey(ValueKey('guest-tip:$percent')));
      final t = await pumpDisplay(
        tester,
        size: const Size(390, 844),
        hub: (hub) => opens(hub, {
          ...counterOrder(),
          'tips': tapTips(percents: [15, 18, 20, 25]),
        }),
      );
      expect({
        for (final percent in [15, 18, 20, 25]) box(percent).top,
      }, hasLength(1));
      expect(box(25).width, closeTo(box(15).width, 0.01));
      // six: two rows of three, one under the other
      opens(t.hub, {
        ...counterOrder(),
        'tips': tapTips(percents: [10, 15, 18, 20, 25, 30]),
      });
      await nextRead(tester);
      expect((box(10).top, box(15).top, box(18).top), (box(10).top, box(10).top, box(10).top));
      expect(box(20).top, greaterThan(box(10).bottom));
      expect((box(20).left, box(25).left, box(30).left), (box(10).left, box(15).left, box(18).left));
      // five: the last row is short and its boxes keep the width of the ones above
      opens(t.hub, {
        ...counterOrder(),
        'tips': tapTips(percents: [10, 15, 18, 20, 25]),
      });
      await nextRead(tester);
      expect(box(25).width, closeTo(box(10).width, 0.01));
      expect((box(20).left, box(25).left), (box(10).left, box(15).left));
      final none = tester.getRect(find.byKey(const ValueKey('guest-no-tip')));
      expect(none.top, greaterThan(box(25).bottom));
      expect(none.left, closeTo(box(10).left, 0.01));
      expect(none.right, closeTo(box(18).right, 0.01));
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('six suggestions, "No tip" and a greeting on a small phone with large type overflow nothing', (
      tester,
    ) async {
      final t = await terminal(tester);
      known(t.hub, 'Linda', back: true);
      opens(t.hub, {
        ...counterOrder(total: '1,042.80'),
        'tips': tapTips(percents: [10, 15, 18, 20, 25, 30]),
      });
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
            child: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('guest-hello')), findsOneWidget);
      // every button can be reached, and is a thumb high
      for (final key in ['guest-tip:10', 'guest-tip:30', 'guest-no-tip']) {
        await tester.ensureVisible(find.byKey(ValueKey(key)));
        await tester.pump();
        expect(tester.getSize(find.byKey(ValueKey(key))).height, greaterThanOrEqualTo(48), reason: key);
      }
      expect(tester.takeException(), isNull);
      // and what was chosen fits too
      takesTaps(t.hub);
      await tester.tap(find.byKey(const ValueKey('guest-tip:30')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-tip-added')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('on a wide screen the total stands beside the dishes; on a phone under them', (tester) async {
      await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      var dishAt = tester.getTopLeft(find.text('Jasmine Tea'));
      var totalAt = tester.getTopLeft(find.text('Total'));
      expect(totalAt.dx, greaterThan(dishAt.dx + 400));
      await away(tester);

      await pumpDisplay(tester, size: const Size(390, 844), hub: (hub) => opens(hub, counterOrder()));
      dishAt = tester.getTopLeft(find.text('Jasmine Tea'));
      totalAt = tester.getTopLeft(find.text('Total'));
      expect(totalAt.dy, greaterThan(dishAt.dy));
      expect(totalAt.dx, lessThan(60));
      await away(tester);
    });

    testWidgets('a long order goes to its last dish, and the total stays in view on a small phone', (tester) async {
      final many = counterOrder(
        lines: [for (var i = 1; i <= 30; i++) dish(1, 'Dish number $i with a name that runs on and on', '12.50')],
        total: '401.25',
      );
      await pumpDisplay(tester, size: const Size(320, 568), hub: (hub) => opens(hub, many));
      await tester.pump(const Duration(milliseconds: 400));
      final screen = tester.getRect(find.byType(GuestDisplayScreen));
      final last = tester.getRect(find.byKey(const ValueKey('guest-line:29')));
      final total = tester.getRect(find.byKey(const ValueKey('guest-total')));
      expect(last.bottom, lessThanOrEqualTo(total.top)); // the last dish, above the sums
      expect(last.top, greaterThan(0));
      expect(screen.contains(total.bottomRight), isTrue);
      await away(tester);
    });

    testWidgets('large type on a small phone overflows nothing', (tester) async {
      final t = await terminal(tester);
      opens(t.hub, paidOrder());
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
            child: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Paid in full.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-paid-thanks'))).data, 'Thank you!');
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  });

  group('what comes while the guest reads along', () {
    /// The display reads by itself, and what it read is drawn for the first time.
    Future<void> reads(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
    }

    List<Map<String, dynamic>> came() => (counterOrder()['lines'] as List).cast<Map<String, dynamic>>();
    final dumplings = dish(1, 'Pork Dumplings (6)', '9.50');

    Fresh row(WidgetTester tester, int line) => tester.widget<Fresh>(
      find.descendant(of: find.byKey(ValueKey('guest-line:$line')), matching: find.byType(Fresh)),
    );

    /// How strong the light on a dish is now; 0 for none.
    double lit(WidgetTester tester, int line) {
      final light = tester.widget<DecoratedBox>(
        find.descendant(of: find.byKey(ValueKey('guest-line:$line')), matching: find.byType(DecoratedBox)).first,
      );
      return (light.decoration as BoxDecoration).color!.a;
    }

    Color ground(WidgetTester tester) =>
        (tester.widget<AnimatedContainer>(find.byKey(const ValueKey('guest-sums'))).decoration! as BoxDecoration)
            .color!;

    final tick = find.descendant(of: find.byKey(const ValueKey('guest-paid-tick')), matching: find.byType(Icon));

    testWidgets('a dish rung now rises and is lit; the dishes the order came up with stand still', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      expect([row(tester, 0).fresh, row(tester, 1).fresh], [false, false]);
      expect([lit(tester, 0), lit(tester, 1)], [0, 0]);
      expect(tester.hasRunningAnimations, isFalse);
      final second = tester.getRect(find.byKey(const ValueKey('guest-line:1')));
      final total = tester.getRect(find.text('Total'));
      opens(t.hub, counterOrder(lines: [...came(), dumplings], total: '52.97'));
      await reads(tester);
      expect(row(tester, 2).fresh, isTrue);
      // its room is its own from the first frame; in it the dish starts a little low, and clear
      final room = tester.getRect(find.byKey(const ValueKey('guest-line:2')));
      expect(room.top, greaterThanOrEqualTo(second.bottom));
      final low = tester.getTopLeft(find.text('Pork Dumplings (6)')).dy;
      await tester.pump(const Duration(milliseconds: 400));
      expect(low - tester.getTopLeft(find.text('Pork Dumplings (6)')).dy, closeTo(14, 0.01));
      expect(lit(tester, 2), greaterThan(0));
      expect(tester.getRect(find.byKey(const ValueKey('guest-line:2'))), room);
      // nothing else on the screen moved for it, and the other dishes are not lit
      expect(tester.getRect(find.byKey(const ValueKey('guest-line:1'))), second);
      expect(tester.getRect(find.text('Total')), total);
      expect([lit(tester, 0), lit(tester, 1)], [0, 0]);
      // and it is over in a second and a half
      await tester.pump(const Duration(milliseconds: 1100));
      expect(lit(tester, 2), 0);
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
    });

    testWidgets('a dish whose count went up is lit again where it stands; one that moved up a place is not', (
      tester,
    ) async {
      final tea = dish(1, 'Jasmine Tea', '10.00');
      final roll = dish(1, 'Egg Roll', '4.00');
      final soup = dish(1, 'Wonton Soup', '6.00');
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder(lines: [tea, roll, soup])));
      final at = tester.getTopLeft(find.text('Jasmine Tea'));
      opens(t.hub, counterOrder(lines: [dish(2, 'Jasmine Tea', '20.00'), roll, soup]));
      await reads(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(lit(tester, 0), greaterThan(0));
      expect(tester.getTopLeft(find.text('Jasmine Tea')), at);
      expect([lit(tester, 1), lit(tester, 2)], [0, 0]);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(lit(tester, 0), 0);
      // the egg roll is taken off: the soup stands where the roll stood, and is not a dish that changed
      opens(t.hub, counterOrder(lines: [dish(2, 'Jasmine Tea', '20.00'), soup]));
      await reads(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Egg Roll'), findsNothing);
      expect([lit(tester, 0), lit(tester, 1)], [0, 0]);
      await away(tester);
    });

    testWidgets('the total rolls to what it is now, and is on the screen once when it has', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$42.80');
      opens(t.hub, counterOrder(lines: [...came(), dumplings], total: '52.97'));
      await reads(tester);
      expect(find.text(r'$42.80'), findsOneWidget); // on its way out
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).data, r'$52.97');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(r'$42.80'), findsNothing);
      expect(find.text(r'$52.97'), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-total')), findsOneWidget);
      await away(tester);
    });

    testWidgets('the card of the sums turns to the green of what is paid, and the tick springs in', (tester) async {
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      final here = tester.element(find.byKey(const ValueKey('guest-sums')));
      final (scheme, colors) = (Theme.of(here).colorScheme, PosColors.of(here));
      expect(ground(tester), scheme.primaryContainer);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).style!.color, scheme.onPrimaryContainer);
      opens(t.hub, paidOrder());
      await reads(tester);
      expect(ground(tester), colors.fired);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-total'))).style!.color, colors.firedText);
      // paid before the guest's eyes: the tick starts small and is itself within half a second
      expect(tester.widget<ShapeBadge>(find.byKey(const ValueKey('guest-paid-tick'))).arrives, isTrue);
      final small = tester.getRect(tick).width;
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getRect(tick).width, greaterThan(small * 1.5));
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);

      // an order that comes up paid (a paid check opened again): the card is green and the tick simply there
      await pumpDisplay(tester, hub: (hub) => opens(hub, paidOrder()));
      expect(ground(tester), colors.fired);
      expect(tester.widget<ShapeBadge>(find.byKey(const ValueKey('guest-paid-tick'))).arrives, isFalse);
      await away(tester);
    });

    testWidgets('the restaurant\'s letters stand on the mark over its welcome; a heart over the thank you', (
      tester,
    ) async {
      final t = await pumpDisplay(tester);
      final seal = find.byKey(const ValueKey('guest-seal'));
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-seal-letters'))).data, 'CS');
      expect(tester.widget<ShapeBadge>(seal).arrives, isFalse); // nothing has just happened
      // over the words, and no wider than a phone
      expect(tester.getRect(seal).bottom, lessThanOrEqualTo(tester.getRect(find.text('China Sky')).top));
      // the thank you after a paid order: a heart, and it springs in
      opens(t.hub, paidOrder());
      await nextRead(tester);
      leaves(t.hub);
      await nextRead(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      expect(tester.widget<ShapeBadge>(seal).arrives, isTrue);
      expect(find.descendant(of: seal, matching: find.byIcon(Icons.favorite_rounded)), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-seal-letters')), findsNothing);
      await away(tester);

      // a location that never gave its name: a wave, no letters
      await pumpDisplay(tester, hub: (hub) => hub.guestHead = const []);
      expect(find.byKey(const ValueKey('guest-seal-letters')), findsNothing);
      expect(find.descendant(of: seal, matching: find.byIcon(Icons.waving_hand_rounded)), findsOneWidget);
      await away(tester);
    });

    testWidgets('the mark fits a small phone with large type, and is as large whatever the size of the type', (
      tester,
    ) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(320, 568);
      for (final scale in [1.0, 1.6]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: const Size(320, 568), textScaler: TextScaler.linear(scale)),
              child: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byKey(const ValueKey('guest-seal'))), const Size(84, 84), reason: '$scale');
        final letters = tester.getRect(find.byKey(const ValueKey('guest-seal-letters')));
        expect(tester.getRect(find.byKey(const ValueKey('guest-seal'))).contains(letters.topLeft), isTrue);
        expect(tester.getRect(find.byKey(const ValueKey('guest-seal'))).contains(letters.bottomRight), isTrue);
      }
      await away(tester);
    });

    testWidgets('on a device set to reduce motion nothing rises, rolls, fades or springs', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final t = await pumpDisplay(tester, hub: (hub) => opens(hub, counterOrder()));
      opens(t.hub, counterOrder(lines: [...came(), dumplings], total: '52.97'));
      await reads(tester);
      // the dish is in its place, unlit, and the total is the new one, from the first frame
      final room = tester.getRect(find.byKey(const ValueKey('guest-line:2')));
      final at = tester.getTopLeft(find.text('Pork Dumplings (6)'));
      expect(lit(tester, 2), 0);
      expect(find.text(r'$42.80'), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getTopLeft(find.text('Pork Dumplings (6)')), at);
      expect(tester.getRect(find.byKey(const ValueKey('guest-line:2'))), room);
      // paid: the tick is there at its size, the card green, the thank you up at once when the order is left
      opens(t.hub, {
        ...paidOrder(),
        'lines': [...came(), dumplings],
      });
      await reads(tester);
      final size = tester.getRect(tick).width;
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getRect(tick).width, size);
      leaves(t.hub);
      await reads(tester);
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-order')), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      await away(tester);
    });
  });

  group('told by the hub', () {
    Future<(LiveHub, Terminal)> liveDisplay(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 'ipad1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub();
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final session = Session(api);
      final outbox = Outbox(api, settings, store: MemoryStore());
      final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      api.live.start();
      return (live, Terminal(hub, api, outbox, photos, session, settings));
    }

    int reads(Hub hub) => hub.requests.where((r) => r.startsWith('GET /guest-display?')).length;

    testWidgets('it waits to be told, and reads the moment the linked screen opens an order or adds a dish', (
      tester,
    ) async {
      final (live, t) = await liveDisplay(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
        ),
      );
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);

      // twenty seconds in which nothing happens: not one request
      t.hub.requests.clear();
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(reads(t.hub), 0);

      // the register opens an order with a dish on it: the hub says a screen shows something else
      opens(t.hub, counterOrder(lines: [dish(2, 'Jasmine Tea', '20.00')], total: '21.40'));
      live.changed(topics: ['showing']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('Jasmine Tea'), findsOneWidget);
      expect(reads(t.hub), 1);

      // a dish is rung in on that order: the hub says the order changed
      final more = counterOrder(total: '42.80');
      opens(t.hub, more);
      live.changed(orders: ['o7']);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text("General Gao's Chicken (Qt)"), findsOneWidget);

      // somebody else's order changes: nothing for this display to read
      t.hub.requests.clear();
      live.changed(orders: ['o99']);
      live.changed(topics: ['menu']);
      await tester.pump(const Duration(seconds: 2));
      expect(reads(t.hub), 0);

      // by itself it still asks once in thirty seconds, in case the hub never said
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(reads(t.hub), 1);

      // the money is taken and the order left in one tap: the hub hears that the order was left, and the
      // payment a moment after it. The display is still listening for that order
      leaves(t.hub);
      live.changed(topics: ['showing']);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-welcome')), findsOneWidget);
      t.hub.guestViews['o7'] = paidOrder();
      live.changed(orders: ['o7']);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('guest-thanks')), findsOneWidget);

      await away(tester);
      live.close();
      t.api.dispose();
      await tester.pump();
    });
  });

  group('the screen where the order is taken', () {
    test('says nothing until the app starts it', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 'mac1', endpoints: ['http://hub:8000']);
      final hub = Hub();
      final api = PosApi(settings, client: LiveHub(hub).client);
      api.showing.open('o7');
      api.showing.close('o7');
      await Future<void>.delayed(Duration.zero);
      expect(hub.showingSaid, isEmpty);
      api.dispose();
    });

    testWidgets('says which order it has open, and that it left it', (tester) async {
      final t = await terminal(tester);
      t.api.showing.start(session: t.session);
      await tester.pump();
      // as the app comes up it has nothing open: an order left open when it was closed is taken off
      expect(t.hub.showingSaid, [('t1', null)]);
      t.api.showing.open('o7');
      await tester.pump();
      expect(t.hub.showingSaid.last, ('t1', 'o7'));
      // another order comes up before the first has gone (one check opened from another): it stays
      t.api.showing.open('o8');
      t.api.showing.close('o7');
      await tester.pump();
      await tester.pump();
      expect(t.hub.showingSaid.last, ('t1', 'o8'));
      t.api.showing.close('o8');
      await tester.pump();
      expect(t.hub.showingSaid.last, ('t1', null));
      expect(t.hub.showing, isEmpty);
    });

    testWidgets('nobody signed in: the guest is shown nothing, and the order again after signing in', (tester) async {
      final t = await terminal(tester);
      t.api.showing.start(session: t.session);
      t.api.showing.open('o7');
      await tester.pump();
      await tester.pump();
      expect(t.hub.showing, {'t1': 'o7'});
      t.session.lock(); // the screen stood idle: the sign-in pad lies over the order
      await tester.pump();
      expect(t.hub.showing, isEmpty);
      t.session.applySignIn(SignedIn.fromJson({'staff_id': 's1', 'name': 'Amy', 'role': 'server'}));
      await tester.pump();
      expect(t.hub.showing, {'t1': 'o7'}); // the order was still open under the pad
      t.session.signOut();
      await tester.pump();
      expect(t.hub.showing, isEmpty);
    });

    testWidgets('a hub that does not answer costs nothing, and is told when it is found again', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 'mac1', endpoints: ['http://hub:8000']);
      final hub = Hub();
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      live.down = true;
      api.showing.start();
      api.showing.open('o7');
      await tester.pump(const Duration(seconds: 5));
      expect(hub.showingSaid, isEmpty);
      expect(api.connection.value.error, isNull); // never a reason to say the hub is away
      // the hub is back (it may have restarted and forgotten): the feed connects, and the word is said afresh
      live.down = false;
      api.live.start();
      await api.health(); // a screen's own asking finds the hub, and the feed opens on it
      await tester.pump();
      live.hello();
      await tester.pump();
      await tester.pump();
      expect(hub.showingSaid.last, ('mac1', 'o7'));
      // found again once more with nothing changed: said again all the same
      final said = hub.showingSaid.length;
      live.drop();
      await tester.pump(const Duration(seconds: 2));
      live.hello();
      await tester.pump();
      await tester.pump();
      expect(hub.showingSaid.length, said + 1);
      live.close();
      api.dispose();
      await tester.pump();
    });

    testWidgets('a word nothing answered is said again shortly, with the hub never lost', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 'mac1', endpoints: ['http://hub:8000']);
      final hub = Hub();
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      api.showing.start();
      await tester.pump();
      await tester.pump();
      expect(hub.showingSaid, [('mac1', null)]);
      live.down = true; // one call the hub was too slow with
      api.showing.open('o7');
      await tester.pump();
      await tester.pump();
      expect(hub.showingSaid.last, ('mac1', null));
      live.down = false; // and it answers again: no feed dropped, so nothing says it was found again
      await tester.pump(Showing.retryAfter);
      await tester.pump();
      expect(hub.showingSaid.last, ('mac1', 'o7'));
      final said = hub.showingSaid.length;
      await tester.pump(Showing.retryAfter * 2);
      expect(hub.showingSaid.length, said); // taken: not said again
      live.close();
      api.dispose();
      await tester.pump();
    });

    testWidgets('a hub older than guest displays is asked once per order and never minded', (tester) async {
      final t = await terminal(tester);
      t.hub.guestDisplays = false;
      t.api.showing.start(session: t.session);
      t.api.showing.open('o7');
      await tester.pump();
      await tester.pump();
      expect(t.hub.requests.where((r) => r == 'POST /guest-display/showing').length, lessThanOrEqualTo(2));
      expect(t.api.connection.value.error, isNull);
    });

    testWidgets('the order screen says its order as it comes up and as it goes', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(table('o1', {'L1': line('Egg Roll', course: '1')}));
      t.api.showing.start(session: t.session);
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(
            api: t.api,
            outbox: t.outbox,
            photos: t.photos,
            orderId: 'o1',
            coursing: Coursing.fromJson(t.hub.coursing),
            session: t.session,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(t.hub.showing, {'t1': 'o1'});
      await stop(tester);
      await tester.pump();
      expect(t.hub.showing, isEmpty);
    });
  });

  group('the device that is a guest display', () {
    test('a device is one thing only: a guest display, a pickup board or a kitchen screen', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = Settings(device: 'ipad1', endpoints: ['http://hub:8000'], prefs: prefs);
      expect((settings.guestDisplay, settings.stands), (false, false));
      await settings.savePickupBoard(true);
      await settings.saveGuestDisplayOf('mac1');
      expect((settings.guestDisplayOf, settings.pickupBoard, settings.stands), ('mac1', false, true));
      await settings.saveKitchenStations(['wok']);
      expect((settings.guestDisplay, settings.kitchen), (false, true));
      await settings.saveGuestDisplayOf('mac-1 ');
      expect((settings.guestDisplayOf, settings.kitchen), ('mac1', false)); // as device names are kept
      await settings.savePickupBoard(true);
      expect((settings.guestDisplay, settings.pickupBoard), (false, true));
      // its own name is no screen to face the guest of
      await settings.saveGuestDisplayOf('IPAD1');
      expect((settings.guestDisplay, settings.pickupBoard), (false, true));
      // kept by the device
      await settings.saveGuestDisplayOf('mac1');
      expect((await Settings.load()).guestDisplayOf, 'mac1');
      await settings.saveGuestDisplayOf('');
      expect(((await Settings.load()).guestDisplayOf, settings.stands), ('', false));
    });

    test('the camera signs nobody in at a screen that faces the guest', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 'ipad1', endpoints: ['http://hub:8000'], guestDisplayOf: 'mac1');
      final api = PosApi(settings, client: LiveHub(Hub()).client);
      final session = Session(api);
      final faces = FaceSignIn(api, settings, NoCamera(), session);
      expect(faces.standing, isTrue);
      session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
      expect(faces.standing, isFalse); // one of the staff signed in at its pad: a screen like any other
      faces.dispose();
      api.dispose();
    });

    testWidgets('the screen to link to is picked in the device\'s Settings, and kept with Save', (tester) async {
      final t = await terminal(tester);
      t.hub.devices = ['ipad1', 'mac1', 'mac2', 'T1'];
      await t.settings.savePickupBoard(true);
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      final line = find.byKey(const ValueKey('guest-display-line'));
      expect(tester.widget<Text>(line).data, startsWith('For a screen turned to the guest at a register'));
      expect(tester.widget<Text>(line).data, endsWith('Pick that screen.'));
      // every screen the hub hears from, but not this one (t1, however it is spelled)
      expect(find.byKey(const ValueKey('guest-display-of:mac1')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-display-of:mac2')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-display-of:ipad1')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-display-of:T1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('guest-display-of:mac1')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(line).data, contains('it shows the order open on mac1 as it is rung up'));
      // one thing only: the pickup board's switch went off with it
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pickup-board-switch'))).value, isFalse);
      expect((t.settings.guestDisplayOf, t.settings.pickupBoard), ('', true)); // not before Save
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((t.settings.guestDisplayOf, t.settings.pickupBoard), ('mac1', false));
    });

    testWidgets('tapped again it is a guest display no longer; a board or a station takes its place', (tester) async {
      final t = await terminal(tester);
      t.hub.devices = ['mac1'];
      await t.settings.saveGuestDisplayOf('mac2'); // linked to a screen that is switched off right now
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      // the one it is linked to is still offered, though the hub does not hear from it
      ChoiceChip chip(String screen) => tester.widget<ChoiceChip>(find.byKey(ValueKey('guest-display-of:$screen')));
      expect((chip('mac1').selected, chip('mac2').selected), (false, true));
      await tester.tap(find.byKey(const ValueKey('guest-display-of:mac2')));
      await tester.pumpAndSettle();
      expect(chip('mac2').selected, isFalse);
      await tester.tap(find.byKey(const ValueKey('guest-display-of:mac1')));
      await tester.pumpAndSettle();
      expect(chip('mac1').selected, isTrue);
      // the pickup board is switched on: the link goes
      await tester.tap(find.byKey(const ValueKey('pickup-board-switch')));
      await tester.pumpAndSettle();
      expect(chip('mac1').selected, isFalse);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((t.settings.guestDisplayOf, t.settings.pickupBoard), ('', true));
    });

    testWidgets('with no other screen up, or no hub, Settings says what to do', (tester) async {
      final t = await terminal(tester);
      t.hub.devices = ['t1'];
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      final line = find.byKey(const ValueKey('guest-display-line'));
      expect(tester.widget<Text>(line).data, contains('No other screen is up right now'));
      await tester.pumpWidget(const SizedBox.shrink());
      t.hub.down = true;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(line).data, contains('The screens could not be read. The hub is not answering.'));
    });

    Future<Terminal> pumpDevice(WidgetTester tester, {int lockMinutes = 0}) async {
      final t = await terminal(tester);
      t.session.signOut();
      await t.settings.saveGuestDisplayOf('mac1');
      await t.settings.saveLockMinutes(lockMinutes);
      opens(t.hub, counterOrder());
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

    testWidgets('it stands while nobody is signed in; Staff brings the pad, and a PIN the orders', (tester) async {
      final t = await pumpDevice(tester);
      expect(find.byType(GuestDisplayScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(find.byType(PickupBoardScreen), findsNothing);
      expect(find.text('Jasmine Tea'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('guest-staff')));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(GuestDisplayScreen), findsNothing);
      // the pad's way back names what this screen is
      expect(find.widgetWithText(TextButton, 'Guest display'), findsOneWidget);
      await pin(tester, '1111');
      expect(t.session.staff?.name, 'Amy');
      expect(find.byType(OrdersScreen), findsOneWidget);
      // signing out puts the display back, not the pad
      t.session.signOut();
      await tester.pumpAndSettle();
      expect(find.byType(GuestDisplayScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      await away(tester);
    });

    testWidgets('the pad goes back to the display from its bar, and by itself when left alone', (tester) async {
      await pumpDevice(tester);
      await tester.tap(find.byKey(const ValueKey('guest-staff')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('board-back')));
      await tester.pumpAndSettle();
      expect(find.byType(GuestDisplayScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('guest-staff')));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(find.byType(GuestDisplayScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      await away(tester);
    });

    testWidgets('a display that locked itself shows the display, never what a member of staff had open', (
      tester,
    ) async {
      final t = await pumpDevice(tester, lockMinutes: 5);
      await tester.tap(find.byKey(const ValueKey('guest-staff')));
      await tester.pumpAndSettle();
      await pin(tester, '1111');
      expect(find.byType(OrdersScreen), findsOneWidget);
      t.session.lock(); // nobody touched it for five minutes
      await tester.pumpAndSettle();
      expect(find.byType(GuestDisplayScreen), findsOneWidget);
      t.session.signOut();
      await tester.pumpAndSettle();
      await away(tester);
    });
  });

  group('what a manager sets under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {bool older = false, void Function(Hub hub)? hub}) async {
      final t = await terminal(tester);
      if (older) t.hub.guestDisplayRules = null;
      hub?.call(t.hub);
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'guest-display');
      return t;
    }

    String rowWords(WidgetTester tester) =>
        ((tester.widget<ListTile>(find.byKey(const ValueKey('guest-display'))).subtitle!) as Text).data!;

    String sample(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('guest-tip-sample'))).data!;

    bool canSave(WidgetTester tester) =>
        tester.widget<FilledButton>(find.byKey(const ValueKey('guest-display-save'))).onPressed != null;

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('guest-display')));
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String key, String text) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(ValueKey(key)), text);
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    String says(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    testWidgets('no tip is suggested until a manager turns it on', (tester) async {
      final t = await pumpLocation(tester);
      expect(rowWords(tester), 'No tip is suggested. A device becomes a guest display in its own Settings.');
      await open(tester);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('guest-tips-on'))).value, isFalse);
      // the percentages it would start with, and what they come to on fifty dollars
      expect(
        [
          for (var i = 0; i < 3; i++)
            tester.widget<TextField>(find.byKey(ValueKey('guest-tip-percent:$i'))).controller!.text,
        ],
        ['18', '20', '25'],
      );
      expect(sample(tester), startsWith(r'On $50.00 the display suggests $9.00, $10.00 and $12.50.'));
      await tester.tap(find.byKey(const ValueKey('guest-tips-on')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('guest-display-save')));
      await tester.pumpAndSettle();
      expect(t.hub.guestDisplayRulesAuth, 'Bearer tok-admin');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true));
      expect(find.text('Guest display saved'), findsOneWidget);
      expect(rowWords(tester), startsWith('Suggests a tip of 18%, 20% and 25% before tax.'));
    });

    testWidgets('the percentages are the manager\'s: fewer, others, and of the total with tax', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('guest-tip-percent:0')), '22');
      await tester.enterText(find.byKey(const ValueKey('guest-tip-percent:1')), '15');
      await tester.enterText(find.byKey(const ValueKey('guest-tip-percent:2')), '');
      await tester.pumpAndSettle();
      // lowest first, whatever the order they were typed in
      expect(sample(tester), startsWith(r'On $50.00 the display suggests $7.50 and $11.00.'));
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-tip-base-says'))).data,
        startsWith('Of the food and drink, less comps and discounts'),
      );
      await press(tester, 'guest-tip-base:after_tax');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-tip-base-says'))).data,
        startsWith('Of the total as the guest reads it'),
      );
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, percents: [15, 22], base: 'after_tax'));
      expect(rowWords(tester), startsWith('Suggests a tip of 15% and 22% of the total.'));
    });

    testWidgets('a percentage that cannot be, one typed twice or none at all is not saved', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      // a box says what is wrong with it on its own edge: no line comes under it, and neither the boxes nor
      // what the page says under them move (docs/nothing-shifts.md, "Under a box")
      // (measured from the first box: the page scrolls a box that is typed in into view)
      List<Rect> places() {
        final first = tester.getRect(find.byKey(const ValueKey('guest-tip-percent:0'))).topLeft;
        return [
          for (var i = 0; i < 3; i++) tester.getRect(find.byKey(ValueKey('guest-tip-percent:$i'))).shift(-first),
          tester.getRect(find.byKey(const ValueKey('guest-tip-sample'))).shift(-first).topLeft & Size.zero,
        ];
      }

      final before = places();
      await tester.enterText(find.byKey(const ValueKey('guest-tip-percent:0')), '0');
      await tester.pumpAndSettle();
      expect(find.text('1 to 100'), findsOneWidget);
      expect(places(), before);
      expect(canSave(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('guest-tip-percent:0')), '20');
      await tester.pumpAndSettle();
      expect(find.text('Twice'), findsOneWidget); // on the second of the two, not on both
      expect(places(), before);
      expect(sample(tester), startsWith('Whole percentages from 1 to 100, no two alike.'));
      expect(canSave(tester), isFalse);
      for (var i = 0; i < 3; i++) {
        await tester.enterText(find.byKey(ValueKey('guest-tip-percent:$i')), '');
      }
      await tester.pumpAndSettle();
      expect(sample(tester), 'Type at least one percentage, or turn the suggestion off.');
      expect(canSave(tester), isFalse);
      // off, the boxes may stay empty: the percentages the hub has are kept for the day it is turned on
      await tester.tap(find.byKey(const ValueKey('guest-tips-on')));
      await tester.pumpAndSettle();
      expect(canSave(tester), isTrue);
      await tester.tap(find.byKey(const ValueKey('guest-display-save')));
      await tester.pumpAndSettle();
      expect(t.hub.guestDisplayRules, rulesKept());
    });

    testWidgets('what the hub refuses is said in its words, and Cancel saves nothing', (tester) async {
      final t = await pumpLocation(tester);
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('guest-tips-on')));
      await tester.pumpAndSettle();
      t.hub.refuseGuestDisplayRules = 'a tip is 1 to 100 percent';
      await tester.tap(find.byKey(const ValueKey('guest-display-save')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-display-problem'))).data,
        'a tip is 1 to 100 percent',
      );
      expect(t.hub.guestDisplayRules!['tips'], isFalse);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guest-display-save')), findsNothing);
      expect(rowWords(tester), startsWith('No tip is suggested.'));
    });

    testWidgets('the whole of it fits a phone, with large type', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
            child: GuestDisplayDialog(api: t.api, token: 'tok-admin', rules: const GuestDisplayRules(tips: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Cancel and Save stay in reach at the foot, whatever the dialog holds
      final screen = tester.getRect(find.byType(MaterialApp));
      expect(screen.contains(tester.getRect(find.byKey(const ValueKey('guest-display-save'))).bottomRight), isTrue);
      expect(screen.contains(tester.getRect(find.text('Cancel')).topLeft), isTrue);
      // and the last of it is reached by scrolling
      await tester.ensureVisible(find.byKey(const ValueKey('guest-tip-base:after_tax')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('guest-tip-base:after_tax')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final last in ['guest-small-under', 'guest-small-amount:5', 'guest-tip-tap', 'guest-no-tip-on']) {
        await tester.ensureVisible(find.byKey(ValueKey(last)));
        await tester.pumpAndSettle();
        expect(screen.contains(tester.getRect(find.byKey(ValueKey(last))).topLeft), isTrue, reason: last);
        expect(tester.takeException(), isNull, reason: last);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('guest-tip-tap')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('guest-tip-tap')));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('guest-tip-tap'))).value, isTrue);
      await tester.ensureVisible(find.byKey(const ValueKey('guest-tip-tap-says')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Save is still at the foot
      expect(screen.contains(tester.getRect(find.byKey(const ValueKey('guest-display-save'))).bottomRight), isTrue);
    });

    testWidgets('a phone with large type and three displays to choose from overflows nothing', (tester) async {
      final t = await terminal(tester);
      t.hub.guestDisplaysSeen = [
        {'device': 'Counter iPad', 'of': 'mac1', 'seen_ms': 1, 'own': true},
        {'device': 'bar', 'of': 'mac2', 'seen_ms': 1, 'own': false},
        {'device': 'Patio tablet number two', 'of': 'mac3', 'seen_ms': 1, 'own': false},
      ];
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
            child: GuestDisplayDialog(
              api: t.api,
              token: 'tok-admin',
              rules: const GuestDisplayRules(
                tips: true,
                devices: {'counter ipad': GuestDisplayRules(tips: true, tap: true, noTip: true)},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final scope in ['counter ipad', 'bar', 'patio tablet number two']) {
        await tester.ensureVisible(find.byKey(ValueKey('guest-scope:$scope')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('guest-scope:$scope')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: scope);
        expect(find.byKey(const ValueKey('guest-own')), findsOneWidget);
      }
    });

    testWidgets('up to six percentages are suggested', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      for (final (i, percent) in ['30', '10', '15', '18', '20', '25'].indexed) {
        await type(tester, 'guest-tip-percent:$i', percent);
      }
      expect(
        sample(tester),
        startsWith(r'On $50.00 the display suggests $5.00, $7.50, $9.00, $10.00, $12.50 and $15.00.'),
      );
      // two rows of three: a box keeps a width a thumb can hit
      final first = tester.getRect(find.byKey(const ValueKey('guest-tip-percent:0')));
      final fourth = tester.getRect(find.byKey(const ValueKey('guest-tip-percent:3')));
      expect((fourth.left, fourth.width), (first.left, first.width));
      expect(fourth.top, greaterThan(first.bottom));
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, percents: [10, 15, 18, 20, 25, 30]));
      expect(rowWords(tester), startsWith('Suggests a tip of 10%, 15%, 18%, 20%, 25% and 30% before tax.'));
    });

    testWidgets('a small check suggests dollar amounts: under what, and which, is the manager\'s', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      // as the hub starts: under ten dollars, one, two or three
      expect(tester.widget<TextField>(find.byKey(const ValueKey('guest-small-under'))).controller!.text, '10');
      expect(
        says(tester, 'guest-small-says'),
        r'A check under $10.00 suggests $1, $2 and $3 instead of percentages, which would come to cents.',
      );
      await type(tester, 'guest-small-under', '15');
      await type(tester, 'guest-small-amount:0', '5');
      await type(tester, 'guest-small-amount:1', '2.5');
      await type(tester, 'guest-small-amount:2', '');
      await type(tester, 'guest-small-amount:3', '1');
      expect(says(tester, 'guest-small-says'), startsWith(r'A check under $15.00 suggests $1, $2.50 and $5 instead'));
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, under: '15.00', amounts: ['1.00', '2.50', '5.00']));

      // what cannot be an amount is not saved, and the page says what is wrong
      await open(tester);
      // (said on the box's own edge, and of the box above in a line that is always there: nothing moves)
      List<Rect> places() {
        final first = tester.getRect(find.byKey(const ValueKey('guest-small-under'))).topLeft;
        return [
          tester.getRect(find.byKey(const ValueKey('guest-small-under'))).shift(-first),
          for (var i = 0; i < 6; i++) tester.getRect(find.byKey(ValueKey('guest-small-amount:$i'))).shift(-first),
          tester.getRect(find.byKey(const ValueKey('guest-small-says'))).shift(-first).topLeft & Size.zero,
        ];
      }

      final before = places();
      await type(tester, 'guest-small-amount:0', '0');
      expect(find.text('An amount'), findsOneWidget);
      expect(places(), before);
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-small-amount:0', '2.5');
      expect(find.text('Twice'), findsOneWidget);
      expect(places(), before);
      expect(canSave(tester), isFalse);
      // the box above them: what is no amount is said in the line under it
      await type(tester, 'guest-small-under', '.');
      expect(find.text('An amount'), findsOneWidget);
      expect(places(), before);
      await type(tester, 'guest-small-under', '15');
      expect(places(), before);
      for (var i = 0; i < 6; i++) {
        await type(tester, 'guest-small-amount:$i', '');
      }
      expect(says(tester, 'guest-small-says'), 'Type at least one amount to suggest, or empty the box above.');
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-small-under', '1.234');
      expect(says(tester, 'guest-small-says'), 'An amount of money up to 1,000, or empty for never.');
      expect(canSave(tester), isFalse);
      // emptied, no check is a small one: percentages always, and the amounts the hub has are kept
      await type(tester, 'guest-small-under', '');
      expect(says(tester, 'guest-small-says'), startsWith('Never: the smallest check suggests percentages too'));
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, under: '0.00', amounts: ['1.00', '2.50', '5.00']));
    });

    testWidgets('a round-up of the total to the next \$1, \$5 or \$10 is the manager\'s to add', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      // none to start
      for (final step in const [1, 5, 10]) {
        expect(tester.widget<FilterChip>(find.byKey(ValueKey('guest-tip-round:$step'))).selected, isFalse);
      }
      expect(says(tester, 'guest-tip-round-says'), startsWith('None: only the percentages.'));
      await press(tester, 'guest-tip-round:1');
      await press(tester, 'guest-tip-round:10');
      expect(
        says(tester, 'guest-tip-round-says'),
        r'After the percentages, the tip that brings the total with tax up to the next $1 and $10: a total of '
        r'$41.30 suggests $0.70 (to $42) and $8.70 (to $50).',
      );
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, roundUps: [1, 10]));
      expect(
        rowWords(tester),
        startsWith(r'Suggests a tip of 18%, 20% and 25% before tax, or rounding up to the next $1 and $10'),
      );

      // six suggestions at most: four percentages and three round-ups are one too many
      await open(tester);
      await press(tester, 'guest-tip-round:5');
      expect(canSave(tester), isTrue);
      await type(tester, 'guest-tip-percent:3', '30');
      expect(
        says(tester, 'guest-tip-round-says'),
        startsWith('Up to 6 suggestions: the percentages and the round-ups'),
      );
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-tip-percent:3', '');
      expect(canSave(tester), isTrue);
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, roundUps: [1, 5, 10]));
    });

    testWidgets('guests tap to add the tip where a manager says so, with a "No tip" button or without', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplayRules!['tips'] = true);
      await open(tester);
      SwitchListTile tile(String key) => tester.widget<SwitchListTile>(find.byKey(ValueKey(key)));
      // as it was: amounts to read. "No tip" goes with tapping and cannot be turned on without it
      expect(tile('guest-tip-tap').value, isFalse);
      expect(tile('guest-no-tip-on').value, isFalse);
      expect(tile('guest-no-tip-on').onChanged, isNull);
      await press(tester, 'guest-tip-tap');
      expect(tile('guest-tip-tap').value, isTrue);
      expect(says(tester, 'guest-tip-tap-says'), startsWith('A tap puts that tip on the check as a line "Tip"'));
      expect(tile('guest-no-tip-on').onChanged, isNotNull);
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, tap: true));
      expect(rowWords(tester), startsWith('Suggests a tip of 18%, 20% and 25% before tax, tapped by the guest.'));

      await open(tester);
      await press(tester, 'guest-no-tip-on');
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true, tap: true, noTip: true));
      // tapping turned off again takes the button with it
      await open(tester);
      expect(tile('guest-no-tip-on').value, isTrue);
      await press(tester, 'guest-tip-tap');
      expect(tile('guest-no-tip-on').value, isFalse);
      expect(tile('guest-no-tip-on').onChanged, isNull);
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true));
    });

    void twoDisplays(Hub hub) {
      hub.guestDisplayRules!['tips'] = true;
      hub.guestDisplaysSeen = [
        {'device': 'iPad1', 'of': 'mac1', 'seen_ms': 1700000000000, 'own': false},
        {'device': 'bar', 'of': 'mac2', 'seen_ms': 1700000000000, 'own': false},
      ];
    }

    testWidgets('a display gets tip suggestions of its own; the others follow the location', (tester) async {
      final t = await pumpLocation(tester, hub: twoDisplays);
      await open(tester);
      // the displays the hub heard from stand beside "Every display"
      expect(find.byKey(const ValueKey('guest-scope:')), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('guest-scope:'))).selected, isTrue);
      expect(find.widgetWithText(ChoiceChip, 'iPad1'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'bar'), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-own')), findsNothing);

      // one that has none of its own says what it follows, and has no boxes
      await press(tester, 'guest-scope:ipad1');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('guest-own'))).value, isFalse);
      expect(find.text('Off: iPad1 follows Every display'), findsOneWidget);
      expect(says(tester, 'guest-follows'), 'Suggests a tip of 18%, 20% and 25% before tax.');
      expect(find.byKey(const ValueKey('guest-tips-on')), findsNothing);

      // its own start as the location's, and are then its own
      await press(tester, 'guest-own');
      expect(find.text('Only iPad1 follows what is set below (linked to mac1)'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('guest-tip-percent:2'))).controller!.text, '25');
      await type(tester, 'guest-tip-percent:0', '10');
      await type(tester, 'guest-tip-percent:1', '15');
      await type(tester, 'guest-tip-percent:3', '30');
      await press(tester, 'guest-tip-tap');
      await press(tester, 'guest-no-tip-on');
      // the location's own are as they were, behind the first chip
      await press(tester, 'guest-scope:');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('guest-tip-percent:0'))).controller!.text, '18');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('guest-tip-tap'))).value, isFalse);
      await press(tester, 'guest-display-save');
      expect(
        t.hub.guestDisplayRules,
        rulesKept(
          tips: true,
          devices: {
            'ipad1': ownKept(tips: true, percents: [10, 15, 25, 30], tap: true, noTip: true),
          },
        ),
      );
      expect(rowWords(tester), startsWith('Suggests a tip of 18%, 20% and 25% before tax; 1 display has its own.'));

      // opened again, its own are there; turned off, it follows the location again
      await open(tester);
      await press(tester, 'guest-scope:ipad1');
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('guest-own'))).value, isTrue);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('guest-tip-percent:3'))).controller!.text, '30');
      await press(tester, 'guest-own');
      expect(says(tester, 'guest-follows'), 'Suggests a tip of 18%, 20% and 25% before tax.');
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules, rulesKept(tips: true));
    });

    testWidgets('which displays there are is for a hub to say: a box that was not told says so', (tester) async {
      final t = await pumpLocation(
        tester,
        hub: (hub) {
          twoDisplays(hub);
          hub.failsOn.add('/guest-display/displays');
        },
      );
      await tester.tap(find.byKey(const ValueKey('guest-display')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // (it waits for the list, and there is none to wait for)
      expect(find.byKey(const ValueKey('guest-scope:')).hitTestable(), findsOneWidget);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('guest-scope-none')),
        findsNothing,
        reason: 'it said that the hub has heard from none',
      );
      expect(says(tester, 'guest-scope-unread'), 'The displays could not be read. Something went wrong on the hub.');
      // what goes for every display can be set all the same
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('guest-scope:'))).selected, isTrue);
      t.hub.failsOn.clear();
      await tester.tap(find.widgetWithText(TextButton, 'Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('guest-scope-unread')), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'iPad1'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'bar'), findsOneWidget);
    });

    testWidgets('a display that was not looked at keeps its own, and one the hub lost stays listed', (tester) async {
      final t = await pumpLocation(
        tester,
        hub: (hub) {
          hub.guestDisplayRules = rulesKept(
            tips: true,
            devices: {
              'patio': ownKept(tips: true, percents: [20]),
            },
          );
          hub.guestDisplaysSeen = []; // a hub that restarted: it has heard from none yet
        },
      );
      expect(rowWords(tester), contains('1 display has its own'));
      await open(tester);
      expect(find.widgetWithText(ChoiceChip, 'patio'), findsOneWidget);
      await press(tester, 'guest-tip-base:after_tax');
      await press(tester, 'guest-display-save');
      expect(
        t.hub.guestDisplayRules,
        rulesKept(
          tips: true,
          base: 'after_tax',
          devices: {
            'patio': ownKept(tips: true, percents: [20]),
          },
        ),
      );
    });

    testWidgets('something wrong under another display is said where the manager is, and nothing is saved', (
      tester,
    ) async {
      await pumpLocation(tester, hub: twoDisplays);
      await open(tester);
      await press(tester, 'guest-scope:bar');
      await press(tester, 'guest-own');
      await type(tester, 'guest-tip-percent:0', '500');
      expect(canSave(tester), isFalse);
      await press(tester, 'guest-scope:');
      expect(
        says(tester, 'guest-display-elsewhere'),
        'Something typed under bar is not right yet: look there before saving.',
      );
      expect(canSave(tester), isFalse);
      // its own turned off, what was typed there no longer counts
      await press(tester, 'guest-scope:bar');
      await press(tester, 'guest-own');
      expect(canSave(tester), isTrue);
    });

    testWidgets('with no display heard from yet, the page says how one comes to be listed', (tester) async {
      await pumpLocation(tester);
      await open(tester);
      expect(find.byKey(const ValueKey('guest-scope:')), findsNothing);
      expect(says(tester, 'guest-scope-none'), startsWith('These go for every guest display.'));
      expect(find.byKey(const ValueKey('guest-tips-on')), findsOneWidget);
    });

    testWidgets('a hub that knows the setting but not the list of displays still sets the location\'s', (tester) async {
      final t = await pumpLocation(tester, hub: (hub) => hub.guestDisplaysSeen = null);
      await open(tester);
      expect(find.byKey(const ValueKey('guest-scope-none')), findsOneWidget);
      await press(tester, 'guest-tips-on');
      await press(tester, 'guest-display-save');
      expect(t.hub.guestDisplayRules!['tips'], isTrue);
    });

    testWidgets('a hub older than the option says so and has nothing to open', (tester) async {
      await pumpLocation(tester, older: true);
      expect(rowWords(tester), 'This hub is older than the guest displays: update it (sudo hubctl update)');
      await open(tester);
      expect(find.byKey(const ValueKey('guest-display-save')), findsNothing);
    });
  });
}
