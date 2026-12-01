import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'guests_report_test.dart'
    show about, chip, linda, listed, ms, omar, picked, priya, pumpGuests, row, sam, tapKey, tess, year;
import 'guests_tagged_test.dart' show shown;
import 'hub.dart';
import 'points_test.dart' show rules, yearOfPoints;

/// The bonus beside who stopped coming (docs/points.md, "The bonus that waits"; from the Toast comparison):
/// where the owner set a bonus for coming back, the guest list says, beside each guest who is on no check
/// for the days they set, the bonus that waits for them, and those guests are a list of their own, so
/// whoever rings them up can say it. The hub decides who is away and what waits; the app says it. Nothing
/// is sent to anybody. These tests are about its words, the list of its own, and a hub from before it.

const zed = '7815550188';

/// The rules of the year with a bonus for coming back: 50 points after 60 days, or as said.
Map<String, dynamic> backRules({int back = 50, int days = 60, bool on = true}) => {
  ...rules(on: on),
  'back': back,
  'back_days': days,
};

/// The year of five guests on a hub where coming back earns 50 after 60 days: Omar was last here in August
/// and Tess last December, so a bonus waits for both; nobody else is away that long. [tagged] adds Zed, who
/// carries a tag and whose one order is older than the year.
Map<String, dynamic> yearWaiting({int back = 50, int days = 60, bool tagged = false}) {
  const away = {omar: 88, tess: 331};
  final report = yearOfPoints(
    by: backRules(back: back, days: days),
  );
  return {
    ...report,
    'guests': [
      for (final guest in (report['guests'] as List).cast<Map<String, dynamic>>())
        {...guest, 'back_waits': away.containsKey(guest['phone']) ? back : 0, 'back_away': away[guest['phone']]},
    ],
    if (tagged) ...{
      'tags': [
        {'tag': 'Old friend', 'guests': 0},
      ],
      'tagged': [
        {
          ...Hub.taggedRow(zed, 'Zed', ['Old friend'], sinceMs: ms(2025, 9, 2), ordersEver: 1),
          'back_waits': back,
          'back_away': 440,
        },
      ],
    },
    'totals': {...report['totals'] as Map, 'back_waiting': tagged ? 3 : 2},
  };
}

/// The year on a hub that says what waits and where no bonus for coming back is set: nothing waits.
Map<String, dynamic> yearNoneSet() {
  final report = yearOfPoints();
  return {
    ...report,
    'guests': [
      for (final guest in (report['guests'] as List).cast<Map<String, dynamic>>())
        {...guest, 'back_waits': 0, 'back_away': null},
    ],
    'totals': {...report['totals'] as Map, 'back_waiting': 0},
    'points': {...rules(), 'back': 0, 'back_days': 60},
  };
}

/// Omar read closely on that hub: the row of the list, and his visits left out.
Map<String, dynamic> closely(Map<String, dynamic> report, String phone) => {
  ...about(),
  'points': report['points'],
  'guest': [
    ...(report['guests'] as List).cast<Map<String, dynamic>>(),
    ...((report['tagged'] as List?) ?? const []).cast<Map<String, dynamic>>(),
  ].firstWhere((row) => row['phone'] == phone),
  'note_by': '',
  'note_ms': null,
  'latest': <Map<String, dynamic>>[],
};

const omarWords = 'On no check for 88 days: 50 points wait for them, on the next check they pay.';
const listWords = 'on no check for 60 days or more, so the next check they pay earns 50 points for coming back';
const footWords =
    'A bonus waits for a guest who was here before and is on no check for 60 days: the next check they pay '
    'earns 50 points more. Nothing is sent to them: it is for whoever rings them up to say.';

String foot(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('guests-note'))).data!;

bool has(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

void main() {
  group('what the list reads', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = GuestsReport.fromJson(yearOfPoints(by: backRules()));
      expect(older.totals.backWaiting, isNull);
      expect(older.saysBackWaiting, isFalse);
      expect([for (final guest in older.guests) (guest.backWaits, guest.backAway)], everyElement((0, null)));
      expect([for (final guest in older.guests) guest.backSaid ?? guest.backWords], everyElement(isNull));
      expect(guestsOf(older.everyone, GuestList.backWaiting), isEmpty);
      // and a hub from before points
      expect(GuestsReport.fromJson(year()).saysBackWaiting, isFalse);
    });

    test('a hub that says it where no bonus is set, or nobody earns, has no list of them', () {
      final none = GuestsReport.fromJson(yearNoneSet());
      expect((none.totals.backWaiting, none.saysBackWaiting), (0, false));
      final off = GuestsReport.fromJson({...yearNoneSet(), 'points': backRules(on: false)});
      expect((off.points!.earning.back, off.saysBackWaiting), (50, false));
    });

    test('who a bonus waits for, how long they are away, and the words for both', () {
      final report = GuestsReport.fromJson(yearWaiting());
      expect((report.totals.backWaiting, report.saysBackWaiting), (2, true));
      final by = {for (final guest in report.guests) guest.phone: guest};
      expect((by[omar]!.backWaits, by[omar]!.backAway), (50, 88));
      expect((by[tess]!.backWaits, by[tess]!.backAway), (50, 331));
      expect((by[linda]!.backWaits, by[linda]!.backAway), (0, null));
      expect(by[omar]!.backSaid, '50 points if they come back');
      expect(by[omar]!.backWords, omarWords);
      expect(by[linda]!.backSaid, isNull);
      expect(by[linda]!.backWords, isNull);
      // the same guest with a note written keeps what waits for them
      final noted = by[omar]!.kept(note: 'Likes the booth', tags: const []);
      expect((noted.backWaits, noted.backAway), (50, 88));
    });

    test('one point waits, one day away, and a hub that does not say the days', () {
      Guest of(Map<String, dynamic> more) =>
          Guest.fromJson({...(yearWaiting()['guests'] as List).first as Map<String, dynamic>, ...more});
      expect(of({'back_waits': 1}).backSaid, '1 point if they come back');
      expect(
        of({'back_waits': 1, 'back_away': 7}).backWords,
        'On no check for 7 days: 1 point waits for them, on the next check they pay.',
      );
      expect(
        of({'back_waits': 10000, 'back_away': 1}).backWords,
        'On no check for 1 day: 10,000 points wait for them, on the next check they pay.',
      );
      expect(of({'back_away': null}).backWords, 'Away: 50 points wait for them, on the next check they pay.');
      // what cannot be read is nothing waiting
      expect(of({'back_waits': 'fifty'}).backSaid, isNull);
      expect(of({'back_waits': -5}).backWords, isNull);
    });

    test('they are a list of their own, the tagged with no order among them', () {
      final report = GuestsReport.fromJson(yearWaiting(tagged: true));
      expect(
        [for (final guest in guestsOf(report.everyone, GuestList.backWaiting)) guest.called],
        ['Omar Haddad', 'Tess Moreau', 'Zed'],
      );
      expect(report.totals.backWaiting, 3);
      expect(GuestList.values.map((list) => list.words), ['All', 'Regulars', 'Stopped coming', 'New', 'Bonus waits']);
    });
  });

  group('the guest list', () {
    testWidgets('until a bonus for coming back is set there is no word of it', (tester) async {
      await pumpGuests(tester, guests: yearNoneSet());
      expect(has('guests:back-waiting'), isFalse);
      expect(find.textContaining('if they come back'), findsNothing);
      expect(foot(tester), isNot(contains('A bonus waits')));
      await tapKey(tester, 'guest-row:$omar');
      expect(has('guest-back:$omar'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hub from before it shows the list as it was', (tester) async {
      await pumpGuests(tester, guests: yearOfPoints(by: backRules()));
      expect(has('guests:back-waiting'), isFalse);
      expect(find.textContaining('if they come back'), findsNothing);
      expect(foot(tester), isNot(contains('A bonus waits')));
    });

    testWidgets('the bonus stands beside each guest who is away, and they are a list of their own', (tester) async {
      final answer = yearWaiting();
      await pumpGuests(tester, guests: answer, before: (hub) => hub.guestDetails[omar] = closely(answer, omar));
      // beside the two who are away, and nobody else
      expect(row(tester, 'guest-row:$omar').join(' | '), contains('last Aug 20 · 50 points if they come back'));
      expect(row(tester, 'guest-row:$tess').join(' | '), contains('· 3 points · 50 points if they come back'));
      for (final phone in [linda, sam, priya]) {
        expect(row(tester, 'guest-row:$phone').join(' | '), isNot(contains('come back')));
      }
      // a list of their own, after the others, with how many
      expect(chip(tester, 'back-waiting'), 'Bonus waits 2');
      expect(picked(tester, 'back-waiting'), isFalse);
      await tapKey(tester, 'guests:back-waiting');
      expect(picked(tester, 'back-waiting'), isTrue);
      expect(listed(tester), ['Omar Haddad', 'Tess Moreau']);
      expect(shown(tester), '2 guests: $listWords');
      // open, a guest says how long they are away and what waits, under their points
      await tapKey(tester, 'guest-row:$omar');
      expect(tester.widget<Text>(find.byKey(const ValueKey('guest-back:$omar'))).data, omarWords);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('guest-back:$omar'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const ValueKey('guest-points:$omar'))).dy),
      );
      // and the foot of the list says what it is, and that nothing is sent
      expect(foot(tester), endsWith(footWords));
      // back to everybody
      await tapKey(tester, 'guests:all');
      expect(listed(tester), hasLength(5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the owner\'s own bonus and days are the ones said', (tester) async {
      await pumpGuests(tester, guests: yearWaiting(back: 120, days: 30));
      expect(row(tester, 'guest-row:$omar').join(' | '), contains('120 points if they come back'));
      await tapKey(tester, 'guests:back-waiting');
      expect(
        shown(tester),
        '2 guests: on no check for 30 days or more, so the next check they pay earns 120 points for coming back',
      );
      expect(foot(tester), contains('is on no check for 30 days: the next check they pay earns 120 points more.'));
    });

    testWidgets('a tagged guest with no order in the year has one too, where the hub says so', (tester) async {
      final answer = yearWaiting(tagged: true);
      await pumpGuests(tester, guests: answer, before: (hub) => hub.guestDetails[zed] = closely(answer, zed));
      expect(chip(tester, 'back-waiting'), 'Bonus waits 3');
      expect(
        row(tester, 'guest-row:$zed').join(' | '),
        contains('no visit in the last 12 months · 50 points if they come back'),
      );
      await tapKey(tester, 'guests:back-waiting');
      expect(listed(tester), ['Omar Haddad', 'Tess Moreau', 'Zed']);
      await tapKey(tester, 'guest-row:$zed');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('guest-back:$zed'))).data,
        'On no check for 440 days: 50 points wait for them, on the next check they pay.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('it is found with the name, the tags and the order of the list like any other', (tester) async {
      await pumpGuests(tester, guests: yearWaiting());
      await tapKey(tester, 'guests:back-waiting');
      await tapKey(tester, 'guests-by:latest');
      expect(listed(tester), ['Omar Haddad', 'Tess Moreau']);
      await tapKey(tester, 'guests-by:points');
      expect(listed(tester), ['Tess Moreau', 'Omar Haddad']);
      await tester.enterText(find.byKey(const ValueKey('guests-find')), 'tess');
      await tester.pumpAndSettle();
      expect(listed(tester), ['Tess Moreau']);
      expect(shown(tester), '1 guest: $listWords');
    });

    testWidgets('read again after the bonus was taken off, the list is everybody again', (tester) async {
      final t = await pumpGuests(tester, guests: yearWaiting());
      await tapKey(tester, 'guests:back-waiting');
      expect(listed(tester), ['Omar Haddad', 'Tess Moreau']);
      t.hub.guests = yearNoneSet();
      await tapKey(tester, 'guests-refresh');
      expect(has('guests:back-waiting'), isFalse);
      expect(picked(tester, 'all'), isTrue);
      expect(listed(tester), hasLength(5));
      expect(find.textContaining('if they come back'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('read again after somebody came back, their row says it no more', (tester) async {
      final t = await pumpGuests(tester, guests: yearWaiting());
      await tapKey(tester, 'guests:back-waiting');
      final answer = yearWaiting();
      final rows = (answer['guests'] as List).cast<Map<String, dynamic>>();
      rows.firstWhere((row) => row['phone'] == omar)
        ..['back_waits'] = 0
        ..['back_away'] = null;
      (answer['totals'] as Map)['back_waiting'] = 1;
      t.hub.guests = answer;
      await tapKey(tester, 'guests-refresh');
      expect(chip(tester, 'back-waiting'), 'Bonus waits 1');
      expect(picked(tester, 'back-waiting'), isTrue);
      expect(listed(tester), ['Tess Moreau']);
    });

    for (final dark in [false, true]) {
      testWidgets('on a small phone with large type the chips, the rows and the words are whole'
          '${dark ? ', in the dark too' : ''}', (tester) async {
        final answer = yearWaiting(back: 10000, days: 365, tagged: true);
        final t = await terminal(tester);
        t.hub.guests = answer;
        t.hub.guestDetails = {omar: closely(answer, omar), zed: closely(answer, zed)};
        tester.view.physicalSize = const Size(320, 3600);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? PosTheme.dark() : PosTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: GuestsScreen(api: t.api, token: 'tok-admin'),
          ),
        );
        await tester.pumpAndSettle();
        expect(chip(tester, 'back-waiting'), 'Bonus waits 3');
        await tapKey(tester, 'guests:back-waiting');
        await tapKey(tester, 'guest-row:$omar');
        await tapKey(tester, 'guest-row:$zed');
        expect(has('guest-back:$omar') && has('guest-back:$zed'), isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
