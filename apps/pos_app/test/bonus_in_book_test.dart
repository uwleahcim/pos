import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/reservations.dart';
import 'package:pos_app/screens/bonus_due.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/waitlist.dart';

import 'booked_to_come_test.dart' show pumpFloor;
import 'guest_tags_host_test.dart' show booked, linda, omar, readsAfter, waiting;
import 'hub.dart';
import 'reservations_test.dart' show five, sat;
import 'table_servers_test.dart' show holly;
import 'waitlist_test.dart' show seven;

/// The bonus in the host's book (docs/points.md, "The bonus in the host's book"): a reservation of today and
/// a party on the waitlist say the bonus that is due their number, for coming back or for a first visit,
/// before the party sits, so the host can say it at the door. The hub reads the count where the screen
/// asks; these tests are about the screens asking and showing it, and showing nothing where the hub is
/// older or nothing is due. The hub's side is in `backend/tests/orders/test_bonus_in_book.py`.

const comingBack = '+50 pts for coming back';
const firstVisit = '+30 pts for a first visit';
const backInFull = '50 points for coming back, on the next check they pay';
const firstInFull = '30 points for a first visit, on the first check they pay';

Finder key(String name) => find.byKey(ValueKey(name));

Future<void> tapKey(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// What the bonus line with this key says: "+50 pts for coming back".
String said(WidgetTester tester, String name) =>
    tester.widget<Text>(find.descendant(of: key(name), matching: find.bySubtype<Text>())).data!;

/// A hub where Linda is back after her days away and Okafor's number is new.
void bonuses(Hub hub) => hub
  ..guestBackDue = {linda: 50}
  ..guestFirstDue = {omar: 30};

/// The book or the waitlist by itself, on a hub the test set up first ([prepare]), at the size, the type
/// and the brightness asked for. The book reads at five, the waitlist at seven.
Future<Terminal> pumpHost(
  WidgetTester tester, {
  required bool book,
  void Function(Hub hub) prepare = bonuses,
  List<Map<String, dynamic>>? bookings,
  List<Map<String, dynamic>>? parties,
  Size size = const Size(1100, 800),
  double scale = 1,
  bool dark = false,
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.session.staff = holly;
  t.hub
    ..clockNow = book ? five : seven
    ..bookings = bookings ?? (book ? booked() : null)
    ..parties = parties ?? (book ? null : waiting());
  prepare(t.hub);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: book
          ? ReservationsScreen(api: t.api, staffId: holly.staffId, nowMs: () => five)
          : WaitlistScreen(api: t.api, staffId: holly.staffId, nowMs: () => seven),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

void main() {
  group('what the hub says', () {
    test('a reservation and a party carry what is due their number, and none from an older hub', () {
      final back = Booking.fromJson({...booked().first, 'back_due': 50, 'first_due': 0});
      expect((back.backDue, back.firstDue, back.dueSaid), (50, 0, backInFull));
      final fresh = Booking.fromJson({...booked()[1], 'back_due': 0, 'first_due': 30});
      expect((fresh.backDue, fresh.firstDue, fresh.dueSaid), (0, 30, firstInFull));
      final old = Booking.fromJson(booked().first); // a hub from before it says neither
      expect((old.backDue, old.firstDue, old.dueSaid), (0, 0, null));
      // what is no count is none
      final odd = Booking.fromJson({...booked().first, 'back_due': '50', 'first_due': null});
      expect((odd.backDue, odd.firstDue, odd.dueSaid), (0, 0, null));

      final party = WaitParty.fromJson({...waiting()[1], 'back_due': 50, 'first_due': 0});
      expect((party.backDue, party.firstDue, party.dueSaid), (50, 0, backInFull));
      final newcomer = WaitParty.fromJson({...waiting().first, 'back_due': 0, 'first_due': 30});
      expect((newcomer.backDue, newcomer.firstDue, newcomer.dueSaid), (0, 30, firstInFull));
      final plain = WaitParty.fromJson(waiting().first);
      expect((plain.backDue, plain.firstDue, plain.dueSaid), (0, 0, null));
    });

    test('the words of what is due, in full', () {
      expect(bonusDueWords(back: 50), backInFull);
      expect(bonusDueWords(first: 30), firstInFull);
      expect(bonusDueWords(back: 1), '1 point for coming back, on the next check they pay');
      expect(bonusDueWords(first: 1250), '1,250 points for a first visit, on the first check they pay');
      // a guest who is back is not new: the hub never says both, and if it did the one for coming back stands
      expect(bonusDueWords(back: 50, first: 30), backInFull);
      expect(bonusDueWords(), isNull);
      expect(bonusDueWords(back: -1, first: 0), isNull);
    });

    testWidgets('the book and the list are told it only where they ask', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..clockNow = five
        ..bookings = [...booked(), Hub.booking('b9', 'Linda P.', 2, day: sat, time: '18:00', phone: '781 555 0101')]
        ..parties = waiting();
      bonuses(t.hub);
      // the screens that count what is booked and who waits do not ask, and are told none
      final counted = (await t.api.reservations())!;
      expect([for (final b in counted.booked) (b.backDue, b.firstDue)], [(0, 0), (0, 0), (0, 0)]);
      expect([for (final p in (await t.api.waitlist())!.waiting) (p.backDue, p.firstDue)], [(0, 0), (0, 0), (0, 0)]);
      expect(t.hub.bonusAsks, isEmpty);
      // the book itself asks: Linda is back, Okafor is new, and Wu left no number
      final book = (await t.api.reservations(bonus: true))!;
      expect(
        [for (final b in book.booked) (b.name, b.backDue, b.firstDue)],
        [('Linda P.', 50, 0), ('Okafor', 0, 30), ('Wu', 0, 0)],
      );
      final list = (await t.api.waitlist(bonus: true))!;
      expect(
        [for (final p in list.waiting) (p.name, p.backDue, p.firstDue)],
        [('Garcia', 0, 30), ('Linda P.', 50, 0), ('Okafor', 0, 0)],
      );
      expect(t.hub.bonusAsks, ['GET /reservations', 'GET /waitlist']);
      // another day's book is asked the same way and says none: a check of today says nothing of Saturday
      final later = (await t.api.reservations(day: sat, bonus: true))!;
      expect([for (final b in later.booked) (b.name, b.backDue, b.firstDue)], [('Linda P.', 0, 0)]);
      expect(t.hub.bookAsks, [null, null, sat]);
      await stop(tester);
    });

    testWidgets('every change asks with it, so the screen that made it goes on showing the bonus', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..clockNow = five
        ..bookings = booked()
        ..parties = waiting();
      bonuses(t.hub);
      final book = await t.api.bookingArrived('s4', 'b1');
      expect((book.booking!.backDue, book.booked.first.backDue, book.booked[1].firstDue), (50, 50, 30));
      final list = await t.api.partyCalled('s4', 'p2');
      expect((list.party!.backDue, list.waiting[1].backDue, list.waiting.first.firstDue), (50, 50, 30));
      // a party that sat down says none: the check says it from there
      final seated = await t.api.seatParty('s4', 'p2', table: 'A7', orderId: 'o1');
      expect((seated.party!.status, seated.party!.backDue), ('seated', 0));
      expect(t.hub.bonusAsks, ['POST /reservations/b1/arrived', 'POST /waitlist/p2/called', 'POST /waitlist/p2/seat']);
      // the addresses are the ones they were, for the hub and for every test that reads them
      expect(t.hub.bookPosts.single.$1, 'POST /reservations/b1/arrived');
      expect([for (final post in t.hub.waitPosts) post.$1], ['POST /waitlist/p2/called', 'POST /waitlist/p2/seat']);
      await stop(tester);
    });

    testWidgets('a hub from before it takes no notice of the ask', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..clockNow = five
        ..bookings = booked()
        ..parties = waiting()
        ..hostBonus = false;
      bonuses(t.hub);
      final book = (await t.api.reservations(bonus: true))!;
      expect([for (final b in book.booked) (b.backDue, b.firstDue, b.dueSaid)], List.filled(3, (0, 0, null)));
      final list = (await t.api.waitlist(bonus: true))!;
      expect([for (final p in list.waiting) (p.backDue, p.firstDue, p.dueSaid)], List.filled(3, (0, 0, null)));
      expect((await t.api.bookingArrived('s4', 'b1')).booking!.arrivedMs, isNotNull);
      expect(t.hub.bonusAsks, hasLength(3)); // it was asked, and answered as it always did
      await stop(tester);
    });
  });

  group('the reservation book', () {
    testWidgets('a reservation of today says the bonus that is due its guest, after the tags', (tester) async {
      final t = await pumpHost(tester, book: true);
      expect(said(tester, 'booking-back-due:b1'), comingBack); // Linda is back
      expect(said(tester, 'booking-first-due:b2'), firstVisit); // Okafor's number is new
      expect(key('booking-first-due:b1'), findsNothing); // never both
      expect(key('booking-back-due:b2'), findsNothing);
      // Wu left no number: nobody to have been away, and nobody is taken for new
      expect(find.descendant(of: key('booking:b3'), matching: find.byType(BonusDue)), findsNothing);
      // who they are first, then what is due them, then what they asked for
      final tag = tester.getTopLeft(key('booking-tag:b1:VIP'));
      final due = tester.getTopLeft(key('booking-back-due:b1'));
      final note = tester.getTopLeft(find.text('Window table'));
      expect(readsAfter(tag, due), isTrue);
      expect(readsAfter(due, note), isTrue);
      // the same small gift the check's strip shows, and no colour of a warning
      final words = tester.widget<Text>(
        find.descendant(of: key('booking-back-due:b1'), matching: find.bySubtype<Text>()),
      );
      expect(words.style!.color, Theme.of(tester.element(key('booking:b1'))).colorScheme.onSurface);
      expect(find.descendant(of: key('booking-back-due:b1'), matching: find.byIcon(Icons.redeem_outlined)), findsOne);
      // the book asked for it, as today's
      expect(t.hub.bonusAsks, contains('GET /reservations'));
      expect(t.hub.bookAsks.first, isNull);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('the reservation opened says it in full, under the tags and over the note', (tester) async {
      await pumpHost(tester, book: true);
      await tapKey(tester, 'booking:b1');
      expect(find.descendant(of: key('booking-sheet-due'), matching: find.text(backInFull)), findsOneWidget);
      expect(
        tester.getTopLeft(key('booking-sheet-due')).dy,
        greaterThan(tester.getBottomLeft(key('booking-sheet-tags')).dy),
      );
      expect(
        tester.getTopLeft(key('booking-sheet-note')).dy,
        greaterThan(tester.getBottomLeft(key('booking-sheet-due')).dy),
      );
      expect(key('booking-do:seat'), findsOneWidget); // over the buttons, which are all still there
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tapKey(tester, 'booking:b2');
      expect(find.descendant(of: key('booking-sheet-due'), matching: find.text(firstInFull)), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tapKey(tester, 'booking:b3');
      expect(key('booking-sheet-due'), findsNothing);
      expect(key('booking-do:change'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('it stays through a change the host makes', (tester) async {
      final t = await pumpHost(tester, book: true);
      await tapKey(tester, 'booking:b1');
      await tapKey(tester, 'booking-do:here');
      expect(key('booking-here:b1'), findsOneWidget);
      expect(said(tester, 'booking-back-due:b1'), comingBack);
      expect(said(tester, 'booking-first-due:b2'), firstVisit);
      expect(t.hub.bonusAsks, contains('POST /reservations/b1/arrived'));
      await stop(tester);
    });

    testWidgets('another day\'s book says none', (tester) async {
      await pumpHost(
        tester,
        book: true,
        bookings: [
          ...booked(),
          Hub.booking('b9', 'Linda P.', 2, day: sat, time: '18:00', phone: '781 555 0101'),
        ],
      );
      expect(said(tester, 'booking-back-due:b1'), comingBack);
      await tapKey(tester, 'book-day:$sat');
      expect(key('booking:b9'), findsOneWidget);
      expect(find.byType(BonusDue), findsNothing);
      await tapKey(tester, 'booking:b9');
      expect(key('booking-sheet-phone'), findsOneWidget);
      expect(key('booking-sheet-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('nothing is due, or the hub is from before it: the book is the book it was', (tester) async {
      for (final prepare in <void Function(Hub)>[
        (hub) {}, // no bonus is set: the hub says 0 of everybody
        (hub) => hub.guestBackDue = {omar: 0},
        (hub) {
          bonuses(hub);
          hub.hostBonus = false;
        },
      ]) {
        await pumpHost(tester, book: true, prepare: prepare);
        expect(find.byType(BonusDue), findsNothing);
        expect(find.text('Window table'), findsOneWidget);
        expect(key('booking-tag:b1:VIP'), findsOneWidget);
        await tapKey(tester, 'booking:b1');
        expect(key('booking-sheet-due'), findsNothing);
        expect(key('booking-sheet-note'), findsOneWidget);
        await stop(tester);
      }
    });

    for (final dark in [false, true]) {
      testWidgets('on a small phone with large type the row and the sheet hold it${dark ? ', in the dark too' : ''}', (
        tester,
      ) async {
        await pumpHost(
          tester,
          book: true,
          prepare: (hub) => hub.guestBackDue = {linda: 12500},
          size: const Size(320, 568),
          scale: 1.3,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        expect(said(tester, 'booking-back-due:b1'), '+12,500 pts for coming back');
        final card = tester.getRect(key('booking:b1')), due = tester.getRect(key('booking-back-due:b1'));
        // in its row and clear of Seat, which stands beside the row's words or, where they would have too
        // little room as here, under them (docs/how-much-fits.md)
        final seat = tester.getRect(key('booking-seat:b1'));
        expect(due.left, greaterThanOrEqualTo(card.left));
        expect(due.right, lessThanOrEqualTo(card.right));
        expect(due.right <= seat.left || due.bottom <= seat.top, isTrue);
        await tapKey(tester, 'booking:b1');
        expect(tester.takeException(), isNull);
        final line = tester.getRect(key('booking-sheet-due'));
        expect((line.left >= 0, line.right <= 320), (true, true));
        expect(find.text('12,500 points for coming back, on the next check they pay'), findsOneWidget);
        await stop(tester);
      });
    }
  });

  group('the waitlist', () {
    testWidgets('a party says the bonus that is due its guest, after the tags', (tester) async {
      final t = await pumpHost(tester, book: false);
      expect(said(tester, 'party-back-due:p2'), comingBack); // Linda is back
      expect(said(tester, 'party-first-due:p1'), firstVisit); // Garcia's number is new
      expect(key('party-first-due:p2'), findsNothing);
      expect(key('party-back-due:p1'), findsNothing);
      expect(find.descendant(of: key('party:p3'), matching: find.byType(BonusDue)), findsNothing); // no number
      final tag = tester.getTopLeft(key('party-tag:p2:VIP'));
      final due = tester.getTopLeft(key('party-back-due:p2'));
      final note = tester.getTopLeft(find.text('High chair'));
      expect(readsAfter(tag, due), isTrue);
      expect(readsAfter(due, note), isTrue);
      // the list asked for it; the row of booked tables at its top reads the book without asking
      expect(t.hub.bonusAsks, ['GET /waitlist']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('the party opened says it in full, under the tags and over the note', (tester) async {
      await pumpHost(tester, book: false);
      await tapKey(tester, 'party:p2');
      expect(find.descendant(of: key('party-sheet-due'), matching: find.text(backInFull)), findsOneWidget);
      expect(
        tester.getTopLeft(key('party-sheet-due')).dy,
        greaterThan(tester.getBottomLeft(key('party-sheet-tags')).dy),
      );
      expect(
        tester.getTopLeft(key('party-sheet-note')).dy,
        greaterThan(tester.getBottomLeft(key('party-sheet-due')).dy),
      );
      expect(key('party-do:seat'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tapKey(tester, 'party:p1');
      expect(find.descendant(of: key('party-sheet-due'), matching: find.text(firstInFull)), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tapKey(tester, 'party:p3');
      expect(key('party-sheet-due'), findsNothing);
      await stop(tester);
    });

    testWidgets('it stays through a change the host makes', (tester) async {
      final t = await pumpHost(tester, book: false);
      await tapKey(tester, 'party:p2');
      await tapKey(tester, 'party-do:called');
      expect(key('party-called:p2'), findsOneWidget);
      expect(said(tester, 'party-back-due:p2'), comingBack);
      expect(said(tester, 'party-first-due:p1'), firstVisit);
      expect(t.hub.bonusAsks, contains('POST /waitlist/p2/called'));
      await stop(tester);
    });

    testWidgets('nothing is due, or the hub is from before it: the list is the list it was', (tester) async {
      for (final prepare in <void Function(Hub)>[
        (hub) {},
        (hub) => hub.guestFirstDue = {linda: 0},
        (hub) {
          bonuses(hub);
          hub.hostBonus = false;
        },
      ]) {
        await pumpHost(tester, book: false, prepare: prepare);
        expect(find.byType(BonusDue), findsNothing);
        expect(find.text('High chair'), findsOneWidget);
        expect(key('party-tag:p2:VIP'), findsOneWidget);
        await tapKey(tester, 'party:p2');
        expect(key('party-sheet-due'), findsNothing);
        expect(key('party-sheet-note'), findsOneWidget);
        await stop(tester);
      }
    });

    for (final dark in [false, true]) {
      testWidgets('on a small phone with large type the row and the sheet hold it${dark ? ', in the dark too' : ''}', (
        tester,
      ) async {
        await pumpHost(
          tester,
          book: false,
          prepare: (hub) => hub.guestFirstDue = {linda: 12500},
          size: const Size(320, 568),
          scale: 1.3,
          dark: dark,
        );
        expect(tester.takeException(), isNull);
        expect(said(tester, 'party-first-due:p2'), '+12,500 pts for a first visit');
        final card = tester.getRect(key('party:p2')), due = tester.getRect(key('party-first-due:p2'));
        // in its row and clear of Seat, beside the row's words or under them (docs/how-much-fits.md)
        final seat = tester.getRect(key('party-seat:p2'));
        expect(due.left, greaterThanOrEqualTo(card.left));
        expect(due.right, lessThanOrEqualTo(card.right));
        expect(due.right <= seat.left || due.bottom <= seat.top, isTrue);
        await tapKey(tester, 'party:p2');
        expect(tester.takeException(), isNull);
        final line = tester.getRect(key('party-sheet-due'));
        expect((line.left >= 0, line.right <= 320), (true, true));
        expect(find.text('12,500 points for a first visit, on the first check they pay'), findsOneWidget);
        await stop(tester);
      });
    }
  });

  group('elsewhere', () {
    testWidgets('the waitlist\'s button counts who waits and what is booked without asking for it', (tester) async {
      final t = await pumpFloor(
        tester,
        holly,
        parties: (now) => [Hub.waitParty('p1', 'Linda P.', 2, atMs: now - 60000, phone: '781 555 0101')],
      );
      bonuses(t.hub);
      await tester.pumpAndSettle();
      expect(t.hub.waitAsks, greaterThan(0));
      expect(t.hub.bookAsks, isNotEmpty);
      expect(t.hub.bonusAsks, isEmpty); // nobody's number is looked up for a count
      await stop(tester);
    });
  });
}
