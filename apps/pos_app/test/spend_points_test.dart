import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/discount_sheet.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/points_dialog.dart';
import 'package:pos_app/screens/spend_points_dialog.dart';

import 'check_history_test.dart' show words;
import 'customers_test.dart' as customers show lindaDigits;
import 'discount_test.dart' as discounts show rules;
import 'guests_report_test.dart' show linda, omar, pumpGuests, row;
import 'guests_report_test.dart' as guests show tapKey;
import 'hub.dart';
import 'location_rows.dart';
import 'points_test.dart' show lindaWithPoints, rules, yearOfPoints;
import 'table_moves_test.dart' show checkAt;
import 'table_tags_test.dart' show pumpCheck;
import 'walk_in_number_test.dart' show lindaCard;

/// Spending points (docs/points.md, "Spending points"; the owner's pick of 2026-11-29 from the Toast
/// comparison): where the owner set what points are worth, the points of the guest whose number is on a
/// check take money off it, as a discount called Points. The hub judges it and does every sum; these tests
/// are about the setting under Location › Points, the way to it from the Discount sheet, the box that asks
/// how many, the manager's PIN, and the screens saying what the hub said. Until a worth is set nobody
/// spends, and nothing on a check says points can be.

Finder key(String name) => find.byKey(ValueKey(name));

String said(WidgetTester tester, String name) {
  final text = tester.widget<Text>(key(name));
  return text.data ?? text.textSpan!.toPlainText();
}

Future<void> tapKey(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String box, String text) async {
  await tester.enterText(key(box), text);
  await tester.pumpAndSettle();
}

TextField box(WidgetTester tester, String name) => tester.widget<TextField>(key(name));

bool enabled(WidgetTester tester, String name) => tester.widget<ButtonStyleButton>(key(name)).onPressed != null;

/// A7's check with Linda's number typed on it: an egg roll and a General Tso's chicken.
Map<String, dynamic> lindasCheck({String status = 'open'}) {
  final check = checkAt('o1', 'A7', {'M1': line('Egg roll', rank: 1), 'M2': line("General Tso's Chicken", rank: 2)});
  return {
    ...check,
    'status': status,
    'fields': <String, dynamic>{...check['fields'] as Map, 'phone': '781 555 1234', 'customer_name': 'Linda Chen'},
  };
}

/// What that check comes to, as the hub says it: $17.45 of food, 7% tax.
Map<String, dynamic> lindasBill() => {
  'lines': [
    {'line_id': 'M1', 'name': 'Egg roll', 'qty': 1, 'total': '2.50'},
    {'line_id': 'M2', 'name': "General Tso's Chicken", 'qty': 1, 'total': '14.95'},
  ],
  'subtotal': '17.45',
  'discounts': <Map<String, dynamic>>[],
  'discount_total': '0.00',
  'charges': <Map<String, dynamic>>[],
  'charge_total': '0.00',
  'tax_rate_pct': '7.00',
  'tax': '1.22',
  'total': '18.67',
};

/// A hub where Linda has 240 points and [offer] is what it says of spending them on her check.
void Function(Hub hub) spending([Map<String, dynamic>? offer]) =>
    (hub) => hub
      ..customers[customers.lindaDigits] = lindaCard()
      ..check = lindasBill()
      ..rules = discounts.rules
      ..spendOffer = offer ?? Hub.spendable();

/// Linda's check on the screen, on that hub.
Future<Terminal> pumpLindas(WidgetTester tester, {Map<String, dynamic>? offer, String status = 'open'}) => pumpCheck(
  tester,
  hub: spending(offer),
  order: lindasCheck(status: status),
);

Future<void> openSheet(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(TextButton, 'Discount'));
  await tester.pumpAndSettle();
  expect(find.byType(DiscountSheet), findsOneWidget);
}

/// The box that asks how many points, from the Discount sheet.
Future<void> askToSpend(WidgetTester tester) async {
  await openSheet(tester);
  await tapKey(tester, 'spend-points-chip');
  expect(find.byType(SpendPointsDialog), findsOneWidget);
}

Future<void> enterPin(WidgetTester tester, String pin) async {
  await tester.enterText(key('approval-pin'), pin);
  await tester.pumpAndSettle();
}

/// Every operation the hub was sent for the check, as (kind, data).
List<(String, Map<String, dynamic>)> sent(Hub hub, [String id = 'o1']) => [
  for (final op in hub.opsFor(id)) (op['kind'] as String, (op['data'] as Map).cast<String, dynamic>()),
];

String stripPoints(WidgetTester tester) =>
    tester.widget<Text>(find.descendant(of: key('check-guest-points'), matching: find.bySubtype<Text>())).data!;

/// The box alone, opened from a button, on a screen of [size]: what it pops is kept in the list.
Future<List<int?>> pumpBox(
  WidgetTester tester,
  Map<String, dynamic> offer, {
  String guest = 'Linda Chen',
  Size size = const Size(390, 844),
  double textScale = 1,
  bool dark = false,
}) async {
  final popped = <int?>[];
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : null,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => popped.add(
              await showDialog<int>(
                context: context,
                builder: (_) => SpendPointsDialog(offer: SpendOffer.fromJson(offer), guest: guest),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

/// The year of five guests on a hub where points can be spent, and Linda spent 50 of hers.
Map<String, dynamic> yearOfSpending() {
  final report = yearOfPoints(
    by: {
      ...rules(),
      'spend': {'on': true, 'worth': '10', 'alcohol': false, 'pin': true},
    },
  );
  return {
    ...report,
    'guests': [
      for (final guest in (report['guests'] as List).cast<Map<String, dynamic>>())
        guest['phone'] == linda ? {...guest, 'points': 49, 'points_spent': 50} : {...guest, 'points_spent': 0},
    ],
    'totals': {...report['totals'] as Map, 'points': 112, 'points_spent': 50},
  };
}

/// Linda read closely on that hub: she spent 50 points on her pickup, which earned on what was left.
Map<String, dynamic> lindaWhoSpent() {
  final closely = lindaWithPoints();
  return {
    ...closely,
    'guest': {...closely['guest'] as Map, 'points': 49, 'points_spent': 50},
    'latest': [
      for (final visit in (closely['latest'] as List).cast<Map<String, dynamic>>())
        {...visit, 'points_spent': visit['order_id'] == 'l5' ? 50 : 0},
    ],
  };
}

void main() {
  group('the rules and their words', () {
    test('a hub from before spending says nothing of it, and nothing is said for it', () {
      final older = PointsRules.fromJson(Hub.pointsOn);
      expect((older.spends, older.spend.on, older.spend.worth, older.spend.pin), (false, false, '0', true));
      expect(older.summary, isNot(contains('spent')));
      expect(older.summary, isNot(contains('take')));
    });

    test('nobody spends until somebody sets what points are worth', () {
      final unset = PointsRules.fromJson(Hub.pointsUnspent);
      expect((unset.spends, unset.spend.on, unset.spend.worth), (true, false, '0'));
      expect((unset.spend.alcohol, unset.spend.pin), (false, true)); // no drinks, and a manager's PIN
      expect((unset.spendBy, unset.spendSince, unset.worthMost), ('', null, '100'));
      expect(
        unset.summary,
        'The guest who pays earns 1 point a dollar · no points on alcoholic drinks · points last a year · '
        'points cannot be spent yet',
      );
    });

    test('a worth set: what 100 points take off, who set it and when, in the one line too', () {
      final set = PointsRules.fromJson(Hub.pointsSpent);
      expect((set.spend.on, set.spend.worth, set.spend.alcohol, set.spend.pin), (true, '10', false, true));
      expect((set.spendBy, set.spendSince), ('Mike', DateTime(2026, 11, 10)));
      expect(set.summary, endsWith('points last a year · 100 points take \$10.00 off'));
      // earning turned off after it was on: what was earned can still be spent, and the line says so
      final stopped = PointsRules.fromJson({...Hub.pointsSpent, 'on': false, 'per_dollar': '0'});
      expect(stopped.summary, endsWith('from their day · 100 points take \$10.00 off'));
    });

    test('what so many points take off, rounded down to the cent as the hub does it', () {
      expect((pointsCents(50, '10'), pointsCents(175, '10'), pointsCents(1, '10')), (500, 1750, 10));
      expect((pointsCents(7, '0.5'), pointsCents(1, '0.5'), pointsCents(0, '10'), pointsCents(-3, '10')), (3, 0, 0, 0));
      expect((pointsMoney(50, '10'), pointsMoney(240, '2.5')), ('\$5.00', '\$6.00'));
      expect(
        (worthWords('5'), worthWords('2.5'), worthWords('0.25')),
        ('100 points take \$5.00 off', '100 points take \$2.50 off', '100 points take \$0.25 off'),
      );
      // what a guest gets back of what they spend
      expect((backPercent('1', '5'), backPercent('1.5', '2.5'), backPercent('2', '0.25')), ('5', '3.75', '0.5'));
    });

    test('what a check earns and what comes back are worked out on the rates as written', () {
      // 1.15 held as a double is 1.149999999999999911, and a hundred times it came to 114 points
      expect(pointsEarned(100, '1.15'), 115);
      expect(pointsEarned(100, '0.29'), 29);
      expect(pointsEarned(20, '1.15'), 23);
      expect(pointsEarned(20, '2', '1.5'), 60); // a slow time's one and a half times the points
      expect(pointsEarned(20, '1.15', '1.5'), 34); // 34.5, and a part of a point is not earned
      expect(pointsEarned(20, '0.01'), 0);
      expect((pointsEarned(20, 'abc'), pointsEarned(20, '1', 'abc'), pointsEarned(20, '-1')), (0, 0, 0));
      // 1.15 points a dollar, 100 of them worth $0.30: 0.345% back, which is 0.35 and was 0.34
      expect(backPercent('1.15', '0.3'), '0.35');
      expect(backPercent('1.5', '2'), '3'); // a whole percentage has no point after it
      expect(backPercent('1', '2.999'), '3');
      expect((backPercent('abc', '5'), backPercent('1', '')), ('0', '0'));
    });

    test('what the hub says of spending on a check: whose points, the most, and why not where not', () {
      final offer = SpendOffer.fromJson(Hub.spendable());
      expect((offer.spend.on, offer.spend.worth, offer.spend.pin, offer.guest), (true, '10', true, true));
      expect((offer.points, offer.mostPoints, offer.mostAmount, offer.can), (240, 175, '17.45', true));
      expect((offer.why, offer.whyWords, offer.spentId), ('', null, null));
      // never more than the check takes, whatever the points are worth
      expect((offer.takes(50), offer.takes(175), offer.takes(240)), (500, 1745, 1745));
      expect(offer.takesWords(175), '\$17.45');

      SpendOffer why(String code, {bool alcohol = false, Map<String, dynamic>? spent}) =>
          SpendOffer.fromJson(Hub.spendable(why: code, most: 0, amount: '0.00', alcohol: alcohol, spent: spent));
      expect(why('off').whyWords, contains('The owner sets what they are worth under Location › Points'));
      expect(why('closed').whyWords, 'This check is closed. Reopen it to spend points.');
      expect(why('no_guest').whyWords, "No guest's number is on this check. Type it first, then spend their points.");
      expect(why('no_points').whyWords, 'This guest has no points.');
      expect(why('nothing').whyWords, endsWith('Points take nothing off alcoholic drinks.'));
      expect(why('nothing', alcohol: true).whyWords, 'Nothing on this check can be paid with points.');
      final spent = why('spent', spent: {'discount_id': 'D9', 'points': 50, 'amount': '5.00'});
      expect((spent.spentId, spent.spentPoints, spent.spentAmount, spent.can), ('D9', 50, '5.00', false));
      expect(spent.whyWords, startsWith('50 points are spent on this check already: \$5.00 off.'));
      expect(why('something new').whyWords, 'Points cannot be spent on this check now.');
      // an answer with nothing in it is off
      final nothing = SpendOffer.fromJson(const {});
      expect((nothing.spend.on, nothing.can, nothing.why), (false, false, 'off'));
    });

    test('a save says what points are worth only to a hub that knows of spending', () {
      const earning = PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
      );
      expect(earning.toJson().keys, isNot(contains('worth')));
      expect(earning.toJson().keys, isNot(contains('spend_pin')));
      const both = PointsChange(
        perDollar: '1',
        dineIn: true,
        takeout: true,
        delivery: true,
        catering: true,
        alcohol: false,
        days: 365,
        worth: '5',
        spendAlcohol: true,
        spendPin: false,
      );
      final saved = both.toJson();
      expect((saved['worth'], saved['spend_alcohol'], saved['spend_pin']), ('5', true, false));
    });

    test('the Points row of a check says how many points it spends; no other discount does', () {
      final check = Check.fromJson({
        ...lindasBill(),
        'discounts': [
          {
            'discount_id': 'D1',
            'reason': 'points',
            'name': 'Points',
            'kind': 'amount',
            'value': '5.00',
            'amount': '5.00',
            'points': 50,
          },
          {
            'discount_id': 'D2',
            'reason': 'loyalty',
            'name': 'Loyalty reward',
            'kind': 'percent',
            'value': '10',
            'amount': '1.75',
          },
        ],
      });
      final [points, loyalty] = check.discounts;
      expect((points.spendsPoints, points.points, points.name), (true, 50, 'Points'));
      expect((loyalty.spendsPoints, loyalty.points), (false, null));
    });
  });

  group('the call', () {
    testWidgets('what can be spent on a check is read without a token; an older hub has no answer', (tester) async {
      final t = await terminal(tester);
      expect(await t.api.spendable('o1'), isNull); // a hub from before spending
      t.hub.spendOffer = Hub.spendable(points: 99, most: 99, amount: '9.90');
      final offer = (await t.api.spendable('o1'))!;
      expect((offer.points, offer.mostPoints, offer.mostAmount, offer.can), (99, 99, '9.90', true));
      expect(t.hub.spendAsks, ['o1']);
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

    testWidgets('nobody spends until a manager sets what points are worth; the dialog says what spending is', (
      tester,
    ) async {
      final t = await pumpLocation(tester, points: Hub.pointsUnspent);
      expect(rowWords(tester), endsWith('points last a year · points cannot be spent yet'));
      await tapKey(tester, 'points');
      expect(said(tester, 'points-says'), contains('Further down: what points are worth when a guest spends them.'));
      expect(said(tester, 'points-spending'), 'Spending points');
      expect(said(tester, 'points-spend-says'), contains('as a discount called Points'));
      expect(said(tester, 'points-spend-says'), contains('in every report, and no sale is hidden'));
      expect(said(tester, 'points-spend-says'), contains('Nobody spends until you set what points are worth.'));
      // off: the box is empty, and says what to type
      expect(box(tester, 'points-worth').controller!.text, '');
      expect(
        box(tester, 'points-worth').decoration!.helperText,
        'Off: points cannot be spent. Set 5 and 100 points take \$5.00 off',
      );
      // nothing off alcoholic drinks, and a manager's PIN, until somebody says otherwise
      expect((on(tester, 'points-spend-alcohol'), on(tester, 'points-spend-pin')), (false, true));
      expect(find.text('Off: points take nothing off the drinks on a check'), findsOneWidget);
      expect(find.text('Whoever may approve a discount puts in their PIN each time'), findsOneWidget);
      expect(said(tester, 'points-spend-since'), isNot(contains('Last set')));

      await type(tester, 'points-worth', '5');
      expect(
        box(tester, 'points-worth').decoration!.helperText,
        'A guest who spends \$100.00 earns 100 points, worth \$5.00: 5% back',
      );
      expect(t.hub.pointsSaves, isEmpty); // nothing is saved before Save
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.pointsAuth, 'Bearer tok-admin');
      final saved = t.hub.pointsSaves.single;
      expect((saved['worth'], saved['spend_alcohol'], saved['spend_pin']), ('5', false, true));
      expect(saved['per_dollar'], '1'); // earning is saved as it stood
      expect(rowWords(tester), endsWith('points last a year · 100 points take \$5.00 off'));
      await stop(tester);
    });

    testWidgets('a worth is changed, drinks and the PIN are switches, and an empty box turns spending off', (
      tester,
    ) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      expect(rowWords(tester), endsWith('100 points take \$10.00 off'));
      await tapKey(tester, 'points');
      expect(box(tester, 'points-worth').controller!.text, '10');
      expect(said(tester, 'points-spend-since'), contains('Last set Nov 10, 2026 (Mike).'));
      expect(said(tester, 'points-spend-since'), contains('a check that already spends points keeps what they took'));
      await type(tester, 'points-worth', '2.50');
      expect(
        box(tester, 'points-worth').decoration!.helperText,
        'A guest who spends \$100.00 earns 100 points, worth \$2.50: 2.5% back',
      );
      await tapKey(tester, 'points-spend-alcohol');
      expect(find.text('Points take money off drinks like food'), findsOneWidget);
      await tapKey(tester, 'points-spend-pin');
      expect(find.text("Off: anybody with the check open can spend a guest's points"), findsOneWidget);
      await tapKey(tester, 'points-save');
      final saved = t.hub.pointsSaves.single;
      expect((saved['worth'], saved['spend_alcohol'], saved['spend_pin']), ('2.5', true, false));
      expect(rowWords(tester), endsWith('100 points take \$2.50 off'));
      // an empty box is a worth of nothing: off, and what guests earned stays theirs
      await tapKey(tester, 'points');
      expect((on(tester, 'points-spend-alcohol'), on(tester, 'points-spend-pin')), (true, false));
      await type(tester, 'points-worth', '');
      expect(enabled(tester, 'points-save'), isTrue);
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.last['worth'], '0');
      expect(rowWords(tester), endsWith('points cannot be spent yet'));
      await stop(tester);
    });

    testWidgets('what is no worth cannot be saved, and says why', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent);
      await tapKey(tester, 'points');
      await type(tester, 'points-worth', '250');
      expect(box(tester, 'points-worth').decoration!.errorText, 'An amount from 0 to 100 dollars, like 5 or 2.50');
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-worth', '1.005');
      expect(enabled(tester, 'points-save'), isFalse);
      await type(tester, 'points-worth', '100');
      expect(box(tester, 'points-worth').decoration!.errorText, isNull);
      expect(enabled(tester, 'points-save'), isTrue);
      expect(t.hub.pointsSaves, isEmpty);
      await stop(tester);
    });

    testWidgets('a hub from before spending: the dialog has none of it and a save says nothing of worth', (
      tester,
    ) async {
      final t = await pumpLocation(tester, points: Hub.pointsOn);
      expect(rowWords(tester), endsWith('points last a year'));
      await tapKey(tester, 'points');
      expect(said(tester, 'points-says'), contains('this hub cannot spend them yet (update it)'));
      for (final name in ['points-spending', 'points-worth', 'points-spend-alcohol', 'points-spend-pin']) {
        expect(key(name), findsNothing, reason: name);
      }
      await type(tester, 'points-rate', '2');
      await tapKey(tester, 'points-save');
      expect(t.hub.pointsSaves.single.keys, isNot(contains('worth')));
      expect(t.hub.pointsSaves.single.keys, isNot(contains('spend_pin')));
      await stop(tester);
    });

    testWidgets('on a small phone with large type the dialog is whole, spending and all', (tester) async {
      final t = await pumpLocation(tester, points: Hub.pointsSpent, size: const Size(320, 640), type: 1.3);
      await tapKey(tester, 'points');
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(key('points-worth'));
      await type(tester, 'points-worth', '7.5');
      await tapKey(tester, 'points-spend-alcohol');
      await tapKey(tester, 'points-spend-pin');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'points-save');
      expect(find.byType(PointsDialog), findsNothing);
      expect(t.hub.points!['spend'], {'worth': '7.5', 'alcohol': true, 'pin': false, 'on': true});
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('the way in, from the Discount sheet', () {
    testWidgets('nothing says points on a hub from before spending, or where nobody set a worth', (tester) async {
      final t = await pumpCheck(
        tester,
        hub: (hub) => hub
          ..customers[customers.lindaDigits] = lindaCard()
          ..check = lindasBill()
          ..rules = discounts.rules,
        order: lindasCheck(),
      );
      await openSheet(tester);
      expect(key('reason:loyalty'), findsOneWidget); // the reasons are there as they were
      expect(key('spend-points-chip'), findsNothing);
      expect(find.textContaining('points'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      // the hub knows of spending, and the owner set no worth: still not a word
      t.hub.spendOffer = Hub.spendable(on: false, worth: '0', points: null, most: 0, amount: '0.00', why: 'off');
      await openSheet(tester);
      expect(key('spend-points-chip'), findsNothing);
      expect(find.textContaining('points'), findsNothing);
      expect(t.hub.spendAsks, ['o1']);
      await stop(tester);
    });

    testWidgets('where points can be spent the sheet offers it, with a lock where a PIN is asked for', (tester) async {
      final t = await pumpLindas(tester);
      await openSheet(tester);
      expect(find.text("The guest's points"), findsOneWidget);
      expect(find.descendant(of: key('spend-points-chip'), matching: find.text('Spend points')), findsOneWidget);
      expect(find.descendant(of: key('spend-points-chip'), matching: find.byIcon(Icons.lock_outline)), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      t.hub.spendOffer = Hub.spendable(pin: false);
      await openSheet(tester);
      expect(find.descendant(of: key('spend-points-chip'), matching: find.byIcon(Icons.lock_outline)), findsNothing);
      expect(sent(t.hub), isEmpty); // looking sends nothing
      await stop(tester);
    });
  });

  group('spending', () {
    testWidgets('the box says whose points, what they are worth and the most this check takes', (tester) async {
      final t = await pumpLindas(tester);
      await askToSpend(tester);
      expect(said(tester, 'spend-has'), 'Linda Chen has 240 points. 100 points take \$10.00 off.');
      expect(
        said(tester, 'spend-most'),
        'This check takes up to 175 points: \$17.45 off. Nothing comes off alcoholic drinks.',
      );
      expect(key('spend-why'), findsNothing);
      // it starts at the most, and says what any other count takes off
      expect(box(tester, 'spend-points').controller!.text, '175');
      expect(box(tester, 'spend-points').decoration!.helperText, 'Takes \$17.45 off the check');
      await type(tester, 'spend-points', '50');
      expect(box(tester, 'spend-points').decoration!.helperText, 'Takes \$5.00 off the check');
      expect(said(tester, 'spend-says'), contains('It goes on the check as a discount called Points.'));
      expect(said(tester, 'spend-says'), contains("Take it off again and the points are the guest's again."));
      expect(said(tester, 'spend-says'), endsWith('A manager puts in their PIN next.'));
      expect(find.descendant(of: key('spend-go'), matching: find.text('Manager PIN')), findsOneWidget);
      // no number is shown: the name, never the phone
      expect(find.textContaining('1234'), findsNothing);
      await tapKey(tester, 'spend-cancel');
      expect(find.byType(SpendPointsDialog), findsNothing);
      expect(sent(t.hub), isEmpty);
      await stop(tester);
    });

    testWidgets('a manager puts in their PIN, and the check gets a row called Points', (tester) async {
      final t = await pumpLindas(tester);
      expect(stripPoints(tester), '240 pts');
      await askToSpend(tester);
      await type(tester, 'spend-points', '50');
      await tapKey(tester, 'spend-go');
      expect(find.byType(ApprovalDialog), findsOneWidget);
      expect(find.text('Spending points needs a manager.'), findsOneWidget);
      await enterPin(tester, '1111'); // Amy is no manager
      expect(find.text('Only a manager can approve this'), findsOneWidget);
      expect(sent(t.hub), isEmpty);
      await enterPin(tester, '9999');
      expect(find.byType(ApprovalDialog), findsNothing);
      expect(t.hub.pins, ['1111', '9999']);
      expect(t.hub.purposes, ['adjust', 'adjust']); // whoever may approve a discount

      // the screen says how many points and who; what they take off is the hub's to say
      final (kind, data) = sent(t.hub).single;
      expect(kind, 'discount');
      expect(data['discount_id'], isNotEmpty);
      expect({...data}..remove('discount_id'), {
        'reason': 'points',
        'points': 50,
        'applied_by': 'Amy',
        'approval': 'tok-o1',
      });

      final id = data['discount_id'] as String;
      expect(
        find.descendant(of: key('discount-$id'), matching: find.text('Points · 50 points · Mike approved')),
        findsOne,
      );
      expect(find.descendant(of: key('discount-$id'), matching: find.text('(5.00)')), findsOne);
      expect(find.textContaining('13.32'), findsWidgets); // $12.45 and its tax: less tax, as with any discount
      // the guest has 50 fewer, and the strip says so without anybody asking
      expect(stripPoints(tester), '190 pts');
      await stop(tester);
    });

    testWidgets('where the owner asks for no PIN the points go on at once', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false));
      await askToSpend(tester);
      expect(said(tester, 'spend-says'), isNot(contains('PIN')));
      expect(find.descendant(of: key('spend-go'), matching: find.text('Spend')), findsOneWidget);
      await tapKey(tester, 'spend-go'); // the most, as the box opened
      expect(find.byType(ApprovalDialog), findsNothing);
      final (kind, data) = sent(t.hub).single;
      expect((kind, data['reason'], data['points'], data['applied_by']), ('discount', 'points', 175, 'Amy'));
      expect(data.containsKey('approval'), isFalse);
      expect(t.hub.pins, isEmpty);
      expect(find.text('Points · 175 points'), findsOneWidget);
      expect(find.text('(17.45)'), findsOneWidget);
      expect(stripPoints(tester), '65 pts');
      await stop(tester);
    });

    testWidgets('a manager who walks away spends nothing', (tester) async {
      final t = await pumpLindas(tester);
      await askToSpend(tester);
      await tapKey(tester, 'spend-go');
      expect(find.byType(ApprovalDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sent(t.hub), isEmpty);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });

    testWidgets('a tap on the row takes the points off again, and they are the guest\'s again', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false));
      await askToSpend(tester);
      await type(tester, 'spend-points', '100');
      await tapKey(tester, 'spend-go');
      final id = sent(t.hub).single.$2['discount_id'] as String;
      expect(find.text('Points · 100 points'), findsOneWidget);
      expect(stripPoints(tester), '140 pts');
      // spent already: the box says so, and how to spend another amount
      await askToSpend(tester);
      expect(said(tester, 'spend-why'), startsWith('100 points are spent on this check already: \$10.00 off.'));
      expect(said(tester, 'spend-why'), contains('tap the Points row on the check'));
      expect(key('spend-points'), findsNothing);
      expect(key('spend-go'), findsNothing);
      await tapKey(tester, 'spend-cancel');

      await tapKey(tester, 'discount-$id');
      expect(sent(t.hub).last.$1, 'remove_discount');
      expect(sent(t.hub).last.$2, {'discount_id': id});
      expect(key('discount-$id'), findsNothing);
      expect(find.textContaining('18.67'), findsWidgets);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });

    testWidgets('on a phone the way in is the Discount icon, and the row is on the Check tab', (tester) async {
      final t = await pumpCheck(tester, hub: spending(), order: lindasCheck(), size: const Size(390, 844));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Discount')); // the icon alone on a phone
      await tester.pumpAndSettle();
      await tapKey(tester, 'spend-points-chip');
      final dialog = tester.getRect(find.byType(AlertDialog));
      expect(dialog.left >= 0 && dialog.right <= 390, isTrue);
      await type(tester, 'spend-points', '50');
      await tapKey(tester, 'spend-go');
      await enterPin(tester, '9999');
      expect(sent(t.hub).single.$2['points'], 50);
      expect(stripPoints(tester), '190 pts');
      await tester.tap(theCheckTab);
      await tester.pumpAndSettle();
      // (a test's letters are twice as wide as a device's: who approved it has no room there)
      expect(find.text('Points · 50 points'), findsOneWidget);
      expect(find.text('(5.00)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said in its words, and nothing comes off', (tester) async {
      final t = await pumpLindas(tester, offer: Hub.spendable(pin: false));
      t.hub.refuseSpend = ('not_enough', 'This guest has 40 points, not 50.');
      await askToSpend(tester);
      await type(tester, 'spend-points', '50');
      await tapKey(tester, 'spend-go');
      expect(sent(t.hub).single.$1, 'discount');
      expect(t.outbox.lastRefusal, 'This guest has 40 points, not 50.');
      expect(find.textContaining('This guest has 40 points, not 50.'), findsOneWidget);
      expect(find.textContaining('Points ·'), findsNothing);
      expect(stripPoints(tester), '240 pts');
      await stop(tester);
    });
  });

  group('the box, where it asks and where it cannot', () {
    testWidgets('only a count the check takes can be spent', (tester) async {
      final popped = await pumpBox(tester, Hub.spendable());
      // the line under the box is there whatever stands in it, a mistake or nothing: the box and the button
      // under it stay where they are (docs/nothing-shifts.md, "Under a box"). What comes off the check is
      // said in that line too, and is not measured here: in a test's letters, each as wide as it is tall,
      // those words take two lines
      List<Rect> places() => [tester.getRect(key('spend-points')), tester.getRect(key('spend-go'))];
      await type(tester, 'spend-points', '');
      final before = places();
      await type(tester, 'spend-points', '300'); // more than the check takes
      expect(box(tester, 'spend-points').decoration!.errorText, 'At most 175 points on this check');
      expect(enabled(tester, 'spend-go'), isFalse);
      expect(places(), before);
      await type(tester, 'spend-points', '');
      expect(box(tester, 'spend-points').decoration!.errorText, isNull); // an empty box nags nobody
      expect(enabled(tester, 'spend-go'), isFalse);
      expect(places(), before);
      await type(tester, 'spend-points', '0');
      expect(box(tester, 'spend-points').decoration!.errorText, 'Say how many points');
      expect(enabled(tester, 'spend-go'), isFalse);
      expect(places(), before);
      // digits only: a point is whole
      expect(box(tester, 'spend-points').inputFormatters!.single, FilteringTextInputFormatter.digitsOnly);
      await type(tester, 'spend-points', '120');
      expect(enabled(tester, 'spend-go'), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done); // Enter in the box is Spend
      await tester.pumpAndSettle();
      expect(popped, [120]);
    });

    testWidgets('points worth less than a cent each: too few take nothing off, and cannot be spent', (tester) async {
      final popped = await pumpBox(tester, Hub.spendable(worth: '0.5', most: 240, amount: '1.20', pin: false));
      expect(said(tester, 'spend-has'), 'Linda Chen has 240 points. 100 points take \$0.50 off.');
      await type(tester, 'spend-points', '1');
      expect(box(tester, 'spend-points').decoration!.errorText, 'Too few to take a cent off');
      expect(enabled(tester, 'spend-go'), isFalse);
      await type(tester, 'spend-points', '7');
      expect(box(tester, 'spend-points').decoration!.helperText, 'Takes \$0.03 off the check');
      await tapKey(tester, 'spend-go');
      expect(popped, [7]);
    });

    testWidgets('where drinks count the box does not say they do not, and a guest with no name is "This guest"', (
      tester,
    ) async {
      await pumpBox(tester, Hub.spendable(alcohol: true), guest: '  ');
      expect(said(tester, 'spend-has'), startsWith('This guest has 240 points.'));
      expect(said(tester, 'spend-most'), 'This check takes up to 175 points: \$17.45 off.');
    });

    testWidgets('where nothing can be spent the box says why, and has nothing to tap but Close', (tester) async {
      Map<String, dynamic> not(String why, {bool guest = true, int? points = 240, Map<String, dynamic>? spent}) =>
          Hub.spendable(why: why, guest: guest, points: points, most: 0, amount: '0.00', spent: spent);
      final cases = {
        not('no_guest', guest: false, points: null): (
          null,
          "No guest's number is on this check. Type it first, then spend their points.",
        ),
        not('no_points', points: 0): (
          'Linda Chen has 0 points. 100 points take \$10.00 off.',
          'This guest has no points.',
        ),
        not('nothing'): (
          'Linda Chen has 240 points. 100 points take \$10.00 off.',
          'Nothing on this check can be paid with points. Points take nothing off alcoholic drinks.',
        ),
        not('closed'): (
          'Linda Chen has 240 points. 100 points take \$10.00 off.',
          'This check is closed. Reopen it to spend points.',
        ),
      };
      for (final MapEntry(key: offer, value: (has, why)) in cases.entries) {
        final popped = await pumpBox(tester, offer);
        if (has == null) {
          expect(key('spend-has'), findsNothing);
        } else {
          expect(said(tester, 'spend-has'), has);
        }
        expect(said(tester, 'spend-why'), why);
        for (final name in ['spend-most', 'spend-points', 'spend-says', 'spend-go']) {
          expect(key(name), findsNothing, reason: '${offer['why']}: $name');
        }
        expect(find.descendant(of: key('spend-cancel'), matching: find.text('Close')), findsOneWidget);
        await tapKey(tester, 'spend-cancel');
        expect(popped, [null]);
      }
    });

    testWidgets('on a small phone with large type, light and dark, the box is whole', (tester) async {
      for (final dark in [false, true]) {
        final popped = await pumpBox(tester, Hub.spendable(), size: const Size(320, 568), textScale: 1.3, dark: dark);
        expect(tester.takeException(), isNull);
        final dialog = tester.getRect(find.byType(AlertDialog));
        expect(dialog.left >= 0 && dialog.right <= 320, isTrue);
        await type(tester, 'spend-points', '99999'); // the longest thing it says under the box
        expect(tester.takeException(), isNull);
        await type(tester, 'spend-points', '60');
        await tapKey(tester, 'spend-go');
        expect(popped, [60]);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('in the guest list', () {
    Future<Terminal> pumpSpent(WidgetTester tester, {Size? size}) => pumpGuests(
      tester,
      guests: yearOfSpending(),
      size: size ?? const Size(1100, 3600),
      before: (hub) => hub.guestDetails = {linda: lindaWhoSpent()},
    );

    test('a guest, a visit and the sums say the points spent; an older hub says none', () {
      final report = GuestsReport.fromJson(yearOfSpending());
      final spender = report.guests.firstWhere((guest) => guest.phone == linda);
      expect((spender.points, spender.pointsSpent), (49, 50));
      expect(report.totals.pointsSpent, 50);
      expect(report.points!.spend.on, isTrue);
      final detail = GuestDetail.fromJson(lindaWhoSpent());
      final pickup = detail.latest.firstWhere((visit) => visit.orderId == 'l5');
      expect((pickup.pointsSpent, pickup.spentSaid), (50, 'spent 50 points'));
      expect(
        detail.latest.where((visit) => visit.orderId != 'l5').map((visit) => visit.spentSaid),
        everyElement(isNull),
      );
      // a hub from before spending
      final older = GuestsReport.fromJson(yearOfPoints());
      expect((older.totals.pointsSpent, older.guests.first.pointsSpent, older.points!.spend.on), (0, 0, false));
    });

    testWidgets('the list says what points are worth and what the guests spent of them', (tester) async {
      await pumpSpent(tester);
      expect(row(tester, 'guests-points'), [
        'Their points',
        '112',
        '1 point a dollar · they last a year · 100 points take \$10.00 off · 50 points spent',
      ]);
      expect(row(tester, 'guest-row:$linda').join(' | '), contains('49 points'));
      expect(said(tester, 'guests-note'), contains('Points a guest spent are off their count'));
      expect(said(tester, 'guests-note'), contains('the money they took off is a discount on that check'));
    });

    testWidgets('an open guest: what they have, what they spent, and the visit they spent it on', (tester) async {
      await pumpSpent(tester);
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(said(tester, 'guest-points:$linda'), '49 points · 31 of them count until Nov 13, 2027 · 50 spent');
      expect(row(tester, 'guest-visit:$linda:l5').join(' | '), contains('31 points · spent 50 points'));
      expect(row(tester, 'guest-visit:$linda:l4').join(' | '), isNot(contains('spent')));
      // a guest who spent none says nothing of it
      await guests.tapKey(tester, 'guest-row:$omar');
      expect(said(tester, 'guest-points:$omar'), 'No points now');
    });

    testWidgets('on a small phone the line under their points is whole', (tester) async {
      await pumpSpent(tester, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      expect(row(tester, 'guests-points').last, endsWith('100 points take \$10.00 off · 50 points spent'));
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(said(tester, 'guest-points:$linda'), endsWith('50 spent'));
      expect(tester.takeException(), isNull);
    });
  });

  group("in the check's history", () {
    test('points spent, and taken back off, in words of their own', () {
      expect(words('discount', {'name': 'Points', 'kind': 'amount', 'value': '5.00', 'points': 50, 'dish': ''}), [
        'Spent 50 points: \$5.00 off the check',
      ]);
      expect(words('discount', {'name': 'Points', 'kind': 'amount', 'value': '0.10', 'points': 1, 'dish': ''}), [
        'Spent 1 point: \$0.10 off the check',
      ]);
      expect(words('discount_removed', {'name': 'Points', 'points': 50, 'dish': ''}), [
        "Took the points back off: 50 points are the guest's again",
      ]);
      // any other discount reads as it did
      expect(
        words('discount', {'name': 'Loyalty reward', 'kind': 'amount', 'value': '5.00', 'dish': ''}).first,
        isNot(contains('point')),
      );
    });
  });
}
