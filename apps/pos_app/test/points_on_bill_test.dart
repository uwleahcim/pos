import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/setting_search.dart';

import 'hub.dart';
import 'location_rows.dart';
import 'spend_points_test.dart' show key, said, tapKey, type;

/// Points on the bill (docs/points.md, "Points on the bill"; the owner's pick of 2026-11-29 from the Toast
/// comparison): where the owner turned it on, the guest's bill says how many points the guest who pays has,
/// what they are worth and what the check earns. The hub writes the lines and prints the bill; the app has
/// the one switch, under Location › Points, off until somebody turns it on. These tests are about that
/// switch, what is saved, and a hub from before it.

const change = PointsChange(
  perDollar: '1',
  dineIn: true,
  takeout: true,
  delivery: true,
  catering: true,
  alcohol: false,
  days: 365,
);

void main() {
  group('the rules and their words', () {
    test('a hub from before points on the bill says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsBeforeBill);
      expect((older.bills, older.onBill), (false, false));
      expect(older.summary, isNot(contains('bill')));
      // and a hub from before spending likewise
      expect(PointsRules.fromJson(Hub.pointsOn).bills, isFalse);
    });

    test('off until somebody turns it on; on, the one line says so', () {
      final off = PointsRules.fromJson(Hub.pointsSpent);
      expect((off.bills, off.onBill), (true, false));
      expect(off.summary, endsWith('100 points take \$10.00 off'));
      final on = PointsRules.fromJson({...Hub.pointsSpent, 'on_bill': true});
      expect((on.bills, on.onBill), (true, true));
      expect(on.summary, endsWith('100 points take \$10.00 off · on the bill'));
      // earning turned off after it was on: the points earned before are still said on the bill
      final stopped = PointsRules.fromJson({...Hub.pointsSpent, 'on': false, 'per_dollar': '0', 'on_bill': true});
      expect(stopped.summary, endsWith('100 points take \$10.00 off · on the bill'));
      // where no rate was ever set there are no points to say, and the line says nothing of the bill
      final never = PointsRules.fromJson({...Hub.pointsOff, 'on_bill': true});
      expect(never.summary, 'Off: nobody earns points until you set how many a dollar earns');
      // anything but a plain yes is off
      expect(PointsRules.fromJson({...Hub.pointsSpent, 'on_bill': 'yes'}).onBill, isFalse);
    });

    test('a save says it only to a hub that can say points on the bill', () {
      expect(change.toJson().keys, isNot(contains('on_bill')));
      final on = PointsChange(
        perDollar: change.perDollar,
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        onBill: true,
      );
      expect(on.toJson()['on_bill'], isTrue);
      expect(on.toJson().keys, isNot(contains('worth'))); // each part of the rules is said on its own
    });

    test('Location finds the switch by what an owner would type', () {
      for (final typed in ['points on the bill', 'receipt', 'balance']) {
        final found = findSettings(typed, locationSettings).map((entry) => entry.title);
        expect(found, contains('Points on the bill'), reason: typed);
      }
    });
  });

  group('under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {Map<String, dynamic>? points, Size? size, double? type}) async {
      final t = await terminal(tester);
      t.hub.points = points;
      if (size != null) tester.view.physicalSize = size;
      if (type != null) {
        tester.platformDispatcher.textScaleFactorTestValue = type;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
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

    testWidgets('the bill says nothing of points until a manager turns it on', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), isNot(contains('bill')));
      await tapKey(tester, 'points');
      expect(said(tester, 'points-bill'), 'On the bill');
      expect(on(tester, 'points-on-bill'), isFalse);
      expect(find.text("Off: the bill says nothing of a guest's points"), findsOneWidget);

      await tapKey(tester, 'points-on-bill');
      expect(on(tester, 'points-on-bill'), isTrue);
      expect(
        find.text(
          'The bill says how many points the guest who pays has, what they are worth and what the check earns. '
          'A count, and no phone number',
        ),
        findsOneWidget,
      );
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect(saved['on_bill'], isTrue);
      // earning and spending are saved as they stood
      expect((saved['per_dollar'], saved['worth'], saved['spend_pin']), ('1', '10', true));
      expect(rowWords(tester), endsWith('100 points take \$10.00 off · on the bill'));
      expect(find.text('Points saved: the next bill printed says them'), findsOneWidget);

      // a save that leaves the switch alone says who earns, as it always did
      await tapKey(tester, 'points');
      expect(on(tester, 'points-on-bill'), isTrue);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['on_bill'], isTrue);
      expect(find.text('Points saved: they are earned from today'), findsOneWidget);

      // and off again
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['on_bill'], isFalse);
      expect(rowWords(tester), isNot(contains('bill')));
      expect(find.text('Points saved: bills say nothing of points'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Cancel saves nothing', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.pointsSaves, isEmpty);
      expect(t.hub.points!['on_bill'], isFalse);
      await stop(tester);
    });

    testWidgets('where points cannot be spent yet the switch is there all the same', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsUnspent);
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single['on_bill'], isTrue);
      expect(rowWords(tester), endsWith('points cannot be spent yet · on the bill'));
      await stop(tester);
    });

    testWidgets('a hub from before it: the dialog has no such switch and a save says nothing of the bill', (
      tester,
    ) async {
      final t = await pumpLocation(tester, points: Hub.pointsBeforeBill);
      await tapKey(tester, 'points');
      for (final name in ['points-bill', 'points-on-bill']) {
        expect(key(name), findsNothing, reason: name);
      }
      expect(key('points-worth'), findsOneWidget); // it spends points as before
      await type(tester, 'points-worth', '5');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single.keys, isNot(contains('on_bill')));
      expect(t.hub.pointsSaves.single['worth'], '5');
      await stop(tester);
    });

    testWidgets('what the hub refuses is said, and the switch stays as it was typed', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      t.hub.refusePoints = 'on_bill is true or false';
      await tapKey(tester, 'points');
      await tapKey(tester, 'points-on-bill');
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsOneWidget);
      expect(said(tester, 'points-problem'), 'on_bill is true or false');
      expect(on(tester, 'points-on-bill'), isTrue);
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
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await tapKey(tester, 'points-save');
        expect(find.byType(PointsDialog), findsNothing);
        expect(t.hub.points!['on_bill'], isTrue);
        expect(tester.takeException(), isNull, reason: dark ? 'dark' : 'light');
        await stop(tester);
      }
    });
  });
}
