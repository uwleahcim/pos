import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'hub.dart';
import 'print_layouts_test.dart' show byKey, show;

/// The two switches of the Dishes field of a ticket and of a pack sheet, "Show English names" and "Show
/// Chinese names" (docs/kitchen-names.md): a dish has a name for its ticket in each language, and a paper
/// prints both on a line, the Chinese first, or one of them. The hub lays out what prints; the sample this
/// app draws first is held to the hub's by golden_layouts_test.dart.

final _light = PosTheme.light();

/// The editor of the layouts in the app's own theme, on a hub of today or one a test arranges.
Future<Terminal> pumpEditor(
  WidgetTester tester, {
  Size size = const Size(1100, 1400),
  double scale = 1.0,
  String? paper,
  void Function(Hub hub)? arrange,
}) async {
  final t = await terminal(tester);
  arrange?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: _light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: PrintLayoutsScreen(api: t.api, token: 'tok-admin', initialDocType: paper),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Opens the Dishes field of the layout that is open.
Future<void> openDishes(WidgetTester tester, {String named = 'Dishes, choices & notes'}) async {
  await show(tester, byKey('element:field:dishes'));
  await tester.tap(find.text(named));
  await tester.pumpAndSettle();
  await show(tester, byKey('opt:field:dishes:show_seats'));
}

const english = 'opt:field:dishes:show_english', chinese = 'opt:field:dishes:show_chinese';

bool on(WidgetTester tester, String chip) => tester.widget<FilterChip>(byKey(chip)).selected;

Future<void> tapChip(WidgetTester tester, String chip) async {
  await show(tester, byKey(chip));
  await tester.tap(byKey(chip));
  await tester.pumpAndSettle();
}

/// The dishes a sample paper names, as its lines say them (`1 x ...`).
List<String> dishes(List<PaperStep> steps) => [
  for (final step in steps)
    if (step.kind == 'line' && step.text.contains(' x ') && !step.text.contains('Chopsticks')) step.text,
];

LayoutProfile profileOf(String id, {bool? english, bool? chinese}) {
  final profile = PrintLayoutsSettings.fromJson(Hub.defaultPrintLayouts()).profiles.firstWhere((p) => p.id == id);
  return profile.copyWith(
    elements: [
      for (final el in profile.elements)
        if (el.field == 'dishes')
          el.copyWith(options: {...el.options, 'show_english': ?english, 'show_chinese': ?chinese})
        else
          el,
    ],
  );
}

void main() {
  group('the switches', () {
    test('both languages are on as a field starts, and neither is never what a tap leaves', () {
      const both = {'show_english': true, 'show_chinese': true, 'show_seats': true};
      expect(dishLanguage(both), isNull);
      final onlyChinese = withDishLanguage(both, 'show_english', false);
      expect(onlyChinese, {'show_english': false, 'show_chinese': true, 'show_seats': true});
      expect(dishLanguage(onlyChinese), 'zh');
      // turning off the only language that is on turns the other on: the paper changes language
      final onlyEnglish = withDishLanguage(onlyChinese, 'show_chinese', false);
      expect(onlyEnglish, {'show_english': true, 'show_chinese': false, 'show_seats': true});
      expect(dishLanguage(onlyEnglish), 'en');
      expect(withDishLanguage(onlyEnglish, 'show_english', false), onlyChinese);
      expect(withDishLanguage(onlyEnglish, 'show_chinese', true), both);
      // what a hub from before the switches keeps (neither said), and neither on, are both
      expect(dishLanguage(const {'show_seats': true}), isNull);
      expect(dishLanguage(const {'show_english': false, 'show_chinese': false}), isNull);
      expect(both, {'show_english': true, 'show_chinese': true, 'show_seats': true}); // (what was given is not changed)
    });

    testWidgets('Dishes has a switch for each language, both on, beside its other switches', (tester) async {
      await pumpEditor(tester);
      await openDishes(tester);
      expect(find.descendant(of: byKey(english), matching: find.text('Show English names')), findsOneWidget);
      expect(find.descendant(of: byKey(chinese), matching: find.text('Show Chinese names')), findsOneWidget);
      expect((on(tester, english), on(tester, chinese)), (true, true));
      // they are chips of the same row as "Show seat / bag", and drawn as every chip of the app is: no check mark
      final seats = tester.widget<FilterChip>(byKey('opt:field:dishes:show_seats'));
      for (final chip in [english, chinese]) {
        final drawn = tester.widget<FilterChip>(byKey(chip));
        expect((drawn.showCheckmark, drawn.avatar), (seats.showCheckmark, seats.avatar));
        expect(tester.getSize(byKey(chip)).height, tester.getSize(byKey('opt:field:dishes:show_seats')).height);
      }
      expect(ChipTheme.of(tester.element(byKey(english))).showCheckmark, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap turns one language off, and the paper beside it names its dishes in the other', (tester) async {
      final t = await pumpEditor(tester);
      await openDishes(tester);
      expect(find.textContaining("左宗鸡 General Gao's Chicken (Qt)"), findsOneWidget);

      await tapChip(tester, english);
      expect((on(tester, english), on(tester, chinese)), (false, true));
      expect(find.textContaining("General Gao's Chicken"), findsNothing);
      expect(find.textContaining('1 x 左宗鸡 (Qt)'), findsOneWidget);

      // the last language on cannot be turned off: the tap changes the paper to the other one
      await tapChip(tester, chinese);
      expect((on(tester, english), on(tester, chinese)), (true, false));
      expect(find.textContaining("1 x General Gao's Chicken (Qt)"), findsOneWidget);
      expect(find.textContaining('左宗鸡'), findsNothing);

      await tester.tap(byKey('layouts-save'));
      await tester.pumpAndSettle();
      final kept = ((t.hub.printLayouts!['profiles'] as List).cast<Map<String, dynamic>>()).firstWhere(
        (p) => p['id'] == 'ticket-default',
      );
      final field = (kept['elements'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['field'] == 'dishes');
      expect((field['options'] as Map)['show_english'], isTrue);
      expect((field['options'] as Map)['show_chinese'], isFalse);
      expect((field['options'] as Map)['show_seats'], isTrue); // (and nothing else of the field changed)
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pack sheet has the same two switches', (tester) async {
      await pumpEditor(tester, paper: 'pack');
      await openDishes(tester, named: 'Dish checklist');
      expect((on(tester, english), on(tester, chinese)), (true, true));
      expect(find.textContaining('本楼捞面 House Lo Mein Tray'), findsOneWidget);
      await tapChip(tester, chinese);
      expect(find.textContaining('[ ] 2 x House Lo Mein Tray'), findsOneWidget);
      expect(find.textContaining('本楼捞面'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hub from before the two names shows neither switch, and Dishes is as it was', (tester) async {
      await pumpEditor(tester, arrange: (hub) => hub.printLayouts = Hub.defaultPrintLayouts(dishLanguages: false));
      await openDishes(tester);
      expect(byKey(english), findsNothing);
      expect(byKey(chinese), findsNothing);
      expect(byKey('opt:field:dishes:show_seats'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (name, size, scale) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('a phone with large type', const Size(390, 844), 1.5),
      ('a tablet', const Size(1180, 820), 1.0),
    ]) {
      testWidgets('the switches fit on $name', (tester) async {
        await pumpEditor(tester, size: size, scale: scale);
        await openDishes(tester);
        await tapChip(tester, english);
        await tapChip(tester, chinese);
        expect((on(tester, english), on(tester, chinese)), (true, false));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the sample paper this app draws', () {
    List<String> drawn(LayoutProfile profile, {String? kind}) =>
        dishes(buildInstantPreview(profile, const [], scenario: kind).expand((page) => page).toList());

    test('a ticket names each dish in both languages, in English or in Chinese', () {
      final seats = RegExp(r' \[s\d\]$');
      String bare(String line) => line.replaceFirst(seats, '');
      expect(drawn(profileOf('ticket-default')).map(bare), [
        "1 x 左宗鸡 General Gao's Chicken (Qt)",
        '2 x 宫保鸡丁 Kung Pao Chicken (Pt)',
        '1 x 麻婆豆腐', // (a dish whose ticket has a Chinese name alone)
      ]);
      expect(drawn(profileOf('ticket-default', chinese: false)).map(bare), [
        "1 x General Gao's Chicken (Qt)",
        '2 x Kung Pao Chicken (Pt)',
        '1 x Mapo Tofu', // (called what the menu calls it)
      ]);
      expect(drawn(profileOf('ticket-default', english: false)).map(bare), [
        '1 x 左宗鸡 (Qt)',
        '2 x 宫保鸡丁 (Pt)',
        '1 x 麻婆豆腐',
      ]);
      // neither is both: no dish is ever left without a name
      expect(drawn(profileOf('ticket-default', english: false, chinese: false)), drawn(profileOf('ticket-default')));
    });

    test('a dish with no Chinese name is in English on a Chinese paper', () {
      final bar = drawn(profileOf('ticket-default', english: false), kind: 'bar');
      expect(bar, hasLength(2));
      expect(bar.first, startsWith('2 x Lychee Martini'));
      final togo = drawn(profileOf('ticket-default', english: false), kind: 'takeout');
      expect(togo.first, startsWith('1 x 左宗鸡 (Qt)'));
      expect(togo.last, startsWith('2 x Spicy Tuna Roll'));
      final pack = drawn(profileOf('pack-default', english: false));
      expect(pack.first, startsWith('[ ] 2 x 本楼捞面'));
      expect(pack.last, startsWith('[ ] 2 x Cucumber Salad Tray'));
    });
  });
}
