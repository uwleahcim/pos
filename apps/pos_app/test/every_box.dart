import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart' show Order;
import 'package:pos_app/bag.dart';
import 'package:pos_app/calls.dart';
import 'package:pos_app/camera.dart' show NoCamera;
import 'package:pos_app/deliveries.dart';
import 'package:pos_app/faces.dart' show StaffEntry;
import 'package:pos_app/floor.dart';
import 'package:pos_app/hub_keys.dart' show HubKeys;
import 'package:pos_app/hub_tls.dart' show HubAuthority;
import 'package:pos_app/menu.dart' show ItemDetail, LineRequest, MenuEntry;
import 'package:pos_app/order_ops.dart' show payOp;
import 'package:pos_app/phone.dart' show PhoneClient;
import 'package:pos_app/points.dart' show SpendOffer;
import 'package:pos_app/prices_ahead.dart' show PriceToKeep;
import 'package:pos_app/pricing.dart';
import 'package:pos_app/roster.dart' show Roster;
import 'package:pos_app/screens/bag_labels_dialog.dart';
import 'package:pos_app/screens/bag_sheet.dart';
import 'package:pos_app/screens/booked_table_dialog.dart';
import 'package:pos_app/screens/calls_sheet.dart';
import 'package:pos_app/screens/change_box.dart' show showChange;
import 'package:pos_app/screens/check_history_screen.dart';
import 'package:pos_app/screens/comp_menu.dart';
import 'package:pos_app/screens/contests_screen.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/dish_finder.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/driver_picker.dart';
import 'package:pos_app/screens/face_enroll_dialog.dart';
import 'package:pos_app/screens/floor_editor.dart';
import 'package:pos_app/screens/floor_view.dart' show FloorView;
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/hub_keys_screen.dart' show HubKeysScreen, WayInDialog;
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/logbook_screen.dart';
import 'package:pos_app/screens/lot_comp_dialog.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/menu_panel.dart' show ChosenLine, DishChoicesSheet, EightySixDialog, ItemSheet;
import 'package:pos_app/screens/phone_bar.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/rush.dart' show RushSheet;
import 'package:pos_app/screens/seat_sheet.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/sheet.dart';
import 'package:pos_app/screens/shift_notes_dialog.dart';
import 'package:pos_app/screens/shift_notes_screen.dart';
import 'package:pos_app/screens/shipday_pickers.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/spend_points_dialog.dart';
import 'package:pos_app/screens/table_moves.dart';
import 'package:pos_app/screens/tag_enroll_dialog.dart';
import 'package:pos_app/screens/text_video.dart';
import 'package:pos_app/screens/texts_screen.dart';
import 'package:pos_app/screens/time_clock_screen.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/screens/waste_screen.dart';
import 'package:pos_app/shift_notes.dart';
import 'package:pos_app/shipday.dart' show ShipdayBoard;
import 'package:pos_app/takeout.dart' show PayChoice;

import 'all_set.dart' show allSet;
import 'bags_test.dart' as bags show linda, toGoLine;
import 'catering_test.dart' show platters;
import 'check_history_test.dart' as past show dinner, picture;
import 'close_check_test.dart' as closing show rules;
import 'comp_test.dart' as comps show rules;
import 'contests_test.dart' as contests show maiTais;
import 'counts_test.dart' as counts show dish, size;
import 'deliveries_shipday_test.dart' as both show manager, stands;
import 'demo_pins_test.dart' as guide show said;
import 'dish_aim_button_test.dart' as aims show kept;
import 'dish_apart_test.dart' as apart show apartWeek;
import 'dish_cost_button_test.dart' as costing show menu;
import 'dishes_report_test.dart' as sold show at, theWeek, today, week;
import 'drivers_test.dart' as drivers show bag, tom, wei;
import 'every_look.dart';
import 'face_enroll_test.dart' as faces show FrameCamera;
import 'food_cost_weeks_test.dart' as weeks show chickenSizes, chickenWeeks;
import 'golden_contract_test.dart' show rows;
import 'guest_details_test.dart' as kept show lindaReached, typedYear;
import 'guests_report_test.dart' as guests show linda, lindaClosely, year;
import 'hub.dart';
import 'location_search_test.dart' show everything;
import 'menu_history_test.dart' as history show noon, week;
import 'menu_hours_test.dart' as hours show lunchByTheDay;
import 'online_orders_test.dart' as web show website;
import 'option_cost_test.dart' show optionsCatalog;
import 'phone_test.dart' as calling show FakeStack, active;
import 'points_by_hand_test.dart' as hand show handRules;
import 'points_test.dart' as points show lindaWithPoints, yearOfPoints;
import 'price_changes_back_test.dart' as back show raised, weekBefore;
import 'prices_ahead_add_test.dart' as adding show beerWaits, forgotten;
import 'prices_ahead_again_test.dart' as again show again, halloween, ranRow, thanksgiving;
import 'prices_ahead_change_test.dart' as changing show newYear;
import 'prices_ahead_end_test.dart' as ending show weekBack;
import 'prices_ahead_last_day_test.dart' as lastly show eve;
import 'prices_ahead_start_test.dart' as starting show eveWaits;
import 'prices_ahead_test.dart' as ahead show newYear, nextWeek, now, typed;
import 'prices_page_test.dart' show costs, menusOfTheirOwn;
import 'printer_tickets_test.dart' as tickets show printers, stations;
import 'printers_screen_test.dart' show station;
import 'reservations_test.dart' as book show five;
import 'shift_notes_test.dart' as notes show fiveEntries, note;
import 'shipday_send_test.dart' as sending show checksOf, sending;
import 'shipday_test.dart' as shipday show evening;
import 'table_moves_test.dart' as moves show floorThatMoves, seated;
import 'table_servers_test.dart' show holly;
import 'tax_exempt_test.dart' as exempt show marked;
import 'text_files_test.dart' as files show carrying;
import 'text_office_test.dart' as office show excel, prices;
import 'texts_test.dart' as texts show dot, pat;
import 'texts_way_test.dart' as ways show texting;
import 'time_clock_test.dart' as clock show clockOn, shift;
import 'typed_dish_test.dart' show typedDetail, typedDish;
import 'voids_test.dart' as voids show rules;
import 'waitlist_test.dart' as wait show seven;
import 'waste_test.dart' as waste show night;
import 'who_paid_test.dart' as paid show lindaAtTables, noted;

part 'every_question.dart';

/// The boxes, sheets and pages that open from the screens of `every_look.dart` and that nobody had ever
/// drawn, each filled and opened the way a finger opens it wherever that is a tap or two.

Finder _key(String name) => find.byKey(ValueKey(name));

/// Brings the first of [what] up onto the screen; false where there is none. A page builds only the rows near
/// the screen, so it is scrolled down to one that is not there yet, and then from its top (what was just added may
/// stand over the button that adds), by less than what it shows at a time: a row in between would be passed over.
Future<bool> _bring(WidgetTester tester, Finder what) async {
  final page = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  if (what.evaluate().isEmpty && page.evaluate().isNotEmpty) {
    final at = tester.state<ScrollableState>(page.first).position;
    for (final fromTheTop in [false, true]) {
      if (fromTheTop && what.evaluate().isEmpty) {
        at.jumpTo(0);
        await tester.pump();
      }
      while (what.evaluate().isEmpty && at.pixels < at.maxScrollExtent) {
        at.jumpTo((at.pixels + at.viewportDimension * .8).clamp(0.0, at.maxScrollExtent));
        await tester.pump();
      }
    }
  }
  if (what.evaluate().isEmpty) return false;
  // (what a finger reaches already stays where it is: this would turn the tabs of a phone, too)
  if (what.first.hitTestable().evaluate().isEmpty) await tester.ensureVisible(what.first);
  await rest(tester);
  return true;
}

/// Taps the first of [what]; does nothing where there is none, which [Scene.shows] then tells.
Future<void> _tap(WidgetTester tester, Finder what) async {
  if (await _bring(tester, what)) await tapFirst(tester, what);
}

Future<void> _press(WidgetTester tester, String name) => _tap(tester, _key(name));

Future<void> _hold(WidgetTester tester, Finder what) async {
  if (!await _bring(tester, what)) return;
  await tester.longPress(what.first, warnIfMissed: false);
  await rest(tester);
}

/// Location settings, and what opens from its row [row].
Scene _location(
  String name,
  String row, {
  required String shows,
  void Function(Hub hub)? fill,
  Future<void> Function(WidgetTester)? then,
}) => Scene(
  name,
  (t) => LocationSettingsScreen(api: t.api, token: adminToken, device: 't1'),
  fill: (hub) {
    everything(hub);
    fill?.call(hub);
  },
  then: (tester) async {
    await _press(tester, row);
    await then?.call(tester);
  },
  shows: shows,
);

/// A restaurant that has everything set up. (These scenes' screen has no key, so its hub takes calls without one.)
void _full(Hub hub) {
  allSet(hub);
  hub.enrolledOnly = false;
}

/// The menu editor on a small menu, and what [then] taps in it.
Scene _editor(
  String name,
  Future<void> Function(WidgetTester tester) then, {
  required String shows,
  Map<String, dynamic> Function() menu = optionsCatalog,
  void Function(Hub hub)? also,
}) => Scene(
  name,
  (t) => MenuEditorScreen(api: t.api, settings: t.settings, token: adminToken, now: history.noon),
  fill: (hub) {
    hub.adminMenu = menu();
    also?.call(hub);
  },
  then: then,
  shows: shows,
);

/// A menu whose Lunch and Late night have prices of their own for a dish.
Map<String, dynamic> _ownPrices() {
  final json = optionsCatalog(costs: costs);
  menusOfTheirOwn((json['catalog'] as Map).cast<String, dynamic>());
  return json;
}

/// The check of a table on a busy evening, with the reasons the location allows and what [then] taps on it.
Scene _onCheck(
  String name,
  Future<void> Function(WidgetTester tester) then, {
  required String shows,
  void Function(Hub hub)? fill,
}) => Scene(
  name,
  theCheck,
  fill: (hub) {
    evening(hub);
    hub
      ..rules = comps.rules
      ..voids = voids.rules;
    fill?.call(hub);
  },
  service: true,
  then: (tester) async {
    await checkTab(tester);
    await then(tester);
  },
  shows: shows,
);

/// A to-go order opened on its check: the first of the evening's, under the forty-letter name.
Widget _toGo(Terminal t, {String id = 't2'}) => checkOf(t, id);

/// The floor as a host sees it, who says whose table it is.
Widget _hostsFloor(Terminal t) {
  t.session.staff = holly;
  return theOrders(t);
}

MenuEntry _gtc() {
  final chefs = ((fixture('menu')['menus'] as List)[0]['sections'] as List)[1] as Map<String, dynamic>;
  return MenuEntry.fromJson((chefs['entries'] as List)[0] as Map<String, dynamic>);
}

/// That dish with nothing picked yet of [groups], of each of which it needs one: as a lunch special asks for its rice.
ItemDetail unchosen(List<String> groups) {
  final dish = fixture('item_gtc');
  for (final group in rows(dish['groups']).where((group) => groups.contains(group['group_id']))) {
    group['min_select'] = 1;
    for (final option in rows(group['options'])) {
      option['is_default'] = false;
    }
  }
  return ItemDetail.fromJson(dish);
}

/// A sheet that comes up from the foot of the screen, opened by the button the sweep taps.
Widget _opens(void Function(BuildContext context) open) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(onPressed: () => open(context), child: const Text('Open')),
    ),
  ),
);

/// Puts [checks] at the table called [label], on the floor [evening] filled.
void _seats(Hub hub, String label, List<Map<String, dynamic>> checks) {
  final floor = hub.floor!;
  final table = (floor['tables'] as List).cast<Map<String, dynamic>>().firstWhere((table) => table['label'] == label);
  (floor['status'] as Map<String, dynamic>)[table['id'] as String] = checks;
}

/// The floor with six checks on it, two of them at one table.
FloorPlan _floor() => FloorPlan.fromJson(
  moves.floorThatMoves({
    'A8': [moves.seated('o2', 'Ben', 's2', guests: 4, total: '1250.35')],
    'A9': [moves.seated('o3', 'Amy', 's1'), moves.seated('o4', longGuest, 's5', guests: 12, total: '86.20')],
  }),
);

/// A table of eight: three dishes of one guest, one of a guest with an allergy, and one for everybody.
Order _seated() => readOrder({
  ...table('o1', {
    'L1': {...line(longDish, fired: true, rank: 1), 'seat': 1},
    'L2': {...line('Egg roll', rank: 2), 'seat': 1},
    'L3': {...line('Hot tea', rank: 3), 'seat': 1},
    'L4': {...line('Miso Soup', rank: 4), 'seat': 2},
    'L5': {...line('Fried rice', rank: 5), 'seat': null},
  }),
  'allergies': [
    {'seat': 2, 'allergens': <String>[], 'note': 'no peanuts, no sesame, no shellfish'},
  ],
});

TableSpot _table(String label) => _floor().tables.firstWhere((table) => table.label == label);

/// A call on the bar that stands over every screen: ringing, or [taken] with its keypad open.
Widget _call(Terminal t, {bool taken = false}) {
  final stack = calling.FakeStack();
  final phone = PhoneClient(stack);
  unawaited(
    phone.apply(calling.active).then((_) {
      stack.events!
        ..registered()
        ..incomingCall('c1', number: '7815551234');
      if (taken) stack.events!.callAccepted('c1');
    }),
  );
  return PhoneBar(
    client: phone,
    onOrder: () {},
    tagsOf: (_) async => const ['VIP', 'Allergic to nuts'],
    child: theOrders(t),
  );
}

/// The keys the hub holds, as they stand on a hub that has them all.
Scene _keys(String name, String button, {required String shows}) =>
    _location(name, 'hub-keys', then: (tester) => _press(tester, button), shows: shows);

Widget _guests(Terminal t) => GuestsScreen(api: t.api, token: adminToken, device: 't1');

void _guestsWithPoints(Hub hub) => hub
  ..guests = points.yearOfPoints(by: hand.handRules())
  ..guestDetails = {guests.linda: points.lindaWithPoints()}
  ..handChanges = [];

final boxes = <Scene>[
  // from a check
  Scene(
    "a dish's options",
    (t) => opensBox((_) => ItemSheet(api: t.api, entry: _gtc())),
    service: true,
    then: openBox,
    shows: 'Sauce on side',
  ),
  Scene(
    'a dish that still waits for two choices',
    (t) => opensBox((_) => ItemSheet(api: t.api, entry: _gtc(), detail: unchosen(['spice', 'rice']))),
    service: true,
    fill: (hub) => hub.mustChoose.addAll({'spice': 'Choose spice level', 'rice': 'Choose rice'}),
    then: openBox,
    shows: 'Choose spice level\nChoose rice',
  ),
  Scene(
    'a dish the kitchen has, about to be changed',
    (t) => opensBox(
      (_) => ItemSheet(
        api: t.api,
        entry: _gtc(),
        initial: ChosenLine(
          name: longDish,
          request: LineRequest(variantId: 'GTC:quart'),
          qty: 2,
          note: 'cut in half',
        ),
        warning: 'Already sent to the kitchen: updating voids it and fires the new one.',
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Update',
  ),
  Scene(
    'an off-menu dish, typed',
    (t) => opensBox((_) => ItemSheet(api: t.api, entry: MenuEntry.fromJson(typedDish('FF', 'Open Food', 'name')))),
    service: true,
    fill: (hub) => hub.items['FF'] = typedDetail('FF', 'Open Food', 'name'),
    then: (tester) async {
      await openBox(tester);
      await tester.enterText(_key('typed-name'), 'Birthday cake for forty, cut and plated');
      await tester.enterText(_key('typed-price'), '1125.00');
      await tester.pump(const Duration(milliseconds: 200));
      await rest(tester);
    },
    shows: r'$1,125.00',
  ),
  _onCheck('a check split', (tester) => _press(tester, 'split'), shows: 'Print the bill'),
  _onCheck('a dish shared between checks', (tester) async {
    await _press(tester, 'split');
    await _press(tester, 'split-line:1:L1');
    await _press(tester, 'split-share');
  }, shows: 'Each check pays an equal part of the dish.'),
  _onCheck('the printer of a bill', (tester) => _hold(tester, _key('bill')), shows: 'Print this bill at'),
  _onCheck('a discount', (tester) async {
    await _tap(tester, find.byIcon(Icons.percent));
    await _press(tester, 'reason:loyalty');
  }, shows: 'Enter a percentage'),
  _onCheck('why a dish is comped', (tester) => _hold(tester, _key('price-L4')), shows: 'Service recovery'),
  _onCheck('how many of a dish', (tester) => _hold(tester, _key('qty-L1')), shows: '0 takes it off the check'),
  _onCheck('what the guests cannot have', (tester) async {
    await _tap(tester, find.text('Menu'));
    await _press(tester, 'allergy-chip');
  }, shows: 'no oyster sauce'),
  _onCheck("the guest's number on a check", (tester) async {
    await _tap(tester, find.text('Menu'));
    await _press(tester, 'guest-chip');
  }, shows: "Guest's number"),
  _onCheck('what fires', (tester) => _tap(tester, find.byTooltip('Fire')), shows: 'Fire everything and leave'),
  Scene(
    'how much a discount takes off',
    (t) => opensBox((_) => HowMuchDialog(rule: PricingRules.fromJson(comps.rules).discounts[2], dish: longDish)),
    service: true,
    then: openBox,
    shows: 'Percent off',
  ),
  Scene(
    'comp three dishes',
    (t) => opensBox(
      (_) => LotCompDialog(
        lot: const [
          (lineId: 'L1', qty: 1, name: longDish, total: '1125.95'),
          (lineId: 'L2', qty: 2, name: 'Egg roll', total: '7.00'),
          (lineId: 'L3', qty: 1, name: 'Peking Duck (Whole)', total: '48.00'),
        ],
        choices: lotChoices(PricingRules.fromJson(comps.rules), const [], const ['L1', 'L2', 'L3']),
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Service recovery',
  ),
  Scene(
    'points spent',
    (t) => opensBox((_) => SpendPointsDialog(offer: SpendOffer.fromJson(Hub.spendable()), guest: longGuest)),
    service: true,
    then: openBox,
    shows: 'Spend points',
  ),
  Scene(
    'a dish found',
    (t) => opensBox((_) => DishFinderDialog(api: t.api, title: '86 a dish')),
    then: openBox,
    shows: '86 a dish',
  ),
  Scene(
    'how many of a dish are left',
    (t) => opensBox(
      (_) => EightySixDialog(
        api: t.api,
        entry: counts.dish('DUCK', [counts.size('DUCK:whole', left: 4), counts.size('DUCK:half', out: true)]),
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Number left',
  ),
  Scene(
    'dishes moved to another check',
    (t) => _opens(
      (context) => unawaited(
        showSheet<void>(
          context,
          builder: (_) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: CheckPicker(plan: _floor(), except: 'none', onPicked: (_, _) {}),
            ),
          ),
        ),
      ),
    ),
    service: true,
    then: openBox,
    shows: '1 dish · ',
  ),

  Scene(
    'dishes moved to another seat',
    (t) => _opens((context) {
      final order = _seated();
      unawaited(
        showSheet<ToSeat>(
          context,
          builder: (_) => SeatSheet(order: order, lines: [order.lines.first], seats: 9, allergenNames: const {}),
        ),
      );
    }),
    service: true,
    then: openBox,
    shows: 'New seat',
  ),

  // to-go orders
  Scene("a to-go order's check", _toGo, fill: evening, service: true, then: checkTab, shows: 'Labels'),
  Scene(
    "a to-go order's details",
    _toGo,
    fill: evening,
    service: true,
    then: (tester) => _press(tester, 'details-more'),
    shows: '中文',
  ),
  Scene(
    "a delivery's details",
    (t) => _toGo(t, id: 'd1'),
    fill: (hub) {
      evening(hub);
      hub.deliveryFees = Hub.customMapFees;
    },
    service: true,
    then: (tester) => _press(tester, 'details-more'),
    shows: 'Pick the delivery fee.',
  ),
  Scene(
    'every delivery fee',
    (t) => _toGo(t, id: 'd1'),
    fill: (hub) {
      evening(hub);
      hub.deliveryFees = Hub.manyFees;
    },
    service: true,
    then: (tester) async {
      await _press(tester, 'details-more');
      await _press(tester, 'fee-list');
    },
    shows: 'Up to 4.5 mi',
  ),
  Scene(
    'what goes in the bag',
    (t) => _opens((context) => unawaited(askBag(context, question: BagQuestion.fromJson(Hub.standardBag)))),
    service: true,
    then: openBox,
    shows: 'What goes in the bag?',
  ),
  Scene(
    'who takes a delivery',
    (t) => opensBox(
      (_) => DriverPicker(
        drivers: const [drivers.tom, drivers.wei],
        deliveries: deliveriesOf([
          for (var n = 1; n < 3; n++) readOrder(drivers.bag('t$n', n, driver: drivers.tom)),
        ], theNight()),
        bags: 3,
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Who takes these 3?',
  ),
  Scene(
    "a Shipday delivery's driver",
    (t) {
      final board = ShipdayBoard.fromJson(shipday.evening());
      return opensBox((_) => ShipdayDriverPicker(order: board.orders.first, board: board));
    },
    service: true,
    then: openBox,
    shows: 'Who takes it?',
  ),
  Scene(
    'a Shipday delivery moved along',
    (t) => opensBox((_) => ShipdayStepPicker(order: ShipdayBoard.fromJson(shipday.evening()).orders[1])),
    service: true,
    then: openBox,
    shows: 'Mark it as',
  ),
  Scene(
    'how many bags',
    (t) => opensBox((_) => const BagLabelsDialog(whose: '#14 $longGuest')),
    service: true,
    then: openBox,
    shows: '12',
  ),
  Scene(
    'the calls of an order',
    (t) => _opens(
      (context) => unawaited(
        showCalls(
          context,
          api: t.api,
          orderId: 'o1',
          access: CallsAccess(),
          now: theNight,
          calls: OrderCalls(
            linked: true,
            problem: 'unreachable',
            calls: [
              RecordedCall(id: 'a', startedMs: DateTime(2026, 11, 14, 11).millisecondsSinceEpoch, seconds: 61),
              RecordedCall(id: 'b', startedMs: DateTime(2026, 11, 15, 15, 5).millisecondsSinceEpoch),
              RecordedCall(id: 'c', startedMs: tonightAt(18, 10), out: true),
            ],
          ),
        ),
      ),
    ),
    service: true,
    then: openBox,
    shows: 'We called them',
  ),

  // the floor and the home screen
  Scene(
    'a table sat by a host',
    _hostsFloor,
    fill: (hub) {
      evening(hub);
      hub.turn = ['s2', 's1'];
    },
    service: true,
    then: (tester) => _tap(tester, find.text('A7')),
    shows: 'Seat A7',
  ),
  Scene(
    "tonight's turn",
    _hostsFloor,
    fill: (hub) {
      evening(hub);
      hub.turn = ['s2', 's1'];
    },
    service: true,
    then: (tester) async {
      await _tap(tester, find.text('A7'));
      await _press(tester, 'turn-edit');
    },
    shows: 'Not in it',
  ),
  Scene(
    'a seated table held down',
    _hostsFloor,
    fill: evening,
    service: true,
    then: (tester) => _hold(tester, find.text('A8')),
    shows: 'Who serves A8?',
  ),
  Scene(
    'a table with two checks',
    theOrders,
    fill: (hub) {
      evening(hub);
      _seats(hub, 'A9', [moves.seated('o3', 'Amy', 's1'), moves.seated('o4', longGuest, 's5', guests: 12)]);
    },
    service: true,
    then: (tester) => _tap(tester, find.text('A9')),
    shows: 'New check at this table',
  ),
  Scene(
    'the tables that need a look',
    (t) => Scaffold(
      body: FloorView(api: t.api, outbox: t.outbox, onTable: (_, _) {}, now: () => tonightAt(18, 26)),
    ),
    fill: (hub) {
      evening(hub);
      for (final (label, server) in const [('A9', 'Amy'), ('A7', longGuest)]) {
        _seats(hub, label, [
          {
            ...moves.seated('late-$label', server, 's1'),
            'timer': {'stage': 'held', 'since_ms': tonightAt(18)},
          },
        ]);
      }
    },
    service: true,
    then: (tester) => _press(tester, 'attention'),
    shows: 'A9 · Course held',
  ),
  Scene(
    'the connection',
    theOrders,
    fill: evening,
    service: true,
    then: (tester) => _press(tester, 'status'),
    shows: 'Connected',
  ),
  Scene(
    'the minutes of a rush',
    (t) => _opens((context) => unawaited(showSheet<int>(context, builder: (_) => const RushSheet(current: 15)))),
    service: true,
    then: openBox,
    shows: 'Kitchen is busy',
  ),
  Scene(
    'a check moved onto a seated table',
    (t) => opensBox(
      (_) => LandingDialog(
        from: _table('A7'),
        to: _table('A8'),
        note: "A7's whole check has a payment on it and points spent: both stay behind.",
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Keep apart',
  ),
  Scene(
    'a booked table tapped',
    (t) => opensBox(
      (_) => BookedTableDialog(
        table: _table('A8'),
        nowMs: tonightAt(18, 10),
        go: 'Seat somebody else',
        seats: true,
        holds: [
          for (final (n, (name, size, hour, minute)) in [(longGuest, 12, 18, 30), ('Chen', 4, 20, 0)].indexed)
            TableHold.fromJson({
              'id': 'b$n',
              'name': name,
              'size': size,
              'at_ms': tonightAt(hour, minute),
              'time': '$hour:${'$minute'.padLeft(2, '0')}',
            }),
        ],
      ),
    ),
    service: true,
    then: openBox,
    shows: 'A8 is booked',
  ),
  Scene('a call that rings', _call, fill: evening, service: true, shows: 'Decline'),
  Scene(
    'a call, its keypad open',
    (t) => _call(t, taken: true),
    fill: evening,
    service: true,
    then: (tester) => _tap(tester, find.byIcon(Icons.more_horiz)),
    shows: 'Send tones',
  ),
  // Everything going on at once, late in the evening, when a time takes the most room: a rush to 10:45 PM, no
  // online order since 10:15 PM, ten parties waiting, tables to come, and the closed checks in the list.
  Scene(
    'the menu of the home screen',
    theOrders,
    fill: (hub) {
      evening(hub);
      final now = tonightAt(22);
      const minute = 60000;
      hub
        ..clockNow = now
        ..timeClock = clock.clockOn()
        ..quotes = {
          ...hub.quotes,
          // (the home screen goes by the hub's clock, which is the real one here: a rush that is not over yet)
          'rush': {'minutes': 20, 'until': DateTime(2099, 11, 16, 22, 45).millisecondsSinceEpoch, 'by': 'Mike'},
        }
        ..online = Hub.onlineStatus(
          trouble: [
            {'code': 'not_answering', 'urgent': true, 'since_ms': now + 15 * minute},
          ],
        )
        ..parties = [for (var n = 0; n < 10; n++) Hub.waitParty('p$n', 'Garcia', 2, atMs: now - n * minute, quoted: 30)]
        ..bookings = [
          for (var n = 0; n < 10; n++)
            Hub.booking('b$n', 'Chen', 4, time: Hub.timeAt(now + 40 * minute), atMs: now + 40 * minute),
        ];
    },
    service: true,
    then: (tester) async {
      await _tap(tester, find.byTooltip('More'));
      await tester.ensureVisible(find.text('Closed checks'));
      await _tap(tester, find.text('Closed checks'));
      await _tap(tester, find.byTooltip('More'));
    },
    shows: 'Shown in the list',
  ),
  Scene(
    'the kitchen is busy',
    theOrders,
    fill: (hub) {
      evening(hub);
      hub.quotes = {...hub.quotes, 'rush': null};
    },
    service: true,
    then: (tester) async {
      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Kitchen rush'));
    },
    shows: 'Manager PIN',
  ),
  Scene(
    'the time clock from the home screen',
    theOrders,
    fill: (hub) {
      evening(hub);
      hub.timeClock = clock.clockOn();
    },
    service: true,
    then: (tester) async {
      await _tap(tester, find.byTooltip('More'));
      await _tap(tester, find.text('Time clock'));
    },
    shows: 'PIN',
  ),
  Scene(
    'a new to-go order',
    theOrders,
    fill: evening,
    service: true,
    then: (tester) => _tap(tester, find.text('To go')),
    shows: 'To go',
  ),
  Scene(
    'a new tab',
    theOrders,
    fill: evening,
    service: true,
    then: (tester) => _tap(tester, find.text('Tab')),
    shows: 'Name on the tab', // (its title is "A tab", and "Tab" where a small phone's bar has no more room)
  ),
  Scene(
    'a party of the waitlist tapped',
    (t) => WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => wait.seven),
    fill: waiting,
    service: true,
    then: (tester) => _tap(tester, find.textContaining(longGuest)),
    shows: 'No-show',
  ),
  Scene(
    'a reservation tapped',
    (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => book.five),
    fill: booked,
    service: true,
    then: (tester) => _tap(tester, find.textContaining('Chen')),
    shows: 'Cancel it',
  ),
  Scene(
    'the time a reservation is for',
    (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => book.five),
    fill: booked,
    service: true,
    then: (tester) async {
      await _tap(tester, find.textContaining('Chen'));
      await _tap(tester, find.text('Change'));
      await _press(tester, 'booking-time');
    },
    shows: 'Time',
  ),
  // the table it holds, which another reservation holds close to the same time as well
  Scene(
    'the table a reservation holds',
    (t) => ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => book.five),
    fill: booked,
    service: true,
    then: (tester) async {
      await _tap(tester, find.textContaining('Chen'));
      await _tap(tester, find.text('Change'));
      await _press(tester, 'booking-table');
    },
    shows: 'Table to hold',
  ),
  Scene(
    'the notes for the shift at sign-in',
    (t) => opensBox(
      (_) => ShiftNotesDialog(
        now: theNight(),
        notes: [
          ShiftNote.fromJson(notes.note('n1', 'Out tonight: lobster. Push the duck, we have twelve.')),
          ShiftNote.fromJson(notes.note('n0', 'Staff meeting Saturday at 3.', stays: true)),
        ],
      ),
    ),
    service: true,
    then: openBox,
    shows: 'Got it',
  ),

  Scene(
    'a new text',
    (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', nowMs: () => t.hub.clockNow),
    fill: texting,
    service: true,
    then: (tester) => _press(tester, 'text-new'),
    shows: 'New text',
  ),

  Scene(
    'a picture for a text',
    (t) => TextsScreen(api: t.api, staffId: 's1', device: 't1', open: texts.pat, nowMs: () => t.hub.clockNow),
    fill: (hub) {
      texting(hub);
      hub.textSend = {...Hub.sendsFiles};
    },
    service: true,
    then: (tester) => _press(tester, 'text-attach'),
    shows: 'Take a photo',
  ),

  // Location, row by row
  _location('the staff', 'staff-list', shows: 'Staff and PINs'),
  _location(
    'a person of the staff',
    'staff-list',
    then: (tester) => _press(tester, 'person:s1'),
    shows: 'Take off the staff',
  ),
  _location(
    'a person added',
    'staff-list',
    then: (tester) => _press(tester, 'staff-add'),
    shows: "Four digits, and nobody else's",
  ),
  _location('the screens', 'screens', shows: 'Enrolled screens only'),
  _location('who may do what', 'powers', shows: 'Who may do what'),
  _location("the hub's keys", 'hub-keys', shows: 'Keys and connections'),
  _keys('the key of the texts', 'key-texts-type', shows: 'API key SID (optional)'),
  _keys("Apple's key", 'key-push_apple-type', shows: 'Team ID'),
  _keys("GloriaFood's own key", 'key-online_push-type', shows: 'Make one'),
  _keys("Shipday's key", 'key-shipday-type', shows: 'Dispatch Dashboard'),
  _keys('another GloriaFood account', 'account-add', shows: 'Add a GloriaFood account'),
  Scene(
    "the restaurant's address on the web",
    (t) => opensBox(
      (_) => WayInDialog(
        api: t.api,
        token: adminToken,
        keys: const HubKeys(keys: []),
      ),
    ),
    then: openBox,
    shows: 'Try the way in',
  ),
  Scene(
    'a badge for a person',
    (t) => opensBox(
      (_) => TagEnrollDialog(
        api: t.api,
        token: adminToken,
        staff: const StaffEntry(staffId: 's2', name: longGuest, role: 'bartender', tagEnds: '4f2a'),
        device: 't1',
      ),
    ),
    then: openBox,
    shows: 'A tag for ',
  ),

  // printers and papers
  Scene(
    'a printer added',
    (t) => PrintersScreen(api: t.api, token: adminToken),
    fill: everything,
    then: (tester) => _press(tester, 'printer-add'),
    shows: 'Changes not saved',
  ),
  Scene(
    "a kind of ticket's own layout",
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    then: (tester) => _press(tester, 'layout-profile-add'),
    shows: 'New paper profile',
  ),
  Scene(
    'something added to a layout',
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    then: (tester) => _press(tester, 'layout-element-add'),
    shows: 'Add to paper',
  ),
  Scene(
    'a layout drawn from a real ticket',
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    fill: evening,
    then: (tester) async {
      await _tap(tester, find.text('Preview'));
      await _press(tester, 'preview-existing-ticket');
    },
    shows: 'Preview with existing ticket',
  ),

  Scene(
    'a sample at a printer',
    (t) => PrintLayoutsScreen(api: t.api, token: adminToken),
    then: (tester) => _press(tester, 'layout-sample'),
    shows: 'Print sample ',
  ),

  _location('the to-go times', 'quote-times', shows: 'Time buttons'),
  _location('the to-go question', 'to-go-question', shows: 'Add choice'),
  _location('the delivery fee', 'delivery-fee', shows: 'Restaurant address'),
  _location('live traffic', 'live-traffic', shows: 'lookups left today'),
  _location('the address list', 'address-list', shows: 'All off: nothing that is typed'),
  _location('where Shipday picks up', 'shipday-pickup', shows: 'Pickup address'),
  _location('the kitchen notes', 'kitchen-notes', shows: 'Add note'),
  _location('the reasons of the waste log', 'waste-reasons', shows: 'Add reason'),
  _location('the points', 'points', shows: 'Slow days on the bill'),
  _location('the food cost aimed for', 'food-cost-aim', shows: 'Food cost to aim for'),
  _location("the tables' timers", 'table-timers', shows: 'Course held'),
  _location('the kitchen screens', 'kitchen-screens', shows: 'Minutes until amber'),
  _location(
    'the guest display set up',
    'guest-display',
    fill: (hub) => hub.guestDisplaysSeen = [
      {'device': 'Counter iPad', 'of': 'mac1', 'seen_ms': 1, 'own': false},
      {'device': 'Bar iPad', 'of': 'mac2', 'seen_ms': 1, 'own': false},
    ],
    shows: 'Guests tap to add the tip',
  ),
  _location('the voids', 'voids', fill: (hub) => hub.voids = closing.rules, shows: 'Closing a check nobody paid'),
  _location('the bill', 'bill', shows: 'Foot of the bill'),
  _location('what tickets leave out', 'ticket-skips', shows: 'Add a screen'),
  _location('the rounding of a cent', 'cent-rounding', shows: 'Half up'),
  // those that stay empty until somebody fills them stand above as they begin, and here with something in each
  _location(
    'the screens, three of them let in',
    'screens',
    fill: _full,
    then: (tester) => _bring(tester, _key('screen:s2')),
    shows: 'Host-stand-iPad-by-the-door',
  ),
  _location("the hub's keys, each of them set", 'hub-keys', fill: _full, shows: 'ends in 4f2a'),
  _location(
    'the points, with all that can be set',
    'points',
    fill: _full,
    then: (tester) => _bring(tester, find.textContaining('Early bird')),
    shows: 'Early bird',
  ),
  _location('the bill, its lines typed', 'bill', fill: _full, shows: 'Gift cards at the counter'),
  _location('what tickets leave out, at two screens', 'ticket-skips', fill: _full, shows: 'bar1'),

  // the menu editor
  _editor(
    'a dish in the editor',
    (tester) => _tap(tester, find.text("General Tso's Chicken")),
    shows: 'Sizes and prices',
  ),
  _editor('a dish for another to go with', (tester) async {
    await _tap(tester, find.text("General Tso's Chicken"));
    await _press(tester, 'GTC/goes-with/add');
  }, shows: 'Goes with which dish?'),
  _editor('a category in the editor', (tester) => _tap(tester, find.text('APPETIZERS')), shows: 'Category: Appetizers'),
  _editor('option groups', (tester) => _tap(tester, find.text('Option groups')), shows: 'New option group'),
  _editor('an option group', (tester) async {
    await _tap(tester, find.text('Option groups'));
    await _tap(tester, find.text('Rice'));
  }, shows: 'Add an option'),
  _editor('every price', (tester) async {
    await _press(tester, 'prices-tile');
    await _press(tester, 'prices-category:mains');
    await _bring(tester, _key('prices/GTC:quart'));
  }, shows: r'Leaves $'),
  _editor('every cost', (tester) async {
    await _press(tester, 'costs-tile');
    await _press(tester, 'costs-category:mains');
    await _bring(tester, _key('costs/GTC:quart'));
  }, shows: r'Leaves $'),
  _editor(
    'the menus and their hours',
    (tester) => _press(tester, 'menus-tile'),
    menu: hours.lunchByTheDay,
    shows: 'Add other hours',
  ),
  _editor(
    'a dish with a price of its own on Lunch',
    (tester) => _press(tester, 'editor-row:item:GTC'),
    menu: hours.lunchByTheDay,
    shows: 'Pint on Lunch',
  ),
  _editor(
    'every price, those of other menus too',
    (tester) async {
      await _press(tester, 'prices-tile');
      await _press(tester, 'prices-category:mains');
      await _bring(tester, _key('prices-own/late:GTC@GTC:quart'));
    },
    menu: _ownPrices,
    shows: 'On Late night',
  ),
  _editor('prices raised', (tester) async {
    await _press(tester, 'prices-tile');
    await _press(tester, 'prices-raise');
  }, shows: 'Show the new prices'),
  _editor(
    "prices raised, other menus' own too",
    (tester) async {
      await _press(tester, 'prices-tile');
      await _press(tester, 'prices-raise');
      await tester.enterText(_key('raise-percent'), '5');
      await rest(tester);
    },
    menu: _ownPrices,
    shows: "Other menus' own prices, too",
  ),
  _editor('a new dish', (tester) => _tap(tester, find.text('New dish')), shows: 'On the menu at'),
  _editor(
    "the menu's history",
    (tester) => _tap(tester, find.byTooltip('History')),
    also: (hub) => hub
      ..menuHistory = history.week()
      ..menuHistoryPage = 5,
    shows: 'Menu history',
  ),
  Scene(
    'prices from a day on',
    (t) => PricesAheadScreen(api: t.api, token: () => adminToken, fresh: ahead.typed, revision: 7, now: ahead.now),
    fill: (hub) => hub.pricesAhead = [ahead.newYear(), ahead.nextWeek()],
    shows: 'New prices kept here start',
  ),

  // the reports
  Scene(
    'a guest, closely',
    _guests,
    fill: (hub) => hub
      ..guests = guests.year()
      ..guestDetails = {guests.linda: guests.lindaClosely()},
    then: (tester) => _tap(tester, find.textContaining('Linda')),
    shows: 'Allergic to peanuts',
  ),
  Scene(
    'a guest put right',
    _guests,
    fill: (hub) => hub
      ..guests = kept.typedYear()
      ..guestDetails = {guests.linda: kept.lindaReached()},
    then: (tester) async {
      await _tap(tester, find.textContaining('Linda'));
      await _press(tester, 'guest-edit:${guests.linda}');
    },
    shows: 'Name',
  ),
  Scene(
    'points given by hand',
    _guests,
    fill: _guestsWithPoints,
    then: (tester) async {
      await _press(tester, 'guest-row:${guests.linda}');
      await _press(tester, 'guest-by-hand:${guests.linda}');
    },
    shows: 'Give or take points',
  ),
  Scene(
    'what a dish sold week by week',
    (t) => DishesScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub
      ..dishes = {sold.theWeek: sold.week(), '': sold.today()}
      ..dishWeeks = {'GTC': weeks.chickenWeeks()}
      ..dishSizes = {'GTC': weeks.chickenSizes},
    then: (tester) async {
      await _press(tester, 'dish-row:GTC');
      await _press(tester, 'dish-weeks:GTC');
    },
    shows: 'Week after week',
  ),
  Scene(
    'the categories of the dishes sold',
    (t) => DishesScreen(api: t.api, token: adminToken, now: theNight),
    fill: (hub) => hub.dishes = {sold.theWeek: sold.week(), '': sold.today()},
    then: (tester) => _press(tester, 'dishes-category'),
    shows: 'All dishes',
  ),
  Scene(
    'who has seen a note',
    (t) => ShiftNotesScreen(api: t.api, device: 't1', token: adminToken, now: theNight),
    fill: (hub) => hub.shiftNotes = [
      notes.note('n1', 'Out tonight: lobster. Push the duck, we have twelve.', seenBy: ['s3', 's1']),
    ],
    then: (tester) => _press(tester, 'note-seen:n1'),
    shows: 'Seen by 2 of 4',
  ),
  Scene(
    'a contest set up',
    (t) => ContestsScreen(
      api: t.api,
      device: 't1',
      token: adminToken,
      edits: true,
      now: () => DateTime(2026, 11, 16, 16, 2),
    ),
    fill: contests.maiTais,
    then: (tester) => _press(tester, 'contest-new'),
    shows: 'What the winner gets',
  ),
  Scene(
    'a note for the shift written',
    (t) => ShiftNotesScreen(api: t.api, device: 't1', token: adminToken, now: theNight),
    fill: (hub) => hub.shiftNotes = [notes.note('n1', 'Out tonight: lobster. Push the duck, we have twelve.')],
    then: (tester) => _press(tester, 'note-write'),
    shows: 'Until taken down',
  ),
  Scene(
    "a page of the manager's log written",
    (t) => LogbookScreen(api: t.api, token: adminToken, device: 't1', now: theNight),
    then: (tester) => _press(tester, 'log-write'),
    shows: 'What is it about?',
  ),
  Scene(
    'waste written down',
    (t) => WasteScreen(api: t.api, staffId: 's1', now: theNight),
    fill: waste.night,
    then: (tester) => _press(tester, 'waste-log'),
    shows: 'Note (if it helps)',
  ),
  Scene(
    'a shift put right',
    (t) => TimeClockScreen(api: t.api, token: adminToken, device: 't1', now: () => DateTime(2026, 11, 16, 20)),
    fill: (hub) => hub
      ..timeClock = clock.clockOn()
      ..clockNow = tonightAt(20)
      ..shifts.addAll([
        clock.shift('a1', 's1', longGuest, 'server', tonightAt(11), outMs: tonightAt(15, 30)),
        clock.shift('a3', 's4', 'Holly', 'host', tonightAt(16, 30), breaks: [(tonightAt(18), tonightAt(18, 20))]),
      ]),
    then: (tester) => _press(tester, 'shift:a1'),
    shows: 'What happened to it',
  ),
];
