import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'date_names_test.dart' show longest, theEve;
import 'hub.dart';
import 'location_rows.dart';
import 'one_date_points_test.dart' show christmasEve;
import 'slow_days_test.dart' show mondays, slowed;
import 'spend_points_test.dart' show box, enabled, key, said, tapKey, type;
import 'yearly_date_points_test.dart' show notOn;

/// A name for a slow time on the bill (docs/points.md, "A name for a slow time"; from the Toast comparison):
/// a slow time of the week can carry a name the owner types, such as "Early bird", as a date can, and the
/// bill says it with its days. No name unless somebody types one. The hub keeps the name with the slow time
/// (`name`, 30 characters at the most, `slow_name_most`), words the bill, and is told by a save that its
/// slow times say their names (`slow_names`); the app has a Name button on each slow time under Location ›
/// Points › Slow days that opens a box on the row itself. These tests are about that button and its box,
/// the words, what is saved, and a hub from before it. The hub's today is Monday, November 16, 2026.

const quiet = {...mondays, 'name': 'Quiet Mondays'};
const earlyHours = {
  'days': [0, 1, 2, 3],
  'times': '2',
  'from': '16:00',
  'until': '18:00',
};
const early = {...earlyHours, 'name': 'Early bird'};

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and is told nothing of it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeSlowNames);
      expect((older.slows, older.named, older.slowNamed), (true, true, false));
      expect(PointsRules.fromJson(Hub.pointsBeforeNames).slowNamed, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).slowNamed, isFalse);
      final now = PointsRules.fromJson(Hub.pointsSpent);
      expect((now.slowNamed, now.slowNameMost), (true, 30));
      // a save says `slow_names` only where somebody set it
      PointsChange change({bool? slowNames}) => PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: false,
        alcohol: false,
        days: 365,
        slowNames: slowNames,
      );
      expect(change().toJson().keys, isNot(contains('slow_names')));
      expect(change(slowNames: true).toJson()['slow_names'], isTrue);
    });

    test('no name until one is typed; typed, it is read as the hub keeps it and sent with its slow time', () {
      final plain = SlowTime.of(mondays)!;
      expect(plain.name, '');
      expect(plain.toJson(), mondays);
      final named = SlowTime.of({...mondays, 'name': '  Quiet   Mondays '})!;
      expect(named.name, 'Quiet Mondays');
      expect(named.toJson(), quiet);
      expect(SlowTime.of(early)!.toJson(), early);
      // what is no text is no name
      expect(SlowTime.of({...mondays, 'name': 7})!.name, '');
      expect(SlowTime.of({...mondays, 'name': null})!.name, '');
    });

    test('the bill says the name first, and so does the switch of the bill', () {
      expect(SlowTime.of(quiet)!.billWords, 'Quiet Mondays: double points on Mondays');
      expect(SlowTime.of(mondays)!.billWords, 'Double points on Mondays');
      expect(SlowTime.of(early)!.billWords, 'Early bird: double points on Mondays to Thursdays, 4 PM to 6 PM');
      expect(
        SlowTime.of({
          'days': [0, 1, 2, 3, 4, 5, 6],
          'times': '1.5',
          'name': 'Always',
        })!.billWords,
        'Always: 1.5 times the points every day',
      );
      expect(
        slowOnBillWords(on: true, slow: [SlowTime.of(quiet)!], earnsSaid: true),
        'Under what a check earns, the bill says "Quiet Mondays: double points on Mondays". $notOn',
      );
    });

    test('a name is no part of what a slow time earns by: the row of Location says it as it did', () {
      final named = SlowTime.of(quiet)!, plain = SlowTime.of(mondays)!;
      expect(named.said, isNot(plain.said));
      expect((named.bare.said, named.bare.name), (plain.said, ''));
      expect(identical(plain.bare, plain), isTrue);
      expect((named.words, named.when), ('double points on Mondays', 'Mondays'));
      expect(PointsRules.fromJson(slowed([quiet])).summary, PointsRules.fromJson(slowed([mondays])).summary);
    });

    test('Location finds the button by what an owner would type', () {
      for (final typed in ['name', 'named', 'early bird', 'label']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Slow days'), reason: typed);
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
    String typedIn(WidgetTester tester, int i) => box(tester, 'points-slow-name:$i').controller!.text;

    testWidgets('no slow time has a name until a manager types one, and it comes off again', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      expect(key('points-slow-name-add:0'), findsNothing); // no slow time, no button
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:0:0');
      // a slow time added has no name, and no box: a button after its days
      expect(find.descendant(of: key('points-slow-name-add:0'), matching: find.text('Name')), findsOneWidget);
      expect(key('points-slow-name:0'), findsNothing);
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 40 points');
      await tapKey(tester, 'points-save');
      // the hub is told the slow times say their names, and this one says none
      expect(t.hub.pointsSaves.single['slow'], [mondays]);
      expect(t.hub.pointsSaves.single['slow_names'], isTrue);
      expect(find.text('Points saved: double points on Mondays, from today'), findsOneWidget);
      final versions = (t.hub.points!['earlier'] as List).length;

      // the button opens the box on the row itself, ready to be typed in; no window opens over the list
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-add:0');
      expect(key('points-slow-name-add:0'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      final field = box(tester, 'points-slow-name:0');
      expect(field.focusNode!.hasFocus, isTrue);
      // the example stands under the box, and not in it where it could be taken for a name already typed
      expect((field.decoration!.labelText, field.decoration!.hintText), ('Name on the bill', null));
      expect(field.decoration!.helperText, 'Such as Early bird. The bill says it with the days');
      // an open box with nothing in it is no name
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 40 points');
      final tall = tester.getSize(key('points-slow-name:0'));
      await type(tester, 'points-slow-name:0', 'Quiet Mondays');
      expect(said(tester, 'points-slow-words:0'), 'Quiet Mondays · Mondays: a \$20.00 check earns 40 points');
      // the words under the box stay while the name is typed, and the box with them is as tall as it was:
      // what stands under it does not jump up at the first letter (docs/nothing-shifts.md, "Under a box")
      expect(
        box(tester, 'points-slow-name:0').decoration!.helperText,
        'Such as Early bird. The bill says it with the days',
      );
      expect(tester.getSize(key('points-slow-name:0')), tall);
      // Enter in the box saves nothing: a badge reader presses nothing
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(t.hub.pointsSaves.length, 1);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsSaves.last['slow'], [quiet]);
      expect(t.hub.pointsSaves.last['slow_names'], isTrue);
      // nobody earns otherwise for it: the save says what the name is for, and the row of Location is as it was
      expect(find.text('Points saved: a bill that names a slow time says its name'), findsOneWidget);
      expect(rowWords(tester), contains('· double points on Mondays ·'));
      expect(rowWords(tester), isNot(contains('Quiet Mondays')));
      expect((t.hub.points!['earlier'] as List).length, versions);

      // opened again the box stands open with the name in it
      await tapKey(tester, 'points');
      expect(typedIn(tester, 0), 'Quiet Mondays');
      expect(key('points-slow-name-add:0'), findsNothing);
      expect(said(tester, 'points-slow-words:0'), 'Quiet Mondays · Mondays: a \$20.00 check earns 40 points');
      // changed, it is the name as it now reads
      await type(tester, 'points-slow-name:0', 'Monday madness');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow'], [
        {...mondays, 'name': 'Monday madness'},
      ]);
      expect(find.text('Points saved: a bill that names a slow time says its name'), findsOneWidget);

      // taken off behind the box's own button: the box closes and the Name button is back
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-remove:0');
      expect(key('points-slow-name:0'), findsNothing);
      expect(key('points-slow-name-add:0'), findsOneWidget);
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 40 points');
      // and the box opens empty the next time
      await tapKey(tester, 'points-slow-name-add:0');
      expect(typedIn(tester, 0), '');
      await tapKey(tester, 'points-slow-name-remove:0');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['slow'], [mondays]);
      expect(t.hub.pointsSaves.last['slow_names'], isTrue);
      expect(find.text('Points saved: no slow time has a name'), findsOneWidget);
      expect((t.hub.points!['earlier'] as List).length, versions);
      await stop(tester);
    });

    testWidgets('spaces are put right, a box left empty is no name, and 30 characters are the most', (tester) async {
      final t = await pumpLocation(tester, points: slowed([mondays, earlyHours]));
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-add:0');
      await type(tester, 'points-slow-name:0', '  Quiet   Mondays ');
      expect(said(tester, 'points-slow-words:0'), startsWith('Quiet Mondays · Mondays:'));
      // the second one's box is opened and left with spaces alone
      await tapKey(tester, 'points-slow-name-add:1');
      await type(tester, 'points-slow-name:1', '   ');
      expect(said(tester, 'points-slow-words:1'), startsWith('Mondays to Thursdays, 4 PM to 6 PM:'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow'], [quiet, earlyHours]);

      // the box takes no more than the hub keeps
      await tapKey(tester, 'points');
      await type(tester, 'points-slow-name:0', '$longest and then some');
      expect(typedIn(tester, 0), longest);
      expect(box(tester, 'points-slow-name:0').decoration!.errorText, isNull);
      // any writing is a name
      await type(tester, 'points-slow-name:0', '早鸟 🐦');
      expect(said(tester, 'points-slow-words:0'), startsWith('早鸟 🐦 · Mondays:'));
      expect(enabled(tester, 'points-save'), isTrue);
      // a face made of several signs counts as each of them at the hub: the box says so before the hub does
      await type(tester, 'points-slow-name:0', '👨‍👩‍👧' * 7);
      expect(box(tester, 'points-slow-name:0').decoration!.errorText, '30 characters at the most');
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-slow-name:0', '👨‍👩‍👧' * 6);
      expect(box(tester, 'points-slow-name:0').decoration!.errorText, isNull);
      await tapKey(tester, 'points-save');
      expect((t.hub.pointsSaves.last['slow'] as List).first['name'], '👨‍👩‍👧' * 6);
      await stop(tester);
    });

    testWidgets('the name stays with its slow time where its days, its rate and its hours are changed', (tester) async {
      final t = await pumpLocation(tester, points: slowed([quiet]));
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-day:0:1');
      await tapKey(tester, 'points-slow-times:0:3');
      await tapKey(tester, 'points-slow-hours:0');
      expect(
        said(tester, 'points-slow-words:0'),
        'Quiet Mondays · Mondays and Tuesdays, 2 PM to 5 PM: a \$20.00 check earns 60 points',
      );
      expect(typedIn(tester, 0), 'Quiet Mondays');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow'], [
        {
          'days': [0, 1],
          'times': '3',
          'from': '14:00',
          'until': '17:00',
          'name': 'Quiet Mondays',
        },
      ]);
      // that is a change to who earns, and the save says that
      expect(find.text('Points saved: a bill that names a slow time says its name'), findsNothing);
      expect(find.textContaining('Points saved: triple points on Mondays and Tuesdays'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the switch of the bill says the name first, as it is typed', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...slowed([quiet, earlyHours]),
          'on_bill': true,
          'slow_on_bill': true,
        },
      );
      await tapKey(tester, 'points');
      expect(
        under(tester),
        'Under what a check earns, the bill says "Quiet Mondays: double points on Mondays", and the other slow '
        'time. $notOn',
      );
      await type(tester, 'points-slow-name:0', 'Slow start');
      expect(
        under(tester),
        startsWith('Under what a check earns, the bill says "Slow start: double points on Mondays"'),
      );
      await tapKey(tester, 'points-slow-name-remove:0');
      expect(under(tester), startsWith('Under what a check earns, the bill says "Double points on Mondays"'));
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow'], [mondays, earlyHours]);
      await stop(tester);
    });

    testWidgets('a slow time taken off takes its box with it, and the others keep theirs', (tester) async {
      final t = await pumpLocation(
        tester,
        points: slowed([
          quiet,
          early,
          {
            'days': [5, 6],
            'times': '1.5',
            'name': 'Weekend',
          },
        ]),
      );
      await tapKey(tester, 'points');
      expect([for (var i = 0; i < 3; i++) typedIn(tester, i)], ['Quiet Mondays', 'Early bird', 'Weekend']);
      await tapKey(tester, 'points-slow-remove:1');
      expect([for (var i = 0; i < 2; i++) typedIn(tester, i)], ['Quiet Mondays', 'Weekend']);
      expect(tester.takeException(), isNull);
      // one added after it has no name and no box
      await tapKey(tester, 'points-slow-add');
      await tapKey(tester, 'points-slow-day:2:2');
      expect(key('points-slow-name:2'), findsNothing);
      expect(key('points-slow-name-add:2'), findsOneWidget);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['slow'], [
        quiet,
        {
          'days': [5, 6],
          'times': '1.5',
          'name': 'Weekend',
        },
        {
          'days': [2],
          'times': '2',
        },
      ]);
      expect(find.text('Points saved: a bill that names a slow time says its name'), findsNothing);
      await stop(tester);
    });

    testWidgets('a name of a date and one of a slow time typed in one save: it says both', (tester) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...slowed([mondays]),
          'dates': [christmasEve],
        },
      );
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-add:0');
      await type(tester, 'points-slow-name:0', 'Quiet Mondays');
      await tapKey(tester, 'points-date-name-add:0');
      await type(tester, 'points-date-name:0', 'Christmas Eve');
      // each box is its own row's
      expect(typedIn(tester, 0), 'Quiet Mondays');
      expect(box(tester, 'points-date-name:0').controller!.text, 'Christmas Eve');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved['slow'], [quiet]);
      expect(saved['dates'], [theEve]);
      expect((saved['slow_names'], saved['names']), (true, true));
      expect(find.text('Points saved: a bill says the names you typed'), findsOneWidget);
      // a date's name alone still says what it said
      await tapKey(tester, 'points');
      await type(tester, 'points-date-name:0', 'The night before');
      await tapKey(tester, 'points-save');
      expect(find.text('Points saved: a bill that names a date says its name'), findsOneWidget);
      // and both taken off say that none is left
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-remove:0');
      await tapKey(tester, 'points-date-name-remove:0');
      await tapKey(tester, 'points-save');
      expect(find.text('Points saved: no slow time or date has a name'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub from before it: no slow time has the button, and a save says nothing of their names', (
      tester,
    ) async {
      final t = await pumpLocation(
        tester,
        points: {
          ...Hub.pointsBeforeSlowNames,
          'slow': [mondays, earlyHours],
          'dates': [theEve],
        },
      );
      await tapKey(tester, 'points');
      expect(said(tester, 'points-slow-words:0'), 'Mondays: a \$20.00 check earns 40 points');
      for (final i in [0, 1]) {
        expect(key('points-slow-name-add:$i'), findsNothing);
        expect(key('points-slow-name:$i'), findsNothing);
      }
      // the name of a date, which it knows of, is there
      expect(box(tester, 'points-date-name:0').controller!.text, 'Christmas Eve');
      await tapKey(tester, 'points-slow-times:0:3');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('slow_names')));
      expect(saved['names'], isTrue);
      expect(saved['slow'], [
        {
          'days': [0],
          'times': '3',
        },
        earlyHours,
      ]);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the name stays as it was typed', (tester) async {
      final t = await pumpLocation(tester, points: slowed([mondays]));
      t.hub.refusePoints = "a slow time's name is 30 characters at the most";
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-slow-name-add:0');
      await type(tester, 'points-slow-name:0', 'Quiet Mondays');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), "a slow time's name is 30 characters at the most");
      expect(typedIn(tester, 0), 'Quiet Mondays');
      // and Cancel saves nothing more
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves.length, 1);
      expect(t.hub.points!['slow'], [mondays]);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the button and the box are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = slowed([quiet, earlyHours]);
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
        await tester.ensureVisible(key('points-slow-add'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        final frame = tester.getRect(find.byType(Dialog));
        // the slow time with a name shows its box, the one with none its button: each inside the dialog
        for (final name in ['points-slow-name:0', 'points-slow-name-remove:0', 'points-slow-name-add:1']) {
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
        await type(tester, 'points-slow-name:0', longest);
        await tapKey(tester, 'points-slow-name-add:1');
        await type(tester, 'points-slow-name:1', longest);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        expect(
          said(tester, 'points-slow-words:1'),
          '$longest · Mondays to Thursdays, 4 PM to 6 PM: a \$20.00 check earns 40 points',
        );
        await tester.ensureVisible(key('points-slow-how'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['slow'], [
          {...mondays, 'name': longest},
          {...earlyHours, 'name': longest},
        ]);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
