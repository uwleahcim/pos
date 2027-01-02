import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/comes_over.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/moment.dart';
import 'package:pos_app/screens/report_cards.dart';
import 'package:pos_app/screens/theme.dart';

import 'costs_page_test.dart' show CostsHub;
import 'menu_editor_test.dart' show barSays, row;

/// How the menu editor looks and is laid out (docs/menu-editor-look.md): its list of cards, the parts of
/// what is open on cards in one column or two, a phone's editor over its list, the button that adds a dish
/// inside the list, and the mark of a menu just saved. What the editor does is in the tests of each thing
/// it edits; nothing here is about the menu itself.

Finder key(String name) => find.byKey(ValueKey(name));

const phone = Size(390, 844);
const tablet = Size(1180, 820);
const mac = Size(1440, 900);
const wide = Size(1920, 1080);

/// The small menu of the costs page's tests (four categories, seven dishes, eleven sizes), from a hub of
/// today: its option group says which tickets leave it off and what the words charge. With [more], that
/// many dishes more in a category of their own, for a list longer than a screen.
class LookHub extends CostsHub {
  LookHub({this.more = 0});

  final int more;

  @override
  Map<String, dynamic> catalog() {
    final json = super.catalog();
    final catalog = (json['catalog'] as Map).cast<String, dynamic>();
    for (final group in (catalog['group'] as List).cast<Map<String, dynamic>>()) {
      group['hidden_at'] = <String>[];
      group['word_factors'] = null;
    }
    catalog['word'] = <dynamic>[];
    if (more > 0) {
      (catalog['category'] as List).add(
        row('more', {
          'code': 'more',
          'names': {'en': 'More'},
          'parent': null,
          'station': 'wok1',
          'sort': 9,
        }),
      );
      for (var i = 0; i < more; i++) {
        (catalog['item'] as List).add(
          row('M$i', {
            'code': 'M$i',
            'category': 'more',
            'names': {'en': 'Dish number $i'},
            'station': null,
            'active': true,
            'attrs': <String, dynamic>{},
            'sort': i,
          }),
        );
        (catalog['variant'] as List).add(
          row('M$i:regular', {
            'id': 'M$i:regular',
            'item': 'M$i',
            'code': 'regular',
            'names': {'en': 'Regular'},
            'base_price': '9.95',
            'sort': 0,
            'active': true,
            'cost': null,
          }),
        );
      }
    }
    json['catalog'] = catalog;
    return json;
  }
}

/// The editor on a screen of [size], in the app's own theme: a look is tested in the theme the devices have.
Future<LookHub> showEditor(
  WidgetTester tester, {
  Size size = tablet,
  LookHub? hub,
  bool dark = false,
  double scale = 1,
  bool still = false,
}) async {
  hub ??= LookHub();
  final api = hub.api();
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? PosTheme.dark() : PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: still),
        child: child!,
      ),
      home: MenuEditorScreen(api: api, settings: api.settings, token: 'tok'),
    ),
  );
  await tester.pumpAndSettle();
  return hub;
}

/// Brings up the other of the editor's two lists (a dish's page has a part of the same name).
Future<void> showList(WidgetTester tester, String name) async {
  await tester.tap(find.descendant(of: key('editor-lists'), matching: find.text(name)));
  await tester.pumpAndSettle();
}

/// What scrolls the editor's list.
Finder get listScroll => find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;

/// Taps a row of the list. The list lays out only the rows near what shows, so a row further down is
/// scrolled to first.
Future<void> pick(WidgetTester tester, String row) async {
  final target = key('editor-row:$row');
  if (target.evaluate().isEmpty) {
    tester.state<ScrollableState>(listScroll).position.jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(target, 120, scrollable: listScroll);
  }
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The card a row of the list is drawn on.
Card cardOf(WidgetTester tester, String row) =>
    tester.widget<Card>(find.descendant(of: key('editor-row:$row'), matching: find.byType(Card)));

ColorScheme schemeOf(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold))).colorScheme;

/// A part's card without the room the card keeps under itself.
Rect part(WidgetTester tester, String name) {
  final all = tester.getRect(key('part:$name'));
  return Rect.fromLTRB(all.left, all.top, all.right, all.bottom - 12);
}

void main() {
  group('the list', () {
    testWidgets('a dish, a group and the pages ahead of them are rows of one make, and the open one is lit', (
      tester,
    ) async {
      await showEditor(tester);
      final scheme = schemeOf(tester);
      for (final row in ['item:GTC', 'item:EGGROLL']) {
        expect(cardOf(tester, row).color, isNull, reason: row); // the theme's card
      }
      for (final page in ['costs-tile', 'prices-tile', 'menus-tile']) {
        expect(
          find.descendant(of: key(page), matching: find.byType(Card)),
          findsOneWidget,
          reason: page,
        );
      }
      expect(find.byType(ListTile), findsNothing); // no row of another make beside them

      await tester.ensureVisible(key('editor-row:item:GTC'));
      await tester.pumpAndSettle(); // (at the list's end it springs back from what the test asked for)
      final before = tester.getRect(key('editor-row:item:GTC'));
      await pick(tester, 'item:GTC');
      expect(cardOf(tester, 'item:GTC').color, scheme.secondaryContainer);
      expect(cardOf(tester, 'item:EGGROLL').color, isNull);
      expect(tester.getRect(key('editor-row:item:GTC')), before); // lit, and no larger for it

      await pick(tester, 'item:EGGROLL');
      expect(cardOf(tester, 'item:GTC').color, isNull);
      expect(cardOf(tester, 'item:EGGROLL').color, scheme.secondaryContainer);

      // a category is opened from its name over its dishes, and lit the same way
      await pick(tester, 'category:mains');
      expect(find.text("Category: Chef's Specials"), findsOneWidget);
      final name = tester.widget<Material>(
        find.descendant(of: key('editor-row:category:mains'), matching: find.byType(Material)).first,
      );
      expect(name.color, scheme.secondaryContainer);

      await showList(tester, 'Option groups');
      expect(find.descendant(of: key('words-tile'), matching: find.byType(Card)), findsOneWidget);
      await pick(tester, 'group:rice');
      expect(cardOf(tester, 'group:rice').color, scheme.secondaryContainer);
    });

    testWidgets('which of the two lists is up is said by the app\'s buttons for it, with no tick', (tester) async {
      await showEditor(tester);
      final lists = find.byKey(const ValueKey('editor-lists'));
      expect(tester.widget(lists), isA<ExpressiveButtonGroup<Object?>>());
      expect(find.byWidgetPredicate((w) => w is SegmentedButton), findsNothing);
      expect(find.descendant(of: lists, matching: find.byIcon(Icons.check)), findsNothing);
      // tapped, the other list is up and the buttons are where they were
      final at = tester.getRect(lists);
      await showList(tester, 'Option groups');
      expect(key('editor-row:group:rice'), findsOneWidget);
      expect(key('editor-row:item:GTC'), findsNothing);
      expect(tester.getRect(lists), at);
    });

    testWidgets('the mark of a change has its room from the start: a dish\'s words are no narrower once it is there', (
      tester,
    ) async {
      await showEditor(tester);
      await pick(tester, 'item:GTC');
      final name = find.descendant(of: key('editor-row:item:GTC'), matching: find.text("General Tso's Chicken"));
      final row = tester.getRect(key('editor-row:item:GTC'));
      final words = tester.getRect(name);
      expect(find.descendant(of: key('editor-row:item:GTC'), matching: find.byIcon(Icons.edit)), findsNothing);
      await tester.enterText(key('GTC:quart/price'), '25.95');
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('editor-row:item:GTC'), matching: find.byIcon(Icons.edit)), findsOneWidget);
      expect(tester.getRect(key('editor-row:item:GTC')), row);
      expect(tester.getRect(name), words);
      // (the room is the row's last 24: the words end before it also in a row that has no mark)
      expect(words.right, lessThanOrEqualTo(row.right - 24));
    });

    testWidgets('a search that finds nothing says so in the middle of the list, and the cross brings the list back', (
      tester,
    ) async {
      await showEditor(tester);
      expect(find.byTooltip('Clear'), findsNothing);
      await tester.enterText(key('editor-find'), 'pizza');
      await tester.pumpAndSettle();
      expect(key('editor-row:item:GTC'), findsNothing);
      expect(tester.widget(key('editor-none')), isA<MiddleWords>());
      expect(find.text('No dish has that in its name.'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(key('editor-none'), findsNothing);
      expect(key('editor-row:item:GTC'), findsOneWidget);
      expect(tester.widget<TextField>(key('editor-find')).controller!.text, isEmpty);

      // a search that finds something lists it under its category, as before
      await tester.enterText(key('editor-find'), 'tso');
      await tester.pumpAndSettle();
      expect(key('editor-row:item:GTC'), findsOneWidget);
      expect(key('editor-row:item:EGGROLL'), findsNothing);
      expect(key('editor-row:category:mains'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      await showList(tester, 'Option groups');
      await tester.enterText(key('editor-find'), 'pizza');
      await tester.pumpAndSettle();
      expect(find.text('No option group has that in its name.'), findsOneWidget);
    });

    testWidgets('a long menu is laid out as it comes into view, not all at once', (tester) async {
      await showEditor(tester, hub: LookHub(more: 400));
      final rows = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('editor-row:item:'),
        skipOffstage: false,
      );
      expect(rows.evaluate().length, lessThan(40));
      // and the last of them is reached
      await tester.scrollUntilVisible(key('editor-row:item:M399'), 2000, scrollable: listScroll);
      await tester.pump();
      expect(key('editor-row:item:M399'), findsOneWidget);
    });

    for (final (name, size) in [('a tablet', tablet), ('a Mac', mac), ('a wide screen', wide)]) {
      testWidgets('the button that adds a dish stands at the foot of the list, never over the editor: $name', (
        tester,
      ) async {
        await showEditor(tester, size: size, hub: LookHub(more: 30));
        await pick(tester, 'item:GTC');
        final button = tester.getRect(find.byType(FloatingActionButton));
        final editor = tester.getRect(find.byType(ItemEditor));
        expect(button.left, greaterThanOrEqualTo(0));
        expect(button.right, lessThanOrEqualTo(340 - 16 + 0.5));
        expect(button.right, lessThan(editor.left));
        expect(button.bottom, lessThanOrEqualTo(size.height - 16 + 0.5));
        // the other list's button is longer, and stands in the list as well
        await showList(tester, 'Option groups');
        final other = tester.getRect(find.byType(FloatingActionButton));
        expect(find.text('New option group'), findsOneWidget);
        expect(other.left, greaterThanOrEqualTo(8));
        expect(other.right, button.right);
        // the last dish of a long list can be brought up clear of the button
        await showList(tester, 'Dishes');
        await tester.scrollUntilVisible(key('editor-row:item:M29'), 2000, scrollable: listScroll);
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(key('editor-row:item:M29')).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(FloatingActionButton)).top),
        );
      });
    }
  });

  group('what is open', () {
    testWidgets('a dish\'s parts are cards, in one column on a tablet in the order a dish is set up in', (
      tester,
    ) async {
      await showEditor(tester);
      await pick(tester, 'item:GTC');
      const parts = ['names', 'prints-at', 'sizes', 'on-the-menu', 'groups', 'goes-with'];
      for (final name in parts) {
        expect(tester.widget(key('part:$name')), isA<ReportCard>(), reason: name);
      }
      expect(find.descendant(of: find.byType(ItemEditor), matching: find.byType(Divider)), findsNothing);
      // each under the one before it, all of one width, no wider than a report's column and in the middle
      // of the room beside the list
      final first = part(tester, 'names');
      expect(first.width, ReportPage.columnAtMost);
      final pane = Rect.fromLTRB(341, 0, tablet.width, tablet.height);
      expect(first.center.dx, moreOrLessEquals(pane.center.dx, epsilon: 0.5));
      for (var i = 1; i < parts.length; i++) {
        final above = tester.getRect(key('part:${parts[i - 1]}')), below = tester.getRect(key('part:${parts[i]}'));
        expect(below.top, above.bottom, reason: parts[i]);
        expect((below.left, below.right), (first.left, first.right), reason: parts[i]);
      }
      // a part says its name large at its top, as a report's part does
      for (final name in ['Prints at', 'Sizes and prices', 'On the menu', 'Option groups', 'Goes with']) {
        expect(find.widgetWithText(ReportHeading, name), findsOneWidget, reason: name);
      }
      // the dish's own name heads the page, over the cards and as wide as they are
      final title = tester.getRect(
        find.descendant(of: find.byType(ItemEditor), matching: find.text("General Tso's Chicken")).first,
      );
      expect(title.bottom, lessThanOrEqualTo(first.top));
      expect(title.left, greaterThanOrEqualTo(first.left));
      expect(tester.getRect(find.byType(Switch).first).right, lessThanOrEqualTo(first.right));
    });

    testWidgets('a wide screen has them in two columns, and a size added moves no card of the other column', (
      tester,
    ) async {
      await showEditor(tester, size: wide);
      await pick(tester, 'item:GTC');
      final names = part(tester, 'names'), prints = part(tester, 'prints-at');
      expect(names.width, ReportPage.columnAtMost);
      expect(prints.width, ReportPage.columnAtMost);
      expect(prints.left, names.right + 12);
      expect(prints.top, names.top); // the two columns start level
      for (final name in ['sizes']) {
        expect(part(tester, name).left, names.left, reason: name);
      }
      for (final name in ['on-the-menu', 'groups', 'goes-with']) {
        expect(part(tester, name).left, prints.left, reason: name);
      }
      final right = {
        for (final name in ['prints-at', 'on-the-menu', 'groups', 'goes-with']) name: part(tester, name),
      };
      final sizes = part(tester, 'sizes');
      await tester.tap(find.text('Add a size'));
      await tester.pumpAndSettle();
      expect(part(tester, 'sizes').height, greaterThan(sizes.height));
      for (final name in right.keys) {
        expect(part(tester, name), right[name], reason: name);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('boxes end at the edge of their card: two to a line on a tablet, one on a phone', (tester) async {
      await showEditor(tester);
      await pick(tester, 'item:GTC');
      var card = part(tester, 'names');
      var en = tester.getRect(key('GTC/en')), zh = tester.getRect(key('GTC/zh'));
      var kitchen = tester.getRect(key('GTC/kitchen'));
      expect(en.left, card.left + 14);
      expect(zh.right, card.right - 14);
      expect(en.width, zh.width);
      expect(zh.left, en.right + 12);
      expect(en.top, zh.top);
      expect((kitchen.left, kitchen.width), (en.left, en.width));
      expect(kitchen.top, greaterThan(en.bottom));
      // the station's box is as wide as a name's, under the same edge
      final station = tester.getRect(find.byType(DropdownButtonFormField<String?>));
      expect((station.left, station.width), (en.left, en.width));
      await tester.pumpWidget(const SizedBox());

      await showEditor(tester, size: phone);
      await pick(tester, 'item:GTC');
      card = part(tester, 'names');
      en = tester.getRect(key('GTC/en'));
      zh = tester.getRect(key('GTC/zh'));
      kitchen = tester.getRect(key('GTC/kitchen'));
      for (final box in [en, zh, kitchen]) {
        expect((box.left, box.right), (card.left + 14, card.right - 14));
      }
      expect(zh.top, greaterThan(en.bottom));
      expect(kitchen.top, greaterThan(zh.bottom));
      expect(card.left, 12);
      expect(card.right, phone.width - 12);
      expect(tester.takeException(), isNull);
    });

    for (final (name, size, scale) in [
      ('a small phone', const Size(320, 568), 1.0),
      ('a phone with large type', phone, 1.3),
      ('a tablet held upright', const Size(768, 1024), 1.0),
      ('a tablet', tablet, 1.0),
      ('a Mac', mac, 1.0),
      ('a wide screen', wide, 1.0),
    ]) {
      testWidgets('a dish, a category, a group and the words page run off no edge: $name', (tester) async {
        await showEditor(tester, size: size, scale: scale);
        Future<void> through(Type editor) async {
          expect(tester.takeException(), isNull, reason: '$editor');
          final page = tester.getRect(find.byType(editor));
          expect(page.left, greaterThanOrEqualTo(0));
          expect(page.right, lessThanOrEqualTo(size.width));
          for (final card in tester.widgetList(find.byType(ReportCard))) {
            final at = tester.getRect(find.byWidget(card));
            expect(at.left, greaterThanOrEqualTo(page.left), reason: '$editor');
            expect(at.right, lessThanOrEqualTo(page.right), reason: '$editor');
          }
          if (key('menu-editor-back').evaluate().isNotEmpty) {
            await tester.tap(key('menu-editor-back'));
            await tester.pumpAndSettle();
          }
        }

        await pick(tester, 'item:GTC');
        await through(ItemEditor);
        await pick(tester, 'category:mains');
        await through(CategoryEditor);
        await showList(tester, 'Option groups');
        await pick(tester, 'group:rice');
        await through(GroupEditor);
        await tester.tap(key('words-tile'));
        await tester.pumpAndSettle();
        await through(WordsEditor);
      });
    }

    testWidgets('an option group: its rules beside its tickets and words on a wide screen, its options across both', (
      tester,
    ) async {
      await showEditor(tester, size: wide);
      await showList(tester, 'Option groups');
      await pick(tester, 'group:rice');
      final rules = part(tester, 'rules'), tickets = part(tester, 'tickets'), words = part(tester, 'words');
      final options = part(tester, 'options');
      expect(tickets.left, rules.right + 12);
      expect(tickets.top, rules.top);
      expect(words.left, tickets.left);
      expect((options.left, options.right), (rules.left, tickets.right));
      expect(options.top, greaterThanOrEqualTo(rules.bottom));
      expect(options.top, greaterThanOrEqualTo(words.bottom));
      // the three boxes of how many are picked stand on one line
      final least = tester.getRect(key('rice/min')), most = tester.getRect(key('rice/max'));
      final free = tester.getRect(key('rice/free'));
      expect({least.top, most.top, free.top}, hasLength(1));
      expect((least.left, free.right), (rules.left + 14, rules.right - 14));
      await tester.pumpWidget(const SizedBox());

      // on a phone two of them, their names in full, and the third under the first
      await showEditor(tester, size: phone);
      await showList(tester, 'Option groups');
      await pick(tester, 'group:rice');
      final a = tester.getRect(key('rice/min')), b = tester.getRect(key('rice/max'));
      final c = tester.getRect(key('rice/free'));
      expect(a.top, b.top);
      expect(c.top, greaterThan(a.bottom));
      expect((c.left, c.width), (a.left, a.width));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an option that a dish comes with is a lit button, not a ticked box', (tester) async {
      await showEditor(tester);
      await showList(tester, 'Option groups');
      await pick(tester, 'group:rice');
      expect(find.byType(Checkbox), findsNothing);
      FilterChip chip() => tester.widget<FilterChip>(key('rice:white/default'));
      expect(chip().selected, isTrue);
      final at = tester.getRect(key('rice:white/default'));
      await tester.ensureVisible(key('rice:white/default'));
      await tester.pump();
      await tester.tap(key('rice:white/default'));
      await tester.pumpAndSettle();
      expect(chip().selected, isFalse);
      expect(tester.getSize(key('rice:white/default')), at.size); // as wide lit as plain
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('with nothing picked the room beside the list says so in its middle', (tester) async {
      await showEditor(tester);
      expect(tester.widget(key('empty-detail')), isA<MiddleWords>());
      expect(find.text('Pick a dish, a category or an option group.'), findsOneWidget);
      final words = tester.getRect(find.text('Pick a dish, a category or an option group.'));
      expect(words.center.dx, moreOrLessEquals(341 + (tablet.width - 341) / 2, epsilon: 0.5));
    });
  });

  group('on a phone', () {
    testWidgets('what is picked comes up over the list, and the list is where it was on the way back', (tester) async {
      await showEditor(tester, size: phone, hub: LookHub(more: 60));
      expect(find.byType(ComesOver), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      final list = tester.state<ScrollableState>(listScroll).position;
      final scrolled = list.pixels;
      expect(scrolled, greaterThan(1000));
      final row = find.byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('editor-row:item:M'),
      );
      await tester.tap(row.at(2));
      // on its way up both are there
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(key('editor-over'), findsOneWidget);
      expect(row, findsWidgets);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      // up: the list is under it, not drawn, and the button that adds a dish is away
      expect(find.byType(ItemEditor), findsOneWidget);
      expect(row, findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.tap(key('menu-editor-back'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemEditor), findsNothing);
      expect(row, findsWidgets);
      expect(tester.state<ScrollableState>(listScroll).position.pixels, scrolled);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('a device set to reduce motion has the editor there at once', (tester) async {
      await showEditor(tester, size: phone, still: true);
      await tester.tap(key('editor-row:item:GTC'));
      await tester.pump();
      expect(find.byType(ItemEditor), findsOneWidget);
      expect(key('editor-row:item:GTC'), findsNothing);
      await tester.pumpAndSettle();
      await tester.tap(key('menu-editor-back'));
      await tester.pump();
      expect(find.byType(ItemEditor), findsNothing);
      expect(key('editor-row:item:GTC'), findsOneWidget);
    });

    testWidgets('the bar says the revision under the name, and the name stands where it stood', (tester) async {
      for (final size in [phone, const Size(1366, 1024)]) {
        await showEditor(tester, size: size);
        expect(barSays(tester), ('Menu editor', 'revision 7'));
        // under the name, from the same edge, and before the first of the bar's buttons
        final name = tester.getRect(find.text('Menu editor')), revision = tester.getRect(key('menu-revision'));
        expect(revision.top, greaterThanOrEqualTo(name.bottom));
        expect(revision.left, name.left);
        expect(revision.right, lessThanOrEqualTo(tester.getRect(find.byTooltip('History')).left));
        // where the bar of any other page has its name, and where it stood until the menu was read
        expect(name.center.dy, closeTo(kToolbarHeight / 2, 0.6));
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('a menu just saved', () {
    testWidgets('the button says Saved on the green of what is done, with the mark of it, until the next change', (
      tester,
    ) async {
      final hub = await showEditor(tester);
      // as the editor opens nothing was saved here: no mark
      expect(find.text('Saved'), findsOneWidget);
      expect(key('menu-saved'), findsNothing);
      final bar = [
        for (final button in ['History', 'Reload']) tester.getRect(find.byTooltip(button)),
        tester.getRect(find.text('Check')),
        tester.getRect(key('menu-save-words')),
      ];

      await pick(tester, 'item:GTC');
      await tester.enterText(key('GTC:quart/price'), '25.95');
      await tester.pumpAndSettle();
      expect(key('menu-saved'), findsNothing);
      // the button is as wide saying "Save 1" as saying "Saved": typing moved nothing in the bar
      List<Rect> barNow() => [
        for (final button in ['History', 'Reload']) tester.getRect(find.byTooltip(button)),
        tester.getRect(find.text('Check')),
        tester.getRect(key('menu-save-words')),
      ];
      expect(barNow(), bar);
      await tester.tap(find.text('Save 1'));
      await tester.pump(); // sent
      await tester.pump(); // answered, and the menu read again
      await tester.pump();
      await tester.pump();
      expect(hub.sent, hasLength(1));
      expect(find.text('Saved 1 change. Every terminal has the new menu within seconds.'), findsOneWidget);
      // the mark springs in once
      expect(tester.widget(key('menu-saved')), isA<ShapeBadge>());
      expect(tester.widget<ShapeBadge>(key('menu-saved')).arrives, isTrue);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 12),
      );
      final colors = PosColors.of(tester.element(find.byType(Scaffold)));
      final saved = tester.widget<FilledButton>(key('menu-save-words'));
      expect(saved.onPressed, isNull);
      expect(saved.style!.backgroundColor!.resolve({WidgetState.disabled}), colors.fired);
      expect(saved.style!.foregroundColor!.resolve({WidgetState.disabled}), colors.firedText);
      expect(find.text('Saved'), findsOneWidget);
      // and the save moved nothing either
      expect(barNow(), bar);

      // the next change takes the mark away, and taking the change back does not bring it again
      final price = find.descendant(of: key('GTC:quart/price'), matching: find.byType(EditableText));
      final was = tester.widget<EditableText>(price).controller.text;
      await tester.enterText(key('GTC:quart/price'), '26.95');
      await tester.pumpAndSettle();
      expect(key('menu-saved'), findsNothing);
      expect(find.text('Save 1'), findsOneWidget);
      await tester.enterText(key('GTC:quart/price'), was);
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(key('menu-saved'), findsNothing);
      expect(tester.widget<FilledButton>(key('menu-save-words')).style, isNull);
    });

    testWidgets('on a phone the round Save button has it, and several changes are said as several', (tester) async {
      await showEditor(tester, size: phone);
      await pick(tester, 'item:GTC');
      await tester.enterText(key('GTC:quart/price'), '25.95');
      await tester.enterText(key('GTC/zh'), '左宗棠鸡');
      await tester.pumpAndSettle();
      await tester.tap(key('menu-save'));
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 12),
      );
      expect(find.byTooltip('Saved'), findsOneWidget);
      expect(find.descendant(of: key('menu-save'), matching: key('menu-saved')), findsOneWidget);
    });

    testWidgets('a device set to reduce motion has the mark there, and nothing moving', (tester) async {
      await showEditor(tester, still: true);
      await pick(tester, 'item:GTC');
      await tester.enterText(key('GTC:quart/price'), '25.95');
      await tester.pump();
      await tester.tap(find.text('Save 1'));
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(key('menu-saved'), findsOneWidget);
      final mark = tester.getRect(key('menu-saved'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getRect(key('menu-saved')), mark);
    });

    testWidgets('a save the hub refuses leaves no mark', (tester) async {
      final hub = await showEditor(tester);
      hub.refuse = 422;
      await pick(tester, 'item:GTC');
      await tester.enterText(key('GTC:quart/price'), '25.95');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(key('menu-saved'), findsNothing);
      expect(find.text('Save 1'), findsOneWidget);
    });
  });

  testWidgets('in the dark the lit row and the cards are told from the ground they stand on', (tester) async {
    await showEditor(tester, dark: true);
    await pick(tester, 'item:GTC');
    final scheme = schemeOf(tester);
    expect(scheme.brightness, Brightness.dark);
    expect(cardOf(tester, 'item:GTC').color, scheme.secondaryContainer);
    expect(scheme.secondaryContainer, isNot(scheme.surfaceContainerLow));
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(theme.cardTheme.color, isNot(theme.scaffoldBackgroundColor));
    expect(tester.takeException(), isNull);
  });
}
