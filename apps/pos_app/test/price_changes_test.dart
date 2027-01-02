import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/price_changes_screen.dart';
import 'package:pos_app/screens/span_report.dart' show ReportLine;
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'costs_page_test.dart' show costsCatalog;
import 'hub.dart';

/// The prices that changed (docs/price-changes.md): after new prices are saved, one page lists each price
/// that changed, old and new, to read from or to print while the website's menu and the printed one are
/// changed by hand. The hub reads its own log and decides what is in the list; these tests are about the
/// page: what it says of a save, that the newest is open and a tap opens another, that Print asks for the
/// save at this screen's bill printer and says what came of it, what the page says when there is nothing
/// to list or nobody answers, that a save made elsewhere is a mark on a button and moves nothing, that a
/// save of every price is built a screenful at a time, and that the editor's page of every price opens it.

Finder key(String name) => find.byKey(ValueKey(name));

String said(WidgetTester tester, String name) => tester.widget<Text>(key(name)).data ?? '';

Map<String, dynamic> size(String? category, String? dish, String? size, String was, String now) => {
  'category': category,
  'dish': dish,
  'size': size,
  'was': was,
  'now': now,
};

Map<String, dynamic> option(String? group, String option, String was, String now) => {
  'group': group,
  'option': option,
  'was': was,
  'now': now,
};

/// A save as the hub lists one: it counts what went up and what went down itself.
Map<String, dynamic> saved(
  int save,
  String at, {
  String by = 'Mike',
  List<Map<String, dynamic>> sizes = const [],
  List<Map<String, dynamic>> options = const [],
}) {
  final all = [...sizes, ...options];
  bool up(Map<String, dynamic> line) => double.parse(line['now'] as String) > double.parse(line['was'] as String);
  return {
    'save': save,
    'at': at,
    'by': by,
    'up': all.where(up).length,
    'down': all.where((line) => !up(line)).length,
    'sizes': sizes,
    'options': options,
  };
}

/// This morning's save: six prices up and one down, a dish with one size and one with two, a dish gone
/// from the menu since, an option, and an option whose group is gone.
Map<String, dynamic> raise() => saved(
  17,
  '2026-12-08T09:05:00',
  sizes: [
    size('Appetizers', 'Egg Roll (2)', null, '4.95', '5.25'),
    size('Appetizers', 'Chicken Wings', '6 pieces', '9.95', '10.95'),
    size('Appetizers', 'Chicken Wings', '12 pieces', '17.95', '18.95'),
    size('Soup', 'Wonton Soup', 'Pint', '4.50', '4.25'),
    size(null, null, 'Large', '12.00', '13.00'),
  ],
  options: [option('Add ons', 'Extra shrimp', '3.00', '3.50'), option(null, 'Brown rice', '1.00', '1.50')],
);

/// A save of the week before, made by reading the menu's files in.
Map<String, dynamic> earlier() => saved(
  9,
  '2026-12-01T16:30:00',
  by: 'an import of the menu',
  sizes: [size('Soup', 'Hot and Sour Soup', 'Quart', '7.50', '7.95')],
);

/// Yesterday's save by the host: one price down.
Map<String, dynamic> yesterdays() =>
    saved(14, '2026-12-07T21:40:00', by: 'Holly', sizes: [size('Drinks', 'Tsingtao', null, '6.50', '6.00')]);

/// A save of every price of a long menu, as a raise by a percent makes one.
Map<String, dynamic> everyPrice(int dishes) => saved(
  30,
  '2026-12-08T11:00:00',
  sizes: [
    for (var n = 0; n < dishes; n++) size('Category ${n ~/ 20}', 'Dish $n', null, '${10 + n}.00', '${10 + n}.50'),
  ],
);

final theme = PosTheme.light();

/// Tuesday the 8th of December 2026, at two in the afternoon.
DateTime now() => DateTime(2026, 12, 8, 14);

/// The page on a hub that lists [saves] (null: a hub older than the list), on a screen of [size].
Future<Terminal> pumpList(
  WidgetTester tester, {
  List<Map<String, dynamic>>? saves = const [],
  Size size = const Size(800, 1000),
  double scale = 1,
  void Function(Hub hub)? hub,
  bool settle = true,
}) async {
  final t = await terminal(tester);
  t.hub.priceChanges = saves;
  hub?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: PriceChangesScreen(api: t.api, token: 'tok-admin', now: now),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return t;
}

/// The words and the prices of every price row that is built, top to bottom.
List<(String, String)> rows(WidgetTester tester) => [
  for (final line in tester.widgetList<ReportLine>(find.byType(ReportLine))) (line.words, line.amount),
];

void main() {
  group('what the hub lists, read', () {
    test('a save is read with every price it changed, by the names the paper has for them', () {
      final list = PriceChanges.fromJson({
        'saves': [raise(), earlier()],
      });
      expect([for (final save in list.saves) save.save], [17, 9]);
      final first = list.saves.first;
      expect((first.by, first.up, first.down, first.count), ('Mike', 6, 1, 7));
      expect(first.at, DateTime(2026, 12, 8, 9, 5));
      expect(
        [for (final size in first.sizes) (size.what, size.prices)],
        [
          ('Egg Roll (2)', r'$4.95 to $5.25'), // one size: the dish alone
          ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'),
          ('Chicken Wings, 12 pieces', r'$17.95 to $18.95'),
          ('Wonton Soup, Pint', r'$4.50 to $4.25'),
          ('Large', r'$12.00 to $13.00'), // gone from the menu: what the log has of its size
        ],
      );
      expect(
        [for (final (category, sizes) in first.byCategory) (category, sizes.length)],
        [('Appetizers', 3), ('Soup', 1), (null, 1)],
      );
      expect(
        [for (final (group, options) in first.byGroup) (group, options.single.option, options.single.prices)],
        [('Add ons', 'Extra shrimp', r'$3.00 to $3.50'), (null, 'Brown rice', r'$1.00 to $1.50')],
      );
    });

    test('a dish that is gone, with no size the log can name, is still a line', () {
      expect(PriceOfSize.fromJson(size(null, null, null, '1.00', '2.00')).what, 'A dish');
    });

    test('no save is a list with nothing in it, and a save with no time still has its number', () {
      expect(PriceChanges.fromJson(const {'saves': <dynamic>[]}).saves, isEmpty);
      final save = PriceSave.fromJson(const {'save': 4, 'at': 'x'});
      expect((save.save, save.at, save.count), (4, null, 0));
    });

    test('how many went up and how many down, as the paper says it', () {
      expect(wentWords(12, 1), '12 prices went up, 1 went down');
      expect(wentWords(1, 0), '1 price went up');
      expect(wentWords(0, 3), '3 prices went down');
      expect(wentWords(0, 1), '1 price went down');
      expect(wentWords(1, 12), '1 price went up, 12 went down');
    });

    test('the day of a save beside today', () {
      expect(saveDayWords(DateTime(2026, 12, 8, 9, 5), now()), 'Today');
      expect(saveDayWords(DateTime(2026, 12, 7, 23, 59), now()), 'Yesterday');
      expect(saveDayWords(DateTime(2026, 12, 1, 16, 30), now()), 'Tue, Dec 1');
      expect(saveDayWords(DateTime(2025, 12, 8, 9), now()), 'Dec 8, 2025');
      // (a day is a day of the calendar: a minute before midnight is yesterday a minute after it)
      expect(saveDayWords(DateTime(2026, 12, 7, 23, 59), DateTime(2026, 12, 8, 0, 1)), 'Yesterday');
    });

    test('the print log names the paper', () {
      expect(PrintEntry.fromJson(const {'job_id': 'j', 'sort': 'prices'}).what, 'Price list');
      expect(PrintEntry.fromJson(const {'job_id': 'j', 'sort': 'day'}).what, 'Day report');
    });
  });

  group('the page', () {
    testWidgets('lists the saves newest first, the newest open to its prices', (tester) async {
      final t = await pumpList(tester, saves: [raise(), yesterdays(), earlier()]);
      expect(find.text('Prices that changed'), findsOneWidget);
      expect(said(tester, 'price-save-when:17'), 'Today at 9:05 AM');
      expect(said(tester, 'price-save-says:17'), 'Saved by Mike · 6 prices went up, 1 went down');
      expect(said(tester, 'price-save-when:14'), 'Yesterday at 9:40 PM');
      expect(said(tester, 'price-save-says:14'), 'Saved by Holly · 1 price went down');
      expect(said(tester, 'price-save-when:9'), 'Tue, Dec 1 at 4:30 PM');
      expect(said(tester, 'price-save-says:9'), 'Saved by an import of the menu · 1 price went up');
      final tops = [
        for (final save in [17, 14, 9]) tester.getTopLeft(key('price-save:$save')).dy,
      ];
      expect(tops, [...tops]..sort(), reason: 'in the order the hub listed them');

      // the newest is open: its prices under the names the paper has for them, and its Print
      expect(rows(tester), [
        ('Egg Roll (2)', r'$4.95 to $5.25'),
        ('Chicken Wings, 6 pieces', r'$9.95 to $10.95'),
        ('Chicken Wings, 12 pieces', r'$17.95 to $18.95'),
        ('Wonton Soup, Pint', r'$4.50 to $4.25'),
        ('Large', r'$12.00 to $13.00'),
        ('Extra shrimp', r'$3.00 to $3.50'),
        ('Brown rice', r'$1.00 to $1.50'),
      ]);
      for (final title in [
        'APPETIZERS',
        'SOUP',
        'NO LONGER ON THE MENU',
        'OPTIONS: ADD ONS',
        'OPTIONS NO LONGER ON THE MENU',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(key('price-save-print:17'), findsOneWidget);
      expect(key('price-save-print:14'), findsNothing, reason: 'a closed save shows its heading alone');
      expect(key('price-save-print:9'), findsNothing);

      // read once, with the session the page was given, the last twenty saves
      expect(t.hub.priceChangeAsks, ['20']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap opens a save and another closes it, and the save tapped stays where it is', (tester) async {
      await pumpList(tester, saves: [raise(), yesterdays(), earlier()]);
      await tester.tap(key('price-save-row:17')); // closes the newest
      await tester.pumpAndSettle();
      expect(rows(tester), isEmpty);
      expect(key('price-save-print:17'), findsNothing);

      final before = tester.getRect(key('price-save-row:14'));
      await tester.tap(key('price-save-row:14'));
      await tester.pumpAndSettle();
      expect(rows(tester), [('Tsingtao', r'$6.50 to $6.00')]);
      expect(find.text('DRINKS'), findsOneWidget);
      expect(tester.getRect(key('price-save-row:14')), before);

      await tester.tap(key('price-save-row:9')); // two may be open at once
      await tester.pumpAndSettle();
      expect(rows(tester), [('Tsingtao', r'$6.50 to $6.00'), ('Hot and Sour Soup, Quart', r'$7.50 to $7.95')]);
      expect(tester.getRect(key('price-save-row:14')), before);

      await tester.tap(key('price-save-row:14'));
      await tester.pumpAndSettle();
      expect(rows(tester), [('Hot and Sour Soup, Quart', r'$7.50 to $7.95')]);
      expect(tester.getRect(key('price-save-row:14')), before);
    });

    testWidgets('a save whose time the hub words strangely is named by its number', (tester) async {
      await pumpList(tester, saves: [saved(5, 'some day', sizes: raise()['sizes'] as List<Map<String, dynamic>>)]);
      expect(said(tester, 'price-save-when:5'), 'Save 5');
    });

    testWidgets('with nothing saved yet, the page says so in its middle', (tester) async {
      await pumpList(tester);
      expect(key('price-changes-none'), findsOneWidget);
      expect(find.textContaining('No price has changed yet.'), findsOneWidget);
      expect(key('price-changes-list'), findsNothing);
    });

    testWidgets('a hub older than the list is said to need an update', (tester) async {
      await pumpList(tester, saves: null);
      expect(key('price-changes-old'), findsOneWidget);
      expect(find.text('This hub does not list the prices that changed yet. Update the hub.'), findsOneWidget);
    });

    testWidgets('a hub that does not answer is asked again with Try again', (tester) async {
      final t = await pumpList(tester, saves: [raise()], hub: (hub) => hub.priceChangesDown = true);
      expect(key('price-changes-stopped'), findsOneWidget);
      expect(find.text('The prices that changed could not be read. The hub is not answering.'), findsOneWidget);
      t.hub.priceChangesDown = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('price-changes-stopped'), findsNothing);
      expect(said(tester, 'price-save-when:17'), 'Today at 9:05 AM');
    });

    testWidgets('a session whose hour is over is sent back to the editor', (tester) async {
      await pumpList(tester, saves: [raise()], hub: (hub) => hub.expiredTokens.add('tok-admin'));
      expect(find.text(priceChangesHourOver), findsOneWidget);
      expect(key('price-save:17'), findsNothing);
    });

    testWidgets('while the hub has not answered, the page waits and shows no list', (tester) async {
      final held = Completer<void>();
      final t = await pumpList(tester, saves: [raise()], hub: (hub) => hub.priceChangesHeld = held, settle: false);
      await tester.pump();
      expect(key('price-changes-list'), findsNothing);
      expect(key('price-changes-none'), findsNothing, reason: 'not "nothing saved yet" before the hub said so');
      t.hub.priceChangesHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(key('price-save:17'), findsOneWidget);
    });
  });

  group('Print', () {
    testWidgets('asks the hub for that save, where the bills print, and says where it is printing', (tester) async {
      final t = await pumpList(tester, saves: [raise(), earlier()]);
      await tester.tap(key('price-save-print:17'));
      await tester.pumpAndSettle();
      expect(t.hub.pricePrints, [
        {'save': 17},
      ]);
      expect(find.text('The prices are printing at Takeout'), findsOneWidget);

      // an older save prints by its own number
      await tester.tap(key('price-save-row:9'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('price-save-print:9'));
      await tester.tap(key('price-save-print:9'));
      await tester.pumpAndSettle();
      expect(t.hub.pricePrints.last, {'save': 9});
    });

    testWidgets('goes to the printer this screen keeps for its bills', (tester) async {
      final t = await pumpList(tester, saves: [raise()]);
      t.settings.billPrinter = 'bar';
      await tester.tap(key('price-save-print:17'));
      await tester.pumpAndSettle();
      expect(t.hub.pricePrints, [
        {'save': 17, 'printer': 'bar'},
      ]);
    });

    testWidgets('says what the hub says when it cannot print', (tester) async {
      final t = await pumpList(tester, saves: [raise()]);
      Future<void> print() async {
        await tester.tap(key('price-save-print:17'));
        await tester.pumpAndSettle();
      }

      t.hub.pricePrinter = null;
      await print();
      expect(find.text('No printer is set up for this location.'), findsOneWidget);

      t.hub
        ..pricePrinter = 'Takeout'
        ..priceChanges = [earlier()]; // the save is not in the hub's list any more
      await print();
      expect(find.text('That save is not in the list any more.'), findsOneWidget);

      t.hub.expiredTokens.add('tok-admin');
      await print();
      expect(find.text(priceChangesHourOver), findsOneWidget);

      t.hub.down = true; // the cable pulled
      await print();
      expect(find.text('The hub is not answering: nothing was printed.'), findsOneWidget);

      // the hub is back and its answer never comes: it may well be printing
      t.hub.down = false;
      await t.api.health();
      t.hub.deaf = true;
      await print();
      expect(
        find.text('The hub took too long to answer. The prices may still have printed: look before printing again.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(key('price-save-print:17')).onPressed, isNotNull, reason: 'it can be tried');

      // nor does the page say that nothing printed of an answer it cannot read
      t.hub
        ..deaf = false
        ..garbled = true;
      await print();
      expect(
        find.text("The hub's answer could not be read. The prices may still have printed: look before printing again."),
        findsOneWidget,
      );
    });

    testWidgets('while a print is asked for its button waits, and nothing on the page moves', (tester) async {
      final held = Completer<void>();
      final t = await pumpList(tester, saves: [raise(), earlier()]);
      final names = ['price-save-print:17', 'price-save:9', 'price-save-line:17:1', 'price-save-print-line:17'];
      final before = [for (final name in names) tester.getRect(key(name))];
      t.hub.pricePrintHeld = held;
      await tester.tap(key('price-save-print:17'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.widget<FilledButton>(key('price-save-print:17')).onPressed, isNull, reason: 'one print at a time');
      expect([for (final name in names) tester.getRect(key(name))], before);
      expect(t.hub.pricePrints, isEmpty);
      t.hub.pricePrintHeld = null;
      held.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(key('price-save-print:17')).onPressed, isNotNull);
      expect([for (final name in names) tester.getRect(key(name))], before);
      expect(t.hub.pricePrints, hasLength(1));
    });
  });

  group('a long save and a small screen', () {
    testWidgets('a save of every price is built a screenful at a time', (tester) async {
      await pumpList(tester, saves: [everyPrice(600), earlier()]);
      expect(said(tester, 'price-save-says:30'), 'Saved by Mike · 600 prices went up');
      // counted with those built just past the foot of the screen, which a finder leaves out by itself
      final built = find.byType(ReportLine, skipOffstage: false).evaluate().length;
      expect(built, inInclusiveRange(rows(tester).length, 80), reason: 'six hundred prices are not laid out at once');
      expect(rows(tester).first, ('Dish 0', r'$10.00 to $10.50'));
      // the last of it, and the save after it, are reached by scrolling
      final list = find.descendant(of: key('price-changes-list'), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(key('price-save:9'), 2000, scrollable: list, maxScrolls: 200);
      expect(find.text('Dish 599'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(360, 740), 1.3),
      (const Size(1400, 900), 1.0),
    ]) {
      testWidgets('nothing runs off a screen of ${size.width.toInt()} at type $scale', (tester) async {
        await pumpList(
          tester,
          size: size,
          scale: scale,
          saves: [
            saved(
              3,
              '2026-12-08T09:05:00',
              by: 'an import of the menu',
              sizes: [
                size_('Appetizers and small plates to share', 'Crispy Salt and Pepper Calamari with Jalapeno', 'Large'),
                size_('Appetizers and small plates to share', 'Egg Roll (2)', null),
              ],
              options: [option('Add ons', 'Extra shrimp', '3.00', '3.50')],
            ),
            earlier(),
          ],
        );
        expect(tester.takeException(), isNull);
        final screen = tester.getRect(find.byType(Scaffold));
        for (final line in find.byType(ReportLine).evaluate()) {
          final rect = tester.getRect(find.byWidget(line.widget));
          expect(rect.left, greaterThanOrEqualTo(screen.left));
          expect(rect.right, lessThanOrEqualTo(screen.right));
        }
        // a list to read keeps to a column on a wide screen
        expect(tester.getSize(key('price-changes-list')).width, lessThanOrEqualTo(640));
      });
    }
  });

  group('a save made at another terminal', () {
    Future<(LiveHub, Terminal)> liveList(WidgetTester tester, List<Map<String, dynamic>> saves) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..priceChanges = saves;
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(800, 1000);
      api.live.start(); // as the app does when it starts
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: PriceChangesScreen(api: api, token: 'tok-admin', now: now),
        ),
      );
      await tester.pumpAndSettle();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      // (connected, the page reads once behind what it shows: nothing changed, so nothing is marked)
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      return (live, Terminal(hub, api, t.outbox, t.photos, t.session, settings));
    }

    Future<void> finish(WidgetTester tester, LiveHub live, Terminal t) async {
      await stop(tester);
      live.close();
      t.api.dispose();
      await tester.pump();
    }

    bool marked(WidgetTester tester) => tester.widget<Badge>(key('price-changes-news')).isLabelVisible;

    testWidgets('is a mark on Read again: the list moves only when that is pressed', (tester) async {
      final (live, t) = await liveList(tester, [yesterdays(), earlier()]);
      expect(marked(tester), isFalse);
      final before = tester.getRect(key('price-save:14'));
      final asks = t.hub.priceChangeAsks.length;

      // the menu is saved at another terminal, with new prices
      t.hub.priceChanges = [raise(), yesterdays(), earlier()];
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(t.hub.priceChangeAsks.length, asks + 1, reason: 'read once, behind the list');
      expect(marked(tester), isTrue);
      expect(key('price-save:17'), findsNothing, reason: 'nothing came into the list by itself');
      expect(tester.getRect(key('price-save:14')), before);
      expect(tester.widget<IconButton>(key('price-changes-refresh')).tooltip, 'Prices were saved since: read again');

      await tester.tap(key('price-changes-refresh'));
      await tester.pumpAndSettle();
      expect(marked(tester), isFalse);
      expect(said(tester, 'price-save-when:17'), 'Today at 9:05 AM');
      expect(key('price-save-print:17'), findsOneWidget, reason: 'the new save stands open');
      expect(key('price-save-print:14'), findsOneWidget, reason: 'what was open is open still');
      await finish(tester, live, t);
    });

    testWidgets('a change of the menu that changed no price marks nothing', (tester) async {
      final (live, t) = await liveList(tester, [yesterdays(), earlier()]);
      live.changed(topics: ['menu']); // (the 86 board, a new dish: the list says what it said)
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isFalse);
      // and a mark goes away when the hub lists again what the page shows
      t.hub.priceChanges = [raise(), yesterdays(), earlier()];
      live.changed(topics: ['menu']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isTrue);
      t.hub.priceChanges = [yesterdays(), earlier()];
      live.changed(topics: ['menu']);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(marked(tester), isFalse);
      await finish(tester, live, t);
    });

    testWidgets('a hub that stops answering behind the list says nothing until it is asked', (tester) async {
      final (live, t) = await liveList(tester, [yesterdays(), earlier()]);
      t.hub.priceChangesDown = true;
      live.changed(topics: ['menu']);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(key('price-save:14'), findsOneWidget, reason: 'the list stays up');
      expect(tester.widget<BarTitle>(find.byType(BarTitle)).note, isNull);
      await tester.tap(key('price-changes-refresh'));
      await tester.pumpAndSettle();
      expect(key('price-save:14'), findsOneWidget, reason: 'and it does when it is asked');
      expect(tester.widget<BarTitle>(find.byType(BarTitle)).note, startsWith('The hub is not answering'));
      await finish(tester, live, t);
    });
  });

  group('from the menu editor', () {
    testWidgets('the page of every price opens the list, with the editor\'s session', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..adminMenu = costsCatalog()
        ..priceChanges = [raise(), earlier()];
      tester.view.physicalSize = const Size(1400, 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      expect(key('prices-raise'), findsOneWidget);
      // beside the raise, on one line where there is room for both
      expect(tester.getCenter(key('prices-changed')).dy, tester.getCenter(key('prices-raise')).dy);
      expect(tester.getTopLeft(key('prices-changed')).dx, greaterThan(tester.getTopRight(key('prices-raise')).dx));
      expect(find.descendant(of: key('prices-changed'), matching: find.text('Prices that changed')), findsOneWidget);

      await tester.tap(key('prices-changed'));
      await tester.pumpAndSettle();
      expect(find.byType(PriceChangesScreen), findsOneWidget);
      expect(said(tester, 'price-save-says:17'), 'Saved by Mike · 6 prices went up, 1 went down');
      expect(t.hub.priceChangeAsks, ['20']);

      // and back: the page of every price is as it was left
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(PriceChangesScreen), findsNothing);
      expect(key('prices-raise'), findsOneWidget);
    });

    testWidgets('on a phone the two buttons stand one under the other', (tester) async {
      final t = await terminal(tester);
      t.hub.adminMenu = costsCatalog();
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MenuEditorScreen(api: t.api, settings: t.settings, token: 'tok-admin'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('prices-tile'));
      await tester.tap(key('prices-tile'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final raise = tester.getRect(key('prices-raise')), list = tester.getRect(key('prices-changed'));
      expect(list.top, greaterThanOrEqualTo(raise.bottom));
      expect(list.left, raise.left);
      expect(list.right, lessThanOrEqualTo(360));
    });
  });
}

/// A size whose price went from 9.95 to 10.95.
Map<String, dynamic> size_(String? category, String? dish, String? name) => size(category, dish, name, '9.95', '10.95');
