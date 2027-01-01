import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/menu_hours.dart' show setOwnPrice;
import 'package:pos_app/own_prices.dart';
import 'package:pos_app/screens/menu_costs.dart';
import 'package:pos_app/screens/raise_prices_dialog.dart';

import 'costs_page_test.dart' show key, said, stand;
import 'menu_editor_test.dart' show row;
import 'option_cost_test.dart' show optionsCatalog;
import 'option_prices_test.dart' show AddsHub, changesOf;
import 'own_prices_test.dart' show keepingOwn, latePint, lateQuart, lunchPint, manyOwn, ownBoxOf, ownHub, typeOwn;
import 'prices_page_test.dart' show boxOf, bring, costs, menusOfTheirOwn, open, pumpPrices;
import 'raise_options_test.dart' as adds show options, toggle;
import 'raise_prices_test.dart' show canShow, of, openRaise, percent, raise, round, save, show;

/// The prices menus have of their own, raised with the usual ones (docs/prices-page.md, "The prices a menu has
/// of its own"): the box of a raise has a switch for them, on until somebody turns it off, and can take one
/// menu's own prices alone. These tests hold what a raise comes to for them, that it is reckoned from the
/// price that menu has, that a price somebody typed stays, that the box says all of it before anything is
/// shown, that nothing is sent before Save, and that nothing in the box moves.

const lunchRoll = 'lunch:EGGROLL@EGGROLL:regular';

/// The small menu's own prices, and one more: Lunch sells the egg roll at $4.50. So Lunch has two, of dishes of
/// two categories, and Late night two of one dish.
void fourOwn(Map<String, dynamic> catalog) {
  menusOfTheirOwn(catalog);
  (catalog['entry'] as List).add(
    row('lunch:EGGROLL', {
      'id': 'lunch:EGGROLL',
      'menu': 'lunch',
      'item': 'EGGROLL',
      'price_overrides': {'EGGROLL:regular': '4.50'},
    }),
  );
}

/// Lunch alone has prices of its own: the egg roll's, and the pint's.
void lunchAlone(Map<String, dynamic> catalog) {
  fourOwn(catalog);
  for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
    if (entry['menu'] == 'late') entry['price_overrides'] = <String, dynamic>{};
  }
}

/// The four of [fourOwn], the egg roll on Lunch for a few cents.
void centsForOne(Map<String, dynamic> catalog) {
  fourOwn(catalog);
  for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
    if (entry['id'] == 'lunch:EGGROLL') entry['price_overrides'] = {'EGGROLL:regular': '0.20'};
  }
}

/// The menu with what the options add, and with what [also] puts on its menus.
MenuCatalog menu([void Function(Map<String, dynamic>) also = fourOwn]) {
  final json = optionsCatalog(costs: costs);
  also((json['catalog'] as Map).cast<String, dynamic>());
  return MenuCatalog.fromJson(json);
}

/// What is asked of a price by [by], as [raiseOwnPlan] takes it.
RaiseHow by(String by, {bool amount = false, bool down = false}) => (by: by, amount: amount, down: down);

RaisePlan plan(
  MenuCatalog catalog, {
  RaiseHow? how,
  RaiseRound round = RaiseRound.cent,
  String? category,
  String? menu,
  Map<String, String> raised = const {},
}) => raiseOwnPlan(
  catalog,
  costCategories(catalog),
  how: how ?? by('10'),
  round: round,
  category: category,
  menu: menu,
  raised: raised,
);

/// Another price typed in the box of a menu's own: what the page writes.
void typed(MenuCatalog catalog, String id, String price) =>
    ownPricesOf(catalog, catalog.all('variant')).singleWhere((own) => own.id == id).set(price);

/// A hub whose menu has those own prices, and options that add.
AddsHub hubOfOwn([void Function(Map<String, dynamic>) also = fourOwn]) => keepingOwn(AddsHub(), also);

SwitchListTile toggle(WidgetTester tester) => tester.widget<SwitchListTile>(key('raise-own'));

/// Turns the switch of the box for the prices menus have of their own.
Future<void> turnOwn(WidgetTester tester) async {
  final knob = find.descendant(of: key('raise-own'), matching: find.byType(Switch));
  await tester.ensureVisible(knob);
  await tester.pumpAndSettle();
  await tester.tap(knob);
  await tester.pumpAndSettle();
}

/// What the boxes of the menus' own prices hold, each brought on to the screen first: the list builds only
/// the lines near what it shows.
Future<List<String>> ownBoxes(WidgetTester tester, List<String> ids) async => [
  for (final id in ids) await _ownBox(tester, id),
];
Future<String> _ownBox(WidgetTester tester, String id) async {
  await bring(tester, 'prices-own/$id');
  return ownBoxOf(tester, id);
}

const all = [lunchRoll, latePint, lunchPint, lateQuart];

/// The own prices a save sent, by what each is called.
Map<String, String> ownSent(Map<String, dynamic> body) => {
  for (final change in (body['changes'] as List).cast<Map<String, dynamic>>())
    if (change['kind'] == 'entry')
      for (final MapEntry(key: size, value: price) in ((change['data'] as Map)['price_overrides'] as Map).entries)
        ownPriceId('${(change['data'] as Map)['id']}', '$size'): '$price',
};

/// The names of what can be picked under "Of", as the list says them once it is open.
Future<List<String>> ofWhat(WidgetTester tester) async {
  await tester.ensureVisible(key('raise-of'));
  await tester.tap(key('raise-of'));
  await tester.pumpAndSettle();
  final names = [
    for (final item in tester.widgetList<DropdownMenuItem<Object?>>(
      find.byWidgetPredicate((widget) => widget is DropdownMenuItem),
    ))
      (item.child as Text).data!,
  ];
  await tester.tapAt(const Offset(2, 2)); // (closed again, nothing picked)
  await tester.pumpAndSettle();
  return names.toSet().toList();
}

void main() {
  group('what a raise does to the prices menus have of their own', () {
    test('what the box answers with: one menu\'s alone takes those and nothing else, whatever was asked for', () {
      expect(const RaiseBy('5', RaiseRound.cent, null, own: true).own, isTrue);
      expect(const RaiseBy('5', RaiseRound.cent, 'mains', own: true).own, isTrue); // (with one category too)
      expect(const RaiseBy('5', RaiseRound.cent, null).own, isFalse);
      const alone = RaiseBy('5', RaiseRound.cent, null, menu: 'lunch', options: true);
      expect((alone.menu, alone.own, alone.options), ('lunch', true, false));
      expect(const RaiseBy('5', RaiseRound.cent, null, menu: 'lunch', own: false).own, isTrue);
    });

    test('every one goes up, reckoned from the price that menu has, in the order of the page', () {
      final got = plan(menu());
      expect(got.prices, {lunchRoll: '4.95', latePint: '13.15', lunchPint: '10.95', lateQuart: '15.40'});
      expect(got.prices.keys, all);
      expect((got.up, got.same, got.typed, got.nothing, got.all), (4, 0, 0, 0, 4));
      // the first of them is the example, and says which menu's it is: they are more menus' than one
      expect(got.like, (dish: 'Egg Roll (2)', size: 'Regular, on Lunch', was: '4.50', now: '4.95'));
    });

    test('rounded as the usual prices are', () {
      final catalog = menu();
      expect(plan(catalog, round: RaiseRound.quarter).prices, {
        lunchRoll: '5.00',
        latePint: '13.25',
        lunchPint: '11.00',
        lateQuart: '15.50',
      });
      final same = plan(catalog, how: by('5'), round: RaiseRound.same);
      expect(same.prices, {lunchRoll: '4.50', latePint: '12.95', lunchPint: '10.95', lateQuart: '15.00'});
      expect((same.up, same.same), (3, 1));
      expect(same.like?.dish, "General Tso's Chicken"); // the first that goes up, not the first there is
      final none = plan(catalog, how: by('1'), round: RaiseRound.same);
      expect((none.up, none.same, none.like), (0, 4, null));
    });

    test('of one category, or of one menu alone', () {
      final catalog = menu();
      expect(plan(catalog, category: 'mains').prices.keys, [latePint, lunchPint, lateQuart]);
      expect(plan(catalog, category: 'drinks').prices, isEmpty);
      final lunch = plan(catalog, menu: 'lunch');
      expect(lunch.prices, {lunchRoll: '4.95', lunchPint: '10.95'});
      expect(plan(catalog, menu: 'late').prices, {latePint: '13.15', lateQuart: '15.40'});
      expect(plan(catalog, menu: 'food').prices, isEmpty);
      // one menu's: the sentence says whose they are, and the example need not
      expect(lunch.like, (dish: 'Egg Roll (2)', size: 'Regular', was: '4.50', now: '4.95'));
      // of a category where one menu alone has any, the sentence is still of the menus together: the example
      // says which it is
      expect(plan(catalog, category: 'apps').like?.size, 'Regular, on Lunch');
      // and where one menu alone has any at all, it is said once
      expect(plan(menu(lunchAlone)).like?.size, 'Regular');
      expect(plan(menu(lunchAlone), category: 'apps').like?.size, 'Regular');
    });

    test('a price somebody typed stays as typed; one a raise before put there is raised anew', () {
      final catalog = menu();
      typed(catalog, lunchRoll, '4.75');
      typed(catalog, lateQuart, '14.42'); // a raise of 3% before this one
      final got = plan(catalog, raised: const {lateQuart: '14.42'});
      expect(got.prices, {latePint: '13.15', lunchPint: '10.95', lateQuart: '15.40'}); // not 15.86
      expect((got.up, got.typed, got.all), (3, 1, 4));
      // a raised price typed over is somebody's own
      typed(catalog, lateQuart, '15.00');
      final then = plan(catalog, raised: const {lateQuart: '14.42'});
      expect(then.prices.keys, [latePint, lunchPint]);
      expect(then.typed, 2);
      // and the menu's price typed again is no price of somebody's, however it is written
      typed(catalog, lateQuart, '14');
      expect(plan(catalog).prices[lateQuart], '15.40');
    });

    test('a price as the spreadsheet wrote it is reckoned as the amount it is, and stays as written where it '
        'does not go up', () {
      final catalog = menu((catalog) {
        fourOwn(catalog);
        for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
          if (entry['id'] == 'lunch:EGGROLL') entry['price_overrides'] = {'EGGROLL:regular': '4.5'};
        }
      });
      expect(plan(catalog).prices[lunchRoll], '4.95');
      final stays = plan(catalog, how: by('1'), round: RaiseRound.same);
      expect((stays.prices[lunchRoll], stays.same), ('4.5', 4));
    });

    test('left out: one typed since the menu was read, one that is gone since, and one of a dish whose price is '
        'typed as it rings', () {
      final catalog = menu((catalog) {
        fourOwn(catalog);
        (catalog['entry'] as List).add(
          row('lunch:LOBSTER', {
            'id': 'lunch:LOBSTER',
            'menu': 'lunch',
            'item': 'LOBSTER',
            'price_overrides': {'LOBSTER:regular': '30.00'},
          }),
        );
      });
      setOwnPrice(catalog.get('entry', 'late:GTC')!, 'GTC:lunch', '9.00'); // (the menu has none to raise from)
      setOwnPrice(catalog.get('entry', 'lunch:GTC')!, 'GTC:pint', null); // (it sells at the usual price again)
      final got = plan(catalog);
      expect(got.prices.keys, [lunchRoll, latePint, lateQuart]);
      expect(got.all, 3);
    });

    test('one the menu does not sell now is raised with the others', () {
      final catalog = menu((catalog) {
        fourOwn(catalog);
        for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
          if (entry['id'] == 'lunch:EGGROLL') entry['visible'] = false;
        }
        for (final menu in (catalog['menu'] as List).cast<Map<String, dynamic>>()) {
          if (menu['code'] == 'late') menu['active'] = false;
        }
      });
      expect(plan(catalog).prices.keys, all);
    });

    test('lowered, and by an amount of money, as the usual prices are; never to nothing', () {
      final catalog = menu();
      final down = plan(catalog, how: by('10', down: true));
      expect(down.prices, {lunchRoll: '4.05', latePint: '10.75', lunchPint: '8.95', lateQuart: '12.60'});
      expect((down.up, down.down), (4, true));
      expect(plan(catalog, how: by('0.50', amount: true)).prices, {
        lunchRoll: '5.00',
        latePint: '12.45',
        lunchPint: '10.45',
        lateQuart: '14.50',
      });
      final off = plan(catalog, how: by('10', amount: true, down: true));
      expect(off.prices, {lunchRoll: '4.50', latePint: '1.95', lunchPint: '9.95', lateQuart: '4.00'});
      expect((off.up, off.nothing, off.same, off.all), (2, 2, 0, 4));
    });
  });

  group('what the box says of them', () {
    const both = ['Late night', 'Lunch'];

    test('what a raise comes to', () {
      final catalog = menu();
      expect(
        raiseOwnSays(plan(catalog), both),
        r"Other menus' own prices: 4 of 4 go up, like Egg Roll (2), Regular, on Lunch: $4.50 becomes $4.95.",
      );
      expect(
        raiseOwnSays(plan(catalog, menu: 'lunch'), const ['Lunch']),
        r"Lunch's own prices: 2 of 2 go up, like Egg Roll (2), Regular: $4.50 becomes $4.95.",
      );
      expect(
        raiseOwnSays(plan(catalog, how: by('5'), round: RaiseRound.same, menu: 'lunch'), const ['Lunch']),
        r"Lunch's own prices: 1 of 2 goes up, like General Tso's Chicken, Pint: $9.95 becomes $10.95. "
        '1 stays as it is after rounding.',
      );
      typed(catalog, latePint, '12.00');
      expect(
        raiseOwnSays(plan(catalog, how: by('1'), round: RaiseRound.same), both),
        "Other menus' own prices do not go up: rounded, each is the price it has now. "
        '1 you typed yourself stays as typed.',
      );
    });

    test('and of prices that go down', () {
      final catalog = menu();
      expect(
        raiseOwnSays(plan(catalog, how: by('10', amount: true, down: true)), both),
        r"Other menus' own prices: 2 of 4 go down, like General Tso's Chicken, Pint, on Late night: "
        r'$11.95 becomes $1.95. 2 would go to nothing and stay as they are.',
      );
      expect(
        raiseOwnSays(plan(catalog, how: by('20', amount: true, down: true)), both),
        "Other menus' own prices do not go down. 4 would go to nothing and stay as they are.",
      );
      expect(
        raiseOwnSays(plan(catalog, how: by('1', down: true), round: RaiseRound.same, menu: 'late'), const [
          'Late night',
        ]),
        "Late night's own prices do not go down: rounded, each is the price it has now.",
      );
    });

    test('where the raise leaves them as they are, and where it is of one menu\'s alone and leaves the usual ones', () {
      expect(raiseOwnStay(const ['Lunch'], 0), "Lunch's own prices stay as they are.");
      expect(
        raiseOwnStay(const ['Lunch'], 1),
        "Lunch's own prices stay as they are, 1 of them as the raise before left it.",
      );
      expect(
        raiseOwnStay(both, 4, lowered: true),
        "Other menus' own prices stay as they are, 4 of them as the change before left them.",
      );
      expect(raiseUsualStay(0), 'The usual prices stay as they are.');
      expect(raiseUsualStay(7), 'The usual prices stay as they are, 7 of them as the raise before left them.');
      expect(
        raiseUsualStay(1, lowered: true),
        'The usual prices stay as they are, 1 of them as the change before left it.',
      );
    });

    test('what the switch does, by a percent and by an amount, up and down', () {
      expect(
        [
          for (final amount in [false, true])
            for (final down in [false, true]) raiseOwnCanSay(amount: amount, down: down),
        ],
        [
          'Each price a menu has of its own goes up by the same percent, rounded the same way.',
          'Each price a menu has of its own goes down by the same percent, rounded the same way.',
          'Each price a menu has of its own goes up by the same amount, rounded the same way.',
          'Each price a menu has of its own goes down by the same amount, rounded the same way.',
        ],
      );
    });

    test('the longest it can say: every count as long as that of them all, the longest name and the longest price', () {
      final catalog = menu(manyOwn);
      expect(
        raiseOwnRoom(raisableOwn(catalog, costCategories(catalog))).first,
        "Other menus' own prices: 00 of 00 goes up, like General Tso's Chicken, Quart, on Late night: "
        r'$00.00 becomes $000.00. 00 stay as they are after rounding. 00 you typed yourself stays as typed.',
      );
    });

    // The room is kept before anything is typed, so it has to be the room of whatever can come to be said. The
    // names are of a dish or a menu, by its code: a long word, where a sentence shorter than the longest breaks
    // into a line more, and a menu's name longer than any has, for the example says whose price it is.
    const longWord = 'Pneumonoultramicroscopic', short = 'a b c d e f g h i j k l m n o p q';
    for (final (which, also, names) in [
      ('of two menus', fourOwn, {'EGGROLL': longWord, 'GTC': short}),
      ('of one menu', lunchAlone, {'EGGROLL': longWord, 'GTC': short}),
      (
        'of two menus, one with a long name',
        fourOwn,
        {'EGGROLL': longWord, 'GTC': short, 'late': 'Late night, after the show, Fridays and Saturdays only'},
      ),
      // (one goes down, one stays, one would go to nothing and one was typed: all it can say at once)
      ('of two menus, one of them of cents', centsForOne, {'EGGROLL': short.substring(0, 29), 'GTC': longWord}),
    ]) {
      test('its room holds every sentence it can come to say, at any width: own prices $which', () {
        final catalog = menu((catalog) {
          also(catalog);
          for (final one in [...catalog['item'] as List, ...catalog['menu'] as List].cast<Map<String, dynamic>>()) {
            if (names[one['code']] case final name?) one['names'] = {'en': name};
          }
        });
        final categories = costCategories(catalog), owned = raisableOwn(catalog, costCategories(catalog));
        final menus = {for (final one in owned) one.own.menuCode: one.own.menu};
        final room = raiseOwnRoom(owned);
        final says = <String>{};
        void sayAll() {
          for (final menu in [null, ...menus.keys]) {
            final whose = menu == null ? menus.values : [menus[menu]!];
            for (var standing = 0; standing <= owned.length; standing++) {
              for (final lowered in const [false, true]) {
                says.add(raiseOwnStay(whose, standing, lowered: lowered));
              }
            }
            for (final category in [null, 'apps', 'mains', 'drinks']) {
              // (one menu's alone are picked in place of a category)
              if (menu != null && category != null) continue;
              for (final many in ['0.25', '1', '3', '5', '10', '12.5', '50', '99.99']) {
                for (final round in RaiseRound.values) {
                  for (final (amount, down) in [(false, false), (false, true), (true, false), (true, true)]) {
                    says.add(
                      raiseOwnSays(
                        raiseOwnPlan(
                          catalog,
                          categories,
                          how: by(many, amount: amount, down: down),
                          round: round,
                          category: category,
                          menu: menu,
                        ),
                        whose,
                      ),
                    );
                  }
                }
              }
            }
          }
        }

        sayAll();
        typed(catalog, lunchPint, '10.10'); // (one typed, for the sentence that says so)
        sayAll();
        expect(says.length, greaterThan(100));

        int lines(String words, double width) {
          final painter = TextPainter(
            text: TextSpan(text: words, style: const TextStyle(fontSize: 14)),
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: width);
          final count = painter.computeLineMetrics().length;
          painter.dispose();
          return count;
        }

        for (var width = 150.0; width <= 1200; width += 5) {
          final has = room.map((words) => lines(words, width)).reduce(math.max);
          for (final words in says) {
            expect(lines(words, width), lessThanOrEqualTo(has), reason: '$width wide: $words');
          }
        }
      });
    }
  });

  group('the box', () {
    testWidgets('its switch is on as the box opens, and the raise takes the menus\' own prices along', (tester) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      expect(find.text("Other menus' own prices, too"), findsOneWidget);
      expect((toggle(tester).value, toggle(tester).onChanged != null), (true, true));
      expect(said(tester, 'raise-own-about'), raiseOwnCanSay(amount: false, down: false));
      // its row begins where the sentences of the box begin, as a switch of the app does
      expect(
        tester.getTopLeft(find.text("Other menus' own prices, too")).dx,
        tester.getTopLeft(key('raise-own-says-room')).dx,
      );
      expect(said(tester, 'raise-own-says'), ''); // nothing before a percent is typed
      await percent(tester, '10');
      expect(
        said(tester, 'raise-own-says'),
        r"Other menus' own prices: 4 of 4 go up, like Egg Roll (2), Regular, on Lunch: $4.50 becomes $4.95.",
      );
      // the usual prices say what they come to as before, and the options stay
      expect(said(tester, 'raise-says'), startsWith('11 of 11 prices go up, like '));
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
      await round(tester, 'quarter');
      expect(said(tester, 'raise-own-says'), endsWith(r'$4.50 becomes $5.00.'));
      await round(tester, 'cent');
      await show(tester);
      // nothing is kept by it: the boxes say the new prices, and Save has them to send
      expect(hub.sent, isEmpty);
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 prices on other menus');
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, all), ['4.95', '13.15', '10.95', '15.40']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('any of them can be typed over before Save, which sends the dishes\' places with them; the next '
        'raise is reckoned from what was saved', (tester) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await raise(tester, '10');
      await open(tester, 'mains');
      await typeOwn(tester, latePint, '13.5');
      await save(tester);
      expect(ownSent(hub.sent.single), {lunchRoll: '4.95', latePint: '13.50', lunchPint: '10.95', lateQuart: '15.40'});
      expect(changesOf(hub.sent.single).where((change) => change.$1 == 'variant').length, 11);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      // saved, they are the menu's: no raise stands
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '10');
      expect(
        said(tester, 'raise-own-says'),
        r"Other menus' own prices: 4 of 4 go up, like Egg Roll (2), Regular, on Lunch: $4.95 becomes $5.45.",
      );
    });

    testWidgets('turned off, they stay as they are and it says so; the next time the box opens it is on again', (
      tester,
    ) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      await percent(tester, '10');
      await turnOwn(tester);
      expect(toggle(tester).value, isFalse);
      expect(said(tester, 'raise-own-about'), raiseOwnCanSay(amount: false, down: false)); // (what it would do)
      expect(said(tester, 'raise-own-says'), "Other menus' own prices stay as they are.");
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes');
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, all), ['4.50', '11.95', '9.95', '14.00']);
      expect((await _sizeBox(tester, 'GTC:pint'), await _sizeBox(tester, 'EGGROLL:regular')), ('15.35', '5.45'));
      await save(tester);
      expect(ownSent(hub.sent.single), isEmpty);
      await openRaise(tester);
      expect(toggle(tester).value, isTrue);
    });

    testWidgets('where one menu alone has such prices, it is called by its name', (tester) async {
      await pumpPrices(tester, hubOfOwn(lunchAlone));
      await openRaise(tester);
      expect(find.text("Lunch's own prices, too"), findsOneWidget);
      expect(await ofWhat(tester), [
        'Every category',
        'Appetizers',
        "Chef's Specials",
        'Drinks',
        'Rice dishes',
        "Only Lunch's own prices",
      ]);
      await percent(tester, '10');
      expect(
        said(tester, 'raise-own-says'),
        r"Lunch's own prices: 2 of 2 go up, like Egg Roll (2), Regular: $4.50 becomes $4.95.",
      );
      await turnOwn(tester);
      expect(said(tester, 'raise-own-says'), "Lunch's own prices stay as they are.");
      await turnOwn(tester);
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 2 Lunch prices');
    });

    testWidgets('a menu with no such price has no switch and no word of them', (tester) async {
      for (final hub in [
        AddsHub(),
        // (a dish on several menus, all at its usual price)
        hubOfOwn((catalog) {
          fourOwn(catalog);
          for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
            entry['price_overrides'] = <String, dynamic>{};
          }
        }),
      ]) {
        await pumpPrices(tester, hub);
        await openRaise(tester);
        for (final part in ['raise-own', 'raise-own-about', 'raise-own-says', 'raise-own-says-room']) {
          expect(key(part), findsNothing, reason: part);
        }
        expect((await ofWhat(tester)).last, 'Rice dishes');
        await percent(tester, '10');
        expect(find.textContaining('own price'), findsNothing);
        await show(tester);
        expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes');
      }
    });

    testWidgets('one menu\'s own prices alone: no usual price, no other menu\'s and no option', (tester) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await openRaise(tester);
      expect((await ofWhat(tester)).sublist(4), [
        'Rice dishes',
        "Only Late night's own prices",
        "Only Lunch's own prices",
      ]);
      await adds.options(tester); // (the options too, before the menu is picked)
      await percent(tester, '10');
      await turnOwn(tester); // (and the menus' own not)
      await of(tester, "Only Lunch's own prices");
      expect(said(tester, 'raise-says'), 'The usual prices stay as they are.');
      expect(
        said(tester, 'raise-own-says'),
        r"Lunch's own prices: 2 of 2 go up, like Egg Roll (2), Regular: $4.50 becomes $4.95.",
      );
      // the switch says what is picked, and is no choice
      expect((toggle(tester).value, toggle(tester).onChanged), (true, null));
      expect(said(tester, 'raise-own-about'), raiseOwnAlone);
      expect((adds.toggle(tester).value, adds.toggle(tester).onChanged), (false, null));
      expect(said(tester, 'raise-options-about'), raiseOptionsOneCategory);
      expect(said(tester, 'raise-options-says'), 'What options add stays as it is.');
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes and 2 Lunch prices');
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, all), ['4.95', '11.95', '10.95', '14.00']);
      expect((await _sizeBox(tester, 'GTC:pint'), await _sizeBox(tester, 'EGGROLL:regular')), ('13.95', '4.95'));
      await save(tester);
      expect({for (final (kind, _, _) in changesOf(hub.sent.single)) kind}, {'entry'}); // (no size, no option)
      expect(ownSent(hub.sent.single), {lunchRoll: '4.95', lunchPint: '10.95'});
    });

    testWidgets('back from one menu\'s to every category, both switches are as they were turned', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await openRaise(tester);
      await percent(tester, '10');
      await adds.options(tester);
      await turnOwn(tester);
      await of(tester, "Only Late night's own prices");
      expect(said(tester, 'raise-own-says'), startsWith("Late night's own prices: 2 of 2 go up, like General Tso's"));
      await of(tester, 'Every category');
      expect((toggle(tester).value, toggle(tester).onChanged != null), (false, true));
      expect(said(tester, 'raise-own-about'), raiseOwnCanSay(amount: false, down: false));
      expect(said(tester, 'raise-own-says'), "Other menus' own prices stay as they are.");
      expect(said(tester, 'raise-says'), startsWith('11 of 11 prices go up'));
      expect(adds.toggle(tester).value, isTrue);
    });

    testWidgets('with one category its own prices go along, and one with none says why the switch is off', (
      tester,
    ) async {
      await pumpPrices(tester, hubOfOwn());
      await openRaise(tester);
      await percent(tester, '10');
      await of(tester, 'Appetizers');
      expect((toggle(tester).value, toggle(tester).onChanged != null), (true, true));
      expect(
        said(tester, 'raise-own-says'),
        r"Other menus' own prices: 1 of 1 goes up, like Egg Roll (2), Regular, on Lunch: $4.50 becomes $4.95.",
      );
      await of(tester, 'Drinks');
      expect((toggle(tester).value, toggle(tester).onChanged), (false, null));
      expect(said(tester, 'raise-own-about'), raiseOwnNone);
      expect(said(tester, 'raise-own-says'), "Other menus' own prices stay as they are.");
      await turnOwn(tester); // a tap on it does nothing
      await of(tester, "Chef's Specials");
      expect((toggle(tester).value, toggle(tester).onChanged != null), (true, true));
      await show(tester);
      expect(said(tester, 'prices-count'), 'New price for 4 of 11 sizes and 3 prices on other menus');
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, all), ['4.50', '13.15', '10.95', '15.40']);
    });

    testWidgets('asked again, it is reckoned from the price the menu has, and one somebody typed stays', (
      tester,
    ) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await raise(tester, '10');
      await open(tester, 'apps');
      await open(tester, 'mains');
      await typeOwn(tester, lunchPint, '10.50');
      await openRaise(tester);
      await percent(tester, '5');
      expect(
        said(tester, 'raise-own-says'),
        r"Other menus' own prices: 3 of 4 go up, like Egg Roll (2), Regular, on Lunch: $4.50 becomes $4.73. "
        '1 you typed yourself stays as typed.',
      );
      await show(tester);
      // 5% of what the menu has, not of what the raise before put there
      expect(await ownBoxes(tester, all), ['4.73', '12.55', '10.50', '14.70']);
      expect(hub.sent, isEmpty);
    });

    testWidgets('a raise that rounds one back to the price the menu has leaves no new price in it', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await raise(tester, '10');
      await raise(tester, '5', how: 'same');
      await open(tester, 'apps');
      expect(await ownBoxes(tester, [lunchRoll]), ['4.50']);
      expect(said(tester, 'prices-count'), endsWith('and 3 prices on other menus'));
      // and no raise stands in it: the box counts the three that are still raised
      await openRaise(tester);
      await percent(tester, '10');
      await turnOwn(tester);
      expect(
        said(tester, 'raise-own-says'),
        "Other menus' own prices stay as they are, 3 of them as the raise before left them.",
      );
    });

    testWidgets('left out of a second raise, they keep what the first put there', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await raise(tester, '10');
      await openRaise(tester);
      await percent(tester, '5');
      await turnOwn(tester);
      expect(
        said(tester, 'raise-own-says'),
        "Other menus' own prices stay as they are, 4 of them as the raise before left them.",
      );
      await show(tester);
      await open(tester, 'apps');
      expect(await _sizeBox(tester, 'EGGROLL:regular'), '5.20');
      expect(await ownBoxes(tester, [lunchRoll]), ['4.95']);
      // and of one menu's alone, it is the usual prices that keep it
      await openRaise(tester);
      await percent(tester, '3');
      await of(tester, "Only Lunch's own prices");
      expect(
        said(tester, 'raise-says'),
        'The usual prices stay as they are, 11 of them as the raise before left them.',
      );
      expect(said(tester, 'raise-own-says'), endsWith(r'$4.50 becomes $4.64.'));
    });

    testWidgets('lowered before, it is a change that left them', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await openRaise(tester);
      await tester.tap(key('raise-way:down'));
      await percent(tester, '10');
      expect(said(tester, 'raise-own-about'), raiseOwnCanSay(amount: false, down: true));
      expect(
        said(tester, 'raise-own-says'),
        endsWith(
          r'4 of 4 go down, like Egg Roll (2), Regular, on Lunch: '
          r'$4.50 becomes $4.05.',
        ),
      );
      await show(tester);
      await openRaise(tester);
      await percent(tester, '10');
      await turnOwn(tester);
      expect(
        said(tester, 'raise-own-says'),
        "Other menus' own prices stay as they are, 4 of them as the change before left them.",
      );
      await turnOwn(tester);
      await of(tester, "Only Lunch's own prices");
      expect(
        said(tester, 'raise-says'),
        'The usual prices stay as they are, 11 of them as the change before left them.',
      );
    });

    testWidgets('by an amount of money, and one that would go to nothing stays', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await openRaise(tester);
      await tester.tap(key('raise-way:down'));
      await tester.tap(key('raise-by:amount'));
      await percent(tester, '10');
      expect(said(tester, 'raise-own-about'), raiseOwnCanSay(amount: true, down: true));
      expect(
        said(tester, 'raise-own-says'),
        r"Other menus' own prices: 2 of 4 go down, like General Tso's Chicken, Pint, on Late night: "
        r'$11.95 becomes $1.95. 2 would go to nothing and stay as they are.',
      );
      await show(tester);
      await open(tester, 'apps');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, all), ['4.50', '1.95', '9.95', '4.00']);
      expect(said(tester, 'prices-count'), endsWith('and 2 Late night prices')); // (one menu's alone changed)
    });

    testWidgets('Take the new prices back takes them back too, and leaves what was typed', (tester) async {
      final hub = hubOfOwn();
      await pumpPrices(tester, hub);
      await raise(tester, '10');
      await open(tester, 'apps');
      await open(tester, 'mains');
      await typeOwn(tester, lunchPint, '10.50');
      await openRaise(tester);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(await ownBoxes(tester, all), ['4.50', '11.95', '10.50', '14.00']);
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes and 1 Lunch price');
      // and there is no raise left to take back; what is typed now is somebody's own, also the very price the
      // raise had made of it
      await typeOwn(tester, lateQuart, '15.40');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '5');
      expect(said(tester, 'raise-own-says'), endsWith('2 you typed yourself stay as typed.'));
      expect(hub.sent, isEmpty);
    });

    testWidgets('a raise that stands in the menus\' own prices alone can be taken back', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await raise(tester, '10', category: "Only Late night's own prices");
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes and 2 Late night prices');
      await openRaise(tester);
      expect(key('raise-back'), findsOneWidget);
      await tester.tap(key('raise-back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await open(tester, 'mains');
      expect(await ownBoxes(tester, [latePint, lateQuart]), ['11.95', '14.00']);
    });

    testWidgets('Reload forgets a raise that stands in them with everything else', (tester) async {
      await pumpPrices(tester, hubOfOwn());
      await raise(tester, '10', category: "Only Late night's own prices");
      await tester.tap(find.byTooltip('Reload'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 11 sizes');
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
      await percent(tester, '5');
      await turnOwn(tester);
      expect(said(tester, 'raise-own-says'), "Other menus' own prices stay as they are.");
    });

    testWidgets('Enter shows them with the usual prices; Cancel changes nothing', (tester) async {
      await pumpPrices(tester, ownHub());
      await openRaise(tester);
      await percent(tester, '10');
      await tester.tap(key('raise-cancel'));
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 0 of 10 sizes');
      await openRaise(tester);
      await percent(tester, '10');
      expect(canShow(tester), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(said(tester, 'prices-count'), 'New price for 10 of 10 sizes and 3 prices on other menus');
    });
  });

  group('nothing moves in the box', () {
    // (On the small phone with large type no raise stands as the box opens: in the type of the tests, twice
    // as wide as the app's, the three buttons at the foot of the box would leave its list no room at all.)
    for (final (name, size, scale, dark, standing) in [
      ('a desk screen', const Size(1400, 1000), 1.0, false, true),
      ('a tablet held upright', const Size(768, 1024), 1.0, false, true),
      ('a phone', const Size(390, 844), 1.0, false, true),
      ('a phone in the dark', const Size(390, 844), 1.0, true, true),
      ('a small phone', const Size(320, 568), 1.0, false, true),
      ('a phone with large type', const Size(390, 844), 1.6, false, true),
      ('a small phone with large type', const Size(320, 568), 1.6, false, false),
    ]) {
      testWidgets('while it is typed in, the switch turned and what the raise is of picked, on $name', (tester) async {
        await pumpPrices(tester, hubOfOwn(), size: size, scale: scale, dark: dark);
        // (a raise first, and a price typed over it, so the box has every one of its sentences to say)
        if (standing) await raise(tester, '3');
        await open(tester, 'mains');
        await typeOwn(tester, lunchPint, '10.75');
        await openRaise(tester);
        expect(key('raise-back'), standing ? findsOneWidget : findsNothing);
        const parts = [
          'raise-of',
          'raise-round:cent',
          'raise-round-room',
          'raise-own',
          'raise-own-about-room',
          'raise-options',
          'raise-says-room',
          'raise-own-says-room',
          'raise-options-says-room',
        ];
        // Where each part stands from the box that is typed in and how large it is, wherever the box's own list
        // was scrolled to. What is measured of a sentence is the room kept for it, and that it is within that
        // room, from its top.
        List<Rect> where() {
          for (final words in ['raise-own-about', 'raise-says', 'raise-own-says', 'raise-options-says']) {
            final kept = tester.getRect(key('$words-room')), says = tester.getRect(key(words));
            expect((says.top, says.left, says.right), (kept.top, kept.left, kept.right), reason: '$words in its room');
            expect(
              says.bottom,
              lessThanOrEqualTo(kept.bottom),
              reason: '$words is within its room: "${said(tester, words)}"',
            );
          }
          final from = tester.getRect(key('raise-percent'));
          double near(double at) => (at * 100).roundToDouble() / 100;
          return [
            for (final part in [from, ...stand(tester, parts)])
              Rect.fromLTRB(
                near(part.left - from.left),
                near(part.top - from.top),
                near(part.right - from.left),
                near(part.bottom - from.top),
              ),
          ];
        }

        Future<void> pick(String button) async {
          await tester.ensureVisible(key(button));
          await tester.tap(key(button));
          await tester.pumpAndSettle();
        }

        final was = where();
        final buttons = [if (standing) 'raise-back', 'raise-cancel', 'raise-show'];
        final foot = stand(tester, buttons);
        for (final typed in ['3', '0', '', '10', '99.99']) {
          await percent(tester, typed);
          expect(where(), was, reason: 'after "$typed"');
          await turnOwn(tester);
          expect(where(), was, reason: 'after "$typed", the switch turned');
          for (final button in ['raise-way:down', 'raise-by:amount', 'raise-round:same', 'raise-way:up']) {
            await pick(button);
            expect(where(), was, reason: 'after "$typed" and $button');
          }
          await pick('raise-by:percent');
          await pick('raise-round:cent');
        }
        // (the switch was turned five times: it is off, and is turned on again)
        expect(toggle(tester).value, isFalse);
        await turnOwn(tester);
        for (final picked in ["Only Lunch's own prices", 'Drinks', "Only Late night's own prices", 'Every category']) {
          await of(tester, picked);
          expect(where(), was, reason: 'of $picked');
        }
        expect(stand(tester, buttons), foot);
        expect(tester.takeException(), isNull);
        // and from there the raise is shown, the menus' own prices with it but for the one that was typed
        await percent(tester, '10');
        await show(tester);
        expect(said(tester, 'prices-count'), 'New price for 11 of 11 sizes and 4 prices on other menus');
        expect(await ownBoxes(tester, [latePint, lunchPint]), ['13.15', '10.75']);
      });
    }
  });
}

/// What the box of a size holds, brought on to the screen first.
Future<String> _sizeBox(WidgetTester tester, String size) async {
  await bring(tester, 'prices/$size');
  return boxOf(tester, size);
}
