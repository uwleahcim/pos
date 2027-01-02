import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_last.dart';
import 'package:pos_app/screens/prices_ahead_name.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'price_changes_test.dart' show saved, size;
import 'prices_ahead_again_test.dart'
    show halloween, lastEve, openBox, pickFirst, pressIn, pumpRan, thanksgiving, turning;
import 'prices_ahead_change_test.dart' show nextWeek, press, pressOver;
import 'prices_ahead_last_day_test.dart' show eve, eveBack, eveLast, pumpStretch;
import 'prices_ahead_test.dart'
    show enabled, key, keptTimes, now, pickDay, pressKeep, pumpAhead, rows, said, theme, typed;

/// A name for a holiday's prices (docs/prices-ahead.md): prices are kept for a day under a name, "New
/// Year's Eve", and a set that is kept already, one that waits or one whose days are over, can be named,
/// named another way, or left with none. The hub keeps the name and says it with the set
/// (`backend/tests/menu/test_prices_ahead_name.py`); these tests are about the app: what it reads of the
/// hub's list, the box of a name beside the days and in the box a set is kept again in, the button and the
/// box that name a set, what the hub is asked for, what the headings, the log of saves and the screen say,
/// what is said of a hub from before names, and that nothing on the screen moves by itself.
///
/// The clock stands at Friday, December 11, 2026 (`now`).

const eveName = "New Year's Eve";

/// [set] as the hub lists it under [name].
Map<String, dynamic> named(Map<String, dynamic> set, [String name = eveName]) => {...set, 'name': name};

/// The box a name is typed in, by the key it stands under.
TextField field(WidgetTester tester, String name) =>
    tester.widget<TextField>(find.descendant(of: key(name), matching: find.byType(TextField)));

/// Types [text] as the name of the new prices: the box is brought on the screen first.
Future<void> typeName(WidgetTester tester, String text, {String box = 'prices-ahead-name'}) async {
  await tester.ensureVisible(key(box));
  await tester.pump(); // (where the list had to move for it, the box is where it is drawn now)
  await tester.enterText(key(box), text);
  await tester.pump();
}

/// Opens the box that names the set [id]: one that waits, or ([ran]) one whose days are over, opened first.
Future<void> openName(WidgetTester tester, int id, {bool ran = false}) async {
  if (ran) await press(tester, 'prices-ran-row:$id');
  await press(tester, ran ? 'prices-ran-name:$id' : 'prices-ahead-name:$id');
}

/// Types [text] in the box that names a set.
Future<void> typeIn(WidgetTester tester, String text) async {
  await tester.enterText(key('prices-name-field'), text);
  await tester.pump();
}

/// Names the set [id] [text]: the box opened, the name typed, Save pressed.
Future<void> name(WidgetTester tester, int id, String text, {bool ran = false}) async {
  await openName(tester, id, ran: ran);
  await typeIn(tester, text);
  await pressOver(tester, 'prices-name-save');
}

/// What the heading of the set [id] says, one that waits or ([ran]) one whose days are over: its days, and
/// before them its name where it has one, as [namedWords] says the two. (The name shares the line of the
/// days where both fit it and stands on a line of its own where they do not: `NamedHeading`.)
String heading(WidgetTester tester, int id, {bool ran = false}) {
  final days = said(tester, ran ? 'prices-ran-when:$id' : 'prices-ahead-set-when:$id');
  final called = ran ? 'prices-ran-called:$id' : 'prices-ahead-set-called:$id';
  return key(called).evaluate().isEmpty ? days : namedWords(said(tester, called), days);
}

/// What [hub] was asked to name, in order: the number of each set and the body that came with it.
List<List<Object?>> namings(Hub hub) => [
  for (final (id, body) in hub.pricesNamed) [id, body],
];

/// Brings [name] of the list on the screen, however far down it stands.
Future<void> bring(WidgetTester tester, String name) async {
  await tester.scrollUntilVisible(
    key(name),
    120,
    scrollable: find.descendant(of: key('prices-ahead-list'), matching: find.byType(Scrollable)).first,
  );
  await tester.ensureVisible(key(name));
  await tester.pump(); // (where the list had to move for it, it is where it is drawn now)
}

const noNameKeptWords =
    '3 new prices wait for Tuesday, December 15, without the name: this hub cannot name prices yet. Update '
    'the hub, then name them here.';

void main() {
  group('what the hub lists of a name, read', () {
    test('a set says its name; one with none, and any set of a hub from before, has none', () {
      expect(PricesAheadSet.fromJson(named(eve())).name, eveName);
      for (final plain in [
        eve(),
        {...eve(), 'name': null},
        {...eve(), 'name': ''},
      ]) {
        expect(PricesAheadSet.fromJson(plain).name, '');
      }
    });

    test('the prices that come back, and a stretch whose days are over, say theirs too', () {
      final list = PricesAhead.fromJson({
        'waiting': [named(eveBack())],
        'ran': [named(thanksgiving(), 'Thanksgiving'), halloween()],
        'revision': 12,
      });
      expect(list.waiting.single.name, eveName);
      expect([for (final ran in list.ran!) ran.set.name], ['Thanksgiving', '']);
    });

    test('a name as it was typed is on one line, as the hub keeps it', () {
      expect(nameTyped("New Year's Eve"), eveName);
      expect(nameTyped("  New   Year's\tEve \n"), eveName);
      expect(nameTyped(''), '');
      expect(nameTyped('   \n '), '');
      expect(pricesNameMost, 40, reason: 'as the hub keeps one (MOST_NAME)');
    });

    test('the words of a set are said after its name, and as they are with none', () {
      expect(namedWords(eveName, 'Starts Thursday, December 31'), "New Year's Eve · Starts Thursday, December 31");
      expect(namedWords('', 'Starts Thursday, December 31'), 'Starts Thursday, December 31');
    });

    test('a save of prices that had a name says it first', () {
      final at = DateTime(2026, 12, 8, 14);
      Map<String, dynamic> one({String? name, String? backFrom}) => {
        ...saved(22, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '7.25', '6.50')]),
        'ahead': '2026-12-01T19:00:00',
        'ahead_back_from': backFrom,
        'ahead_name': ?name,
      };
      expect(PriceSave.fromJson(one(name: 'Tasting week')).aheadName, 'Tasting week');
      expect(PriceSave.fromJson(one()).aheadName, '', reason: 'a hub from before names says none');
      expect(
        savedByWords(PriceSave.fromJson(one(name: 'Tasting week')), at),
        'Tasting week · Kept for this day by Mike on Dec 1',
      );
      expect(
        savedByWords(PriceSave.fromJson(one(name: 'Tasting week', backFrom: '2026-12-05')), at),
        'Tasting week · Back after the prices that started on Dec 5: kept by Mike on Dec 1',
      );
      expect(savedByWords(PriceSave.fromJson(one()), at), 'Kept for this day by Mike on Dec 1');
      // a save somebody made by hand is nobody's holiday, whatever the hub said with it
      final byHand = PriceSave.fromJson({
        ...saved(23, '2026-12-08T10:00:00', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.00')]),
        'ahead_name': 'Tasting week',
      });
      expect(savedByWords(byHand, at), 'Saved by Mike');
    });

    test('what is said once a set is named, and of a hub that kept no name', () {
      expect(pricesNamedSaid(eveName), "These prices are now called New Year's Eve.");
      expect(pricesNoNameSaid, 'These prices have no name now.');
      expect(keptNoNameSaid(3, 'Tuesday, December 15'), noNameKeptWords);
      expect(
        keptNoNameSaid(1, 'Tuesday, December 15'),
        '1 new price waits for Tuesday, December 15, without the name: this hub cannot name prices yet. Update '
        'the hub, then name them here.',
      );
    });
  });

  group('a name for new prices', () {
    testWidgets('its box stands between the days and Keep, empty, and says that a name is optional', (tester) async {
      await pumpAhead(tester, fresh: typed);
      final box = field(tester, 'prices-ahead-name');
      expect(box.controller!.text, '');
      expect(box.enabled, isTrue);
      expect(box.decoration!.labelText, 'Name (optional)');
      expect(box.decoration!.hintText, eveName);
      final at = tester.getRect(key('prices-ahead-name'));
      expect(tester.getRect(key('prices-ahead-day')).bottom, lessThanOrEqualTo(at.top));
      expect(tester.getRect(key('prices-ahead-last')).bottom, lessThanOrEqualTo(at.top));
      expect(tester.getRect(key('prices-ahead-keep')).top, greaterThanOrEqualTo(at.bottom));
      // a name is asked of nobody: with a day picked and no name, the prices can be kept
      await pickDay(tester, 15);
      expect(enabled(tester, 'prices-ahead-keep'), isTrue);
    });

    testWidgets('with no new price in the boxes it is off, like the days', (tester) async {
      await pumpAhead(tester);
      expect(field(tester, 'prices-ahead-name').enabled, isFalse);
      expect(enabled(tester, 'prices-ahead-day'), isFalse);
    });

    testWidgets('kept with a name: it goes to the hub with the day on one line, the set says it beside the day, '
        'and the box is empty again', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      await typeName(tester, "  New   Year's Eve ");
      await pressKeep(tester);
      final sent = t.hub.pricesKept.single;
      expect(sent['name'], eveName);
      expect(sent['day'], '2026-12-15');
      expect(sent['prices'], [for (final price in typed) price.toJson()], reason: 'a name changes no price');
      expect(heading(tester, 101), "New Year's Eve · Starts Tuesday, December 15");
      expect(find.text(keptSaid(3, 'Tuesday, December 15')), findsOneWidget);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(field(tester, 'prices-ahead-name').controller!.text, '', reason: 'the name went with the prices');
      expect(keptTimes, 1);
    });

    for (final nothing in ['', '   ']) {
      testWidgets('kept with ${nothing.isEmpty ? 'no name' : 'only blanks for one'}, the hub is told of none', (
        tester,
      ) async {
        final t = await pumpAhead(tester, fresh: typed);
        await pickDay(tester, 15);
        if (nothing.isNotEmpty) await typeName(tester, nothing);
        await pressKeep(tester);
        expect(t.hub.pricesKept.single.containsKey('name'), isFalse);
        expect(heading(tester, 101), 'Starts Tuesday, December 15');
        expect(key('prices-ahead-refused'), findsNothing);
      });
    }

    testWidgets('with a last day too, the set says the name, its day and its last day', (tester) async {
      final t = await pumpStretch(tester);
      await typeName(tester, eveName);
      await pressKeep(tester);
      final sent = t.hub.pricesKept.single;
      expect((sent['name'], sent['day'], sent['last']), (eveName, '2026-12-15', '2026-12-20'));
      expect(heading(tester, 101), "New Year's Eve · Starts Tuesday, December 15");
      expect(
        said(tester, 'prices-ahead-set-ends:101'),
        'Last day Sunday, December 20: after it the prices from before come back',
      );
      expect(find.text(keptUntilSaid(3, 'Tuesday, December 15', 'Sunday, December 20')), findsOneWidget);
    });

    testWidgets('it takes 40 letters and no more, so the hub never refuses one for its length', (tester) async {
      final t = await pumpAhead(tester, fresh: typed);
      await pickDay(tester, 15);
      await typeName(tester, 'The Winchester Winter Lantern Festival Dinner for Two');
      const kept = 'The Winchester Winter Lantern Festival D';
      expect(kept.length, 40);
      expect(field(tester, 'prices-ahead-name').controller!.text, kept);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['name'], kept);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('typing one moves nothing on a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpAhead(tester, waiting: [nextWeek()], fresh: typed, size: size, scale: scale);
        await pickDay(tester, 15);
        // (the box is brought up and pressed first: what moves the list for the keyboard is no move of its own)
        await typeName(tester, '');
        await tester.tap(key('prices-ahead-name'));
        await tester.pump();
        const names = ['prices-ahead-day', 'prices-ahead-last', 'prices-ahead-name', 'prices-ahead-keep'];
        List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
        final before = where();
        for (final name in names) {
          expect(tester.getRect(key(name)).left, greaterThanOrEqualTo(0), reason: name);
          expect(tester.getRect(key(name)).right, lessThanOrEqualTo(size.width), reason: name);
        }
        for (final text in ['N', eveName, 'The Winchester Winter Lantern Festival D', '']) {
          await tester.enterText(key('prices-ahead-name'), text);
          await tester.pump();
          expect(where(), before, reason: '"$text"');
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('while the hub is asked to keep them the name cannot be typed over', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, fresh: typed, hub: (hub) => hub.pricesKeptHeld = held);
      await pickDay(tester, 15);
      await typeName(tester, eveName);
      final at = tester.getRect(key('prices-ahead-name'));
      await tester.tap(key('prices-ahead-keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(field(tester, 'prices-ahead-name').enabled, isFalse);
      expect(field(tester, 'prices-ahead-name').controller!.text, eveName, reason: 'until the hub answers');
      expect(tester.getRect(key('prices-ahead-name')), at);
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesKept.single['name'], eveName);
      expect(heading(tester, 101), "New Year's Eve · Starts Tuesday, December 15");
    });

    testWidgets('what the hub refuses is said in its words, and the name and the day stay as they were', (
      tester,
    ) async {
      final t = await pumpAhead(
        tester,
        fresh: typed,
        hub: (hub) =>
            hub.refusePricesKept = (422, {'error': 'bad_name', 'message': 'Use a name of 40 letters at the most.'}),
      );
      await pickDay(tester, 15);
      await typeName(tester, eveName);
      await pressKeep(tester);
      expect(find.text('Not kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'Use a name of 40 letters at the most.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesKept, isEmpty);
      expect(field(tester, 'prices-ahead-name').controller!.text, eveName);
      expect(field(tester, 'prices-ahead-name').enabled, isTrue);
      expect(enabled(tester, 'prices-ahead-keep'), isTrue, reason: 'the day is still picked');
      expect(keptTimes, 0);
    });

    testWidgets('a hub from before names keeps them without one, and a box says so', (tester) async {
      final t = await pumpAhead(tester, fresh: typed, hub: (hub) => hub.pricesNoName = true);
      await pickDay(tester, 15);
      await typeName(tester, eveName);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['name'], eveName, reason: 'it was asked for');
      expect(key('prices-ahead-refused'), findsOneWidget);
      expect(find.text('No name was kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), noNameKeptWords);
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were kept as asked');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // they are kept all the same, as the hub lists them
      expect(heading(tester, 101), 'Starts Tuesday, December 15');
      expect(keptTimes, 1);
    });

    testWidgets('such a hub that keeps a last day says only that the name was not kept', (tester) async {
      await pumpStretch(tester, hub: (hub) => hub.pricesNoName = true);
      await typeName(tester, eveName);
      await pressKeep(tester);
      expect(find.text('No name was kept'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), noNameKeptWords);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 101), 'Starts Tuesday, December 15');
      expect(
        said(tester, 'prices-ahead-set-ends:101'),
        'Last day Sunday, December 20: after it the prices from before come back',
      );
    });

    testWidgets('one that kept neither the last day nor the name says both in one box', (tester) async {
      await pumpStretch(
        tester,
        hub: (hub) => hub
          ..pricesNoLast = true
          ..pricesNoName = true,
      );
      await typeName(tester, eveName);
      await pressKeep(tester);
      expect(find.text('No last day was kept'), findsOneWidget);
      expect(find.text('No name was kept'), findsNothing, reason: 'one box, not two');
      expect(
        said(tester, 'prices-ahead-refused-words'),
        '${keptNoLastSaid(3, 'Tuesday, December 15')} The name was not kept either.',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(key('prices-ahead-refused'), findsNothing);
      expect(heading(tester, 101), 'Starts Tuesday, December 15');
    });

    testWidgets('a hub from before names says nothing of one where none was typed', (tester) async {
      final t = await pumpAhead(tester, fresh: typed, hub: (hub) => hub.pricesNoName = true);
      await pickDay(tester, 15);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single.containsKey('name'), isFalse);
      expect(key('prices-ahead-refused'), findsNothing);
      expect(find.text(keptSaid(3, 'Tuesday, December 15')), findsOneWidget);
    });
  });

  group('a name, in the list of what waits', () {
    testWidgets('prices with a name say it before their day, and the prices that come back too', (tester) async {
      await pumpAhead(tester, waiting: [named(eve()), named(eveBack())]);
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
      expect(heading(tester, 8), "New Year's Eve · Prices come back Saturday, January 2, 2027");
    });

    testWidgets('a set with no name is headed as it was, and one whose name fits the line of its day is as tall', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [eve()]);
      expect(said(tester, 'prices-ahead-set-when:7'), 'Starts Thursday, December 31');
      expect(key('prices-ahead-set-called:7'), findsNothing);
      final plain = tester.getRect(key('prices-ahead-set-row:7'));
      await tester.pumpWidget(const SizedBox()); // (another screen, which reads its own list)
      await pumpAhead(tester, waiting: [named(eve(), 'NYE')]);
      expect(said(tester, 'prices-ahead-set-when:7'), 'NYE · Starts Thursday, December 31', reason: 'one line');
      expect(key('prices-ahead-set-called:7'), findsNothing);
      expect(tester.getRect(key('prices-ahead-set-row:7')), plain);
    });

    for (final (size, scale) in const [(Size(390, 844), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('where name and day do not fit one line the name stands over the day, which is not broken '
          'in two: a screen of ${size.width.toInt()} at type $scale', (tester) async {
        // the day as a set with no name says it there, to hold the named one against
        await pumpAhead(tester, waiting: [nextWeek()], size: size, scale: scale);
        await bring(tester, 'prices-ahead-set-when:5');
        final plain = tester.getRect(key('prices-ahead-set-when:5'));
        await tester.pumpWidget(const SizedBox());
        await pumpAhead(tester, waiting: [named(nextWeek(), 'Tsingtao week')], size: size, scale: scale);
        await bring(tester, 'prices-ahead-set-when:5');
        expect(said(tester, 'prices-ahead-set-called:5'), 'Tsingtao week');
        expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18');
        final name = tester.getRect(key('prices-ahead-set-called:5'));
        final day = tester.getRect(key('prices-ahead-set-when:5'));
        expect(name.bottom, day.top, reason: 'the name over the day');
        expect(name.left, day.left);
        expect(day.size, plain.size, reason: 'the day is said as a set with no name says it');
        expect(name.right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('whether the two fit is reckoned in the heading\'s own type, at the size the device is set to', (
      tester,
    ) async {
      // (the list is 640 across here, its heading 580: a letter of the test's type is as wide as it is tall,
      // 16 in a heading and 14 in the words under it)
      await pumpAhead(tester, waiting: [named(eve(), 'NYE menu')]); // 39 letters with the day: 624
      expect(said(tester, 'prices-ahead-set-called:7'), 'NYE menu', reason: 'too long by three letters');
      expect(said(tester, 'prices-ahead-set-when:7'), 'Starts Thursday, December 31');
      await tester.pumpWidget(const SizedBox());
      await pumpAhead(tester, waiting: [named(eve(), 'NYE')]); // 34 letters: 544
      expect(key('prices-ahead-set-called:7'), findsNothing, reason: 'it fits');
      await tester.pumpWidget(const SizedBox());
      await pumpAhead(tester, waiting: [named(eve(), 'NYE')], scale: 1.3); // the same letters, each 20.8
      expect(said(tester, 'prices-ahead-set-called:7'), 'NYE', reason: 'at larger type it fits no more');
      expect(said(tester, 'prices-ahead-set-when:7'), 'Starts Thursday, December 31');
      final day = tester.getRect(key('prices-ahead-set-when:7'));
      final called = tester.getRect(key('prices-ahead-set-called:7'));
      expect(called.bottom, day.top);
      expect(day.height, called.height, reason: 'the day on one line, as the three letters over it are');
    });

    testWidgets('a set with no name is headed with its days alone, also where they take two lines', (tester) async {
      // (a small phone at large type: "Starts Friday, December 18" does not fit one line there)
      await pumpAhead(tester, waiting: [nextWeek()], size: const Size(320, 568), scale: 1.3);
      await bring(tester, 'prices-ahead-set-when:5');
      expect(said(tester, 'prices-ahead-set-when:5'), 'Starts Friday, December 18');
      await tester.pumpWidget(const SizedBox());
      await pumpAhead(tester, waiting: [named(nextWeek(), 'T')], size: const Size(320, 568), scale: 1.3);
      await bring(tester, 'prices-ahead-set-when:5');
      final line = tester.getRect(key('prices-ahead-set-called:5')).height; // (one letter: one line)
      await tester.pumpWidget(const SizedBox());
      await pumpAhead(tester, waiting: [nextWeek()], size: const Size(320, 568), scale: 1.3);
      await bring(tester, 'prices-ahead-set-when:5');
      expect(tester.getRect(key('prices-ahead-set-when:5')).height, greaterThan(line), reason: 'the day takes two');
      expect(key('prices-ahead-set-called:5'), findsNothing, reason: 'no line for a name it has not');
      expect(find.text(''), findsNothing);
    });

    testWidgets('a stretch whose days are over says its name the same way: on the line where it fits, over it '
        'where it does not', (tester) async {
      await pumpRan(tester, ran: [named(halloween(), 'BOO'), named(thanksgiving(), 'Thanksgiving')]);
      expect(said(tester, 'prices-ran-when:14'), 'BOO · Ran Saturday, October 31');
      expect(key('prices-ran-called:14'), findsNothing);
      expect(said(tester, 'prices-ran-called:21'), 'Thanksgiving');
      expect(said(tester, 'prices-ran-when:21'), 'Ran Thursday, November 26 to Friday, November 27');
      expect(tester.getRect(key('prices-ran-called:21')).bottom, tester.getRect(key('prices-ran-when:21')).top);
    });

    testWidgets('"Name" stands between "Last day" and "Take back", and the prices that come back have it too', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      // where a button stands as the row of buttons is read: the line it is on, then how far in
      bool before(String one, String other) {
        final a = tester.getRect(key(one)), b = tester.getRect(key(other));
        return a.top < b.top || (a.top == b.top && a.left < b.left);
      }

      expect(before('prices-ahead-last:7', 'prices-ahead-name:7'), isTrue);
      expect(before('prices-ahead-name:7', 'prices-ahead-back:7'), isTrue);
      expect(
        tester.widget<Text>(find.descendant(of: key('prices-ahead-name:7'), matching: find.bySubtype<Text>())).data,
        'Name',
      );
      expect(enabled(tester, 'prices-ahead-name:7'), isTrue);
      await press(tester, 'prices-ahead-set-row:8');
      await bring(tester, 'prices-ahead-back:8');
      expect(key('prices-ahead-last:8'), findsNothing);
      expect(before('prices-ahead-move:8', 'prices-ahead-name:8'), isTrue);
      expect(before('prices-ahead-name:8', 'prices-ahead-back:8'), isTrue);
    });

    for (final (size, scale) in const [(Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('the longest name runs off no screen of ${size.width.toInt()} at type $scale', (tester) async {
        const long = 'The Winchester Winter Lantern Festival D';
        await pumpAhead(tester, waiting: [named(eve(), long)], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        await bring(tester, 'prices-ahead-set-when:7');
        expect(heading(tester, 7), 'The Winchester Winter Lantern Festival D · Starts Thursday, December 31');
        for (final line in ['prices-ahead-set-called:7', 'prices-ahead-set-when:7']) {
          expect(tester.getRect(key(line)).left, greaterThanOrEqualTo(0), reason: line);
          expect(tester.getRect(key(line)).right, lessThanOrEqualTo(size.width), reason: line);
        }
        await bring(tester, 'prices-ahead-name:7');
        final button = tester.getRect(key('prices-ahead-name:7'));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the name of a set that waits', () {
    testWidgets('the box says what a name is; with no name it is empty, and neither button does anything yet', (
      tester,
    ) async {
      await pumpAhead(tester, waiting: [nextWeek()]);
      await openName(tester, 5);
      expect(find.text('Name these prices'), findsOneWidget);
      expect(
        said(tester, 'prices-name-says'),
        'The name is said beside the days wherever these prices are listed, and on their paper. It changes no '
        'price and no day.',
      );
      expect(field(tester, 'prices-name-field').controller!.text, '');
      expect(enabled(tester, 'prices-name-none'), isFalse, reason: 'there is no name to take away');
      expect(enabled(tester, 'prices-name-save'), isFalse);
      // only blanks are no name, as the set has none
      await typeIn(tester, '   ');
      expect(enabled(tester, 'prices-name-save'), isFalse);
      await typeIn(tester, 'Tsingtao week');
      expect(enabled(tester, 'prices-name-save'), isTrue);
      await typeIn(tester, '');
      expect(enabled(tester, 'prices-name-save'), isFalse);
    });

    testWidgets('of prices with a last day, and of the prices that come back, it says the name is shared', (
      tester,
    ) async {
      const shared =
          'The name is said beside the days wherever these prices are listed, and on their paper. It changes no '
          'price and no day. Prices that come back after a last day share the name of the prices they end.';
      await pumpAhead(tester, waiting: [eve(), eveBack()]);
      await openName(tester, 7);
      expect(said(tester, 'prices-name-says'), shared);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await press(tester, 'prices-ahead-set-row:8');
      await openName(tester, 8);
      expect(said(tester, 'prices-name-says'), shared);
    });

    testWidgets('named: the hub is asked for the name alone, the set says it, and no price or day is another', (
      tester,
    ) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      final before = rows(tester);
      await name(tester, 7, "  New   Year's Eve ");
      expect(namings(t.hub), [
        [
          7,
          {'name': eveName},
        ],
      ]);
      expect(t.hub.pricesNamedAuths, ['Bearer tok-admin']);
      expect(t.hub.pricesChanged, isEmpty);
      expect(key('prices-name-box'), findsNothing);
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      expect(said(tester, 'prices-ahead-set-ends:7'), eveLast);
      expect(rows(tester), before);
      expect(find.text("These prices are now called New Year's Eve."), findsOneWidget);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('what the set and the screen say afterwards is the name the hub kept, not the one typed', (
      tester,
    ) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricesNameAs = 'Tsingtao Week');
      await name(tester, 5, 'tsingtao week');
      expect(t.hub.pricesNamed.single.$2, {'name': 'tsingtao week'}, reason: 'it was asked for');
      expect(heading(tester, 5), 'Tsingtao Week · Starts Friday, December 18');
      expect(find.text('These prices are now called Tsingtao Week.'), findsOneWidget);
    });

    testWidgets('the box opens with the keyboard in it and the name it has picked whole, to type over', (tester) async {
      await pumpAhead(tester, waiting: [named(eve())]);
      await openName(tester, 7);
      final box = field(tester, 'prices-name-field');
      final typing = tester.widget<EditableText>(
        find.descendant(of: key('prices-name-field'), matching: find.byType(EditableText)),
      );
      expect(typing.focusNode.hasFocus, isTrue, reason: 'nothing is pressed first to type');
      expect(box.controller!.text, eveName);
      expect(box.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: eveName.length));
    });

    testWidgets('named another way: the name it has stands in the box to type over', (tester) async {
      final t = await pumpAhead(tester, waiting: [named(eve())]);
      await openName(tester, 7);
      expect(field(tester, 'prices-name-field').controller!.text, eveName);
      expect(enabled(tester, 'prices-name-none'), isTrue);
      expect(enabled(tester, 'prices-name-save'), isFalse, reason: 'it is the name it has');
      // the same name with room around it is the same name
      await typeIn(tester, " New  Year's Eve ");
      expect(enabled(tester, 'prices-name-save'), isFalse);
      await typeIn(tester, 'Countdown menu');
      await pressOver(tester, 'prices-name-save');
      expect(namings(t.hub), [
        [
          7,
          {'name': 'Countdown menu'},
        ],
      ]);
      expect(heading(tester, 7), 'Countdown menu · Starts Thursday, December 31');
      expect(find.text('These prices are now called Countdown menu.'), findsOneWidget);
    });

    testWidgets('"No name" takes it away: the hub is told none, and the set is headed as with none', (tester) async {
      final t = await pumpAhead(tester, waiting: [named(eve())]);
      await openName(tester, 7);
      await pressOver(tester, 'prices-name-none');
      expect(namings(t.hub), [
        [
          7,
          {'name': null},
        ],
      ]);
      expect(heading(tester, 7), 'Starts Thursday, December 31');
      expect(find.text('These prices have no name now.'), findsOneWidget);
    });

    testWidgets('a name typed away and saved is none too', (tester) async {
      final t = await pumpAhead(tester, waiting: [named(eve())]);
      await name(tester, 7, '  ');
      expect(namings(t.hub), [
        [
          7,
          {'name': null},
        ],
      ]);
      expect(heading(tester, 7), 'Starts Thursday, December 31');
      expect(find.text('These prices have no name now.'), findsOneWidget);
    });

    testWidgets('Cancel, or Enter on the name as it is, asks the hub for nothing', (tester) async {
      final t = await pumpAhead(tester, waiting: [named(eve())]);
      await openName(tester, 7);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(key('prices-name-box'), findsOneWidget, reason: 'there is nothing to save');
      await typeIn(tester, 'Countdown menu');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(key('prices-name-box'), findsNothing);
      expect(t.hub.pricesNamed, isEmpty);
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      expect(key('prices-ahead-said'), findsNothing);
      // opened again, the box starts over from the name the set has
      await openName(tester, 7);
      expect(field(tester, 'prices-name-field').controller!.text, eveName);
    });

    testWidgets('Enter on the keyboard saves as the button does', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await openName(tester, 5);
      await typeIn(tester, 'Tsingtao week');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(namings(t.hub), [
        [
          5,
          {'name': 'Tsingtao week'},
        ],
      ]);
      expect(heading(tester, 5), 'Tsingtao week · Starts Friday, December 18');
    });

    testWidgets('the box takes 40 letters and no more', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await name(tester, 5, 'The Winchester Winter Lantern Festival Dinner for Two');
      expect(t.hub.pricesNamed.single.$2, {'name': 'The Winchester Winter Lantern Festival D'});
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('while the hub is asked the wheel turns on the button, and nothing on the screen moves', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [eve()], hub: (hub) => hub.pricesNameHeld = held);
      const names = [
        'prices-ahead-set-row:7',
        'prices-ahead-print:7',
        'prices-ahead-move:7',
        'prices-ahead-last:7',
        'prices-ahead-name:7',
        'prices-ahead-back:7',
        'prices-ahead-line:7:1',
      ];
      List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
      final before = where();
      await openName(tester, 7);
      await typeIn(tester, 'NYE'); // (a name that fits the line: one too long for it takes a second line)
      await tester.tap(key('prices-name-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // (the box is gone; the wheel never settles)
      expect(turning(tester, 'prices-ahead-name:7'), isTrue);
      for (final other in ['prices-ahead-move:7', 'prices-ahead-last:7', 'prices-ahead-back:7']) {
        expect(turning(tester, other), isFalse, reason: other);
      }
      for (final off in ['prices-ahead-move:7', 'prices-ahead-last:7', 'prices-ahead-name:7', 'prices-ahead-back:7']) {
        expect(enabled(tester, off), isFalse, reason: off);
      }
      expect(enabled(tester, 'prices-ahead-print:7'), isTrue);
      expect(tester.widget<InkWell>(key('prices-ahead-line:7:1')).onTap, isNull);
      expect(heading(tester, 7), 'Starts Thursday, December 31', reason: 'until the hub answers');
      expect(where(), before);
      t.hub.pricesNameHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(heading(tester, 7), 'NYE · Starts Thursday, December 31');
      expect(where(), before, reason: 'a set that was named is the same set under another heading');
      for (final on in ['prices-ahead-move:7', 'prices-ahead-last:7', 'prices-ahead-name:7', 'prices-ahead-back:7']) {
        expect(enabled(tester, on), isTrue, reason: on);
      }
      expect(turning(tester, 'prices-ahead-name:7'), isFalse);
    });

    testWidgets('a read of the list that was out while it was named does not put the list back', (tester) async {
      final t = await pumpAhead(tester, waiting: [eve()]);
      await openName(tester, 7);
      await typeIn(tester, 'NYE');
      // a read of the list is out, and the hub is slow to answer it (the button lies under the box: it is
      // pressed as it would have been just before the box came up)
      final held = t.hub.pricesAheadHeld = Completer<void>();
      tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed!();
      await tester.pump();
      final asked = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-name-save');
      expect(namings(t.hub), hasLength(1));
      expect(t.hub.pricesAheadAsks, asked, reason: 'the read is still out');
      expect(heading(tester, 7), 'NYE · Starts Thursday, December 31');
      // the answer to the read says what was true when it was asked for: the set had no name
      t.hub
        ..pricesAhead = [eve()]
        ..pricesAheadHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(heading(tester, 7), 'NYE · Starts Thursday, December 31', reason: 'the name given since is what is true');
      expect(tester.widget<IconButton>(key('prices-ahead-refresh')).onPressed, isNotNull);
    });

    testWidgets('while it is being taken back, the button is off', (tester) async {
      final held = Completer<void>();
      final t = await pumpAhead(tester, waiting: [eve()], hub: (hub) => hub.pricesBackHeld = held);
      await press(tester, 'prices-ahead-back:7');
      await tester.tap(key('prices-ahead-back-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(enabled(tester, 'prices-ahead-name:7'), isFalse);
      t.hub.pricesBackHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(t.hub.pricesTakenBack, [7]);
    });

    testWidgets('what the hub refuses is said in its words, and the set is as it was', (tester) async {
      await pumpAhead(
        tester,
        waiting: [named(eve())],
        hub: (hub) =>
            hub.refusePricesName = (422, {'error': 'bad_name', 'message': 'Use a name of 40 letters at the most.'}),
      );
      await name(tester, 7, 'Countdown menu');
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'Use a name of 40 letters at the most.');
      expect(key('prices-ahead-said'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      expect(enabled(tester, 'prices-ahead-name:7'), isTrue);
    });

    testWidgets('a set that somebody took back meanwhile is said so, and the list is read again', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()]);
      await openName(tester, 5);
      await typeIn(tester, 'Tsingtao week');
      t.hub.pricesAhead = []; // taken back at the office
      final asks = t.hub.pricesAheadAsks;
      await pressOver(tester, 'prices-name-save');
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'Those prices are not kept here.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(t.hub.pricesAheadAsks, asks + 1);
      expect(key('prices-ahead-set:5'), findsNothing);
    });

    testWidgets('a hub from before names is said to need an update, and the set is as it was', (tester) async {
      final t = await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricesNoName = true);
      final asks = t.hub.pricesAheadAsks;
      await name(tester, 5, 'Tsingtao week');
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'This hub cannot name prices yet. Update the hub.');
      expect(key('prices-ahead-said'), findsNothing, reason: 'nothing says they were named');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 5), 'Starts Friday, December 18');
      expect(t.hub.pricesAheadAsks, asks, reason: 'the set is still there: nothing is read again for it');
    });

    testWidgets('a hub from before names that answers the call is not for it (405) is said the same', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.refusePricesName = (405, {}));
      await name(tester, 5, 'Tsingtao week');
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'This hub cannot name prices yet. Update the hub.');
    });

    testWidgets('a hub that does not answer is said so', (tester) async {
      await pumpAhead(tester, waiting: [nextWeek()], hub: (hub) => hub.pricesNameDown = true);
      await name(tester, 5, 'Tsingtao week');
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'The hub is not answering: the name was not changed.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 5), 'Starts Friday, December 18');
    });

    testWidgets('where the hour is over the PIN is asked for once, and the same goes with the new session', (
      tester,
    ) async {
      var session = 'tok-admin';
      var asked = 0;
      final t = await pumpAhead(
        tester,
        waiting: [eve()],
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async {
          asked++;
          session = 'tok-admin';
          return true;
        },
      );
      session = 'tok-old'; // the hour of the session the editor has is over
      await name(tester, 7, eveName);
      expect(asked, 1);
      expect(t.hub.pricesNamedAuths, ['Bearer tok-old', 'Bearer tok-admin']);
      expect(namings(t.hub), [
        [
          7,
          {'name': eveName},
        ],
      ]);
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
    });

    testWidgets('with no PIN given then, the hour is said to be over and nothing is named', (tester) async {
      var session = 'tok-admin';
      final t = await pumpAhead(
        tester,
        waiting: [eve()],
        token: () => session,
        hub: (hub) => hub.expiredTokens.add('tok-old'),
        signIn: () async => false,
      );
      session = 'tok-old';
      await name(tester, 7, eveName);
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), pricesAheadHourOver);
      expect(t.hub.pricesNamed, isEmpty);
    });
  });

  group('the name of prices whose days are over', () {
    testWidgets('a stretch that ran says its name before its days', (tester) async {
      await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving'), halloween()]);
      expect(heading(tester, 21, ran: true), 'Thanksgiving · Ran Thursday, November 26 to Friday, November 27');
      expect(heading(tester, 14, ran: true), 'Ran Saturday, October 31');
    });

    testWidgets('open, it has "Name" beside "Keep again"; one of which no price is left can be named still', (
      tester,
    ) async {
      await pumpRan(tester);
      await press(tester, 'prices-ran-row:21');
      final again = tester.getRect(key('prices-ran-again:21')), name = tester.getRect(key('prices-ran-name:21'));
      expect(name.top, again.top, reason: 'one row of buttons');
      expect(name.left, greaterThan(again.right));
      expect(
        tester.widget<Text>(find.descendant(of: key('prices-ran-name:21'), matching: find.bySubtype<Text>())).data,
        'Name',
      );
      await press(tester, 'prices-ran-row:2');
      expect(enabled(tester, 'prices-ran-again:2'), isFalse);
      expect(enabled(tester, 'prices-ran-name:2'), isTrue);
    });

    testWidgets('named: the hub is asked, and the stretch says the name', (tester) async {
      final t = await pumpRan(tester);
      final before = rows(tester);
      await name(tester, 21, 'Thanksgiving', ran: true);
      expect(namings(t.hub), [
        [
          21,
          {'name': 'Thanksgiving'},
        ],
      ]);
      expect(t.hub.pricesKept, isEmpty, reason: 'naming keeps nothing again');
      expect(heading(tester, 21, ran: true), 'Thanksgiving · Ran Thursday, November 26 to Friday, November 27');
      expect(find.text('These prices are now called Thanksgiving.'), findsOneWidget);
      expect(rows(tester).take(before.length), before);
    });

    testWidgets('its box says nothing of a shared name: nothing comes back after days that are over', (tester) async {
      await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving')]);
      await openName(tester, 21, ran: true);
      expect(field(tester, 'prices-name-field').controller!.text, 'Thanksgiving');
      expect(said(tester, 'prices-name-says'), contains('It changes no price and no day.'));
    });

    testWidgets('while the hub is asked the wheel turns on "Name" alone, and nothing moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpRan(tester, hub: (hub) => hub.pricesNameHeld = held);
      await press(tester, 'prices-ran-row:14');
      await bring(tester, 'prices-ran-name:14'); // (pressing it brings it up first: no move of the screen's own)
      const names = ['prices-ran-row:14', 'prices-ran-again:14', 'prices-ran-name:14'];
      List<Rect> where() => [for (final name in names) tester.getRect(key(name))];
      final before = where();
      await press(tester, 'prices-ran-name:14');
      await typeIn(tester, 'BOO'); // (a name that fits the line of the days: one that does not takes its own)
      await tester.tap(key('prices-name-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(turning(tester, 'prices-ran-name:14'), isTrue);
      expect(turning(tester, 'prices-ran-again:14'), isFalse);
      expect(enabled(tester, 'prices-ran-name:14'), isFalse);
      expect(enabled(tester, 'prices-ran-again:14'), isFalse, reason: 'not kept again under a name that is changing');
      expect(where(), before);
      t.hub.pricesNameHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-ran-when:14'), 'BOO · Ran Saturday, October 31');
      expect(where(), before, reason: 'a stretch that was named is the same row under another heading');
      expect(enabled(tester, 'prices-ran-name:14'), isTrue);
      expect(enabled(tester, 'prices-ran-again:14'), isTrue);
    });

    testWidgets('the wheel turns under the stretch that is named and under no other, which can be named meanwhile', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpRan(tester, hub: (hub) => hub.pricesNameHeld = held);
      await press(tester, 'prices-ran-row:21');
      await press(tester, 'prices-ran-row:14');
      await press(tester, 'prices-ran-name:14');
      await typeIn(tester, 'BOO');
      await tester.tap(key('prices-name-save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(turning(tester, 'prices-ran-name:14'), isTrue);
      expect(enabled(tester, 'prices-ran-name:14'), isFalse);
      expect(turning(tester, 'prices-ran-name:21'), isFalse);
      expect(enabled(tester, 'prices-ran-name:21'), isTrue);
      expect(enabled(tester, 'prices-ran-again:21'), isTrue);
      t.hub.pricesNameHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(turning(tester, 'prices-ran-name:14'), isFalse);
    });

    testWidgets('while prices are being kept again no stretch is named: "Name" is off until the hub answers', (
      tester,
    ) async {
      final held = Completer<void>();
      final t = await pumpRan(tester);
      await press(tester, 'prices-ran-row:14');
      await openBox(tester);
      await pickFirst(tester, 24);
      t.hub.pricesKeptHeld = held;
      await tester.tap(key('prices-ran-keep'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500)); // (the box is gone)
      for (final id in [21, 14]) {
        expect(enabled(tester, 'prices-ran-name:$id'), isFalse, reason: '$id');
        expect(turning(tester, 'prices-ran-name:$id'), isFalse, reason: '$id');
      }
      t.hub.pricesKeptHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      await bring(tester, 'prices-ran-name:21');
      expect(enabled(tester, 'prices-ran-name:21'), isTrue);
    });

    testWidgets('a hub from before names is said to need an update', (tester) async {
      await pumpRan(tester, hub: (hub) => hub.pricesNoName = true);
      await name(tester, 21, 'Thanksgiving', ran: true);
      expect(find.text('Not named'), findsOneWidget);
      expect(said(tester, 'prices-ahead-refused-words'), 'This hub cannot name prices yet. Update the hub.');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 21, ran: true), 'Ran Thursday, November 26 to Friday, November 27');
    });
  });

  group('a name, kept again', () {
    testWidgets('the box of the days opens with the name of the stretch, and it goes with the days', (tester) async {
      final t = await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving')]);
      await openBox(tester);
      final box = field(tester, 'prices-ran-name');
      expect(box.controller!.text, 'Thanksgiving');
      expect(box.decoration!.labelText, 'Name (optional)');
      await pickFirst(tester, 24);
      await pressIn(tester, 'prices-ran-keep');
      final sent = t.hub.pricesKept.single;
      expect((sent['name'], sent['day'], sent['revision']), ('Thanksgiving', '2026-12-24', 12));
      expect(heading(tester, 101), 'Thanksgiving · Starts Thursday, December 24');
      expect(
        heading(tester, 21, ran: true),
        'Thanksgiving · Ran Thursday, November 26 to Friday, November 27',
        reason: 'what ran is as it was',
      );
    });

    testWidgets('the name can be typed over there: what is kept again is called that, the stretch as before', (
      tester,
    ) async {
      final t = await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving')]);
      await openBox(tester);
      await pickFirst(tester, 24);
      await typeName(tester, ' Christmas   Eve ', box: 'prices-ran-name');
      await pressIn(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single['name'], 'Christmas Eve');
      expect(t.hub.pricesNamed, isEmpty, reason: 'the stretch that ran is not named over');
      expect(heading(tester, 101), 'Christmas Eve · Starts Thursday, December 24');
      expect(heading(tester, 21, ran: true), 'Thanksgiving · Ran Thursday, November 26 to Friday, November 27');
    });

    testWidgets('typed away, they are kept again with none', (tester) async {
      final t = await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving')]);
      await openBox(tester);
      await pickFirst(tester, 24);
      await typeName(tester, '', box: 'prices-ran-name');
      await pressIn(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single.containsKey('name'), isFalse);
      expect(heading(tester, 101), 'Starts Thursday, December 24');
    });

    testWidgets('of a stretch with no name the box is empty, and none is sent', (tester) async {
      final t = await pumpRan(tester);
      await openBox(tester);
      expect(field(tester, 'prices-ran-name').controller!.text, '');
      await pickFirst(tester, 24);
      await pressIn(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single.containsKey('name'), isFalse);
      expect(key('prices-ahead-refused'), findsNothing);
    });

    testWidgets('opened again, the box starts over from the name of the stretch', (tester) async {
      await pumpRan(tester, ran: [named(thanksgiving(), 'Thanksgiving')]);
      await openBox(tester);
      await typeName(tester, 'Christmas Eve', box: 'prices-ran-name');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await press(tester, 'prices-ran-again:21');
      expect(field(tester, 'prices-ran-name').controller!.text, 'Thanksgiving');
    });

    testWidgets('a hub from before names keeps them again without one, and a box says so', (tester) async {
      final t = await pumpRan(tester, hub: (hub) => hub.pricesNoName = true);
      await openBox(tester);
      await pickFirst(tester, 24);
      await typeName(tester, 'Christmas Eve', box: 'prices-ran-name');
      await pressIn(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single['name'], 'Christmas Eve', reason: 'it was asked for');
      expect(find.text('No name was kept'), findsOneWidget);
      expect(
        said(tester, 'prices-ahead-refused-words'),
        '3 new prices wait for Thursday, December 24, without the name: this hub cannot name prices yet. Update '
        'the hub, then name them here.',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(heading(tester, 101), 'Starts Thursday, December 24');
    });
  });

  group('a name given at another terminal', () {
    Future<(Hub, LiveHub, PosApi)> liveList(
      WidgetTester tester,
      List<Map<String, dynamic>> waiting, {
      List<Map<String, dynamic>>? ran,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()
        ..pricesAhead = waiting
        ..pricesRan = ran;
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      await terminal(tester);
      tester.view.physicalSize = const Size(800, 1000);
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PricesAheadScreen(api: api, token: () => 'tok-admin', now: now),
        ),
      );
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      return (hub, live, api);
    }

    Future<void> told(WidgetTester tester, LiveHub live) async {
      live.changed(topics: ['prices_ahead']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    Future<void> finish(WidgetTester tester, LiveHub live, PosApi api) async {
      await tester.pumpWidget(const SizedBox());
      live.close();
      api.dispose();
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('prices-ahead-news')).isLabelVisible;

    testWidgets('is a mark on Read again: the set says it only when that is pressed', (tester) async {
      final (hub, live, api) = await liveList(tester, [eve()]);
      const names = ['prices-ahead-set-row:7', 'prices-ahead-acts:7'];
      final before = [for (final name in names) tester.getRect(key(name))];
      hub.pricesAhead = [named(eve())]; // named at the office: the same set, the same prices
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(heading(tester, 7), 'Starts Thursday, December 31', reason: 'the list is as it was');
      expect([for (final name in names) tester.getRect(key(name))], before);
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(heading(tester, 7), "New Year's Eve · Starts Thursday, December 31");
      // named another way there, and then left with none
      for (final (now, says) in [
        (named(eve(), 'Countdown menu'), 'Countdown menu · Starts Thursday, December 31'),
        (eve(), 'Starts Thursday, December 31'),
      ]) {
        hub.pricesAhead = [now];
        await told(tester, live);
        expect(marked(tester), isTrue);
        await tester.tap(key('prices-ahead-refresh'));
        await tester.pumpAndSettle();
        expect(heading(tester, 7), says);
      }
      // the same list said again marks nothing
      await told(tester, live);
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });

    testWidgets('a stretch that ran, named there, is a mark too', (tester) async {
      final (hub, live, api) = await liveList(tester, [], ran: [thanksgiving(), lastEve()]);
      hub.pricesRan = [named(thanksgiving(), 'Thanksgiving'), lastEve()];
      await told(tester, live);
      expect(marked(tester), isTrue);
      expect(heading(tester, 21, ran: true), 'Ran Thursday, November 26 to Friday, November 27');
      await tester.tap(key('prices-ahead-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(heading(tester, 21, ran: true), 'Thanksgiving · Ran Thursday, November 26 to Friday, November 27');
      await finish(tester, live, api);
    });

    testWidgets('a name given here is told to this screen too, and marks nothing', (tester) async {
      final (hub, live, api) = await liveList(tester, [nextWeek()]);
      await name(tester, 5, 'Tsingtao week');
      final asks = hub.pricesAheadAsks;
      await told(tester, live);
      expect(hub.pricesAheadAsks, asks + 1, reason: 'it looked');
      expect(marked(tester), isFalse);
      await finish(tester, live, api);
    });
  });

  group('the prices that changed', () {
    testWidgets('say the name of prices that started under one, and of the save that ended them', (tester) async {
      final t = await terminal(tester);
      t.hub.priceChanges = [
        {
          ...saved(22, '2026-12-08T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '7.25', '6.50')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': '2026-12-05',
          'ahead_name': 'Tasting week',
        },
        {
          ...saved(21, '2026-12-05T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '7.25')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': null,
          'ahead_name': 'Tasting week',
        },
        {
          ...saved(20, '2026-12-03T04:00:10', sizes: [size('Drinks', 'Tsingtao', null, '6.25', '6.50')]),
          'ahead': '2026-12-01T19:00:00',
          'ahead_back_from': null,
          'ahead_name': null,
        },
      ];
      tester.view.physicalSize = const Size(800, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: () => DateTime(2026, 12, 8, 14)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        said(tester, 'price-save-says:22'),
        'Tasting week · Back after the prices that started on Dec 5: kept by Mike on Dec 1 · 1 price went down',
      );
      expect(said(tester, 'price-save-says:21'), 'Tasting week · Kept for this day by Mike on Dec 1 · 1 price went up');
      expect(said(tester, 'price-save-says:20'), 'Kept for this day by Mike on Dec 1 · 1 price went up');
    });
  });

  group('the box that names a set, on every screen', () {
    for (final (size, scale) in const [(Size(800, 1000), 1.0), (Size(360, 740), 1.3), (Size(320, 568), 1.0)]) {
      testWidgets('nothing in it moves while a name is typed, and nothing runs off a screen of '
          '${size.width.toInt()} at type $scale', (tester) async {
        await pumpAhead(tester, waiting: [named(eve())], size: size, scale: scale);
        await openName(tester, 7);
        expect(tester.takeException(), isNull);
        // What the box holds, each thing by where it stands under its words: on a small phone the words and
        // the name scroll inside the box, which itself and its three buttons stay where they are.
        double near(double one) => (one * 100).roundToDouble() / 100;
        List<Rect> where() {
          final from = tester.getTopLeft(key('prices-name-says'));
          return [
            tester.getRect(key('prices-name-box')),
            for (final name in ['prices-name-none', 'prices-name-save']) tester.getRect(key(name)),
            for (final name in ['prices-name-says', 'prices-name-field'])
              switch (tester.getRect(key(name)).shift(-from)) {
                final at => Rect.fromLTRB(near(at.left), near(at.top), near(at.right), near(at.bottom)),
              },
          ];
        }

        final before = where();
        for (final name in ['prices-name-box', 'prices-name-none', 'prices-name-save', 'prices-name-field']) {
          final at = tester.getRect(key(name));
          expect(at.left, greaterThanOrEqualTo(0), reason: name);
          expect(at.right, lessThanOrEqualTo(size.width), reason: name);
          expect(at.bottom, lessThanOrEqualTo(size.height), reason: name);
        }
        for (final text in ['', 'N', 'The Winchester Winter Lantern Festival D', eveName]) {
          await typeIn(tester, text);
          expect(where(), before, reason: '"$text"');
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
