import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/words.dart' show together;

import 'category_food_cost_test.dart' as held;
import 'dishes_advice_test.dart' as advice;
import 'dishes_report_test.dart' as sold;
import 'food_cost_aim_test.dart' as one;
import 'food_cost_weeks_test.dart' as weeks;
import 'hub.dart';

/// A dish with its own number is left out of its category (docs/food-cost-aim.md, "A dish with its own number
/// is left out"): a dish that aims for a food cost of its own is held to that and to no other number, so the
/// hub holds its category without it, and says how many dishes it left out and what the others came to. The
/// category's own figures stay every dish's. These tests are about Dishes sold saying it: the list of
/// categories by food cost and in the order of the menu, a category's weeks, the notes, and that an answer
/// with none of it reads as it always did.

Finder key(String name) => find.byKey(ValueKey(name));

/// What the hub says of a category it held without [count] of its dishes: how many, and what the others came
/// to in the days read ([now]) and in the days before ([before]).
Map<String, dynamic> apart(
  int count,
  int others, {
  String amount = '0.00',
  Map<String, dynamic> now = const {},
  Map<String, dynamic> before = const {},
}) => {
  'apart': count,
  'rest': {'count': others, 'amount': amount, 'before_count': 0, 'before_amount': '0.00', ...now, ...before},
};

/// The appetizers' other dishes in the week of [apartWeek]: 310.00 of the 885.00 that 110 of the 140 sold for,
/// 35.0%; in the week before 245.00 of 860.00, 28.5%.
Map<String, dynamic> others() => apart(
  2,
  140,
  amount: '1010.00',
  now: weeks.cost('310.00', 110, '885.00', '35.0'),
  before: weeks.was('245.00', 100, '860.00', '28.5'),
);

/// The week of `category_food_cost_test.dart` (the restaurant aims for 30%, Beer for 15% of its own; the days
/// before are said, and the dishes that put a category over) on a hub where two appetizers aim for their own:
/// the spring roll for 85% and the wings for 45%. The appetizers' own figures are what they were, every dish
/// in them (560.00 of 1,391.50, 40.2%). They are held without the two: the others are at 35.0%, over the 30%
/// by 44.50, and the platter alone puts them there.
Map<String, dynamic> apartWeek() {
  final report = held.namedWeek();
  final rows = (report['dishes'] as List).cast<Map<String, dynamic>>();
  rows.firstWhere((row) => row['item'] == 'SPRING')
    ..remove('over_aim')
    ..remove('aim_each')
    ..remove('sold_each')
    ..['aim_own'] = 85;
  rows.firstWhere((row) => row['item'] == 'WINGS').addAll({
    ...one.over('14.45', '12.95'),
    'aim_percent': 45,
    'aim_own': 45,
  });
  of(report, 'sides')
    ..addAll(others())
    ..['whole'] = {
      'aim_percent': 30,
      'place': 1,
      'over_by': '44.50',
      'over_from': [
        {'item': 'PLATTER', 'name': 'Pu Pu Platter', 'over_by': '31.15'},
      ],
    };
  return report;
}

/// The row of a category in a report as the hub writes it.
Map<String, dynamic> of(Map<String, dynamic> report, String code) =>
    (report['categories'] as List).cast<Map<String, dynamic>>().firstWhere((row) => row['code'] == code);

/// [apartWeek] with the appetizers saying [said] of their dishes together in place of what they say there.
Map<String, dynamic> apartWeekWith(Map<String, dynamic> said) {
  final report = apartWeek();
  of(report, 'sides')
    ..remove('whole')
    ..remove('apart')
    ..remove('rest')
    ..addAll(said);
  return report;
}

/// The eight weeks of `food_cost_weeks_test.dart` on that hub. The newest is [apartWeek]'s. In the week
/// before it one appetizer aimed for its own and the others were within their 30%; in the third every
/// appetizer with a cost aimed for its own, so nothing was left to hold; in the fourth none did.
List<Map<String, dynamic>> apartWeeks() {
  final said = weeks.eightWeeks();
  Map<String, dynamic> sides(int at) =>
      (said[at]['categories'] as List).cast<Map<String, dynamic>>().firstWhere((row) => row['code'] == 'sides');
  sides(0)
    ..addAll(others())
    ..addAll(held.whole(30, 1, '44.50'));
  sides(1)
    ..addAll(
      apart(
        1,
        130,
        amount: '960.00',
        now: weeks.cost('245.00', 100, '860.00', '28.5'),
        before: weeks.was('243.00', 90, '810.00', '30.0'),
      ),
    )
    ..addAll(held.whole(30, 2));
  sides(2)
    ..addAll(apart(5, 0))
    ..remove('whole');
  return said;
}

DishCategory category(Map<String, dynamic> report, String id) =>
    DishesReport.fromJson(report).categories.firstWhere((category) => category.id == id);

void main() {
  group('what the app reads', () {
    test('how many dishes a category was held without, and what the others came to', () {
      final report = DishesReport.fromJson(apartWeek());
      final apps = report.categories.firstWhere((category) => category.id == 'dinner:sides');
      expect(apps.apart, 2);
      final rest = apps.rest!;
      expect(
        (rest.count, rest.amount, rest.cost!.cost, rest.cost!.sales, rest.cost!.count),
        (140, '1010.00', '310.00', '885.00', 110),
      );
      expect((rest.cost!.percent, rest.beforeCost!.percent, rest.beforeCost!.sales), ('35.0', '28.5', '860.00'));
      // what the hub held is the others
      expect(identical(apps.held, rest), isTrue);
      // the category's own figures are every dish's still: every sale stays in them
      expect(
        (apps.count, apps.amount, apps.cost!.cost, apps.cost!.percent, apps.beforeCost!.percent),
        (240, '1669.50', '560.00', '40.2', '37.5'),
      );
      expect((apps.whole!.aimPercent, apps.whole!.overBy, apps.whole!.place), (30, '44.50', 1));
      expect(report.leavesOut, isTrue);
      // a category none of whose dishes aims for its own is held for all of them
      for (final other in report.categories.where((category) => category.id != 'dinner:sides')) {
        expect((other.apart, other.rest), (0, null), reason: other.id);
        expect(identical(other.held, other), isTrue, reason: other.id);
      }
    });

    test('every dish with a cost left out: nothing is held, and no cost is said of nothing', () {
      final apps = category(apartWeekWith(apart(5, 0)), 'dinner:sides');
      expect((apps.apart, apps.whole, apps.held.count, apps.held.cost, apps.held.beforeCost), (5, null, 0, null, null));
      expect(apps.cost!.percent, '40.2');
    });

    test('an answer with none of it, or with it in no way this app knows, leaves no dish out', () {
      final older = DishesReport.fromJson(held.namedWeek());
      expect(older.leavesOut, isFalse);
      expect(older.categories.every((category) => category.apart == 0 && category.rest == null), isTrue);
      final rest = others()['rest'] as Map<String, dynamic>;
      for (final said in <Map<String, dynamic>>[
        {'apart': 2}, // how many, and not what the others came to
        {'rest': rest}, // the others, and not how many were left out
        {'apart': 0, 'rest': rest},
        {'apart': -1, 'rest': rest},
        {'apart': '2', 'rest': rest},
        {'apart': null, 'rest': rest},
        {'apart': 2, 'rest': 'x'},
        {'apart': 2, 'rest': null},
        {
          'apart': 2,
          'rest': [rest],
        },
      ]) {
        final apps = category(apartWeekWith(said), 'dinner:sides');
        expect((apps.apart, apps.rest), (0, null), reason: '$said');
        expect(identical(apps.held, apps), isTrue, reason: '$said');
      }
      // a count the hub writes as 2.0 is two
      expect(category(apartWeekWith({'apart': 2.0, 'rest': rest}), 'dinner:sides').apart, 2);
    });

    test('the words for the dishes left out', () {
      expect(apartWords(0), '');
      expect(apartWords(-3), '');
      expect(apartWords(1), 'without 1 dish that aims for its own');
      expect(apartWords(2), 'without 2 dishes that aim for their own');
      expect(apartWords(12), 'without 12 dishes that aim for their own');
    });
  });

  group('the list of categories by food cost', () {
    Future<void> byCost(WidgetTester tester, Map<String, dynamic> week) async {
      await held.pumpHeld(tester, week: week);
      await sold.tapKey(tester, 'dishes-category');
      await sold.tapKey(tester, 'dishes-categories-by:cost');
    }

    testWidgets('a category held without some of its dishes says the others\' food cost, and how many it left out', (
      tester,
    ) async {
      await byCost(tester, apartWeek());
      // the figure, what it is of and what it was before are the others': what the hub held against the 30%
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '35.0%',
        'Dinner · without 2 dishes that aim for their own · over your 30% by \$44.50 · sold for \$885.00 · '
            'cost \$310.00 · a cost for 110 of 140 · ${together('up from 28.5%')}',
        'Its dish over 30%: Pu Pu Platter ${together(r'by $31.15')}',
      ]);
      // only the money over is in amber: how many were left out is no trouble
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), r'over your 30% by $44.50');
      expect(held.last(tester, 'dinner:sides').words, together('up from 28.5%'));
      // the categories with no such dish read as they did
      expect(sold.row(tester, 'dishes-category:drinks:beer').take(3), [
        'Beer',
        '19.2%',
        'Drinks · over your 15% by \$26.40 · sold for \$624.00 · cost \$120.00 · ${together('the same as before')}',
      ]);
      expect(
        sold.row(tester, 'dishes-category:dinner:chefs')[2],
        'Dinner · you aim for 30% · sold for \$725.40 · cost \$213.20 · a cost for 52 of 102 · '
        '${together('down from 31.0%')}',
      );
      // all the dishes are all the dishes: the two with their own are in that figure
      expect(sold.row(tester, 'dishes-category:all').take(2), ['All dishes', '32.6%']);
      // and the note under the list says why
      final note = tester.widget<Text>(key('dishes-categories-note')).data!;
      expect(note, contains('The furthest over its number stands first.'));
      expect(note, endsWith('held to that, and its category is held without it.'));
    });

    testWidgets('within its number without them, it says the number it aims for', (tester) async {
      final said = apart(
        1,
        180,
        amount: '1300.00',
        now: weeks.cost('310.00', 150, '1100.00', '28.2'),
        before: weeks.was('330.00', 150, '1100.00', '30.0'),
      );
      // (the hub then places the beers first and the chef's specials second)
      final week = apartWeekWith({...said, ...held.whole(30, 3)});
      (of(week, 'beer')['whole'] as Map)['place'] = 1;
      (of(week, 'chefs')['whole'] as Map)['place'] = 2;
      await byCost(tester, week);
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '28.2%',
        'Dinner · without 1 dish that aims for its own · you aim for 30% · sold for \$1,100.00 · cost \$310.00 · '
            'a cost for 150 of 180 · ${together('down from 30.0%')}',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), '');
      // it stands where the hub placed it: after the beers and the chef's specials
      expect(held.sheet(tester).take(4), ['all', 'drinks:beer', 'dinner:chefs', 'dinner:sides']);
    });

    testWidgets('with every dish that has a cost left out, it says so and no food cost', (tester) async {
      await byCost(tester, apartWeekWith(apart(5, 0)));
      // not "no number to aim for" (it has one) and not "none sold" (its dishes sold)
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '–',
        'Dinner · without 5 dishes that aim for their own · nothing else sold',
      ]);
      expect(one.markedIn(tester, 'dishes-category:dinner:sides'), '');
      // held to nothing, it stands after the ones held, as the menu lists it
      expect(held.sheet(tester), [
        'all',
        'drinks:beer',
        'dinner:chefs',
        'dinner:sides',
        'dinner:rolls',
        'drinks:cocktails',
        ':',
      ]);
      // the others sold and have no cost typed: that is what it says of them
      await sold.tapKey(tester, 'dishes-category:all');
      await byCost(tester, apartWeekWith(apart(2, 40, amount: '278.00')));
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '–',
        'Dinner · without 2 dishes that aim for their own · no cost typed',
      ]);
    });

    testWidgets('a hub that leaves no dish out: every row and the note as they were', (tester) async {
      await byCost(tester, held.namedWeek());
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '40.2%',
        'Dinner · over your 30% by \$142.55 · sold for \$1,391.50 · cost \$560.00 · a cost for 200 of 240 · '
            '${together('up from 37.5%')}',
        held.appsFrom,
      ]);
      expect(
        tester.widget<Text>(key('dishes-categories-note')).data,
        'The food cost of a category is what its dishes cost in these days against what they sold for, every dish '
        'of it that has a cost. The furthest over its number stands first.',
      );
    });
  });

  group('the list of categories as the menu has them', () {
    testWidgets('a category over its number says the food cost it is over with, and what that is without', (
      tester,
    ) async {
      await held.pumpHeld(tester, week: apartWeek());
      // the button of the categories counts what the hub says is over: the appetizers and the beers
      expect(held.mark(tester), '2');
      await sold.tapKey(tester, 'dishes-category');
      // how many sold and for how much are every dish's: no sale is left out of those
      expect(sold.row(tester, 'dishes-category:dinner:sides'), [
        'Appetizers',
        '240×',
        r'$1,669.50',
        r'5 dishes · food cost 35.0% without 2 dishes that aim for their own, over your 30% by $44.50',
      ]);
      expect(
        one.markedIn(tester, 'dishes-category:dinner:sides'),
        r'food cost 35.0% without 2 dishes that aim for their own, over your 30% by $44.50',
      );
      expect(one.markedIn(tester, 'dishes-category:drinks:beer'), r'food cost 19.2%, over your 15% by $26.40');
    });

    testWidgets('within its number without them, it reads as any category within its number', (tester) async {
      final said = apart(1, 180, amount: '1300.00', now: weeks.cost('310.00', 150, '1100.00', '28.2'));
      await held.pumpHeld(tester, week: apartWeekWith({...said, ...held.whole(30, 3)}));
      expect(held.mark(tester), '1');
      await sold.tapKey(tester, 'dishes-category');
      expect(sold.row(tester, 'dishes-category:dinner:sides'), ['Appetizers', '5 dishes', '240×', r'$1,669.50']);
      // and held for nothing it reads the same
      await sold.tapKey(tester, 'dishes-category:all');
      await held.pumpHeld(tester, week: apartWeekWith(apart(5, 0)));
      await sold.tapKey(tester, 'dishes-category');
      expect(sold.row(tester, 'dishes-category:dinner:sides'), ['Appetizers', '5 dishes', '240×', r'$1,669.50']);
    });
  });

  group('the note at the foot of Dishes sold', () {
    testWidgets('says that such a dish is no part of its category, only where the hub left one out', (tester) async {
      await held.pumpHeld(tester, week: apartWeek());
      final note = advice.note(tester);
      expect(note, contains('A category is held as a whole too'));
      expect(note, contains('A dish that aims for a percent of its own is no part of that'));
      expect(note, contains('its category is held without it.'));
      // it stands after what it is about, and before the dishes a category names
      expect(note.indexOf('is no part of that'), greaterThan(note.indexOf('held as a whole too')));
      expect(note.indexOf('is no part of that'), lessThan(note.indexOf('names the dishes that put it there')));
      await stop(tester);
      await held.pumpHeld(tester, week: held.namedWeek());
      expect(advice.note(tester), isNot(contains('is no part of that')));
      expect(advice.note(tester), contains('A category is held as a whole too'));
    });
  });

  group('a category week after week', () {
    Future<void> openWeeks(WidgetTester tester, String id, {List<Map<String, dynamic>>? said}) async {
      await weeks.pumpWeeks(tester, week: apartWeek(), weeks: said ?? apartWeeks());
      await weeks.show(tester, id);
      await sold.tapKey(tester, 'dishes-weeks');
    }

    testWidgets('each week says the category as the hub held it in that week', (tester) async {
      await openWeeks(tester, 'dinner:sides');
      final rows = weeks.rows(tester);
      // the newest week: the others' food cost beside the others' of the week before, and how many were left out
      expect(rows[0], [
        'Nov 9 to Nov 15',
        '35.0%',
        'without 2 dishes that aim for their own · over your 30% by \$44.50 · sold for \$885.00 · cost \$310.00 · '
            'a cost for 110 of 140 · ${together('up from 28.5%')}',
      ]);
      final context = tester.element(key('weeks-row:0'));
      expect([for (final part in weeks.parts(tester, 0)) (part.words, part.color == markedInk(context))].take(2), [
        ('without 2 dishes that aim for their own', false),
        ('over your 30% by \$44.50', true),
      ]);
      // a week it was within its number without the one dish
      expect(rows[1], [
        'Nov 2 to Nov 8',
        '28.5%',
        'without 1 dish that aims for its own · you aim for 30% · sold for \$860.00 · cost \$245.00 · '
            'a cost for 100 of 130 · ${together('down from 30.0%')}',
      ]);
      // a week nothing was left to hold
      expect(rows[2], ['Oct 26 to Nov 1', '–', 'without 5 dishes that aim for their own · nothing else sold']);
      // and a week no dish was left out reads as it always did
      expect(rows[3], [
        'Oct 19 to Oct 25',
        '36.0%',
        'over your 30% by \$81.00 · sold for \$1,350.00 · cost \$486.00 · a cost for 180 of 210',
      ]);
      expect(rows.sublist(4), [
        ['Oct 12 to Oct 18', '–', 'no cost typed'],
        ['Oct 5 to Oct 11', '–', 'none sold'],
        ['Sep 28 to Oct 4', '–', 'none sold'],
        ['Sep 21 to Sep 27', '–', 'none sold'],
      ]);
      // the note says why a row may be of fewer dishes
      expect(weeks.said(tester, 'weeks-note'), contains('every dish that has a cost.'));
      expect(weeks.said(tester, 'weeks-note'), endsWith('the row says how many such dishes a week left out.'));
      await stop(tester);
    });

    testWidgets('a category with no such dish, and all the dishes, say nothing of it', (tester) async {
      await openWeeks(tester, 'dinner:chefs');
      expect(weeks.rows(tester)[0][2], startsWith('you aim for 30% · sold for \$725.40'));
      expect(weeks.said(tester, 'weeks-note'), endsWith('every dish that has a cost.'));
      await stop(tester);
      await weeks.pumpWeeks(tester, week: apartWeek(), weeks: apartWeeks());
      await sold.tapKey(tester, 'dishes-weeks');
      // all the dishes are all of them, in every week
      expect(weeks.rows(tester)[0].take(2), ['Nov 9 to Nov 15', '32.6%']);
      expect(weeks.said(tester, 'weeks-note'), endsWith('every dish that has a cost.'));
      expect(weeks.rows(tester).expand((row) => row).where((words) => words.contains('without')), isEmpty);
      await stop(tester);
    });

    testWidgets('a hub whose weeks leave no dish out: the rows and the note as they were', (tester) async {
      await openWeeks(tester, 'dinner:sides', said: weeks.eightWeeks());
      expect(weeks.rows(tester)[0], [
        'Nov 9 to Nov 15',
        '40.2%',
        'over your 30% by \$142.55 · sold for \$1,391.50 · cost \$560.00 · a cost for 200 of 240 · '
            '${together('up from 37.5%')}',
      ]);
      expect(weeks.said(tester, 'weeks-note'), endsWith('every dish that has a cost.'));
      await stop(tester);
    });
  });
}
