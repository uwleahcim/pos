import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/print_layouts/model.dart';
import 'package:pos_app/screens/dish_cost_dialog.dart';
import 'package:pos_app/screens/dish_finder.dart';
import 'package:pos_app/screens/dish_sizes_box.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/print_layouts_dialogs.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/who_paid.dart';

import 'back_by_itself_test.dart' show findTheHub, loseTheHub;
import 'counts_test.dart' show countedMenu;
import 'dish_cost_button_test.dart' as cost show menu;
import 'every_look.dart' show adminToken;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;
import 'who_paid_test.dart' show lindaKey, noted;

/// Three boxes still said in a way of their own that the hub did not give them something (docs/one-look.md,
/// "A place the hub could not fill"): the box that finds a dish by its name, the 86 box of a dish, and the
/// box that picks a ticket to try a print layout on. The first said so in red with no way to ask again, the
/// second showed the hub's status number, and the third said that there were no tickets.

Future<void> show(WidgetTester tester, Widget box) => tester.pumpWidget(MaterialApp(home: Scaffold(body: box)));

bool menu(Uri url) => url.path == '/menu';
bool board(Uri url) => url.path == '/menu/86';
bool layouts(Uri url) => url.path == '/settings/print_layouts';

/// General Tso's chicken as the menu has it: two sizes, and the hub keeps numbers left.
Future<MenuEntry> chicken(Terminal t) async {
  t.hub.menu = countedMenu();
  final (_, menus) = await t.api.menus();
  return [
    for (final menu in menus)
      for (final section in menu.sections) ...section.allEntries,
  ].firstWhere((e) => e.variants.any((v) => v.variantId == 'GTC:pint'));
}

const table = ExistingTicketSummary(orderId: 'tbl-15', title: 'Table 15 (3 guests)', subtitle: 'Dine-in · Crispy Duck');

void main() {
  group('The box that finds a dish', () {
    testWidgets('says that the menu could not be read the one way, and Try again reads it under the house mark', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, menu);
      slow.away = menu;
      await show(tester, DishFinderDialog(api: t.api, title: '86 a dish'));
      await tester.pumpAndSettle();
      final failed = tester.widget<NotRead>(find.byType(NotRead));
      expect(failed.words, 'The menu could not be read. The hub is not answering.');
      expect((failed.snug, failed.older), (false, false)); // its room is there: the words stand in the middle of it
      expect(find.widgetWithText(OutlinedButton, 'Try again'), findsOneWidget);

      slow
        ..away = ((_) => false)
        ..hold();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.byType(NotRead), findsNothing); // the press shows at once
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('dish-finder-typed')), 'chicken tso');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dish-found:GTC:pint')), findsOneWidget);
    });

    testWidgets('a hub that will not give the menu is heard in its own words', (tester) async {
      final (t, slow) = await slowTerminal(tester, menu);
      slow.refuse = (url) => menu(url) ? turnedAway(409, 'The menu is being loaded.') : null;
      await show(tester, DishFinderDialog(api: t.api, title: '86 a dish'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NotRead>(find.byType(NotRead)).words,
        'The menu could not be read. The hub said: The menu is being loaded.',
      );
    });

    testWidgets('the mark of reading and the words of a failure stand where the dishes will', (tester) async {
      // under the box that is typed in, and the box does not move when either gives way to the other
      final (t, slow) = await slowTerminal(tester, menu);
      slow
        ..away = menu
        ..hold();
      await show(tester, DishFinderDialog(api: t.api, title: '86 a dish'));
      await tester.pump();
      final typed = find.byKey(const ValueKey('dish-finder-typed'));
      final reading = tester.getTopLeft(typed);
      expect(
        tester.getTopLeft(find.byType(ExpressiveLoadingIndicator)).dy,
        greaterThan(tester.getBottomLeft(typed).dy),
      );
      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byType(NotRead), findsOneWidget);
      expect(tester.getTopLeft(typed), reading);
    });
  });

  group('The box that finds a dish keeps the room of the dishes it offers', () {
    testWidgets('whatever the room says fits a 320-wide phone with large text: longer words scroll in it', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, menu);
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> open() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: PosTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => DishFinderDialog(api: t.api, title: '86 a dish'),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.byKey(const ValueKey('dish-finder-hint')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'nothing typed');
      await tester.enterText(find.byKey(const ValueKey('dish-finder-typed')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dish-finder-none')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no dish found');

      slow.refuse = (url) => menu(url) ? turnedAway(409, 'This hub is a standby: it takes no changes.') : null;
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await open();
      final said = find.byKey(const ValueKey('dish-finder-not-read'));
      expect(tester.takeException(), isNull, reason: 'the menu not read, in the hub\'s words');
      // the words are longer than the room here, and the button under them is reached by scrolling to it
      final again = find.widgetWithText(OutlinedButton, 'Try again');
      await tester.ensureVisible(again);
      await tester.pumpAndSettle();
      final room = tester.getRect(find.ancestor(of: said, matching: find.byType(Scrollable)).first);
      expect(room.height, 6 * 48); // the room itself scrolls: it is as tall as six dishes, as ever
      expect(room.contains(tester.getCenter(again)), isTrue);
    });

    testWidgets('on a short phone with the keyboard up the room is lower, and every dish found is reached by '
        'scrolling in it while the box that is typed in stays in sight', (tester) async {
      final t = await terminal(tester);
      t.hub.menu = countedMenu({'GTC:pint': 2});
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1
        ..viewInsets = const FakeViewPadding(bottom: 216);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => DishFinderDialog(api: t.api, title: '86 a dish'),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final typed = find.byKey(const ValueKey('dish-finder-typed'));
      final at = tester.getRect(typed);
      await tester.enterText(typed, 'c');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(typed), at);
      final last = find.text('S2 · Spicy tuna roll');
      expect(last.hitTestable(), findsNothing); // six dishes do not fit above the keyboard
      await tester.drag(find.byType(ListTile).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.getRect(typed), at);
      expect(typed.hitTestable(), findsOneWidget);
    });

    testWidgets('the box that is typed in stays where it is, whatever the typing finds', (tester) async {
      final t = await terminal(tester);
      await show(tester, DishFinderDialog(api: t.api, title: '86 a dish'));
      await tester.pumpAndSettle();
      final typed = find.byKey(const ValueKey('dish-finder-typed'));
      final box = find.byType(AlertDialog);
      final (at, size) = (tester.getTopLeft(typed), tester.getSize(box));
      expect(find.byKey(const ValueKey('dish-finder-hint')), findsOneWidget);

      Future<void> type(String text) async {
        await tester.enterText(typed, text);
        await tester.pumpAndSettle();
        expect((tester.getTopLeft(typed), tester.getSize(box)), (at, size), reason: 'after "$text"');
      }

      await type('c'); // as many as are offered
      expect(find.byType(ListTile), findsNWidgets(6));
      await type('87'); // one
      expect(find.byType(ListTile), findsOneWidget);
      await type('zzzz'); // none
      final none = tester.widget<MiddleWords>(find.byType(MiddleWords));
      expect((none.words, none.icon), ('No dish on the menu is called that.', Icons.search_off));
      expect(tester.widget<Text>(find.byKey(const ValueKey('dish-finder-none'))).data, none.words);
      await type('');
      final hint = tester.widget<MiddleWords>(find.byType(MiddleWords)); // nothing typed: what can be
      expect((hint.words, hint.icon), ('The dishes that match show here.', Icons.restaurant_menu));
    });

    testWidgets('rows that also say what is left are taller: then the dishes scroll, and nothing spills', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.menu = countedMenu({'GTC:pint': 2});
      await show(tester, DishFinderDialog(api: t.api, title: '86 a dish', offered: 1));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('dish-finder-typed')), '87');
      await tester.pumpAndSettle();
      expect(find.text('2 left'), findsOneWidget);
      expect(tester.getSize(find.byType(ListTile)).height, greaterThan(48)); // taller than the room of one row
      expect(tester.getSize(find.byType(ListView)).height, 48); // the room is that of the dishes offered: one
      expect(find.byType(ListView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // It said so in a line of its own over a text button, and shrank to a thin bar while it asked again.
  group('The box that says who paid a check', () {
    Future<void> open(WidgetTester tester, Terminal t, {Duration wait = const Duration(milliseconds: 500)}) async {
      t.hub.paidChecks = noted();
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showWhoPaid(context, api: t.api, token: 'tok-admin', orderId: 'w1'),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(wait);
    }

    testWidgets('says that the check could not be read the one way, and stays as tall while it asks again', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, (_) => true);
      slow.away = (_) => true;
      await open(tester, t);
      final failed = tester.widget<NotRead>(find.byType(NotRead));
      expect((failed.words, failed.snug), ('This check could not be read. The hub is not answering.', true));
      final box = tester.getRect(find.byKey(const ValueKey('who-paid-dialog')));

      slow.away = (_) => false;
      slow.hold();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
      await tester.pump();
      expect(find.byKey(const ValueKey('who-paid-one-error')), findsNothing);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(tester.getRect(find.byKey(const ValueKey('who-paid-dialog'))), box);
      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byType(NotRead), findsNothing);
      expect(find.byKey(const ValueKey('who-paid-guest:w1:$lindaKey')), findsOneWidget);
    });

    /// How much of the box is seen, from 0 to 1.
    double seen(WidgetTester tester) {
      final box = find.byKey(const ValueKey('who-paid-dialog'));
      final fades = tester.widgetList<FadeTransition>(find.ancestor(of: box, matching: find.byType(FadeTransition)));
      return fades.fold(1, (all, it) => all * it.opacity.value);
    }

    // It came up small around a reading mark, and its button went down under the finger as the check came.
    testWidgets('comes up with its check in it', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => true);
      slow.hold();
      await open(tester, t, wait: const Duration(milliseconds: 150));
      expect(seen(tester), 0, reason: 'nothing of it is seen while the hub is asked');
      slow.answer();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final first = tester.getRect(find.byKey(const ValueKey('who-paid-done')));
      await tester.pumpAndSettle();
      expect(seen(tester), 1);
      expect(find.byKey(const ValueKey('who-paid-guest:w1:$lindaKey')), findsOneWidget);
      expect(tester.getRect(find.byKey(const ValueKey('who-paid-done'))), first);
    });

    testWidgets('or with why it has none, as soon as that is known', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (_) => turnedAway(401, 'sign in with a manager PIN');
      await open(tester, t, wait: const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 130));
      expect(find.byType(NotRead), findsOneWidget);
      expect(seen(tester), greaterThan(0), reason: 'a box that has its answer waits for nothing');
      await tester.pumpAndSettle();
      expect(seen(tester), 1);
    });

    testWidgets('fills by itself when the hub is back, with nobody pressing anything', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await loseTheHub(t, slow);
      await open(tester, t);
      expect(find.byType(NotRead), findsOneWidget);
      await findTheHub(t, slow);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('who-paid-guest:w1:$lindaKey')), findsOneWidget);
    });

    testWidgets("says where to type the PIN again once the manager's hour is over", (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      slow.refuse = (_) => turnedAway(401, 'sign in with a manager PIN');
      await open(tester, t);
      expect(
        tester.widget<NotRead>(find.byType(NotRead)).words,
        "The manager's hour here is over: go back and open Location again.",
      );
    });
  });

  group("The box of a dish's cost, and that of its price,", () {
    bool editor(Uri url) => url.path == '/admin/menu';

    Future<void> open(WidgetTester tester, Terminal t, {String dish = 'GTC'}) async {
      t.hub.adminMenu = cost.menu();
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => HubLink(api: t.api, child: child!),
          home: Scaffold(
            body: DishCostDialog(api: t.api, token: adminToken, dish: dish, name: 'A dish'),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    final quart = find.byKey(const ValueKey('dish-cost-box/GTC:quart'));

    testWidgets('says that the menu could not be read the one way, and stays as tall while it asks again', (
      tester,
    ) async {
      final (t, slow) = await slowTerminal(tester, editor);
      slow.away = editor;
      await open(tester, t);
      final failed = tester.widget<NotRead>(find.byType(NotRead));
      expect((failed.words, failed.snug), ('The menu could not be read. The hub is not answering.', true));
      final box = tester.getRect(find.byKey(const ValueKey('dish-cost-about'))),
          foot = tester.getRect(find.byKey(const ValueKey('dish-cost-save')));

      slow
        ..away = ((_) => false)
        ..hold();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Try again'));
      await tester.pump();
      expect(find.byKey(const ValueKey('dish-cost-trouble')), findsNothing);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(tester.getRect(find.byKey(const ValueKey('dish-cost-about'))), box);
      expect(tester.getRect(find.byKey(const ValueKey('dish-cost-save'))), foot);
      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byType(NotRead), findsNothing);
      expect(quart, findsOneWidget);
    });

    testWidgets('fills by itself when the hub is back, with nobody pressing anything', (tester) async {
      final (t, slow) = await slowTerminal(tester, (_) => false);
      await loseTheHub(t, slow);
      await open(tester, t);
      expect(find.byType(NotRead), findsOneWidget);
      await findTheHub(t, slow);
      await tester.pumpAndSettle();
      expect(quart, findsOneWidget);
    });

    testWidgets('and two seconds after its answer was lost on the way', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false);
      await t.api.health();
      t.hub.cut.add('/admin/menu');
      await open(tester, t);
      expect(find.byType(NotRead), findsOneWidget);
      await tester.pump(AsksAgain.soon);
      await tester.pumpAndSettle();
      expect(quart, findsOneWidget);
    });

    testWidgets('but says of a dish that is gone only that: asking again would not bring it back', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false);
      await open(tester, t, dish: 'NOSUCH');
      expect(find.text(DishSizesBox.gone), findsOneWidget);
      expect(find.byType(NotRead), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });
  });

  group('The 86 box of a dish', () {
    testWidgets('says that the hub is not answering in those words when a press did not reach it', (tester) async {
      final (t, slow) = await slowTerminal(tester, board);
      final dish = await chicken(t);
      slow.away = board;
      await show(tester, EightySixDialog(api: t.api, entry: dish, by: 'Amy'));
      await tester.tap(find.byKey(const ValueKey('stays:GTC:quart')));
      await tester.pumpAndSettle();
      expect(find.text('$hubAway: it is as it was.'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('stays:GTC:quart'))).selected, isFalse);
    });

    testWidgets('says what the hub said when it would not take a press, and no status number', (tester) async {
      final (t, slow) = await slowTerminal(tester, board);
      final dish = await chicken(t);
      // as the hub refuses: its word for the app, and a sentence for whoever stands at the screen
      slow.refuse = (url) => board(url) ? turnedAway(403, 'This screen is not enrolled.') : null;
      await show(tester, EightySixDialog(api: t.api, entry: dish, by: 'Amy'));
      await tester.tap(find.byKey(const ValueKey('stays:GTC:quart')));
      await tester.pumpAndSettle();
      expect(find.text('This screen is not enrolled.'), findsOneWidget);
      expect(find.textContaining('403'), findsNothing);
      expect(find.textContaining('not_allowed'), findsNothing);
    });

    testWidgets('says the same of a number left that the hub did not take', (tester) async {
      final (t, slow) = await slowTerminal(tester, board);
      final dish = await chicken(t);
      await show(tester, EightySixDialog(api: t.api, entry: dish, by: 'Amy'));
      await tester.enterText(find.byKey(const ValueKey('left:GTC:pint')), '12');
      slow.refuse = (url) => board(url) ? turnedAway(403, 'This screen is not enrolled.') : null;
      await tester.tap(find.byKey(const ValueKey('left-set:GTC:pint')));
      await tester.pumpAndSettle();
      expect(find.text('This screen is not enrolled.'), findsOneWidget);
      expect(find.textContaining('403'), findsNothing);
      expect(find.textContaining('not_allowed'), findsNothing);

      slow
        ..refuse = ((_) => null)
        ..away = board;
      await tester.tap(find.byKey(const ValueKey('left-set:GTC:pint')));
      await tester.pumpAndSettle();
      expect(find.text('$hubAway: it is as it was.'), findsOneWidget);
      expect(t.hub.boardChanges, isEmpty);
    });
  });

  group('The box that picks a ticket to try a layout on', () {
    Future<Slow> open(WidgetTester tester, {List<ExistingTicketSummary> known = const [], bool away = false}) async {
      final (t, slow) = await slowTerminal(tester, layouts);
      if (away) slow.away = layouts;
      await show(tester, PickExistingTicketDialog(api: t.api, initialTickets: known));
      await tester.pumpAndSettle();
      return slow;
    }

    const none = ValueKey('existing-ticket-none');

    testWidgets('does not say that there are no tickets when it could not ask the hub for them', (tester) async {
      final slow = await open(tester, away: true);
      expect(find.byKey(none), findsNothing);
      final failed = tester.widget<NotRead>(find.byType(NotRead));
      expect(failed.words, 'The tickets could not be read. The hub is not answering.');
      expect((failed.snug, failed.older), (false, false)); // the box has its height: the words stand in its middle
      expect(find.widgetWithText(OutlinedButton, 'Try again'), findsOneWidget);

      slow
        ..away = ((_) => false)
        ..hold();
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.byType(NotRead), findsNothing);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      slow.answer();
      await tester.pumpAndSettle();
      expect(find.byKey(none), findsOneWidget); // asked now, and the hub has none
    });

    testWidgets('says what a hub said that would not give them', (tester) async {
      final (t, slow) = await slowTerminal(tester, layouts);
      slow.refuse = (url) => layouts(url) ? turnedAway(403, 'This screen is not enrolled.') : null;
      await show(tester, PickExistingTicketDialog(api: t.api, initialTickets: const []));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NotRead>(find.byType(NotRead)).words,
        'The tickets could not be read. The hub said: This screen is not enrolled.',
      );
    });

    testWidgets('keeps the tickets it was opened with when the hub does not answer', (tester) async {
      await open(tester, known: const [table], away: true);
      expect(find.byType(NotRead), findsNothing);
      expect(find.byKey(const ValueKey('existing-ticket:tbl-15')), findsOneWidget);
    });

    testWidgets('says that there are none, and that none match what is typed, the way every empty place does', (
      tester,
    ) async {
      await open(tester);
      final empty = tester.widget<MiddleWords>(find.byType(MiddleWords));
      expect(empty.words, 'No open or recent tickets with dishes are on the hub yet.');
      expect(tester.widget<Text>(find.byKey(none)).data, empty.words);
      expect(empty.icon, Icons.receipt_long_outlined);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('says that no ticket matches what is typed the same way', (tester) async {
      final (t, _) = await slowTerminal(tester, layouts);
      t.hub.printLayouts = {
        ...t.hub.printLayouts!,
        'existing_tickets': [
          {'order_id': 'tbl-15', 'title': 'Table 15 (3 guests)', 'subtitle': 'Dine-in · Crispy Duck'},
        ],
      };
      await show(tester, PickExistingTicketDialog(api: t.api, initialTickets: const [table]));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('existing-ticket-search')), 'noodles');
      await tester.pumpAndSettle();
      final nothing = tester.widget<MiddleWords>(find.byType(MiddleWords));
      expect(nothing.words, 'No tickets match "noodles".');
      expect(nothing.icon, Icons.search_off);
      expect(find.byKey(const ValueKey('existing-ticket-no-match')), findsOneWidget);
    });
  });
}
