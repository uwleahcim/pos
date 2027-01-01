import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/idle_lock.dart';
import 'package:pos_app/kitchen_bell.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/screens/kitchen_screen.dart';
import 'package:pos_app/screens/kitchen_stations.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'kitchen_bell_test.dart' show FakeChime;
import 'kitchen_screen_test.dart';
import 'phone_test.dart' show FakeStack;

/// A kitchen screen's name is a button (docs/kitchen-screens.md, "At the screen itself"; the owner,
/// 2026-12-01: "on the kds display, clicking on the name of the station/station pulls up window to change the
/// selected stations"). A tap opens a window under it with the location's stations, this screen's lit; Save
/// keeps what is lit on the device and the screen is of those stations from then on. The window is the
/// screen's own, so it opens over a locked screen too, and it moves nothing: not when it opens, not when a
/// station is picked, not when the hub answers while it is open.
///
/// Its buttons are the ones Settings has (the owner, 2026-12-01: "No need for check marks. It should be like
/// the kitchen screen in settings where selected stations are highlighted. Keep the interface language the
/// same through out the whole pos."): a station picked is a lit button, and no button has a tick.

ValueKey<String> k(String name) => ValueKey(name);
final nameButton = find.byKey(k('kitchen-name'));
final window = find.byKey(k('kitchen-stations'));
final save = find.byKey(k('kitchen-stations-save'));
final cancel = find.byKey(k('kitchen-stations-cancel'));
Finder pick(String code) => find.byKey(k('kitchen-pick:$code'));

String title(WidgetTester tester) => tester.widget<Text>(find.byKey(k('kitchen-title'))).data!;
String line(WidgetTester tester) => tester.widget<Text>(find.byKey(k('kitchen-stations-line'))).data!;
bool canSave(WidgetTester tester) => tester.widget<FilledButton>(save).onPressed != null;

/// The window's buttons, in this file's own shorthand: "Wok ✓" for one that is lit (picked), "Fryer" for one
/// that is not, and "(Sushi bar)" for one that cannot be tapped.
List<String> offered(WidgetTester tester) => [
  for (final chip in tester.widgetList<FilterChip>(find.descendant(of: window, matching: find.byType(FilterChip))))
    () {
      final name = (chip.label as Text).data!;
      final said = chip.selected ? '$name ✓' : name;
      return chip.onSelected == null ? '($said)' : said;
    }(),
];

/// A kitchen screen whose name is a button, as a device has it, in the app's own colours and buttons: what
/// its window saves is what the screen is built with next ([kept]).
Future<({Terminal t, ValueNotifier<List<String>> kept, PosApi api})> pumpPicking(
  WidgetTester tester, {
  List<String> stations = const ['wok'],
  bool pass = false,
  Size? size,
  KitchenBell? bell,
  bool down = false,
  Map<String, dynamic>? location,
  http.Client Function(Hub hub)? client,
  bool fed = false,
  ThemeData? theme,
}) async {
  final t = await terminal(tester);
  t.session.signOut();
  t.hub.stations = location ?? {...names};
  t.hub.kitchen = evening();
  t.hub.down = down;
  if (size != null) tester.view.physicalSize = size;
  final api = client == null ? t.api : PosApi(t.settings, client: client(t.hub));
  if (fed) api.live.start(); // the hub's change feed, for a test that tells the screen something changed
  final kept = ValueNotifier<List<String>>(stations);
  addTearDown(kept.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? PosTheme.light(),
      home: ValueListenableBuilder(
        valueListenable: kept,
        builder: (context, stations, _) => KitchenScreen(
          api: api,
          outbox: t.outbox,
          stations: stations,
          pass: pass,
          bell: bell,
          now: () => six,
          onStaff: () {},
          onStations: (stations) async => kept.value = stations,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return (t: t, kept: kept, api: api);
}

Future<void> open(WidgetTester tester) async {
  await tester.tap(nameButton);
  await tester.pumpAndSettle();
  expect(window, findsOneWidget);
}

Future<void> toggle(WidgetTester tester, String code) async {
  await tester.tap(pick(code));
  await tester.pumpAndSettle();
}

/// Where the bar's parts and every ticket stand.
Map<String, Rect> standingAt(WidgetTester tester) => {
  for (final name in ['kitchen-title', 'kitchen-count', 'kitchen-all-day', 'kitchen-recall', 'kitchen-staff'])
    if (find.byKey(k(name)).evaluate().isNotEmpty) name: tester.getRect(find.byKey(k(name))),
  for (final card in find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:')).evaluate())
    '${card.widget.key}': tester.getRect(find.byWidget(card.widget)),
};

/// Where everything in the window stands.
Map<String, Rect> windowAt(WidgetTester tester) => {
  'window': tester.getRect(window),
  'line': tester.getTopLeft(find.byKey(k('kitchen-stations-line'))) & Size.zero,
  'cancel': tester.getRect(cancel),
  'save': tester.getRect(save),
  for (final chip in find.descendant(of: window, matching: find.byType(FilterChip)).evaluate())
    '${chip.widget.key}': tester.getRect(find.byWidget(chip.widget)),
};

/// Whether the keyboard's focus is on something inside the widget with this key.
bool focusIn(String key) {
  var inside = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((element) {
    if (element.widget.key == k(key)) inside = true;
    return !inside;
  });
  return inside;
}

/// A location with a dozen stations.
Map<String, dynamic> dozen() => {
  'stations': [
    for (var i = 1; i <= 12; i++) {'code': 's$i', 'name': 'Station $i'},
  ],
  'missing': <String>[],
  'takeout_station': 'takeout',
};

void main() {
  group('the name of a kitchen screen', () {
    testWidgets('is a button; a tap opens the window under it, the screen\'s own stations lit', (tester) async {
      final d = await pumpPicking(tester);
      expect(title(tester), 'Wok');
      expect(nameButton, findsOneWidget);
      expect(window, findsNothing);
      final before = standingAt(tester);
      expect(before.length, greaterThan(6));

      await open(tester);
      expect(tester.widget<Text>(find.byKey(k('kitchen-stations-title'))).data, 'Stations on this screen');
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout']);
      expect(line(tester), 'Tap the stations this screen stands at, then Save.');
      expect(canSave(tester), isFalse, reason: 'nothing is changed yet');
      // under the name, at the screen's edge, and nothing of the bar or of the tickets moved for it
      expect(tester.getTopLeft(window).dy, greaterThan(tester.getRect(nameButton).bottom));
      expect(tester.getTopLeft(window).dx, lessThan(20));
      expect(standingAt(tester), before);
      expect(d.kept.value, ['wok']);
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('the window comes out from under the name, top down, and goes back up into it', (tester) async {
      // docs/motion.md: only its edge moves. Its buttons are where they will be from the first frame they
      // are seen in, and no ticket under it moves.
      await pumpPicking(tester);
      final before = standingAt(tester);
      await tester.tap(nameButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final coming = tester.getRect(window);
      final chip = tester.getRect(pick('fryer'));
      expect(standingAt(tester), before);
      await tester.pump(const Duration(milliseconds: 60));
      final further = tester.getRect(window);
      expect((further.top, further.left, further.width), (coming.top, coming.left, coming.width));
      expect(further.height, greaterThan(coming.height), reason: 'its edge comes down');
      expect(tester.getRect(pick('fryer')), chip, reason: 'what is on it does not move');
      await tester.pumpAndSettle();
      final out = tester.getRect(window);
      expect(out.height, greaterThan(further.height));
      expect((out.top, out.left), (coming.top, coming.left));
      expect(tester.getRect(pick('fryer')), chip);
      expect(standingAt(tester), before);

      await tester.tap(cancel);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final going = tester.getRect(window);
      expect(going.top, out.top);
      expect(going.height, inExclusiveRange(0, out.height), reason: 'its edge goes back up');
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(standingAt(tester), before);
      await away(tester);
    });

    testWidgets('on a device set to reduce motion the window is there and gone at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpPicking(tester);
      await tester.tap(nameButton);
      await tester.pump();
      await tester.pump();
      final out = tester.getRect(window);
      await tester.pumpAndSettle();
      expect(tester.getRect(window), out);
      await tester.tap(cancel);
      await tester.pump();
      await tester.pump();
      expect(window, findsNothing);
      await away(tester);
    });

    testWidgets('another station picked and Save: the screen is of both, and each dish says whose it is', (
      tester,
    ) async {
      final d = await pumpPicking(tester);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(words(tester, 'o2'), isNot(contains('Fryer')));
      await open(tester);
      await toggle(tester, 'fryer');
      expect(offered(tester), ['Wok ✓', 'Fryer ✓', 'Sushi bar', 'Takeout']);
      expect(d.kept.value, ['wok'], reason: 'not before Save');
      expect(canSave(tester), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(d.kept.value, ['wok', 'fryer']);
      expect(title(tester), 'Fryer · Wok');
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      expect(words(tester, 'o2'), contains('Fryer')); // the egg rolls are on it now, by their station
      expect(d.t.hub.requests.where((request) => request.contains('/kitchen/screen')).last, contains('wok%2Cfryer'));
      // and the window opens on what the screen is now
      await open(tester);
      expect(offered(tester), ['Wok ✓', 'Fryer ✓', 'Sushi bar', 'Takeout']);
      await away(tester);
    });

    testWidgets('one station swapped for another: the old one\'s tickets are gone at once, hub or no hub', (
      tester,
    ) async {
      final d = await pumpPicking(tester);
      await open(tester);
      await toggle(tester, 'sushi');
      await toggle(tester, 'wok');
      expect(offered(tester), ['Wok', 'Fryer', 'Sushi bar ✓', 'Takeout']);
      d.t.hub.down = true; // the cable, just as Save is tapped
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(d.kept.value, ['sushi']);
      // No ticket of the wok is left standing under the sushi bar's name for the wrong cook to make; the
      // name is the new one, as the location names it.
      expect(title(tester), 'Sushi bar');
      expect(standing(tester), isEmpty);
      expect(tester.widget<Text>(find.byKey(k('kitchen-none'))).data, 'The tickets could not be read.');
      expect(find.byKey(k('kitchen-away')), findsOneWidget);
      d.t.hub.down = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(standing(tester), ['o3']);
      expect(words(tester, 'o3'), contains('1 × California Roll'));
      expect(marks(d.t.hub), isEmpty);
      await away(tester);
    });

    testWidgets('a station\'s screen keeps one station at least: Save waits, and the window says why', (tester) async {
      final d = await pumpPicking(tester);
      await open(tester);
      await toggle(tester, 'wok');
      expect(offered(tester), ['Wok', 'Fryer', 'Sushi bar', 'Takeout']);
      expect(line(tester), 'Pick at least one station.');
      expect(canSave(tester), isFalse);
      await tester.tap(save, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);
      await toggle(tester, 'wok'); // back as it was: nothing to save either
      expect(canSave(tester), isFalse);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(d.kept.value, ['wok']);
      await away(tester);
    });

    for (final (how, close) in <(String, Future<void> Function(WidgetTester))>[
      ('Cancel', (tester) => tester.tap(cancel)),
      ('a tap beside the window', (tester) => tester.tapAt(const Offset(1000, 700))),
      ('Escape', (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape)),
      ('the name tapped again', (tester) => tester.tap(nameButton)),
      ('a minute with nobody at it', (tester) => tester.pump(const Duration(seconds: 61))),
    ]) {
      testWidgets('$how closes the window and changes nothing', (tester) async {
        final d = await pumpPicking(tester);
        final before = standingAt(tester);
        await open(tester);
        await toggle(tester, 'fryer');
        await close(tester);
        await tester.pumpAndSettle();
        expect(window, findsNothing);
        expect(d.kept.value, ['wok']);
        expect(title(tester), 'Wok');
        expect(standingAt(tester), before);
        expect(marks(d.t.hub), isEmpty, reason: 'a tap beside the window is on no ticket');
        // what was picked and not saved is forgotten
        await open(tester);
        expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout']);
        await away(tester);
      });
    }

    testWidgets('a minute starts over with each tap in the window', (tester) async {
      await pumpPicking(tester);
      await open(tester);
      await tester.pump(const Duration(seconds: 50));
      await toggle(tester, 'fryer');
      await tester.pump(const Duration(seconds: 50));
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      await away(tester);
    });

    testWidgets('no ticket under the open window takes a tap', (tester) async {
      final d = await pumpPicking(tester);
      final done = tester.getCenter(button('done', 'o4'));
      await open(tester);
      await tester.tapAt(done);
      await tester.pumpAndSettle();
      expect(marks(d.t.hub), isEmpty);
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']);
      await away(tester);
    });

    testWidgets('off the tickets the name is a heading: Recall and All day have no button on it', (tester) async {
      await pumpPicking(tester);
      await tester.tap(button('done', 'o4'));
      await tester.pump();
      await tester.pump();
      // (All day and Recall, tapped with the window open, close it: one thing at a time)
      await open(tester);
      await tester.tap(find.byKey(k('kitchen-all-day')));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(title(tester), 'All day · Wok');
      expect(nameButton, findsNothing);
      final heading = tester.getTopLeft(find.byKey(k('kitchen-title')));
      await tester.tap(find.byKey(k('kitchen-back')));
      await tester.pumpAndSettle();
      expect(nameButton, findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(k('kitchen-title'))).dx,
        heading.dx,
        reason: 'the words stand where they did',
      );
      await tester.tap(find.byKey(k('kitchen-recall')));
      await tester.pumpAndSettle();
      expect(title(tester), 'Finished at Wok');
      expect(nameButton, findsNothing);
      await away(tester);
    });

    testWidgets('a screen that keeps nothing (no device behind it) has no button on its name', (tester) async {
      final t = await pumpScreen(tester);
      expect(title(tester), 'Wok');
      expect(nameButton, findsNothing);
      expect(t.hub.requests.where((request) => request.contains('/print/stations')), isEmpty);
      await away(tester);
    });
  });

  group('the window', () {
    testWidgets('has the buttons Settings has: a station picked is lit, and no button has a tick', (tester) async {
      for (final theme in [PosTheme.light(), PosTheme.dark()]) {
        await pumpPicking(tester, theme: theme);
        await open(tester);
        final chips = find.descendant(of: window, matching: find.byType(FilterChip));
        // the one picker of stations, and nothing said on a button that the app's own theme does not say
        expect(find.descendant(of: window, matching: find.byType(KitchenStationChips)), findsOneWidget);
        for (final chip in tester.widgetList<FilterChip>(chips)) {
          expect(
            (chip.showCheckmark, chip.avatar, chip.labelStyle, chip.labelPadding, chip.selectedColor, chip.side),
            (null, null, null, null, null, null),
            reason: '${chip.key}',
          );
        }
        expect(ChipTheme.of(tester.element(window)).showCheckmark, isFalse);
        expect(find.descendant(of: chips, matching: find.byType(Icon)), findsNothing);
        // lit is the colour the app's theme gives a picked button, and the others have the plain one
        Color? fill(String code) {
          final ink = tester.widget<Ink>(find.descendant(of: pick(code), matching: find.byType(Ink)).first);
          return (ink.decoration! as ShapeDecoration).color;
        }

        final scheme = theme.colorScheme;
        expect((fill('wok'), fill('fryer')), (scheme.primaryContainer, scheme.surfaceContainerLow));
        await toggle(tester, 'fryer');
        expect((fill('wok'), fill('fryer')), (scheme.primaryContainer, scheme.primaryContainer));
        expect(find.descendant(of: chips, matching: find.byType(Icon)), findsNothing);
        await away(tester);
      }
    });

    testWidgets('moves nothing when a station is picked or taken off: buttons, line, Cancel and Save stay', (
      tester,
    ) async {
      for (final size in [const Size(1100, 800), const Size(390, 844)]) {
        await pumpPicking(tester, size: size);
        await open(tester);
        final before = windowAt(tester);
        for (final code in ['fryer', 'sushi', 'takeout', 'wok', 'fryer', 'sushi', 'takeout']) {
          await toggle(tester, code);
          expect(windowAt(tester), before, reason: 'after $code, ${size.width} wide: ${offered(tester)}');
        }
        expect(line(tester), 'Pick at least one station.');
        await away(tester);
      }
    });

    testWidgets('fits a phone, and a small phone set to large type, with Save on the screen', (tester) async {
      for (final (size, type) in [(const Size(390, 844), 1.0), (const Size(320, 568), 1.6)]) {
        tester.platformDispatcher.textScaleFactorTestValue = type;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpPicking(tester, size: size);
        await open(tester);
        final screen = Offset.zero & size;
        expect(screen.contains(tester.getRect(window).topLeft), isTrue);
        expect(screen.contains(tester.getRect(window).bottomRight), isTrue);
        expect(screen.contains(tester.getRect(save).bottomRight), isTrue, reason: '$size at $type');
        await toggle(tester, 'fryer');
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(title(tester), 'Fryer · Wok');
        expect(tester.takeException(), isNull, reason: '$size at $type');
        await away(tester);
      }
    });

    testWidgets('a kitchen of many stations: the buttons scroll, Save stays, and eight is the most', (tester) async {
      final d = await pumpPicking(
        tester,
        stations: [for (var i = 1; i <= 8; i++) 's$i'],
        location: dozen(),
        size: const Size(390, 600),
      );
      await open(tester);
      expect(offered(tester).where((said) => said.endsWith('✓')).length, 8);
      expect(offered(tester).sublist(8), ['(Station 9)', '(Station 10)', '(Station 11)', '(Station 12)']);
      expect(line(tester), 'No more than 8 on one screen: tap one off first.');
      expect((Offset.zero & const Size(390, 600)).contains(tester.getRect(save).bottomRight), isTrue);
      await toggle(tester, 's1');
      expect(offered(tester).first, 'Station 1');
      expect(offered(tester).last, 'Station 12');
      await tester.ensureVisible(pick('s12'));
      await toggle(tester, 's12');
      expect(offered(tester).last, 'Station 12 ✓');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(d.kept.value, ['s2', 's3', 's4', 's5', 's6', 's7', 's8', 's12']);
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('at the pass it is the stations watched, and none picked is every station', (tester) async {
      final d = await pumpPicking(tester, pass: true, stations: const ['wok']);
      expect(title(tester), 'The pass · Wok');
      await open(tester);
      expect(tester.widget<Text>(find.byKey(k('kitchen-stations-title'))).data, 'Stations the pass watches');
      expect(line(tester), 'With none picked the pass watches every station.');
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout']);
      await toggle(tester, 'wok');
      expect(line(tester), 'With none picked the pass watches every station.');
      expect(canSave(tester), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(d.kept.value, isEmpty);
      expect(title(tester), 'The pass');
      await away(tester);
    });

    testWidgets('offers what the screen knew when its name was tapped: an answer that comes later adds no button', (
      tester,
    ) async {
      // the hub has said nothing since the screen came up
      final d = await pumpPicking(tester, down: true);
      expect(title(tester), 'wok'); // nobody has said its name yet
      await open(tester);
      expect(offered(tester), ['wok ✓']);
      expect(
        line(tester),
        'The hub has not said the other stations. Close this and tap the name again once it answers.',
      );
      final before = windowAt(tester);
      d.t.hub.down = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(title(tester), 'Wok');
      expect(standing(tester), ['o1', 'o2', 'o3', 'o4']); // the tickets came in under it
      expect(offered(tester), ['wok ✓']);
      expect(windowAt(tester), before);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await open(tester);
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout']);
      expect(line(tester), 'Tap the stations this screen stands at, then Save.');
      await away(tester);
    });

    testWidgets('a station the location no longer names can still be tapped off', (tester) async {
      final d = await pumpPicking(tester, stations: const ['wok', 'grill']);
      await open(tester);
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout', 'grill ✓']);
      await toggle(tester, 'grill');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(d.kept.value, ['wok']);
      await away(tester);
    });

    testWidgets('follows the menu: a station added to it is offered at the next tap on the name', (tester) async {
      late final LiveHub live;
      final d = await pumpPicking(tester, client: (hub) => (live = LiveHub(hub)).client, fed: true);
      live.hello();
      live.beats();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await open(tester);
      expect(offered(tester), hasLength(4));
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      d.t.hub.stations = {
        ...names,
        'stations': [
          ...names['stations']! as List,
          {'code': 'grill', 'name': 'Grill'},
        ],
      };
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump();
      await open(tester);
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout', 'Grill']);
      await away(tester);
      live.close();
      d.api.dispose();
      await tester.pump();
    });

    testWidgets('the keyboard is in it from the start; Escape closes it and puts the focus back on the name', (
      tester,
    ) async {
      final d = await pumpPicking(tester);
      await open(tester);
      expect(focusIn('kitchen-pick:wok'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusIn('kitchen-pick:fryer'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(offered(tester), ['Wok ✓', 'Fryer ✓', 'Sushi bar', 'Takeout']);
      // the keys go round inside the window, never to a ticket under it
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focusIn('kitchen-stations'), isTrue, reason: 'after ${i + 1} more tabs');
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(d.kept.value, ['wok']);
      expect(focusIn('kitchen-name'), isTrue);
      // and Enter on the name opens it again
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);
      expect(focusIn('kitchen-stations'), isTrue);
      await away(tester);
    });
  });

  group('the screen once its stations are changed', () {
    testWidgets('drops an answer the hub gave for the stations it had before', (tester) async {
      // the hub is slow to list the wok's tickets, and quick with everybody else's
      final d = await pumpPicking(
        tester,
        client: (hub) => MockClient((request) async {
          if (request.url.path == '/kitchen/screen' && request.url.queryParameters['stations'] == 'wok') {
            await Future<void>.delayed(const Duration(milliseconds: 400));
          }
          return hub.handle(request);
        }),
      );
      expect(standing(tester), isEmpty, reason: 'the wok\'s tickets are still on their way');
      d.kept.value = ['sushi'];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      // the wok's tickets arrived, for a screen that is the sushi bar's now: they are not shown
      expect(title(tester), 'Sushi bar');
      expect(standing(tester), isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump();
      expect(standing(tester), ['o3']);
      expect(title(tester), 'Sushi bar');
      await away(tester);
    });

    testWidgets('chimes for nothing that already stood at the new stations, and for the next ticket there', (
      tester,
    ) async {
      final chime = FakeChime();
      final d = await pumpPicking(tester, bell: KitchenBell(chime));
      await open(tester);
      await toggle(tester, 'sushi');
      await toggle(tester, 'wok');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(standing(tester), ['o3']);
      expect(chime.plays, 0, reason: 'those were in the kitchen before this screen listened for them');
      d.t.hub.kitchen = [
        ...evening(),
        ticket('o9', 0, [
          dish('a', 'Spicy Tuna Roll', stations: ['sushi']),
        ], table: '3'),
      ];
      await tester.pump(const Duration(seconds: 2)); // the screen asks again by itself
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(standing(tester), ['o3', 'o9']);
      expect(chime.plays, 1);
      await away(tester);
    });
  });

  group('on the device', () {
    Future<Terminal> pumpDevice(
      WidgetTester tester, {
      List<String> stations = const ['wok'],
      bool pass = false,
      int lockMinutes = 0,
    }) async {
      final t = await terminal(tester);
      t.session.signOut();
      await t.settings.saveKitchenStations(stations, pass: pass, sound: false);
      await t.settings.saveLockMinutes(lockMinutes);
      t.hub.stations = {...names};
      t.hub.kitchen = evening();
      final lock = IdleLock(t.settings, t.session)..start();
      addTearDown(lock.dispose);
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
          idleLock: lock,
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    Future<void> signIn(WidgetTester tester) async {
      await tester.tap(find.byKey(k('kitchen-staff')));
      await tester.pumpAndSettle();
      for (final digit in '1111'.split('')) {
        await tester.tap(find.widgetWithText(FilledButton, digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('what the window saves is the device\'s own: kept from one start to the next, the sound as it was', (
      tester,
    ) async {
      final t = await pumpDevice(tester);
      expect(nameButton, findsOneWidget);
      await open(tester);
      await toggle(tester, 'fryer');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(t.settings.kitchenStations, ['wok', 'fryer']);
      expect((t.settings.kitchenPass, t.settings.kitchenSound), (false, false));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('kitchen_stations'), ['wok', 'fryer']);
      expect(prefs.getBool('kitchen_sound'), isFalse);
      expect(find.byType(KitchenScreen), findsOneWidget);
      expect(title(tester), 'Fryer · Wok');
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('the pass stays the pass, with every station once none is picked', (tester) async {
      final t = await pumpDevice(tester, stations: const ['wok'], pass: true);
      expect(title(tester), 'The pass · Wok');
      await open(tester);
      await toggle(tester, 'wok');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(t.settings.kitchenStations, isEmpty);
      expect((t.settings.kitchenPass, t.settings.kitchen), (true, true));
      expect(find.byType(KitchenScreen), findsOneWidget);
      expect(title(tester), 'The pass');
      await away(tester);
    });

    testWidgets('it opens over a screen that locked itself, where nothing of the app\'s can', (tester) async {
      final t = await pumpDevice(tester, lockMinutes: 5);
      await signIn(tester);
      expect(find.byType(OrdersScreen), findsOneWidget);
      t.session.lock(); // nobody touched it for five minutes
      await tester.pumpAndSettle();
      expect(t.session.locked, isTrue);
      expect(find.byType(KitchenScreen), findsOneWidget);
      await open(tester);
      expect(offered(tester), ['Wok ✓', 'Fryer', 'Sushi bar', 'Takeout']);
      expect(tester.takeException(), isNull);
      await toggle(tester, 'sushi');
      await toggle(tester, 'wok');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); // the keys reach it there too
      await tester.pump();
      expect(focusIn('kitchen-stations'), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(t.settings.kitchenStations, ['sushi']);
      expect(title(tester), 'Sushi bar');
      expect(standing(tester), ['o3']);
      expect(t.session.locked, isTrue, reason: 'the kitchen\'s tap unlocks nothing');
      expect(tester.takeException(), isNull);
      // Escape closes it there as well
      await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      await signIn(tester);
      expect((t.session.signedIn, t.session.locked), (true, false));
      t.session.signOut();
      await tester.pumpAndSettle();
      await away(tester);
    });
  });
}
