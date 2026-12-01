import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'one_date_points_test.dart' show christmasEve, newYear, pickDay;
import 'spend_points_test.dart' show box, enabled, key, said, tapKey, type;
import 'yearly_date_points_test.dart' show everyEve, notOn, openingDay;

/// A name for a date on the bill (docs/points.md, "A name for a date"; from the Toast comparison): a date
/// that earns more can carry a name the owner types, such as "Our birthday", and the bill says it beside
/// the day. No name unless somebody types one. The hub keeps the name with the date (`name`, 30 characters
/// at the most, `date_name_most`), words the bill, and is told by a save that its dates say their names
/// (`names`); the app has a Name button on each date under Location › Points › Slow days that opens a box
/// on the row itself. These tests are about that button and its box, the words, what is saved, and a hub
/// from before it. The hub's today is Monday, November 16, 2026.

const theEve = {...christmasEve, 'name': 'Christmas Eve'};
const birthday = {'month': 11, 'day': 20, 'times': '2', 'name': 'Our birthday'};
const longest = 'Customer appreciation week end'; // 30 characters

Map<String, dynamic> named({
  List<Map<String, dynamic>> dates = const [],
  List<Map<String, dynamic>> yearly = const [],
  Map<String, dynamic> more = const {},
}) => {...Hub.pointsSpent, 'dates': dates, 'yearly': yearly, ...more};

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and is told nothing of it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeNames);
      expect((older.yearly, older.named), (true, false));
      expect(PointsRules.fromJson(Hub.pointsBeforeYearly).named, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).named, isFalse);
      final now = PointsRules.fromJson(Hub.pointsSpent);
      expect((now.named, now.dateNameMost), (true, 30));
      // a save says `names` only where somebody set it
      PointsChange change({bool? names}) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: false,
        alcohol: false,
        days: 365,
        names: names,
      );
      expect(change().toJson().keys, isNot(contains('names')));
      expect(change(names: true).toJson()['names'], isTrue);
    });

    test('no name until one is typed; typed, it is read as the hub keeps it and sent with its date', () {
      final plain = SlowDate.of(christmasEve)!;
      expect(plain.name, '');
      expect(plain.toJson(), christmasEve);
      final eve = SlowDate.of({...christmasEve, 'name': '  Christmas   Eve '})!;
      expect(eve.name, 'Christmas Eve');
      expect(eve.toJson(), theEve);
      // what is no text is no name
      expect(SlowDate.of({...christmasEve, 'name': 7})!.name, '');
      expect(SlowDate.of({...christmasEve, 'name': null})!.name, '');
      final every = YearlyDate.of(birthday)!;
      expect(every.name, 'Our birthday');
      expect(every.toJson(), birthday);
      expect(YearlyDate.of(everyEve)!.toJson(), everyEve);
      // the name goes with the date from one list to the other, and to the day it next falls on
      expect(YearlyDate.from(eve).toJson(), {...everyEve, 'name': 'Christmas Eve'});
      expect(every.dated(DateTime(2026, 11, 16)).toJson(), {
        'date': '2026-11-20',
        'times': '2',
        'name': 'Our birthday',
      });
    });

    test('the bill says the name beside the day, and so does the switch of the bill', () {
      final eve = SlowDate.of(theEve)!;
      expect(eve.billWords, 'Double points on Christmas Eve, Thu, Dec 24');
      expect(SlowDate.of(christmasEve)!.billWords, 'Double points on Thu, Dec 24');
      final hours = SlowDate.of({...newYear, 'name': 'New Year'})!;
      expect(hours.billWords, '1.5 times the points on New Year, Fri, Jan 1, 2 PM to 5 PM');
      expect(
        YearlyDate.of(birthday)!.dated(DateTime(2026, 11, 17)).billWords,
        'Double points on Our birthday, Fri, Nov 20',
      );
      expect(
        slowOnBillWords(on: true, slow: const [], dates: [eve], dated: true, earnsSaid: true),
        'Under what a check earns, the bill says "Double points on Christmas Eve, Thu, Dec 24". $notOn',
      );
    });

    test('a name is no part of what a date earns by: the row of Location says the date as it did', () {
      final eve = SlowDate.of(theEve)!, plain = SlowDate.of(christmasEve)!;
      expect(eve.said, isNot(plain.said));
      expect((eve.bare.said, eve.bare.name), (plain.said, ''));
      expect(identical(plain.bare, plain), isTrue);
      final every = YearlyDate.of(birthday)!;
      expect(every.bare.toJson(), {'month': 11, 'day': 20, 'times': '2'});
      expect((eve.words, every.words), ('double points on Thu, Dec 24', 'double points every Nov 20'));
      expect(
        PointsRules.fromJson(named(dates: [theEve], yearly: [birthday])).summary,
        PointsRules.fromJson(
          named(
            dates: [christmasEve],
            yearly: [
              {'month': 11, 'day': 20, 'times': '2'},
            ],
          ),
        ).summary,
      );
    });

    test('Location finds the button by what an owner would type', () {
      for (final typed in ['name', 'named', 'birthday', 'label']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('More points on one date'), reason: typed);
      }
    });
  });

  group('under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {Map<String, dynamic>? points}) async {
      final t = await terminal(tester);
      t.hub.points = points;
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'points');
      return t;
    }

    String rowWords(WidgetTester tester) => ((tester.widget<ListTile>(key('points')).subtitle!) as Text).data!;
    String under(WidgetTester tester) =>
        (tester.widget<SwitchListTile>(key('points-slow-on-bill')).subtitle! as Text).data!;
    String typedIn(WidgetTester tester, int i) => box(tester, 'points-date-name:$i').controller!.text;

    testWidgets('no date has a name until a manager types one, and it comes off again', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      expect(key('points-date-name-add:0'), findsNothing); // no date, no button
      await pickDay(tester, 'points-date-add', '12/24/2026');
      // a date added has no name, and no box: a button beside its day and its tick
      expect(find.descendant(of: key('points-date-name-add:0'), matching: find.text('Name')), findsOneWidget);
      expect(key('points-date-name:0'), findsNothing);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      // the hub is told the dates say their names, and this one says none
      expect(t.hub.pointsSaves.single['dates'], [christmasEve]);
      expect(t.hub.pointsSaves.single['names'], isTrue);
      expect(find.text('Points saved: double points on Thu, Dec 24, from today'), findsOneWidget);
      final versions = (t.hub.points!['earlier'] as List).length;

      // the button opens the box on the row itself, ready to be typed in; no window opens over the list
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-name-add:0');
      expect(key('points-date-name-add:0'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      final field = box(tester, 'points-date-name:0');
      expect(field.focusNode!.hasFocus, isTrue);
      // the example stands under the box, and not in it where it could be taken for a name already typed
      expect((field.decoration!.labelText, field.decoration!.hintText), ('Name on the bill', null));
      expect(field.decoration!.helperText, 'Such as Our birthday. The bill says it beside the day');
      // an open box with nothing in it is no name
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      final tall = tester.getSize(key('points-date-name:0'));
      await type(tester, 'points-date-name:0', 'Christmas Eve');
      expect(said(tester, 'points-date-words:0'), 'Christmas Eve · Thu, Dec 24: a \$20.00 check earns 40 points');
      // the words under the box stay while the name is typed, and the box with them is as tall as it was:
      // what stands under it does not jump up at the first letter (docs/nothing-shifts.md, "Under a box")
      expect(
        box(tester, 'points-date-name:0').decoration!.helperText,
        'Such as Our birthday. The bill says it beside the day',
      );
      expect(tester.getSize(key('points-date-name:0')), tall);
      // Enter in the box saves nothing: a badge reader presses nothing
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(t.hub.pointsSaves.length, 1);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsSaves.last['dates'], [theEve]);
      expect(t.hub.pointsSaves.last['names'], isTrue);
      // nobody earns otherwise for it: the save says what the name is for, and the row of Location is as it was
      expect(find.text('Points saved: a bill that names a date says its name'), findsOneWidget);
      expect(rowWords(tester), contains('· double points on Thu, Dec 24 ·'));
      expect(rowWords(tester), isNot(contains('Christmas Eve')));
      expect((t.hub.points!['earlier'] as List).length, versions);

      // opened again the box stands open with the name in it
      await tapKey(tester, 'points');
      expect(typedIn(tester, 0), 'Christmas Eve');
      expect(key('points-date-name-add:0'), findsNothing);
      expect(said(tester, 'points-date-words:0'), 'Christmas Eve · Thu, Dec 24: a \$20.00 check earns 40 points');
      // changed, it is the name as it now reads
      await type(tester, 'points-date-name:0', 'The night before');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['dates'], [
        {...christmasEve, 'name': 'The night before'},
      ]);
      expect(find.text('Points saved: a bill that names a date says its name'), findsOneWidget);

      // taken off behind the box's own button: the box closes and the Name button is back
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-name-remove:0');
      expect(key('points-date-name:0'), findsNothing);
      expect(key('points-date-name-add:0'), findsOneWidget);
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      // and the box opens empty the next time
      await tapKey(tester, 'points-date-name-add:0');
      expect(typedIn(tester, 0), '');
      await tapKey(tester, 'points-date-name-remove:0');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['dates'], [christmasEve]);
      expect(t.hub.pointsSaves.last['names'], isTrue);
      expect(find.text('Points saved: no date has a name'), findsOneWidget);
      expect((t.hub.points!['earlier'] as List).length, versions);
      await stop(tester);
    });

    testWidgets('spaces are put right, a box left empty is no name, and 30 characters are the most', (tester) async {
      final t = await pumpLocation(tester, points: named(dates: [christmasEve, newYear]));
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-name-add:0');
      await type(tester, 'points-date-name:0', '  Our   birthday ');
      expect(said(tester, 'points-date-words:0'), startsWith('Our birthday · Thu, Dec 24:'));
      // the second date's box is opened and left with spaces alone
      await tapKey(tester, 'points-date-name-add:1');
      await type(tester, 'points-date-name:1', '   ');
      expect(said(tester, 'points-date-words:1'), startsWith('Fri, Jan 1, 2027, 2 PM to 5 PM:'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['dates'], [
        {...christmasEve, 'name': 'Our birthday'},
        newYear,
      ]);

      // the box takes no more than the hub keeps
      await tapKey(tester, 'points');
      await type(tester, 'points-date-name:0', '$longest and then some');
      expect(typedIn(tester, 0), longest);
      expect(box(tester, 'points-date-name:0').decoration!.errorText, isNull);
      // any writing is a name
      await type(tester, 'points-date-name:0', '周年庆 🎉');
      expect(said(tester, 'points-date-words:0'), startsWith('周年庆 🎉 · Thu, Dec 24:'));
      expect(enabled(tester, 'points-save'), isTrue);
      // a face made of several signs counts as each of them at the hub: the box says so before the hub does
      await type(tester, 'points-date-name:0', '👨‍👩‍👧' * 7);
      expect(box(tester, 'points-date-name:0').decoration!.errorText, '30 characters at the most');
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-date-name:0', '👨‍👩‍👧' * 6);
      expect(box(tester, 'points-date-name:0').decoration!.errorText, isNull);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.last['dates'] as List).first['name'], '👨‍👩‍👧' * 6);
      await stop(tester);
    });

    testWidgets('the name goes with its date when it is ticked Every year, and back', (tester) async {
      final t = await pumpLocation(tester, points: named(dates: [theEve]));
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-yearly:0');
      expect(typedIn(tester, 0), 'Christmas Eve');
      expect(said(tester, 'points-date-words:0'), 'Christmas Eve · Every Dec 24: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['dates'], isEmpty);
      expect(t.hub.pointsSaves.single['yearly'], [
        {...everyEve, 'name': 'Christmas Eve'},
      ]);
      // opened again it has its name, on the day it next falls on
      await tapKey(tester, 'points');
      expect(typedIn(tester, 0), 'Christmas Eve');
      await tapKey(tester, 'points-date-yearly:0');
      expect(said(tester, 'points-date-words:0'), 'Christmas Eve · Thu, Dec 24: a \$20.00 check earns 40 points');
      // and it keeps it where its day, its rate and its hours are changed
      await pickDay(tester, 'points-date-day:0', '12/31/2026');
      await tapKey(tester, 'points-date-times:0:3');
      await tapKey(tester, 'points-date-hours:0');
      expect(
        said(tester, 'points-date-words:0'),
        'Christmas Eve · Thu, Dec 31, 2 PM to 5 PM: a \$20.00 check earns 60 points',
      );
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['yearly'], isEmpty);
      expect(t.hub.pointsSaves.last['dates'], [
        {'date': '2026-12-31', 'times': '3', 'from': '14:00', 'until': '17:00', 'name': 'Christmas Eve'},
      ]);
      await stop(tester);
    });

    testWidgets('February 29 keeps its name with its day', (tester) async {
      final t = await pumpLocation(
        tester,
        points: named(
          yearly: [
            {'month': 2, 'day': 29, 'times': '2', 'name': 'Leap day'},
          ],
        ),
      );
      await tapKey(tester, 'points');
      expect(said(tester, 'points-date-words:0'), startsWith('Leap day · Every Feb 29 (Feb 28 in a year with none):'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['yearly'], [
        {'month': 2, 'day': 29, 'times': '2', 'name': 'Leap day'},
      ]);
      await stop(tester);
    });

    testWidgets('the switch of the bill says the name beside the day, as it is typed', (tester) async {
      final t = await pumpLocation(
        tester,
        points: named(dates: [christmasEve], yearly: [birthday], more: {'on_bill': true, 'slow_on_bill': true}),
      );
      await tapKey(tester, 'points');
      // the one of every year falls on Friday, and is the soonest
      expect(said(tester, 'points-date-words:0'), 'Our birthday · Every Nov 20: a \$20.00 check earns 40 points');
      expect(
        under(tester),
        'Under what a check earns, the bill says "Double points on Our birthday, Fri, Nov 20", and the date '
        'after it. $notOn',
      );
      await type(tester, 'points-date-name:0', 'Ten years');
      expect(
        under(tester),
        startsWith('Under what a check earns, the bill says "Double points on Ten years, Fri, Nov 20"'),
      );
      await tapKey(tester, 'points-date-name-remove:0');
      expect(under(tester), startsWith('Under what a check earns, the bill says "Double points on Fri, Nov 20"'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['yearly'], [
        {'month': 11, 'day': 20, 'times': '2'},
      ]);
      await stop(tester);
    });

    testWidgets('a date taken off takes its box with it, and the others keep theirs', (tester) async {
      final t = await pumpLocation(
        tester,
        points: named(
          dates: [
            theEve,
            {...newYear, 'name': 'New Year'},
          ],
          yearly: [birthday],
        ),
      );
      await tapKey(tester, 'points');
      expect([for (var i = 0; i < 3; i++) typedIn(tester, i)], ['Our birthday', 'Christmas Eve', 'New Year']);
      await tapKey(tester, 'points-date-remove:1');
      expect([for (var i = 0; i < 2; i++) typedIn(tester, i)], ['Our birthday', 'New Year']);
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['dates'], [
        {...newYear, 'name': 'New Year'},
      ]);
      expect(t.hub.pointsSaves.single['yearly'], [birthday]);
      // a date fewer is a change to who earns, and the save says that
      expect(find.textContaining('Points saved: '), findsOneWidget);
      expect(find.text('Points saved: a bill that names a date says its name'), findsNothing);
      await stop(tester);
    });

    testWidgets('a hub from before it: no date has the button, and a save says nothing of names', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...Hub.pointsBeforeNames,
          'dates': [christmasEve],
          'yearly': [openingDay],
        },
      );
      await tapKey(tester, 'points');
      expect(said(tester, 'points-date-words:0'), 'Thu, Dec 24: a \$20.00 check earns 40 points');
      for (final i in [0, 1]) {
        expect(key('points-date-name-add:$i'), findsNothing);
        expect(key('points-date-name:$i'), findsNothing);
        expect(key('points-date-yearly:$i'), findsOneWidget); // the tick it knows of is there
      }
      await tapKey(tester, 'points-date-times:0:3');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('names')));
      expect(saved['dates'], [
        {'date': '2026-12-24', 'times': '3'},
      ]);
      expect(saved['yearly'], [openingDay]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the name stays as it was typed', (tester) async {
      final t = await pumpLocation(tester, points: named(dates: [christmasEve]));
      t.hub.refusePoints = "a date's name is 30 characters at the most";
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-date-name-add:0');
      await type(tester, 'points-date-name:0', 'Christmas Eve');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), "a date's name is 30 characters at the most");
      expect(typedIn(tester, 0), 'Christmas Eve');
      // and Cancel saves nothing more
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves.length, 1);
      expect(t.hub.points!['dates'], [christmasEve]);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the button and the box are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = named(dates: [newYear], yearly: [birthday]);
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
          ),
        );
        await tester.pumpAndSettle();
        await bringUp(tester, 'points');
        await tapKey(tester, 'points');
        await tester.ensureVisible(key('points-date-add'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        final frame = tester.getRect(find.byType(Dialog));
        // the date with a name shows its box, the one with none its button: each inside the dialog
        for (final name in ['points-date-name:0', 'points-date-name-remove:0', 'points-date-name-add:1']) {
          await tester.ensureVisible(key(name));
          await tester.pumpAndSettle();
          final rect = tester.getRect(key(name));
          expect(
            rect.left >= frame.left && rect.right <= frame.right,
            isTrue,
            reason: '$name ${dark ? 'dark' : 'light'}',
          );
        }
        // the longest name there is, on both rows
        await type(tester, 'points-date-name:0', longest);
        await tapKey(tester, 'points-date-name-add:1');
        await type(tester, 'points-date-name:1', longest);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        expect(
          said(tester, 'points-date-words:1'),
          '$longest · Fri, Jan 1, 2027, 2 PM to 5 PM: a \$20.00 check earns 30 points',
        );
        await tester.ensureVisible(key('points-slow-how'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['yearly'], [
          {...birthday, 'name': longest},
        ]);
        expect(t.hub.points!['dates'], [
          {...newYear, 'name': longest},
        ]);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
