import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/cent_rounding.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/screens/cent_rounding_dialog.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'api_transport_test.dart' show ok, refused;
import 'hub.dart';
import 'location_rows.dart';

/// How the location rounds to the cent (docs/rounding.md): a manager picks one of seven rules under
/// Location, each shown on the same few amounts and on an amount somebody types. The arithmetic itself is
/// held to the hub's worked examples in golden_contract_test.dart; here is what a person sees of it.

/// What each rule makes of the amounts every rule is shown on (2.345, 2.355, 2.341, 2.349 and -2.345),
/// worked out by hand.
const shown = {
  'half_up': ['2.35', '2.36', '2.34', '2.35', '-2.34'],
  'half_down': ['2.34', '2.35', '2.34', '2.35', '-2.35'],
  'half_away_from_zero': ['2.35', '2.36', '2.34', '2.35', '-2.35'],
  'half_toward_zero': ['2.34', '2.35', '2.34', '2.35', '-2.34'],
  'half_even': ['2.34', '2.36', '2.34', '2.35', '-2.34'],
  'ceiling': ['2.35', '2.36', '2.35', '2.35', '-2.34'],
  'floor': ['2.34', '2.35', '2.34', '2.34', '-2.35'],
};

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// What a rule's row says each of the shown amounts becomes: the amount and the cent, as they stand either
/// side of the arrow, and as the pair is read aloud ("2.345 is 2.35").
List<(String, String)> examples(WidgetTester tester, String rule) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: find.byKey(ValueKey('cent-examples:$rule')), matching: find.bySubtype<Text>()),
  ))
    (text.textSpan!.toPlainText(includePlaceholders: false), text.semanticsLabel!),
];

/// What every rule's row says the typed amount becomes, by the hub's name for the rule; empty while
/// nothing that is an amount is typed.
Map<String, String> made(WidgetTester tester) => {
  for (final rule in shown.keys)
    if (find.byKey(ValueKey('cent-made:$rule')).evaluate().isNotEmpty)
      rule: tester.widget<Text>(find.byKey(ValueKey('cent-made:$rule'))).data!,
};

Future<void> type(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(const ValueKey('cent-try')), words);
  await tester.pumpAndSettle();
}

FilledButton save(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('cent-save')));

void main() {
  group('the rules', () {
    test('the app knows the seven rules by the names the hub lists them by, in its order', () {
      expect([for (final rule in CentRule.values) rule.id], Hub.centRules);
      expect(CentRule.values.map((rule) => rule.id).toList(), shown.keys.toList());
      expect(CentRule.standard.id, 'half_away_from_zero');
    });

    test('a word that names no rule, and nothing at all, are the standard rule', () {
      expect(CentRule.of('floor'), CentRule.floor);
      expect(CentRule.of('half_even'), CentRule.halfEven);
      for (final said in <Object?>[null, '', 'bankers', 'FLOOR', 7, true, <String>[]]) {
        expect(CentRule.of(said), CentRule.standard, reason: '$said');
      }
    });

    test('every rule has a name and a line of its own on what it does', () {
      expect({for (final rule in CentRule.values) centRuleName(rule)}.length, 7);
      expect({for (final rule in CentRule.values) centRuleAbout(rule)}.length, 7);
      expect(centRuleName(CentRule.halfAwayFromZero), 'Half away from zero');
    });

    test('the hub lists the rules it takes: the app offers those, and all of its own when none is listed', () {
      final kept = CentRounding.fromJson({
        'rule': 'floor',
        'rules': ['floor', 'half_up', 'something_newer'],
        'standard': 'half_up',
      });
      expect((kept.rule, kept.standard), (CentRule.floor, CentRule.halfUp));
      expect(kept.known, [CentRule.halfUp, CentRule.floor], reason: 'in the order the app shows them');
      expect(CentRounding.fromJson({'rule': 'ceiling'}).known, CentRule.values);
      expect(CentRounding.fromJson({'rule': 'ceiling', 'rules': <String>[]}).known, CentRule.values);
      expect(CentRounding.fromJson(const {}).rule, CentRule.standard);
    });
  });

  group('an amount typed to try the rules', () {
    Map<String, String> by(String typed) => {for (final rule in CentRule.values) rule.id: triedAmount(typed)!.by(rule)};

    test('an amount with more places than cents is rounded by each rule', () {
      expect(triedAmount('12.345')!.words, '12.345');
      expect(by('12.345'), {
        'half_up': '12.35',
        'half_down': '12.34',
        'half_away_from_zero': '12.35',
        'half_toward_zero': '12.34',
        'half_even': '12.34',
        'ceiling': '12.35',
        'floor': '12.34',
      });
    });

    test('the amounts every rule is shown on come to what they come to by hand', () {
      for (final rule in CentRule.values) {
        expect([for (final amount in centExamples) triedAmount(amount)!.by(rule)], shown[rule.id], reason: rule.id);
      }
    });

    test('a percentage of an amount is worked out first, and read back with every place it has', () {
      final tried = triedAmount('6.25% of 10.00')!;
      expect(tried.words, '6.25% of 10.00 is 0.625');
      expect(by('6.25% of 10.00'), {
        'half_up': '0.63',
        'half_down': '0.62',
        'half_away_from_zero': '0.63',
        'half_toward_zero': '0.62',
        'half_even': '0.62',
        'ceiling': '0.63',
        'floor': '0.62',
      });
      // written loosely: no "of", spaces anywhere, capitals
      expect(triedAmount('18 % 12.25')!.words, '18% of 12.25 is 2.205');
      expect(triedAmount(' 7%OF 9.99 ')!.words, '7% of 9.99 is 0.6993');
      expect(by('7% of 9.99')['ceiling'], '0.70');
      expect(by('7% of 9.99')['floor'], '0.69');
      expect(by('7% of 9.99')['half_even'], '0.70');
    });

    test('a dollar sign and the commas of thousands are passed over', () {
      expect(triedAmount(r'$1,234.565')!.words, '1234.565');
      expect(by(r'$1,234.565')['half_even'], '1234.56');
      expect(by(r'$1,234.565')['half_up'], '1234.57');
      expect(triedAmount(r'8.875% of $1,000.04')!.words, '8.875% of 1000.04 is 88.75355');
    });

    test('below zero, up and away from zero part', () {
      expect(by('-0.125'), {
        'half_up': '-0.12',
        'half_down': '-0.13',
        'half_away_from_zero': '-0.13',
        'half_toward_zero': '-0.12',
        'half_even': '-0.12',
        'ceiling': '-0.12',
        'floor': '-0.13',
      });
    });

    test('a whole cent is left as it is by every rule, and read back with its cents', () {
      expect(by('4.10').values.toSet(), {'4.10'});
      expect(by('7').values.toSet(), {'7.00'});
      expect(by('5% of 20').values.toSet(), {'1.00'});
      expect(triedAmount('4.1000')!.words, '4.10');
      expect(triedAmount('5% of 20')!.words, '5% of 20 is 1.00');
    });

    test('what is no amount is nothing to try', () {
      for (final typed in ['', '   ', 'abc', '12.3.4', '5%', '% of 3', 'ten% of 3', '5% of lunch', r'$', '1/3']) {
        expect(triedAmount(typed), isNull, reason: '"$typed"');
      }
    });
  });

  group('the rule under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {String? rule = 'half_away_from_zero', Size? size}) async {
      final t = await terminal(tester);
      t.hub.centRule = rule;
      if (size != null) tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(), // (how wide a box is on a phone is the theme's)
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'cent-rounding');
      return t;
    }

    String rowWords(WidgetTester tester) =>
        ((tester.widget<ListTile>(find.byKey(const ValueKey('cent-rounding'))).subtitle!) as Text).data!;

    ListTile row(WidgetTester tester, String rule) => tester.widget<ListTile>(find.byKey(ValueKey('cent-rule:$rule')));

    testWidgets('the row names the rule and what it makes of half a cent; every rule stands with examples', (
      tester,
    ) async {
      await pumpLocation(tester);
      expect(rowWords(tester), 'Half away from zero: 2.345 is 2.35, 2.355 is 2.36');
      await tapKey(tester, 'cent-rounding');
      expect(find.byType(CentRoundingDialog), findsOneWidget);
      const amounts = ['2.345', '2.355', '2.341', '2.349', '-2.345'];
      for (final rule in shown.entries) {
        expect(examples(tester, rule.key), [
          for (var n = 0; n < amounts.length; n++)
            ('${amounts[n]}${rule.value[n]}', '${amounts[n]} is ${rule.value[n]}'),
        ], reason: rule.key);
      }
      // the rule the location has is the one picked, and the one every check went by until now says so
      expect(
        [for (final rule in shown.keys) row(tester, rule).selected],
        [false, false, true, false, false, false, false],
      );
      expect(find.text('Half away from zero (as it has been until now)'), findsOneWidget);
      expect(find.text('Half even'), findsOneWidget);
      expect(find.byKey(const ValueKey('cent-tax-caution')), findsOneWidget);
      // the arrow between an amount and its cent is drawn, not written: no font is asked for one
      expect(
        find.descendant(of: find.byType(CentRoundingDialog), matching: find.byIcon(Icons.arrow_right_alt)),
        findsNWidgets(35),
      );
      expect(made(tester), isEmpty, reason: 'nothing typed yet');
      expect(save(tester).onPressed, isNull, reason: 'nothing to save until another rule is picked');
    });

    testWidgets('an amount typed in is read back, and every rule says which cent it becomes', (tester) async {
      await pumpLocation(tester);
      await tapKey(tester, 'cent-rounding');
      await type(tester, '12.345');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cent-tried'))).data,
        '12.345. Each rule below says which cent that is.',
      );
      expect(made(tester), {
        'half_up': '12.35',
        'half_down': '12.34',
        'half_away_from_zero': '12.35',
        'half_toward_zero': '12.34',
        'half_even': '12.34',
        'ceiling': '12.35',
        'floor': '12.34',
      });

      await type(tester, '6.25% of 10.00'); // the Massachusetts meals tax on ten dollars
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('cent-tried'))).data,
        '6.25% of 10.00 is 0.625. Each rule below says which cent that is.',
      );
      expect(made(tester), {
        'half_up': '0.63',
        'half_down': '0.62',
        'half_away_from_zero': '0.63',
        'half_toward_zero': '0.62',
        'half_even': '0.62',
        'ceiling': '0.63',
        'floor': '0.62',
      });

      await type(tester, 'a lot');
      expect(find.text('That is no amount'), findsOneWidget);
      expect(find.byKey(const ValueKey('cent-tried')), findsNothing);
      expect(made(tester), isEmpty);

      await tapKey(tester, 'cent-try-clear');
      expect(find.text('That is no amount'), findsNothing);
      expect(find.text('An amount, or a percentage of one'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('cent-try'))).controller!.text, '');
      expect(save(tester).onPressed, isNull, reason: 'trying an amount changes nothing');
    });

    testWidgets('a manager picks another rule and saves it: the hub keeps it and the row says it', (tester) async {
      final t = await pumpLocation(tester);
      await tapKey(tester, 'cent-rounding');
      await tapKey(tester, 'cent-rule:half_even');
      expect(row(tester, 'half_even').selected, isTrue);
      expect(row(tester, 'half_away_from_zero').selected, isFalse);
      expect(t.hub.centRule, 'half_away_from_zero', reason: 'picked, not saved yet');
      await tapKey(tester, 'cent-save');
      expect(find.byType(CentRoundingDialog), findsNothing);
      expect(t.hub.centRule, 'half_even');
      expect(t.hub.centRuleAuth, 'Bearer tok-admin');
      expect(find.text('Orders opened from now on round half even'), findsOneWidget);
      expect(rowWords(tester), 'Half even: 2.345 is 2.34, 2.355 is 2.36');

      // opened again it stands on the rule that was saved, with nothing to save
      await tapKey(tester, 'cent-rounding');
      expect(row(tester, 'half_even').selected, isTrue);
      expect(save(tester).onPressed, isNull);
    });

    testWidgets('picking the rule it already has again leaves nothing to save, and Cancel saves nothing', (
      tester,
    ) async {
      final t = await pumpLocation(tester, rule: 'floor');
      expect(rowWords(tester), 'Floor: 2.345 is 2.34, 2.355 is 2.35');
      await tapKey(tester, 'cent-rounding');
      await tapKey(tester, 'cent-rule:ceiling');
      expect(save(tester).onPressed, isNotNull);
      await tapKey(tester, 'cent-rule:floor');
      expect(save(tester).onPressed, isNull);
      await tapKey(tester, 'cent-rule:ceiling');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(CentRoundingDialog), findsNothing);
      expect((t.hub.centRule, t.hub.centRuleAuth), ('floor', null));
      expect(rowWords(tester), 'Floor: 2.345 is 2.34, 2.355 is 2.35');
    });

    testWidgets("what the hub will not save is said in the dialog, in the hub's own words", (tester) async {
      final t = await pumpLocation(tester);
      t.hub.refuseCentRule = 'rule must be one of half_up, half_down';
      await tapKey(tester, 'cent-rounding');
      await tapKey(tester, 'cent-rule:ceiling');
      await tapKey(tester, 'cent-save');
      expect(find.byType(CentRoundingDialog), findsOneWidget);
      expect(find.text('rule must be one of half_up, half_down'), findsOneWidget);
      expect(t.hub.centRule, 'half_away_from_zero');
      expect(row(tester, 'ceiling').selected, isTrue, reason: 'what was picked is still picked');

      t.hub.refuseCentRule = null;
      await tapKey(tester, 'cent-save');
      expect(find.byType(CentRoundingDialog), findsNothing);
      expect(t.hub.centRule, 'ceiling');
      expect(rowWords(tester), 'Ceiling: 2.345 is 2.35, 2.355 is 2.36');
    });

    testWidgets('a hub older than the choice says so on the row, which opens nothing', (tester) async {
      await pumpLocation(tester, rule: null);
      expect(rowWords(tester), 'This hub is older than the rounding: update it (sudo hubctl update)');
      await tapKey(tester, 'cent-rounding');
      expect(find.byType(CentRoundingDialog), findsNothing);
    });

    testWidgets('on a 320-wide phone the dialog fits, with an amount typed and a rule picked', (tester) async {
      final t = await pumpLocation(tester, size: const Size(320, 568));
      await tapKey(tester, 'cent-rounding');
      expect(find.byType(CentRoundingDialog), findsOneWidget);
      await type(tester, '8.875% of 1,000.04');
      expect(made(tester)['half_even'], '88.75');
      expect(made(tester)['ceiling'], '88.76');
      await tapKey(tester, 'cent-rule:floor');
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'cent-save');
      expect(t.hub.centRule, 'floor');
      expect(tester.takeException(), isNull);
    });
  });

  group('a check opened with no hub', () {
    /// A device that keeps what it read in [folder], on a hub that rounds by [rule] (null: a hub older than
    /// the choice) while [up] says it answers.
    Future<PosApi> device(Directory folder, {required String? Function() rule, required bool Function() up}) async =>
        PosApi(
          Settings(device: 't1', endpoints: const ['http://hub:8000']),
          cache: await ReadCache.open(folder),
          client: MockClient((request) async {
            if (!up()) refused(request);
            return switch (request.url.path) {
              // one tax, the Massachusetts meals tax of 6.25%
              '/orders/o1/check' => ok({
                ...fixture('check'),
                'tax_lines': [(fixture('check')['tax_lines'] as List).first],
                'tax_rate_pct': '6.25',
              }),
              '/settings/cent_rounding' when rule() != null => ok({
                'rule': rule(),
                'rules': Hub.centRules,
                'standard': 'half_away_from_zero',
              }),
              _ => http.Response('{"detail": "Not Found"}', 404),
            };
          }),
        );

    /// What this device makes of the tax on ten dollars for an order nothing answered about: 6.25% of 10.00
    /// is 0.625, half way between two cents.
    String tax(PosApi api) {
      final order = withLocalOps(const Order.empty('o6'), [
        {
          'order_id': 'o6',
          'kind': 'create',
          'data': {'customer_name': 'Linda'},
        },
        {
          'order_id': 'o6',
          'kind': 'add_line',
          'data': {'line_id': 'L1', 'item': 'Egg roll', 'qty': 1},
        },
      ]);
      return estimateCheck(api.savedTaxes, order, {'L1': const LocalLine(unitPrice: '10.00')}).tax;
    }

    test('is estimated by the rule this device last read, and still after the app starts again', () async {
      final folder = await Directory.systemTemp.createTemp('pos_cent_rounding');
      addTearDown(() => folder.delete(recursive: true));
      String? rule = 'half_even';
      var up = true;
      final api = await device(folder, rule: () => rule, up: () => up);
      await api.check('o1');
      expect(tax(api), '0.63', reason: 'the rule was not read yet: the standard one');
      expect((await api.centRounding())!.rule, CentRule.halfEven);
      expect(api.savedTaxes!.centRule, CentRule.halfEven);
      expect(tax(api), '0.62');

      rule = 'ceiling'; // a manager changed it on another terminal
      await api.centRounding();
      expect(tax(api), '0.63');
      rule = 'floor';
      await api.centRounding();
      expect(tax(api), '0.62');

      up = false; // the hub is gone: the rule last read is the rule, and it is what the settings show
      expect((await api.centRounding())!.rule, CentRule.floor);
      final restarted = await device(folder, rule: () => rule, up: () => up);
      expect(restarted.savedTaxes!.centRule, CentRule.floor);
      expect(tax(restarted), '0.62');
      api.dispose();
      restarted.dispose();
    });

    test('the rule a manager saves on this device is the rule of its next estimate at once', () async {
      final folder = await Directory.systemTemp.createTemp('pos_cent_rounding');
      addTearDown(() => folder.delete(recursive: true));
      final hub = Hub()..centRule = 'half_away_from_zero';
      final api = PosApi(
        Settings(device: 't1', endpoints: const ['http://hub:8000']),
        cache: await ReadCache.open(folder),
        client: MockClient(hub.handle),
      );
      await api.cache!.put('taxes', {'tax_rate_pct': '6.25'});
      expect(tax(api), '0.63');
      final saved = await api.saveCentRounding('tok-admin', CentRule.halfDown);
      expect((saved.rule, hub.centRule), (CentRule.halfDown, 'half_down'));
      expect(tax(api), '0.62');
      api.dispose();
    });

    test('a hub older than the choice rounds the standard way, whatever was read before it', () async {
      final folder = await Directory.systemTemp.createTemp('pos_cent_rounding');
      addTearDown(() => folder.delete(recursive: true));
      String? rule = 'floor';
      final api = await device(folder, rule: () => rule, up: () => true);
      await api.check('o1');
      await api.centRounding();
      expect(tax(api), '0.62');
      rule = null; // the terminal is pointed at a hub from before the choice
      expect(await api.centRounding(), isNull);
      expect(api.savedTaxes!.centRule, CentRule.standard);
      expect(tax(api), '0.63');
      api.dispose();
    });

    /// The menu as an order screen shows it, on a hub that rounds by [rule] (null: a hub older than the choice).
    Future<Terminal> pumpMenu(WidgetTester tester, String? rule) async {
      final t = await terminal(tester);
      t.hub.centRule = rule;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MenuPanel(api: t.api, onChosen: (_) {}, by: 'Amy'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('a screen reads the rule as it opens the menu, ahead of the check it may have to estimate', (
      tester,
    ) async {
      final t = await pumpMenu(tester, 'floor');
      expect(t.hub.requests.where((asked) => asked == 'GET /settings/cent_rounding'), hasLength(1));
      expect(find.text("Chef's Specials"), findsOneWidget);
    });

    testWidgets('on a hub older than the choice the menu opens as it always did', (tester) async {
      final t = await pumpMenu(tester, null);
      expect(t.hub.requests, contains('GET /settings/cent_rounding'), reason: 'asked, and answered 404');
      expect(find.text("Chef's Specials"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('with no hub and nothing read, there is nothing to show of the rule', () async {
      final folder = await Directory.systemTemp.createTemp('pos_cent_rounding');
      addTearDown(() => folder.delete(recursive: true));
      final api = await device(folder, rule: () => 'floor', up: () => false);
      await expectLater(api.centRounding(), throwsA(isA<ApiException>()));
      api.dispose();
    });
  });
}
