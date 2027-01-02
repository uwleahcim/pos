import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/display_dialog.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'menu_editor_test.dart' show catalogJson;

void main() {
  testWidgets('SettingsScreen, LocationSettingsScreen, and ReportsHubScreen isolate categories in two-pane & compact', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
    final hub = Hub();
    final api = PosApi(settings, client: MockClient(hub.handle));
    addTearDown(tester.view.reset);

    // Wide (>= 840dp): M3E left category rail pills appear and isolate sections on tap.
    tester.view
      ..physicalSize = const Size(1100, 820)
      ..devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: SettingsScreen(settings: settings, api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-nav:all')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav:network')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav:phone')), findsOneWidget);
    expect(find.text('Device name'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('settings-nav:phone')));
    await tester.pumpAndSettle();
    expect(find.text('PBX address'), findsOneWidget);
    expect(find.text('Device name'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('settings-nav:all')));
    await tester.pumpAndSettle();
    expect(find.text('Device name'), findsOneWidget);
    expect(find.text('PBX address'), findsOneWidget);

    // Narrow (< 840dp): left rail collapses to M3E horizontal category chip bar.
    tester.view.physicalSize = const Size(500, 844);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-nav:network')), findsNothing);
    expect(find.byKey(const ValueKey('settings-chip:all')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-chip:network')), findsOneWidget);

    // LocationSettingsScreen & ReportsHubScreen also render two-pane rails at >= 840dp.
    tester.view.physicalSize = const Size(1100, 820);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: LocationSettingsScreen(api: api, token: 'tok-admin', device: 't1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-nav:ops')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav:dining')), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: ReportsHubScreen(api: api, token: 'tok-admin', device: 't1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-nav:live')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav:analytics')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-nav:shift')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('SettingsScreen standby-role selector and local billPrinter persist cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
    final hub = Hub();
    final api = PosApi(settings, client: MockClient(hub.handle));
    tester.view
      ..physicalSize = const Size(1100, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: SettingsScreen(settings: settings, api: api),
      ),
    );
    await tester.pumpAndSettle();

    // Local bill printer chip from Hub's bill printers (p2 = Bar).
    final barChip = find.byKey(const ValueKey('settings-bill-at:p2'));
    expect(barChip, findsOneWidget);
    await tester.tap(barChip);
    await tester.pumpAndSettle();

    // Standby role SegmentedButton switches mutually exclusive signed-out modes.
    await tester.ensureVisible(find.byKey(const ValueKey('standby-role-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pickup'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pickup-board-switch'))).value, isTrue);

    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();
    expect(settings.billPrinter, 'p2');
    expect(settings.pickupBoard, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Cross-settings search finds Display my-tables and opens DisplayDialog', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
    final hub = Hub();
    final api = PosApi(settings, client: MockClient(hub.handle));
    final session = Session(api);
    await session.signInWithPin('t1', '1234');
    tester.view
      ..physicalSize = const Size(1024, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Spot? openedDisplaySpot;
    SettingEntry? openedLocationEntry;

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Builder(
          builder: (context) => SettingsScreen(
            settings: settings,
            api: api,
            onOpenDisplay: (spot) async {
              openedDisplaySpot = spot;
              await showDialog<void>(
                context: context,
                builder: (_) => DisplayDialog(session: session, spot: spot),
              );
            },
            onOpenLocation: (entry) async {
              openedLocationEntry = entry;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('location-search-box')), 'my tables');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('found:display:my-tables')));
    await tester.pumpAndSettle();

    expect(openedDisplaySpot, const Spot.key('my-tables'));
    expect(find.byKey(const ValueKey('my-tables')), findsOneWidget);
    final before = session.prefs.myTables;
    await tester.tap(find.byKey(const ValueKey('my-tables')));
    await tester.pumpAndSettle();
    expect(session.prefs.myTables, !before);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Also finds Location settings rows when wired.
    await tester.enterText(find.byKey(const ValueKey('location-search-box')), 'printers');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('found:printers')));
    await tester.pumpAndSettle();
    expect(openedLocationEntry?.row, 'printers');

    // The row that stands on Location while the hub has not given the clock's switches is not a second time clock.
    await tester.enterText(find.byKey(const ValueKey('location-search-box')), 'time clock');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('found:time-clock-enabled')), findsOneWidget);
    expect(find.byKey(const ValueKey('found:time-clock')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('MenuEditorScreen switches list/detail on narrow screens and CategoryEditor attaches groups', (
    tester,
  ) async {
    final api = PosApi(
      Settings(device: 'p1', endpoints: ['http://hub:8000']),
      client: MockClient((request) async {
        if (request.url.path == '/admin/menu') {
          return http.Response.bytes(
            utf8.encode(jsonEncode(catalogJson())),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      }),
    );
    tester.view
      ..physicalSize = const Size(420, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: MenuEditorScreen(api: api, settings: api.settings, token: 'tok'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('menu-editor-back')), findsNothing);
    await tester.tap(find.text('MAINS'));
    await tester.pumpAndSettle();

    // Detail view on narrow screen shows Back to list and CategoryEditor's Add a group chip.
    expect(find.byKey(const ValueKey('menu-editor-back')), findsOneWidget);
    final addGroup = find.byKey(const ValueKey('mains/add-group'));
    await tester.ensureVisible(addGroup);
    await tester.pumpAndSettle();
    await tester.tap(addGroup);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rice'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Rice'), findsOneWidget);
    expect(find.byTooltip('Save 1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-editor-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-editor-back')), findsNothing);
    expect(find.text('MAINS'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('PinPrompt M3 touch keypad enters digits, preserves TextField focus, and auto-submits', (tester) async {
    final hub = Hub()..pinAuto = true;
    final api = PosApi(
      Settings(device: 't1', endpoints: ['http://hub:8000']),
      client: MockClient(hub.handle),
    );
    String? submitted;

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PinPrompt(
                    api: api,
                    title: 'Manager approval',
                    action: 'Approve',
                    boxKey: const ValueKey('approval-pin'),
                    send: (pin) async {
                      submitted = pin;
                      Navigator.of(context).pop();
                      return null;
                    },
                  ),
                ),
                child: const Text('Open PIN'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open PIN'));
    await tester.pumpAndSettle();

    final fieldFinder = find.byKey(const ValueKey('approval-pin'));
    expect(tester.widget<TextField>(fieldFinder).focusNode!.hasFocus, isTrue);

    await tester.tap(find.text('1'));
    await tester.pump();
    await tester.tap(find.text('9'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.backspace_outlined)); // the erase key is drawn, not typed
    await tester.pump();
    expect(tester.widget<TextField>(fieldFinder).controller!.text, '1');
    expect(tester.widget<TextField>(fieldFinder).focusNode!.hasFocus, isTrue);

    await tester.tap(find.text('2'));
    await tester.pump();
    await tester.tap(find.text('3'));
    await tester.pump();
    await tester.tap(find.text('4'));
    await tester.pumpAndSettle();

    expect(submitted, '1234');
  });

  testWidgets('M3 Expressive palettes, DisplayDialog swatches, spring curves, and polygon shape morphing', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
    expect(settings.themePalette, 'indigo');

    // All 5 M3E palettes build distinct expressive schemes in light and dark modes.
    final primaries = <Color>{};
    for (final key in Settings.paletteChoices.keys) {
      final light = PosTheme.light(palette: key);
      final dark = PosTheme.dark(palette: key);
      primaries.add(light.colorScheme.primary);
      expect(light.colorScheme.primary, isNot(dark.colorScheme.primary));
    }
    expect(primaries.length, Settings.paletteChoices.length);

    // PosSpringCurve satisfies strict f(0)=0, f(1)=1 endpoints with authentic spatial overshoot in between.
    expect(PosMotion.fastSpatial.transform(0.0), 0.0);
    expect(PosMotion.fastSpatial.transform(1.0), 1.0);
    final midSamples = [for (var i = 1; i < 40; i++) PosMotion.fastSpatial.transform(i / 40)];
    expect(midSamples.any((v) => v > 1.0), isTrue);

    // MorphPolygonBorder lerps smoothly with CircleBorder and other ExpressiveShape polygons.
    const cookie = MorphPolygonBorder(ExpressiveShape.cookie8);
    final morphed = cookie.lerpFrom(const CircleBorder(), 0.5);
    expect(morphed, isA<MorphPolygonBorder>());
    final path = morphed!.getOuterPath(const Rect.fromLTWH(0, 0, 48, 48));
    expect(path.getBounds().width, greaterThan(40));

    // DisplayDialog renders palette swatches and persists themePalette immediately on tap.
    final hub = Hub();
    final api = PosApi(settings, client: MockClient(hub.handle));
    final session = Session(api);
    await session.signInWithPin('t1', '1234');

    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(palette: settings.themePalette),
        home: Scaffold(
          body: DisplayDialog(session: session, settings: settings),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('display:theme')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('theme-palette:emerald')));
    await tester.pumpAndSettle();
    expect(settings.themePalette, 'emerald');
    // The palette picked is the one with the scalloped edge and a ring round it, its name in bold. No tick
    // is drawn on the colour (docs/one-look.md, "A picked button is lit, with no tick").
    MorphPolygonBorder edge(String palette) =>
        (tester
                        .widget<AnimatedContainer>(
                          find.descendant(
                            of: find.byKey(ValueKey('theme-palette:$palette')),
                            matching: find.byType(AnimatedContainer),
                          ),
                        )
                        .decoration!
                    as ShapeDecoration)
                .shape
            as MorphPolygonBorder;
    expect((edge('emerald').shape, edge('emerald').side.width), (ExpressiveShape.cookie8, 2));
    expect((edge('ocean').shape, edge('ocean').side.width), (ExpressiveShape.circle, 0));
    expect(
      find.descendant(of: find.byKey(const ValueKey('display:theme')), matching: find.byIcon(Icons.check_rounded)),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
