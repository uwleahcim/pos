import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/takeout.dart';

import 'counter_test.dart' show takeout;
import 'customers_test.dart' show linda, lindaDigits;
import 'delivery_test.dart' show stand;
import 'details.dart';
import 'hub.dart';

/// Orders that open with nothing asked (docs/order-details.md): To go goes straight to the order, whose
/// details are boxes on it. A name is never needed. Nothing is opened by looking: the first dish opens the
/// order, and so does leaving one somebody said something of. What the kitchen or the driver cannot do
/// without is asked for when the order is sent. On a phone the boxes are one slim line until tapped, and
/// an email address is one more of the details where the hub keeps one. When the order is for is said by
/// buttons on the order itself: ASAP, the location's times from now, and Later.
///
/// A table that opens at the tap is in table_servers_test.dart, a bar tab that does in tabs_test.dart.

Finder key(String name) => find.byKey(ValueKey(name));

String typed(WidgetTester tester, String name) => tester.widget<TextField>(key(name)).controller!.text;

String says(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;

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

/// What the order is promised, in the words beside the buttons that say when it is for.
String quote(WidgetTester tester) => tester.widget<Text>(key('takeout-quote')).data!;

/// The minute [minutes] from this one: the time a time button names.
DateTime fromNow(int minutes) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, now.hour, now.minute).add(Duration(minutes: minutes));
}

DateTime at(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms! as int);

/// The buttons that say when the order is for, as they read, in their order on the screen.
List<String> whenButtons(WidgetTester tester) => [
  for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)))
    if (chip.key case ValueKey<String>(:final value) when value.startsWith('when:')) (chip.label as Text).data!,
];

bool whenTaps(WidgetTester tester, String id) => tester.widget<ChoiceChip>(key('when:$id')).onSelected != null;

/// Picks a time in the stock clock by typing it.
Future<void> typeTime(WidgetTester tester, String hour, String minute, String half) async {
  await tapKey(tester, 'takeout-time');
  await tester.tap(find.byTooltip('Switch to text input mode'));
  await tester.pumpAndSettle();
  final fields = find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField));
  await tester.enterText(fields.at(0), hour);
  await tester.enterText(fields.at(1), minute);
  await tester.tap(find.text(half));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// A to-go order the hub has, for [promisedAt] when the customer named its time.
Map<String, dynamic> kept(String id, {DateTime? promisedAt, bool fired = false}) {
  final order = takeout(id, no: 12, channel: 'phone', fired: fired);
  order['fields'] = <String, dynamic>{
    ...order['fields'] as Map<String, dynamic>,
    'quoted_minutes': 20,
    if (promisedAt != null) ...{'for_later': true, 'promised_at': promisedAt.millisecondsSinceEpoch},
  };
  return order;
}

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
      await tapKey(tester, 'when:later');
      expect(missing(tester), 'Pick the time it is for.');
      await ringDish(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
      await tester.pumpAndSettle();
      expect(says(tester, 'details-needed'), 'Pick the time it is for.');
      expect(kinds(t), isNot(contains('fire')));
      await stop(tester);
    });
  });

  group('when it is for', () {
    testWidgets('is said by buttons on the order itself: ASAP to start, the time buttons and Later beside it', (
      tester,
    ) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      expect(detailsOpen(tester), isFalse); // in view with the arrow shut
      expect(whenButtons(tester), ['ASAP', '15 min', '30 min', '1 h', 'Later']);
      expect(whenLit(tester), 'asap');
      expect(key('takeout-later'), findsNothing); // the switch they took the place of
      expect(quote(tester), 'Ready in about 15 min');
      expect(missing(tester), isNull);
      await ringDish(tester);
      expect(created(t).containsKey('for_later'), isFalse);
      expect(created(t)['quoted_minutes'], 15);
      await stop(tester);
    });

    testWidgets('a time button names the time that many minutes from now, like a time picked by hand', (tester) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      final before = fromNow(30);
      await pickWhen(tester, '30');
      final after = fromNow(30);
      expect(whenLit(tester), '30');
      expect(key('takeout-time'), findsNothing); // nothing more to pick
      expect(missing(tester), isNull);
      expect(quote(tester), endsWith(': the ticket prints 15 min before'));
      await ringDish(tester);
      final data = created(t);
      expect(data['for_later'], isTrue);
      expect(at(data['promised_at']), anyOf(before, after));
      expect(data['quoted_minutes'], 15); // the kitchen gets its ticket ahead of that time by the quote
      await stop(tester);
    });

    testWidgets('a time sooner than the quote is said so', (tester) async {
      await pumpOrders(tester, const []);
      await newToGo(tester);
      await tapKey(tester, 'channel:phone'); // quoted 20 minutes
      await closeDetails(tester);
      expect(quote(tester), 'Ready in about 20 min');
      await pickWhen(tester, '15');
      expect(quote(tester), endsWith(': sooner than the 20 min quote'));
      await pickWhen(tester, '60');
      expect(quote(tester), endsWith(': the ticket prints 20 min before'));
      await stop(tester);
    });

    testWidgets('an order the hub has is given a time by a button, and ASAP takes it off again', (tester) async {
      final t = await pumpOrders(tester, [kept('o5')]);
      await tester.tap(find.text('Linda · phone'));
      await tester.pumpAndSettle();
      expect(whenLit(tester), 'asap');
      final before = fromNow(60);
      await pickWhen(tester, '60');
      final after = fromNow(60);
      var data = written(t.hub.opsFor('o5'));
      expect((data['for_later'], data['quoted_minutes']), (true, 20));
      expect(at(data['promised_at']), anyOf(before, after));
      expect(whenLit(tester), '60');

      await pickWhen(tester, 'asap');
      data = written(t.hub.opsFor('o5'));
      expect(data['for_later'], isFalse);
      // promised afresh by the quote: 20 minutes from now
      final ahead = at(data['promised_at']).difference(DateTime.now());
      expect(ahead.inSeconds, inInclusiveRange(19 * 60, 20 * 60));
      expect(whenLit(tester), 'asap');
      await stop(tester);
    });

    testWidgets('Later asks for its day and time under the buttons, and says them on itself once picked', (
      tester,
    ) async {
      final t = await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      await pickWhen(tester, 'later');
      expect(whenLit(tester), 'later');
      expect(detailsOpen(tester), isFalse); // on the order, not under the arrow
      expect(find.text('Pick the time it is for.'), findsOneWidget);
      expect(quote(tester), 'The ticket prints 15 min before its time');
      expect(missing(tester), 'Pick the time it is for.');

      await tapKey(tester, 'day:tomorrow');
      await typeTime(tester, '6', '30', 'PM');
      expect(
        tester.widget<ChoiceChip>(key('when:later')).label,
        isA<Text>().having((t) => t.data, 'words', 'tomorrow 6:30 PM'),
      );
      expect(quote(tester), 'For tomorrow 6:30 PM: the ticket prints 15 min before');
      expect(missing(tester), isNull);
      // the time picked, the day and the time fold away, so the check and the menu have the room again;
      // a tap on the button brings them back, and another puts them away
      expect(key('day:tomorrow'), findsNothing);
      expect(key('takeout-time'), findsNothing);
      await tapKey(tester, 'when:later');
      expect(key('day:tomorrow'), findsOneWidget);
      await tapKey(tester, 'when:later');
      expect(key('day:tomorrow'), findsNothing);

      await ringDish(tester);
      final promised = at(created(t)['promised_at']);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(created(t)['for_later'], isTrue);
      expect((promised.day, promised.hour, promised.minute), (tomorrow.day, 18, 30));
      await stop(tester);
    });

    testWidgets('Later after a time button starts from the time it named', (tester) async {
      await pumpOrders(tester, const []);
      await tapKey(tester, 'to-go');
      final before = fromNow(30);
      await pickWhen(tester, '30');
      final after = fromNow(30);
      await pickWhen(tester, 'later');
      final now = DateTime.now();
      expect(whenLit(tester), 'later');
      expect(
        (tester.widget<ChoiceChip>(key('when:later')).label as Text).data,
        anyOf(whenFor(before.millisecondsSinceEpoch, now), whenFor(after.millisecondsSinceEpoch, now)),
      );
      expect(key('takeout-time'), findsOneWidget); // to move it from there
      expect(missing(tester), isNull);
      await stop(tester);
    });

    testWidgets('an order opened again says its time on the last button, and a tap there changes it', (tester) async {
      final now = DateTime.now();
      final noon = DateTime(now.year, now.month, now.day + 1, 12);
      final t = await pumpOrders(tester, [kept('o5', promisedAt: noon)]);
      await tester.tap(find.text('Linda · phone'));
      await tester.pumpAndSettle();
      expect(whenButtons(tester), ['ASAP', '15 min', '30 min', '1 h', 'tomorrow 12:00 PM']);
      expect(whenLit(tester), 'later');
      expect(key('takeout-time'), findsNothing); // put away until somebody wants to change it
      await tapKey(tester, 'when:later');
      await typeTime(tester, '1', '15', 'PM');
      final data = written(t.hub.opsFor('o5'));
      expect(data.keys.toSet(), {'promised_at', 'by', 'by_id'}); // it was for later already
      expect((at(data['promised_at']).hour, at(data['promised_at']).minute), (13, 15));
      await stop(tester);
    });

    testWidgets('once the kitchen has an order for now its time stays; one for later keeps its time to move', (
      tester,
    ) async {
      await pumpOrders(tester, [kept('o5', fired: true)]);
      await tester.tap(find.text('Linda · phone'));
      await tester.pumpAndSettle();
      expect(whenLit(tester), 'asap');
      expect([
        for (final id in ['asap', '15', '30', '60', 'later']) whenTaps(tester, id),
      ], everyElement(isFalse));
      await stop(tester);

      final now = DateTime.now();
      await pumpOrders(tester, [kept('o6', promisedAt: DateTime(now.year, now.month, now.day + 1, 12), fired: true)]);
      await tester.tap(find.text('Linda · phone'));
      await tester.pumpAndSettle();
      expect(whenTaps(tester, 'asap'), isFalse);
      expect([
        for (final id in ['15', '30', '60', 'later']) whenTaps(tester, id),
      ], everyElement(isTrue));
      await stop(tester);
    });

    testWidgets('the location sets its own time buttons, or none', (tester) async {
      var t = await stand(tester);
      t.hub.quotes = {
        ...t.hub.quotes,
        'presets': [20, 45, 90, 120],
      };
      await pumpOrdersOn(tester, t);
      await tapKey(tester, 'to-go');
      expect(whenButtons(tester), ['ASAP', '20 min', '45 min', '1 h 30 min', '2 h', 'Later']);
      final before = fromNow(90);
      await pickWhen(tester, '90');
      final after = fromNow(90);
      await ringDish(tester);
      expect(at(created(t)['promised_at']), anyOf(before, after));
      await stop(tester);

      t = await stand(tester);
      t.hub.quotes = {...t.hub.quotes, 'presets': <int>[]};
      await pumpOrdersOn(tester, t);
      await tapKey(tester, 'to-go');
      expect(whenButtons(tester), ['ASAP', 'Later']);
      await stop(tester);
    });
  });

  group('on a phone', () {
    testWidgets('when it is for is a word on the slim line; a tap brings its buttons out, a pick puts them back', (
      tester,
    ) async {
      final t = await pumpPhone(tester);
      await tapKey(tester, 'to-go');
      expect(says(tester, 'takeout-when-line'), 'ASAP');
      expect(key('when:asap'), findsNothing); // the menu has the room
      await tapKey(tester, 'takeout-when-line');
      expect(tester.takeException(), isNull);
      expect(whenButtons(tester), ['ASAP', '15 min', '30 min', '1 h', 'Later']);
      expect(key('takeout-name'), findsNothing); // the boxes stay folded
      final before = fromNow(15);
      await tapKey(tester, 'when:15');
      final after = fromNow(15);
      // folded away again, and the line says the time
      expect(key('when:asap'), findsNothing);
      final now = DateTime.now();
      expect(
        says(tester, 'takeout-when-line'),
        anyOf(whenShort(before.millisecondsSinceEpoch, now), whenShort(after.millisecondsSinceEpoch, now)),
      );

      // Later keeps them out, for its day and time
      await pickWhen(tester, 'later');
      expect(key('takeout-time'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // something else on the screen is tapped (the foot of the menu, clear of them): they go back under
      // the line
      await tester.tapAt(const Offset(195, 780));
      await tester.pumpAndSettle();
      expect(key('when:asap'), findsNothing);
      expect(key('takeout-time'), findsNothing);
      await ringDish(tester);
      expect(created(t)['for_later'], isTrue);
      await stop(tester);
    });

    testWidgets('a send refused for a time still to pick brings the day and the time out', (tester) async {
      final t = await pumpPhone(tester);
      await tapKey(tester, 'to-go');
      await pickWhen(tester, 'later');
      await ringDish(tester); // which puts the buttons back under the line
      expect(says(tester, 'takeout-when-line'), 'Time?');
      expect(key('takeout-time'), findsNothing);
      await tester.tap(find.byTooltip('Pay & send').first);
      await tester.pumpAndSettle();
      expect(says(tester, 'details-needed'), 'Pick the time it is for.');
      expect(key('takeout-time'), findsOneWidget);
      expect(detailsOpen(tester), isFalse);
      expect(kinds(t), isNot(contains('fire')));
      // the day and the time picked there: they go back under the line, which says them
      await tapKey(tester, 'day:tomorrow');
      await typeTime(tester, '12', '30', 'PM');
      expect(key('takeout-time'), findsNothing);
      expect(key('when:asap'), findsNothing);
      final now = DateTime.now();
      final noon = DateTime(now.year, now.month, now.day + 1, 12, 30);
      expect(says(tester, 'takeout-when-line'), whenShort(noon.millisecondsSinceEpoch, now));
      expect(at(written([for (final (_, op) in t.hub.sent) op])['promised_at']), noon);
      await stop(tester);
    });

    testWidgets('a 320-wide phone with large type: the buttons, and the day and the time, all fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPhone(tester, size: const Size(320, 640));
      await tapKey(tester, 'to-go');
      await tapKey(tester, 'takeout-when-line');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'when:later');
      expect(tester.takeException(), isNull);
      final screen = tester.getRect(find.byType(Scaffold).first);
      for (final name in ['when:asap', 'when:15', 'when:30', 'when:60', 'when:later', 'day:other', 'takeout-time']) {
        final rect = tester.getRect(key(name));
        expect(rect.left >= 0 && rect.right <= screen.right, isTrue, reason: '$name $rect');
      }
      await stop(tester);
    });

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
      // (in the app's own look: its boxes are outlined, and words on a box's edge take no room there)
      await pumpOrdersOn(tester, t, theme: PosTheme.light());
      await newToGo(tester);
      // It is said on the box's own edge. A line under the box came with the first letter of every address
      // and went with its last, and moved what stands under the box both times (docs/nothing-shifts.md,
      // "Under a box"): the box and the details are as tall with the words as without.
      (Size, double) tall() => (
        tester.getSize(key('takeout-email')),
        tester.getRect(find.text('Counter')).top - tester.getRect(key('takeout-email')).top, // what is under it
      );
      final before = tall();
      await tester.enterText(key('takeout-email'), 'l');
      await tester.pumpAndSettle();
      expect(key('email-odd'), findsOneWidget);
      expect(tall(), before);
      await tester.enterText(key('takeout-email'), 'linda@example.com');
      await tester.pumpAndSettle();
      expect(key('email-odd'), findsNothing);
      expect(tall(), before);
      await tester.enterText(key('takeout-email'), 'linda at example');
      await tester.pumpAndSettle();
      expect(key('email-odd'), findsOneWidget);
      expect(tall(), before);
      final said = tester.getRect(key('email-odd')), box = tester.getRect(key('takeout-email'));
      expect(said.top >= box.top - 12 && said.bottom <= box.bottom, isTrue); // on the box, not under it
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
