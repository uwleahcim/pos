import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'spend_points_test.dart' show key, said, tapKey, type;

/// Asking for a number on the bill (docs/points.md, "Asking for a number on the bill"; the owner's pick of
/// 2026-11-29 from the Toast comparison): where the owner turned it on, the bill of a check with no guest on
/// it says what the check would earn somebody who gave a number, and asks for it. The hub writes the lines
/// and prints the bill; the app has the one switch, under Location › Points beside "Points on the bill", off
/// until somebody turns it on. These tests are about that switch, what is saved, and a hub from before it.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

const asksWords =
    'The bill of a check with no guest on it says what the check would earn and asks for a phone number. '
    'Nothing is earned until a number is on the check';

void main() {
  group('the rules and their words', () {
    test('a hub from before it says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeAsk);
      expect((older.bills, older.asks, older.askNumber), (true, false, false));
      expect(older.summary, isNot(contains('number')));
      // and the hubs from before points on the bill, and before spending, likewise
      expect(PointsRules.fromJson(Hub.pointsBeforeBill).asks, isFalse);
      expect(PointsRules.fromJson(Hub.pointsOn).asks, isFalse);
    });

    test('off until somebody turns it on; on, the one line says so', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.asks, off.askNumber), (true, false));
      expect(off.summary, endsWith('100 points take \$10.00 off'));
      final on = PointsRules.fromJson({...Hub.pointsSpent, 'ask_number': true});
      expect((on.asks, on.askNumber, on.onBill), (true, true, false));
      expect(on.summary, endsWith('100 points take \$10.00 off · bills ask for a number'));
      // beside the guest's points on the bill, each switch says its own
      final both = PointsRules.fromJson({...Hub.pointsSpent, 'on_bill': true, 'ask_number': true});
      expect(both.summary, endsWith('100 points take \$10.00 off · on the bill · bills ask for a number'));
      // earning turned off: a check would earn nothing, so no bill asks, and the line does not say it does
      final stopped = PointsRules.fromJson({...Hub.pointsSpent, 'on': false, 'per_dollar': '0', 'ask_number': true});
      expect(stopped.summary, isNot(contains('number')));
      final never = PointsRules.fromJson({...Hub.pointsOff, 'ask_number': true});
      expect(never.summary, 'Off: nobody earns points until you set how many a dollar earns');
      // anything but a plain yes is off
      expect(PointsRules.fromJson({...Hub.pointsSpent, 'ask_number': 'yes'}).askNumber, isFalse);
    });

    test('a save says it only to a hub that can ask', () {
      expect(change.toJson().keys, isNot(contains('ask_number')));
      final on = PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        askNumber: true,
      );
      expect(on.toJson()['ask_number'], isTrue);
      // each part of the rules is said on its own
      expect(on.toJson().keys, isNot(contains('on_bill')));
      expect(on.toJson().keys, isNot(contains('worth')));
    });

    test('Location finds the switch by what an owner would type', () {
      for (final typed in ['ask for a number', 'phone number', 'receipt', 'sign up']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Ask for a number on the bill'), reason: typed);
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
    bool on(WidgetTester tester, String name) => tester.widget<SwitchListTile>(key(name)).value;

    testWidgets('no bill asks for a number until a manager turns it on', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('number')));
      await tapKey(tester, 'points');
      // under "On the bill", below the guest's points
      expect(said(tester, 'points-bill'), 'On the bill');
      expect(tester.getTopLeft(key('points-ask-number')).dy, greaterThan(tester.getTopLeft(key('points-on-bill')).dy));
      expect(on(tester, 'points-ask-number'), isFalse);
      expect(find.text('Off: a bill with no guest on it says nothing of points'), findsOneWidget);

      await tapKey(tester, 'points-ask-number');
      expect(on(tester, 'points-ask-number'), isTrue);
      expect(find.text(asksWords), findsOneWidget);
      expect(on(tester, 'points-on-bill'), isFalse); // the other switch is its own
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect((saved['ask_number'], saved['on_bill']), (true, false));
      // earning and spending are saved as they stood
      expect((saved['per_dollar'], saved['worth'], saved['spend_pin']), ('1', '10', true));
      expect(rowWords(tester), endsWith('100 points take \$10.00 off · bills ask for a number'));
      expect(find.text('Points saved: a bill with no guest on it asks for a number'), findsOneWidget);

      // a save that leaves the switch alone says who earns, as it always did
      await tapKey(tester, 'points');
      expect(on(tester, 'points-ask-number'), isTrue);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['ask_number'], isTrue);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and off again
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-ask-number');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['ask_number'], isFalse);
      expect(rowWords(tester), isNot(contains('number')));
      expect(find.text('Points saved: bills ask for no number'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('both switches of the bill in one save, and then the guest\'s points off alone', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-ask-number');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['on_bill'], saved['ask_number']), (true, true));
      expect(rowWords(tester), endsWith('· on the bill · bills ask for a number'));
      expect(find.text('Points saved: the next bill printed goes by them'), findsOneWidget);

      // the guest's points off, the asking left on: the word of the save does not say bills are silent
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      expect((t.hub.points!['on_bill'], t.hub.points!['ask_number']), (false, true));
      expect(find.text("Points saved: bills say nothing of a guest's points"), findsOneWidget);
      expect(rowWords(tester), endsWith('100 points take \$10.00 off · bills ask for a number'));
      await stop(tester);
    });

    testWidgets('Cancel saves nothing', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-ask-number');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty);
      expect(t.hub.points!['ask_number'], isFalse);
      await stop(tester);
    });

    testWidgets('where points cannot be spent yet the switch is there all the same', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsUnspent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-ask-number');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['ask_number'], isTrue);
      expect(rowWords(tester), endsWith('points cannot be spent yet · bills ask for a number'));
      await stop(tester);
    });

    testWidgets('a hub from before it: the box has no such switch and a save says nothing of asking', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeAsk);
      await tapKey(tester, 'points');
      expect(key('points-ask-number'), findsNothing);
      expect(key('points-on-bill'), findsOneWidget); // its bills say a guest's points as before
      await tapKey(tester, 'points-on-bill');
      await type(tester, 'points-worth', '5');
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect(saved.keys, isNot(contains('ask_number')));
      expect((saved['on_bill'], saved['worth']), (true, '5'));
      expect(find.text('Points saved: the next bill printed says them'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the switch stays as it was tapped', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'ask_number is true or false';
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-ask-number');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'ask_number is true or false');
      expect(on(tester, 'points-ask-number'), isTrue);
      await stop(tester);
    });

    testWidgets('on a small phone with large type, light and dark, the switch and its words are whole', (tester) async {
      for (final dark in [false, true]) {
        final t = await terminal(tester);
        t.hub.points = Hub.pointsSpent;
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
        await tapKey(tester, 'points-on-bill');
        await tapKey(tester, 'points-ask-number');
        expect(find.text(asksWords), findsOneWidget);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect((t.hub.points!['on_bill'], t.hub.points!['ask_number']), (true, true));
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
