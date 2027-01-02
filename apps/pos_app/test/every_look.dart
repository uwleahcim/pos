import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/bag.dart';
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

import 'all_set.dart' show allSetScenes;
import 'catering_test.dart' as catering show week;
import 'check_history_test.dart' as history show dinner;
import 'contests_test.dart' as contests show maiTais;
import 'day_report_test.dart' as day show evening;
import 'dishes_report_test.dart' as sold show theWeek, today, week;
import 'drivers_test.dart' as drivers show tom, wei;
import 'finding_hubs_test.dart' show HandFinder, addressBox, hub1;
import 'gray_buttons.dart';
import 'guest_display_test.dart' as display show counterOrder, dish, opens;
import 'guests_nobody_counted_test.dart' as nobody show listed;
import 'guests_report_test.dart' as guests show linda, lindaClosely, year;
import 'hub.dart';
import 'kitchen_ready_test.dart' as ready show bags;
import 'kitchen_screen_test.dart' as kitchen show dish, names, six, ticket;
import 'kitchen_times_test.dart' as times show theWeek, today, week;
import 'location_search_test.dart' show everything;
import 'menu_in_use.dart' show menuScenes;
import 'option_cost_test.dart' show optionsCatalog;
import 'prep_test.dart' as prep show saturday;
import 'price_changes_test.dart' as changed show earlier, now, raise, yesterdays;
import 'prices_ahead_test.dart' as ahead show newYear, nextWeek, now;
import 'print_log_test.dart' as prints show evening;
import 'printer_tickets_test.dart' as tickets show restaurant;
import 'reservations_test.dart' as book show five, week;
import 'restaurant_details_test.dart' as details show sky;
import 'round_again_test.dart' as rounds show barMenus, dish, table12;
import 'runs_test.dart' as runs show evening, monday;
import 'sales_report_test.dart' as sales show theWeek, today, week;
import 'shift_notes_test.dart' as notes show entry, fiveEntries, note;
import 'suggestions_test.dart' as suggest show theWeek, today, week;
import 'texts_test.dart' as texts show at, lee, pat;
import 'time_clock_test.dart' as clock show clockOn, shift;
import 'today_test.dart' as today show busy;
import 'waitlist_test.dart' as wait show minute, seven;
import 'waste_test.dart' as waste show night;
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
  const Scene(this.name, this.screen, {this.fill, this.then, this.shows, this.service = false, this.chinese = false});
  final String name;
  final Widget Function(Terminal t) screen;
  final void Function(Hub hub)? fill;
  final Future<void> Function(WidgetTester tester)? then;

  /// Words that stand on the screen once [then] is done. A scene named for a box draws nothing of the box
  /// when the tap that opens it finds no button any more, and nothing would say so.
  final String? shows;

  /// A screen somebody on the floor uses all evening.
  final bool service;

  /// Whoever is signed in reads the dishes in Chinese.
  final bool chinese;

  /// This scene, on a hub that is told something more before it is drawn.
  Scene filled(void Function(Hub hub) more) => Scene(
    name,
    screen,
    fill: (hub) {
      fill?.call(hub);
      more(hub);
    },
    then: then,
    shows: shows,
    service: service,
    chinese: chinese,
  );
}

/// The evening every scene is drawn on, so that no word on a screen comes from the real clock.
DateTime theNight() => DateTime(2026, 11, 16, 21);

/// A time no clock has reached: a table's timer that starts then counts nothing, whatever day the test runs on.
final neverYet = DateTime(2100).millisecondsSinceEpoch;

int tonightAt(int hour, [int minute = 0]) => DateTime(2026, 11, 16, hour, minute).millisecondsSinceEpoch;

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
  'fields': <String, dynamic>{
    'order_type': 'takeout',
    'order_no': no,
    'customer_name': name,
    'phone': '781 555 01${no.toString().padLeft(2, '0')}',
    'channel': channel,
    'stage': driver == null ? stage : 'out',
    'promised_at': tonightAt(18, 30 + no),
    'quoted_minutes': delivery ? 45 : 20,
    'locale': 'en',
    if (delivery) ...{'handover': 'delivery', 'address': address, 'event_note': 'Ring twice, side door'},
    if (driver != null) ...{'driver': driver, 'driver_id': driverId, 'out_at': tonightAt(18, 10)},
  },
  'lines': <String, dynamic>{
    'L1': <String, dynamic>{'item': longDish, 'qty': 2, 'seat': 1, 'course': '2', 'status': 'active', 'fired': fired},
    'L2': <String, dynamic>{'item': 'Egg roll', 'qty': 1, 'seat': 1, 'course': '1', 'status': 'active', 'fired': fired},
  },
  'fired': <String, dynamic>{if (fired) '2': '2026-11-16T18:00:00'},
  'payments': <String, dynamic>{},
};

/// The eight dishes of a table's check, the names long in both languages: what one is called, how many of it,
/// what they come to and what was chosen.
const _eight = <(String, String, int, String, List<String>)>[
  (longDish, longDishZh, 1, '25.95', ['Extra spicy', 'Brown rice instead of white', 'No MSG']),
  ('Peking Duck (Whole, carved at the table)', '北京烤鸭（整只，桌边片鸭）', 25, '1200.00', []),
  ('Hot tea', '热茶', 4, '10.00', []),
  ('House Special Fried Rice with Shrimp, Pork and Chicken', '本楼招牌虾仁叉烧鸡丁炒饭', 1, '13.50', []),
  ('Egg roll', '蛋卷', 2, '7.00', []),
  ('Tsingtao', '青岛啤酒', 3, '19.50', []),
  ('Scallion Pancake', '葱油饼', 1, '7.25', []),
  ('Hot and Sour Soup (Quart)', '酸辣汤（大）', 1, '9.95', []),
];

/// What the hub's check for the eight dishes comes to: over a thousand, for the comma ([handWritten]).
const longTotal = '1383.67';

/// The hub's check for a table of eight dishes.
Map<String, dynamic> longCheck() => {
  'lines': [
    for (final (n, (en, zh, qty, total, mods)) in _eight.indexed)
      {
        'line_id': 'L${n + 1}',
        'item': 'L${n + 1}',
        'name': en,
        'names': {'en': en, 'zh': zh},
        'qty': qty,
        'seat': 1 + (n + 1) % 4,
        'total': total,
        'discount': '0.00',
        'modifiers': mods,
        'tax_class': 'prepared_food',
      },
  ],
  'subtotal': '1293.15',
  'tax_lines': [
    {'name': 'MA meals tax', 'rate_pct': '6.25', 'amount': '80.82'},
    {'name': 'Local meals tax', 'rate_pct': '0.75', 'amount': '9.70'},
  ],
  'tax_rate_pct': '7.00',
  'tax': '90.52',
  'total': longTotal,
  // (a hub that knows of splitting says which checks a table pays on: one, here)
  'split': null,
  'checks': <Map<String, dynamic>>[],
};

/// [evening], and on the first table's check every kind of row there is under the dishes: two discounts, the gratuity,
/// an organization that pays no tax, and part of it paid twice. With [toGo] on an order to go, which says what goes in
/// its bag as well.
void fullFoot(Hub hub, {bool toGo = false}) {
  evening(hub);
  hub.check = {
    ...longCheck(),
    'discounts': [
      {
        'discount_id': 'D1',
        'reason': 'comp',
        'name': 'Manager comp',
        'kind': 'comp',
        'value': '0',
        'line_id': 'L2',
        'amount': '1200.00',
        'applied_by': 'Amy',
        'approved_by': {'staff_id': 's3', 'name': 'Mike'},
      },
      {
        'discount_id': 'D2',
        'reason': 'seniors',
        'name': 'Seniors on Tuesdays',
        'kind': 'percent',
        'value': '10',
        'amount': '9.32',
        'applied_by': 'Amy',
      },
    ],
    'discount_total': '1209.32',
    'charges': [
      {
        'charge_id': 'auto_gratuity',
        'name': 'Gratuity 18% (party of 6 or more)',
        'kind': 'percent',
        'value': '18',
        'amount': '232.77',
        'gratuity': true,
        'automatic': true,
        'taxed': false,
      },
    ],
    'charge_total': '232.77',
    'tax': '0.00',
    'total': '316.60',
    'tax_exempt': {
      'organisation': "St. Mary's Church of Winchester",
      'certificate': 'E-123-456-789',
      'approved_by': 'Mike',
      'approved_by_id': 's3',
      'by': 'Amy',
      'at_ms': 1,
      'tax': '90.52',
    },
    'payments': [
      {'payment_id': 'P1', 'method': 'cash', 'amount': '100.00', 'tendered': '1200.00', 'by': 'Amy'},
      {'payment_id': 'P2', 'method': 'gift card', 'amount': '50.00', 'by': 'Amy'},
    ],
    'paid': '150.00',
    'due': '166.60',
  };
  final order = hub.orders.firstWhere((order) => order['order_id'] == (toGo ? 't2' : 'o1'));
  if (toGo) {
    (order['fields'] as Map<String, dynamic>)['bag'] = bagField(const [
      BagItem(id: 'chopsticks', name: 'Chopsticks', qty: 12),
      BagItem(id: 'soy', name: 'Soy sauce', qty: 6),
      BagItem(id: 'napkins', name: 'Napkins'),
    ]);
  }
  order['payments'] = <String, dynamic>{
    'P1': <String, dynamic>{'method': 'cash', 'amount': '100.00', 'tendered': '1200.00', 'by': 'Amy'},
    'P2': <String, dynamic>{'method': 'gift card', 'amount': '50.00', 'by': 'Amy'},
  };
}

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

/// A table's check with the eight dishes of [longCheck] on it, some of them at the kitchen. (Each part of it takes
/// whatever the stand-in hub writes there, as an order of a real one does: a dish rung in, a course sent.)
Map<String, dynamic> longTable(String id, String at, {int guests = 4}) => {
  'order_id': id,
  'status': 'open',
  'fields': <String, dynamic>{
    'table': at,
    'guests': guests,
    'order_type': 'dine_in',
    'server': 'Amy',
    'server_id': 's1',
  },
  'lines': <String, dynamic>{
    for (final (n, (en, zh, qty, _, _)) in _eight.indexed)
      'L${n + 1}': <String, dynamic>{
        'item': en,
        'priced': {
          'names': {'en': en, 'zh': zh},
        },
        'qty': qty,
        'seat': 1 + (n + 1) % 4,
        'course': n < 2 ? '1' : '2',
        'status': 'active',
        'fired': n < 4,
      },
  },
  'fired': <String, dynamic>{'1': '2026-11-16T18:00:00'},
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
        'opened_ms': neverYet,
        'items': 8,
        // a table that only sat, one with a course held and one with every course at the kitchen
        'fired': n % 6 == 0 ? <String>[] : (n % 6 == 2 ? ['1'] : ['1', '2']),
        'held': n % 6 == 2 ? ['2'] : <String>[],
        'total': longTotal,
        'timer': {'stage': stages[n % 4], 'since_ms': neverYet},
      },
    ];
  }
  hub
    ..floor = {...floor, 'status': status}
    ..menu = longMenu()
    ..check = longCheck()
    ..clockNow = tonightAt(19)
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

/// The evening with the first table opened by a tap, as a table for six: the gratuity of a large party waits until
/// somebody has counted.
void _tappedOpen(Hub hub) {
  evening(hub);
  (hub.orders.first['fields'] as Map<String, dynamic>).addAll({'guests': 6, 'guests_guessed': 6});
  hub.check!['charge_table'] = [nobody.listed('waits')];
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
  Map<String, dynamic> priced(String id, String en, String zh, String total, {int qty = 1, List<String>? mods}) => {
    'line_id': id,
    'item': id,
    'name': en,
    'names': {'en': en, 'zh': zh},
    'qty': qty,
    'seat': 1,
    'total': total,
    'discount': '0.00',
    'modifiers': mods ?? <String>[],
    'tax_class': 'prepared_food',
  };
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
        priced('L1', longDish, longDishZh, '144.00', qty: 12),
        priced('L2', 'Tsingtao', '青岛啤酒', '6.50'),
        priced('L3', longDish, longDishZh, '144.00', qty: 12, mods: umbrellas),
        priced('L4', 'Tsingtao', '青岛啤酒', '6.50'),
        priced('L5', 'Coke', '可乐', '3.50'),
        priced('L6', 'Egg Roll', '蛋卷', '84.00', qty: 24),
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

Widget theOrders(Terminal t) => OrdersScreen(
  api: t.api,
  outbox: t.outbox,
  settings: t.settings,
  session: t.session,
  camera: NoCamera(),
  photos: t.photos,
);

Widget theCheck(Terminal t) => checkOf(t, 'o1');

/// The screen of the order with this [id], at nine in the evening; [listed] where it is opened from the list of checks,
/// which says what it has of it.
Widget checkOf(Terminal t, String id, {bool listed = false}) => OrderScreen(
  api: t.api,
  outbox: t.outbox,
  photos: t.photos,
  orderId: id,
  session: t.session,
  known: listed ? readOrder(t.hub.orders.firstWhere((order) => order['order_id'] == id)) : null,
  now: () => theNight().millisecondsSinceEpoch,
);

/// A button that opens [box] as the app opens a box, tapped by the sweep.
Widget opensBox(WidgetBuilder box) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => showDialog<void>(context: context, builder: box),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> openBox(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await rest(tester);
}

/// Taps the first of [what], where it shows: a row of Location that says much is taller than the smallest phone, and
/// its middle out of reach. Does nothing where there is none.
Future<void> tapFirst(WidgetTester tester, Finder what) async {
  if (what.evaluate().isEmpty) return;
  final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  final whole = tester.getRect(what.first), seen = whole.intersect(screen);
  await tester.tapAt((seen.isEmpty ? whole : seen).center);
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

const adminToken = 'tok-admin';

/// On a phone the check is behind its tab ([theCheckTab]); on a wide screen it stands beside the menu already.
Future<void> checkTab(WidgetTester tester) => tapFirst(tester, find.byType(Tab));

/// What came off the register on a busy evening, as a hub answers it: voids, dishes taken off before they were sent,
/// typed prices, comps and discounts, each with its totals.
Map<String, dynamic> cameOff() {
  Map<String, dynamic> sum(String key, String amount, int count) => {'key': key, 'amount': amount, 'count': count};
  return {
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
          'at_ms': tonightAt(12, n),
        },
    ],
    'void_total': '288.00',
    'void_count': 6,
    'voids_by_reason': [sum('Guest changed their mind', '144.00', 3), sum('Kitchen error', '144.00', 3)],
    'voids_by_staff': [sum('Amy', '240.00', 5), sum(longGuest, '48.00', 1)],
    'voids_by_approver': [sum('Mike', '288.00', 6)],
    'taken_off': [
      for (final (n, item, amount) in const [
        (0, longDish, '26.95'),
        (1, 'Spring roll', '10.00'),
        (2, 'Hot tea', '5.00'),
      ])
        {
          'order_id': 'o$n',
          'table': n.isEven ? '12' : null,
          'order_no': n.isOdd ? 41 : null,
          'customer_name': n.isOdd ? longGuest : null,
          'item': item,
          'qty': 1 + n,
          'amount': amount,
          'by': 'Amy',
          'rung_by': 'Ben',
          'at_ms': tonightAt(18, n),
          'on_check_ms': 47 * 60000,
        },
    ],
    'taken_off_total': '41.95',
    'taken_off_count': 3,
    'taken_off_by_staff': [sum('Amy', '41.95', 3)],
    'taken_off_by_check': [
      {'order_id': 'o0', 'table': '12', 'order_no': null, 'customer_name': null, 'amount': '31.95', 'count': 2},
      {'order_id': 'o1', 'table': null, 'order_no': 41, 'customer_name': longGuest, 'amount': '10.00', 'count': 1},
    ],
    'typed': [
      {
        'order_id': 'o3',
        'table': '7',
        'order_no': null,
        'item': 'Salt and pepper lobster, for the whole table',
        'menu_name': 'Open Food',
        'named': true,
        'qty': 2,
        'unit_price': '68.00',
        'amount': '136.00',
        'voided': false,
        'by': 'Amy',
        'at_ms': tonightAt(19),
      },
    ],
    'typed_total': '136.00',
    'typed_count': 1,
    'typed_by_staff': [sum('Amy', '136.00', 1)],
    'discounts': [
      {'reason': 'comp', 'name': 'Manager comp', 'amount': '26.95', 'applied_by': 'Amy', 'table': '12'},
      {'reason': 'loyalty', 'name': 'Loyalty reward', 'amount': '5.00', 'applied_by': 'Amy', 'table': null},
    ],
    'discount_total': '31.95',
    'by_reason': [
      {'key': 'comp', 'amount': '26.95'},
      {'key': 'loyalty', 'amount': '5.00'},
    ],
    'by_staff': [
      {'key': 'Amy', 'amount': '31.95'},
    ],
    'by_approver': [
      {'key': 'Mike', 'amount': '26.95'},
      {'key': '', 'amount': '5.00'},
    ],
  };
}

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

// The pages that are empty until a restaurant puts something on them: each is drawn as one has it, and as it is
// before ([scenes]). They were drawn empty alone for a long time, and nothing of what they show was tried.
Widget _printers(Terminal t) => PrintersScreen(api: t.api, token: adminToken);

Widget _details(Terminal t) => RestaurantDetailsScreen(api: t.api, token: adminToken);

Widget _byHand(Terminal t) => PointsByHandScreen(
  api: t.api,
  token: adminToken,
  names: const {guests.linda: longGuest, '7815550144': 'Omar'},
  last: theNight(),
);

Widget _pricesAhead(Terminal t) => PricesAheadScreen(api: t.api, token: () => adminToken, now: ahead.now);

Widget _priceChanges(Terminal t) => PriceChangesScreen(api: t.api, token: adminToken, now: changed.now);

Widget _shiftNotes(Terminal t) => ShiftNotesScreen(api: t.api, device: 't1', token: adminToken, now: theNight);

Widget _log(Terminal t) => LogbookScreen(api: t.api, token: adminToken, device: 't1', now: theNight);

Widget _waste(Terminal t) => WasteScreen(api: t.api, staffId: 's3', token: adminToken, now: theNight);

final scenes = <Scene>[
  // what the floor works on all evening
  Scene('the floor', theOrders, fill: evening, service: true),
  Scene(
    'the list of checks',
    theOrders,
    fill: evening,
    service: true,
    then: (tester) => tapFirst(tester, find.byTooltip('List of checks')),
  ),
  Scene('a check', theCheck, fill: evening, service: true, then: checkTab),
  Scene('a check with all that can stand under its dishes', theCheck, fill: fullFoot, service: true, then: checkTab),
  Scene(
    'an order to go with all that can stand under its dishes',
    (t) => checkOf(t, 't2'),
    fill: (hub) => fullFoot(hub, toGo: true),
    service: true,
    then: checkTab,
  ),
  Scene('the menu', theCheck, fill: evening, service: true),
  Scene('a check whose guests nobody counted', theCheck, fill: _tappedOpen, service: true, then: checkTab),
  Scene('a check read in Chinese', theCheck, fill: evening, service: true, chinese: true, then: checkTab),
  Scene('the menu read in Chinese', theCheck, fill: evening, service: true, chinese: true),
  Scene(
    'the same round of drinks again',
    theCheck,
    fill: drinking,
    service: true,
    shows: 'Tap again for one more.',
    then: (tester) async {
      await tapFirst(tester, find.byTooltip('Fire'));
      await tapFirst(tester, find.byKey(const ValueKey('round-again')));
    },
  ),
  Scene(
    'pay',
    (t) => opensBox((_) => const PayDialog(due: longTotal, channel: 'counter')),
    service: true,
    then: openBox,
  ),
  Scene(
    'pay at pickup, a delivery',
    (t) => opensBox((_) => const PayDialog(due: '1250.35', channel: 'phone', payAtPickup: true, delivery: true)),
    service: true,
    then: openBox,
  ),
  Scene('how a check was paid, as it closes', (t) => opensBox((_) => _closing), service: true, then: openBox),
  Scene(
    'a check nobody paid',
    (t) => opensBox((_) => _closing),
    service: true,
    then: (tester) async {
      await openBox(tester);
      await tapFirst(tester, find.text('Not paid'));
      await tapFirst(tester, find.text('Left without paying'));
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
    then: (tester) => tapFirst(tester, find.textContaining('Maximiliana')),
  ),
  Scene(
    'a party of the waitlist just texted that its table is ready',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven),
    fill: (hub) {
      waiting(hub);
      hub.parties!.removeWhere((party) => party['id'] != 'p8');
    },
    service: true,
    then: (tester) => tapFirst(tester, find.byKey(const ValueKey('party-text:p8'))),
  ),
  Scene(
    'a party added to the waitlist',
    (t) => opensBox((_) => PartyDialog(api: t.api, staffId: 's4', list: const Waitlist(), nowMs: () => wait.seven)),
    fill: waiting,
    service: true,
    then: openBox,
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
      now: theNight,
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
    // (as an order opens it, which knows its customer's name)
    (t) => TextsScreen(
      api: t.api,
      staffId: 's1',
      device: 't1',
      open: texts.pat,
      openName: longGuest,
      nowMs: () => t.hub.clockNow,
    ),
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
    'the screen of the takeout station, where the kitchen marks an order Ready',
    (t) => KitchenScreen(
      api: t.api,
      outbox: t.outbox,
      stations: const ['takeout'],
      now: () => kitchen.six,
      onStaff: () {},
    ),
    fill: (hub) => hub
      ..stations = {...kitchen.names}
      ..kitchenMinutes = {...hub.kitchenMinutes, 'marks_ready': true}
      ..kitchen = ready.bags(),
    service: true,
    shows: 'Done · Ready',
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
    (t) => opensBox((_) => EightySixBoard(api: t.api)),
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
    then: openBox,
  ),
  Scene(
    'the 86 box of a choice that stands in three groups',
    (t) => opensBox((_) => EightySixDialog.choice(api: t.api, places: _rice)),
    service: true,
    then: openBox,
    shows: 'Everywhere',
  ),
  Scene(
    'the 86 box of a dish of two sizes, with a number that is none',
    (t) => opensBox((_) => EightySixDialog(api: t.api, entry: _twoSizes)),
    service: true,
    then: (tester) async {
      await openBox(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('left:L:half')));
      await tester.enterText(find.byKey(const ValueKey('left:L:half')), '0');
      await rest(tester); // (the box moves to where the line that is typed in is seen, and takes no tap while it does)
      await tester.ensureVisible(find.byKey(const ValueKey('left-set:L:half')));
      await tapFirst(tester, find.byKey(const ValueKey('left-set:L:half')));
    },
    shows: 'Type how many are left, from 1 to 999.',
  ),
  Scene(
    'a dish whose brown rice ran out after it was picked',
    (t) => opensBox(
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
    then: openBox,
    shows: 'Brown rice is sold out',
  ),
  Scene(
    'why a dish is voided',
    (t) => opensBox(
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
    then: openBox,
  ),
  Scene(
    'a table booked',
    (t) => opensBox(
      (_) => BookingDialog(
        api: t.api,
        staffId: 's4',
        book: const Book(today: '2026-11-16'),
        name: longGuest,
      ),
    ),
    fill: booked,
    service: true,
    then: openBox,
  ),
  Scene('tax exempt', (t) => opensBox((_) => const TaxExemptDialog()), service: true, then: openBox),
  Scene(
    'Display & theme',
    (t) => opensBox((_) => DisplayDialog(session: t.session, settings: t.settings)),
    then: openBox,
  ),
  Scene(
    'the time clock',
    (t) => TimeClockScreen(api: t.api, token: adminToken, device: 't1', now: () => DateTime(2026, 11, 16, 20)),
    fill: (hub) => hub
      ..timeClock = clock.clockOn()
      ..clockNow = tonightAt(20)
      ..shifts.addAll([
        clock.shift('a1', 's1', 'Amy', 'server', tonightAt(11), outMs: tonightAt(15, 30)),
        clock.shift('a2', 's2', longGuest, 'bartender', tonightAt(16)),
        clock.shift('a3', 's4', 'Holly', 'host', tonightAt(16, 30), breaks: [(tonightAt(18), tonightAt(18, 20))]),
      ]),
  ),

  // settings
  Scene(
    'Settings',
    (t) => SettingsScreen(settings: t.settings, api: t.api),
    fill: everything,
  ),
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
    fill: everything,
    then: (tester) async {
      await tester.enterText(find.byKey(addressBox), 'http://hub:8000\nhttp://192.168.1.10:8OOO');
      await rest(tester);
    },
  ),
  Scene(
    'Location',
    (t) => LocationSettingsScreen(api: t.api, token: adminToken, device: 't1'),
    fill: everything,
  ),
  Scene('Printers', _printers, fill: tickets.restaurant),
  Scene('Ticket and bill layouts', (t) => PrintLayoutsScreen(api: t.api, token: adminToken)),
  Scene(
    'Restaurant details',
    _details,
    fill: (hub) => hub.restaurant = {...hub.restaurant!, ...details.sky, 'saved': true},
  ),
  Scene(
    'the floor editor',
    (t) => FloorEditorScreen(api: t.api, token: adminToken),
    // a table with a check and one that is held wear a lock
    fill: (hub) => hub
      ..floorBusy = ['A7', 'A9']
      ..floorBooked = ['A8'],
  ),
  Scene(
    'the menu editor',
    (t) => MenuEditorScreen(api: t.api, settings: t.settings, token: adminToken),
    fill: (hub) => hub.adminMenu = optionsCatalog(),
  ),
  Scene(
    'food cost by category',
    (t) => FoodCostCategoriesScreen(api: t.api, token: adminToken, aim: const FoodCostAim()),
    fill: (hub) => hub.adminMenu = optionsCatalog(),
  ),
  Scene('points by hand on an older hub', (t) => PointsByHandScreen(api: t.api, token: adminToken)),
  Scene(
    'points by hand',
    _byHand,
    fill: (hub) => hub.handChanges = [
      Hub.handChange('hand-00000001', guests.linda, 50, 'Sorry for a problem', atMs: tonightAt(18, 5)),
      Hub.handChange('hand-00000002', '7815550144', -1250, 'Rung on the wrong number', atMs: tonightAt(18, 40)),
      Hub.handChange('hand-00000003', '7815550199', 5, 'Thank you', by: 'Olive', atMs: tonightAt(20, 12)),
    ],
  ),
  Scene('prices ahead', _pricesAhead, fill: (hub) => hub.pricesAhead = [ahead.nextWeek(), ahead.newYear()]),
  Scene(
    'price changes',
    _priceChanges,
    fill: (hub) => hub.priceChanges = [changed.raise(), changed.yesterdays(), changed.earlier()],
  ),

  // reports
  Scene('the list of reports', (t) => ReportsHubScreen(api: t.api, token: adminToken, by: 'Mike', device: 't1')),
  Scene(
    'Today',
    (t) => TodayScreen(api: t.api, token: adminToken, by: 'Mike', device: 't1'),
    fill: (hub) => hub.today = today.busy(),
  ),
  Scene(
    'Sales',
    (t) => SalesScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.sales = {sales.theWeek: sales.week(), '': sales.today()},
  ),
  Scene(
    'Dishes sold',
    (t) => DishesScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.dishes = {sold.theWeek: sold.week(), '': sold.today()},
  ),
  Scene(
    'Kitchen times',
    (t) => KitchenTimesScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.kitchenTimes = {times.theWeek: times.week(), '': times.today()},
  ),
  Scene(
    'Suggestions',
    (t) => SuggestionsScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.suggestions = {suggest.theWeek: suggest.week(), '': suggest.today()},
  ),
  Scene(
    'Guests',
    (t) => GuestsScreen(api: t.api, token: adminToken),
    fill: (hub) => hub
      ..guests = guests.year()
      ..guestDetails = {guests.linda: guests.lindaClosely()},
  ),
  Scene(
    'Who paid',
    (t) => WhoPaidScreen(api: t.api, token: adminToken),
    fill: (hub) => hub
      ..guests = guests.year()
      ..paidChecks = paid.noted(),
  ),
  Scene(
    'the day report',
    (t) => DayReportScreen(api: t.api, token: adminToken, device: 't1', now: theNight),
    fill: (hub) => hub.days = {'': day.evening()},
  ),
  Scene(
    'voids and comps',
    (t) => AdjustmentsScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.report = cameOff(),
  ),
  Scene(
    "a check's history",
    (t) => CheckHistoryScreen(api: t.api, token: adminToken, orderId: 'o1'),
    fill: (hub) => hub.histories = {'o1': history.dinner()},
  ),
  Scene(
    'Contests',
    (t) => ContestsScreen(
      api: t.api,
      device: 't1',
      token: adminToken,
      edits: true,
      now: () => DateTime(2026, 11, 16, 16, 2),
    ),
    fill: contests.maiTais,
  ),
  Scene(
    'notes for the shift',
    _shiftNotes,
    fill: (hub) => hub.shiftNotes = [
      notes.note('n2', 'Out tonight: lobster. Push the duck, we have twelve.', seenBy: ['s3', 's1']),
      notes.note(
        'n1',
        'The back door sticks: lift it as you push.\nThe key for the liquor cage hangs in the office now.',
        stays: true,
        editedMs: tonightAt(16),
      ),
    ],
  ),
  Scene(
    "the manager's log",
    _log,
    fill: (hub) => hub.logbook = [
      notes.entry(
        'e6',
        'guests',
        '$longGuest left her umbrella at table 12 and comes for it on Saturday.',
        tonightAt(20, 30),
        '2026-11-16',
        struckMs: tonightAt(20, 45),
        struckBy: 'Mike',
      ),
      ...notes.fiveEntries(),
    ],
  ),
  Scene('the waste log', _waste, fill: waste.night),
  Scene(
    'the print log',
    (t) => PrintLogScreen(api: t.api, token: adminToken, now: theNight),
    fill: prints.evening,
  ),
  Scene(
    'orders ahead',
    (t) => OrdersAheadScreen(api: t.api, onOpen: (_) async {}),
    fill: (hub) => hub.ahead = catering.week(),
  ),
  Scene(
    'a prep list',
    (t) => PrepListScreen(api: t.api, day: '2026-11-21', heading: 'Sat, Nov 21'),
    fill: (hub) => hub.prep = {'2026-11-21': prep.saturday()},
  ),
  Scene(
    'the runs',
    (t) => RunsScreen(api: t.api, session: t.session),
    fill: (hub) => hub.runs = {runs.monday: runs.evening()},
  ),
  Scene(
    'online orders',
    (t) => OnlineOrdersScreen(api: t.api),
    fill: (hub) {
      final at = DateTime(2026, 11, 21, 18, 20).millisecondsSinceEpoch;
      hub.online = Hub.onlineStatus(
        came: 14,
        byPush: 14,
        placed: 9,
        booked: 3,
        failed: 1,
        unread: 1,
        waiting: 1,
        look: [
          Hub.onlineLook('7781', atMs: at, said: 'it could not be put on the POS (KeyError)'),
          Hub.onlineLook(
            '7790',
            atMs: at,
            state: 'placed',
            orderId: 'o1',
            said: 'the website charged \$1.00 more than the POS: it is a row on the check',
          ),
          Hub.onlineLook(
            'unread-1',
            atMs: at,
            kind: 'unreadable',
            said: "GloriaFood sent something that is no list of orders: its orders are in GloriaFood's app",
            isNew: false,
          ),
        ],
      );
    },
  ),

  // a restaurant with something in every list (all_set.dart)
  ...allSetScenes,
  ...menuScenes,

  // and on the day nobody has put anything on them yet
  const Scene('Printers, none yet', _printers),
  const Scene('Restaurant details, none typed yet', _details),
  Scene('points by hand, none yet', _byHand, fill: (hub) => hub.handChanges = []),
  const Scene('prices ahead, none yet', _pricesAhead),
  const Scene('price changes, none yet', _priceChanges),
  const Scene('notes for the shift, none yet', _shiftNotes),
  const Scene("the manager's log, nothing in it yet", _log),
  const Scene('the waste log, nothing in it yet', _waste),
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

/// What words have and a sign has not.
final _aLetter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// What is out of place in the boxes that are open, and no fault to Flutter (docs/one-look.md, "A box has one
/// shape"): what is under a title begins further out than the title, the buttons stand right under the last
/// row, the label of the first field is cut by the edge of what scrolls, a row from edge to edge begins elsewhere
/// than the title. And in a box or on a page, a field that touches the one over it, or whose name stands right under
/// words.
List<String> outOfPlace(WidgetTester tester) {
  Rect at(Element e) {
    final box = e.renderObject! as RenderBox;
    return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  }

  // as much of it as is seen: what scrolls cuts it off at its edge
  Rect seen(Element e) {
    var rect = at(e);
    RenderObject child = e.renderObject!;
    for (var up = child.parent; up != null; child = up, up = up.parent) {
      final cut = up.describeApproximatePaintClip(child);
      if (cut != null) rect = rect.intersect(MatrixUtils.transformRect(up.getTransformTo(null), cut));
    }
    return rect;
  }

  Iterable<Element> under(Widget part, Type kind) =>
      find.descendant(of: find.byWidget(part), matching: find.byType(kind), matchRoot: true).evaluate();

  final wrong = <String>[];
  // A field stands off the one over it: its name lies on its own upper edge, and would lie on the other too. (One of
  // a column of prices has no name, and may stand closer.)
  // (Of those a finger reaches, and that are seen whole: one behind a box, or going on under the edge of what
  // scrolls, lies under nothing. Gaps are rounded: a 12 of large type can add up to 11.999.)
  final boxes = find.byType(AlertDialog);
  final fields = [
    for (final field in find.byType(InputDecorator).hitTestable().evaluate())
      if (at(field) case final rect when (seen(field).height - rect.height).abs() < 1)
        (rect, named: (field.widget as InputDecorator).decoration.labelText != null),
  ];
  for (final (field, :named) in fields) {
    for (final (over, named: _) in fields) {
      final beside = field.left < over.right && over.left < field.right;
      final gap = (field.top - over.bottom).round();
      if (!beside || field.top <= over.top || gap >= (named ? 8 : 4)) continue;
      wrong.add('a field stands $gap under the one over it');
    }
  }
  // And one with a name stands further off words, the help under the field over it too: right under them its name,
  // which lies on its edge, is read as their last line.
  final words = [
    for (final text in find.byType(RichText).evaluate())
      if ((text.widget as RichText).text.toPlainText() case final said when said.contains(_aLetter))
        if (seen(text) case final rect when rect.width > 0 && rect.height > 0) (rect, said, text.renderObject),
  ];
  for (final (field, named: _) in fields.where((it) => it.named)) {
    for (final (over, said, drawn) in words) {
      final gap = (field.top - over.bottom).round(); // (its own name lies half over its edge)
      if (gap < 0 || gap >= 12 || field.left >= over.right || over.left >= field.right) continue;
      final both = field.intersect(Rect.fromLTRB(over.left, field.top, over.right, field.bottom));
      final there = Offset(both.center.dx, over.center.dy); // (what of them is behind a box is over nothing)
      if (!tester.hitTestOnBinding(there).path.any((it) => it.target == drawn)) continue;
      wrong.add('a field stands $gap under the words "$said"');
    }
  }
  // A sheet has one width, however short its words are (docs/one-look.md, "A sheet from the foot").
  for (final sheet in find.byType(BottomSheet).evaluate()) {
    final paper = at(under(sheet.widget, Material).first), most = (sheet.widget as BottomSheet).constraints?.maxWidth;
    final wide = math.min(tester.view.physicalSize.width / tester.view.devicePixelRatio, most ?? 640);
    if (paper.width < wide - 1) wrong.add('a sheet ${paper.width.round()} wide where another is ${wide.round()}');
  }
  for (final dialog in tester.widgetList<AlertDialog>(boxes)) {
    final (title, content) = (dialog.title, dialog.content);
    if (content == null) continue;
    final rows = [
      for (final kind in [RichText, InputDecorator])
        for (final row in under(content, kind))
          if (seen(row) case final rect when rect.width > 0 && rect.height > 0) rect,
    ];
    if (rows.isEmpty) continue;
    if (title != null && under(title, RichText).isNotEmpty) {
      final left = at(under(title, RichText).first).left;
      final outer = rows.map((row) => row.left).reduce(math.min);
      if (outer < left - 1) wrong.add('begins ${(left - outer).round()} further out than its title');
    }
    final buttons = [
      for (final button in dialog.actions ?? const <Widget>[])
        for (final drawn in under(button, Material).take(1)) at(drawn).top,
    ];
    // (rows that go on under the edge of what scrolls reach right to the buttons)
    final goesOn = tester
        .stateList<ScrollableState>(find.descendant(of: find.byWidget(dialog), matching: find.byType(Scrollable)))
        .any((list) => list.position.axis == Axis.vertical && list.position.extentAfter > 0);
    if (buttons.isNotEmpty && !goesOn) {
      final gap = buttons.reduce(math.min) - rows.map((row) => row.bottom).reduce(math.max);
      // (a phone on its side has next to nothing to give: `boxInside`)
      final least = tester.view.physicalSize.height / tester.view.devicePixelRatio < 500 ? 3 : 8;
      if (gap < least) wrong.add('its buttons stand ${gap.round()} under the last row');
    }
    for (final label in under(content, InputDecorator)) {
      final words = (label.widget as InputDecorator).decoration.labelText;
      final above = Scrollable.maybeOf(label)?.position;
      if (words == null || (above != null && above.pixels > above.minScrollExtent)) continue;
      for (final text in find.descendant(of: find.byWidget(label.widget), matching: find.text(words)).evaluate()) {
        final cut = seen(text).top - at(text).top;
        if (cut > 1 && seen(text).height > 0) wrong.add('the label "$words" is cut at its top');
      }
    }
  }
  // A row that goes from edge to edge of a box, to light up whole, begins where the title does, however large the
  // letters are (`boxSide`).
  for (final box in [...boxes.evaluate(), ...find.byType(SimpleDialog).evaluate()]) {
    final title = switch (box.widget) {
      AlertDialog(:final title) || SimpleDialog(:final title) => title,
      _ => null,
    };
    if (title == null || under(title, RichText).isEmpty) continue;
    final left = at(under(title, RichText).first).left, wide = at(under(box.widget, Material).first).width;
    for (final kind in [ListTile, SimpleDialogOption]) {
      for (final row in under(box.widget, kind).where((it) => at(it).width > wide - 1)) {
        final off = (at(under(row.widget, RichText).first).left - left).round(); // (a sign is drawn as a letter)
        final where = off < 0 ? 'out' : 'in';
        if (off.abs() > 1) wrong.add('a row begins ${off.abs()} further $where than the title of its box');
      }
    }
  }
  // In a box or a sheet blue words are pressed ("Add a price", "Cancel"): a heading there is black. (The label of a
  // field that is typed in is blue as well, and so may a sum be.)
  for (final box in [...boxes.evaluate(), ...find.byType(BottomSheet).evaluate()]) {
    final blue = Theme.of(box).colorScheme.primary;
    for (final words in find.descendant(of: find.byWidget(box.widget), matching: find.byType(RichText)).evaluate()) {
      final text = (words.widget as RichText).text;
      if (text.style?.color != blue || !text.toPlainText().contains(RegExp('[A-Za-z]'))) continue;
      var pressed = false;
      words.visitAncestorElements((up) {
        pressed = up.widget is InkResponse || up.widget is GestureDetector || up.widget is InputDecorator;
        return !pressed && up != box;
      });
      if (!pressed) wrong.add('blue words that nobody can press: "${text.toPlainText()}"');
    }
  }
  return wrong;
}

/// The sums on the screen that somebody would have to count the digits of: a thousand and more written without
/// its comma ("1250.35"). The app writes a sum with `grouped` and `dollars` (`lib/money.dart`). (Nothing but zeros
/// is no sum: it is drawn by nobody, and keeps the room for the longest one there can be.)
List<String> handWritten(WidgetTester tester) => {
  for (final words in tester.allRenderObjects.whereType<RenderParagraph>())
    for (final sum in RegExp(r'(?<![\d.])\d{4,}\.\d\d(?!\d)').allMatches(words.text.toPlainText()))
      if (sum[0]!.contains(RegExp('[1-9]'))) 'a sum without its comma: ${sum[0]}',
}.toList();

/// Opens [scene] in [theme] at [look], and gives back what Flutter reported while it was drawn, what is
/// [outOfPlace] in its box, what is [handWritten] on it and which gray button hands its tap on
/// ([grayOnWhatIsTapped]), each as one line. [drawn] is called while the scene stands, for a picture.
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
        // Over another page, and pushed as the app pushes one: its bar has the arrow back, which takes room.
        onGenerateRoute: (_) => null,
        onGenerateInitialRoutes: (_) => [
          PosPageRoute<void>(builder: (_) => const SizedBox()),
          PosPageRoute<void>(builder: (_) => scene.screen(t)),
        ],
      ),
    );
    await rest(tester);
    await scene.then?.call(tester);
    if (scene.shows case final words? when find.textContaining(words).evaluate().isEmpty) {
      reported.add('does not show "$words"');
    }
    reported
      ..addAll(outOfPlace(tester))
      ..addAll(handWritten(tester))
      ..addAll(grayOnWhatIsTapped(tester));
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
