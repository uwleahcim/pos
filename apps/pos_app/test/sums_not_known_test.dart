// A sum that is not known (docs/through-an-outage.md). A check and what it comes to are two answers of the hub, asked
// for together: one can be lost alone, and a hub can fail on one of them. The check said "Subtotal 0.00" and
// "Due 0.00" then, its dishes stood there without a choice or a price, and an order to go was sent with nobody asked
// for its money. And what this device rang in while no hub answered was forgotten with the screen it was rung in on:
// the check opened again stood there with a sum that left those dishes out.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/money.dart' show notKnown;
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'hub.dart';
import 'reading_nothing_failed_test.dart' show RatesKept, Slow, slowTerminal;

Finder key(String name) => find.byKey(ValueKey(name));

const quart = "General Tso's Chicken (Quart)";

/// A quart of it with brown rice, as the hub keeps it on an order.
Map<String, dynamic> chicken({bool fired = false}) => {
  ...line(quart, fired: fired),
  'request': {
    'variant_id': 'GTC:quart',
    'entry_id': 'dinner:87',
    'selections': [
      {'group_id': 'rice', 'option_id': 'rice:brown'},
    ],
  },
  'priced': {
    'item': 'GTC',
    'entry_id': 'dinner:87',
    'variant_id': 'GTC:quart',
    'unit_price': '25.95',
    'tax_class': 'prepared_food',
    'modifiers': [
      {'label': 'White rice', 'price': '0.00', 'defaulted': true},
      {'label': 'Brown rice', 'price': '1.00'},
    ],
  },
};

/// What the hub says that quart comes to.
Map<String, dynamic> whatItComesTo({String paid = '0.00', String due = '27.77'}) => {
  'lines': [
    {
      'line_id': 'L1',
      'name': quart,
      'qty': 1,
      'unit_price': '25.95',
      'total': '25.95',
      'modifiers': [
        {'label': 'Brown rice', 'price': '1.00', 'amount': '1.00'},
      ],
    },
  ],
  'subtotal': '25.95',
  'tax_rate_pct': '7.00',
  'tax': '1.82',
  'total': '27.77',
  'paid': paid,
  'due': due,
};

/// Order 12 of a customer who calls: the dish above, [sent] to the kitchen or not yet.
Map<String, dynamic> linda({bool sent = false, bool paid = false}) => {
  'order_id': 'o1',
  'status': 'open',
  'fields': {
    'order_type': 'takeout',
    'order_no': 12,
    'customer_name': 'Linda',
    'channel': 'phone',
    'stage': 'new',
    'bag': {'items': const <Object>[], 'by': 'Amy'},
  },
  'lines': {'L1': chicken(fired: sent)},
  'fired': sent ? {'': '2026-11-16T18:00:00'} : <String, dynamic>{},
  'payments': paid
      ? {
          'P1': <String, dynamic>{'method': 'cash', 'amount': '27.77', 'by': 'Amy'},
        }
      : <String, dynamic>{},
  if (paid) 'due': '0.00',
};

bool ofItsSums(Uri url) => url.path == '/orders/o1/check';

/// The hub fails on what the check comes to, and on nothing else.
http.Response? failsOnSums(Uri url) => ofItsSums(url) ? http.Response('Internal Server Error', 500) : null;

void main() {
  /// The check opened as a tap on it opens it: from the list of the home screen, over a page to go back to; or a new
  /// one, with the fields it is [opening] with. [meanwhile] is what is done to it since the list was read.
  Future<void> open(
    WidgetTester tester,
    Terminal t, {
    Size size = const Size(1100, 800),
    Changed? opening,
    void Function()? meanwhile,
  }) async {
    tester.view.physicalSize = size;
    await t.api.listOrders(status: 'open').then((_) {}, onError: (_) {}); // (as the home screen does)
    meanwhile?.call();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OrderScreen(
                    api: t.api,
                    outbox: t.outbox,
                    photos: t.photos,
                    orderId: 'o1',
                    session: t.session,
                    known: t.api.ordersHeld(status: 'open')?.firstOrNull,
                    opening: opening,
                  ),
                ),
              ),
              child: const Text('next customer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('next customer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// A moment later: the check asks again by itself 2 seconds after an answer that was lost.
  Future<void> later(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// A quart of General Tso's, rung in on the menu: with white rice, as it comes.
  Future<void> ring(WidgetTester tester) async {
    for (final tile in ['s:dinner/chefs', 'e:dinner:87:GTC', 'req-variant:GTC:quart']) {
      await tester.tap(key(tile));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  final foot = key('check-foot');
  Finder inFoot(Finder what) => find.descendant(of: foot, matching: what);
  Finder inCheck(Finder what) => find.descendant(of: key('check-rows'), matching: what);

  group('a check whose prices did not come', () {
    /// The check of table A1, or Linda's order, whose sums the hub fails on.
    Future<(Terminal, Slow)> failing(
      WidgetTester tester, {
      Map<String, dynamic>? order,
      Size? size,
      Map<String, dynamic>? meanwhile, // what it is by now, where the list was read before that
    }) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub
        ..orders.add(order ?? table('o1', {'L1': chicken()}))
        ..check = whatItComesTo();
      slow.refuse = failsOnSums;
      await open(
        tester,
        t,
        size: size ?? const Size(1100, 800),
        meanwhile: meanwhile == null ? null : () => t.hub.orders[0] = meanwhile,
      );
      return (t, slow);
    }

    testWidgets('stands with the choices and the prices of its dishes, and says no sum', (tester) async {
      final (_, slow) = await failing(tester);
      expect(inCheck(find.text(quart)), findsOneWidget);
      expect(inCheck(find.text('Brown rice')), findsOneWidget);
      expect(inCheck(find.text('White rice')), findsNothing, reason: 'it comes with that');
      expect(inCheck(find.text('25.95')), findsOneWidget);
      expect(find.textContaining('0.00'), findsNothing, reason: 'nobody knows that nothing is due');
      // the subtotal, the tax (of a rate nobody here knows) and the total
      expect(inFoot(find.text(notKnown)), findsNWidgets(3));
      expect(inFoot(find.text('Sales tax')), findsOneWidget);
      // two seconds later it is asked for again, and is there
      slow.refuse = (_) => null;
      await later(tester);
      expect(inFoot(find.text('27.77')), findsOneWidget);
      expect(find.text(notKnown), findsNothing);
      expect(inFoot(find.text('Sales tax 7%')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('has the buttons of a check, though nobody here knows the price of a single dish', (tester) async {
      await failing(tester, order: table('o1', {'L1': line('Egg roll')}));
      expect(inCheck(find.text('Egg roll')), findsOneWidget);
      // (the hub prints the bill: it may know what this screen was not told)
      expect(key('bill'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('says no sum on a phone\'s tab', (tester) async {
      final (_, slow) = await failing(tester, size: const Size(390, 844));
      Text tab() => tester.widget(find.descendant(of: theCheckTab, matching: find.textContaining('Check')));
      expect(tab().data, 'Check');
      slow.refuse = (_) => null;
      await later(tester);
      expect(tab().data, r'Check $27.77');
      await stop(tester);
    });

    testWidgets('closes only where the hub finds nothing owed: no box asks for money nobody can name', (tester) async {
      final (t, _) = await failing(tester);
      await tester.tap(key('action:Close'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Dialog), findsNothing);
      final (_, close) = t.hub.sent.single;
      expect(close['kind'], 'close');
      expect(close['data'], containsPair('nothing_due', true));
      await stop(tester);
    });

    testWidgets('of an order to go asks for its money before it is sent: the hub is asked once more', (tester) async {
      final (t, slow) = await failing(tester, order: linda());
      expect(key('action:Send'), findsNothing, reason: 'it went to the kitchen with nobody asked for its money');
      slow.refuse = (_) => null;
      await tester.tap(key('action:Pay & send'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.descendant(of: find.byType(Dialog), matching: find.textContaining('27.77')), findsWidgets);
      await tester.tap(key('tender:27.77'));
      await tester.pump();
      await tester.tap(key('pay-send'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['pay', 'fire']);
      await stop(tester);
    });

    testWidgets('and where it still says nothing, asks whether it goes unpaid', (tester) async {
      final (t, _) = await failing(tester, order: linda());
      Future<void> press(Finder what) async {
        await tester.tap(what);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await press(key('action:Pay & send'));
      expect(find.text('Send it without taking money?'), findsOneWidget);
      expect(
        find.text(
          'What this order comes to could not be read. Something went wrong on the hub. '
          'It goes to the kitchen now, and is paid for later.',
        ),
        findsOneWidget,
      );
      await press(find.widgetWithText(TextButton, 'Not now'));
      expect(t.hub.sent, isEmpty);
      expect(foot, findsOneWidget, reason: 'the order stays up');
      await press(key('action:Pay & send'));
      await press(find.widgetWithText(FilledButton, 'Send unpaid'));
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['fire']);
      expect(foot, findsNothing);
      expect(find.text('next customer'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('of an order that was paid is sent at once', (tester) async {
      final (t, _) = await failing(tester, order: linda(paid: true));
      expect(key('action:Pay & send'), findsNothing);
      await tester.tap(key('action:Send'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Dialog), findsNothing);
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['fire']);
      expect(foot, findsNothing);
      await stop(tester);
    });

    testWidgets('and was paid at another screen since the list was read, is sent at once too', (tester) async {
      await failing(tester, order: linda(), meanwhile: linda(paid: true));
      expect(key('action:Pay & send'), findsNothing, reason: 'its money was asked for twice');
      expect(key('action:Send'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('of an order that was paid, and has a dish more now, asks for money again', (tester) async {
      await failing(tester, order: linda(paid: true));
      await ring(tester);
      expect(inCheck(find.text(quart)), findsNWidgets(2));
      expect(key('action:Send'), findsNothing, reason: 'the second dish went to the kitchen with nobody asked for it');
      expect(key('action:Pay & send'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('and was paid by the time its money is to be taken, says so and takes none', (tester) async {
      final (t, slow) = await failing(tester, order: linda(sent: true));
      t.hub.check = whatItComesTo(paid: '27.77', due: '0.00');
      slow.refuse = (_) => null;
      await tester.tap(key('pay'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Dialog), findsNothing, reason: 'a box that asks for \$0.00');
      expect(find.text('Nothing is due on it any more.'), findsOneWidget);
      expect(t.hub.sent, isEmpty);
      await stop(tester);
    });

    testWidgets('says so when money is to be taken on it, and takes none', (tester) async {
      final (t, slow) = await failing(tester, order: linda(sent: true));
      expect(inFoot(find.text('Due')), findsOneWidget);
      Future<void> pay() async {
        await tester.tap(key('pay'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await pay();
      expect(find.byType(Dialog), findsNothing);
      expect(
        find.text('What this order comes to could not be read. Something went wrong on the hub. Nothing was taken.'),
        findsOneWidget,
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1)); // (the words go by themselves, and stood over the button)
      }
      slow.refuse = (_) => null;
      await pay();
      expect(find.descendant(of: find.byType(Dialog), matching: find.textContaining('27.77')), findsWidgets);
      expect(t.hub.sent, isEmpty);
      await stop(tester);
    });
  });

  group('what this device rang in while no hub answers', () {
    /// Table A1 has an egg roll at 3.00, which this device read; then no hub answers any more.
    Future<Terminal> cutOff(WidgetTester tester, {bool read = true}) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      t.hub
        ..orders.add(table('o1', {'L1': line('Egg roll')}))
        ..check = {
          'lines': [
            {'line_id': 'L1', 'name': 'Egg roll', 'qty': 1, 'unit_price': '3.00', 'total': '3.00'},
          ],
          'subtotal': '3.00',
          'tax_rate_pct': '7.00',
          'tax': '0.21',
          'total': '3.21',
          'paid': '0.00',
          'due': '3.21',
        };
      if (read) {
        await open(tester, t);
        await stop(tester);
      }
      // (the menu is there all the same: a device has it, and every dish, on its own disk)
      slow.away = (url) => !url.path.startsWith('/menu') || url.path == '/menu/price';
      await open(tester, t);
      return t;
    }

    testWidgets('keeps its price and its choices when the check is left and opened again', (tester) async {
      final t = await cutOff(tester);
      await ring(tester);
      final rung = inCheck(find.text(quart));
      expect(rung, findsOneWidget);
      expect(inCheck(find.text('24.95')), findsOneWidget);
      expect(inFoot(find.text('29.91')), findsOneWidget); // 27.95 and 1.96 of tax
      await stop(tester);
      await open(tester, t);
      expect(rung, findsOneWidget);
      expect(inCheck(find.text('24.95')), findsOneWidget, reason: 'it was forgotten with the screen');
      expect(inFoot(find.text('29.91')), findsOneWidget);
      // and its choices can be changed: they were "no menu choices to change"
      await tester.tap(rung);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.widgetWithText(FilledButton, 'Update'), findsOneWidget);
      await stop(tester);
      t.outbox.dispose(); // it would try the hub again in three seconds
    });

    testWidgets('and sent, is not changed into a cheaper one without the word a void takes', (tester) async {
      // (nobody was asked: the hub refused the change when it was back, and the dish stood there as it was)
      final t = await cutOff(tester);
      await ring(tester);
      await t.outbox.add('o1', 'fire', {'course': '*'});
      await tester.pump();
      await tester.tap(inCheck(find.text(quart)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text('Pint')));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'Update'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Voiding a sent dish needs a hub or the cloud, and none answers now.'), findsOneWidget);
      expect([for (final op in t.outbox.localOps('o1')) op['kind']], ['add_line', 'fire']);
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('stands alone on a check this device never read, with its price and with no sum', (tester) async {
      final t = await cutOff(tester, read: false);
      await ring(tester);
      expect(inCheck(find.text(quart)), findsOneWidget);
      expect(inCheck(find.text('24.95')), findsOneWidget);
      // (its price stood there for all that the table owes)
      expect(inFoot(find.text(notKnown)), findsNWidgets(3));
      expect(inFoot(find.text('24.95')), findsNothing);
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('keeps its check open while nobody can say what that comes to', (tester) async {
      // (it stood there as closed, with nobody asked for the money. The hub refused it when it was back: an hour
      // after the guest had gone, it may be)
      final t = await cutOff(tester, read: false);
      await ring(tester);
      await tester.tap(key('action:Close'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Dialog), findsNothing);
      expect(
        find.textContaining(
          RegExp(r'^What this check comes to could not be read\..* It stays open: close it once a hub answers\.$'),
        ),
        findsOneWidget,
      );
      expect([for (final op in t.outbox.localOps('o1')) op['kind']], ['add_line']);
      await stop(tester);
      t.outbox.dispose();
    });
  });

  group('an order that was started here', () {
    /// A new order at the counter, while no hub answers.
    Future<Terminal> fresh(WidgetTester tester, {Size size = const Size(1100, 800), RatesKept? cache}) async {
      final (t, slow) = await slowTerminal(tester, (_) => false, cache: cache);
      slow.away = (url) => !url.path.startsWith('/menu') || url.path == '/menu/price';
      await open(
        tester,
        t,
        size: size,
        opening: Changed([Fields.orderType('takeout'), Fields.channel('counter'), Fields.stage('new')]),
      );
      return t;
    }

    testWidgets('comes to nothing while nothing is on it', (tester) async {
      final t = await fresh(tester, size: const Size(390, 844));
      final tab = find.descendant(of: theCheckTab, matching: find.textContaining('Check'));
      expect(tester.widget<Text>(tab).data, r'Check $0.00');
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('comes to what its dishes cost, though no hub answers', (tester) async {
      final t = await fresh(tester);
      await ring(tester);
      expect(inCheck(find.text('24.95')), findsOneWidget);
      expect(inFoot(find.text('24.95')), findsOneWidget, reason: 'all of it is here');
      // (this device was never told a tax rate, so the tax and the total are not known)
      expect(inFoot(find.text(notKnown)), findsNWidgets(2));
      await stop(tester);
      t.outbox.dispose();
    });

    testWidgets('and to the tax on them, on a device that has read a check before', (tester) async {
      const rates = {
        'tax_lines': [
          {'name': 'Sales tax', 'rate_pct': '7.00', 'amount': '0.00'},
        ],
        'tax_rate_pct': '7.00',
      };
      final t = await fresh(tester, cache: const RatesKept(rates));
      await ring(tester);
      for (final sum in ['24.95', '1.75', '26.70']) {
        expect(inFoot(find.text(sum)), findsOneWidget, reason: sum);
      }
      expect(inFoot(find.text(notKnown)), findsNothing);
      await stop(tester);
      t.outbox.dispose();
    });
  });
}
