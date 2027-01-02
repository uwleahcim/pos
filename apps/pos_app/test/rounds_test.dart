import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/rounds.dart';

/// The rounds of drinks on a check (docs/round-again.md): which dishes are drinks, which of them went to the bar
/// together, what is said of them, and the lines that ring them in once more. What the sheet and the check do
/// with them is in round_again_test.dart.

/// 8:12 PM, when the last of them went.
final eight = DateTime(2026, 11, 16, 20, 12).millisecondsSinceEpoch;
const minute = 60000;

/// A dish of a menu as the hub lists it: [item] is its code, and its one size is named after it.
Map<String, dynamic> entry(
  String item, {
  String tax = 'prepared_food',
  String? course,
  List<(String, String)> sizes = const [('regular', 'available')],
}) => {
  'entry_id': 'm:$item',
  'item': item,
  'name': item,
  'tax_class': tax,
  'course': ?course,
  'variants': [
    for (final (size, status) in sizes) {'variant_id': '$item:$size', 'name': size, 'price': '5.00', 'status': status},
  ],
};

Menu menu(String code, List<Map<String, dynamic>> entries, {List<Map<String, dynamic>> inside = const []}) =>
    Menu.fromJson({
      'menu': code,
      'name': code,
      'sections': [
        {
          'section_id': '$code/all',
          'name': 'All',
          'entries': entries,
          'sections': [
            if (inside.isNotEmpty) {'section_id': '$code/inside', 'name': 'Inside', 'entries': inside},
          ],
        },
      ],
    });

/// A line of a check. [sent] is when it went, in minutes before 8:12 PM; null for one that did not go.
Line line(
  String id,
  String item, {
  int qty = 1,
  num? sent = 0,
  int? seat,
  String? course,
  String note = '',
  double rank = 0,
  String status = 'active',
  List<int>? checks,
  Map<String, dynamic>? request,
  bool asked = true,
}) => Line.fromJson(id, {
  'item': item,
  'qty': qty,
  'status': status,
  'seat': seat,
  'course': course,
  'note': note,
  'rank': rank,
  'fired': sent != null,
  if (sent != null) 'sent_ms': eight - (sent * minute).round(),
  'checks': ?checks,
  if (asked) 'request': request ?? {'variant_id': '$item:regular', 'selections': <Map<String, dynamic>>[]},
});

/// The rounds of [lines], each as the ids of its drinks; everything is a drink unless it is food.
List<List<String>> rounds(List<Line> lines) => [
  for (final round in roundsOf(lines, isDrink: (line) => line.item != 'Duck'))
    [for (final drink in round.drinks) drink.id],
];

void main() {
  group('which dishes are drinks', () {
    test('the ones taxed as alcohol, and everything on a menu that is mostly those', () {
      final drinks = drinksOf([
        menu('food', [entry('Duck'), entry('Coke'), entry('Plum wine', tax: 'alcohol')]),
        menu(
          'drinks',
          [entry('Tsingtao', tax: 'alcohol')],
          inside: [
            entry('Mai Tai', tax: 'alcohol'),
            entry('Coke'),
          ],
        ),
      ]);
      // the Coke is on the Food menu too: it is a drink because the Drinks menu has it
      expect(drinks, {'Plum wine', 'Tsingtao', 'Mai Tai', 'Coke'});
    });

    test('a menu of which half or less is taxed as alcohol is no drinks menu', () {
      expect(
        drinksOf([
          menu('happy hour', [entry('Wings'), entry('Tsingtao', tax: 'alcohol')]),
        ]),
        {'Tsingtao'},
      );
      expect(drinksOf(const []), isEmpty);
      expect(drinksOf([menu('empty', const [])]), isEmpty);
    });

    test('a size that is sold out is told apart from the other sizes of the same wine', () {
      final wine = entry('Merlot', tax: 'alcohol', sizes: [('glass', 'sold_out'), ('bottle', 'available')]);
      expect(
        soldOutOf(
          Menus([
            menu('drinks', [wine], inside: [entry('Tsingtao', tax: 'alcohol')]),
          ]),
        ),
        {'Merlot:glass'},
      );
    });

    test('the course a menu serves a drink in', () {
      final menus = [
        menu('food', [entry('Coke')]),
        menu('drinks', [entry('Tsingtao', tax: 'alcohol'), entry('Coke', course: 'drinks')]),
      ];
      expect(courseOf(menus, 'Coke'), 'drinks');
      expect(courseOf(menus, 'Tsingtao'), isNull);
      expect(courseOf(menus, null), isNull);
    });
  });

  group('what went to the bar together', () {
    test('is a round, and the last one sent comes first', () {
      expect(
        rounds([
          line('L1', 'Tsingtao', sent: 40, rank: 1),
          line('L2', 'Mai Tai', sent: 40, rank: 2),
          line('L3', 'Tsingtao', sent: 0, rank: 3),
          line('L4', 'Coke', sent: 0, rank: 4),
        ]),
        [
          ['L3', 'L4'],
          ['L1', 'L2'],
        ],
      );
    });

    test('the dishes nobody sent, the voided ones, the food and a line with no choices of its own are in none', () {
      expect(
        rounds([
          line('L1', 'Tsingtao', rank: 1),
          line('L2', 'Mai Tai', sent: null, rank: 2),
          line('L3', 'Coke', status: 'void', rank: 3),
          line('L4', 'Duck', rank: 4),
          line('L5', 'Sprite', asked: false, rank: 5), // typed at the old POS: nothing the menu could ring in again
        ]),
        [
          ['L1'],
        ],
      );
      expect(rounds(const []), isEmpty);
      expect(rounds([line('L1', 'Duck')]), isEmpty);
    });

    test('somebody who ordered a few minutes after the others is of their round', () {
      expect(rounds([line('L1', 'Tsingtao', sent: 5, rank: 1), line('L2', 'Coke', sent: 0, rank: 2)]), [
        ['L1', 'L2'],
      ]);
      // six minutes is another round
      expect(rounds([line('L1', 'Tsingtao', sent: 6, rank: 1), line('L2', 'Coke', sent: 0, rank: 2)]), [
        ['L2'],
        ['L1'],
      ]);
      // and the five minutes are counted from the last one sent, so an evening of single beers is not one round
      expect(
        rounds([
          line('L1', 'Tsingtao', sent: 8, rank: 1),
          line('L2', 'Mai Tai', sent: 4, rank: 2),
          line('L3', 'Coke', sent: 0, rank: 3),
        ]),
        [
          ['L2', 'L3'],
          ['L1'],
        ],
      );
    });

    test('the same drink sent again is the next round, however soon', () {
      // shots: had again two minutes later. Had as one round, the next one would be twice as large.
      expect(
        rounds([
          line('L1', 'Tequila', qty: 4, sent: 2, rank: 1),
          line('L2', 'Coke', sent: 2, rank: 2),
          line('L3', 'Tequila', qty: 4, sent: 0, rank: 3),
        ]),
        [
          ['L3'],
          ['L1', 'L2'], // the Coke stays with the drinks it went with
        ],
      );
      // a quarter of a minute later was another tap as well
      expect(rounds([line('L1', 'Tequila', qty: 4, sent: 0.25, rank: 1), line('L2', 'Tequila', qty: 4, rank: 2)]), [
        ['L2'],
        ['L1'],
      ]);
      // for another seat it is another drink
      expect(
        rounds([line('L1', 'Tequila', seat: 1, sent: 2, rank: 1), line('L2', 'Tequila', seat: 2, sent: 0, rank: 2)]),
        [
          ['L1', 'L2'],
        ],
      );
    });

    test('two courses sent with one tap are one send, a moment apart', () {
      expect(
        rounds([
          line('L1', 'Tequila', course: 'drinks', sent: 0.01, rank: 1),
          line('L2', 'Tequila', course: '1', sent: 0, rank: 2),
        ]),
        [
          ['L1'], // the same drink, on one row
        ],
      );
    });

    test('a round was sent when the first of it went', () {
      final [round] = roundsOf([line('L1', 'Tsingtao', sent: 3), line('L2', 'Coke', sent: 0)], isDrink: (_) => true);
      expect(round.sentMs, eight - 3 * minute);
    });

    test('a hub that does not say when a drink went has one round of them, last', () {
      final old = Line.fromJson('L9', const {
        'item': 'Sake',
        'qty': 1,
        'status': 'active',
        'fired': true,
        'request': {'variant_id': 'Sake:regular', 'selections': <Map<String, dynamic>>[]},
      });
      final said = roundsOf([old, line('L1', 'Tsingtao')], isDrink: (_) => true);
      expect([for (final round in said) round.drinks.single.id], ['L1', 'L9']);
      expect([for (final round in said) round.sentMs], [eight, null]);
    });

    test('stands by seat, the table first, and then as on the check', () {
      expect(
        rounds([
          line('L1', 'Mai Tai', seat: 2, rank: 1),
          line('L2', 'Tsingtao', seat: 1, rank: 4),
          line('L3', 'Coke', seat: 1, rank: 2),
          line('L4', 'Sake', rank: 3),
        ]),
        [
          ['L4', 'L3', 'L2', 'L1'],
        ],
      );
    });
  });

  group('the same drink on several lines', () {
    List<RoundDrink> drinks(List<Line> lines) => roundsOf(lines, isDrink: (_) => true).single.drinks;

    test('stands once, with all of them counted', () {
      final [beer, other] = drinks([
        line('L1', 'Tsingtao', rank: 1),
        line('L2', 'Mai Tai', rank: 2),
        line('L3', 'Tsingtao', qty: 2, rank: 3, checks: [2]), // on another check of a split tab: the same beer
      ]);
      expect((beer.id, beer.qty, other.id, other.qty), ('L1', 3, 'L2', 1));
    });

    test('is another one for another seat, size, choice or note, whatever order its choices were tapped in', () {
      Map<String, dynamic> with_(List<String> choices) => {
        'variant_id': 'Mai Tai:regular',
        'selections': [
          for (final choice in choices) {'group_id': 'ice', 'option_id': choice},
        ],
      };
      expect(
        drinks([
          line('L1', 'Mai Tai', rank: 1),
          line('L2', 'Mai Tai', rank: 2, note: 'extra lime'),
          line('L3', 'Mai Tai', rank: 3, request: with_(['rocks', 'salt'])),
          line('L4', 'Mai Tai', rank: 4, request: with_(['salt', 'rocks'])),
          line('L5', 'Mai Tai', rank: 5, seat: 1),
          line('L6', 'Mai Tai', rank: 6, request: const {'variant_id': 'Mai Tai:pitcher'}),
        ]).map((drink) => drink.lines.map((line) => line.lineId).join('+')),
        ['L1', 'L2', 'L3+L4', 'L6', 'L5'],
      );
    });

    test('is another one at another typed price, by another name, and with other words to the bar', () {
      Map<String, dynamic> typed({String price = '12.00', String name = 'House red', String? notes}) => {
        'variant_id': 'OPEN:bottle',
        'selections': const <Map<String, dynamic>>[],
        'price': price,
        'name': name,
        'notes': ?notes,
      };
      expect(
        drinks([
          line('L1', 'House red', rank: 1, request: typed()),
          line('L2', 'House red', rank: 2, request: typed(price: '14.00')),
          line('L3', 'House red', rank: 3, request: typed(name: 'House white')),
          line('L4', 'House red', rank: 4, request: typed(notes: 'decanted')),
          line('L5', 'Red of the house', rank: 5, request: typed()), // sold before the menu renamed it
          line('L6', 'House red', rank: 6, request: typed()),
        ]).map((drink) => drink.lines.map((line) => line.lineId).join('+')),
        ['L1+L6', 'L2', 'L3', 'L4', 'L5'],
      );
    });

    test('from the Food menu and from the Drinks menu is one drink', () {
      Map<String, dynamic> from(String menu) => {'variant_id': 'Coke:regular', 'entry_id': '$menu:40'};
      final [coke] = drinks([
        line('L1', 'Coke', rank: 1, request: from('dinner')),
        line('L2', 'Coke', rank: 2, request: from('drinks')),
      ]);
      expect(coke.qty, 2);
    });

    test('is rung in line by line as it was, and what is over on the last', () {
      final [beer] = drinks([
        line('L1', 'Tsingtao', rank: 1),
        line('L2', 'Tsingtao', qty: 2, rank: 2),
        line('L3', 'Tsingtao', rank: 3),
      ]);
      List<(String, int)> again(int qty) => [for (final (line, n) in beer.again(qty)) (line.lineId, n)];
      expect(again(4), [('L1', 1), ('L2', 2), ('L3', 1)]);
      expect(again(6), [('L1', 1), ('L2', 2), ('L3', 3)]);
      expect(again(2), [('L1', 1), ('L2', 1)]);
      expect(again(1), [('L1', 1)]);
      expect(again(0), isEmpty);
    });
  });

  test('a round in words counts a drink once, whoever had it', () {
    String words(List<Line> lines) =>
        roundWords(roundsOf(lines, isDrink: (_) => true).first, (line) => line.item.toUpperCase());
    expect(
      words([
        line('L1', 'Tsingtao', seat: 1, rank: 1),
        line('L2', 'Mai Tai', seat: 2, rank: 2),
        line('L3', 'Tsingtao', seat: 3, rank: 3),
      ]),
      '2 × TSINGTAO, MAI TAI',
    );
    expect(words([line('L1', 'Coke')]), 'COKE');
  });
}
