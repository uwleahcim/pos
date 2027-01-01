// A window that is made larger or smaller, and a mouse with a wheel (docs/window-size.md):
//
// - a settings page starts under its bar however short what it shows is, and its chips stay where they are;
// - a screen that was opened follows the window when its size changes;
// - a check keeps the category that is open when its window goes from side by side to two tabs;
// - a mouse's wheel moves a row that runs sideways, and a page's list from beside it.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/between_the_sides.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/opened_from.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/row_card.dart';
import 'package:pos_app/screens/settings_pane.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/tap_focus.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/wheel.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'how_much_fits_test.dart' show table, tablet;
import 'hub.dart' hide table;

Finder key(String name) => find.byKey(ValueKey(name));

/// The window, in points of the screen.
void window(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The app as `main.dart` has it around its screens: what was touched is kept for the screen it opens, and
/// the app's own way of scrolling.
Widget app(Widget home) => MaterialApp(
  theme: PosTheme.light(),
  scrollBehavior: const PosScrollBehavior(),
  builder: (context, child) => OpenedFrom(child: TapTakesFocus(child: child!)),
  home: BetweenTheSides(child: WheelBesideAList(child: home)),
);

/// A home screen with one button, which opens [screen] the way the app opens every screen.
Widget opens(Widget Function() screen) => app(
  Scaffold(
    body: Builder(
      builder: (context) => Align(
        alignment: Alignment.topLeft,
        child: FilledButton(
          onPressed: () => Navigator.of(context).push(PosPageRoute<void>(builder: (_) => screen())),
          child: const Text('Open'),
        ),
      ),
    ),
  ),
);

/// One notch of a mouse's wheel at [at]: down the page for a [by] over nothing, up for one under.
Future<void> wheel(WidgetTester tester, Offset at, {double by = 60}) async {
  final mouse = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(mouse.hover(at));
  await tester.sendEventToBinding(mouse.scroll(Offset(0, by)));
  await tester.pump();
}

double scrolled(WidgetTester tester, Finder scrollable) {
  final state = tester.state<ScrollableState>(
    find.descendant(of: scrollable, matching: find.byType(Scrollable), matchRoot: true).first,
  );
  return state.position.pixels;
}

/// Thirty rows, more than a window shows.
Widget rows({Key? listKey, int count = 30}) => ListView(
  key: listKey,
  children: [for (var i = 0; i < count; i++) SizedBox(height: 60, child: Text('Row $i'))],
);

/// Chips that run on past the side of the screen.
Widget chips({Key? rowKey, int count = 30}) => SingleChildScrollView(
  key: rowKey,
  scrollDirection: Axis.horizontal,
  child: Row(
    children: [
      for (var i = 0; i < count; i++)
        Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(width: 90, height: 40, child: Text('Chip $i')),
        ),
    ],
  ),
);

void main() {
  group('a settings page starts under its bar', () {
    Settings fresh() {
      SharedPreferences.setMockInitialValues({});
      return Settings(device: '', endpoints: []);
    }

    testWidgets('on a phone the chips stay where they are whichever one is picked, and the page under them '
        'starts at the top', (tester) async {
      window(tester, const Size(440, 956));
      await tester.pumpWidget(app(SettingsScreen(settings: fresh(), firstRun: true)));
      await tester.pumpAndSettle();
      final all = tester.getRect(key('settings-chip:all'));
      final bar = tester.getRect(find.byType(AppBar));
      expect(all.top, lessThan(bar.bottom + 20), reason: 'the chips are under the bar with everything shown');

      await tester.tap(key('settings-chip:network'));
      await tester.pumpAndSettle();
      expect(find.text('Print relay'), findsNothing, reason: 'one part of the page shows: far less than a screen');
      expect(tester.getRect(key('settings-chip:all')), all, reason: 'a short page does not move its chips');
      final heading = tester.getRect(find.text('Terminal & network').last);
      expect(heading.top, lessThan(all.bottom + 40), reason: 'and starts right under them, not in the middle');

      await tester.tap(key('settings-chip:all'));
      await tester.pumpAndSettle();
      expect(tester.getRect(key('settings-chip:all')), all);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('any page in the pane: a list that takes only the height of its rows starts at the top, under '
        'chips that stand at the top', (tester) async {
      final anchors = [GlobalKey(), GlobalKey()];
      Widget pane(Size size, {bool chips = true}) {
        window(tester, size);
        return app(
          Scaffold(
            body: SettingsTwoPane(
              categories: [
                SettingsCategory(id: 'a', label: 'First', icon: Icons.looks_one_outlined, anchor: anchors[0]),
                SettingsCategory(id: 'b', label: 'Second', icon: Icons.looks_two_outlined, anchor: anchors[1]),
              ],
              hideRail: !chips,
              selectedCategory: 'a',
              onSelectCategory: (_) {},
              child: const SingleChildScrollView(child: SizedBox(key: ValueKey('rows'), height: 120)),
            ),
          ),
        );
      }

      for (final size in [const Size(440, 956), const Size(700, 900)]) {
        await tester.pumpWidget(pane(size));
        expect(tester.getRect(key('settings-chip:all')).top, lessThan(20), reason: '$size: the chips are at the top');
        expect(tester.getRect(key('rows')).top, 52, reason: '$size: the rows start under the chips');
        // (with the sections not named, as while a search's results stand there)
        await tester.pumpWidget(pane(size, chips: false));
        expect(tester.getRect(key('rows')).top, 0, reason: '$size: with no chips the rows start at the top');
      }
      await tester.pumpWidget(pane(const Size(1200, 900)));
      expect(tester.getRect(key('rows')).top, 0, reason: 'beside the rail the rows start at the top');
      expect(tester.getRect(key('settings-nav:all')).top, lessThan(40));
    });

    testWidgets('the page is the same one beside the rail and without it: where it was scrolled to, and what was '
        'typed on it', (tester) async {
      final anchors = [GlobalKey(), GlobalKey()];
      Widget pane({required bool searching}) => app(
        Scaffold(
          body: SettingsTwoPane(
            categories: [
              SettingsCategory(id: 'a', label: 'First', icon: Icons.looks_one_outlined, anchor: anchors[0]),
              SettingsCategory(id: 'b', label: 'Second', icon: Icons.looks_two_outlined, anchor: anchors[1]),
            ],
            hideRail: searching,
            onSelectCategory: (_) {},
            child: SingleChildScrollView(
              key: const ValueKey('page'),
              child: Column(
                children: [
                  const SizedBox(height: 300),
                  const TextField(),
                  for (var i = 0; i < 30; i++) SizedBox(height: 60, child: Text('Row $i')),
                ],
              ),
            ),
          ),
        ),
      );
      const wide = Size(1200, 900), narrow = Size(440, 956);
      window(tester, wide);
      await tester.pumpWidget(pane(searching: false));
      await tester.enterText(find.byType(TextField), 'typed');
      await tester.drag(key('page'), const Offset(0, -200));
      await tester.pumpAndSettle();
      final was = scrolled(tester, key('page'));
      expect(was, greaterThan(100));
      for (final (size, searching) in [(wide, true), (wide, false), (narrow, false), (narrow, true), (wide, false)]) {
        window(tester, size);
        await tester.pumpWidget(pane(searching: searching));
        await tester.pumpAndSettle();
        expect(scrolled(tester, key('page')), was, reason: '$size, searching: $searching');
        expect(find.text('typed'), findsOne, reason: '$size, searching: $searching');
      }
    });

    testWidgets('its list is as tall as the page, so the wheel moves it wherever under the chips the mouse is', (
      tester,
    ) async {
      window(tester, const Size(700, 900));
      await tester.pumpWidget(app(SettingsScreen(settings: fresh(), firstRun: true)));
      await tester.pumpAndSettle();
      await tester.tap(key('settings-chip:network'));
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(SingleChildScrollView).first);
      final page = tester.getRect(find.byType(SettingsTwoPane));
      expect(list.bottom, page.bottom, reason: 'the list ends where the page does, not where its rows do');
      expect(list.top, page.top + 52, reason: 'and starts under the chips');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Location and the list of reports start at the top as well, on a phone and on a Mac', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
      final api = PosApi(settings, client: MockClient(Hub().handle));
      for (final size in [const Size(440, 956), const Size(760, 640), const Size(1440, 900)]) {
        window(tester, size);
        for (final (screen, first) in [
          (LocationSettingsScreen(api: api, token: 'tok-admin', device: 't1') as Widget, 'ops'),
          (ReportsHubScreen(api: api, token: 'tok-admin', device: 't1'), 'live'),
          (SettingsScreen(settings: settings, api: api), 'network'),
        ]) {
          await tester.pumpWidget(app(screen));
          await tester.pumpAndSettle();
          final wide = size.width >= 840;
          final pick = key(wide ? 'settings-nav:$first' : 'settings-chip:$first');
          final before = tester.getRect(pick);
          final bar = tester.getRect(find.byType(AppBar));
          final top = tester.getRect(key(wide ? 'settings-nav:all' : 'settings-chip:all')).top;
          expect(top, lessThan(bar.bottom + 40), reason: '$size: the sections are named under the bar');
          await tester.tap(pick);
          await tester.pumpAndSettle();
          expect(tester.getRect(pick), before, reason: '$size: a section picked does not move its own button');
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  group('a screen that was opened follows the window', () {
    Widget settingsPage() {
      SharedPreferences.setMockInitialValues({});
      return SettingsScreen(
        settings: Settings(device: 't1', endpoints: ['http://hub:8000']),
      );
    }

    testWidgets('one that came out of the button touched to open it is as large as the window, whatever the '
        'window was when it opened', (tester) async {
      window(tester, const Size(1000, 700));
      await tester.pumpWidget(opens(settingsPage));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.ancestor(of: find.byType(SettingsScreen), matching: find.byType(ClipRRect)),
        findsWidgets,
        reason: 'it came out of the button (docs/motion.md)',
      );
      expect(tester.getRect(find.byType(SettingsScreen)), const Rect.fromLTWH(0, 0, 1000, 700));
      expect(key('settings-nav:network'), findsOneWidget, reason: 'wide: the sections are a rail at the side');

      tester.view.physicalSize = const Size(700, 500);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(SettingsScreen)), const Rect.fromLTWH(0, 0, 700, 500));
      expect(key('settings-chip:network'), findsOneWidget, reason: 'narrow: they are chips over the page');
      expect(
        tester.getRect(find.byType(SingleChildScrollView).last).bottom,
        lessThanOrEqualTo(500),
        reason: 'and the list ends inside the window, so its last row can be reached',
      );

      tester.view.physicalSize = const Size(1400, 900);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(SettingsScreen)), const Rect.fromLTWH(0, 0, 1400, 900));
      expect(key('settings-nav:network'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('going back after the window changed, it still goes into its button', (tester) async {
      window(tester, const Size(1000, 700));
      await tester.pumpWidget(opens(settingsPage));
      final button = tester.getRect(find.widgetWithText(FilledButton, 'Open'));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(700, 500);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final edges = tester.getRect(
        find.ancestor(of: find.byType(SettingsScreen), matching: find.byType(ClipRRect)).first,
      );
      expect(edges.width, lessThan(350), reason: 'well on its way back in');
      expect(edges.left, lessThan(button.right), reason: 'towards the button, at the top left');
      expect(edges.top, lessThan(button.bottom));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one nothing was touched for follows the window too', (tester) async {
      window(tester, const Size(1000, 700));
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: navigator, theme: PosTheme.light(), home: const Scaffold()));
      navigator.currentState!.push(PosPageRoute<void>(builder: (_) => const Scaffold(key: ValueKey('opened'))));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(600, 420);
      await tester.pumpAndSettle();
      expect(tester.getRect(key('opened')), const Rect.fromLTWH(0, 0, 600, 420));
    });
  });

  group('a mouse\'s wheel moves a row that runs sideways', () {
    testWidgets('over the row the wheel moves it, to its end and back; a finger still swipes it', (tester) async {
      window(tester, const Size(500, 600));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                chips(rowKey: const ValueKey('row')),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      final over = tester.getCenter(key('row'));
      expect(scrolled(tester, key('row')), 0);
      await wheel(tester, over);
      expect(scrolled(tester, key('row')), 60, reason: 'a notch down the page is a notch along the row');
      await wheel(tester, over, by: 100000);
      final end = scrolled(tester, key('row'));
      expect(end, greaterThan(2000), reason: 'as far as the row goes');
      await wheel(tester, over, by: 60);
      expect(scrolled(tester, key('row')), end, reason: 'and no further');
      await wheel(tester, over, by: -120);
      expect(scrolled(tester, key('row')), end - 120, reason: 'a notch up the page comes back along it');
      await tester.drag(key('row'), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(scrolled(tester, key('row')), lessThan(end - 250));
    });

    testWidgets('the chips over a settings page are such a row', (tester) async {
      SharedPreferences.setMockInitialValues({});
      window(tester, const Size(440, 956));
      await tester.pumpWidget(
        app(
          SettingsScreen(
            settings: Settings(device: '', endpoints: []),
            firstRun: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final last = key('settings-chip:phone');
      expect(tester.getRect(last).left, greaterThan(440), reason: 'the last chip is off the side of a phone');
      final strip = find.ancestor(of: key('settings-chip:all'), matching: find.byType(SingleChildScrollView)).first;
      final page = scrolled(tester, find.byType(SingleChildScrollView).first);
      for (var i = 0; i < 20; i++) {
        await wheel(tester, tester.getCenter(strip));
      }
      await tester.pumpAndSettle();
      expect(tester.getRect(last).right, lessThanOrEqualTo(440), reason: 'the wheel brought it into sight');
      expect(scrolled(tester, find.byType(SingleChildScrollView).first), page, reason: 'the page under stayed');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a row in a list: the list takes the wheel while it has somewhere to go, then the row does', (
      tester,
    ) async {
      window(tester, const Size(500, 600));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: ListView(
              key: const ValueKey('list'),
              children: [
                chips(rowKey: const ValueKey('row')),
                for (var i = 0; i < 12; i++) SizedBox(height: 60, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      );
      final over = tester.getCenter(key('row'));
      await wheel(tester, over, by: 20);
      expect(scrolled(tester, key('list')), 20, reason: 'a page scrolled past a row is not caught by it');
      expect(scrolled(tester, key('row')), 0);
      await wheel(tester, over - const Offset(0, 20), by: -20);
      expect(scrolled(tester, key('list')), 0);
      // at the top the list has nowhere to go for a notch up: the row under the mouse has not either
      await wheel(tester, over, by: -60);
      expect(scrolled(tester, key('list')), 0);
      expect(scrolled(tester, key('row')), 0);
      // a list that shows all of its rows moves for nothing: the wheel is the row's
      await tester.pumpWidget(
        app(
          Scaffold(
            body: ListView(
              key: const ValueKey('list'),
              children: [
                chips(rowKey: const ValueKey('row')),
                const SizedBox(height: 60, child: Text('Row')),
              ],
            ),
          ),
        ),
      );
      await wheel(tester, tester.getCenter(key('row')));
      expect(scrolled(tester, key('row')), 60);
      expect(scrolled(tester, key('list')), 0);
    });

    testWidgets('with Shift held the row moves as it always did, and once only', (tester) async {
      window(tester, const Size(500, 600));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(children: [chips(rowKey: const ValueKey('row'))]),
          ),
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await wheel(tester, tester.getCenter(key('row')));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(scrolled(tester, key('row')), 60);
    });

    testWidgets('a trackpad, which has a sideways of its own, moves no row with an up or a down', (tester) async {
      window(tester, const Size(500, 600));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(children: [chips(rowKey: const ValueKey('row'))]),
          ),
        ),
      );
      final pad = TestPointer(1, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(pad.hover(tester.getCenter(key('row'))));
      await tester.sendEventToBinding(pad.scroll(const Offset(0, 60)));
      await tester.pump();
      expect(scrolled(tester, key('row')), 0);
      await tester.sendEventToBinding(pad.scroll(const Offset(60, 0)));
      await tester.pump();
      expect(scrolled(tester, key('row')), 60);
    });

    testWidgets('a box with more typed in it than it shows is not such a row: the page under it moves', (tester) async {
      window(tester, const Size(500, 600));
      final typed = TextEditingController(text: 'a very long line of words ' * 20);
      addTearDown(typed.dispose);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: ListView(
              key: const ValueKey('list'),
              children: [
                TextField(key: const ValueKey('box'), controller: typed),
                for (var i = 0; i < 12; i++) SizedBox(height: 60, child: Text('Row $i')),
              ],
            ),
          ),
        ),
      );
      final box = tester.getCenter(key('box'));
      await wheel(tester, box, by: 20);
      expect(scrolled(tester, key('list')), 20);
      await wheel(tester, box - const Offset(0, 20), by: -20);
      await wheel(tester, box, by: -60);
      expect(scrolled(tester, key('box')), 0, reason: 'at the list\'s top the words in the box stay as well');
    });

    testWidgets('pages turned one at a time are not moved a little by a notch', (tester) async {
      window(tester, const Size(500, 600));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: PageView(key: const ValueKey('pages'), children: const [Text('One'), Text('Two'), Text('Three')]),
          ),
        ),
      );
      await wheel(tester, const Offset(250, 300));
      await tester.pumpAndSettle();
      expect(scrolled(tester, key('pages')), 0);
      expect(find.text('One'), findsOneWidget);
    });
  });

  group('a mouse\'s wheel beside a page\'s list moves the list', () {
    /// A list in a column in the middle of a wide window, under a bar, as most of the app's pages are.
    Widget column({Widget? beside, Widget? under}) => Scaffold(
      appBar: AppBar(title: const Text('A page')),
      body: Row(
        children: [
          ?beside,
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: rows(listKey: const ValueKey('list')),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: under,
    );

    testWidgets('in the empty ground on either side of the column', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(app(column()));
      final list = tester.getRect(key('list'));
      expect(list.left, 400, reason: 'the list is a column in the middle');
      await wheel(tester, Offset(60, list.center.dy));
      expect(scrolled(tester, key('list')), 60, reason: 'left of it');
      await wheel(tester, Offset(1150, list.center.dy));
      expect(scrolled(tester, key('list')), 120, reason: 'right of it');
      await wheel(tester, Offset(60, list.center.dy), by: -120);
      expect(scrolled(tester, key('list')), 0, reason: 'and back up');
      await wheel(tester, Offset(60, list.center.dy), by: -60);
      expect(scrolled(tester, key('list')), 0, reason: 'at its top a notch up moves nothing');
    });

    testWidgets('over the list itself the wheel moves it once, as it always did', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(app(column()));
      await wheel(tester, tester.getCenter(key('list')));
      expect(scrolled(tester, key('list')), 60);
    });

    testWidgets('over the bar at the top or a bar at the bottom nothing moves', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(app(column(under: const SizedBox(height: 60, child: Text('Save')))));
      await wheel(tester, const Offset(60, 20));
      expect(scrolled(tester, key('list')), 0);
      await wheel(tester, const Offset(60, 680));
      expect(scrolled(tester, key('list')), 0);
    });

    testWidgets('over a rail of sections beside the list', (tester) async {
      SharedPreferences.setMockInitialValues({});
      window(tester, const Size(1440, 900));
      await tester.pumpWidget(
        opens(
          () => SettingsScreen(
            settings: Settings(device: 't1', endpoints: []),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final list = find.byType(SingleChildScrollView).last;
      expect(scrolled(tester, list), 0);
      await wheel(tester, tester.getCenter(key('settings-nav:printing')));
      expect(scrolled(tester, list), 60, reason: 'the mouse rests on the section just clicked: the page moves');
      await wheel(tester, const Offset(30, 500));
      expect(scrolled(tester, list), 120, reason: 'and in the window\'s margin');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('on a page with two lists the wheel moves only the one the mouse is over', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Row(
              children: [
                SizedBox(width: 300, child: rows(listKey: const ValueKey('left'))),
                const SizedBox(width: 300),
                SizedBox(width: 300, child: rows(listKey: const ValueKey('right'))),
              ],
            ),
          ),
        ),
      );
      await wheel(tester, const Offset(450, 300));
      expect(scrolled(tester, key('left')), 0, reason: 'between two lists nothing says which was meant');
      expect(scrolled(tester, key('right')), 0);
      await wheel(tester, const Offset(150, 300));
      expect(scrolled(tester, key('left')), 60);
      expect(scrolled(tester, key('right')), 0);
    });

    testWidgets('over a row of chips that is at its end the list is left alone', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Row(
              children: [
                SizedBox(width: 300, child: chips(rowKey: const ValueKey('row'), count: 2)),
                Expanded(child: rows(listKey: const ValueKey('list'))),
              ],
            ),
          ),
        ),
      );
      await wheel(tester, tester.getCenter(key('row')));
      expect(scrolled(tester, key('list')), 0);
    });

    testWidgets('over something that takes the wheel for itself (a map that grows with it) the list is left '
        'alone', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Row(
              children: [
                const SizedBox(
                  width: 600,
                  height: 600,
                  child: TakesTheWheel(
                    child: ColoredBox(key: ValueKey('map'), color: Colors.green),
                  ),
                ),
                Expanded(child: rows(listKey: const ValueKey('list'))),
              ],
            ),
          ),
        ),
      );
      await wheel(tester, tester.getCenter(key('map')));
      expect(scrolled(tester, key('list')), 0);
    });

    testWidgets('a part of the page that is put away is no list, and a box over the page keeps the wheel off it', (
      tester,
    ) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Row(
              children: [
                const SizedBox(width: 300),
                SizedBox(width: 300, child: rows(listKey: const ValueKey('list'))),
                Offstage(
                  child: SizedBox(width: 300, child: rows(listKey: const ValueKey('away'))),
                ),
              ],
            ),
          ),
        ),
      );
      await wheel(tester, const Offset(100, 300));
      expect(scrolled(tester, key('list')), 60, reason: 'the list put away does not count as a second one');
      unawaited(
        showDialog<void>(
          context: tester.element(key('list')),
          builder: (_) => const AlertDialog(title: Text('A box')),
        ),
      );
      await tester.pumpAndSettle();
      await wheel(tester, const Offset(100, 300));
      expect(scrolled(tester, key('list')), 60, reason: 'under a box the page stays');
    });

    testWidgets('every screen the app pushes has it', (tester) async {
      window(tester, const Size(1200, 700));
      await tester.pumpWidget(
        opens(
          () => Scaffold(
            body: Center(
              child: SizedBox(width: 400, child: rows(listKey: const ValueKey('list'))),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await wheel(tester, const Offset(60, 300));
      expect(scrolled(tester, key('list')), 60);
    });
  });

  group('a check keeps what is open when its window changes', () {
    testWidgets('the open category stays open from side by side to two tabs and back', (tester) async {
      final t = await terminal(tester);
      window(tester, tablet);
      t.hub.orders.add(table(1));
      await pumpOrdersOn(tester, t, theme: PosTheme.light());
      await tester.tap(find.byType(RowCard).first);
      await tester.pumpAndSettle();
      expect(find.text('Menu'), findsNothing, reason: 'the check and the menu side by side');
      await tester.tap(key('s:dinner/apps'));
      await tester.pumpAndSettle();
      expect(key('e:dinner:1:EGGROLL'), findsOneWidget);

      window(tester, const Size(700, 520));
      await tester.pumpAndSettle();
      expect(find.text('Menu'), findsOneWidget, reason: 'two tabs in a narrow window');
      expect(key('e:dinner:1:EGGROLL'), findsOneWidget, reason: 'the category that was open is still open');

      window(tester, tablet);
      await tester.pumpAndSettle();
      expect(find.text('Menu'), findsNothing);
      expect(key('e:dinner:1:EGGROLL'), findsOneWidget);
      await stop(tester);
    });
  });
}
