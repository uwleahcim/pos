import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/seated.dart';

import 'bonus_on_order_test.dart' show lindaBack, stripSays;
import 'customers_test.dart' as customers show openForm, typeNumber;
import 'guests_report_test.dart' show linda, omar;
import 'hub.dart';
import 'points_test.dart' show key, said, tapKey;
import 'table_tags_test.dart' show a7, lindaAtA7, pumpCheck, seatedBooking, seatedParty, seven;
import 'walk_in_number_test.dart' show lindaCard, type;

/// The first-visit bonus on the order (docs/points.md, "The first-visit bonus on the order"; from the Toast
/// comparison): where the owner set a bonus for a first visit and a number is new, the order that carries
/// it says what a first visit earns, so whoever takes it can tell the guest: on the to-go form when they
/// call, in the box where a number is typed at a table or on a tab, and on the strip over the check, also
/// beside a party the host seated. The same four places the bonus for coming back is said in, and never
/// both: a number that is new was not away. The hub decides who is due one and how many points; the app
/// says it. These tests are about those words, where they stand, and a hub from before them.

const newDigits = '7815550166';
const dueWords = '50 points for a first visit, on the first check they pay';
const dueShort = '+50 pts for a first visit';

/// A number the hub never saw, where points are set (`points` null: no rate was ever set) and a bonus of
/// 50 for a first visit.
Map<String, dynamic> newNumber({Object? points = 0, int? due = 50}) => {
  'phone': newDigits,
  'known': false,
  'name': '',
  'note': '',
  'orders': 0,
  'recent': const <Map<String, dynamic>>[],
  'points': ?points,
  'first_due': ?due,
};

/// A7's check with the new number typed on it under the name Novak.
Map<String, dynamic> novaksCheck() => a7({'phone': '781 555 0166', 'customer_name': 'Novak'});

void main() {
  group('what the hub says, and the words for it', () {
    test('a number that is new: the bonus, and one line to say', () {
      final fresh = CustomerCard.fromJson(newNumber());
      expect((fresh.firstDue, fresh.firstSaid), (50, dueWords));
      // nothing of coming back: a number that is new was not away
      expect((fresh.backDue, fresh.backAway, fresh.backSaid), (0, null, null));
      // one point is said as one, and a large bonus with its comma
      expect(
        CustomerCard.fromJson(newNumber(due: 1)).firstSaid,
        '1 point for a first visit, on the first check they pay',
      );
      expect(
        CustomerCard.fromJson(newNumber(due: 1250)).firstSaid,
        '1,250 points for a first visit, on the first check they pay',
      );
    });

    test('none is due: nothing is said, as from a hub older than it', () {
      final none = CustomerCard.fromJson(newNumber(due: 0));
      expect((none.firstDue, none.firstSaid), (0, null));
      final older = CustomerCard.fromJson(newNumber(due: null));
      expect((older.firstDue, older.firstSaid), (0, null));
      // what is no count is none
      final odd = CustomerCard.fromJson({...newNumber(due: null), 'first_due': '50'});
      expect((odd.firstDue, odd.firstSaid), (0, null));
      expect(CustomerCard.fromJson(newNumber(due: -5)).firstSaid, isNull);
      // a guest who is back says that bonus and no other
      final back = CustomerCard.fromJson(lindaBack());
      expect((back.firstDue, back.firstSaid, back.backDue), (0, null, 50));
    });

    test('a seated party: a count', () {
      final fresh = SeatedParty.fromJson({'name': 'Novak', 'size': 2, 'points': 0, 'first_due': 50});
      expect((fresh.firstDue, fresh.backDue), (50, 0));
      final none = SeatedParty.fromJson({'name': 'Novak', 'size': 2, 'points': 0, 'first_due': 0});
      final older = SeatedParty.fromJson({'name': 'Novak', 'size': 2, 'points': 0});
      expect((none.firstDue, older.firstDue), (0, 0));
      // the strip is drawn again when it changes, and not when it does not
      expect(fresh == none, isFalse);
      expect(none == older, isTrue);
      expect(none.hashCode, older.hashCode);
    });
  });

  group('on the to-go form', () {
    Future<Terminal> pumpForm(WidgetTester tester, Map<String, dynamic> card, {Size? size, double scale = 1}) async {
      final t = await terminal(tester);
      if (size != null) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      t.hub.customers[newDigits] = card;
      await pumpOrdersOn(tester, t);
      await customers.openForm(tester);
      await customers.typeNumber(tester, '781 555 0166');
      expect(key('customer-card'), findsOneWidget);
      return t;
    }

    testWidgets('a caller whose number is new: the form says what a first visit earns, under their points', (
      tester,
    ) async {
      await pumpForm(tester, newNumber());
      expect(said(tester, 'customer-summary'), 'No orders from this number yet');
      expect(said(tester, 'customer-points'), 'No points yet');
      expect(said(tester, 'customer-first-due'), dueWords);
      final points = tester.getRect(key('customer-points')), due = tester.getRect(key('customer-first-due'));
      expect(due.top >= points.bottom, isTrue);
      // and nothing of coming back
      expect(key('customer-back-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('no bonus set, or a hub from before it: the card is the card it was', (tester) async {
      for (final card in [newNumber(due: 0), newNumber(due: null)]) {
        await pumpForm(tester, card);
        expect(said(tester, 'customer-points'), 'No points yet');
        expect(key('customer-first-due'), findsNothing);
        expect(find.textContaining('first visit'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('on a small phone with large type the line is whole', (tester) async {
      await pumpForm(tester, newNumber(due: 1250), size: const Size(320, 640), scale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(key('customer-first-due'));
      await tester.pumpAndSettle();
      expect(said(tester, 'customer-first-due'), '1,250 points for a first visit, on the first check they pay');
      final due = tester.getRect(key('customer-first-due'));
      expect(due.left >= 0 && due.right <= 320, isTrue);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group("where a guest's number is typed on a check", () {
    testWidgets('the box says what a first visit earns, and so does the strip once the number is on', (tester) async {
      await pumpCheck(tester, hub: (hub) => hub.customers[newDigits] = newNumber());
      await tapKey(tester, 'guest-chip');
      expect(key('guest-number-first-due'), findsNothing);
      await type(tester, 'guest-number-phone', '(781) 555-0166');
      expect(said(tester, 'guest-number-points'), 'No points yet');
      expect(said(tester, 'guest-number-first-due'), dueWords);
      expect(key('guest-number-back-due'), findsNothing);
      final points = tester.getRect(key('guest-number-points'));
      expect(tester.getRect(key('guest-number-first-due')).top >= points.bottom, isTrue);
      await type(tester, 'guest-number-name', 'Novak');
      await tapKey(tester, 'guest-number-save');
      // the check says them, their points, and the bonus that is due them
      expect(said(tester, 'check-guest-name'), 'Novak');
      expect(stripSays(tester, 'check-guest-points'), '0 pts');
      expect(stripSays(tester, 'check-guest-first-due'), dueShort);
      expect(key('check-guest-back-due'), findsNothing);
      final count = tester.getRect(key('check-guest-points')), due = tester.getRect(key('check-guest-first-due'));
      expect(due.left > count.right, isTrue);
      // the pencil that changes the number ends the words, inside what is tapped
      expect(find.descendant(of: key('check-guest'), matching: find.byIcon(Icons.edit_outlined)), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a number that is not new, or a hub from before it: no such words', (tester) async {
      for (final card in [newNumber(due: 0), newNumber(due: null), lindaCard()]) {
        await pumpCheck(tester, hub: (hub) => hub.customers[newDigits] = card, order: novaksCheck());
        expect(key('check-guest-first-due'), findsNothing);
        await tapKey(tester, 'check-guest');
        expect(key('guest-number-first-due'), findsNothing);
        expect(find.textContaining('first visit'), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await stop(tester);
      }
    });

    testWidgets('a guest who is back reads the bonus for coming back, and no other', (tester) async {
      // a hub that said both would be wrong: the strip still says one
      await pumpCheck(
        tester,
        hub: (hub) => hub.customers[newDigits] = {...lindaBack(), 'phone': newDigits, 'first_due': 50},
        order: novaksCheck(),
      );
      expect(stripSays(tester, 'check-guest-back-due'), '+50 pts for coming back');
      expect(key('check-guest-first-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('once the check is closed the strip reads the guest again: the bonus is theirs now', (tester) async {
      final t = await pumpCheck(tester, hub: (hub) => hub.customers[newDigits] = newNumber(), order: novaksCheck());
      expect(stripSays(tester, 'check-guest-points'), '0 pts');
      expect(stripSays(tester, 'check-guest-first-due'), dueShort);
      // the check is paid on another screen: the hub counts what it earned and the bonus with it
      t.hub.orders.single['status'] = 'closed';
      t.hub.customers[newDigits] = {...newNumber(points: 67, due: 0), 'known': true, 'orders': 1};
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(stripSays(tester, 'check-guest-points'), '67 pts');
      expect(key('check-guest-first-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the strip holds it', (tester) async {
      for (final dark in [false, true]) {
        await pumpCheck(
          tester,
          hub: (hub) => hub.customers[newDigits] = newNumber(due: 1250),
          order: novaksCheck(),
          size: const Size(320, 640),
          textScale: 1.3,
          dark: dark,
        );
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        expect(stripSays(tester, 'check-guest-first-due'), '+1,250 pts for a first visit');
        final due = tester.getRect(key('check-guest-first-due'));
        expect(due.left >= 0 && due.right <= 320, isTrue, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });

  group('at the table', () {
    /// Linda (from her reservation) and Omar (from the waitlist) at A7, and Wu who left no number.
    void threeAtA7(Hub hub) {
      lindaAtA7(hub);
      hub
        ..parties = [seatedParty('p1', 'Omar', omar, 'o1', seatedMs: seven + 60000)]
        ..bookings!.add(seatedBooking('b2', 'Wu', '', 'o1', seatedMs: seven + 120000));
    }

    testWidgets('a seated party whose number is new says the bonus beside their points, and no other does', (
      tester,
    ) async {
      await pumpCheck(
        tester,
        hub: (hub) {
          threeAtA7(hub);
          hub
            ..guestPoints = {linda: 1240, omar: 0}
            ..guestBackDue = {linda: 50}
            ..guestFirstDue = {omar: 50};
        },
      );
      // Linda is back, Omar is new, and Wu left no number
      expect(stripSays(tester, 'seated-back-due:0'), '+50 pts for coming back');
      expect(key('seated-first-due:0'), findsNothing);
      expect(said(tester, 'seated-name:1'), 'Omar');
      expect(stripSays(tester, 'seated-points:1'), '0 pts');
      expect(stripSays(tester, 'seated-first-due:1'), dueShort);
      expect(key('seated-back-due:1'), findsNothing);
      expect(key('seated-first-due:2'), findsNothing);
      // after his points, on his own line of the strip
      final count = tester.getRect(key('seated-points:1')), due = tester.getRect(key('seated-first-due:1'));
      expect(due.left > count.right, isTrue);
      expect((due.center.dy - count.center.dy).abs() < 6, isTrue);
      // a count, and never the number
      expect(find.textContaining('0102'), findsNothing);
      await stop(tester);
    });

    testWidgets('a hub from before it, or nobody due one: the strip is the strip it was', (tester) async {
      for (final due in [null, <String, int>{}]) {
        await pumpCheck(
          tester,
          hub: (hub) {
            threeAtA7(hub);
            hub
              ..guestPoints = {linda: 1240}
              ..guestFirstDue = due;
          },
        );
        expect(stripSays(tester, 'seated-points:0'), '1,240 pts');
        for (final at in [0, 1, 2]) {
          expect(key('seated-first-due:$at'), findsNothing);
        }
        expect(find.textContaining('first visit'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('on a small phone with large type the strip holds the bonus too', (tester) async {
      await pumpCheck(
        tester,
        size: const Size(320, 640),
        textScale: 1.3,
        hub: (hub) {
          threeAtA7(hub);
          hub
            ..guestPoints = {linda: 0, omar: 0}
            ..guestFirstDue = {linda: 1250, omar: 50};
        },
      );
      expect(tester.takeException(), isNull);
      for (final at in [0, 1]) {
        await tester.ensureVisible(key('seated-first-due:$at'));
        await tester.pumpAndSettle();
        final due = tester.getRect(key('seated-first-due:$at'));
        expect(due.left >= 0 && due.right <= 320, isTrue, reason: '$at');
      }
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });
}
