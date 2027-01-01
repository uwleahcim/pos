import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/screens/adjustments_screen.dart';
import 'package:pos_app/screens/check_history_screen.dart';
import 'package:pos_app/screens/contests_screen.dart';
import 'package:pos_app/screens/day_report_screen.dart';
import 'package:pos_app/screens/dishes_screen.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/floor_editor.dart';
import 'package:pos_app/screens/food_cost_categories_screen.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/kitchen_times_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/logbook_screen.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/online_orders_screen.dart';
import 'package:pos_app/screens/orders_ahead_screen.dart';
import 'package:pos_app/screens/points_by_hand_dialog.dart';
import 'package:pos_app/screens/prep_list_screen.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';
import 'package:pos_app/screens/print_layouts_screen.dart';
import 'package:pos_app/screens/print_log_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';
import 'package:pos_app/screens/restaurant_details_screen.dart';
import 'package:pos_app/screens/runs_screen.dart';
import 'package:pos_app/screens/sales_screen.dart';
import 'package:pos_app/screens/shift_notes_screen.dart';
import 'package:pos_app/screens/suggestions_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/time_clock_screen.dart';
import 'package:pos_app/screens/today_screen.dart';
import 'package:pos_app/screens/waste_screen.dart';
import 'package:pos_app/screens/who_paid.dart';

import 'back_by_itself_test.dart' show findTheHub, loseTheHub;
import 'catering_test.dart' show week;
import 'hub.dart';
import 'option_cost_test.dart' show optionsCatalog;
import 'reading_nothing_failed_test.dart' show slowTerminal;

/// A place the hub could not fill is drawn one way on every screen (docs/one-look.md, "A place the hub
/// could not fill"): the sign of a hub that is away, the words, and Try again outlined under them. Before,
/// it was drawn five ways: a column of its own on a dozen screens, with the words in red on two and a
/// filled button on one; a report's own; the sign and words with no way to ask again on four.

Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));

Iterable<File> sources() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

/// What stands between the brackets of each [call] in [source], up to the bracket that closes it.
Iterable<String> inside(String source, String call) sync* {
  for (final match in call.allMatches(source)) {
    var depth = 1, at = match.end;
    while (depth > 0 && at < source.length) {
      final c = source[at++];
      if (c == '(') depth++;
      if (c == ')') depth--;
    }
    yield source.substring(match.end, at);
  }
}

void main() {
  group('A place the hub could not fill', () {
    testWidgets('says so in its middle under the sign of a hub that is away, with Try again outlined under it', (
      tester,
    ) async {
      var asked = 0;
      await show(
        tester,
        NotRead.because(
          const Unread('The report could not be read.'),
          wordsKey: const ValueKey('report-error'),
          onAgain: () => asked++,
        ),
      );
      final middle = tester.widget<MiddleWords>(find.byType(MiddleWords));
      expect(middle.icon, Icons.cloud_off_outlined);
      expect(middle.snug, isFalse);
      expect(tester.widget<Text>(find.byKey(const ValueKey('report-error'))).data, 'The report could not be read.');
      expect(find.widgetWithText(OutlinedButton, 'Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(asked, 1);
    });

    testWidgets('a hub too old to have it gets the sign of an update, and no button where asking again is no use', (
      tester,
    ) async {
      await show(
        tester,
        NotRead.because(const Unread('This hub is older than the report. Update it first.', older: true)),
      );
      expect(tester.widget<MiddleWords>(find.byType(MiddleWords)).icon, Icons.system_update_alt);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('in a dialog it is as tall as what it says', (tester) async {
      await show(tester, NotRead.because(const Unread('The dishes could not be read.'), onAgain: () {}, snug: true));
      expect(tester.widget<MiddleWords>(find.byType(MiddleWords)).snug, isTrue);
      expect(tester.getSize(find.byType(MiddleWords)).height, lessThan(300));
    });
  });

  // Three boxes each kept their own height while the hub was asked again, or did not: now one piece does.
  group('A box the hub could not fill', () {
    /// A box as its screen builds it: [words] is null while the hub is asked.
    Future<void> box(WidgetTester tester, String? words, {PosTransport? api, VoidCallback? onAgain}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: PosTheme.light(),
            builder: (context, child) => api == null ? child! : HubLink(api: api, child: child!),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: BoxNotRead(
                    why: words == null ? null : Unread(words),
                    saidKey: const ValueKey('said'),
                    onAgain: onAgain ?? () {},
                  ),
                ),
              ),
            ),
          ),
        );
    Size size(WidgetTester tester) => tester.getSize(find.byType(BoxNotRead));

    testWidgets('shows the reading mark, then why with Try again; asked again it stays as tall as it was', (
      tester,
    ) async {
      var asked = 0;
      await box(tester, null);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(find.byType(NotRead), findsNothing);

      await box(tester, 'What is sold out could not be read. The hub is not answering.', onAgain: () => asked++);
      final said = tester.widget<NotRead>(find.byKey(const ValueKey('said')));
      expect((said.snug, said.words), (true, 'What is sold out could not be read. The hub is not answering.'));
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
      expect(asked, 1);
      final tall = size(tester);

      await box(tester, null, onAgain: () => asked++);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(size(tester), tall, reason: 'nothing moves under the finger that pressed');
      expect(find.byKey(const ValueKey('said')), findsNothing);
      expect(find.text('Try again').hitTestable(), findsNothing);
      expect(find.bySemanticsLabel(RegExp('could not be read')), findsNothing, reason: 'nor are they read out');
      await box(tester, null, onAgain: () => asked++);
      expect(size(tester), tall, reason: 'nor where the box is drawn again meanwhile');

      await box(tester, 'What is sold out could not be read. The hub is not answering.');
      expect(size(tester), tall);
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
    });

    testWidgets('asks by itself when a hub answers again, and not a second time while it is being asked', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      await loseTheHub(t, slow);
      final asked = <String>[];
      await box(tester, 'What is sold out could not be read.', api: t.api, onAgain: () => asked.add('said'));
      // somebody pressed Try again just before the hub came back
      await box(tester, null, api: t.api, onAgain: () => asked.add('asking'));
      await findTheHub(t, slow);
      expect(asked, isEmpty);
      await loseTheHub(t, slow);
      await box(tester, 'What is sold out could not be read.', api: t.api, onAgain: () => asked.add('said'));
      await findTheHub(t, slow);
      expect(asked, ['said']);
    });
  });

  // A guest's visits and a print's paper stand in a row that is opened: there is no middle to say it in.
  group('A row the hub could not fill', () {
    testWidgets('says so in its line with Try again beside it, and asks by itself like every such place', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      await loseTheHub(t, slow);
      var asked = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: Scaffold(
            body: ListView(
              children: [
                NotRead.line(
                  const Unread('The visits could not be read. The hub is not answering.'),
                  wordsKey: const ValueKey('said'),
                  onAgain: () => asked++,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(MiddleWords), findsNothing);
      final said = find.byKey(const ValueKey('said')), again = find.widgetWithText(TextButton, 'Try again');
      expect(tester.widget<Text>(said).data, 'The visits could not be read. The hub is not answering.');
      expect(tester.getCenter(again).dy, moreOrLessEquals(tester.getCenter(said).dy, epsilon: 1));
      expect(tester.getTopLeft(again).dx, greaterThanOrEqualTo(tester.getTopRight(said).dx));
      expect(tester.getSize(find.byType(NotRead)).height, lessThan(60));
      await tester.tap(again);
      expect(asked, 1);
      await findTheHub(t, slow);
      expect(asked, 2);
    });
  });

  // Orders ahead, a day's prep list and the runs ask the hub again every two seconds, so they said only "The
  // hub is not answering." and left it at that. Every other such place has the button.
  group('A list that comes back by itself has the way to ask now as well', () {
    final lists = <(String, String, Widget Function(Terminal))>[
      ('the orders ahead', '/orders/ahead', (t) => OrdersAheadScreen(api: t.api, onOpen: (_) async {})),
      ('a prep list', '/orders/ahead/prep', (t) => PrepListScreen(api: t.api, day: '2026-12-05', heading: 'Tomorrow')),
      ('the runs', '/deliveries/runs', (t) => RunsScreen(api: t.api, session: t.session)),
    ];
    for (final (name, path, screen) in lists) {
      testWidgets('$name: Try again shows the reading mark, asks, and the list comes', (tester) async {
        final (t, slow) = await slowTerminal(tester, (url) => url.path == path);
        t.hub
          ..ahead = week()
          ..prep = {};
        slow.away = (url) => url.path == path;
        await tester.pumpWidget(MaterialApp(home: screen(t)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<NotRead>(find.byType(NotRead)).words,
          endsWith(' could not be read. The hub is not answering.'),
        );
        final again = find.widgetWithText(OutlinedButton, 'Try again');
        expect(again, findsOneWidget);

        slow.away = (_) => false;
        slow.hold();
        await tester.tap(again);
        await tester.pump();
        expect(find.byType(NotRead), findsNothing, reason: 'it is asking: the words of the last try are gone');
        expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
        slow.answer();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
        expect(find.byType(NotRead), findsNothing);
        await stop(tester);
      });
    }
  });

  // A list that asks by itself went on saying the hub's refusal while it asked again at a press.
  group('A list a hub would not give', () {
    testWidgets('the print log: Try again shows the reading mark, and the words come back if it will not', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/print/log');
      slow.refuse = (url) => url.path == '/print/log' ? turnedAway(403, 'This PIN may not read the print log.') : null;
      await tester.pumpWidget(
        MaterialApp(
          home: PrintLogScreen(api: t.api, token: 'tok'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<NotRead>(find.byType(NotRead)).words, 'Only a manager reads the print log.');

      slow.hold();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
      await tester.pump();
      expect(find.byType(NotRead), findsNothing, reason: 'it is asking: the words of the last try are gone');
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<NotRead>(find.byType(NotRead)).words, 'Only a manager reads the print log.');
      await stop(tester);
    });
  });

  // The menu editor said the hub's words alone in its middle, with the way to read again only in the bar,
  // and went on saying them while it read again.
  group('The menu editor', () {
    testWidgets('a menu no hub gave says so with Try again, which shows the reading mark and reads it', (tester) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path == '/admin/menu');
      t.hub.adminMenu = optionsCatalog();
      slow.away = (url) => url.path == '/admin/menu';
      tester.view.physicalSize = const Size(1400, 1000);
      await tester.pumpWidget(
        MaterialApp(
          home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.widget<NotRead>(find.byType(NotRead)).words,
        'The menu could not be read. The hub is not answering.',
      );
      final again = find.widgetWithText(OutlinedButton, 'Try again');
      expect(again, findsOneWidget);

      slow.away = (_) => false;
      slow.hold();
      await tester.tap(again);
      await tester.pump();
      expect(find.byType(NotRead), findsNothing, reason: 'it is asking: the words of the last try are gone');
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byType(NotRead), findsNothing);
      expect(find.textContaining('revision '), findsOneWidget);
      await stop(tester);
    });
  });

  // Each of these drew a failed read its own way before: red words, a filled button, a button at the top, no
  // button at all. Now each is the one piece, and a press on Try again shows at once that the hub is asked.
  group('A screen no hub answered', () {
    final screens = <(String, Widget Function(Terminal))>[
      ('Sales', (t) => SalesScreen(api: t.api, token: 'tok')),
      ('Today', (t) => TodayScreen(api: t.api, token: 'tok')),
      ('Voids and comps', (t) => AdjustmentsScreen(api: t.api, token: 'tok')),
      ("A check's history", (t) => CheckHistoryScreen(api: t.api, token: 'tok', orderId: 'o1')),
      ('The day report', (t) => DayReportScreen(api: t.api, token: 'tok')),
      ('The time clock', (t) => TimeClockScreen(api: t.api, token: 'tok')),
      ('Notes for the shift', (t) => ShiftNotesScreen(api: t.api, device: 't1', token: 'tok')),
      ("The manager's log", (t) => LogbookScreen(api: t.api, token: 'tok', device: 't1')),
      ('Contests', (t) => ContestsScreen(api: t.api, device: 't1', token: 'tok')),
      ('Location settings', (t) => LocationSettingsScreen(api: t.api, token: 'tok')),
      ('Printers', (t) => PrintersScreen(api: t.api, token: 'tok')),
      ('Ticket and bill layouts', (t) => PrintLayoutsScreen(api: t.api, token: 'tok')),
      ('Restaurant details', (t) => RestaurantDetailsScreen(api: t.api, token: 'tok')),
      ('Food cost by category', (t) => FoodCostCategoriesScreen(api: t.api, token: 'tok', aim: const FoodCostAim())),
      ('The floor editor', (t) => FloorEditorScreen(api: t.api, token: 'tok')),
      ('The waste log', (t) => WasteScreen(api: t.api, staffId: 's3', token: 'tok')),
      ('Points by hand', (t) => PointsByHandScreen(api: t.api, token: 'tok')),
      ('The menu editor', (t) => MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok')),
      ('Orders ahead', (t) => OrdersAheadScreen(api: t.api, onOpen: (_) async {})),
      ('A prep list', (t) => PrepListScreen(api: t.api, day: '2026-12-05', heading: 'Tomorrow')),
      ('Runs', (t) => RunsScreen(api: t.api, session: t.session)),
      // the other reports, which a report's own piece drew
      ('Suggestions', (t) => SuggestionsScreen(api: t.api, token: 'tok')),
      ('Online orders', (t) => OnlineOrdersScreen(api: t.api)),
      ('Guests', (t) => GuestsScreen(api: t.api, token: 'tok')),
      ('Who paid', (t) => WhoPaidScreen(api: t.api, token: 'tok')),
      ('Dishes', (t) => DishesScreen(api: t.api, token: 'tok')),
      ('Kitchen times', (t) => KitchenTimesScreen(api: t.api, token: 'tok')),
      ('Price changes', (t) => PriceChangesScreen(api: t.api, token: 'tok')),
      ('Prices ahead', (t) => PricesAheadScreen(api: t.api, token: () => 'tok')),
      ('The print log', (t) => PrintLogScreen(api: t.api, token: 'tok')),
    ];
    for (final (name, screen) in screens) {
      testWidgets('$name: says so the one way, and Try again shows that it is reading', (tester) async {
        final (t, slow) = await slowTerminal(tester, (_) => true);
        slow.away = (_) => true;
        await tester.pumpWidget(MaterialApp(home: screen(t)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final said = tester.widget<NotRead>(find.byType(NotRead));
        expect(said.older, isFalse, reason: 'no hub answered: none can be too old');
        expect(said.words, endsWith(' could not be read. The hub is not answering.'));
        expect(
          find.descendant(of: find.byType(NotRead), matching: find.byIcon(Icons.cloud_off_outlined)),
          findsOneWidget,
        );
        final again = find.descendant(
          of: find.byType(NotRead),
          matching: find.widgetWithText(OutlinedButton, 'Try again'),
        );
        expect(again, findsOneWidget);

        slow.away = (_) => false;
        slow.hold();
        await tester.tap(again);
        await tester.pump();
        expect(find.byType(NotRead), findsNothing, reason: 'it is asking: the words of the last try are gone');
        expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget, reason: 'and the reading mark says so');
        slow.answer();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await stop(tester);
      });
    }
  });

  // Two screens learned that the hub is too old for them and drew it as any other failure.
  group('A hub too old for the screen', () {
    testWidgets('the floor editor: the sign of an update, and no button, since it would say the same', (tester) async {
      final t = await terminal(tester);
      t.hub.floorEditor = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FloorEditorScreen(api: t.api, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      final said = tester.widget<NotRead>(find.byType(NotRead));
      expect(said.words, startsWith('This hub is older than the floor editor.'));
      expect(find.descendant(of: find.byType(NotRead), matching: find.byIcon(Icons.system_update_alt)), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsNothing, reason: 'the hub answered: it is not away');
      expect(find.text('Try again'), findsNothing, reason: 'after an update it asks by itself (back_by_itself_test)');
      await stop(tester);
    });

    testWidgets('the floor editor again, with no hub after one too old: the sign of a hub that is away', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.floorEditor = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FloorEditorScreen(api: t.api, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      t.hub.down = true;
      tester.widget<NotRead>(find.byType(NotRead)).onAgain!();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.system_update_alt), findsNothing);
      expect(
        find.descendant(of: find.byType(NotRead), matching: find.byIcon(Icons.cloud_off_outlined)),
        findsOneWidget,
      );
      await stop(tester);
    });

    // These knew a hub too old for them before, and each drew the sign of an update itself.
    final knew = <(String, void Function(Hub), Widget Function(Terminal))>[
      (
        'the notes',
        (hub) => hub.shiftNotes = null,
        (t) => ShiftNotesScreen(api: t.api, device: 't1', staff: t.session.staff),
      ),
      ('the print log', (hub) => hub.printLog = null, (t) => PrintLogScreen(api: t.api, token: 'tok')),
      ('Contests', (hub) => hub.contests = null, (t) => ContestsScreen(api: t.api, device: 't1', token: 'tok')),
      ('the runs', (hub) => hub.runs = null, (t) => RunsScreen(api: t.api, session: t.session)),
      ('orders ahead', (hub) => hub.ahead = null, (t) => OrdersAheadScreen(api: t.api, onOpen: (_) async {})),
      (
        'a prep list',
        (hub) => hub.prep = null,
        (t) => PrepListScreen(api: t.api, day: '2026-12-05', heading: 'Tomorrow'),
      ),
      (
        'the prices that changed',
        (hub) => hub.priceChanges = null,
        (t) => PriceChangesScreen(api: t.api, token: 'tok'),
      ),
      ('the prices ahead', (hub) => hub.pricesAhead = null, (t) => PricesAheadScreen(api: t.api, token: () => 'tok')),
    ];
    for (final (name, hub, screen) in knew) {
      testWidgets('$name: the sign of an update over words that say to update the hub', (tester) async {
        final t = await terminal(tester);
        hub(t.hub);
        await tester.pumpWidget(MaterialApp(home: screen(t)));
        await tester.pumpAndSettle();
        final said = tester.widget<NotRead>(find.byType(NotRead));
        expect(said.older, isTrue);
        expect(said.words, contains('Update the hub'));
        expect(
          find.descendant(of: find.byType(NotRead), matching: find.byIcon(Icons.system_update_alt)),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.cloud_off_outlined), findsNothing, reason: 'the hub answered: it is not away');
        await stop(tester);
      });
    }

    // Today and Online orders said it as a bare line of words in their middle.
    testWidgets('Today and Online orders: the sign of an update over the words, and no button', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..today = null
        ..online = null;
      final screens = <(Widget, String)>[
        (TodayScreen(api: t.api, token: 'tok-admin'), 'This hub is older than Today. Update the hub to see it here.'),
        (
          OnlineOrdersScreen(api: t.api),
          'This hub is older than this screen. Update the hub to see the online orders here.',
        ),
      ];
      for (final (screen, words) in screens) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        final said = tester.widget<NotRead>(find.byType(NotRead));
        expect((said.words, said.older), (words, true));
        expect(find.text('Try again'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('the waste log: the sign of an update, and no button', (tester) async {
      final t = await terminal(tester);
      t.hub.waste = null;
      // as the kitchen opens it, to write down what was wasted (a manager's totals are a report, drawn as one)
      await tester.pumpWidget(
        MaterialApp(
          home: WasteScreen(api: t.api, staffId: 's3'),
        ),
      );
      await tester.pumpAndSettle();
      final said = tester.widget<NotRead>(find.byType(NotRead));
      expect(said.words, 'This hub is older than the waste log. Update the hub to use it.');
      expect(find.descendant(of: find.byType(NotRead), matching: find.byIcon(Icons.system_update_alt)), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await stop(tester);
    });
  });

  group('Every screen draws it with that one piece', () {
    test('none puts the sign of a hub that is away over words of its own', () {
      final own = [
        for (final file in sources())
          if (!file.path.endsWith('screens/not_read.dart') &&
              inside(file.readAsStringSync(), 'MiddleWords(').any((words) => words.contains('cloud_off_outlined')))
            file.path,
      ];
      expect(own, isEmpty, reason: 'draw it with NotRead (lib/screens/not_read.dart)');
    });

    test('none writes a Try again of its own, but the few that ask something else again', () {
      final own = {
        for (final file in sources())
          if (!file.path.endsWith('screens/not_read.dart') && file.readAsStringSync().contains("Text('Try again')"))
            file.path,
      };
      expect(own, {
        'lib/screens/status_bar.dart', // what the hub did not take, sent again from the cloud's card
      });
    });

    test('a report that failed is drawn by it too', () {
      final report = File('lib/screens/span_report.dart').readAsStringSync();
      expect(inside(report, 'Widget build(BuildContext context) => NotRead.because('), isNotEmpty);
    });
  });
}
