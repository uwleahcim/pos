/// The menu as it is used all evening: three menus open at once, a category open with its dishes, a dish that asks for
/// its size or for what is in it, what goes with the dish just rung in, a dish looked for. The other scenes of
/// `every_look.dart` draw the menu as it opens, on its categories, and no more.
///
/// The names are a restaurant's own, long and short, in both languages: what is cut here is cut in service.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'every_look.dart';
import 'hub.dart';

/// A dish on a menu, sold in [sizes] (a name and a price each). [short] says how many are left of the first of them:
/// none is a dish that is sold out.
Map<String, dynamic> _dish(
  String menu,
  String number,
  String name,
  String? second, {
  String? item,
  List<(String, String)> sizes = const [('Regular', '12.95')],
  int? short,
  bool asks = false,
  bool asksPrice = false,
  List<String> goesWith = const [],
}) => {
  'entry_id': '$menu:$number',
  'number': number,
  'item': item ?? number,
  'name': name,
  'second_name': second,
  'variants': [
    for (final (n, (size, price)) in sizes.indexed)
      {
        'variant_id': '${item ?? number}:${size.toLowerCase()}',
        'name': size,
        'price': price,
        'status': n == 0 && short == 0 ? 'sold_out' : 'available',
        'left': n == 0 ? short : null,
      },
  ],
  'contains': <String>[],
  'tags': <String>[],
  'has_options': asks || item == 'GTC',
  'needs_choice': asks,
  'asks_price': asksPrice,
  'goes_with': goesWith,
  'tax_class': 'prepared_food',
};

Map<String, dynamic> _category(String id, String name, String? second, List<Map<String, dynamic>> dishes) => {
  'section_id': id,
  'name': name,
  'second_name': second,
  'entries': dishes,
  'sections': <Map<String, dynamic>>[],
};

/// The first page of the food: every kind of dish there is, in one category.
List<Map<String, dynamic>> _appetizers(String menu) => [
  _dish(
    menu,
    'A01',
    'Vegetable Spring Rolls (2)',
    '素春卷',
    sizes: [('Regular', '5.95')],
    goesWith: ['A12', 'A05', '801'],
  ),
  _dish(menu, 'A04', 'Chicken Wings (8)', '雞翅', sizes: [('Regular', '9.95')], short: 3),
  _dish(menu, 'A05', 'Fried Chicken Fingers', '雞條', sizes: [('Regular', '9.95')]),
  _dish(menu, 'A08', 'Bar-B-Q Boneless Spare Ribs (4)', '無骨排骨', short: 0),
  _dish(menu, 'A12', 'Cold Noodles with Sesame Sauce', '涼麵', sizes: [('Regular', '8.95')]),
  _dish(menu, 'A22', 'Appetizer Platter (for one)', '一人餐', sizes: [('Regular', '14.95')], asks: true),
  _dish(menu, 'A19', 'Appetizers Platter (for two)', '兩人餐', sizes: [('Regular', '26.95')], asks: true),
  _dish(menu, 'A18', 'Crispy Calamari with Salt & Pepper', '椒鹽魷魚', sizes: [('Regular', '17.95')]),
  _dish(menu, 'A30', 'Sliced Chicken with Chinese Eggplant', '茄子雞', sizes: [('Regular', '15.95')]),
  _dish(menu, 'A31', 'Bean Curd with Assorted Vegetables', '豆腐蔬菜', sizes: [('Regular', '15.95')]),
  _dish(menu, 'A32', 'Bean Curd with Vegetable Soup (for two)', '蔬菜豆腐湯', sizes: [('Regular', '7.95')]),
  _dish(menu, 'A33', 'Complementary', null, sizes: [('Regular', '0.00')]),
  _dish(menu, 'A99', 'Open Food', null, asksPrice: true),
];

const _rolls = [
  'Kappa Maki',
  'Tekka Maki',
  'California Maki',
  'Spicy Salmon Maki',
  'Avocado and Cucumber Maki',
  'Shrimp Tempura Maki',
  'Philadelphia Maki',
  'Eel and Avocado Maki',
];

/// What the combination of three rolls asks: which three, the first of them with a sauce of its own to pick.
final _threeRolls = <String, dynamic>{
  'item': 'M3',
  'name': 'Maki Combination (any three rolls)',
  'kind': 'combo',
  'variants': [
    {'variant_id': 'M3:regular', 'name': 'Regular', 'price': '22.95', 'status': 'available'},
  ],
  'groups': [
    {
      'group_id': 'roll',
      'name': 'Rolls',
      'min_select': 3,
      'max_select': 3,
      'allow_quantity': true,
      'options': [
        for (final (n, name) in _rolls.indexed)
          {
            'option_id': 'roll:$n',
            'name': name,
            'price': n == 5 ? '2.00' : '0.00',
            'is_default': false,
            'status': n == 1 ? 'sold_out' : 'available',
            'linked_item': 'K0$n',
            'groups': [
              if (n == 0)
                {
                  'group_id': 'sauce',
                  'name': 'Sauce on the side',
                  'min_select': 1,
                  'max_select': 1,
                  'options': [
                    {'option_id': 'sauce:soy', 'name': 'Soy sauce', 'price': '0.00', 'status': 'available'},
                    {'option_id': 'sauce:mayo', 'name': 'Spicy mayonnaise', 'price': '0.50', 'status': 'available'},
                  ],
                },
            ],
          },
      ],
    },
  ],
  'tax_class': 'prepared_food',
};

const _food = <(String, String, String?)>[
  ('appetizers', 'Appetizers', '頭抬'),
  ('soup', 'Soup', '湯'),
  ('chicken', 'Chicken', '雞'),
  ('sushi', 'Sushi & Sashimi Entrees', null),
  ('pork', 'Pork', '肉'),
  ('beef', 'Beef', '牛'),
  ('seafood', 'Seafood', '海鮮'),
  ('japanese', 'Japanese Appetizers', null),
  ('house', 'House Specials', '大廚菜'),
  ('gifts', 'Gift Certificates', null),
];

/// The menus of a restaurant at noon: Lunch, a menu of a single category, whose dishes stand there at once; Food, in
/// its categories; and Drinks. With [more] two others are open as well.
Map<String, dynamic> menusAtNoon({bool more = false}) => {
  'revision': 0,
  'menus': [
    {
      'menu': 'lunch',
      'name': 'Lunch',
      'priority': 10,
      'sections': [_category('lunch/specials', 'Lunch Specials', '午特', _appetizers('lunch'))],
    },
    {
      'menu': 'food',
      'name': 'Food',
      'priority': 0,
      'sections': [
        for (final (id, name, second) in _food)
          _category('food/$id', name, second, switch (id) {
            'appetizers' => _appetizers('food'),
            'chicken' => [
              _dish(
                'food',
                '87',
                "General Tso's Chicken",
                '左宗雞',
                item: 'GTC',
                sizes: [('Pint', '13.95'), ('Quart', '24.95')],
                short: 2,
              ),
              _dish('food', '88', 'Sliced Chicken with Assorted Vegetables', '素菜雞片'),
            ],
            'sushi' => [
              _dish('food', 'M3', 'Maki Combination (any three rolls)', '三卷餐', asks: true),
              _dish('food', 'M4', 'Sushi and Sashimi for Two', '壽司刺身', sizes: [('Regular', '64.95')]),
            ],
            _ => [_dish('food', '801${id.length}', 'Hot & Sour Seafood Soup (for two)', '海鮮酸辣湯')],
          }),
      ],
    },
    for (final (id, name) in [
      ('drinks', 'Drinks'),
      if (more) ...const [('happy', 'Happy hour'), ('late', 'Late night')],
    ])
      {
        'menu': id,
        'name': name,
        'priority': -10,
        'sections': [
          _category('$id/beer', 'Beer', '啤酒', [_dish(id, '801', 'Tsingtao', '青島啤酒')]),
          _category('$id/wine', 'White Wine', '白葡萄酒', [_dish(id, 'W1', 'Chardonnay, Chateau Ste. Michelle', null)]),
        ],
      },
  ],
};

/// An evening with [menusAtNoon] on the first table's screen, and two of the first dish on its check.
void _inUse(Hub hub, {bool more = false}) {
  evening(hub);
  hub
    ..menu = menusAtNoon(more: more)
    ..items['M3'] = _threeRolls;
  final order = hub.orders.firstWhere((order) => order['order_id'] == 'o1');
  (order['lines'] as Map<String, dynamic>)['L9'] = <String, dynamic>{
    'item': 'Vegetable Spring Rolls (2)',
    'request': {'variant_id': 'A01:regular', 'entry_id': 'food:A01'},
    'qty': 2,
    'seat': 1,
    'course': '1',
    'status': 'active',
    'fired': false,
  };
}

/// Taps the menu of that name among the tabs, then each of [keys]: a category, a dish, a choice.
Future<void> Function(WidgetTester tester) _on(String menu, [List<String> keys = const []]) => (tester) async {
  await tapFirst(tester, find.descendant(of: find.byKey(const ValueKey('menu-tabs')), matching: find.text(menu)));
  for (final key in keys) {
    await tapFirst(tester, find.byKey(ValueKey(key)));
  }
};

/// The menu of an order's screen while somebody works on it.
final menuScenes = <Scene>[
  const Scene('the menu at noon, three of them open', theCheck, fill: _inUse, service: true),
  Scene(
    'the menu, a category open',
    theCheck,
    fill: _inUse,
    service: true,
    then: _on('Food', ['s:food/appetizers']),
    shows: 'Vegetable Spring Rolls (2)',
  ),
  Scene(
    'the menu, a category open, read in Chinese',
    theCheck,
    fill: _inUse,
    service: true,
    chinese: true,
    then: _on('Food', ['s:food/appetizers']),
    shows: '素春卷',
  ),
  Scene(
    'the menu, a dish that asks for its size',
    theCheck,
    fill: _inUse,
    service: true,
    then: _on('Food', ['s:food/chicken', 'e:food:87:GTC']),
    shows: 'Quart',
  ),
  Scene(
    'the menu, a dish that asks what is in it',
    theCheck,
    fill: _inUse,
    service: true,
    then: _on('Food', ['s:food/sushi', 'e:food:M3:M3', 'req-option:roll:roll:0']),
    shows: 'Kappa Maki',
  ),
  Scene(
    'the menu, what goes with the dish just rung in',
    theCheck,
    fill: _inUse,
    service: true,
    then: _on('Food', ['s:food/appetizers', 'e:food:A01:A01']),
    shows: 'Goes with Vegetable Spring Rolls (2)',
  ),
  Scene(
    'the menu, a dish looked for',
    theCheck,
    fill: _inUse,
    service: true,
    then: (tester) async {
      await tester.enterText(find.byType(TextField).first, 'chicken with');
      await rest(tester);
    },
    shows: 'Sliced Chicken with Assorted Vegetables',
  ),
  Scene('the menu, five of them open', theCheck, fill: (hub) => _inUse(hub, more: true), service: true),
];
