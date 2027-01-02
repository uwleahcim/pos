import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/dish_names.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/adjustments_screen.dart';
import 'package:pos_app/reservations.dart';
import 'package:pos_app/screens/booking_dialog.dart';
import 'package:pos_app/screens/check_history_screen.dart';
import 'package:pos_app/screens/contests_screen.dart';
import 'package:pos_app/screens/day_report_screen.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/display_dialog.dart';
import 'package:pos_app/screens/eighty_six_board.dart';
import 'package:pos_app/screens/floor_editor.dart';
import 'package:pos_app/screens/food_cost_categories_screen.dart';
import 'package:pos_app/screens/guest_display_screen.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/kitchen_screen.dart';
import 'package:pos_app/screens/kitchen_times_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/logbook_screen.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/online_orders_screen.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_ahead_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/party_dialog.dart';
import 'package:pos_app/screens/pay_dialog.dart';
import 'package:pos_app/screens/pickup_board_screen.dart';
import 'package:pos_app/screens/points_by_hand_dialog.dart';
import 'package:pos_app/screens/prep_list_screen.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/print_log_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/restaurant_details_screen.dart';
import 'package:pos_app/screens/runs_screen.dart';
import 'package:pos_app/screens/sales_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/shift_notes_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/suggestions_screen.dart';
import 'package:pos_app/screens/tax_exempt_dialog.dart';
import 'package:pos_app/screens/texts_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/time_clock_screen.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/screens/void_dialog.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/screens/waste_screen.dart';
import 'package:pos_app/screens/who_paid.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/voids.dart';
import 'package:pos_app/waitlist.dart';

import 'catering_test.dart' as catering show week;
import 'check_history_test.dart' as history show dinner;
import 'contests_test.dart' as contests show maiTais;
import 'day_report_test.dart' as day show evening;
import 'dishes_report_test.dart' as sold show theWeek, today, week;
import 'drivers_test.dart' as drivers show tom, wei;
import 'finding_hubs_test.dart' show HandFinder, addressBox, hub1;
import 'guest_display_test.dart' as display show counterOrder, dish, opens;
import 'guests_report_test.dart' as guests show linda, lindaClosely, year;
import 'hub.dart';
import 'kitchen_screen_test.dart' as kitchen show dish, names, six, ticket;
import 'kitchen_times_test.dart' as times show theWeek, today, week;
import 'option_cost_test.dart' show optionsCatalog;
import 'print_log_test.dart' as prints show evening;
import 'reservations_test.dart' as book show five, week;
import 'round_again_test.dart' as rounds show barMenus, dish, table12;
import 'runs_test.dart' as runs show evening, monday;
import 'sales_report_test.dart' as sales show theWeek, today, week;
import 'suggestions_test.dart' as suggest show theWeek, today, week;
import 'texts_test.dart' as texts show at, lee, pat;
import 'time_clock_test.dart' as clock show clockOn, shift;
import 'today_test.dart' as today show busy;
import 'waitlist_test.dart' as wait show minute, seven;
import 'who_paid_test.dart' as paid show noted;

/// Every screen and box the stand-in hub can fill, opened in every look and size nobody had looked at
/// (audit of 2026-12-24, round 6, eleventh part). `every_look_test.dart` opens them and fails on anything
/// Flutter reports while drawing; the pictures of the audit were drawn from the same list.

/// A guest whose name is forty letters long.
const longGuest = 'Maximiliana Konstantinopolous-Featherstone';

/// A dish with a long name in English and in Chinese.
const longDish = 'Crispy Aromatic Szechuan Peppercorn Chicken with Dried Chili and Toasted Peanuts';
const longDishZh = '四川花椒香酥辣子鸡配干辣椒和烤花生（家庭装大份）';

/// A size the sweep draws at: how wide and tall, and how large the device's type is set.
typedef Look = ({String name, Size size, double type});

const phone = (name: 'phone', size: Size(390, 844), type: 1.0);
const smallPhone = (name: 'small phone with large type', size: Size(320, 568), type: 1.3);
const tabletUp = (name: 'tablet upright', size: Size(820, 1180), type: 1.0);
const tabletSide = (name: 'tablet on its side', size: Size(1180, 820), type: 1.0);
const macWide = (name: 'Mac window, wide', size: Size(1440, 900), type: 1.0);
const macNarrow = (name: 'Mac window, narrow', size: Size(520, 700), type: 1.0);
const sizes = <Look>[phone, smallPhone, tabletUp, tabletSide, macWide, macNarrow];

/// Every look the theme has: each colour of Display & theme, light and dark, with and without high contrast.
Map<String, ThemeData> looks() => {
  for (final palette in Settings.paletteChoices.keys)
    for (final dark in [false, true])
      for (final strong in [false, true])
        '$palette ${dark ? 'dark' : 'light'}${strong ? ' high contrast' : ''}': dark
            ? PosTheme.dark(highContrast: strong, palette: palette)
            : PosTheme.light(highContrast: strong, palette: palette),
};

/// One thing to draw: [fill] puts what it shows into the hub, [screen] builds it, and [then] taps its way
/// to a box or a tab that only opens from it.
class Scene {
  const Scene(this.name, this.screen, {this.fill, this.then, this.service = false, this.chinese = false});
  final String name;
  final Widget Function(Terminal t) screen;
  final void Function(Hub hub)? fill;
  final Future<void> Function(WidgetTester tester)? then;

  /// A screen somebody on the floor uses all evening.
  final bool service;

  /// Whoever is signed in reads the dishes in Chinese.
  final bool chinese;
}

/// The evening every scene is drawn on, so that no word on a screen comes from the real clock.
DateTime _night() => DateTime(2026, 11, 16, 21);

/// A time no clock has reached: a table's timer that starts then counts nothing, whatever day the test runs on.
final _never = DateTime(2100).millisecondsSinceEpoch;

int _ms(int hour, [int minute = 0]) => DateTime(2026, 11, 16, hour, minute).millisecondsSinceEpoch;

/// A to-go order, with a time that does not move with the day the test runs on.
Map<String, dynamic> toGo(
  String id,
  int no,
  String name, {
  String channel = 'phone',
  String stage = 'new',
  bool fired = false,
  bool delivery = false,
  String address = '12 Elm St, Winchester',
  String? driver,
  String? driverId,
}) => {
  'order_id': id,
  'status': 'open',
  'fields': {
    'order_type': 'takeout',
    'order_no': no,
    'customer_name': name,
    'phone': '781 555 01${no.toString().padLeft(2, '0')}',
    'channel': channel,
    'stage': driver == null ? stage : 'out',
    'promised_at': _ms(18, 30 + no),
    'quoted_minutes': delivery ? 45 : 20,
    'locale': 'en',
    if (delivery) ...{'handover': 'delivery', 'address': address, 'event_note': 'Ring twice, side door'},
    if (driver != null) ...{'driver': driver, 'driver_id': driverId, 'out_at': _ms(18, 10)},
  },
  'lines': {
    'L1': {'item': longDish, 'qty': 2, 'seat': 1, 'course': '2', 'status': 'active', 'fired': fired},
    'L2': {'item': 'Egg roll', 'qty': 1, 'seat': 1, 'course': '1', 'status': 'active', 'fired': fired},
  },
  'fired': fired ? {'2': '2026-11-16T18:00:00'} : <String, dynamic>{},
  'payments': <String, dynamic>{},
};

Map<String, dynamic> _priced(String id, String en, String zh, String total, {int qty = 1, List<String>? mods}) => {
  'line_id': id,
  'item': id,
  'name': en,
  'names': {'en': en, 'zh': zh},
  'qty': qty,
  'seat': 1,
  'unit_price': total,
  'total': total,
  'discount': '0.00',
  'modifiers': mods ?? <String>[],
  'tax_class': 'prepared_food',
};

/// The hub's check for a table of eight dishes, the names long in both languages.
Map<String, dynamic> longCheck() => {
  'lines': [
    _priced('L1', longDish, longDishZh, '25.95', mods: ['Extra spicy', 'Brown rice instead of white', 'No MSG']),
    _priced('L2', 'Peking Duck (Whole, carved at the table)', '北京烤鸭（整只，桌边片鸭）', '48.00'),
    _priced('L3', 'Hot tea', '热茶', '2.50', qty: 4),
    _priced('L4', 'House Special Fried Rice with Shrimp, Pork and Chicken', '本楼招牌虾仁叉烧鸡丁炒饭', '13.50'),
    _priced('L5', 'Egg roll', '蛋卷', '3.50', qty: 2),
    _priced('L6', 'Tsingtao', '青岛啤酒', '6.50', qty: 3),
    _priced('L7', 'Scallion Pancake', '葱油饼', '7.25'),
    _priced('L8', 'Hot and Sour Soup (Quart)', '酸辣汤（大）', '9.95'),
  ],
  'subtotal': '117.15',
  'tax_lines': [
    {'name': 'MA meals tax', 'rate_pct': '6.25', 'amount': '7.32'},
    {'name': 'Local meals tax', 'rate_pct': '0.75', 'amount': '0.88'},
  ],
  'tax_rate_pct': '7.00',
  'tax': '8.20',
  'total': '125.35',
};

Map<String, dynamic> _long(String id, int n) => {
  'entry_id': 'e$id',
  'number': '$n',
  'item': 'I$id',
  'name': n.isEven ? '$longDish $n' : 'Dish $n of the house',
  'second_name': n.isEven ? '$longDishZh$n' : '本楼菜$n',
  'variants': [
    {'variant_id': 'I$id:r', 'name': 'Regular', 'price': '${10 + n}.95', 'status': 'available'},
  ],
  'contains': <String>[],
  'tags': <String>[],
  'has_options': false,
  'needs_choice': false,
};

/// A long menu: fourteen categories of twelve dishes, every second dish with a long name in both languages.
Map<String, dynamic> longMenu() => {
  'menus': [
    {
      'menu': 'dinner',
      'name': 'Dinner',
      'priority': 0,
      'sections': [
        for (var c = 0; c < 14; c++)
          {
            'section_id': 'dinner/c$c',
            'name': c.isEven ? 'Chef\'s Szechuan and Hunan Specialties $c' : 'Soups $c',
            'second_name': c.isEven ? '主厨川湘特色菜$c' : '汤$c',
            'entries': [for (var d = 0; d < 12; d++) _long('$c-$d', c * 12 + d)],
            'sections': <dynamic>[],
          },
      ],
    },
  ],
};

/// A table's check with the eight dishes of [longCheck] on it, some of them at the kitchen.
Map<String, dynamic> longTable(String id, String at, {int guests = 4}) => {
  'order_id': id,
  'status': 'open',
  'fields': {'table': at, 'guests': guests, 'order_type': 'dine_in', 'server': 'Amy', 'server_id': 's1'},
  'lines': {
    for (var n = 1; n <= 8; n++)
      'L$n': {
        'item': 'L$n',
        'qty': 1,
        'seat': 1 + n % 4,
        'course': n < 3 ? '1' : '2',
        'status': 'active',
        'fired': n < 5,
      },
  },
  'fired': {'1': '2026-11-16T18:00:00'},
};

/// A busy evening: a check at every second table, ten to-go orders and six deliveries, one of each under
/// the forty-letter name.
void evening(Hub hub) {
  final floor = fixture('floor');
  final tables = [for (final table in floor['tables'] as List) (table as Map)['id'] as String];
  const stages = ['sat', 'unsent', 'held', 'fired'];
  final status = <String, dynamic>{};
  for (var n = 0; n < tables.length; n += 2) {
    final id = 'o${n + 1}';
    hub.orders.add(longTable(id, tables[n], guests: 2 + n % 5));
    status[tables[n]] = [
      {
        'order_id': id,
        'guests': 2 + n % 5,
        'server': n % 8 == 0 ? longGuest : 'Amy',
        'server_id': 's1',
        'opened_ms': _never,
        'items': 8,
        // a table that only sat, one with a course held and one with every course at the kitchen
        'fired': n % 6 == 0 ? <String>[] : (n % 6 == 2 ? ['1'] : ['1', '2']),
        'held': n % 6 == 2 ? ['2'] : <String>[],
        'total': '125.35',
        'timer': {'stage': stages[n % 4], 'since_ms': _never},
      },
    ];
  }
  hub
    ..floor = {...floor, 'status': status}
    ..menu = longMenu()
    ..check = longCheck()
    ..clockNow = _ms(19)
    ..withDrivers()
    ..keepsStages = true;
  for (var n = 1; n <= 10; n++) {
    hub.orders.add(
      toGo(
        't$n',
        60 + n,
        n == 1 ? longGuest : 'Linda Chen',
        channel: n.isEven ? 'phone' : 'counter',
        stage: n % 3 == 0 ? 'ready' : 'new',
        fired: n > 2,
      ),
    );
  }
  for (var n = 1; n <= 6; n++) {
    hub.orders.add(
      toGo(
        'd$n',
        80 + n,
        n == 1 ? longGuest : 'Wei Zhang',
        delivery: true,
        fired: true,
        stage: 'ready',
        address: n == 1 ? '1284 Massachusetts Avenue, Apartment 14B, Winchester, MA 01890' : '4 Oak Rd, Woburn',
        driver: n > 4 ? 'Tom' : null,
        driverId: n > 4 ? 'd1' : null,
      ),
    );
  }
}

/// Nine parties waiting, one under the forty-letter name with a long note.
///
/// The ones with a number were texted that their table is ready: the first answers at length, and of the
/// others one got the text, one did not, one answered STOP, and one is to be told (p8).
void waiting(Hub hub) {
  final now = wait.seven;
  Map<String, dynamic> ready(String number, String state, {String said = ''}) => Hub.aText(
    'r$number',
    number,
    'Hi, your table at China Sky is ready. Please see the host. Need a few more minutes? Reply to this text.',
    atMs: now - 2 * wait.minute,
    inbound: false,
    state: state,
    kind: 'table',
    said: said,
  );
  hub
    ..conversation('+17815550100', name: longGuest, unread: 12, [
      ready('+17815550100', 'read'),
      Hub.aText(
        'a0',
        '+17815550100',
        'Could you hold it for ten more minutes please? We are still looking for a place to park, 我们马上就到，谢谢！',
        atMs: now - wait.minute,
      ),
    ])
    ..conversation('+17815550102', [ready('+17815550102', 'delivered')])
    ..conversation('+17815550104', [
      ready('+17815550104', 'failed', said: 'the phone company took it for spam and did not deliver it'),
    ])
    ..conversation('+17815550106', const [], stoppedMs: now - wait.minute);
  hub
    ..clockNow = now
    ..parties = [
      Hub.waitParty(
        'p0',
        longGuest,
        12,
        atMs: now - 41 * wait.minute,
        quoted: 30,
        phone: '781 555 0100',
        note: 'Two high chairs, a wheelchair, a birthday cake in the walk-in and a window table if one opens',
      ),
      for (var n = 1; n <= 8; n++)
        Hub.waitParty(
          'p$n',
          ['Garcia', 'Chen', 'Okafor', 'Silva'][n % 4],
          2 + n,
          atMs: now - (4 * n) * wait.minute,
          quoted: n.isEven ? 20 : null,
          phone: n.isEven ? '781 555 010$n' : '',
          note: n == 3 ? 'High chair' : '',
        ),
    ];
}

/// The week's book, and a table for twelve under the forty-letter name with a long note.
void booked(Hub hub) => hub
  ..clockNow = book.five
  ..bookings = [
    ...book.week(),
    Hub.booking(
      'b9',
      longGuest,
      12,
      time: '19:45',
      table: 'B5',
      phone: '781 555 0100',
      note: 'Anniversary: a cake in the walk-in, two guests allergic to shellfish, one in a wheelchair',
    ),
  ];

/// Texts with five guests, one long and one from the forty-letter name.
void texting(Hub hub) {
  hub.conversation(texts.pat, name: longGuest, [
    Hub.aText('t1', texts.pat, 'Can I get two egg rolls for pickup?', atMs: texts.at(15, 40)),
    Hub.aText(
      't2',
      texts.pat,
      'Sure! Ready in 15 minutes. We are at 12 Main Street, the door beside the bakery; park behind the '
          'building and ring the bell if the front is locked.',
      atMs: texts.at(15, 41),
      inbound: false,
      by: 'Amy',
    ),
    Hub.aText('t4', texts.pat, '谢谢！请问可以加一份四川花椒香酥辣子鸡吗？不要太辣。', atMs: texts.at(15, 43)),
  ]);
  hub.conversation(texts.lee, unread: 1, [
    Hub.aText('t3', texts.lee, 'Do you have a table for 6 tonight?', atMs: texts.at(16, 1)),
  ]);
  for (var n = 0; n < 3; n++) {
    hub.conversation('+1781555020$n', name: ['Rosa Alvarez', 'Sam Okafor', ''][n], unread: n, [
      Hub.aText('x$n', '+1781555020$n', 'Running ten minutes late, please hold our table.', atMs: texts.at(14, n)),
    ]);
  }
}

/// The kitchen at six, with a ticket whose dishes have long names in both languages.
void cooking(Hub hub) {
  hub
    ..stations = {...kitchen.names}
    ..kitchen = [
      kitchen.ticket(
        'o1',
        22,
        [
          kitchen.dish('a', longDish, qty: 2, modifiers: ['Extra spicy', 'Brown rice instead of white'], seat: 1),
          kitchen.dish('b', longDishZh, note: 'no onions, no garlic, sauce on the side', seat: 2),
        ],
        table: '12',
        server: 'Amy',
        guests: 4,
        course: 'Entrees',
      ),
      kitchen.ticket(
        'o2',
        12,
        [
          kitchen.dish('a', 'Kung Pao Shrimp', modifiers: ['No peanuts'], allergy: 'Peanuts'),
          kitchen.dish('b', 'Egg Roll', qty: 4),
        ],
        orderNo: 14,
        customer: longGuest,
        channel: 'phone',
        promisedMs: kitchen.six.add(const Duration(minutes: 20)).millisecondsSinceEpoch,
        allergies: ['Order: Peanuts'],
      ),
      for (var n = 3; n < 9; n++)
        kitchen.ticket(
          'o$n',
          n,
          [kitchen.dish('a', 'Beef Lo Mein', qty: n)],
          table: '$n',
          server: 'Ben',
          guests: 2,
        ),
    ];
}

/// A table of six on its second round: names, choices and notes as long as they come, a beer that is sold out, and
/// egg rolls that wait in the drinks' course and would go along.
void drinking(Hub hub) {
  const umbrellas = ['Extra spicy rim', 'Half the sugar', 'In the glass with the dragon on it'];
  Map<String, dynamic> long(int ago, {String note = ''}) =>
      rounds.dish('ZOMBIE', longDish, zh: longDishZh, ago: ago, qty: 12, seat: 1, course: 'drinks', note: note);
  hub
    ..menu = {
      'menus': [
        ...longMenu()['menus'] as List,
        (rounds.barMenus(out: {'TSING'})['menus'] as List).last,
      ],
    }
    ..orders.add(
      rounds.table12([
        long(62),
        rounds.dish('TSING', 'Tsingtao', ago: 62, seat: 2, course: 'drinks'),
        long(25, note: 'light ice, no umbrella, and the cherry on the side'),
        rounds.dish('TSING', 'Tsingtao', ago: 25, seat: 2, course: 'drinks'),
        rounds.dish('COKE', 'Coke', ago: 25, seat: 6, course: 'drinks'),
        rounds.dish('EGGROLL', 'Egg Roll', qty: 24, course: 'drinks'),
      ]),
    )
    ..check = {
      ...longCheck(),
      'lines': [
        _priced('L1', longDish, longDishZh, '144.00', qty: 12),
        _priced('L2', 'Tsingtao', '青岛啤酒', '6.50'),
        _priced('L3', longDish, longDishZh, '144.00', qty: 12, mods: umbrellas),
        _priced('L4', 'Tsingtao', '青岛啤酒', '6.50'),
        _priced('L5', 'Coke', '可乐', '3.50'),
        _priced('L6', 'Egg Roll', '蛋卷', '84.00', qty: 24),
      ],
    };
}

/// A rice with a long name, out in three of the menu's groups: for today, for longer, and not at all.
final _rice = [
  for (final (id, group, status, until) in [
    ('dinner', 'Choice of rice', 'sold_out', DateTime(2026, 11, 17, 4)),
    ('lunch', 'Rice or noodles with a lunch special of the week, no substitutions', 'sold_out', null),
    ('sushi', 'Sushi options', 'available', null),
  ])
    MenuChoice(
      optionId: '$id:rice',
      name: 'Stir-fried brown rice with egg and scallion',
      group: group,
      status: status,
      until: until,
    ),
];

/// The long dish in two sizes: one with a number left, one that is out.
final _twoSizes = MenuEntry.fromJson({
  ..._long('1', 1),
  'name': longDish,
  'variants': [
    {'variant_id': 'L:half', 'name': 'Half', 'price': '24.00', 'status': 'available', 'left': 120, 'until': null},
    {
      'variant_id': 'L:whole',
      'name': 'Whole, carved at the table',
      'price': '48.00',
      'status': 'sold_out',
      'left': null,
      'until': '2026-11-17T04:00:00-05:00',
    },
  ],
});

Widget _orders(Terminal t) => OrdersScreen(
  api: t.api,
  outbox: t.outbox,
  settings: t.settings,
  session: t.session,
  camera: NoCamera(),
  photos: t.photos,
);

Widget _check(Terminal t) => OrderScreen(
  api: t.api,
  outbox: t.outbox,
  photos: t.photos,
  orderId: 'o1',
  session: t.session,
  now: () => _night().millisecondsSinceEpoch,
);

/// A button that opens [box] as the app opens a box, tapped by the sweep.
Widget _opens(WidgetBuilder box) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => showDialog<void>(context: context, builder: box),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await rest(tester);
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  if (what.evaluate().isEmpty) return;
  await tester.tap(what.first, warnIfMissed: false);
  await rest(tester);
}

/// A little time for what moves to come to rest; never until nothing moves, since a reading mark never stops.
Future<void> rest(WidgetTester tester) async {
  for (var n = 0; n < 6; n++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

const _admin = 'tok-admin';

/// On a phone the check is behind its tab; on a wide screen it stands beside the menu already.
Future<void> _checkTab(WidgetTester tester) => _tap(tester, find.textContaining(RegExp(r'^Check ')));

/// The question as a check with money owed is closed.
const _closing = PayDialog(
  due: '1250.35',
  channel: 'counter',
  partial: true,
  sends: false,
  unpaid: [
    VoidReason(id: 'left', name: 'Left without paying'),
    VoidReason(id: 'pays-later', name: 'Pays later'),
    VoidReason(id: 'other', name: 'Other'),
  ],
);

final scenes = <Scene>[
  // what the floor works on all evening
  Scene('the floor', _orders, fill: evening, service: true),
  Scene(
    'the list of checks',
    _orders,
    fill: evening,
    service: true,
    then: (tester) => _tap(tester, find.byTooltip('List of checks')),
  ),
  Scene('a check', _check, fill: evening, service: true, then: _checkTab),
  Scene('the menu', _check, fill: evening, service: true),
  Scene('a check read in Chinese', _check, fill: evening, service: true, chinese: true, then: _checkTab),
  Scene('the menu read in Chinese', _check, fill: evening, service: true, chinese: true),
  Scene(
    'the same round of drinks again',
    _check,
    fill: drinking,
    service: true,
    then: (tester) async {
      await _tap(tester, find.byTooltip('Fire'));
      await _tap(tester, find.byKey(const ValueKey('round-again')));
      expect(find.byKey(const ValueKey('round-sheet')), findsOneWidget);
    },
  ),
  Scene(
    'pay',
    (t) => _opens((_) => const PayDialog(due: '125.35', channel: 'counter')),
    service: true,
    then: _open,
  ),
  Scene(
    'pay at pickup, a delivery',
    (t) => _opens((_) => const PayDialog(due: '1250.35', channel: 'phone', payAtPickup: true, delivery: true)),
    service: true,
    then: _open,
  ),
  Scene('how a check was paid, as it closes', (t) => _opens((_) => _closing), service: true, then: _open),
  Scene(
    'a check nobody paid',
    (t) => _opens((_) => _closing),
    service: true,
    then: (tester) async {
      await _open(tester);
      await _tap(tester, find.text('Not paid').first);
      await _tap(tester, find.text('Left without paying'));
    },
  ),
  Scene(
    'the waitlist',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven),
    fill: waiting,
    service: true,
  ),
  Scene(
    'a party of the waitlist whose guest answered, opened',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven, device: 't1'),
    fill: waiting,
    service: true,
    then: (tester) => _tap(tester, find.textContaining('Maximiliana')),
  ),
  Scene(
    'a party of the waitlist just texted that its table is ready',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven),
    fill: (hub) {
      waiting(hub);
      hub.parties!.removeWhere((party) => party['id'] != 'p8');
    },
    service: true,
    then: (tester) => _tap(tester, find.byKey(const ValueKey('party-text:p8'))),
  ),
  Scene(
    'a party added to the waitlist',
    (t) => _opens((_) => PartyDialog(api: t.api, staffId: 's4', list: const Waitlist(), nowMs: () => wait.seven)),
    fill: waiting,
    service: true,
    then: _open,
  ),
  Scene(
    'the reservations',
    (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => book.five),
    fill: booked,
    service: true,
  ),
  Scene(
    'the deliveries',
    (t) => DeliveriesScreen(
      api: t.api,
      outbox: t.outbox,
      session: t.session,
      roster: const Roster([drivers.tom, drivers.wei]),
      onOpen: (_) async {},
      now: _night,
    ),
    fill: evening,
    service: true,
  ),
  Scene(
    'the texts',
    (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', nowMs: () => t.hub.clockNow),
    fill: texting,
    service: true,
  ),
  Scene(
    'a conversation',
    (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', open: texts.pat, nowMs: () => t.hub.clockNow),
    fill: texting,
    service: true,
  ),
  Scene(
    'a kitchen screen',
    (t) => KitchenScreen(api: t.api, outbox: t.outbox, stations: const ['wok'], now: () => kitchen.six, onStaff: () {}),
    fill: cooking,
    service: true,
  ),
  Scene(
    'the pickup board',
    (t) => PickupBoardScreen(api: t.api, now: () => DateTime(2026, 11, 16, 18, 20), onStaff: () {}),
    fill: evening,
    service: true,
  ),
  Scene('the guest display', (t) => GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}), service: true),
  Scene(
    'the guest display with an order',
    (t) => GuestDisplayScreen(api: t.api, of: 'mac1', onStaff: () {}),
    fill: (hub) => display.opens(
      hub,
      display.counterOrder(
        lines: [
          display.dish(2, longDish, '51.90'),
          display.dish(1, longDishZh, '25.95'),
          for (var n = 0; n < 6; n++) display.dish(1 + n, 'Jasmine Tea', '20.00'),
        ],
      ),
    ),
    service: true,
  ),
  Scene(
    'the sign-in',
    (t) => SignInScreen(session: t.session..signOut(), settings: t.settings, camera: NoCamera()),
    service: true,
  ),
  Scene(
    'the sold-out board',
    (t) => _opens((_) => EightySixBoard(api: t.api)),
    fill: (hub) => hub.board = [
      {'target_id': 'LONG:quart', 'name': '$longDish (Quart)', 'status': 'sold_out', 'by': 'Amy', 'until': null},
      {
        'target_id': 'dinner:rice',
        'name': _rice.first.name,
        'status': 'sold_out',
        'by': longGuest,
        'until': Hub.nightOver,
        'groups': [for (final place in _rice) place.group],
        'also': ['lunch:rice', 'sushi:rice'],
      },
      {
        'target_id': 'WINGS:6pc',
        'name': 'Chicken wings',
        'status': 'sold_out',
        'by': 'Ben',
        'left': 0,
        'total': 12,
        'until': Hub.nightOver,
      },
      {
        'target_id': 'EGGROLL:regular',
        'name': 'Egg roll',
        'status': 'available',
        'by': null,
        'left': 3,
        'total': 12,
        'until': Hub.nightOver,
      },
    ],
    service: true,
    then: _open,
  ),
  Scene(
    'the 86 box of a choice that stands in three groups',
    (t) => _opens((_) => EightySixDialog.choice(api: t.api, places: _rice)),
    service: true,
    then: _open,
  ),
  Scene(
    'the 86 box of a dish of two sizes, with a number that is none',
    (t) => _opens((_) => EightySixDialog(api: t.api, entry: _twoSizes)),
    service: true,
    then: (tester) async {
      await _open(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('left:L:half')));
      await tester.enterText(find.byKey(const ValueKey('left:L:half')), '0');
      await tester.ensureVisible(find.byKey(const ValueKey('left-set:L:half')));
      await _tap(tester, find.byKey(const ValueKey('left-set:L:half')));
      expect(find.textContaining('from 1 to 999'), findsOneWidget);
    },
  ),
  Scene(
    'a dish whose brown rice ran out after it was picked',
    (t) => _opens(
      (_) => ItemSheet(
        api: t.api,
        entry: MenuEntry.fromDetail(ItemDetail.fromJson(fixture('item_gtc'))),
        initial: ChosenLine(
          name: "General Tso's Chicken",
          request: LineRequest(variantId: 'GTC:pint')..selections['rice'] = ['rice:brown'],
          qty: 1,
          note: '',
        ),
        onEightySix: () {},
      ),
    ),
    fill: (hub) => hub.marks['rice:brown'] = Hub.nightOver,
    service: true,
    then: (tester) async {
      await _open(tester);
      expect(find.text('Brown rice is sold out'), findsOneWidget);
    },
  ),
  Scene(
    'why a dish is voided',
    (t) => _opens(
      (_) => VoidDialog(
        title: 'Void $longDish?',
        body: 'The kitchen has it. A manager signs for it.',
        reasons: [
          for (final name in ['Guest changed their mind', 'Rang in by mistake', 'Kitchen ran out', 'Quality', 'Other'])
            VoidReason(name: name),
        ],
      ),
    ),
    service: true,
    then: _open,
  ),
  Scene(
    'a table booked',
    (t) => _opens(
      (_) => BookingDialog(
        api: t.api,
        staffId: 's4',
        book: const Book(today: '2026-11-16'),
        name: longGuest,
      ),
    ),
    fill: booked,
    service: true,
    then: _open,
  ),
  Scene('tax exempt', (t) => _opens((_) => const TaxExemptDialog()), service: true, then: _open),
  Scene(
    'Display & theme',
    (t) => _opens((_) => DisplayDialog(session: t.session, settings: t.settings)),
    then: _open,
  ),
  Scene(
    'the time clock',
    (t) => TimeClockScreen(api: t.api, token: _admin, device: 't1', now: () => DateTime(2026, 11, 16, 20)),
    fill: (hub) => hub
      ..timeClock = clock.clockOn()
      ..clockNow = _ms(20)
      ..shifts.addAll([
        clock.shift('a1', 's1', 'Amy', 'server', _ms(11), outMs: _ms(15, 30)),
        clock.shift('a2', 's2', longGuest, 'bartender', _ms(16)),
        clock.shift('a3', 's4', 'Holly', 'host', _ms(16, 30), breaks: [(_ms(18), _ms(18, 20))]),
      ]),
  ),

  // settings
  Scene('Settings', (t) => SettingsScreen(settings: t.settings, api: t.api)),
  // what stands under its two boxes while somebody types: the hub's note under the name of a terminal that
  // is being set up, and what is wrong with an address under the addresses
  Scene(
    'Settings, being set up, the hub has a screen of that name',
    (t) => SettingsScreen(
      settings: Settings(device: '', endpoints: const []),
      firstRun: true,
      finder: HandFinder(const HubsFound(hubs: [hub1])),
      ownName: 'Mikes-iPad-Pro',
      namesAt: (base) async => const ['bar1', 'Mikes-iPad-Pro'],
    ),
  ),
  Scene(
    'Settings, a line that is no address',
    (t) => SettingsScreen(settings: t.settings, api: t.api),
    then: (tester) async {
      await tester.enterText(find.byKey(addressBox), 'http://hub:8000\nhttp://192.168.1.10:8OOO');
      await rest(tester);
    },
  ),
  Scene(
    'Location',
    (t) => LocationSettingsScreen(api: t.api, token: _admin, device: 't1'),
    fill: evening,
  ),
  Scene('Printers', (t) => PrintersScreen(api: t.api, token: _admin)),
  Scene('Ticket and bill layouts', (t) => PrintLayoutsScreen(api: t.api, token: _admin)),
  Scene('Restaurant details', (t) => RestaurantDetailsScreen(api: t.api, token: _admin)),
  Scene('the floor editor', (t) => FloorEditorScreen(api: t.api, token: _admin)),
  Scene(
    'the menu editor',
    (t) => MenuEditorScreen(api: t.api, settings: t.settings, token: _admin),
    fill: (hub) => hub.adminMenu = optionsCatalog(),
  ),
  Scene(
    'food cost by category',
    (t) => FoodCostCategoriesScreen(api: t.api, token: _admin, aim: const FoodCostAim()),
    fill: (hub) => hub.adminMenu = optionsCatalog(),
  ),
  Scene('points by hand on an older hub', (t) => PointsByHandScreen(api: t.api, token: _admin)),
  Scene(
    'points by hand',
    (t) => PointsByHandScreen(api: t.api, token: _admin),
    fill: (hub) => hub.handChanges = [],
  ),
  Scene('prices ahead', (t) => PricesAheadScreen(api: t.api, token: () => _admin, now: _night)),
  Scene('price changes', (t) => PriceChangesScreen(api: t.api, token: _admin, now: _night)),

  // reports
  Scene('the list of reports', (t) => ReportsHubScreen(api: t.api, token: _admin, by: 'Mike', device: 't1')),
  Scene(
    'Today',
    (t) => TodayScreen(api: t.api, token: _admin, by: 'Mike', device: 't1'),
    fill: (hub) => hub.today = today.busy(),
  ),
  Scene(
    'Sales',
    (t) => SalesScreen(api: t.api, token: _admin, now: _night),
    fill: (hub) => hub.sales = {sales.theWeek: sales.week(), '': sales.today()},
  ),
  Scene(
    'Dishes sold',
    (t) => DishesScreen(api: t.api, token: _admin, now: _night),
    fill: (hub) => hub.dishes = {sold.theWeek: sold.week(), '': sold.today()},
  ),
  Scene(
    'Kitchen times',
    (t) => KitchenTimesScreen(api: t.api, token: _admin, now: _night),
    fill: (hub) => hub.kitchenTimes = {times.theWeek: times.week(), '': times.today()},
  ),
  Scene(
    'Suggestions',
    (t) => SuggestionsScreen(api: t.api, token: _admin, now: _night),
    fill: (hub) => hub.suggestions = {suggest.theWeek: suggest.week(), '': suggest.today()},
  ),
  Scene(
    'Guests',
    (t) => GuestsScreen(api: t.api, token: _admin),
    fill: (hub) => hub
      ..guests = guests.year()
      ..guestDetails = {guests.linda: guests.lindaClosely()},
  ),
  Scene(
    'Who paid',
    (t) => WhoPaidScreen(api: t.api, token: _admin),
    fill: (hub) => hub
      ..guests = guests.year()
      ..paidChecks = paid.noted(),
  ),
  Scene(
    'the day report',
    (t) => DayReportScreen(api: t.api, token: _admin, device: 't1', now: _night),
    fill: (hub) => hub.days = {'': day.evening()},
  ),
  Scene(
    'voids and comps',
    (t) => AdjustmentsScreen(api: t.api, token: _admin, now: _night),
    fill: (hub) => hub.report = {
      'voids': [
        for (var n = 0; n < 6; n++)
          {
            'order_id': 'o$n',
            'table': n.isEven ? '12' : null,
            if (n.isOdd) 'order_no': 7 + n,
            'item': n == 0 ? longDish : 'Peking Duck',
            'qty': 1 + n,
            'amount': '48.00',
            'reason': 'kitchen-error',
            'reason_name': n.isEven ? 'Kitchen error' : 'Guest changed their mind',
            'by': n == 1 ? longGuest : 'Amy',
            'approved_by': {'staff_id': 's3', 'name': 'Mike'},
            'at_ms': _ms(12, n),
          },
      ],
    },
  ),
  Scene(
    "a check's history",
    (t) => CheckHistoryScreen(api: t.api, token: _admin, orderId: 'o1'),
    fill: (hub) => hub.histories = {'o1': history.dinner()},
  ),
  Scene(
    'Contests',
    (t) => ContestsScreen(api: t.api, device: 't1', token: _admin, now: () => DateTime(2026, 11, 16, 16, 2)),
    fill: contests.maiTais,
  ),
  Scene('notes for the shift', (t) => ShiftNotesScreen(api: t.api, device: 't1', token: _admin, now: _night)),
  Scene("the manager's log", (t) => LogbookScreen(api: t.api, token: _admin, device: 't1', now: _night)),
  Scene('the waste log', (t) => WasteScreen(api: t.api, staffId: 's3', token: _admin, now: _night)),
  Scene(
    'the print log',
    (t) => PrintLogScreen(api: t.api, token: _admin, now: _night),
    fill: prints.evening,
  ),
  Scene(
    'orders ahead',
    (t) => OrdersAheadScreen(api: t.api, onOpen: (_) async {}),
    fill: (hub) => hub.ahead = catering.week(),
  ),
  Scene(
    'a prep list',
    (t) => PrepListScreen(api: t.api, day: '2026-12-05', heading: 'Tomorrow'),
    fill: (hub) => hub.ahead = catering.week(),
  ),
  Scene(
    'the runs',
    (t) => RunsScreen(api: t.api, session: t.session),
    fill: (hub) => hub.runs = {runs.monday: runs.evening()},
  ),
  Scene(
    'online orders',
    (t) => OnlineOrdersScreen(api: t.api),
    fill: (hub) => hub.online = Hub.onlineStatus(came: 12, placed: 9, booked: 3, failed: 1, unread: 2, waiting: 1),
  ),
];

/// How far apart two colours are, as the rule for words that can be read counts it: 4.5 to 1 at the least for
/// words of the usual size.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return ((la > lb ? la : lb) + 0.05) / ((la > lb ? lb : la) + 0.05);
}

/// What a paragraph on the screen says, where, and in which colour: for working out the contrast from the
/// picture (the colour behind it is read off the picture itself).
List<Map<String, Object?>> paragraphs(WidgetTester tester) {
  final out = <Map<String, Object?>>[];
  void walk(RenderObject object) {
    if (object is RenderParagraph && object.attached && object.hasSize) {
      final said = object.text.toPlainText();
      final style = object.text.style;
      final color = style?.color;
      if (said.trim().isNotEmpty && color != null) {
        final at = object.localToGlobal(Offset.zero) & object.size;
        out.add({
          'text': said.length > 60 ? said.substring(0, 60) : said,
          'x': at.left,
          'y': at.top,
          'w': at.width,
          'h': at.height,
          'color': color.toARGB32(),
          'size': (style?.fontSize ?? 14) * object.textScaler.scale(1),
          'weight': style?.fontWeight?.value ?? 400,
        });
      }
    }
    object.visitChildren(walk);
  }

  tester.binding.renderViews.forEach(walk);
  return out;
}

/// Opens [scene] in [theme] at [look], and gives back what Flutter reported while it was drawn, each as one
/// line. [drawn] is called while the scene stands, for a picture.
Future<List<String>> draw(
  WidgetTester tester,
  Scene scene,
  ThemeData theme,
  Look look, {
  double ratio = 1,
  Future<void> Function()? drawn,
}) async {
  final reported = <String>[];
  final was = FlutterError.onError;
  FlutterError.onError = (details) {
    final all = details.toString();
    final first = details.exceptionAsString().split('\n').first;
    final widget = RegExp(r'The relevant error-causing widget was:\s+(\S+)\s+\S*?(lib/[^\s:]+:\d+)').firstMatch(all);
    reported.add(widget == null ? first : '$first [${widget.group(1)} ${widget.group(2)}]');
  };
  try {
    final t = await terminal(tester);
    tester.view
      ..devicePixelRatio = ratio
      ..physicalSize = look.size * ratio;
    tester.platformDispatcher.textScaleFactorTestValue = look.type;
    scene.fill?.call(t.hub);
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey('${scene.name} ${look.name}'),
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => DishLanguage(chinese: scene.chinese, child: child!),
        home: scene.screen(t),
      ),
    );
    await rest(tester);
    await scene.then?.call(tester);
    await drawn?.call();
  } catch (error) {
    reported.add('$error'.split('\n').first);
  } finally {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    FlutterError.onError = was;
  }
  return reported;
}

/// The lines of [found] as one text for a failure, or to keep.
String listed(Map<String, List<String>> found) => const JsonEncoder.withIndent('  ').convert(found);

/// Where the sweep writes what it found when asked to (`SWEEP_OUT`).
void keep(String name, Map<String, List<String>> found) {
  final out = Platform.environment['SWEEP_OUT'];
  if (out != null) File('$out/$name.json').writeAsStringSync(listed(found));
}
