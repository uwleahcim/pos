import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/second_touch.dart';
import 'package:pos_app/screens/texts_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'all_set.dart' show boxedHead;
import 'every_box.dart' show boxes;
import 'every_look.dart';
import 'hub.dart';
import 'menu_editor_test.dart' as editor show catalogJson, row;
import 'phone_test.dart' show FakeStack;
import 'second_touch_test.dart' show wait;
import 'text_pictures_test.dart' as pictures show picture;
import 'texts_test.dart' as texts show pat;

/// The second tap of a double tap (docs/a-second-tap.md) on the screens of the restaurant: what it is for stands in
/// `second_touch_test.dart`.
void main() {
  /// [scene] put up as the app puts it up; with [onTop] as a page that was opened from another one, with the arrow
  /// back in its bar.
  Future<Terminal> up(WidgetTester tester, Scene scene, {Size? size, bool onTop = false}) async {
    final t = await terminal(tester);
    if (size != null) tester.view.physicalSize = size * tester.view.devicePixelRatio;
    scene.fill?.call(t.hub);
    final opened = NewBoxes();
    await tester.pumpWidget(
      SecondTouch(
        opened: opened,
        child: MaterialApp(
          navigatorObservers: [opened],
          theme: PosTheme.light(),
          home: onTop ? const Scaffold(body: Text('what stands under it')) : scene.screen(t),
        ),
      ),
    );
    if (onTop) {
      final page = PosPageRoute<void>(builder: (_) => scene.screen(t));
      unawaited(tester.state<NavigatorState>(find.byType(Navigator)).push(page));
    }
    await rest(tester);
    await scene.then?.call(tester);
    await rest(tester);
    return t;
  }

  /// [name] of the list of screens (`every_look.dart`) or of boxes (`every_box.dart`).
  Future<Terminal> screen(WidgetTester tester, String name) =>
      up(tester, [...scenes, ...boxes].firstWhere((one) => one.name == name));

  /// The checks for which the hub was sent a step of this [kind].
  List<String> sent(Terminal t, String kind) => [
    for (final (check, step) in t.hub.sent)
      if (step['kind'] == kind) check,
  ];

  /// Two taps in the same place, a moment apart.
  Future<void> twice(WidgetTester tester, Finder what) async {
    final at = tester.getCenter(what);
    await tester.tapAt(at);
    await wait(tester, 120);
    await tester.tapAt(at);
    await wait(tester, 800);
  }

  testWidgets('Done on a kitchen ticket leaves the next ticket to be cooked', (tester) async {
    final t = await screen(tester, 'a kitchen screen');
    final done = find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-done:'));
    expect(done, findsAtLeast(2));
    await twice(tester, done.first);
    expect(sent(t, 'done'), hasLength(1));
    await stop(tester);
  });

  testWidgets('a dish of a kitchen ticket is marked made, not marked and taken back', (tester) async {
    final t = await screen(tester, 'a kitchen screen');
    await twice(tester, find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-line:')).first);
    expect(sent(t, 'done'), hasLength(1));
    await stop(tester);
  });

  testWidgets('a category of the menu opens and stays open', (tester) async {
    await screen(tester, 'the menu');
    final category = find.descendant(
      of: find.byKey(const ValueKey('menu-categories')),
      matching: find.byIcon(Icons.chevron_right),
    );
    expect(find.byKey(const ValueKey('menu-back')), findsNothing);
    await twice(tester, category.first);
    expect(find.byKey(const ValueKey('menu-back')), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a dish of the menu tapped twice is two of it', (tester) async {
    final t = await screen(tester, 'the menu');
    Finder tile(String part, String name) => find.descendant(of: find.byKey(ValueKey(part)), matching: find.text(name));
    await tester.tap(tile('menu-categories', 'Soups 1'));
    await wait(tester, 800);
    await twice(tester, tile('menu-dishes', 'Dish 13 of the house'));
    final lines = {
      for (final (_, step) in t.hub.sent)
        if (step['kind'] == 'add_line') (step['data'] as Map)['line_id'],
    };
    expect(lines, hasLength(2));
    await stop(tester);
  });

  // (its first tap brings its sizes out under the menu, and the next one puts them away)
  for (final (what, size) in const [('a tablet', null), ('a phone', Size(390, 844))]) {
    testWidgets('a dish that asks for its size, tapped twice, asks for it, on $what', (tester) async {
      await up(
        tester,
        Scene('a check just begun', (t) => checkOf(t, 'o1'), fill: (hub) => hub.orders.add(table('o1', {}))),
        size: size,
      );
      await tester.tap(find.byKey(const ValueKey('s:dinner/chefs')));
      await wait(tester, 800);
      final dish = find.byKey(const ValueKey('e:dinner:87:GTC'));
      final quart = find.byKey(const ValueKey('req-variant:GTC:quart'));
      expect(quart, findsNothing);
      await twice(tester, dish);
      expect(quart, findsOneWidget);
      await tester.tap(dish);
      await wait(tester, 800);
      expect(quart, findsNothing);
      await stop(tester);
    });
  }

  testWidgets('an allergy tapped twice is kept', (tester) async {
    await screen(tester, 'a check');
    await tester.tap(find.byKey(const ValueKey('allergy-chip')));
    await wait(tester, 600);
    Color told() =>
        tester.widget<Material>(find.ancestor(of: find.text('Peanuts'), matching: find.byType(Material)).first).color!;
    final before = told();
    await twice(tester, find.text('Peanuts'));
    expect(told(), isNot(before), reason: 'red: the table cannot have them');
    await stop(tester);
  });

  testWidgets('Delivered closes one delivery, not the one below it too', (tester) async {
    final t = await screen(tester, 'the deliveries');
    final delivered = find.byWidgetPredicate((w) => '${w.key}'.contains('delivered-'));
    expect(delivered, findsAtLeast(2));
    await twice(tester, delivered.first);
    expect(sent(t, 'close'), hasLength(1));
    await stop(tester);
  });

  // A row goes and the next one moves up under the finger: the second tap must not throw that one away too. Three
  // rows alike each, so that the bin of the second is where the bin of the first was.
  Scene boxOf(String name) => boxes.firstWhere((one) => one.name == name);
  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await rest(tester);
    await tester.tap(what);
    await rest(tester);
  }

  // Three groups of options asked for by a dish, or by all of a category.
  Scene groups(String kind, String owner, Finder page) => Scene(
    'three groups of options',
    boxOf('a dish in the editor').screen,
    fill: (hub) {
      final menu = hub.adminMenu = editor.catalogJson();
      (menu['catalog'] as Map)
        ..['group'] = [
          for (final code in ['A', 'B', 'C'])
            editor.row(code, {
              'code': code,
              'names': {'en': 'Soup $code'},
              'min_select': 0,
              'max_select': 1,
              'free_count': 0,
            }),
        ]
        ..['attachment'] = [
          for (final (n, code) in ['A', 'B', 'C'].indexed)
            editor.row('$kind:$owner/$code', {
              'owner_kind': kind,
              'owner': owner,
              'group': code,
              'overrides': <String, dynamic>{},
              'sort': n,
            }),
        ];
    },
    then: (tester) => tapFirst(tester, page),
  );
  // (A window high enough for all of it, for a page that gets shorter would else slide down under the finger. A box
  // stands in the middle, so its rows move up by the half; where it has to scroll, by the whole.)
  const high = Size(1366, 2000), onItsSide = Size(844, 390);
  for (final (what, size, scene, bin, more) in <(String, Size, Scene, Finder, Future<void> Function(WidgetTester)?)>[
    ("a menu's hours", high, boxOf('the menus and their hours'), find.byTooltip('Remove these hours'), null),
    ('a size of a dish', high, boxOf('a dish in the editor'), find.byTooltip('Remove this size'), null),
    (
      'a place of a dish on the menu',
      high,
      boxOf('a dish in the editor'),
      find.byTooltip('Take off this menu'),
      (tester) async {
        for (var n = 0; n < 2; n++) {
          await press(tester, find.text('Put on a menu'));
          await press(tester, find.descendant(of: find.byType(Dialog), matching: find.byType(InkWell)).first);
        }
      },
    ),
    (
      'what a dish asks for',
      high,
      groups('item', 'GTC', find.text("General Tso's Chicken")),
      find.byTooltip('Delete'),
      null,
    ),
    (
      'what every dish of a category asks for',
      high,
      groups('category', 'mains', find.byIcon(Icons.tune)),
      find.byTooltip('Delete'),
      null,
    ),
    (
      'a break of a shift',
      onItsSide,
      Scene(
        'three breaks',
        boxOf('a shift put right').screen,
        fill: (hub) {
          boxOf('a shift put right').fill!(hub);
          hub.shifts.first['breaks'] = [
            for (final hour in [12, 13, 14])
              <String, dynamic>{'start_ms': tonightAt(hour), 'end_ms': tonightAt(hour, 10)},
          ];
        },
        then: (tester) async {
          await tapFirst(tester, find.byKey(const ValueKey('shift:a1')));
          await tapFirst(tester, find.byKey(const ValueKey('shift-correct')));
        },
      ),
      find.byTooltip('No such break'),
      null,
    ),
    (
      'a slow time that earns more points',
      const Size(1366, 700),
      boxOf('the points'),
      find.byTooltip('Take this slow time off'),
      (tester) async {
        for (var n = 0; n < 3; n++) {
          await press(tester, find.byKey(const ValueKey('points-slow-add')));
        }
      },
    ),
    (
      'a picture that goes with a text',
      high,
      Scene(
        'three pictures',
        (t) => TextsScreen(
          api: t.api,
          staffId: 's1',
          device: 't1',
          open: texts.pat,
          nowMs: () => t.hub.clockNow,
          pick: (from, most) async => [for (var n = 0; n < 3; n++) pictures.picture(n)],
        ),
        fill: boxOf('a picture for a text').fill,
        then: (tester) async {
          await tapFirst(tester, find.byKey(const ValueKey('text-attach')));
          await tapFirst(tester, find.byKey(const ValueKey('text-attach-library')));
        },
      ),
      find.byWidgetPredicate((w) => '${w.key}'.contains('text-picked-off:')),
      null,
    ),
  ]) {
    testWidgets('a bin takes one row, however fast it is tapped twice: $what', (tester) async {
      await up(tester, scene, size: size);
      await more?.call(tester);
      if (bin.first.hitTestable().evaluate().isEmpty) await tester.ensureVisible(bin.first);
      await rest(tester);
      final had = bin.evaluate().length;
      expect(had, greaterThanOrEqualTo(3));
      await twice(tester, bin.first);
      expect(bin, findsNWidgets(had - 1));
      await stop(tester);
    });
  }

  // Turned one way by a tap and back by the next one: a double tap turns it once, as if it had been touched, and the
  // tap after that is heard again.
  bool shown(Finder what) => what.evaluate().isNotEmpty;
  Finder keyed(String key) => find.byKey(ValueKey(key));
  Scene named(String name) => [...scenes, ...boxes].firstWhere((one) => one.name == name);
  const phone = Size(390, 844);
  final clocks = Scene(
    'the sign-in, where they clock in too',
    named('the sign-in').screen,
    fill: (hub) => hub.timeClock = <String, dynamic>{'enabled': true},
  );
  final later = Scene(
    'an order to go for later',
    named("a to-go order's check").screen,
    fill: (hub) {
      evening(hub);
      final order = hub.orders.firstWhere((one) => one['order_id'] == 't2');
      (order['fields'] as Map)
        ..['for_later'] = true
        ..['promised_at'] = tonightAt(18, 30) + const Duration(days: 1).inMilliseconds;
    },
  );
  final takeout = Scene(
    "the layout of a to-go order's ticket",
    named('Ticket and bill layouts').screen,
    then: (tester) => tapFirst(tester, keyed('profile:ticket-takeout')),
  );
  const ticketNo = 'grid:ticket_meta:grid:ticket_meta-c1'; // the first column of its first row
  final dish = find.byWidgetPredicate((w) => '${w.key}'.contains('split-line:')).first;
  final mild = find.ancestor(of: find.text('Mild'), matching: find.byType(ChoiceTile)).first;
  for (final (what, scene, size, button, on) in <(String, Scene, Size?, Finder, bool Function(WidgetTester))>[
    (
      'the orders to go that are for later, over the list of checks',
      named('the list of checks'),
      null,
      keyed('chip:later'),
      (_) => shown(find.text('No orders are waiting for a later time.')),
    ),
    (
      'when an order to go is for, on a phone',
      named("a to-go order's check"),
      phone,
      keyed('takeout-when-line'),
      (_) => shown(find.text('30 min')),
    ),
    (
      'the day and the time of an order for later',
      later,
      null,
      keyed('when:later'),
      (_) => shown(keyed('day:tomorrow')),
    ),
    ('the time clock at the sign-in', clocks, null, keyed('time-clock'), (_) => shown(find.byIcon(Icons.dialpad))),
    (
      'the time clock at the sign-in, on a phone',
      clocks,
      phone,
      keyed('time-clock'),
      (_) => shown(find.byIcon(Icons.dialpad)),
    ),
    (
      'a section of the settings, on a wide screen',
      named('Settings'),
      null,
      keyed('settings-nav:network'),
      (_) => !shown(keyed('terminal:print-relay')),
    ),
    (
      'a section of the settings, on a phone',
      named('Settings'),
      phone,
      keyed('settings-chip:network'),
      (_) => !shown(keyed('terminal:print-relay')),
    ),
    (
      'my own tables, picked out on the floor',
      named('the floor'),
      null,
      keyed('mine-chip'),
      (tester) => tester.widget<FilterChip>(keyed('mine-chip')).selected,
    ),
    (
      'only the prints with a problem',
      named('the print log'),
      null,
      keyed('log-trouble'),
      (tester) => tester.widget<FilterChip>(keyed('log-trouble')).selected,
    ),
    (
      'a hub found on the network, among the addresses',
      named('Settings, everything on'),
      null,
      find.widgetWithText(FilterChip, 'pos-hub1'),
      (tester) => tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'pos-hub1')).selected,
    ),
    (
      'the search of the print log',
      named('the print log'),
      null,
      keyed('log-search'),
      (_) => shown(find.byType(TextField)),
    ),
    ('all the prints opened', named('the print log'), null, keyed('log-all'), (_) => shown(find.text('Collapse all'))),
    (
      'all the prints opened, on a phone',
      named('the print log'),
      phone,
      keyed('log-all'),
      (_) => shown(find.byTooltip('Collapse all')),
    ),
    (
      'several tables at a time, in the floor editor',
      named('the floor editor'),
      null,
      keyed('floor-several'),
      (tester) => tester.widget<IconButton>(keyed('floor-several')).isSelected!,
    ),
    (
      'the list under the floor plan that is edited, on a phone',
      named('the floor editor'),
      phone,
      keyed('panel-toggle'),
      (_) => shown(find.byIcon(Icons.keyboard_arrow_up_rounded)),
    ),
    (
      'what is typed as a key',
      named("GloriaFood's own key"),
      null,
      keyed('key-show'),
      (_) => shown(find.byTooltip('Hide what is typed')),
    ),
    ('a dish taken in hand', named('a check split'), null, dish, (_) => shown(find.text('1 dish picked. Put it on:'))),
    ('a choice of a dish', named("a dish's options"), null, mild, (tester) => tester.widget<ChoiceTile>(mild).selected),
    (
      'what the dish comes with, left off',
      named("a dish's options"),
      null,
      keyed('choice:spice:medium@0'),
      (_) => shown(find.text('No Medium')),
    ),
    (
      'a word that waits for a choice',
      named("a dish's options"),
      null,
      keyed('instruction:extra'),
      (tester) => tester.widget<ChoiceChip>(keyed('instruction:extra')).selected,
    ),
    (
      'a caller put on hold',
      named('a call, its keypad open'),
      null,
      find.byWidgetPredicate((w) => w is Icon && {'Hold', 'Resume'}.contains(w.semanticLabel)),
      (_) => shown(find.text('On hold')),
    ),
    (
      'the microphone of a call',
      named('a call, its keypad open'),
      null,
      find.byWidgetPredicate((w) => w is Icon && {Icons.mic, Icons.mic_off}.contains(w.icon)),
      (_) => shown(find.text('Unmute')),
    ),
    (
      'the keypad of a call',
      named('a call, its keypad open'),
      null,
      find.byIcon(Icons.more_horiz),
      (_) => !shown(find.text('Send tones')),
    ),
    (
      'all the open checks of Today',
      named('Today'),
      const Size(1100, 4000),
      keyed('today-open-all'),
      (_) => shown(find.textContaining('Show the oldest')),
    ),
    (
      "a field of a ticket's layout that is not to be printed",
      named('Ticket and bill layouts'),
      high,
      keyed('toggle:field:order_type'),
      (_) => shown(find.byTooltip('Show field')),
    ),
    (
      "a column of a ticket's layout that is white on black",
      named('Ticket and bill layouts'),
      high,
      keyed('cell-invert:$ticketNo'),
      (_) => shown(find.byTooltip('Normal paper column')),
    ),
    (
      "what a field of a ticket's layout can be set to",
      named('Ticket and bill layouts'),
      high,
      keyed('element:field:order_type'),
      (_) => shown(keyed('align:field:order_type:center')),
    ),
    (
      'what a field in a box of it can be set to',
      Scene('a ticket with a box', named('Ticket and bill layouts').screen, fill: boxedHead),
      high,
      keyed('element:field:course'),
      (_) => shown(keyed('align:field:course:center')),
    ),
    (
      'what a layout is used for',
      takeout,
      high,
      keyed('toggle-match-rules'),
      (_) => shown(find.text('Hide when used')),
    ),
  ]) {
    testWidgets('is turned once by a double tap, and not back again: $what', (tester) async {
      await up(tester, scene, size: size);
      await rest(tester);
      expect(on(tester), false);
      await twice(tester, button);
      expect(on(tester), true);
      await twice(tester, button);
      expect(on(tester), false, reason: 'and once back again');
      await stop(tester);
    });
  }

  testWidgets('a choice of which there can be more takes both taps: twice the shrimp', (tester) async {
    await screen(tester, "a dish's options");
    final shrimp = find.ancestor(of: find.textContaining('Add shrimp'), matching: find.byType(ChoiceTile)).first;
    await tester.ensureVisible(shrimp);
    await rest(tester);
    await twice(tester, shrimp);
    expect(tester.widget<ChoiceTile>(shrimp).name, contains('2'));
    await stop(tester);
  });

  testWidgets('and so does a dish of three rolls, in the tray under the menu: two of the same', (tester) async {
    await screen(tester, 'the menu, a dish that asks what is in it'); // (one of the three is picked there)
    final roll = keyed('req-option:roll:roll:2');
    await tester.ensureVisible(roll);
    await rest(tester);
    await twice(tester, roll);
    expect(find.text('2x California Maki'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('and so does what goes in the bag', (tester) async {
    await screen(tester, 'what goes in the bag');
    await twice(tester, keyed('bag:chopsticks'));
    expect(find.text('2x Chopsticks'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('the details of an order to go stay open where the arrow of a phone reaches further down', (
    tester,
  ) async {
    await up(tester, named("a to-go order's check"), size: phone);
    expect(shown(find.text('中文')), false);
    await twice(tester, keyed('details-more-reach'));
    expect(shown(find.text('中文')), true);
    await stop(tester);
  });

  testWidgets('a dish that goes along with the one in hand is one dish, and not the next one too', (tester) async {
    await screen(tester, 'a check');
    Finder row(String name) => find.descendant(of: find.byKey(const ValueKey('check-list')), matching: find.text(name));
    final finger = await tester.startGesture(tester.getCenter(row('Hot tea')));
    await wait(tester, 800);
    expect(find.text('Comp'), findsOneWidget, reason: 'one dish in hand');
    await twice(tester, row('Egg roll'));
    expect(find.text('Comp 2'), findsOneWidget);
    await finger.up();
    await wait(tester, 800);
    await stop(tester);
  });

  testWidgets('the arrow beside Fire opens its menu and sends nothing to the kitchen', (tester) async {
    final t = await screen(tester, 'a check');
    await twice(tester, find.byTooltip('Fire'));
    expect(sent(t, 'fire'), isEmpty);
    expect(find.byWidgetPredicate((w) => w is PopupMenuItem), findsAtLeast(1));
    await stop(tester);
  });

  // (the arrow back is one and the same button before its press and after it, also where the press leads to another part
  // of the same page)
  for (final (what, scene, there) in <(String, Scene, Finder)>[
    ('a conversation goes back to the texts', named('a conversation'), find.text('Texts')),
    ('a dish goes back to the menu it is on', named('a dish in the editor'), find.text('APPETIZERS')),
    ('every cost goes back to the dishes', named('every cost'), keyed('costs-tile')),
    (
      'the search of the settings goes back to them',
      Scene('searched', named('Settings').screen, then: (tester) => tapFirst(tester, keyed('settings-search'))),
      keyed('settings-search'),
    ),
    (
      'the search of a location goes back to it',
      Scene('searched', named('Location').screen, then: (tester) => tapFirst(tester, keyed('location-search'))),
      keyed('location-search'),
    ),
  ]) {
    testWidgets('the arrow back is one step back, however fast it is tapped twice: $what', (tester) async {
      await up(tester, scene, size: phone, onTop: true);
      final arrow = find.byType(BackButton);
      final under = find.text('what stands under it');
      expect(there, findsNothing);
      await twice(tester, arrow);
      expect(under, findsNothing, reason: 'the page was left too');
      expect(there, findsOneWidget);
      await tester.tap(arrow); // the next step is the next tap's
      await wait(tester, 800);
      expect(under, findsOneWidget);
      await stop(tester);
    });
  }

  testWidgets('the whole app has it: the card of the cloud is not shut by the tap that came twice', (tester) async {
    final t = await terminal(tester);
    await tester.pumpWidget(
      PosApp(
        settings: t.settings,
        api: t.api,
        outbox: t.outbox,
        session: t.session,
        camera: NoCamera(),
        photos: t.photos,
        relay: PrintRelay(t.api, t.settings),
        phone: PhoneClient(FakeStack()),
        deskPhones: DeskPhoneWatcher(t.api, t.settings),
      ),
    );
    await wait(tester, 1000);
    await twice(tester, find.byKey(const ValueKey('status')));
    expect(find.byType(BottomSheet), findsOneWidget);
    await stop(tester);
  });
}
