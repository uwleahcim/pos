/// A restaurant that has EVERYTHING set up, and an evening on which everything happened: what stands on
/// Location, on this device's Settings, on Today and in the lists of who left when there is something in each
/// of them (docs/one-look.md: a page that stays empty until somebody fills it is drawn filled and empty).
/// [everything] answers every setting and leaves most of the lists at none; [allSet] puts something in each.
library;

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/frames.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/kitchen_bell.dart';
import 'package:pos_app/mishaps.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/push.dart';
import 'package:pos_app/screens/day_report_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/screens/waitlist_screen.dart';

import 'contests_test.dart' show maiTais;
import 'day_report_test.dart' as day show evening, ms, openCheck;
import 'every_look.dart';
import 'face_enroll_test.dart' show FrameCamera, person;
import 'finding_hubs_test.dart' show HandFinder, hub1;
import 'guest_display_test.dart' show ownKept, rulesKept;
import 'hub.dart';
import 'kitchen_bell_test.dart' show FakeChime;
import 'location_search_test.dart' show everything;
import 'phone_test.dart' as calling show FakeStack, active;
import 'reservations_test.dart' as book show five;
import 'restaurant_details_test.dart' as details show sky;
import 'screen_light_test.dart' show FakeLight, android;
import 'today_better_or_worse_test.dart' show going;
import 'today_test.dart' as today show tonight;
import 'waitlist_test.dart' as wait show minute, seven;

/// Points with all that can be set of them: what is given for them, a first visit and a coming back that earn
/// more, slow days (one with a name of its own), a single day and one of every year.
Map<String, dynamic> get everyPoint => {
  ...Hub.pointsSpent,
  'on_bill': true,
  'ask_number': true,
  'rewards': [Hub.reward('EGGROLL', 60), Hub.reward('GTC', 90, variant: 'GTC:quart')],
  'rewards_on_bill': true,
  'first_visit': 50,
  'back': 75,
  'slow': [
    {
      'days': [0],
      'times': '2',
    },
    {
      'days': [0, 1, 2, 3],
      'times': '2',
      'from': '16:00',
      'until': '18:00',
      'name': 'Early bird',
    },
  ],
  'slow_on_bill': true,
  'dates': [
    {'date': '2026-12-24', 'times': '2', 'name': 'Christmas Eve'},
  ],
  'yearly': [
    {'month': 11, 'day': 20, 'times': '2', 'name': 'Our birthday'},
  ],
};

/// The screens this hub let in: this one, one with a long name, and one whose key was taken back.
List<Map<String, dynamic>> screensLetIn() => [
  Hub.onScreens('s1', 't1', seenMs: tonightAt(20, 58)),
  Hub.onScreens('s2', 'Host-stand-iPad-by-the-door', by: longGuest, seenMs: tonightAt(20, 41)),
  Hub.onScreens('s3', 'mac2', revokedMs: tonightAt(9, 12), revokedBy: 'Mike', seenMs: tonightAt(9)),
];

/// The screens that print no ticket at a station of their own, as Location's row and its box say them.
const twoSkip = {
  'screens': [
    {
      'device': 'bar1',
      'stations': ['bar'],
    },
    {
      'device': 'Host-stand-iPad-by-the-door',
      'stations': ['takeout', 'wok1'],
    },
  ],
};

/// [everything], and something in every list that a restaurant fills by itself.
void allSet(Hub hub) {
  everything(hub);
  maiTais(hub);
  final answered = tonightAt(20, 59);
  hub
    ..clockNow = tonightAt(21)
    ..board = [
      {'target_id': 'LONG:quart', 'name': longDish, 'status': 'sold_out', 'by': 'Amy'},
      {'target_id': 'EGGROLL:regular', 'name': 'Egg roll', 'status': 'available', 'by': null, 'left': 3, 'total': 12},
    ]
    ..quotes = {
      ...hub.quotes,
      'rush': {'minutes': 20, 'until': DateTime(2099, 11, 16, 22, 45).millisecondsSinceEpoch, 'by': 'Mike'},
    }
    ..online = Hub.onlineStatus(
      answeredMs: answered,
      pushedMs: answered,
      came: 24,
      byPush: 22,
      placed: 19,
      booked: 3,
      failed: 1,
      waiting: 1,
      look: [
        Hub.onlineLook('7781', atMs: answered, said: 'it could not be put on the POS (KeyError)', store: 'China Sky'),
      ],
      accounts: [
        Hub.onlineAccount('main', name: 'China Sky', answeredMs: answered, came: 21),
        Hub.onlineAccount('lunch', name: 'China Sky lunch specials', answeredMs: answered, came: 3),
      ],
    )
    ..onlineAccounts = [
      {'id': 'lunch', 'name': 'China Sky lunch specials', 'test': false},
    ]
    ..screensKept = screensLetIn()
    ..enrolledOnly = true
    ..servesTls = true
    ..powers = {
      ...hub.powers!,
      'void': ['bartender', 'server'],
      'take_tables': <String>[],
    }
    ..foodCost = {
      'aim_percent': 30,
      'categories': {'drinks': 22, 'apps': 28},
      'dishes': {'GTC': 35},
    }
    ..restaurant = {...hub.restaurant!, ...details.sky, 'saved': true}
    ..bill = {
      ...hub.bill!,
      'printer': 'p1',
      'printers': [
        ...hub.bill!['printers'] as List,
        {'id': 'p9', 'name': 'Counter printer by the front door'},
      ],
      'header': ['China Sky', '12 Main Street, Winchester', '(781) 555-0100'],
      'footer': ['Thank you!', 'Gift cards at the counter'],
    }
    ..ticketSkips = twoSkip
    ..guestDisplayRules = rulesKept(
      tips: true,
      tap: true,
      noTip: true,
      devices: {
        'bar ipad': ownKept(tips: true, percents: [10, 15, 20]),
      },
    )
    ..guestDisplaysSeen = [
      {'device': 'Counter iPad', 'of': 'mac1', 'seen_ms': answered, 'own': false},
      {'device': 'Bar iPad', 'of': 'mac2', 'seen_ms': answered, 'own': true},
    ]
    ..deskPhones = {
      'links': [
        {'extension': '200', 'device': 't1'},
        {'extension': '201', 'device': 'Host-stand-iPad-by-the-door'},
      ],
    }
    ..extensions = [
      {'extension': '200', 'online': true},
      {'extension': '201', 'online': false},
    ]
    ..extensionsConnected = true
    ..devices = ['bar1', 'mac1', 't1', 'Host-stand-iPad-by-the-door']
    ..pbxStatus = {'configured': true, 'connected': true, 'host': 'pbx', 'answers': 31, 'pops': 28, 'links': 2}
    ..hubKeys = {
      ...hub.hubKeys!,
      for (final name in hub.hubKeys!.keys)
        if (name != 'texts') name: Hub.hubKey(name, ending: '4f2a'),
    }
    ..shipday = Hub.shipdayStands(eta: 'text')
    ..points = everyPoint
    ..faceStatus = {...hub.faceStatus, 'enrolled': 2}
    ..staffList = [
      {
        ...person('s1', 'Amy', 'server', samples: 5),
        'tag': {'enrolled': true, 'ends': '4f2a', 'updated_at': 1762000000.0},
      },
      person('s2', longGuest, 'bartender', samples: 5),
      person('s3', 'Mike', 'manager', stale: 5),
      person('s4', 'Holly', 'host'),
    ];
}

/// An evening with thousands of dollars in it and one of everything the day's report can say: hours worked,
/// typed prices, dishes that came off, what was added to checks, and money that belongs to other days.
Map<String, dynamic> bigDay() => {
  ...day.evening(),
  'checks': 142,
  'guests': 318,
  'sales': {
    'gross': '12460.85',
    'discounts': '184.20',
    'net': '12276.65',
    'charges': '86.50',
    'gratuity': '412.38',
    'tax': '865.42',
    'total': '13640.95',
  },
  'menus': [
    {'menu': 'dinner', 'name': 'Dinner', 'count': 612, 'amount': '10214.35'},
    {'menu': 'lunch', 'name': 'Lunch', 'count': 98, 'amount': '1486.50'},
    {'menu': 'bar', 'name': 'Bar', 'count': 74, 'amount': '760.00'},
  ],
  'categories': [
    {'menu': 'dinner', 'code': 'chefs', 'name': "Chef's specialties", 'count': 231, 'amount': '5820.10'},
    {'menu': 'dinner', 'code': 'sides', 'name': 'Appetizers', 'count': 264, 'amount': '2610.25'},
    {'menu': 'dinner', 'code': 'rolls', 'name': 'Sushi rolls', 'count': 117, 'amount': '1784.00'},
    {'menu': 'lunch', 'code': 'plates', 'name': 'Combination Plates', 'count': 98, 'amount': '1486.50'},
    {'menu': 'bar', 'code': 'beer', 'name': 'Beer', 'count': 74, 'amount': '760.00'},
  ],
  'kinds': [
    {'kind': 'dine_in', 'guests': 318, 'count': 71, 'amount': '8110.40'},
    {'kind': 'takeout', 'guests': 0, 'count': 52, 'amount': '3046.25'},
    {'kind': 'delivery', 'guests': 0, 'count': 19, 'amount': '1304.20'},
  ],
  'staff': [
    {'name': 'Amy', 'staff_id': 's1', 'count': 388, 'amount': '7020.35'},
    {'name': longGuest, 'staff_id': 's2', 'count': 396, 'amount': '5440.50'},
  ],
  'hours': [
    {'hour': 16, 'count': 41, 'amount': '612.40'},
    {'hour': 17, 'count': 118, 'amount': '1905.95'},
    {'hour': 18, 'count': 236, 'amount': '3866.50'},
    {'hour': 19, 'count': 248, 'amount': '4016.95'},
    {'hour': 20, 'count': 141, 'amount': '2059.05'},
  ],
  'discounts': [
    {'name': 'Loyalty reward', 'count': 6, 'amount': '94.20'},
    {'name': 'Friends and family, every day of the week', 'count': 3, 'amount': '90.00'},
  ],
  'voids': {'count': 7, 'amount': '118.50'},
  'taken_off': {'count': 3, 'amount': '41.95'},
  'typed': {'count': 2, 'amount': '56.00'},
  'voided_checks': {'count': 1, 'amount': '32.95'},
  'later': {'count': 4, 'amount': '1236.27'},
  'money': {
    'taken': [
      {'method': 'cash', 'count': 31, 'amount': '2318.40'},
      {'method': 'card', 'count': 88, 'amount': '9842.10'},
      {'method': 'elsewhere', 'count': 22, 'amount': '1164.25'},
    ],
    'taken_total': '13324.75',
    'for_other_days': '48.15',
    'on_voided': '26.75',
    'paid_this_day': '13249.85',
    'paid_other_days': '120.00',
    'due': '275.10',
    'over': '4.00',
  },
  'open': [
    day.openCheck('o3', table: '5', server: 'Amy', due: '103.48', unsent: 1, openedMs: day.ms(20, 40)),
    day.openCheck(
      'o6',
      orderNo: 112,
      name: longGuest,
      server: 'Holly',
      due: '1154.56',
      unsent: 12,
      type: 'takeout',
      openedMs: day.ms(20, 5),
    ),
  ],
  'unpaid': [
    {...day.openCheck('o4', table: '7', due: '17.06', status: 'closed', openedMs: day.ms(20)), 'closed_with': null},
    {
      ...day.openCheck('o5', table: '9', due: '154.56', status: 'closed', openedMs: day.ms(19)),
      'closed_with': {'owed': '154.56', 'reason': 'Left without paying', 'by': 'Amy', 'approved_by': 'Mike'},
    },
  ],
  'unsent': 14,
  'clock': clocked,
};

/// Who worked that evening, as the time clock says it: two are still on it, and one shift was never ended.
final clocked = {
  'worked_ms': (108 * 60 + 15) * 60000,
  'people': 14,
  'unended': 1,
  'net_per_hour': '113.40',
  'on_now': [
    {'staff_id': 's1', 'name': 'Amy', 'role': 'server', 'state': 'in', 'in_ms': day.ms(16)},
    {'staff_id': 's2', 'name': longGuest, 'role': 'bartender', 'state': 'break', 'in_ms': day.ms(17)},
  ],
};

/// Today on that evening, with the food cost of the week before and the hours worked beside last week's.
Map<String, dynamic> bigNight() => {
  ...today.tonight(
    now: '12276.65',
    before: '10418.90',
    day: bigDay(),
    clock: clocked,
    clockBefore: {'worked_ms': 101 * 3600000, 'people': 13, 'unended': 0, 'net_per_hour': '103.15'},
  ),
  'per_check': '86.46',
  'hours': [
    {'hour': 16, 'now': '612.40', 'before': '540.25'},
    {'hour': 17, 'now': '1905.95', 'before': '1824.40'},
    {'hour': 18, 'now': '3866.50', 'before': '3010.00'},
    {'hour': 19, 'now': '4016.95', 'before': '3612.00'},
    {'hour': 20, 'now': '2059.05', 'before': '1954.95'},
  ],
  'open': {'count': 3, 'total': '1260.72', 'due': '1260.72'}, // yesterday's table 3 is among them
  'food_cost': going(count: 5),
};

/// [waiting], and three who wait no more: two were seated, one left.
void waitedAlready(Hub hub) {
  waiting(hub);
  final now = wait.seven;
  Map<String, dynamic> gone(String id, String name, int size, int came, Map<String, dynamic> how) => {
    ...Hub.waitParty(id, name, size, atMs: now - came * wait.minute, quoted: 20),
    ...how,
  };
  hub.parties!.addAll([
    gone('g1', longGuest, 4, 70, {
      'status': 'seated',
      'seated_ms': now - 52 * wait.minute,
      'table': 'D12',
      'table_label': 'Dining room C & D 12',
      'order_id': 'o1',
      'waited_minutes': 18,
      'ended_by': 'Holly',
    }),
    gone('g2', 'Rivera', 2, 55, {
      'status': 'seated',
      'seated_ms': now - 40 * wait.minute,
      'table': 'D3',
      'table_label': 'D3',
      'order_id': 'o2',
      'waited_minutes': 15,
      'ended_by': 'Holly',
    }),
    gone('g3', 'Nguyen', 6, 90, {
      'status': 'left',
      'left_ms': now - 30 * wait.minute,
      'left_why': 'gave_up',
      'waited_minutes': 60,
      'ended_by': 'Amy',
    }),
  ]);
}

/// [booked], and three of the day whose table is over with: one was seated, one cancelled, one never came.
void bookedAlready(Hub hub) {
  booked(hub);
  final now = book.five;
  Map<String, dynamic> over(String id, String name, int size, String time, Map<String, dynamic> how) => {
    ...Hub.booking(id, name, size, time: time, phone: '781 555 0133'),
    ...how,
  };
  hub.bookings!.addAll([
    over('e1', longGuest, 4, '16:15', {
      'status': 'seated',
      'seated_ms': now - 40 * 60000,
      'seated_table': 'D12',
      'seated_label': 'Dining room C & D 12',
      'order_id': 'o1',
      'ended_ms': now - 40 * 60000,
      'ended_by': 'Holly',
    }),
    over('e2', 'Rivera', 2, '16:30', {'status': 'cancelled', 'ended_ms': now - 90 * 60000, 'ended_by': 'Amy'}),
    over('e3', '', 6, '16:30', {'status': 'no_show', 'ended_ms': now - 5 * 60000, 'ended_by': 'Holly'}),
  ]);
}

/// This device's Settings with all that a device can have: a desk phone, calls that ring while the app is
/// closed, a camera, a bell, a light sensor, frames that were late and something that went wrong.
Widget _device(Terminal t) {
  unawaited(t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1', by: 'Mike', atMs: tonightAt(9)));
  final phone = PhoneClient(calling.FakeStack());
  unawaited(t.settings.savePhone(calling.active));
  unawaited(phone.apply(calling.active));
  return SettingsScreen(
    settings: t.settings,
    api: t.api,
    phone: phone,
    push: PushRegistrar(t.api, t.settings, platform: 'ios', clock: theNight),
    camera: FrameCamera(),
    bell: KitchenBell(FakeChime()),
    light: FakeLight(android),
    finder: HandFinder(const HubsFound(hubs: [hub1])),
    frames: FrameWatch(now: theNight)
      ..add([
        for (final ms in [9, 11, 58, 12, 24])
          FrameWatch.timing(
            build: Duration(milliseconds: ms),
            paint: const Duration(milliseconds: 4),
          ),
      ]),
    mishaps: Mishaps(now: theNight)
      ..record(StateError('No element'), null, where: 'drawing a screen')
      ..record(const FormatException('Unexpected end of input'), null, where: 'reading an answer of the hub'),
  );
}

final allSetScenes = <Scene>[
  Scene('Location, everything set up', (t) {
    unawaited(t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1'));
    return LocationSettingsScreen(api: t.api, token: adminToken, device: 't1', camera: FrameCamera());
  }, fill: allSet),
  Scene('Settings, everything on', _device, fill: allSet),
  Scene('the list of reports, something in each', (t) {
    unawaited(t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1'));
    return ReportsHubScreen(api: t.api, token: adminToken, by: 'Mike', device: 't1');
  }, fill: allSet),
  Scene(
    'Today, a full evening',
    (t) {
      unawaited(t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1'));
      return TodayScreen(api: t.api, token: adminToken, by: 'Mike', device: 't1');
    },
    fill: (hub) {
      allSet(hub);
      fewOlder(hub);
      hub.today = bigNight();
    },
  ),
  Scene(
    'the day report, a full evening',
    (t) => DayReportScreen(api: t.api, token: adminToken, device: 't1', now: theNight),
    fill: (hub) {
      fewOlder(hub);
      hub
        ..timeClock = {'enabled': true}
        ..days = {'': bigDay()};
    },
  ),
  Scene(
    'the waitlist, who was seated and who left',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven),
    fill: waitedAlready,
    service: true,
    then: (tester) => _unfold(tester, 'waitlist-earlier'),
  ),
  Scene(
    'the reservations, who came and who did not',
    (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => book.five),
    fill: bookedAlready,
    service: true,
    then: (tester) => _unfold(tester, 'book-earlier'),
  ),
  Scene(
    'a ticket with a box in its layout, the settings of the box open',
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    fill: boxedHead,
    then: (tester) => _openRow(tester, 'box:head'),
    shows: 'Outline style',
  ),
  Scene(
    'a ticket with a box in its layout, the settings of what stands in it open',
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    fill: boxedHead,
    then: (tester) => _openRow(tester, 'field:course'),
    shows: 'Move out of box',
  ),
];

/// Brings a row of the editor of the layouts to the top of its list, and opens it by a tap on its line.
Future<void> _openRow(WidgetTester tester, String id) async {
  final row = find.byKey(ValueKey('element:$id'));
  final list = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  while (row.evaluate().isEmpty && list.pixels < list.maxScrollExtent) {
    list.jumpTo(math.min(list.pixels + 200, list.maxScrollExtent)); // (only the rows near what shows are there)
    await tester.pump();
  }
  await Scrollable.ensureVisible(tester.element(row));
  await rest(tester);
  await tapFirst(tester, find.descendant(of: row, matching: find.byType(InkWell)));
}

/// The rows of the kitchen's ticket, as [change] makes them.
void rowsOfTheTicket(Hub hub, List<Map<String, dynamic>> Function(List<Map<String, dynamic>> rows) change) {
  final all = Hub.defaultPrintLayouts();
  hub.printLayouts = {
    ...all,
    'profiles': [
      for (final one in (all['profiles'] as List).cast<Map<String, dynamic>>())
        if (one['id'] == 'ticket-default')
          {...one, 'elements': change((one['elements'] as List).cast<Map<String, dynamic>>())}
        else
          one,
    ],
  };
}

/// The kitchen's ticket with a box round its head: the station, three things side by side, and two below each other.
void boxedHead(Hub hub) => rowsOfTheTicket(hub, (rows) {
  final inside = [
    for (final id in ['field:station_header', 'grid:ticket_meta', 'field:server', 'field:course'])
      rows.firstWhere((row) => row['id'] == id),
  ];
  return [
    {'id': 'box:head', 'kind': 'box', 'enabled': true, 'style': 'double', 'margin': 24, 'elements': inside},
    for (final row in rows)
      if (!inside.contains(row)) row,
  ];
});

/// Brings the row with that key into view, opens it, and brings what came out from under it.
Future<void> _unfold(WidgetTester tester, String row) async {
  final list = find.byWidgetPredicate((it) => it is Scrollable && it.axisDirection == AxisDirection.down).first;
  await tester.scrollUntilVisible(find.byKey(ValueKey(row)), 200, scrollable: list);
  await rest(tester);
  await tester.tap(find.byKey(ValueKey(row)));
  await rest(tester);
  // (set at its end, never dragged there: a list that a finger pulls past its end stretches, and moves as it is let go)
  final at = tester.state<ScrollableState>(list).position;
  while (at.pixels < at.maxScrollExtent) {
    at.jumpTo(at.maxScrollExtent);
    await tester.pump();
  }
  await rest(tester);
}
