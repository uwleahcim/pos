import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/screens/guest_number_dialog.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/under_a_box.dart';

import 'customers_test.dart' show linda;

/// What a box says about what is typed in it moves nothing (the owner, 2026-12-01: '"At least 7 digits"
/// phone number text causes the elements below to shift down when it appears and then shift back up when it
/// disappears'; docs/nothing-shifts.md, "Under a box"). Each test types what brings the words and what
/// takes them away again, and measures that what stands around the box is where it was.

Finder key(String name) => find.byKey(ValueKey(name));

Future<void> type(WidgetTester tester, String box, String text) async {
  await tester.enterText(key(box), text);
  await tester.pumpAndSettle();
}

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data!;

/// A hub that answers who is at a number when the test says so, as a real one does a moment after the digit.
class Asked {
  final _waiting = <String, Completer<CustomerCard?>>{};

  Future<CustomerCard?> lookup(String phone) => (_waiting[phone] = Completer<CustomerCard?>()).future;

  Future<void> answer(WidgetTester tester, String phone, Map<String, dynamic>? card) async {
    _waiting.remove(phone)!.complete(card == null ? null : CustomerCard.fromJson(card));
    await tester.pumpAndSettle();
  }
}

/// Linda as the hub knows her where points are counted, a bonus is due her and a manager tagged her.
Map<String, dynamic> lindaWithAll() => {
  ...linda(),
  'points': 240,
  'back_due': 50,
  'back_away': 88,
  'tags': ['VIP'],
};

/// The Guest's number box over an empty screen, as a table's check opens it ([tab]: as a bar tab does).
Future<void> pumpGuest(WidgetTester tester, Asked hub, {bool tab = false, Size size = const Size(800, 600)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const ValueKey('open'),
              onPressed: () => showDialog<GuestNumber>(
                context: context,
                builder: (_) =>
                    GuestNumberDialog(named: !tab, where: tab ? 'this tab' : 'Table B5', lookup: hub.lookup),
              ),
              child: const Text('Guest'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(key('open'));
  await tester.pumpAndSettle();
}

/// Where everything a finger may be on its way to stands in the Guest's number box, and its title.
Map<String, Rect> guestPlaces(WidgetTester tester) => {
  'title': tester.getRect(find.text("Guest's number")),
  'why': tester.getRect(key('guest-number-why')),
  'phone': tester.getRect(key('guest-number-phone')),
  if (key('guest-number-name').evaluate().isNotEmpty) 'name': tester.getRect(key('guest-number-name')),
  'cancel': tester.getRect(find.text('Cancel')),
  'save': tester.getRect(key('guest-number-save')),
  'box': tester.getRect(find.byType(Dialog)),
};

void main() {
  setUp(KeptRoom.forget);

  group("the Guest's number box", () {
    testWidgets('"At least 7 digits" comes and goes under the phone box, and nothing moves', (tester) async {
      final hub = Asked();
      await pumpGuest(tester, hub);
      final before = guestPlaces(tester);

      await type(tester, 'guest-number-phone', '781');
      expect(find.text('At least 7 digits'), findsOneWidget);
      expect(guestPlaces(tester), before);

      // long enough: the words go, and the hub has not answered yet
      await type(tester, 'guest-number-phone', '7816005');
      expect(find.text('At least 7 digits'), findsNothing);
      expect(guestPlaces(tester), before);

      // too short again, and long again
      await type(tester, 'guest-number-phone', '78160');
      expect(find.text('At least 7 digits'), findsOneWidget);
      expect(guestPlaces(tester), before);
      await type(tester, 'guest-number-phone', '');
      expect(find.text('At least 7 digits'), findsNothing); // an empty box nags nobody
      expect(guestPlaces(tester), before);
    });

    testWidgets('how often the guest came is said in that same line when the hub answers', (tester) async {
      final hub = Asked();
      await pumpGuest(tester, hub);
      final before = guestPlaces(tester);
      await type(tester, 'guest-number-phone', '7815551234');
      expect(key('guest-number-summary'), findsNothing);
      await hub.answer(tester, '7815551234', linda());
      expect(said(tester, 'guest-number-summary'), startsWith('12 orders since Mar 2025'));
      expect(guestPlaces(tester), before);
      // under the number it is about, over the name, which the hub filled in
      final line = tester.getRect(key('guest-number-summary'));
      expect(line.top > tester.getRect(find.text('7815551234')).bottom, isTrue);
      expect(line.bottom <= tester.getRect(key('guest-number-name')).top, isTrue);
      expect(tester.widget<TextField>(key('guest-number-name')).controller!.text, 'Linda Chen');
      // a place that says no more of a guest (no points, no tags) keeps no empty room for it
      expect(tester.getSize(key('guest-number-more')).height, 0);

      // the next digit asks again: the line empties and fills, and nothing moves
      await type(tester, 'guest-number-phone', '78155512345');
      expect(key('guest-number-summary'), findsNothing);
      expect(guestPlaces(tester), before);
      await hub.answer(tester, '78155512345', {'phone': '78155512345', 'known': false});
      expect(said(tester, 'guest-number-summary'), 'No orders from this number yet');
      expect(guestPlaces(tester), before);
    });

    testWidgets('a long line is cut short on a small phone: it never takes a second line', (tester) async {
      final hub = Asked();
      await pumpGuest(tester, hub, size: const Size(320, 568));
      final before = guestPlaces(tester);
      await type(tester, 'guest-number-phone', '7815551234');
      await hub.answer(tester, '7815551234', {
        ...linda(),
        'orders': 1234,
        'last_ms': DateTime(2025, 12, 13).millisecondsSinceEpoch,
      });
      expect(key('guest-number-summary'), findsOneWidget);
      expect(guestPlaces(tester), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('points, a bonus and tags take their room once, and it is kept from then on', (tester) async {
      final hub = Asked();
      await pumpGuest(tester, hub);
      await type(tester, 'guest-number-phone', '7815551234');
      await hub.answer(tester, '7815551234', lindaWithAll());
      expect(said(tester, 'guest-number-points'), 'They have 240 points');
      expect(key('guest-number-back-due'), findsOneWidget);
      expect(key('guest-number-tag:VIP'), findsOneWidget);
      final withAll = guestPlaces(tester);

      // the next digit takes the lines away until the hub answers again: their room stays
      await type(tester, 'guest-number-phone', '78155512345');
      expect(key('guest-number-points'), findsNothing);
      expect(guestPlaces(tester), withAll);
      // a guest the hub says less of
      await hub.answer(tester, '78155512345', {...linda(), 'points': 0});
      expect(said(tester, 'guest-number-points'), 'No points yet');
      expect(guestPlaces(tester), withAll);
      // and a number that is too short to be anybody's
      await type(tester, 'guest-number-phone', '781');
      expect(guestPlaces(tester), withAll);

      // opened again, on this check or another: the room is there before a digit is typed
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(key('open'));
      await tester.pumpAndSettle();
      expect(guestPlaces(tester), withAll);
      await type(tester, 'guest-number-phone', '7815551234');
      await hub.answer(tester, '7815551234', lindaWithAll());
      expect(key('guest-number-back-due'), findsOneWidget);
      expect(guestPlaces(tester), withAll);
    });

    testWidgets("a tab has no name box: the name the hub has for the number has its line from the start", (
      tester,
    ) async {
      final hub = Asked();
      await pumpGuest(tester, hub, tab: true);
      expect(key('guest-number-name'), findsNothing);
      final before = guestPlaces(tester);
      await type(tester, 'guest-number-phone', '7815551234');
      expect(guestPlaces(tester), before);
      await hub.answer(tester, '7815551234', linda());
      expect(said(tester, 'guest-number-known'), 'Linda Chen');
      expect(said(tester, 'guest-number-summary'), startsWith('12 orders'));
      expect(guestPlaces(tester), before);
      // the name stands in the room that was kept for it, over the buttons
      expect(
        tester.getRect(key('guest-number-known')).bottom <= tester.getRect(key('guest-number-more')).bottom,
        isTrue,
      );
      expect(tester.getRect(key('guest-number-more')).bottom <= tester.getRect(key('guest-number-save')).top, isTrue);
    });
  });
}
