import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/sales_report.dart' show Change;
import 'package:pos_app/screens/grow_in.dart';
import 'package:pos_app/screens/report_cards.dart';
import 'package:pos_app/screens/span_report.dart' show pairedBars;
import 'package:pos_app/screens/theme.dart';

/// What every report is built of (docs/reports-look.md): the page of cards in one column or two, what
/// stands over it, a card's heading, the tiles a report opens with, and the tag that says how far a figure
/// is from the one before.

final _light = PosTheme.light(), _dark = PosTheme.dark(); // (one each for every pump)

Future<void> _show(WidgetTester tester, Widget body, {Size size = const Size(390, 844), ThemeData? theme}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? _light,
      home: Scaffold(body: body),
    ),
  );
  await tester.pumpAndSettle();
}

/// A card of a report with only its name on it, [tall] high.
Widget _card(String name, {double tall = 60}) => ReportCard(
  key: ValueKey(name),
  children: [SizedBox(height: tall, child: Text(name))],
);

Widget _plain(String name) => SizedBox(key: ValueKey(name), height: 30, child: Text(name));

Rect _at(WidgetTester tester, String name) => tester.getRect(find.byKey(ValueKey(name)));

double _contrast(Color ink, Color paper) {
  final one = ink.computeLuminance(), other = paper.computeLuminance();
  final (light, dark) = one > other ? (one, other) : (other, one);
  return (light + 0.05) / (dark + 0.05);
}

Widget _page({double a = 60, List<Widget>? single}) => ReportPage(
  listKey: const ValueKey('list'),
  lead: [_plain('lead')],
  first: [
    _card('a', tall: a),
    _card('b'),
  ],
  second: [_card('c'), _card('d')],
  single: single,
  foot: [_plain('foot')],
);

Container _tagBox(WidgetTester tester) =>
    tester.widget<Container>(find.descendant(of: find.byType(ChangeTag), matching: find.byType(Container)));

Color? _tagGround(WidgetTester tester) => (_tagBox(tester).decoration! as BoxDecoration).color;

Color? _tagInk(WidgetTester tester) =>
    tester.widget<Text>(find.descendant(of: find.byType(ChangeTag), matching: find.bySubtype<Text>())).style?.color;

const Change _up = (words: 'up 12%', up: true), _down = (words: 'down 2%', up: false);

Container _tileBox(WidgetTester tester, String name) =>
    tester.widget<Container>(find.descendant(of: find.byKey(ValueKey(name)), matching: find.byType(Container)).first);

Text _words(WidgetTester tester, String words) => tester.widget<Text>(find.text(words));

/// The words of [said] that go on in the next line, in the middle.
List<String> _brokenIn(WidgetTester tester, String said) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(said), matching: find.byType(RichText)),
  );
  return [
    for (final word in RegExp(r'\S+').allMatches(said))
      if ({
            for (final box in paragraph.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            ))
              box.top.round(),
          }.length >
          1)
        word[0]!,
  ];
}

/// The sizes of the type as the screen has them.
TextTheme _type(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold))).textTheme;

void main() {
  group('how wide a page is', () {
    test('two columns from 840 wide, where the page has two', () {
      expect(ReportPage.isWide(839.9), isFalse);
      expect(ReportPage.isWide(840), isTrue);
      expect(ReportPage.widthIn(390), 390);
      expect(ReportPage.widthIn(700), 640, reason: 'a single column is never wider than a column');
      expect(ReportPage.widthIn(1180), 1180);
      expect(ReportPage.widthIn(1920), 640 * 2 + 12 + 24, reason: 'nor two wider than two');
      expect(ReportPage.widthIn(1180, columns: false), 640);
      expect(ReportPage.widthIn(1920, columns: false), 640);
    });
  });

  group('the page', () {
    testWidgets('on a phone the cards stand one under the other: the lead, the first, the second, the foot', (
      tester,
    ) async {
      await _show(tester, _page());
      final tops = [
        for (final name in const ['lead', 'a', 'b', 'c', 'd', 'foot']) _at(tester, name).top,
      ];
      expect(tops, [...tops]..sort());
      expect(tops.toSet(), hasLength(6));
      for (final name in const ['a', 'b', 'c', 'd']) {
        expect((_at(tester, name).left, _at(tester, name).right), (12, 378), reason: name);
      }
    });

    testWidgets('on a tablet there are two columns, and the report says which card stands in which', (tester) async {
      await _show(tester, _page(), size: const Size(1180, 820));
      final a = _at(tester, 'a'), b = _at(tester, 'b'), c = _at(tester, 'c'), d = _at(tester, 'd');
      // side by side, the tops level, as wide as each other, 12 apart
      expect((a.left, c.right), (12, 1168));
      expect(a.top, c.top);
      expect(a.width, c.width);
      expect(c.left - a.right, 12);
      // each column in its order
      expect((b.left, b.width), (a.left, a.width));
      expect((d.left, d.width), (c.left, c.width));
      expect(b.top, a.bottom); // (a card's box holds the 12 under it)
      expect(d.top, c.bottom);
      // the lead and the foot run across both
      expect(_at(tester, 'lead').bottom, lessThanOrEqualTo(a.top));
      expect((_at(tester, 'lead').left, _at(tester, 'lead').right), (12, 1168));
      expect(_at(tester, 'foot').top, greaterThanOrEqualTo(b.bottom));
      expect(_at(tester, 'foot').top, greaterThanOrEqualTo(d.bottom));
      expect((_at(tester, 'foot').left, _at(tester, 'foot').right), (12, 1168));
    });

    testWidgets('a card that grows moves no card of the other column, and none to the other side', (tester) async {
      await _show(tester, _page(), size: const Size(1180, 820));
      final c = _at(tester, 'c'), d = _at(tester, 'd'), b = _at(tester, 'b');
      await _show(tester, _page(a: 400), size: const Size(1180, 820));
      expect(_at(tester, 'c'), c);
      expect(_at(tester, 'd'), d);
      // the one under it is further down in its own column
      expect(_at(tester, 'b').left, b.left);
      expect(_at(tester, 'b').top, b.top + 340);
    });

    testWidgets('a page can say another order for one column; its two columns stay as they are', (tester) async {
      final order = [_card('a'), _card('c'), _card('d'), _card('b')];
      await _show(tester, _page(single: order));
      final tops = [
        for (final name in const ['lead', 'a', 'c', 'd', 'b', 'foot']) _at(tester, name).top,
      ];
      expect(tops, [...tops]..sort());
      expect(tops.toSet(), hasLength(6));
      await _show(tester, _page(single: order), size: const Size(1180, 820));
      expect(_at(tester, 'b').left, _at(tester, 'a').left);
      expect(_at(tester, 'b').top, _at(tester, 'a').bottom);
      expect(_at(tester, 'c').top, _at(tester, 'a').top);
    });

    testWidgets('a page of one column stays a column wide, in the middle of a wide screen', (tester) async {
      await _show(
        tester,
        ReportPage(listKey: const ValueKey('list'), first: [_card('a'), _card('b')]),
        size: const Size(1180, 820),
      );
      expect((_at(tester, 'list').left, _at(tester, 'list').width), (270, 640));
      expect(_at(tester, 'b').left, _at(tester, 'a').left);
      expect(_at(tester, 'b').top, _at(tester, 'a').bottom);
    });

    testWidgets('on a very wide screen two columns stop at two columns wide, in the middle', (tester) async {
      await _show(tester, _page(), size: const Size(1920, 1080));
      expect((_at(tester, 'list').left, _at(tester, 'list').width), (302, 1316));
      expect(_at(tester, 'a').width, 640);
      expect(_at(tester, 'c').width, 640);
    });

    testWidgets('what stands over a page is drawn over the page\'s own edges', (tester) async {
      Widget over({required bool columns}) => Column(
        children: [
          ReportTop(
            columns: columns,
            child: const SizedBox(key: ValueKey('top'), height: 40, width: double.infinity),
          ),
          Expanded(
            child: ReportPage(listKey: const ValueKey('list'), first: [_card('a')], second: [if (columns) _card('c')]),
          ),
        ],
      );
      for (final (size, columns) in const [
        (Size(390, 844), true),
        (Size(1180, 820), true),
        (Size(1920, 1080), true),
        (Size(1180, 820), false),
      ]) {
        await _show(tester, over(columns: columns), size: size);
        final top = _at(tester, 'top'), list = _at(tester, 'list');
        expect((top.left, top.right), (list.left, list.right), reason: '$size, two columns: $columns');
      }
    });

    testWidgets('a page whose days can leave its second column empty stays as wide as what stands over it', (
      tester,
    ) async {
      Widget over({required bool quiet}) => Column(
        children: [
          const ReportTop(
            child: SizedBox(key: ValueKey('top'), height: 40, width: double.infinity),
          ),
          Expanded(
            child: ReportPage(
              listKey: const ValueKey('list'),
              columns: true,
              first: [_card('a')],
              second: [if (!quiet) _card('c')],
            ),
          ),
        ],
      );
      for (final size in const [Size(390, 844), Size(1180, 820), Size(1920, 1080)]) {
        for (final quiet in [false, true]) {
          await _show(tester, over(quiet: quiet), size: size);
          final top = _at(tester, 'top'), list = _at(tester, 'list');
          expect((list.left, list.right), (top.left, top.right), reason: '$size, a day with nothing: $quiet');
        }
        // one column of cards over the whole of it: no gap where the second column would be
        expect(_at(tester, 'a').width, _at(tester, 'list').width - 24, reason: '$size');
      }
    });

    testWidgets('the bars on a page grow in once, as it opens', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _light,
          home: Scaffold(
            body: ReportPage(
              first: [
                ReportCard(
                  children: [MeterBar(key: const ValueKey('bar'), share: 0.5, color: _light.colorScheme.primary)],
                ),
              ],
            ),
          ),
        ),
      );
      final grown = GrowIn.of(tester.element(find.byKey(const ValueKey('bar'))));
      expect(grown.value, 0);
      await tester.pumpAndSettle();
      expect(grown.value, 1);
    });
  });

  group('a heading', () {
    testWidgets('says the name of the part and what it came to; with nothing to say there is no figure', (
      tester,
    ) async {
      await _show(tester, const ReportCard(children: [ReportHeading('Voids', total: r'$53.00')]));
      expect(_words(tester, 'Voids').style, _type(tester).titleLarge);
      expect(_words(tester, r'$53.00').style?.fontSize, _type(tester).titleLarge?.fontSize);
      expect(tester.getRect(find.text(r'$53.00')).right, tester.getRect(find.byType(ReportHeading)).right);
      await _show(tester, const ReportCard(children: [ReportHeading('Still open')]));
      expect(find.descendant(of: find.byType(ReportHeading), matching: find.bySubtype<Text>()), findsOneWidget);
    });

    testWidgets('a note stands before the total, in quieter words', (tester) async {
      await _show(
        tester,
        const ReportCard(
          children: [ReportHeading('Voids', total: r'$53.00', note: '2 dishes')],
        ),
      );
      final note = tester.getRect(find.text('2 dishes')), total = tester.getRect(find.text(r'$53.00'));
      expect(note.right, lessThan(total.left));
      expect(note.left, greaterThan(tester.getRect(find.text('Voids')).left));
      expect(_words(tester, '2 dishes').style?.color, _light.colorScheme.onSurfaceVariant);
      expect(_words(tester, '2 dishes').style!.fontSize!, lessThan(_words(tester, r'$53.00').style!.fontSize!));
    });

    testWidgets('a total that leaves its name no room stands under it: no word of a name is broken in two', (
      tester,
    ) async {
      const name = 'Comps and discounts', sum = r'$1,234.00';
      for (final (wide, under) in [(800.0, false), (560.0, false), (390.0, true), (320.0, true)]) {
        await _show(
          tester,
          const ReportCard(
            children: [ReportHeading(name, total: sum, note: '25 dishes')],
          ),
          size: Size(wide, 844),
        );
        expect(tester.takeException(), isNull);
        final line = tester.getRect(find.byType(ReportHeading));
        final said = tester.getRect(find.text(name)), total = tester.getRect(find.text(sum));
        expect(total.top >= said.bottom, under, reason: '$wide');
        // it stands at the right end either way, with its note before it
        expect(total.right, moreOrLessEquals(line.right, epsilon: 0.01), reason: '$wide');
        expect(tester.getRect(find.text('25 dishes')).right, lessThan(total.left), reason: '$wide');
        expect(_brokenIn(tester, name), isEmpty, reason: '$wide');
        // (no taller than the name on two lines with the total beside it)
        expect(line.height, lessThanOrEqualTo(4 * _type(tester).titleLarge!.fontSize! * 1.5), reason: '$wide');
      }
    });

    testWidgets('a total wider than a small phone is written smaller, whole, and its name keeps a line of its own', (
      tester,
    ) async {
      await _show(
        tester,
        const ReportCard(children: [ReportHeading('Money taken', total: r'$1,234,567,890.00')]),
        size: const Size(320, 568),
      );
      expect(tester.takeException(), isNull);
      final line = tester.getRect(find.byType(ReportHeading));
      final name = tester.getRect(find.text('Money taken')), total = tester.getRect(find.text(r'$1,234,567,890.00'));
      expect(total.top, greaterThanOrEqualTo(name.bottom));
      expect(total.left, greaterThanOrEqualTo(line.left - 0.01));
      expect(total.right, moreOrLessEquals(line.right, epsilon: 0.01));
      expect(_brokenIn(tester, 'Money taken'), isEmpty);
    });

    testWidgets('a name of two words stands on two lines before its total goes under it', (tester) async {
      await _show(
        tester,
        const ReportCard(children: [ReportHeading('Money taken', total: r'$98.00')]),
        size: const Size(320, 568),
      );
      final name = tester.getRect(find.text('Money taken')), total = tester.getRect(find.text(r'$98.00'));
      expect(total.top, lessThan(name.bottom));
      expect(total.left, greaterThanOrEqualTo(name.right - 0.01));
      expect(name.height, greaterThan(total.height * 1.5)); // (two lines of it)
      expect(_brokenIn(tester, 'Money taken'), isEmpty);
    });

    testWidgets('on whatever width, its name takes two lines at the most beside what it came to', (tester) async {
      const name = 'Comps and other discounts', sum = r'$98.00';
      var beside = 0, under = 0;
      for (var wide = 320.0; wide <= 860; wide += 6) {
        await _show(
          tester,
          const ReportCard(
            children: [ReportHeading(name, total: sum, note: '25 dishes')],
          ),
          size: Size(wide, 844),
        );
        expect(tester.takeException(), isNull, reason: '$wide');
        expect(_brokenIn(tester, name), isEmpty, reason: '$wide');
        if (tester.getRect(find.text(sum)).top >= tester.getRect(find.text(name)).bottom) {
          under++;
          continue;
        }
        beside++;
        final drawn = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(name), matching: find.byType(RichText)),
        );
        final boxes = drawn.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: name.length));
        expect({for (final box in boxes) box.top.round()}.length, lessThanOrEqualTo(2), reason: '$wide');
      }
      expect(beside, greaterThan(10)); // (some of each)
      expect(under, greaterThan(10));
    });
  });

  group('the rows with bars', () {
    testWidgets('the names before the bars are whole where there is room, and never leave a bar none', (tester) async {
      var beside = 0, under = 0;
      for (var wide = 300.0; wide <= 480; wide += 12) {
        await _show(
          tester,
          ReportCard(
            children: [
              Builder(
                builder: (context) => Column(
                  children: pairedBars(context, const [
                    (key: 'wed', label: 'Wed, Nov 11', now: '12345.67', before: '9876.50'),
                    (key: 'thu', label: 'Thu, Nov 5', now: '98.00', before: '0.00'),
                  ], labelWidth: 92),
                ),
              ),
            ],
          ),
          size: Size(wide, 844),
        );
        expect(tester.takeException(), isNull, reason: '$wide');
        final bars = [for (var i = 0; i < 4; i++) tester.getRect(find.byType(MeterBar).at(i))];
        expect({for (final bar in bars) (bar.left, bar.right)}, hasLength(1), reason: '$wide: under each other');
        expect(bars.first.width, greaterThanOrEqualTo(24), reason: '$wide');
        for (final sum in [r'$12,345.67', r'$9,876.50', r'$98.00']) {
          expect(_brokenIn(tester, sum), isEmpty, reason: '$wide');
          expect(tester.getRect(find.text(sum)).left, greaterThanOrEqualTo(bars.first.right - 0.01), reason: '$wide');
        }
        expect(_brokenIn(tester, 'Wed, Nov 11'), isEmpty, reason: '$wide: no word of it is broken');
        final name = tester.getRect(find.text('Wed, Nov 11'));
        expect(name.right, lessThanOrEqualTo(bars.first.left - 7.99), reason: '$wide');
        name.height > 24 ? under++ : beside++;
      }
      expect(beside, greaterThan(5)); // (some of each)
      expect(under, greaterThan(1));
    });
  });

  group('the tag', () {
    testWidgets('more is good news on green and less is bad news on red, with an arrow each way', (tester) async {
      await _show(tester, const Center(child: ChangeTag(_up)));
      expect((_tagGround(tester), _tagInk(tester)), (PosColors.light.fired, PosColors.light.firedText));
      expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
      await _show(tester, const Center(child: ChangeTag(_down)));
      expect(
        (_tagGround(tester), _tagInk(tester)),
        (_light.colorScheme.errorContainer, _light.colorScheme.onErrorContainer),
      );
      expect(find.byIcon(Icons.trending_down_rounded), findsOneWidget);
    });

    testWidgets('where less is the better figure it is the other way round', (tester) async {
      await _show(tester, const Center(child: ChangeTag(_up, lessIsBetter: true)));
      expect(_tagGround(tester), _light.colorScheme.errorContainer);
      await _show(tester, const Center(child: ChangeTag(_down, lessIsBetter: true)));
      expect(_tagGround(tester), PosColors.light.fired);
    });

    testWidgets('a figure that is neither better nor worse for being more is on a plain ground', (tester) async {
      for (final change in const [_up, _down]) {
        await _show(tester, Center(child: ChangeTag(change, judged: false)));
        expect(
          (_tagGround(tester), _tagInk(tester)),
          (_light.colorScheme.surfaceContainerHighest, _light.colorScheme.onSurfaceVariant),
        );
      }
      // and so is one that did not move, or has nothing to stand beside: with no arrow
      for (final Change change in const [(words: 'the same', up: null), (words: 'nothing before', up: null)]) {
        await _show(tester, Center(child: ChangeTag(change)));
        expect(_tagGround(tester), _light.colorScheme.surfaceContainerHighest, reason: change.words);
        expect(find.byType(Icon), findsNothing, reason: change.words);
      }
    });

    testWidgets('the words say which way, whatever the arrow: a time that got quicker has none', (tester) async {
      await _show(tester, const Center(child: ChangeTag((words: '2 min quicker', up: true))));
      expect(find.text('2 min quicker'), findsOneWidget);
      expect(_tagGround(tester), PosColors.light.fired);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('its words read on its ground, in the light and in the dark', (tester) async {
      for (final theme in [_light, _dark]) {
        for (final (change, judged) in const [(_up, true), (_down, true), (_up, false)]) {
          await _show(
            tester,
            Center(child: ChangeTag(change, judged: judged)),
            theme: theme,
          );
          expect(
            _contrast(_tagInk(tester)!, _tagGround(tester)!),
            greaterThanOrEqualTo(4.5),
            reason: '${theme.brightness}, ${change.words}, judged: $judged',
          );
        }
      }
    });

    testWidgets('in a tile too narrow for it, its words wrap inside it', (tester) async {
      await _show(
        tester,
        const Center(child: SizedBox(width: 90, child: ChangeTag((words: 'up 1,234.5% on the week', up: true)))),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(ChangeTag)).width, lessThanOrEqualTo(90));
    });
  });

  group('the tiles', () {
    test('two across on a phone, up to four on a wide screen', () {
      expect([320, 390, 509, 510, 680, 1180, 1920].map((w) => FigureTiles.across(w.toDouble())), [2, 2, 2, 3, 4, 4, 4]);
    });

    test('the rows are filled evenly: as few rows as it takes, none with one tile left over', () {
      expect(FigureTiles.inARow(0, 4), 1);
      expect(FigureTiles.inARow(1, 4), 1);
      expect(FigureTiles.inARow(3, 4), 3);
      expect(FigureTiles.inARow(4, 4), 4);
      expect(FigureTiles.inARow(5, 4), 3, reason: 'three and two, not four and one');
      expect(FigureTiles.inARow(6, 4), 3);
      expect(FigureTiles.inARow(7, 4), 4);
      expect(FigureTiles.inARow(8, 4), 4);
      expect(FigureTiles.inARow(9, 4), 3);
      expect(FigureTiles.inARow(4, 2), 2);
      expect(FigureTiles.inARow(5, 2), 2);
    });

    Widget five() => const SingleChildScrollView(
      padding: EdgeInsets.all(12),
      child: FigureTiles(
        tiles: [
          FigureTile(
            key: ValueKey('net'),
            label: 'Net sales',
            figure: r'$1,210.00',
            change: _up,
            before: r'$1,080.00 before',
            headline: true,
          ),
          FigureTile(key: ValueKey('checks'), label: 'Checks', figure: '41'),
          FigureTile(key: ValueKey('guests'), label: 'Guests', figure: '96', before: '88 before'),
          FigureTile(key: ValueKey('tips'), label: 'Tips', figure: r'$212.40', change: _down),
          FigureTile(key: ValueKey('due'), label: 'Not paid yet', figure: r'$6.16', warn: true),
        ],
      ),
    );

    testWidgets('on a phone they stand two across, each row as tall as its tallest tile', (tester) async {
      await _show(tester, five());
      expect(tester.takeException(), isNull);
      final net = _at(tester, 'net'), checks = _at(tester, 'checks');
      final guests = _at(tester, 'guests'), tips = _at(tester, 'tips'), due = _at(tester, 'due');
      expect((net.left, checks.right), (12, 378));
      expect(net.width, checks.width);
      expect(checks.left - net.right, 8);
      // the tile with two lines less is as tall as its neighbour
      expect((checks.top, checks.height), (net.top, net.height));
      expect((tips.top, tips.height), (guests.top, guests.height));
      expect(guests.top - net.bottom, 8);
      // the one left over has the row to itself
      expect((due.left, due.right), (12, 378));
      expect(due.top - guests.bottom, 8);
    });

    testWidgets('on a tablet five tiles are three and two, the two sharing the width', (tester) async {
      await _show(tester, five(), size: const Size(1180, 820));
      final net = _at(tester, 'net'), checks = _at(tester, 'checks');
      final guests = _at(tester, 'guests'), tips = _at(tester, 'tips'), due = _at(tester, 'due');
      expect({net.top, checks.top, guests.top}, hasLength(1));
      expect({tips.top, due.top}, hasLength(1));
      expect(tips.top, greaterThan(net.bottom));
      expect((net.left, guests.right), (12, 1168));
      expect((tips.left, due.right), (12, 1168));
      expect(tips.width, due.width);
      expect(tips.width, greaterThan(net.width));
      expect(checks.left - net.right, 10);
    });

    testWidgets('narrow tiles are set closer, with a smaller figure; the report\'s own figure stays the largest', (
      tester,
    ) async {
      double? size(String words) => _words(tester, words).style?.fontSize;
      await _show(tester, five());
      expect(size(r'$1,210.00'), _type(tester).headlineSmall?.fontSize);
      expect(size('41'), _type(tester).titleLarge?.fontSize);
      await _show(tester, five(), size: const Size(1180, 820));
      expect(size(r'$1,210.00'), _type(tester).headlineMedium?.fontSize);
      expect(size('41'), _type(tester).headlineSmall?.fontSize);
      expect(size(r'$1,210.00')!, greaterThan(size('41')!));
    });

    testWidgets('the report\'s own figure is on the theme\'s colour, and money to act on is in the colour of trouble', (
      tester,
    ) async {
      for (final theme in [_light, _dark]) {
        final scheme = theme.colorScheme;
        await _show(tester, five(), theme: theme);
        expect((_tileBox(tester, 'net').decoration! as BoxDecoration).color, scheme.primaryContainer);
        expect(_words(tester, r'$1,210.00').style?.color, scheme.onPrimaryContainer);
        expect(_words(tester, 'Net sales').style?.color, scheme.onPrimaryContainer);
        // the others are on the ground of a card
        expect((_tileBox(tester, 'checks').decoration! as BoxDecoration).color, theme.cardTheme.color);
        expect(_words(tester, '41').style?.color, scheme.onSurface);
        expect(_words(tester, 'Checks').style?.color, scheme.onSurfaceVariant);
        expect(_words(tester, r'$6.16').style?.color, scheme.error);
        expect(
          _contrast(scheme.error, theme.cardTheme.color!),
          greaterThanOrEqualTo(4.5),
          reason: '${theme.brightness}',
        );
        expect(
          _contrast(scheme.onPrimaryContainer, scheme.primaryContainer),
          greaterThanOrEqualTo(4.5),
          reason: '${theme.brightness}',
        );
      }
    });

    testWidgets('a tile is read as what it is, the figure, how far it moved, and what it was', (tester) async {
      await _show(tester, five());
      List<String?> read(String name) => [
        for (final text in tester.widgetList<Text>(
          find.descendant(of: find.byKey(ValueKey(name)), matching: find.bySubtype<Text>()),
        ))
          text.data,
      ];
      expect(read('net'), ['Net sales', r'$1,210.00', 'up 12%', r'$1,080.00 before']);
      expect(read('checks'), ['Checks', '41']);
      expect(read('guests'), ['Guests', '96', '88 before']);
      expect(read('tips'), ['Tips', r'$212.40', 'down 2%']);
      // a change with nothing to say is no tag at all
      await _show(
        tester,
        const FigureTiles(
          tiles: [FigureTile(key: ValueKey('none'), label: 'Checks', figure: '0', change: (words: '', up: null))],
        ),
      );
      expect(read('none'), ['Checks', '0']);
      expect(find.byType(ChangeTag), findsNothing);
    });

    testWidgets('a long figure on a small phone with large type is written smaller, never cut', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: _light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: FigureTiles(
                tiles: [
                  FigureTile(
                    key: ValueKey('net'),
                    label: 'Net sales of the four weeks',
                    figure: r'$1,234,567.89',
                    change: (words: 'up 1,234.5%', up: true),
                    before: r'$92,345.10 before',
                    headline: true,
                  ),
                  FigureTile(key: ValueKey('checks'), label: 'Checks', figure: '12,345', before: '268 tables'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final tile = _at(tester, 'net');
      final figure = tester.getRect(find.text(r'$1,234,567.89'));
      expect(figure.left, greaterThanOrEqualTo(tile.left));
      expect(figure.right, lessThanOrEqualTo(tile.right));
      expect((_at(tester, 'checks').top, _at(tester, 'checks').height), (tile.top, tile.height));
    });
  });
}
