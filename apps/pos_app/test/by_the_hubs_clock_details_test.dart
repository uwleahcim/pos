import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_screen.dart';

import 'by_the_hubs_clock_everywhere_test.dart' show device, devices, hubNow, two;
import 'catering_test.dart' show platters, said, tapKey;
import 'delivery_test.dart' show elm, enterAddress, key, order;
import 'details.dart';
import 'hub.dart';
import 'order_details_test.dart' show at, kept, quote;
import 'quote_times_test.dart' show quotesNow;

/// A to-go order's details go by the hub's clock too (audit of 2026-12-24, third batch; the rule is in
/// docs/when-something-breaks.md, "A device whose clock is a few minutes off"). A device whose own clock is
/// five minutes ahead or behind names the same time by a time button, says the same words beside the
/// buttons, and decides the same about an order sent ahead that becomes a delivery, as one that is right.
///
/// Nothing here goes by the calendar: every moment is so long before or after the test's own "now".

/// The hub's quotes with the location's own time buttons: a short one among them.
Map<String, dynamic> withShortButton(Hub hub) => {
  ...hub.quotes,
  'presets': [3, 15, 30],
};

/// How many seconds after [from] the time [promised] is.
int secondsOn(Object? promised, DateTime from) => at(promised).difference(from).inSeconds;

/// What [secondsOn] is for the time a button of [minutes] names, counted from the hub's now a moment before
/// the tap: the button names that minute and [minutes] more, on the minute, so it is up to a minute short.
/// (To the second the hub's answers tell the time by, and however long a loaded machine takes to tap. A
/// device five minutes off that goes by its own clock is 300 seconds out.)
Matcher named(int minutes) => inInclusiveRange(minutes * 60 - 63, minutes * 60 + 60);

/// A to-go order by phone the kitchen was sent ahead, quoted 20 minutes: the hub prints its ticket at
/// [printsAt], 20 minutes before the time the customer named.
Map<String, dynamic> sentAhead(DateTime printsAt) {
  final o = order(later: true, sent: true);
  (o['fields'] as Map<String, dynamic>)['promised_at'] = printsAt
      .add(const Duration(minutes: 20))
      .millisecondsSinceEpoch;
  return o;
}

/// A new to-go order on [t], as the list of checks opens it.
Future<void> newOrder(WidgetTester tester, Terminal t) async {
  await pumpOrdersOn(tester, t);
  await tapKey(tester, 'to-go');
}

/// [order] on [t], as the list of checks opens it: with no clock handed in.
Future<void> pumpOrder(WidgetTester tester, Terminal t, Map<String, dynamic> order) async {
  t.hub
    ..check = platters()
    ..orders.add(order);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(
        api: t.api,
        outbox: t.outbox,
        photos: t.photos,
        orderId: order['order_id'] as String,
        session: t.session,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Makes the order on the screen a delivery to Elm Street, by its details.
Future<void> makeDelivery(WidgetTester tester) async {
  await openDetails(tester);
  await tapKey(tester, 'handover:delivery');
  await enterAddress(tester, elm);
  await tester.pumpAndSettle();
  await closeDetails(tester);
}

void main() {
  group('a time button names its time from the hub\'s now', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, "30 min" on a new order is 30 minutes on by the hub\'s clock', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        await newOrder(tester, t);
        final before = hubNow(ahead);
        await pickWhen(tester, '30');
        expect(whenLit(tester), '30');
        expect(quote(tester), endsWith(': the ticket prints 15 min before'));
        await ringDish(tester);
        final data = (t.hub.sent.first.$2['data'] as Map).cast<String, dynamic>();
        expect((data['for_later'], data['quoted_minutes']), (true, 15));
        expect(secondsOn(data['promised_at'], before), named(30));
        expect(at(data['promised_at']).second, 0); // on the minute, like a time picked by hand
        await stop(tester);
      });

      testWidgets('on a device that is $name, a short button moves an order the hub keeps for later', (tester) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = withShortButton(t.hub);
        // (for a day and two hours from now: no day's end comes into it)
        t.hub.orders.add(kept('o5', promisedAt: hubNow(ahead).add(const Duration(hours: 26))));
        await pumpOrdersOn(tester, t);
        await tester.tap(find.text('Linda · phone'));
        await tester.pumpAndSettle();
        expect(whenLit(tester), 'later');
        final before = hubNow(ahead);
        await pickWhen(tester, '3');
        // Written, and for three minutes from the hub's now. (A button that named its time by the hub's
        // clock and was then asked "has that passed?" by the device's would be refused on a device that is
        // ahead: lit, with "That time has passed." under it and nothing written.)
        final data = written(t.hub.opsFor('o5'));
        expect(data.keys, contains('promised_at'));
        expect(secondsOn(data['promised_at'], before), named(3));
        expect(whenLit(tester), '3');
        await stop(tester);
      });

      testWidgets('on a device that is $name, Later after a short button starts from the time it named', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = withShortButton(t.hub);
        await newOrder(tester, t);
        await pickWhen(tester, '3');
        await pickWhen(tester, 'later');
        expect(whenLit(tester), 'later');
        expect(key('takeout-time'), findsOneWidget); // to move it from there
        expect(missing(tester), isNull); // and not "Pick the time it is for.": the button's time has not gone by
        await stop(tester);
      });
    }
  });

  group('the words beside the buttons go by the hub\'s clock', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, a rush that ends in two minutes is in a new order\'s quote', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).add(two).millisecondsSinceEpoch);
        await newOrder(tester, t);
        expect(quote(tester), 'Ready in about 35 min (busy kitchen: +20)');
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ended two minutes ago is not', (tester) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).subtract(two).millisecondsSinceEpoch);
        await newOrder(tester, t);
        expect(quote(tester), 'Ready in about 15 min');
        await stop(tester);
      });

      testWidgets('on a device that is $name, a time 17 minutes off is sooner than the 20 minute quote', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        await pumpOrder(tester, t, kept('o5', promisedAt: hubNow(ahead).add(const Duration(minutes: 20) - two)));
        expect(quote(tester), endsWith(': sooner than the 20 min quote'));
        await stop(tester);
      });

      testWidgets('on a device that is $name, a time 22 minutes off is not', (tester) async {
        final t = await device(tester, ahead: ahead);
        await pumpOrder(tester, t, kept('o5', promisedAt: hubNow(ahead).add(const Duration(minutes: 20) + two)));
        expect(quote(tester), endsWith(': the ticket prints 20 min before'));
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ends in two minutes is in a new catering order\'s lead', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).add(two).millisecondsSinceEpoch);
        await newOrder(tester, t);
        await openDetails(tester);
        await tapKey(tester, 'channel:catering');
        expect(said(tester, 'takeout-quote'), 'The kitchen gets its ticket 1 h 20 min before its time.');
        await stop(tester);
      });

      testWidgets('on a device that is $name, a rush that ended two minutes ago is not in it', (tester) async {
        final t = await device(tester, ahead: ahead);
        t.hub.quotes = quotesNow(rush: 20, until: hubNow(ahead).subtract(two).millisecondsSinceEpoch);
        await newOrder(tester, t);
        await openDetails(tester);
        await tapKey(tester, 'channel:catering');
        expect(said(tester, 'takeout-quote'), 'The kitchen gets its ticket 1 h before its time.');
        await stop(tester);
      });
    }
  });

  group('an order sent ahead that becomes a delivery is quoted again until the hub prints its ticket', () {
    for (final MapEntry(key: name, value: ahead) in devices.entries) {
      testWidgets('on a device that is $name, two minutes before the hub prints it, the kitchen starts it sooner', (
        tester,
      ) async {
        final t = await device(tester, ahead: ahead);
        await pumpOrder(tester, t, sentAhead(hubNow(ahead).add(two)));
        await makeDelivery(tester);
        expect(written(t.hub.opsFor('o1')), {
          'handover': 'delivery',
          'address': elm,
          'quoted_minutes': 45, // Delivery's minutes in place of the phone's twenty
          'by': 'Mike',
          'by_id': 's3',
        });
        expect(said(tester, 'leaving-said-words'), 'Now a delivery: the kitchen starts it 25 minutes sooner.');
        await stop(tester);
      });

      testWidgets('on a device that is $name, two minutes after the hub printed it, its quote stays', (tester) async {
        final t = await device(tester, ahead: ahead);
        await pumpOrder(tester, t, sentAhead(hubNow(ahead).subtract(two)));
        await makeDelivery(tester);
        expect(written(t.hub.opsFor('o1')), {'handover': 'delivery', 'address': elm, 'by': 'Mike', 'by_id': 's3'});
        expect(key('leaving-said'), findsNothing);
        await stop(tester);
      });
    }
  });
}
