import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/seated.dart';

import 'customers_test.dart' as customers show lindaDigits, openForm, typeNumber;
import 'guests_report_test.dart' show linda, omar;
import 'hub.dart';
import 'points_test.dart' show key, said, tapKey;
import 'table_tags_test.dart' show lindaAtA7, pumpCheck, seatedBooking, seatedParty, seven;
import 'walk_in_number_test.dart' show lindaCard, lindasCheck, type;

/// The bonus on the order (docs/points.md, "The bonus on the order"; from the Toast comparison): where the
/// owner set a bonus for coming back and a guest was on no check for the days set, the order that carries
/// their number says what waits for them, so whoever takes it can tell them: on the to-go form when they
/// call, in the box where a number is typed at a table or on a tab, and on the strip over the check, also
/// beside a party the host seated. The hub decides who is due one and how many points; the app says it.
/// These tests are about those words, where they stand, and a hub from before them.

const dueWords = 'Away 88 days: 50 points for coming back, on the next check they pay';
const dueShort = '+50 pts for coming back';

/// Linda as the hub knows her when she is back after 88 days with a bonus of 50 set.
Map<String, dynamic> lindaBack({Object? points = 240, int due = 50, int? away = 88}) => {
  ...lindaCard(points: points),
  'back_due': due,
  'back_away': away,
};

String stripSays(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;

void main() {
  group('what the hub says, and the words for it', () {
    test('a customer who is back: the bonus, the days away, and one line to say', () {
      final back = CustomerCard.fromJson(lindaBack());
      expect((back.backDue, back.backAway, back.backSaid), (50, 88, dueWords));
      // one day and one point are said as one
      final one = CustomerCard.fromJson(lindaBack(due: 1, away: 1));
      expect(one.backSaid, 'Away 1 day: 1 point for coming back, on the next check they pay');
      expect(
        CustomerCard.fromJson(lindaBack(due: 1250, away: 400)).backSaid,
        'Away 400 days: 1,250 points for coming back, on the next check they pay',
      );
      // a hub that says no days says the bonus alone
      expect(
        CustomerCard.fromJson(lindaBack(away: null)).backSaid,
        '50 points for coming back, on the next check they pay',
      );
    });

    test('none is due: nothing is said, as from a hub older than it', () {
      final none = CustomerCard.fromJson(lindaBack(due: 0, away: null));
      expect((none.backDue, none.backAway, none.backSaid), (0, null, null));
      final older = CustomerCard.fromJson(lindaCard());
      expect((older.backDue, older.backAway, older.backSaid), (0, null, null));
      // what is no count is none
      final odd = CustomerCard.fromJson({...lindaCard(), 'back_due': '50', 'back_away': 'long'});
      expect((odd.backDue, odd.backAway, odd.backSaid), (0, null, null));
      expect(CustomerCard.fromJson(lindaBack(due: -5)).backSaid, isNull);
    });

    test('a seated party: a count, and nothing of how long they were away', () {
      final back = SeatedParty.fromJson({'name': 'Linda P.', 'size': 2, 'points': 240, 'back_due': 50});
      expect(back.backDue, 50);
      final none = SeatedParty.fromJson({'name': 'Linda P.', 'size': 2, 'points': 240, 'back_due': 0});
      final older = SeatedParty.fromJson({'name': 'Linda P.', 'size': 2, 'points': 240});
      expect((none.backDue, older.backDue), (0, 0));
      // the strip is drawn again when it changes, and not when it does not
      expect(back == none, isFalse);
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
      t.hub.customers[customers.lindaDigits] = card;
      await pumpOrdersOn(tester, t);
      await customers.openForm(tester);
      await customers.typeNumber(tester, '781 555 1234');
      expect(key('customer-card'), findsOneWidget);
      return t;
    }

    testWidgets('a caller who was away: the form says what waits for them, under their points', (tester) async {
      await pumpForm(tester, lindaBack());
      expect(said(tester, 'customer-points'), 'They have 240 points');
      expect(said(tester, 'customer-back-due'), dueWords);
      final points = tester.getRect(key('customer-points')), due = tester.getRect(key('customer-back-due'));
      expect(due.top >= points.bottom, isTrue);
      await stop(tester);
    });

    testWidgets('a caller who was not away, or a hub from before it: the card is the card it was', (tester) async {
      await pumpForm(tester, lindaBack(due: 0, away: null));
      expect(said(tester, 'customer-points'), 'They have 240 points');
      expect(key('customer-back-due'), findsNothing);
      expect(find.textContaining('coming back'), findsNothing);
      await stop(tester);
      await pumpForm(tester, lindaCard());
      expect(key('customer-back-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('on a small phone with large type the line is whole', (tester) async {
      await pumpForm(tester, lindaBack(), size: const Size(320, 640), scale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(key('customer-back-due'));
      await tester.pumpAndSettle();
      expect(said(tester, 'customer-back-due'), dueWords);
      final due = tester.getRect(key('customer-back-due'));
      expect(due.left >= 0 && due.right <= 320, isTrue);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group("where a guest's number is typed on a check", () {
    testWidgets('the box says what waits for them, and so does the strip once the number is on', (tester) async {
      await pumpCheck(tester, hub: (hub) => hub.customers[customers.lindaDigits] = lindaBack());
      await tapKey(tester, 'guest-chip');
      expect(key('guest-number-back-due'), findsNothing);
      await type(tester, 'guest-number-phone', '(781) 555-1234');
      expect(said(tester, 'guest-number-points'), 'They have 240 points');
      expect(said(tester, 'guest-number-back-due'), dueWords);
      final points = tester.getRect(key('guest-number-points'));
      expect(tester.getRect(key('guest-number-back-due')).top >= points.bottom, isTrue);
      await tapKey(tester, 'guest-number-save');
      // the check says her, her points, and the bonus that is due her
      expect(said(tester, 'check-guest-name'), 'Linda Chen');
      expect(stripSays(tester, 'check-guest-points'), '240 pts');
      expect(stripSays(tester, 'check-guest-back-due'), dueShort);
      final count = tester.getRect(key('check-guest-points')), due = tester.getRect(key('check-guest-back-due'));
      expect(due.left > count.right, isTrue);
      await stop(tester);
    });

    testWidgets('a guest who was not away, or a hub from before it: no such words', (tester) async {
      for (final card in [lindaBack(due: 0, away: null), lindaCard()]) {
        await pumpCheck(tester, hub: (hub) => hub.customers[customers.lindaDigits] = card, order: lindasCheck());
        expect(stripSays(tester, 'check-guest-points'), '240 pts');
        expect(key('check-guest-back-due'), findsNothing);
        await tapKey(tester, 'check-guest');
        expect(said(tester, 'guest-number-points'), 'They have 240 points');
        expect(key('guest-number-back-due'), findsNothing);
        expect(find.textContaining('coming back'), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await stop(tester);
      }
    });

    testWidgets('once the check is closed the strip reads the guest again: the bonus is theirs now', (tester) async {
      final t = await pumpCheck(
        tester,
        hub: (hub) => hub.customers[customers.lindaDigits] = lindaBack(),
        order: lindasCheck(),
      );
      expect(stripSays(tester, 'check-guest-points'), '240 pts');
      expect(stripSays(tester, 'check-guest-back-due'), dueShort);
      // the check is paid on another screen: the hub counts what it earned and the bonus with it
      t.hub.orders.single['status'] = 'closed';
      t.hub.customers[customers.lindaDigits] = lindaBack(points: 307, due: 0, away: null);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(stripSays(tester, 'check-guest-points'), '307 pts');
      expect(key('check-guest-back-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the strip holds it', (tester) async {
      for (final dark in [false, true]) {
        await pumpCheck(
          tester,
          hub: (hub) => hub.customers[customers.lindaDigits] = lindaBack(points: 1240),
          order: lindasCheck(),
          size: const Size(320, 640),
          textScale: 1.3,
          dark: dark,
        );
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        expect(stripSays(tester, 'check-guest-back-due'), dueShort);
        final due = tester.getRect(key('check-guest-back-due'));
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

    testWidgets('a seated guest who was away says the bonus beside their points, and no other does', (tester) async {
      await pumpCheck(
        tester,
        hub: (hub) {
          threeAtA7(hub);
          hub
            ..guestPoints = {linda: 1240, omar: 17}
            ..guestBackDue = {linda: 50};
        },
      );
      expect(said(tester, 'seated-name:0'), 'Linda P.');
      expect(stripSays(tester, 'seated-points:0'), '1,240 pts');
      expect(stripSays(tester, 'seated-back-due:0'), dueShort);
      // after her points, on her own line of the strip
      final count = tester.getRect(key('seated-points:0')), due = tester.getRect(key('seated-back-due:0'));
      expect(due.left > count.right, isTrue);
      expect((due.center.dy - count.center.dy).abs() < 6, isTrue);
      // Omar was here last week, and Wu left no number
      expect(key('seated-back-due:1'), findsNothing);
      expect(key('seated-back-due:2'), findsNothing);
      // a count, and nothing of how long: the strip says no days and no number
      expect(find.textContaining('Away'), findsNothing);
      expect(find.textContaining('0101'), findsNothing);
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
              ..guestBackDue = due;
          },
        );
        expect(stripSays(tester, 'seated-points:0'), '1,240 pts');
        for (final at in [0, 1, 2]) {
          expect(key('seated-back-due:$at'), findsNothing);
        }
        expect(find.textContaining('coming back'), findsNothing);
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
            ..guestPoints = {linda: 1240, omar: 17}
            ..guestBackDue = {linda: 50, omar: 50};
        },
      );
      expect(tester.takeException(), isNull);
      for (final at in [0, 1]) {
        await tester.ensureVisible(key('seated-back-due:$at'));
        await tester.pumpAndSettle();
        final due = tester.getRect(key('seated-back-due:$at'));
        expect(due.left >= 0 && due.right <= 320, isTrue, reason: '$at');
      }
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });
}
