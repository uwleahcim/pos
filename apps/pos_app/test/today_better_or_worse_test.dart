import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart' show CategoryWhole, overWholeWords, percentBeside;
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine, movedInk;
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/today.dart';
import 'package:pos_app/words.dart' show together;

import 'dishes_report_test.dart' as sold;
import 'hub.dart';
import 'today_food_cost_test.dart' show costed, foodCost, key, pumpCosted, twoOver;
import 'today_test.dart' show card, said, tonight;

/// Better or worse on Today (docs/today.md, "Better or worse"; docs/food-cost-aim.md, "On Today"): the food
/// cost card says which way the food cost of all the dishes went against the seven days before, and gives
/// each category it names a row of its own, as the list by food cost has it: its food cost, by how much it
/// is over its number, and which way it went. The hub says every figure; these tests are about the card
/// saying them in the list's words and inks, being what it was on a hub that says none of it, and nothing
/// moving by itself.

/// A category as a hub that says which way it is going names it: code, name, the money over, the number it
/// is held to, its food cost, and what that was in the days before (null: nothing with a cost sold then).
typedef Going = (String code, String name, String by, int aim, String cost, String? before);

/// The appetizers rose, the sushi rolls fell and the beers stand where they stood.
const threeOver = <Going>[
  ('sides', 'Appetizers', '142.55', 30, '40.2', '37.5'),
  ('rolls', 'Sushi rolls', '96.20', 30, '38.1', '39.4'),
  ('beer', 'Beer', '26.40', 15, '19.2', '19.2'),
];

/// What the hub says of the seven days before Monday the 16th where it also says what each food cost was in
/// the seven days before those: 32.6% where it was 31.9%, and [over] with a figure each.
Map<String, dynamic> going({String? before = '31.9', int? aim, List<Going> over = threeOver, int? count}) => {
  ...foodCost(aim: aim, count: count ?? over.length, over: const []),
  'before_cost_percent': ?before,
  'over': [
    for (final (code, name, by, held, cost, was) in over)
      {
        'menu': 'dinner',
        'code': code,
        'name': name,
        'over_by': by,
        'aim_percent': held,
        'cost_percent': cost,
        'before_cost_percent': ?was,
      },
  ],
  if ((count ?? over.length) > over.length) 'over_more': (count ?? over.length) - over.length,
};

WeekFoodCost week(Map<String, dynamic> said) => WeekFoodCost.of(said)!;

/// The words of a row of the card, in order: the category, its food cost, and the quieter line under them.
List<String> rowOf(WidgetTester tester, int n) => sold.row(tester, 'today-food-cost-over:$n');

/// The part of the line with that key that says [words], with the ink it is written in.
TextSpan partOf(WidgetTester tester, String line, String words) {
  TextSpan? found;
  for (final text in tester.widgetList<Text>(
    find.descendant(of: key(line), matching: find.bySubtype<Text>(), matchRoot: true),
  )) {
    text.textSpan?.visitChildren((span) {
      if (span is TextSpan && span.text == words) found = span;
      return found == null;
    });
  }
  expect(found, isNotNull, reason: '"$words" in $line');
  return found!;
}

/// The whole line with that key as it reads, whether it is one ink or several.
String lineOf(WidgetTester tester, String line) {
  final text = tester.widget<Text>(key(line));
  return text.data ?? text.textSpan!.toPlainText();
}

final upTop = together('up from 31.9%');
const days = 'The 7 days up to yesterday';
const beside = 'The 7 days up to yesterday, beside the 7 days before';

/// What stands between the days and which way the food cost went: a dot held to the words before it, so no
/// line begins with one.
const dot = '\u00A0· ';

void main() {
  group('what the hub said of which way it is going', () {
    test('is read into names', () {
      final read = week(going());
      expect((read.percent, read.before), ('32.6', '31.9'));
      expect(read.over, [
        (name: 'Appetizers', overBy: '142.55', aimPercent: 30, percent: '40.2', before: '37.5'),
        (name: 'Sushi rolls', overBy: '96.20', aimPercent: 30, percent: '38.1', before: '39.4'),
        (name: 'Beer', overBy: '26.40', aimPercent: 15, percent: '19.2', before: '19.2'),
      ]);
      expect((read.rows, read.beside, read.overCount, read.more), (true, true, 3, 0));
      expect(read.moved, (words: upTop, up: true));
      // more over than it names: the rest are counted, as ever
      expect(week(going(count: 5)).more, 2);
    });

    test('a hub from before says none of it, and the card is what it was', () {
      final read = week(foodCost());
      expect((read.before, read.moved, read.rows, read.beside), (null, null, false, false));
      expect(weekFoodCostWords(read), '$days · ${together('you aim for 30%')}');
      expect(overCategoriesWords(read), twoOver);
    });

    test('a figure of the days before the hub does not say is none, and the rest stands', () {
      // nothing with a cost sold of the sushi rolls then
      final read = week(
        going(
          over: const [
            ('sides', 'Appetizers', '142.55', 30, '40.2', '37.5'),
            ('rolls', 'Sushi rolls', '96.20', 30, '38.1', null),
          ],
        ),
      );
      expect((read.rows, read.beside), (true, true));
      expect(overMoved(read.over[0]), (words: together('up from 37.5%'), up: true));
      expect(overMoved(read.over[1]), isNull);
      // nothing of the days before at all: every row stands, and the days are not said to be held beside any
      final alone = week(
        going(before: null, over: [for (final one in threeOver) (one.$1, one.$2, one.$3, one.$4, one.$5, null)]),
      );
      expect((alone.rows, alone.beside, alone.moved), (true, false, null));
      expect(weekFoodCostWords(alone), days);
      // one row alone has one: that is enough for the days to say what they are held beside
      final oneRow = week(
        going(
          before: null,
          over: [threeOver[0], for (final one in threeOver.skip(1)) (one.$1, one.$2, one.$3, one.$4, one.$5, null)],
        ),
      );
      expect((oneRow.rows, oneRow.beside, oneRow.moved), (true, true, null));
      expect(weekFoodCostWords(oneRow), beside);
      // the food cost of all the dishes alone has one: the days say what they are held beside
      final top = week(going(over: const []));
      expect((top.rows, top.beside), (false, true));
      expect(weekFoodCostWords(top), beside);
    });

    test('what cannot be read of it is left out', () {
      Map<String, dynamic> with_(Map<String, dynamic> more, [Map<String, dynamic> first = const {}]) {
        final said = going();
        final over = [for (final one in said['over'] as List) Map<String, dynamic>.of(one as Map<String, dynamic>)];
        over[0] = {...over[0], ...first};
        return {...said, ...more, 'over': over};
      }

      // a figure that is no figure is none
      for (final nonsense in <Object?>[31.9, 'soon', '', null, true]) {
        final read = week(with_({'before_cost_percent': nonsense}));
        expect((read.before, read.moved), (null, null), reason: '$nonsense');
        // (the rows still say theirs, so the days are still held beside the days before)
        expect(read.beside, isTrue);
        final row = week(with_(const {}, {'before_cost_percent': nonsense}));
        expect(row.over[0].before, isNull, reason: '$nonsense');
        expect((row.rows, overMoved(row.over[0])), (true, null));
      }
      // a category whose food cost or number cannot be read has no row to stand on: the sentence names
      // them all, as on a hub from before
      for (final broken in <Map<String, dynamic>>[
        {'cost_percent': null},
        {'cost_percent': 40.2},
        {'cost_percent': 'high'},
        {'aim_percent': null},
        {'aim_percent': '30'},
      ]) {
        final read = week(with_(const {}, broken));
        expect(read.rows, isFalse, reason: '$broken');
        expect(overCategoriesWords(read), startsWith('3 categories are over their number: Appetizers '));
        // and the food cost of all the dishes still says which way it went
        expect(read.moved, (words: upTop, up: true));
      }
      // where that says nothing of before either, nothing on the card is held beside the days before: the
      // sentence does not say what the rows it stands for would have said
      final unsaid = week(with_(const {}, {'cost_percent': null})..remove('before_cost_percent'));
      expect((unsaid.rows, unsaid.moved, unsaid.beside), (false, null, false));
      expect(weekFoodCostWords(unsaid), days);
    });
  });

  group('the words', () {
    test('which way a food cost went, as the list by food cost says it', () {
      expect(percentBeside('40.2', '37.5'), (words: together('up from 37.5%'), up: true));
      expect(percentBeside('38.1', '39.4'), (words: together('down from 39.4%'), up: false));
      expect(percentBeside('19.2', '19.2'), (words: together('the same as before'), up: null));
      // held to what is shown: a tenth is the least there is
      expect(percentBeside('30.0', '30'), (words: together('the same as before'), up: null));
      expect(percentBeside('30.1', '30.0')!.up, isTrue);
      expect(percentBeside('9.9', '10.0')!.up, isFalse);
      for (final (now, was) in [(null, '30.0'), ('30.0', null), (null, null), ('', '30.0'), ('30.0', 'x')]) {
        expect(percentBeside(now, was), isNull, reason: '$now beside $was');
      }
      // the words hold together: no line ends inside them
      expect(percentBeside('40.2', '37.5')!.words.contains(' '), isFalse);
    });

    test('the days, held beside the days before only where something is said against them', () {
      expect(weekFoodCostWords(week(going())), beside);
      expect(weekFoodCostWords(week(going(aim: 30))), '$beside · ${together('you aim for 30%')}');
      expect(weekFoodCostWords(week(going(before: null, over: const []))), days);
    });

    test('how many are over, for the line over their rows', () {
      expect(overCountWords(week(going())), '3 categories are over their number:');
      expect(overCountWords(week(going(count: 12))), '12 categories are over their number:');
      expect(overCountWords(week(going(over: threeOver.sublist(0, 1)))), '1 category is over its number:');
      expect(overMoreWords(week(going(count: 5))), together('and 2 more'));
      expect(overMoreWords(week(going())), '');
    });

    test('a row says what the list says of a category over its number, the money held to its "by"', () {
      final read = week(going());
      expect(overRowWords(read.over[0]), 'over your 30% ${together(r'by $142.55')}');
      expect(overRowWords(read.over[2]), 'over your 15% ${together(r'by $26.40')}');
      // word for word the list's own (docs/food-cost-aim.md, "A category as a whole")
      for (final one in read.over) {
        expect(
          overRowWords(one).replaceAll(' ', ' '),
          overWholeWords(CategoryWhole(aimPercent: one.aimPercent!, place: 1, overBy: one.overBy)),
        );
      }
      expect(overRowWords(read.over[0]).contains(r'by $'), isFalse);
    });
  });

  group('the card on Today', () {
    testWidgets('says which way the food cost went, and gives each category it names a row', (tester) async {
      final t = await pumpCosted(tester, today: costed(going()));
      expect(sold.row(tester, 'today-food-cost'), [
        'Food cost',
        '32.6%',
        '$beside$dot$upTop',
        '3 categories are over their number:',
        ...['Appetizers', '40.2%', 'over your 30% ${together(r'by $142.55')} · ${together('up from 37.5%')}'],
        ...['Sushi rolls', '38.1%', 'over your 30% ${together(r'by $96.20')} · ${together('down from 39.4%')}'],
        ...['Beer', '19.2%', 'over your 15% ${together(r'by $26.40')} · ${together('the same as before')}'],
        'Categories by food cost',
      ]);
      // each is a row as every report has them, in the order the hub named them
      expect(find.descendant(of: key('today-food-cost'), matching: find.byType(ReportLine)), findsNWidgets(3));
      final tops = [for (var n = 0; n < 3; n++) tester.getTopLeft(key('today-food-cost-over:$n')).dy];
      expect(tops, [...tops]..sort());
      expect(tester.getTopLeft(key('today-food-cost-over')).dy < tops.first, isTrue);
      expect(tester.getTopLeft(key('today-food-cost-list')).dy > tops.last, isTrue);
      expect(key('today-food-cost-more'), findsNothing);
      // it came with the one reading of Today: nothing more was asked of the hub
      expect(t.hub.todayAsks, 1);
      expect(t.hub.dishesAsks, isEmpty);
      await stop(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('a food cost that rose is in red and one that fell in green${dark ? ', in the dark too' : ''}', (
        tester,
      ) async {
        await pumpCosted(tester, today: costed(going()), dark: dark);
        final context = tester.element(key('today-food-cost'));
        final scheme = Theme.of(context).colorScheme, colors = PosColors.of(context);
        final good = dark ? colors.firedBorder : colors.firedText;
        // the food cost of all the dishes rose
        final top = partOf(tester, 'today-food-cost-days', upTop).style!;
        expect((top.color, top.fontWeight), (scheme.error, FontWeight.w600));
        // the appetizers rose, the sushi rolls fell, the beers stand where they stood
        final up = partOf(tester, 'today-food-cost-over:0', together('up from 37.5%')).style!;
        final down = partOf(tester, 'today-food-cost-over:1', together('down from 39.4%')).style!;
        final same = partOf(tester, 'today-food-cost-over:2', together('the same as before')).style;
        expect((up.color, up.fontWeight), (scheme.error, FontWeight.w600));
        expect((down.color, down.fontWeight), (good, FontWeight.w600));
        expect((same?.color, same?.fontWeight), (null, null));
        // they are the inks of every report line that says which way a food cost went
        expect(movedInk(context, up: true, lessIsBetter: true), scheme.error);
        expect(movedInk(context, up: false, lessIsBetter: true), good);
        expect(movedInk(context, up: true), good);
        expect(movedInk(context, up: false), scheme.error);
        // what is over stays in the amber of every food cost over its number, the days in the quiet grey
        final amber = markedInk(context);
        expect(tester.widget<Text>(key('today-food-cost-over')).style!.color, amber);
        expect(
          partOf(tester, 'today-food-cost-over:0', 'over your 30% ${together(r'by $142.55')}').style!.color,
          amber,
        );
        expect(tester.widget<Text>(key('today-food-cost-days')).style!.color, scheme.onSurfaceVariant);
        expect(good == scheme.error || amber == scheme.error || good == amber, isFalse);
        await stop(tester);
      });
    }

    testWidgets('a food cost that fell is in green at the top too, and one that stands is plain', (tester) async {
      await pumpCosted(tester, today: costed(going(before: '35.0')));
      final context = tester.element(key('today-food-cost'));
      final down = partOf(tester, 'today-food-cost-days', together('down from 35.0%')).style!;
      expect(down.color, PosColors.of(context).firedText);
      expect(lineOf(tester, 'today-food-cost-days'), '$beside$dot${together('down from 35.0%')}');
      await pumpCosted(tester, today: costed(going(before: '32.6')));
      expect(lineOf(tester, 'today-food-cost-days'), '$beside$dot${together('the same as before')}');
      expect(partOf(tester, 'today-food-cost-days', together('the same as before')).style, isNull);
      await stop(tester);
    });

    testWidgets('where all go by one number it stands between the days and which way it went', (tester) async {
      final all = going(aim: 30, over: [for (final one in threeOver) (one.$1, one.$2, one.$3, 30, one.$5, one.$6)]);
      await pumpCosted(tester, today: costed(all));
      expect(lineOf(tester, 'today-food-cost-days'), '$beside · ${together('you aim for 30%')}$dot$upTop');
      expect(rowOf(tester, 2).last, 'over your 30% ${together(r'by $26.40')} · ${together('the same as before')}');
      await stop(tester);
    });

    testWidgets('with no category over it still says which way the food cost went', (tester) async {
      await pumpCosted(tester, today: costed(going(over: const [])));
      expect(sold.row(tester, 'today-food-cost'), [
        'Food cost',
        '32.6%',
        '$beside$dot$upTop',
        'No category is over its number.',
        'Categories by food cost',
      ]);
      final context = tester.element(key('today-food-cost-over'));
      expect(
        tester.widget<Text>(key('today-food-cost-over')).style!.color,
        Theme.of(context).colorScheme.onSurfaceVariant,
      );
      expect(find.descendant(of: key('today-food-cost'), matching: find.byType(ReportLine)), findsNothing);
      await stop(tester);
    });

    testWidgets('a category nothing is known of before says only what it is over by', (tester) async {
      final some = going(
        over: const [
          ('sides', 'Appetizers', '142.55', 30, '40.2', null),
          ('beer', 'Beer', '26.40', 15, '19.2', '18.0'),
        ],
      );
      await pumpCosted(tester, today: costed(some));
      expect(rowOf(tester, 0), ['Appetizers', '40.2%', 'over your 30% ${together(r'by $142.55')}']);
      expect(rowOf(tester, 1).last, 'over your 15% ${together(r'by $26.40')} · ${together('up from 18.0%')}');
      expect(said(tester, 'today-food-cost-over'), '2 categories are over their number:');
      // and where nothing at all is known of the days before, the card names no days it is held beside
      final none = going(before: null, over: const [('sides', 'Appetizers', '142.55', 30, '40.2', null)]);
      await pumpCosted(tester, today: costed(none));
      expect(sold.row(tester, 'today-food-cost'), [
        'Food cost',
        '32.6%',
        days,
        '1 category is over its number:',
        ...['Appetizers', '40.2%', 'over your 30% ${together(r'by $142.55')}'],
        'Categories by food cost',
      ]);
      // (one ink, as the line always was)
      expect(said(tester, 'today-food-cost-days'), days);
      await stop(tester);
    });

    testWidgets('more over than it names are counted under the rows', (tester) async {
      await pumpCosted(tester, today: costed(going(count: 5)));
      expect(said(tester, 'today-food-cost-over'), '5 categories are over their number:');
      expect(said(tester, 'today-food-cost-more'), together('and 2 more'));
      final context = tester.element(key('today-food-cost-more'));
      expect(tester.widget<Text>(key('today-food-cost-more')).style!.color, markedInk(context));
      final more = tester.getRect(key('today-food-cost-more'));
      expect(more.top >= tester.getRect(key('today-food-cost-over:2')).bottom, isTrue);
      expect(more.bottom <= tester.getRect(key('today-food-cost-list')).top, isTrue);
      await stop(tester);
    });

    testWidgets('the rows stand in the order the hub named them, whatever their figures', (tester) async {
      final mixed = going(
        over: const [
          ('beer', 'Beer', '1.00', 15, '15.1', '90.0'),
          ('sides', 'Appetizers', '900.00', 30, '99.9', '10.0'),
        ],
      );
      await pumpCosted(tester, today: costed(mixed));
      expect([rowOf(tester, 0).first, rowOf(tester, 1).first], ['Beer', 'Appetizers']);
      await stop(tester);
    });

    testWidgets('on a hub from before it names them in a sentence, as it did', (tester) async {
      await pumpCosted(tester);
      expect(said(tester, 'today-food-cost-over'), twoOver);
      expect(said(tester, 'today-food-cost-days'), '$days · ${together('you aim for 30%')}');
      expect(find.descendant(of: key('today-food-cost'), matching: find.byType(ReportLine)), findsNothing);
      expect(key('today-food-cost-over:0'), findsNothing);
      expect(key('today-food-cost-more'), findsNothing);
      // and a hub that says the figure of all the dishes and names a category it gives no figures for
      final half = {...foodCost(), 'before_cost_percent': '31.9'};
      await pumpCosted(tester, today: costed(half));
      expect(said(tester, 'today-food-cost-over'), twoOver);
      expect(lineOf(tester, 'today-food-cost-days'), '$beside · ${together('you aim for 30%')}$dot$upTop');
      await stop(tester);
    });

    testWidgets('stands where the card stood, and no other card moves for it', (tester) async {
      await pumpCosted(tester);
      final was = {
        for (final name in ['sales', 'open', 'off']) name: card(tester, name),
      };
      final top = card(tester, 'food-cost').top;
      await pumpCosted(tester, today: costed(going()));
      for (final name in was.keys) {
        expect(card(tester, name), was[name], reason: name);
      }
      expect(card(tester, 'food-cost').top, top);
      expect(card(tester, '86').top >= card(tester, 'food-cost').bottom, isTrue);
      // on a tablet it is in the second column, as it was
      await pumpCosted(tester, today: costed(going()), size: const Size(1100, 1600));
      expect(card(tester, 'food-cost').left, card(tester, 'open').left);
      expect(card(tester, 'food-cost').left > card(tester, 'sales').right, isTrue);
      await stop(tester);
    });

    testWidgets('stays where it is, saying what it said, when Today reads again', (tester) async {
      final t = await pumpCosted(tester, today: costed(going(count: 5)));
      Map<String, Rect> places() => {
        for (final part in ['', '-days', '-over', '-over:0', '-over:1', '-over:2', '-more', '-list'])
          part: tester.getRect(key('today-food-cost$part')),
      };
      final was = places(), words = sold.row(tester, 'today-food-cost');
      await tester.tap(key('today-refresh'));
      await tester.pump();
      // (not for a frame while it reads, and not after)
      expect(places(), was);
      await tester.pumpAndSettle();
      expect(t.hub.todayAsks, 2);
      expect(places(), was);
      expect(sold.row(tester, 'today-food-cost'), words);
      // and while the hub is not answering it stays up, as every figure does
      t.hub.down = true;
      await tester.tap(key('today-refresh'));
      await tester.pumpAndSettle();
      expect(places(), was);
      expect(sold.row(tester, 'today-food-cost'), words);
      await stop(tester);
    });

    testWidgets('a row is no button: the list is opened by the button under them, and says the same', (tester) async {
      final t = await pumpCosted(tester, today: costed(going()), size: const Size(390, 844));
      await sold.tapKey(tester, 'today-food-cost-over:0');
      expect(find.byType(DishesScreen), findsNothing);
      expect(t.hub.dishesAsks, isEmpty);
      // nothing on the card takes a tap but its one button: a row has no ink to splash and nothing to press
      for (final taking in [InkWell, GestureDetector]) {
        int within(String of) => find.descendant(of: key(of), matching: find.byType(taking)).evaluate().length;
        expect(within('today-food-cost'), within('today-food-cost-list'), reason: '$taking');
      }
      expect(find.descendant(of: key('today-food-cost-list'), matching: find.byType(InkWell)), findsOneWidget);
      final onToday = rowOf(tester, 0);
      await sold.tapKey(tester, 'today-food-cost-list');
      expect(find.byType(DishesScreen), findsOneWidget);
      expect(t.hub.dishesAsks, [sold.theWeek]);
      // the appetizers' row of the list: the same food cost, and in its line the very words of Today's row
      final inList = sold.row(tester, 'dishes-category:dinner:sides');
      expect((inList[0], inList[1]), (onToday[0], onToday[1]));
      final marked = onToday[2].split(' · ');
      expect(marked, ['over your 30% ${together(r'by $142.55')}', together('up from 37.5%')]);
      expect(inList[2].contains(marked[0].replaceAll(' ', ' ')), isTrue, reason: inList[2]);
      expect(inList[2].endsWith(marked[1]), isTrue, reason: inList[2]);
      // and the first line of the list is the food cost of all the dishes, going the same way
      final all = sold.row(tester, 'dishes-category:all');
      expect((all[0], all[1]), ('All dishes', '32.6%'));
      expect(all[2].endsWith(upTop), isTrue, reason: all[2]);
      await stop(tester);
    });

    for (final (name, size, scale) in [
      ('a desk', const Size(1100, 3600), 1.0),
      ('a tablet upright', const Size(768, 3200), 1.0),
      ('a phone', const Size(390, 3200), 1.0),
      ('a phone at large type', const Size(390, 5600), 1.6),
      ('a small phone', const Size(320, 3200), 1.0),
      ('a small phone at large type', const Size(320, 6400), 1.6),
    ]) {
      testWidgets('no figure is parted from its words where a line ends, on $name', (tester) async {
        final long = going(
          before: '31.9',
          over: const [
            ('sides', 'Appetizers and small plates', '142.55', 30, '40.2', '37.5'),
            ('rolls', 'Sushi rolls and sashimi', '926.40', 30, '38.1', '39.4'),
            ('chefs', "Chef's Specials", '88.05', 25, '29.4', '31.0'),
          ],
          count: 12,
        );
        for (final dark in [false, true]) {
          await pumpCosted(tester, today: costed(long), size: size, textScale: scale, dark: dark);
          final box = card(tester, 'food-cost');
          final lines = {
            'today-food-cost-days': [upTop],
            'today-food-cost-over:0': [together(r'by $142.55'), together('up from 37.5%')],
            'today-food-cost-over:1': [together(r'by $926.40'), together('down from 39.4%')],
            'today-food-cost-over:2': [together(r'by $88.05'), together('down from 31.0%')],
            'today-food-cost-more': [together('and 9 more')],
          };
          for (final MapEntry(key: line, value: parts) in lines.entries) {
            // (the last of a row's lines is the quieter one, under its name and its figure)
            final paragraph = tester
                .renderObjectList<RenderParagraph>(
                  find.descendant(of: key(line), matching: find.byType(RichText), matchRoot: true),
                )
                .last;
            final words = paragraph.text.toPlainText();
            for (final part in parts) {
              final from = words.indexOf(part);
              expect(from, isNonNegative, reason: '$line: "$part" in "$words"');
              final boxes = paragraph.getBoxesForSelection(
                TextSelection(baseOffset: from, extentOffset: from + part.length),
              );
              // (in the test font a glyph is as wide as the type is tall: at the largest type on the smallest
              // phone a part can be wider than the whole row, and then all a line can do is begin with it)
              final wider = boxes.fold<double>(0, (sum, one) => sum + one.right - one.left) > paragraph.size.width;
              expect(
                {for (final one in boxes) one.top}.length == 1 || (wider && boxes.first.left < 1),
                isTrue,
                reason: '$name, $line: "$part" in $boxes of ${paragraph.size}',
              );
              expect(
                // (a line as wide as its words is laid out to a part of a pixel less than they measure)
                boxes.every((one) => one.left >= 0 && one.right <= paragraph.size.width + 1),
                isTrue,
                reason: '$name, $line: "$part" $boxes in ${paragraph.size}',
              );
            }
            // every line of the card is within it
            final rect = tester.getRect(key(line));
            expect(rect.left >= box.left && rect.right <= box.right + 0.01, isTrue, reason: '$name, $line: $rect');
            expect(rect.top >= box.top && rect.bottom <= box.bottom + 0.01, isTrue, reason: '$name, $line: $rect');
          }
          // a row's figure stands on the line of its name, at the card's right, whole
          for (var n = 0; n < 3; n++) {
            final texts = find.descendant(of: key('today-food-cost-over:$n'), matching: find.bySubtype<Text>());
            final words = tester.getRect(texts.at(0)), figure = tester.getRect(texts.at(1));
            expect(figure.right <= box.right && figure.left >= words.left, isTrue, reason: '$name, row $n: $figure');
            expect(figure.top < words.bottom && figure.bottom > words.top, isTrue, reason: '$name, row $n');
          }
          final button = tester.getRect(key('today-food-cost-list'));
          expect(button.bottom <= box.bottom + 0.01 && button.right <= box.right + 0.01, isTrue, reason: name);
          expect(find.byType(TodayScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await stop(tester);
      });
    }
  });

  test('Today with no food cost said is what it was', () {
    expect(TodayReport.fromJson(tonight()).foodCost, isNull);
  });
}
