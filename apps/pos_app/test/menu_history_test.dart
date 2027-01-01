import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show adminToken;
import 'hub.dart';
import 'option_cost_test.dart' show optionsCatalog;

/// The menu's history (docs/menu-editor-look.md, "The history says what was changed"): every save of the menu,
/// newest first, with when it was, whose, and what it changed. The words for a change are the hub's
/// (`backend/src/pos/menu/history.py`, held by its own tests), and so is what a dish is called. These tests are about
/// the box: that it heads a save as the page of price changes does, says every change under what was changed, goes on
/// to the older saves at a press, and what it says where the hub gives it none.

Finder key(String name) => find.byKey(ValueKey(name));

Map<String, dynamic> change(String what, [List<String> says = const [], String did = 'changed']) => {
  'what': what,
  'did': did,
  'says': says,
};

/// A save as the hub tells one.
Map<String, dynamic> saved(
  int save,
  String at,
  List<Map<String, dynamic>> lines, {
  String by = 'Mike',
  int more = 0,
  String? ahead,
  String? named,
}) => {
  'save': save,
  'at': at,
  'ahead': ahead,
  'ahead_changed': null,
  'ahead_changed_by': null,
  'ahead_back_from': null,
  'ahead_early': false,
  'ahead_name': named,
  'by': by,
  'lines': lines,
  'more': more,
};

DateTime noon() => DateTime(2026, 12, 8, 12);

/// A morning of two saves and one of the day before.
List<Map<String, dynamic>> morning() => [
  saved(94, '2026-12-08T09:05:00', [
    change("General Tso's Chicken", ['Quart: \$24.95 to \$25.95', 'Prints at: Wok 2, as its category before']),
    change('New dish: Crab Rangoon', ['8 pieces: \$8.95'], 'added'),
  ]),
  saved(61, '2026-12-08T08:40:00', [change('Dish deleted: Egg Roll (2)', const [], 'removed')], by: 'Holly'),
  saved(60, '2026-12-07T21:15:00', [
    change('Option group: Rice', ['Brown rice: +\$1.50 to +\$2.00']),
  ]),
];

/// What a week of a busy menu looks like: long names, prices kept for a day, a file read in, and more than one page.
List<Map<String, dynamic>> week() => [
  ...morning(),
  saved(
    52,
    '2026-12-07T04:00:00',
    [
      change('Chicken with Garlic Sauce and Steamed Vegetables', [
        'Pint: \$12.95 to \$13.95',
        'Quart: \$22.95 to \$24.95',
      ]),
      change('Menu: Dinner', ['Its dishes stand in another order', 'Hours: always. Before: Mon to Wed, 11 AM to 3 PM']),
    ],
    ahead: '2026-12-01T10:00:00',
    named: 'Winter menu',
  ),
  saved(
    40,
    '2026-12-04T15:20:00',
    [
      change('The categories', ['Stand in another order']),
      change('Wonton Soup', ['Chinese name: 雲吞湯, none before', 'Cost to make: \$1.10, none before']),
    ],
    by: 'an import of the menu',
    more: 211,
  ),
  saved(12, '2026-11-20T10:00:00', [
    change('New option group: Sauce', ['Brown sauce', 'White sauce'], 'added'),
  ]),
];

/// The editor with [fill] behind it, and its history asked for.
Future<Terminal> open(WidgetTester tester, void Function(Hub hub) fill) async {
  final t = await terminal(tester);
  t.hub.adminMenu = optionsCatalog();
  fill(t.hub);
  await tester.pumpWidget(
    HubLink(
      api: t.api,
      child: MaterialApp(
        theme: PosTheme.light(),
        home: MenuEditorScreen(api: t.api, settings: t.settings, token: adminToken, now: noon),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('History'));
  await tester.pumpAndSettle();
  return t;
}

/// Everything the box says, from the top down.
List<String> says(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: key('menu-history'), matching: find.bySubtype<Text>()),
  ))
    text.data ?? text.textSpan!.toPlainText(),
];

void main() {
  testWidgets('each save says when it was, whose, and what it changed, in the words of the menu', (tester) async {
    final t = await open(tester, (hub) => hub.menuHistory = morning());
    expect(find.text('Menu history'), findsOneWidget);
    expect(says(tester), [
      'Today at 9:05 AM',
      'Saved by Mike',
      "General Tso's Chicken",
      'Quart: \$24.95 to \$25.95',
      'Prints at: Wok 2, as its category before',
      'New dish: Crab Rangoon',
      '8 pieces: \$8.95',
      'Today at 8:40 AM',
      'Saved by Holly',
      'Dish deleted: Egg Roll (2)',
      'Yesterday at 9:15 PM',
      'Saved by Mike',
      'Option group: Rice',
      'Brown rice: +\$1.50 to +\$2.00',
    ]);
    // (what was put on the menu, taken off it and changed is told apart at a glance too)
    IconData sign(String line) =>
        tester.widget<Icon>(find.descendant(of: key('history-line:$line'), matching: find.byType(Icon))).icon!;
    expect(
      [sign('94:0'), sign('94:1'), sign('61:0')],
      [Icons.edit_outlined, Icons.add_circle_outline, Icons.remove_circle_outline],
    );
    expect(t.hub.menuHistoryAsks, [null]);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Menu history'), findsNothing);
  });

  testWidgets('a save of the whole menu says how many more things it changed', (tester) async {
    await open(tester, (hub) {
      hub.menuHistory = [
        saved(9, '2026-12-08T09:05:00', [change('Egg Roll (2)')], more: 211),
        saved(8, '2026-12-08T09:04:00', [change('Wonton Soup')], more: 1),
      ];
    });
    expect(says(tester).where((words) => words.startsWith('and ')), ['and 211 more', 'and 1 more']);
  });

  testWidgets('prices that started by themselves say who kept them for the day', (tester) async {
    await open(tester, (hub) {
      hub.menuHistory = [
        saved(9, '2026-12-08T04:00:00', [change('Egg Roll (2)')], ahead: '2026-12-01T10:00:00', named: 'Winter menu'),
      ];
    });
    expect(says(tester).take(2), ['Today at 4:00 AM', 'Winter menu · Kept for this day by Mike on Dec 1']);
  });

  testWidgets('a menu nobody saved yet says so', (tester) async {
    await open(tester, (hub) => hub.menuHistory = []);
    expect(find.text('No saved changes yet.'), findsOneWidget);
  });

  testWidgets('"Older saves" goes on where the list ended, and is gone at its end', (tester) async {
    final t = await open(
      tester,
      (hub) => hub
        ..menuHistory = morning()
        ..menuHistoryPage = 2,
    );
    expect(find.text('Yesterday at 9:15 PM'), findsNothing);
    final held = t.hub.menuHistoryHeld = Completer<void>();
    final where = tester.getRect(key('history-older'));
    await tester.tap(key('history-older'));
    await tester.tap(key('history-older')); // (before the wheel was even drawn)
    await tester.pump();
    expect(find.descendant(of: key('history-older'), matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(tester.getRect(key('history-older')), where, reason: 'the wheel turns in the place of the sign');
    await tester.tap(key('history-older'), warnIfMissed: false);
    held.complete();
    await tester.pumpAndSettle();
    expect(t.hub.menuHistoryAsks, [null, '61'], reason: 'what is asked for once is not asked for twice');
    expect(says(tester).where((words) => words.contains(' at ')), [
      'Today at 9:05 AM',
      'Today at 8:40 AM',
      'Yesterday at 9:15 PM',
    ]);
    expect(key('history-older'), findsNothing);
  });

  testWidgets('older saves that did not come are told where the button was, and asked for again there', (tester) async {
    final t = await open(
      tester,
      (hub) => hub
        ..menuHistory = morning()
        ..menuHistoryPage = 2,
    );
    t.hub.menuHistoryDown = true;
    await tester.tap(key('history-older'));
    await tester.pumpAndSettle();
    expect(find.text('The older saves could not be read. The hub is not answering.'), findsOneWidget);
    expect(find.text('Today at 9:05 AM'), findsOneWidget, reason: 'what was read stays up');
    t.hub.menuHistoryDown = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday at 9:15 PM'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('without its history no box comes up, and the editor says why', (tester) async {
    final t = await open(tester, (hub) => hub.menuHistory = null);
    expect(find.text("This hub is older than the menu's history: update it (sudo hubctl update)"), findsOneWidget);
    t.hub
      ..menuHistory = morning()
      ..menuHistoryDown = true;
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('The history of the menu could not be read. The hub is not answering.'), findsOneWidget);
    expect(find.text('Menu history'), findsNothing);
  });

  testWidgets("a manager's hour that ran out is said as such", (tester) async {
    final t = await open(
      tester,
      (hub) => hub
        ..menuHistory = morning()
        ..menuHistoryPage = 2,
    );
    t.hub.expiredTokens.add(adminToken);
    await tester.tap(key('history-older'));
    await tester.pumpAndSettle();
    const over = "The manager's hour here is over: go back and open the menu editor again.";
    expect(find.text(over), findsOneWidget);
  });

  testWidgets('a year of saves is built a screenful at a time', (tester) async {
    await open(tester, (hub) {
      hub.menuHistory = [
        for (var n = 30; n > 0; n--)
          saved(n * 100, '2026-12-08T09:05:00', [for (var dish = 0; dish < 40; dish++) change('Dish $n-$dish')]),
      ];
    });
    expect(find.text('Dish 30-0', skipOffstage: false), findsOneWidget);
    expect(find.text('Dish 29-39', skipOffstage: false), findsNothing);
  });
}
