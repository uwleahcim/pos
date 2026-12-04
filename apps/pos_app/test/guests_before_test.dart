import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';

import 'guest_tags_test.dart' show lindaTagged, marks, openBox, pumpTagged, tagLists, tapIn;
import 'guests_report_test.dart' show about, chip, linda, listed, ms, omar, priya, row, sam, tapKey;
import 'guests_tagged_test.dart' show nobody, novak, pumpWithTagged, shown, withTagged, zed;
import 'hub.dart';

/// The customers from before this POS, in the guest list (docs/guest-list.md, "The customers from before
/// this POS"): where their list was loaded into the hub they are guests of the same list. One who ordered
/// here in the year has their row as ever, which counts the orders from before; one who did not is listed
/// with how often they ordered before and when last. The hub lists those apart (`before`), lean, and counts
/// them in none of its sums; these tests are about the screen showing them in the one list, finding and
/// ordering them, and changing their tags and note like anybody's. Every one of them is made up.

const nora = '7815550111', otto = '7815550112', pia = '7815550113', quinn = '7815550114', ray = '7815550115';

Map<String, dynamic> leanNora() =>
    Hub.beforeRow(nora, 'Nora Quist', orders: 38, last: '2026-10-12', sinceMs: ms(2012, 3, 9, 12), note: 'NO MSG');
Map<String, dynamic> leanOtto() =>
    Hub.beforeRow(otto, '', orders: 4, last: '2026-10-30', sinceMs: ms(2026, 10, 30, 12), sinceKnown: false);
Map<String, dynamic> leanRay() =>
    Hub.beforeRow(ray, 'Ray Ortiz', orders: 7, ordersEver: 8, last: '2025-09-01', sinceMs: ms(2020, 1, 5, 12));
Map<String, dynamic> leanPia() =>
    Hub.beforeRow(pia, 'Pia Lund', orders: 1, last: '2019-05-04', sinceMs: ms(2019, 5, 4, 12));
Map<String, dynamic> leanQuinn() => Hub.beforeRow(quinn, 'Quinn Abbot');
Map<String, dynamic> leanZed() =>
    Hub.beforeRow(zed, 'Zed', orders: 6, ordersEver: 7, last: '2024-06-01', sinceMs: ms(2019, 4, 7, 12));

/// What the list of the customers from before says of Linda, who ordered here in the year: a guest since
/// 2005, with 118 orders before this POS beside her 12 here.
const lindaBefore = {'orders_before': 118, 'last_before': '2026-11-03', 'orders_ever': 130, 'since_known': true};

/// The year of `guests_tagged_test.dart` on a hub the list was loaded into. Of the guests who ordered,
/// Linda is on it since 2005, and so is the number with no name: Samuel Reyes, 12 orders on the website,
/// so not new, and nobody knows since when. Of the tagged with no order, Zed is on it. And five are on it
/// who have no order here in the year and no tag, the one who ordered last first: a number with no name
/// (the website, which says no first day), Nora, Ray (one order here, older than the year), Pia, and Quinn,
/// of whom the list counts no order.
Map<String, dynamic> withBefore() {
  final answer = withTagged();
  for (final row in (answer['guests'] as List).cast<Map<String, dynamic>>()) {
    if (row['phone'] == linda) row.addAll({...lindaBefore, 'since_ms': ms(2005, 10, 2, 12)});
    if (row['phone'] == sam) {
      row.addAll({'name': 'Samuel Reyes', 'orders_before': 12, 'last_before': '2026-08-30', 'orders_ever': 14});
      row.addAll({'since_ms': ms(2026, 8, 30, 12), 'since_known': false, 'new': false});
    }
  }
  final others = (answer['tagged'] as List).cast<Map<String, dynamic>>();
  others[others.indexWhere((row) => row['phone'] == zed)] = Hub.wholeBefore(leanZed(), tags: ['Old friend']);
  return {
    ...answer,
    'totals': {...answer['totals'] as Map<String, dynamic>, 'new': 0},
    'before': [leanOtto(), leanNora(), leanRay(), leanPia(), leanQuinn()],
  };
}

/// One of them read closely: the whole row, no visit to show, and who wrote the note that came with the
/// list.
Map<String, dynamic> closely(Map<String, dynamic> lean, {List<String> tags = const []}) => {
  ...about(),
  'guest': Hub.wholeBefore(lean, tags: tags),
  'note_by': lean['note'] == null ? '' : 'Customer list',
  'note_ms': lean['note'] == null ? null : ms(2026, 11, 2),
  'tags_by': tags.isEmpty ? '' : 'Mike',
  'tags_ms': tags.isEmpty ? null : ms(2026, 11, 14),
  'latest': <Map<String, dynamic>>[],
};

Future<Terminal> pumpWithBefore(
  WidgetTester tester, {
  Map<String, dynamic>? guests,
  Size size = const Size(1100, 3600),
}) => pumpTagged(
  tester,
  guests: guests ?? withBefore(),
  size: size,
  before: (hub) {
    for (final lean in [leanOtto(), leanNora(), leanRay(), leanPia(), leanQuinn()]) {
      hub.guestDetails[lean['phone'] as String] = closely(lean);
    }
    hub.guestDetails[zed] = closely(leanZed(), tags: ['Old friend']);
    final hers = lindaTagged();
    (hers['guest'] as Map<String, dynamic>).addAll({...lindaBefore, 'since_ms': ms(2005, 10, 2, 12)});
    hub.guestDetails[linda] = hers;
  },
);

/// How wide the room is that the number before a guest's name stands in.
double rankRoom(WidgetTester tester, String phone) => tester
    .getSize(
      find
          .descendant(
            of: find.byKey(ValueKey('guest-row:$phone')),
            matching: find.byWidgetPredicate((w) => w is SizedBox && w.child is Padding && w.width != 28),
          )
          .first,
    )
    .width;

void main() {
  group('what the list reads', () {
    test('the customers from before with no order here are a list of their own, in the one list', () {
      final report = GuestsReport.fromJson(withBefore());
      expect(
        [for (final guest in report.before) guest.called],
        ['781 555 0112', 'Nora Quist', 'Ray Ortiz', 'Pia Lund', 'Quinn Abbot'],
      );
      expect((report.guests.length, report.tagged.length, report.everyone.length, report.shown), (5, 3, 13, 13));
      expect(report.totals.guests, 5); // the sums are of the guests who ordered
      final first = report.before[1];
      expect((first.before, first.ordered, first.visits, first.spent), (true, false, 0, '0.00'));
      expect(first.tags, isEmpty);
      expect((first.ordersBefore, first.ordersEver, first.lastBefore), (38, 38, DateTime(2026, 10, 12)));
      expect((first.sinceMs, first.sinceKnown, first.note), (ms(2012, 3, 9, 12), true, 'NO MSG'));
      expect(first.lastSeen, DateTime(2026, 10, 12));
      // the website says when somebody ordered last and not when first
      expect((report.before.first.sinceKnown, report.before.first.name), (false, ''));
      // a name and a number, and no order the list counts
      final last = report.before.last;
      expect((last.before, last.ordersBefore, last.ordersEver, last.lastBefore, last.sinceMs), (true, 0, 0, null, 0));
      // a guest who ordered here says the orders from before too; one the list does not have says none
      final byPhone = {for (final guest in report.everyone) guest.phone: guest};
      expect((byPhone[linda]!.before, byPhone[linda]!.ordersBefore, byPhone[linda]!.visits), (true, 118, 5));
      expect(byPhone[linda]!.lastSeen, DateTime(2026, 11, 14)); // her latest visit here
      expect((byPhone[omar]!.before, byPhone[omar]!.ordersBefore, byPhone[omar]!.sinceKnown), (false, 0, true));
      expect(byPhone[zed]!.before, isTrue);
      expect(byPhone[zed]!.tags, ['Old friend']);
      expect((byPhone[novak]!.before, byPhone[nobody]!.before), (false, false));
    });

    test('how many orders in all, and how many of them before this POS', () {
      final byPhone = {for (final guest in GuestsReport.fromJson(withBefore()).everyone) guest.phone: guest};
      expect(byPhone[linda]!.ordersWords, '130 orders in all, 118 of them before this POS');
      expect(byPhone[nora]!.ordersWords, '38 orders in all, all before this POS');
      expect(byPhone[pia]!.ordersWords, '1 order in all, before this POS');
      expect(byPhone[ray]!.ordersWords, '8 orders in all, 7 of them before this POS');
      expect(byPhone[omar]!.ordersWords, '4 orders in all');
      expect(byPhone[priya]!.ordersWords, '3 orders in all');
    });

    test('a hub older than listing them reads as it did, and a row that is no such customer is left out', () {
      final older = GuestsReport.fromJson(withTagged());
      expect(older.before, isEmpty);
      expect((older.everyone.length, older.shown), (8, 8));
      expect(older.everyone.every((guest) => !guest.before && guest.sinceKnown && guest.lastBefore == null), isTrue);
      final odd = GuestsReport.fromJson({
        ...withTagged(),
        'before': [
          {...leanNora(), 'visits': 2},
          {
            ...leanOtto(),
            'tags': ['VIP'],
          },
          'words',
          leanPia(),
        ],
      });
      expect([for (final guest in odd.before) guest.name], ['Pia Lund']);
    });

    test('they stand after the guests who ordered, the one who ordered last first', () {
      final report = GuestsReport.fromJson(withBefore());
      for (final sort in [GuestSort.spent, GuestSort.visits, GuestSort.points]) {
        final sorted = sortedGuests(report.everyone, sort);
        expect([for (final guest in sorted.take(5)) guest.ordered], everyElement(isTrue), reason: sort.name);
        expect(
          [for (final guest in sorted.skip(5)) guest.called],
          // by the day of their latest order before this POS, then those with no day by what they are called
          ['781 555 0112', 'Nora Quist', 'Ray Ortiz', 'Zed', 'Pia Lund', '781 555 0197', 'Novak', 'Quinn Abbot'],
          reason: sort.name,
        );
      }
      // "Latest" is one order of days for everybody: a visit here, or the latest order before this POS
      expect(
        [for (final guest in sortedGuests(report.everyone, GuestSort.latest)) guest.called],
        [
          'Linda Chen',
          'Samuel Reyes',
          'Priya Patel', // Oct 30, like the number after her, and she spent more
          '781 555 0112',
          'Nora Quist',
          'Omar Haddad',
          'Tess Moreau',
          'Ray Ortiz',
          'Zed',
          'Pia Lund',
          '781 555 0197',
          'Novak',
          'Quinn Abbot',
        ],
      );
      expect([for (final guest in guestsOf(report.everyone, GuestList.regulars)) guest.ordered], everyElement(isTrue));
      expect(guestsOf(report.everyone, GuestList.fresh), isEmpty); // nobody is new who ordered before
      expect([for (final guest in guestsNamed(report.everyone, 'quist')) guest.phone], [nora]);
      expect([for (final guest in guestsNamed(report.everyone, '555 0112')) guest.phone], [otto]);
    });

    test('what the hub kept stands beside them, and no tag or tag they stay in the list', () {
      final report = GuestsReport.fromJson(withBefore());
      // a note: where they were
      final noted = report.withKept(const GuestKept(phone: otto, note: 'Calls ahead'));
      expect([for (final guest in noted.before) guest.phone], [otto, nora, ray, pia, quinn]);
      expect((noted.before.first.note, noted.before.first.ordersBefore), ('Calls ahead', 4));
      expect(noted.tagged, hasLength(3));
      // a first tag: among the tagged with no order, after the others
      final tagged = noted.withKept(const GuestKept(phone: otto, note: 'Calls ahead', tags: ['VIP']));
      expect([for (final guest in tagged.before) guest.phone], [nora, ray, pia, quinn]);
      expect([for (final guest in tagged.tagged) guest.phone].last, otto);
      expect(tagged.tagged.last.tags, ['VIP']);
      expect((tagged.tagged.last.before, tagged.tagged.last.note), (true, 'Calls ahead'));
      expect((tagged.shown, tagged.everyone.length), (13, 13));
      expect(tagged.tags.firstWhere((tag) => tag.tag == 'VIP').guests, 5);
      // the tag off again: among the customers from before, and not out of the list
      final off = tagged.withKept(const GuestKept(phone: otto, note: 'Calls ahead'));
      expect([for (final guest in off.before) guest.phone], [otto, nora, ray, pia, quinn]);
      expect((off.tagged.length, off.shown), (3, 13));
      expect(off.tags.firstWhere((tag) => tag.tag == 'VIP').guests, 4);
      // so does one the hub listed with the tagged
      final zedOff = report.withKept(const GuestKept(phone: zed));
      expect([for (final guest in zedOff.tagged) guest.phone], [novak, nobody]);
      expect((zedOff.before.first.phone, zedOff.before.first.ordersBefore, zedOff.shown), (zed, 6, 13));
      // a tagged guest who is no customer from before leaves with their last tag, as ever
      final novakOff = report.withKept(const GuestKept(phone: novak));
      expect((novakOff.tagged.length, novakOff.before.length, novakOff.shown), (2, 5, 12));
      // and what is kept about a guest who ordered leaves the thousands the list they are
      expect(report.withKept(const GuestKept(phone: omar)).before, same(report.before));
    });
  });

  group('the screen', () {
    testWidgets('a customer from before with no order here is in the list, with how often they ordered and when', (
      tester,
    ) async {
      final t = await pumpWithBefore(tester);
      expect(t.hub.guestAsks, isEmpty);
      expect(listed(tester), [
        'Omar Haddad',
        'Linda Chen',
        'Samuel Reyes',
        'Priya Patel',
        'Tess Moreau',
        '781 555 0112',
        'Nora Quist',
        'Ray Ortiz',
        'Zed',
        'Pia Lund',
        '781 555 0197',
        'Novak',
        'Quinn Abbot',
      ]);
      expect(row(tester, 'guest-row:$nora'), [
        '7',
        'Nora Quist',
        '38 orders',
        '781 555 0111 · last Oct 12, before this POS',
      ]);
      // no name on the list: the number is what they are called, and it is not said twice
      expect(row(tester, 'guest-row:$otto'), ['6', '781 555 0112', '4 orders', 'last Oct 30, before this POS']);
      expect(row(tester, 'guest-row:$pia').skip(2), ['1 order', '781 555 0113 · last May 4, 2019, before this POS']);
      expect(row(tester, 'guest-row:$quinn').skip(2), ['', '781 555 0114 · from before this POS']);
      // a tagged one says the same, over their tags
      expect(row(tester, 'guest-row:$zed'), [
        '9',
        'Zed',
        '6 orders',
        '781 555 0188 · last Jun 1, 2024, before this POS',
        'Old friend',
      ]);
      // one who ordered here in the year has their row as ever, by the list's name where no order says one
      expect(row(tester, 'guest-row:$sam')[1], 'Samuel Reyes');
      expect(row(tester, 'guest-row:$sam').last, isNot(contains('new')));
      expect(row(tester, 'guest-row:$linda').last, isNot(contains('before this POS')));
      // everybody shown is counted where the list is counted; what the guests spent is as it was
      expect(chip(tester, 'all'), 'All 13');
      expect(shown(tester), '13 guests');
      expect(row(tester, 'guests-total'), [
        'Guests',
        '13',
        '2 regulars · 1 stopped coming · 0 new · 3 with no order · 5 from before this POS',
      ]);
      expect(row(tester, 'guests-spent'), ['They spent', r'$306.45', r'15 visits · $20.43 a visit']);
      expect(
        find.text(
          'Everyone who ordered with a phone number, Nov 17, 2025 to Nov 16, 2026, the tagged guests who did not, '
          'and the customers from before this POS.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guests-note'))).data,
        contains('The customers from before this POS are in the list too'),
      );
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('they are found by name and number, are on no list of regulars, and Latest is one order of days', (
      tester,
    ) async {
      await pumpWithBefore(tester);
      for (final (key, count) in [('regulars', 2), ('lapsed', 1), ('new', 0)]) {
        await tapKey(tester, 'guests:$key');
        expect(listed(tester), hasLength(count), reason: key);
      }
      await tapKey(tester, 'guests:all');
      await tapKey(tester, 'guests-by:latest');
      expect(listed(tester).take(6), [
        'Linda Chen',
        'Samuel Reyes',
        'Priya Patel',
        '781 555 0112',
        'Nora Quist',
        'Omar Haddad',
      ]);
      expect(row(tester, 'guest-row:$otto').first, '4');
      await tester.enterText(find.byKey(const ValueKey('guests-find')), 'quist');
      await tester.pumpAndSettle();
      expect(listed(tester), ['Nora Quist']);
      expect(shown(tester), '1 guest');
      await tester.enterText(find.byKey(const ValueKey('guests-find')), '555 0112');
      await tester.pumpAndSettle();
      expect(listed(tester), ['781 555 0112']);
      await tapKey(tester, 'guests-find-clear');
      expect(listed(tester), hasLength(13));
      expect(listed(tester).take(4).last, '781 555 0112'); // in the order it was in
      await stop(tester);
    });

    testWidgets('opened, one says since when, how many orders and when the last was, and no visits', (tester) async {
      final t = await pumpWithBefore(tester);
      await tapKey(tester, 'guest-row:$nora');
      expect(t.hub.guestAsks, [nora]); // read closely for who wrote the note
      expect(row(tester, 'guest-more:$nora'), [
        'Note: NO MSG (Customer list, Nov 2)',
        'Change tags and note',
        'A guest since Mar 9, 2012 · 38 orders in all, all before this POS · the last Oct 12',
      ]);
      expect(find.text('Latest visits'), findsNothing);
      expect(find.byKey(const ValueKey('guest-rate:$nora')), findsNothing);
      expect(find.byKey(const ValueKey('guest-reading:$nora')), findsNothing);
      expect(find.byKey(const ValueKey('guest-error:$nora')), findsNothing);
      // nobody knows when a website customer first ordered: no "since"
      await tapKey(tester, 'guest-row:$otto');
      expect(row(tester, 'guest-more:$otto'), [
        'Add a tag or a note',
        '4 orders in all, all before this POS · the last Oct 30',
      ]);
      // one with an order here that is older than the year
      await tapKey(tester, 'guest-row:$ray');
      expect(
        row(tester, 'guest-more:$ray').last,
        'A guest since Jan 5, 2020 · 8 orders in all, 7 of them before this POS · no visit in the last 12 months',
      );
      await tapKey(tester, 'guest-row:$quinn');
      expect(
        row(tester, 'guest-more:$quinn').last,
        'No order from this number yet. They are in the list as a customer from before this POS.',
      );
      // a guest who ordered here is opened as before, a guest since their first order before this POS
      await tapKey(tester, 'guest-row:$linda');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-since:$linda'))).data,
        'A guest since Oct 2, 2005 · 130 orders in all, 118 of them before this POS',
      );
      expect(find.text('Latest visits'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('tagged and noted from the list like anybody, they stay in it with their last tag off', (tester) async {
      final t = await pumpWithBefore(tester);
      await openBox(tester, nora);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-edit-title'))).data, 'Nora Quist');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('guest-note-words'))).controller!.text, 'NO MSG');
      await tapIn(tester, 'guest-tag:VIP');
      await tapIn(tester, 'guest-edit-save');
      expect(t.hub.guestKeeps.single.$1, nora);
      expect(t.hub.guestKeeps.single.$2['tags'], ['VIP']);
      expect(marks(tester, nora), ['VIP']);
      expect(chip(tester, 'all'), 'All 13');
      expect(row(tester, 'guests-total').last, endsWith('4 with no order · 4 from before this POS'));
      expect(tagLists(tester).first, 'VIP 5');
      expect(row(tester, 'guest-row:$nora')[3], '781 555 0111 · last Oct 12, before this POS');
      // read again, the hub lists them with the tagged, under the list's name
      await tapKey(tester, 'guests-refresh');
      expect(marks(tester, nora), ['VIP']);
      expect(row(tester, 'guest-row:$nora')[1], 'Nora Quist');
      expect(row(tester, 'guests-total').last, endsWith('4 with no order · 4 from before this POS'));
      // the tag off again: they are a guest of the list still, and the screen says nothing of anybody leaving
      await openBox(tester, nora);
      await tapIn(tester, 'guest-tag:VIP');
      await tapIn(tester, 'guest-edit-save');
      expect(find.byKey(const ValueKey('guest-left')), findsNothing);
      expect(find.byKey(const ValueKey('guest:$nora')), findsOneWidget);
      expect(find.byKey(const ValueKey('guest-more:$nora')), findsOneWidget); // open as they were
      expect(marks(tester, nora), isEmpty);
      expect(chip(tester, 'all'), 'All 13');
      expect(row(tester, 'guests-total').last, endsWith('3 with no order · 5 from before this POS'));
      // so is one the hub listed with the tagged
      await openBox(tester, zed);
      await tapIn(tester, 'guest-tag:Old friend');
      await tapIn(tester, 'guest-edit-save');
      expect(find.byKey(const ValueKey('guest-left')), findsNothing);
      expect(find.byKey(const ValueKey('guest:$zed')), findsOneWidget);
      expect(row(tester, 'guests-total').last, endsWith('2 with no order · 6 from before this POS'));
      await tapKey(tester, 'guests-refresh');
      expect(listed(tester), hasLength(13));
      expect(row(tester, 'guests-total').last, endsWith('2 with no order · 6 from before this POS'));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('thousands of them are one list: counted, found as a name is typed, and no name moves', (tester) async {
      final answer = withBefore();
      answer['before'] = [
        for (var i = 0; i < 19000; i++)
          Hub.beforeRow(
            '${6170000000 + i}',
            'Guest $i',
            orders: 1 + i % 40,
            last: DateTime(2026, 11, 1).subtract(Duration(days: i % 4000)).toIso8601String().substring(0, 10),
            sinceKnown: i.isEven,
          ),
      ];
      await pumpWithBefore(tester, guests: answer);
      expect(chip(tester, 'all'), 'All 19,008');
      expect(shown(tester), '19,008 guests');
      expect(row(tester, 'guests-total').last, endsWith('3 with no order · 19,000 from before this POS'));
      expect(listed(tester).take(6), [
        'Omar Haddad',
        'Linda Chen',
        'Samuel Reyes',
        'Priya Patel',
        'Tess Moreau',
        'Guest 0',
      ]);
      // the numbers before the names have room for the longest of the whole list, whatever is shown
      final room = rankRoom(tester, omar);
      final name = find.descendant(
        of: find.byKey(const ValueKey('guest-row:$omar')),
        matching: find.text('Omar Haddad'),
      );
      final left = tester.getTopLeft(name).dx;
      final style = tester
          .widget<Text>(find.descendant(of: find.byKey(const ValueKey('guest-row:$omar')), matching: find.text('1')))
          .style;
      final longest = TextPainter(
        text: TextSpan(text: '19008', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(room, greaterThanOrEqualTo(longest.width));
      await tester.enterText(find.byKey(const ValueKey('guests-find')), 'guest 18999');
      await tester.pumpAndSettle();
      expect(listed(tester), ['Guest 18999']);
      expect(rankRoom(tester, '6170018999'), room);
      await tester.enterText(find.byKey(const ValueKey('guests-find')), 'omar');
      await tester.pumpAndSettle();
      expect(listed(tester), ['Omar Haddad']);
      expect(tester.getTopLeft(name).dx, left);
      await tapKey(tester, 'guests-find-clear');
      await tapKey(tester, 'guests-by:latest');
      expect(listed(tester).take(3), ['Linda Chen', 'Samuel Reyes', 'Guest 0']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a jump to the far end of thousands lays out a few hundred rows, and more as it is scrolled', (
      tester,
    ) async {
      final answer = withBefore();
      answer['before'] = [
        for (var i = 0; i < 19000; i++) Hub.beforeRow('${6170000000 + i}', 'Guest $i', orders: 1, last: '2026-11-01'),
      ];
      await pumpWithBefore(tester, guests: answer, size: const Size(400, 800));
      final scroll = tester.widget<ListView>(find.byKey(const ValueKey('guests-list'))).controller!;
      // every row is counted, and the words at the foot wait for the last guest
      expect(shown(tester), '19,008 guests');
      int lowest() => [
        for (final element
            in find.byWidgetPredicate((w) => w is Text && RegExp(r'^\d+$').hasMatch(w.data ?? '')).evaluate())
          int.parse((element.widget as Text).data!),
      ].reduce((a, b) => a > b ? a : b);
      var reached = 0;
      for (var jump = 0; jump < 2; jump++) {
        // as far as the bar at the side goes
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // further down each time, a few hundred rows and never the thousands: where the far end was reckoned
        // past the last row laid out, the list stands at that row (it does not spring back and slide up)
        expect(lowest(), greaterThan(reached));
        expect(lowest(), lessThan(650 + 300 * jump));
        expect(lowest(), greaterThan(250 * (jump + 1)));
        reached = lowest();
        // and never at an end: rows are laid out ahead, and the words at the foot wait for the last guest
        expect(scroll.position.extentAfter, greaterThanOrEqualTo(3000));
        expect(find.byKey(const ValueKey('guests-note')), findsNothing);
      }
      // a name typed finds the guest wherever they stand, and a short list ends with the words at its foot
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('guests-find')), 'guest 18999');
      await tester.pumpAndSettle();
      expect(listed(tester), ['Guest 18999']);
      // (under the head and the one row: scrolled to, where the head leaves no room for it on the screen)
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('guests-note')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('guests-note')), findsOneWidget);
      scroll.jumpTo(0);
      await tester.pumpAndSettle();
      // another order is a new list, laid out from its top
      await tapKey(tester, 'guests-find-clear');
      await tapKey(tester, 'guests-by:visits');
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(lowest(), lessThan(650));
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('a hub the list was not loaded into shows the guest list as it did', (tester) async {
      await pumpWithTagged(tester);
      expect(rankRoom(tester, omar), 30); // a list of a few has the room for its numbers that it had
      expect(chip(tester, 'all'), 'All 8');
      expect(row(tester, 'guests-total').last, '2 regulars · 1 stopped coming · 1 new · 3 with no order');
      expect(find.textContaining('before this POS'), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('guests-note'))).data, isNot(contains('before this POS')));
      await stop(tester);
    });

    testWidgets('on a small phone the row and the opened guest fit, in the dark and with large type', (tester) async {
      for (final (dark, scale) in [(false, 1.0), (true, 1.0), (false, 1.6)]) {
        tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await pumpWithBefore(tester, size: const Size(320, 568));
        expect(tester.takeException(), isNull);
        for (final phone in [otto, nora, ray, quinn]) {
          await tapKey(tester, 'guest-row:$phone');
          expect(tester.takeException(), isNull, reason: phone);
          expect(find.byKey(ValueKey('guest-since:$phone')), findsOneWidget);
        }
        await openBox(tester, quinn);
        expect(tester.takeException(), isNull);
        await tapIn(tester, 'guest-tag:VIP');
        await tapIn(tester, 'guest-edit-save');
        expect(tester.takeException(), isNull);
        expect(marks(tester, quinn), ['VIP']);
        await stop(tester);
      }
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });
}
