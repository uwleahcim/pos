import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'counter_test.dart' show takeout;
import 'customers_test.dart' show linda, lindaDigits;
import 'delivery_test.dart' show stand;
import 'details.dart';
import 'hub.dart';

/// Orders that open with nothing asked (docs/order-details.md): To go goes straight to the order, whose
/// details are boxes on it. A name is never needed. Nothing is opened by looking: the first dish opens the
/// order, and so does leaving one somebody said something of. What the kitchen or the driver cannot do
/// without is asked for when the order is sent. On a phone the boxes are one slim line until tapped, and
/// an email address is one more of the details where the hub keeps one.
///
/// A table that opens at the tap is in table_servers_test.dart, a bar tab that does in tabs_test.dart.

Finder key(String name) => find.byKey(ValueKey(name));

String typed(WidgetTester tester, String name) => tester.widget<TextField>(key(name)).controller!.text;

String says(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.byType(Text))).data!;

Future<void> tapKey(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// Enter in the box that has the cursor: what is typed there is done.
Future<void> enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// What was sent for the one order the terminal opened, each as its kind.
List<String> kinds(Terminal t) => [for (final (_, op) in t.hub.sent) op['kind'] as String];

Map<String, dynamic> created(Terminal t) => (t.hub.sent.first.$2['data'] as Map).cast<String, dynamic>();

/// The list of checks on a phone, at a hub that keeps email addresses when [emails].
Future<Terminal> pumpPhone(WidgetTester tester, {Size size = const Size(390, 800), bool emails = false}) async {
  final t = await stand(tester, size: size);
  t.hub.emails = emails;
  await pumpOrdersOn(tester, t);
  return t;
}

void main() {
  group('To go asks nothing', () {
    testWidgets('it is the order at once, and an order nobody put anything on is no order', (tester) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(key('order-details'), findsOneWidget);
      expect((typed(tester, 'takeout-name'), typed(tester, 'takeout-phone')), ('', ''));
      expect(detailsOpen(tester), isFalse); // the rest is under the arrow, out of the way of the menu
      expect(t.hub.sent, isEmpty);
      await leaveOrder(tester);
      expect(find.byType(OrderScreen), findsNothing);
      expect(t.hub.sent, isEmpty);
      await stop(tester);
    });

    testWidgets('the first dish opens it with no name, and the name typed later is written then', (tester) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      await ringDish(tester);
      expect(kinds(t), ['create', 'add_line']);
      final data = created(t);
      expect((data['order_type'], data['channel'], data['stage']), ('takeout', 'counter', 'new'));
      expect(data.containsKey('customer_name'), isFalse);
      expect(data['quoted_minutes'], 15); // quoted as the counter is, with nothing asked
      expect(missing(tester), isNull); // nothing stands between it and the kitchen: a name is never needed

      // at the end of the call, or when they come for it
      await tester.enterText(key('takeout-name'), '  Linda   Chen ');
      await enter(tester);
      final (_, last) = t.hub.sent.last;
      expect(last['kind'], 'set_field');
      expect(last['data'], {'customer_name': 'Linda Chen', 'by': 'Mike', 'by_id': 's3'});
      await stop(tester);
    });

    testWidgets('a name typed before the first dish is on the order from the start', (tester) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      await tester.enterText(key('takeout-name'), 'Linda');
      await tester.pump(); // the cursor still in the box: a dish is tapped next
      await ringDish(tester);
      expect(kinds(t), ['create', 'add_line']);
      expect(created(t)['customer_name'], 'Linda');
      await stop(tester);
    });

    testWidgets('an order left with a name or a number on it is kept, to ring in later', (tester) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      await tester.enterText(key('takeout-phone'), '781 555 0101');
      await tester.pump();
      await leaveOrder(tester);
      expect(kinds(t), ['create']);
      expect((created(t)['phone'], created(t).containsKey('customer_name')), ('781 555 0101', false));
      await stop(tester);
    });

    testWidgets('the name of an order that has none is typed the next time it is open', (tester) async {
      final t = await pumpOrders(tester, [takeout('o5', no: 12, name: '', channel: 'phone')]);
      await tester.tap(find.text('To go · phone')); // what the list calls an order with no name
      await tester.pumpAndSettle();
      expect(typed(tester, 'takeout-name'), '');
      await tester.enterText(key('takeout-name'), 'Linda');
      await tester.pump();
      await leaveOrder(tester); // no Save to tap: leaving keeps it
      expect(written(t.hub.opsFor('o5'))['customer_name'], 'Linda');
      await stop(tester);
    });

    testWidgets('a name taken off again is written as no name', (tester) async {
      final t = await pumpOrders(tester, [takeout('o5', no: 12, channel: 'phone')]);
      await tester.tap(find.text('Linda · phone'));
      await tester.pumpAndSettle();
      expect(typed(tester, 'takeout-name'), 'Linda');
      await tester.enterText(key('takeout-name'), '');
      await enter(tester);
      expect(written(t.hub.opsFor('o5'))['customer_name'], '');
      await stop(tester);
    });
  });

  group('what cannot be skipped is asked for when the order is sent', () {
    testWidgets('a delivery with nowhere to go is not sent: its details open and say why', (tester) async {
      final t = await stand(tester);
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tapKey(tester, 'handover:delivery');
      expect(missing(tester), 'Type the address it goes to.');
      await ringDish(tester); // rung in all the same: nothing stops the order being taken
      expect(detailsOpen(tester), isFalse);
      expect(kinds(t).first, 'create');

      await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
      await tester.pumpAndSettle();
      expect(says(tester, 'details-needed'), 'Type the address it goes to.');
      expect(detailsOpen(tester), isTrue); // at the box that is missed
      expect(find.byType(Dialog), findsNothing); // no payment was asked for
      expect(kinds(t), isNot(contains('fire')));
      await stop(tester);
    });

    testWidgets('an order for later with no time picked is not sent either', (tester) async {
      final t = await stand(tester);
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tapKey(tester, 'takeout-later');
      expect(missing(tester), 'Pick the time it is for.');
      await ringDish(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
      await tester.pumpAndSettle();
      expect(says(tester, 'details-needed'), 'Pick the time it is for.');
      expect(kinds(t), isNot(contains('fire')));
      await stop(tester);
    });
  });

  group('on a phone', () {
    testWidgets('the name and the number are one slim line, faint while empty', (tester) async {
      final t = await pumpPhone(tester);
      await tapKey(tester, 'to-go');
      expect(tester.takeException(), isNull);
      // no boxes: the menu has the room
      expect(key('takeout-name'), findsNothing);
      expect(key('takeout-phone'), findsNothing);
      expect((says(tester, 'takeout-name-line'), says(tester, 'takeout-phone-line')), ('Name', 'Phone'));
      expect(tester.getSize(key('order-details')).height, lessThan(36));
      expect(t.hub.sent, isEmpty);
      await stop(tester);
    });

    testWidgets('a tap on the number opens the boxes with the cursor there, and they fold away when left', (
      tester,
    ) async {
      final t = await pumpPhone(tester);
      await tapKey(tester, 'to-go');
      await tapKey(tester, 'takeout-phone-line');
      expect(key('takeout-name'), findsOneWidget);
      expect(tester.widget<TextField>(key('takeout-phone')).focusNode!.hasFocus, isTrue);
      expect(key('takeout-phone-line'), findsNothing);
      await tester.enterText(key('takeout-phone'), '781 555 0101');
      await enter(tester);
      // folded away again, saying what was typed
      expect(key('takeout-phone'), findsNothing);
      expect((says(tester, 'takeout-name-line'), says(tester, 'takeout-phone-line')), ('Name', '781 555 0101'));

      await tapKey(tester, 'takeout-name-line');
      expect(tester.widget<TextField>(key('takeout-name')).focusNode!.hasFocus, isTrue);
      await tester.enterText(key('takeout-name'), 'Linda');
      await enter(tester);
      expect(says(tester, 'takeout-name-line'), 'Linda');
      await leaveOrder(tester);
      expect((created(t)['customer_name'], created(t)['phone']), ('Linda', '781 555 0101'));
      await stop(tester);
    });

    testWidgets('the arrow opens the rest, with the boxes over it; closed, it is the slim line again', (tester) async {
      await pumpPhone(tester);
      await tapKey(tester, 'to-go');
      await openDetails(tester);
      expect(key('takeout-name'), findsOneWidget);
      expect(key('channel:phone'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await closeDetails(tester);
      expect(key('takeout-name'), findsNothing);
      expect(key('takeout-name-line'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a bar tab has its name on the slim line, and a tap on it or on the title types it', (tester) async {
      final t = await pumpPhone(tester);
      await tapKey(tester, 'new-tab');
      expect(says(tester, 'tab-name-line'), 'Name on the tab');
      expect(key('details-more'), findsNothing); // a tab has a name and nothing else to say
      await tapKey(tester, 'tab-name-line');
      await tester.enterText(key('tab-name'), 'Kim');
      await enter(tester);
      expect(says(tester, 'tab-name-line'), 'Kim');
      await tapKey(tester, 'order-title');
      expect(tester.widget<TextField>(key('tab-name')).focusNode!.hasFocus, isTrue);
      await leaveOrder(tester);
      expect(created(t)['customer_name'], 'Kim');
      await stop(tester);
    });

    testWidgets('a 320-wide phone with large type: the line, the boxes and the rest all fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPhone(tester, size: const Size(320, 640), emails: true);
      await tapKey(tester, 'to-go');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'takeout-name-line');
      expect(tester.takeException(), isNull);
      await openDetails(tester);
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'handover:delivery');
      expect(tester.takeException(), isNull);
      final screen = tester.getRect(find.byType(Scaffold).first);
      for (final box in ['takeout-name', 'takeout-phone', 'takeout-email', 'details-more']) {
        final rect = tester.getRect(key(box));
        expect(rect.left >= 0 && rect.right <= screen.right, isTrue, reason: '$box $rect');
      }
      await stop(tester);
    });
  });

  group('an email address', () {
    testWidgets('is one of the details where the hub keeps it, and is kept as typed without its spaces', (
      tester,
    ) async {
      final t = await stand(tester);
      t.hub.emails = true;
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tester.enterText(key('takeout-email'), ' Linda.Chen@Example.com ');
      await enter(tester);
      expect(key('email-odd'), findsNothing);
      await leaveOrder(tester); // an address is something said of the customer: the order is kept
      expect(kinds(t), ['create']);
      expect(created(t)['email'], 'Linda.Chen@Example.com');
      await stop(tester);
    });

    testWidgets('one that does not look like an address is said so, and kept all the same', (tester) async {
      final t = await stand(tester);
      t.hub.emails = true;
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tester.enterText(key('takeout-email'), 'linda at example');
      await tester.pumpAndSettle();
      expect(key('email-odd'), findsOneWidget);
      expect(missing(tester), isNull); // it never stands between the order and the kitchen
      await ringDish(tester);
      expect(created(t)['email'], 'lindaatexample');
      await stop(tester);
    });

    testWidgets('a hub older than the address has no box for it', (tester) async {
      final t = await stand(tester);
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      expect(key('takeout-email'), findsNothing);
      await stop(tester);
    });

    testWidgets('a customer who gave one before has it filled in with their name', (tester) async {
      final t = await stand(tester);
      t.hub
        ..emails = true
        ..customers[lindaDigits] = {...linda(), 'email': 'linda@example.com'};
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tester.enterText(key('takeout-phone'), '781 555 1234');
      await tester.pump(const Duration(milliseconds: 500)); // the typing pauses
      await tester.pumpAndSettle();
      expect((typed(tester, 'takeout-name'), typed(tester, 'takeout-email')), ('Linda Chen', 'linda@example.com'));
      await ringDish(tester);
      final data = created(t);
      expect(
        (data['customer_name'], data['phone'], data['email']),
        ('Linda Chen', '781 555 1234', 'linda@example.com'),
      );
      await stop(tester);
    });

    testWidgets('an address somebody typed is not replaced by the one the customer gave before', (tester) async {
      final t = await stand(tester);
      t.hub
        ..emails = true
        ..customers[lindaDigits] = {...linda(), 'email': 'linda@example.com'};
      await pumpOrdersOn(tester, t);
      await newToGo(tester);
      await tester.enterText(key('takeout-email'), 'work@example.com');
      await tester.pump();
      await tester.enterText(key('takeout-phone'), '781 555 1234');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(typed(tester, 'takeout-email'), 'work@example.com');
      await stop(tester);
    });
  });
}
