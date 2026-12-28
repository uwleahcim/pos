import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/own_prices.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/screens/menu_prices.dart';
import 'package:pos_app/screens/price_changes_back.dart';
import 'package:pos_app/screens/prices_ahead_screen.dart';

import 'hub.dart';
import 'menu_editor_look_test.dart' show pick;
import 'menu_editor_test.dart' show row;
import 'option_cost_test.dart' show optionsCatalog;
import 'own_prices_test.dart' show latePint, lateQuart, lunchPint, ownBoxOf, typeOwn;
import 'price_changes_back_test.dart' show boxed, gone, pumpList, sized, yes;
import 'price_changes_back_test.dart' as back show press;
import 'price_changes_test.dart' show option, rows, saved, size;
import 'prices_ahead_add_test.dart' show addings;
import 'prices_ahead_again_test.dart' show openBox, pickFirst, pressIn, pumpRan, thanksgiving;
import 'prices_ahead_change_test.dart' show change, press, pressOver;
import 'prices_ahead_end_test.dart' show boxLines, endedTimes, openEnd, refused, weekBack;
import 'prices_ahead_end_test.dart' as ending show pumpRunning;
import 'prices_ahead_start_test.dart' show eveWaits, openStart, pumpWaiting, starts;
import 'prices_ahead_test.dart' show key, keptTimes, pickDay, pressKeep, pumpAhead, said, typed, waits;
import 'prices_page_test.dart' as page;
import 'prices_waiting_test.dart' as page show back;
import 'prices_waiting_test.dart' show openAhead, pumpPage, under;
import 'raise_own_test.dart' show fourOwn, lunchRoll;
import 'raise_prices_test.dart' show openRaise, percent, show;

/// The prices menus have of their own, kept for a day, listed among the prices that changed, and put back
/// (docs/prices-page.md, "The prices a menu has of its own"). The hub keeps them, starts them and puts them
/// back (`backend/tests/menu/test_own_prices.py`); these tests are about the app: that a menu's own price is a
/// kind of its own to the hub ("menu"), read under that menu's name; that "Start on a day" keeps them with the
/// others, and asks nothing of a hub from before this; that each says its menu wherever no heading does; and
/// that a price that waits is said beside its box, on the page and on the dish's own.

/// A price a menu has of its own, as the hub lists one among the sizes: under "On Lunch", with the menu, after
/// the sizes.
Map<String, dynamic> owned(String id, String menu, String dish, String? name, String was, String now) => {
  ...size('On $menu', dish, name, was, now),
  'id': id,
  'menu': menu,
};

const gtc = "General Tso's Chicken";

/// The raise kept for the new year: a quart as it sells as usual, two of Lunch's own prices and one of Late
/// night's, and an option.
Map<String, dynamic> lunchWaits({String day = '2027-01-01'}) => {
  ...waits(
    3,
    day,
    sizes: [
      {'id': 'GTC:quart', ...size("Chef's Specials", gtc, 'Quart', '24.95', '27.45')},
      owned(latePint, 'Late night', gtc, 'Pint', '11.95', '12.95'),
      owned(lunchRoll, 'Lunch', 'Egg Roll (2)', null, '4.50', '4.95'),
      owned(lunchPint, 'Lunch', gtc, 'Pint', '9.95', '10.95'),
    ],
    options: [
      {'id': 'addons:shrimp', ...option('Add-ons', 'Add shrimp', '3.00', '3.50')},
    ],
  ),
  'last': null,
  'back_from': null,
  'name': null,
};

/// What the hub is told of all of them.
const lunchShown = [
  {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
  {'kind': 'menu', 'id': latePint, 'price': '12.95'},
  {'kind': 'menu', 'id': lunchRoll, 'price': '4.95'},
  {'kind': 'menu', 'id': lunchPint, 'price': '10.95'},
  {'kind': 'option', 'id': 'addons:shrimp', 'price': '3.50'},
];

/// The lines of Lunch's pint and egg roll in the list, by where they stand in the set.
const lunchRollLine = 'prices-ahead-line:3:5', lunchPintLine = 'prices-ahead-line:3:6';

/// New prices in the boxes: a size, two menus' own and an option.
const fresh = [
  PriceToKeep.size('GTC:quart', '27.45'),
  PriceToKeep.menu(latePint, '12.95', menu: 'Late night'),
  PriceToKeep.menu(lunchPint, '10.95', menu: 'Lunch'),
  PriceToKeep.option('rice:brown', '1.50'),
];
const freshSent = [
  {'kind': 'size', 'id': 'GTC:quart', 'price': '27.45'},
  {'kind': 'menu', 'id': latePint, 'price': '12.95'},
  {'kind': 'menu', 'id': lunchPint, 'price': '10.95'},
  {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
];

/// Tall enough for all of a list: one builds only the lines near what it shows.
const tall = Size(800, 1600);

/// A hub that says what it can keep a price of. (The hubs of the older tests say no word of it.)
void keepsMenus(Hub hub) => hub.pricesRan ??= [];

/// The small menu with its options and the prices menus have of their own.
Map<String, dynamic> menuJson() {
  final json = optionsCatalog();
  fourOwn((json['catalog'] as Map).cast<String, dynamic>());
  return json;
}

MenuCatalog menu() => MenuCatalog.fromJson(menuJson());

OwnPrice own(MenuCatalog catalog, String id) =>
    ownPricesOf(catalog, catalog.all('variant')).singleWhere((price) => price.id == id);

/// What the line beside the box of a menu's own price says of the price that waits for it; null for none.
Future<String?> ownWaitsOf(WidgetTester tester, String id) async {
  await page.bring(tester, 'prices-own/$id');
  return key('prices-own-waits/$id').evaluate().isEmpty ? null : said(tester, 'prices-own-waits/$id');
}

/// A save as a hub that can put prices back lists one: a size, and prices of Lunch's own, of which one is as
/// the save left it, one was changed since, one is gone from Lunch, and one's dish is gone from the menu.
Map<String, dynamic> lunchRaised() => saved(
  17,
  '2026-12-08T09:05:00',
  sizes: [
    sized('GTC:quart', "Chef's Specials", gtc, 'Quart', '24.95', '27.45'),
    {...sized(lunchPint, 'On Lunch', gtc, 'Pint', '9.95', '10.95'), 'menu': 'Lunch'},
    {...sized(lunchRoll, 'On Lunch', 'Egg Roll (2)', null, '4.50', '4.95', has: '5.25'), 'menu': 'Lunch'},
    {...gone(size('On Lunch', 'Chicken Wings', '6 pieces', '8.95', '9.45')), 'menu': 'Lunch'},
    {...gone(size(null, null, 'Large', '12.00', '13.00')), 'menu': 'Lunch'},
    gone(size(null, null, 'Small', '7.00', '8.00')),
  ],
);

void main() {
  group('the new prices that stand in the boxes', () {
    test('are kept with the sizes first, then the menus\' own, then the options', () {
      final catalog = menu();
      catalog.get('option', 'rice:brown')!['price'] = '1.50';
      own(catalog, lunchPint).set('10.95');
      own(catalog, latePint).set('12.95');
      catalog.get('variant', 'GTC:quart')!['base_price'] = '27.45';
      final kept = pricesToKeep(catalog);
      expect([for (final price in kept) price.toJson()], freshSent);
      expect([for (final price in kept) price.menu], ['', 'Late night', 'Lunch', '']);
      // back at the price that menu has, it is none
      own(catalog, latePint).set('11.95');
      expect([for (final price in pricesToKeep(catalog)) price.id], ['GTC:quart', lunchPint, 'rice:brown']);
    });

    test('the first price typed for a menu is none of them: it is saved, and has no price there to go back to', () {
      final catalog = menu();
      catalog.get('entry', 'late:GTC')!['price_overrides'] = {
        ...(catalog.get('entry', 'late:GTC')!['price_overrides'] as Map).cast<String, dynamic>(),
        'GTC:lunch': '9.00',
      };
      expect(pricesToKeep(catalog), isEmpty);
    });

    test('kept, each goes back to the price that menu has, and nothing else does', () {
      final catalog = menu();
      own(catalog, lunchPint).set('10.95');
      own(catalog, latePint).set('12.95');
      own(catalog, lateQuart).set('15.00'); // (typed after the others were kept)
      pricesPutBack(catalog, fresh);
      expect((own(catalog, lunchPint).price, own(catalog, latePint).price), ('9.95', '11.95'));
      expect(own(catalog, lateQuart).price, '15.00');
      expect([for (final price in pricesToKeep(catalog)) price.id], [lateQuart]);
      // one that is gone from its menu meanwhile, or that was typed for the first time, is passed over
      pricesPutBack(catalog, const [
        PriceToKeep.menu('lunch:WINGS@WINGS:6pc', '9.00', menu: 'Lunch'),
        PriceToKeep.menu('late:GTC@GTC:lunch', '9.00', menu: 'Late night'),
      ]);
      expect([for (final price in pricesToKeep(catalog)) price.id], [lateQuart]);
    });

    test('what they are said to be of', () {
      List<PriceToKeep> of({int sizes = 0, int lunch = 0, int late = 0, int options = 0}) => [
        for (var n = 0; n < sizes; n++) PriceToKeep.size('D$n:regular', '1.00'),
        for (var n = 0; n < lunch; n++) PriceToKeep.menu('lunch:D$n@D$n:regular', '1.00', menu: 'Lunch'),
        for (var n = 0; n < late; n++) PriceToKeep.menu('late:D$n@D$n:regular', '1.00', menu: 'Late night'),
        for (var n = 0; n < options; n++) PriceToKeep.option('o:$n', '1.00'),
      ];
      expect(newPricesWords(of(sizes: 3, lunch: 2, options: 1)), 'New price for 3 sizes, 2 Lunch prices and 1 option');
      expect(newPricesWords(of(sizes: 1, lunch: 1)), 'New price for 1 size and 1 Lunch price');
      expect(newPricesWords(of(sizes: 2, lunch: 2, late: 3)), 'New price for 2 sizes and 5 prices on other menus');
      // with no usual price among them, they are sizes on that menu
      expect(newPricesWords(of(lunch: 2)), 'New price for 2 sizes on Lunch');
      expect(newPricesWords(of(late: 1, options: 2)), 'New price for 1 size on Late night and 2 options');
      expect(newPricesWords(of(lunch: 1, late: 1)), 'New price for 2 sizes on other menus');
    });
  });

  group('what the hub lists, read', () {
    final set = PricesAheadSet.fromJson(lunchWaits());

    test('a menu\'s own price is one of the sizes, and says its menu', () {
      expect([for (final size in set.sizes) size.menu], [null, 'Late night', 'Lunch', 'Lunch']);
      expect([for (final size in set.sizes) size.what], ['$gtc, Quart', '$gtc, Pint', 'Egg Roll (2)', '$gtc, Pint']);
      expect(
        [for (final size in set.sizes) size.whole],
        ['$gtc, Quart', '$gtc, Pint, on Late night', 'Egg Roll (2), on Lunch', '$gtc, Pint, on Lunch'],
      );
      // under the heading of its menu it need not say it; with no heading of its own it does
      expect(set.sizes.last.listed, '$gtc, Pint');
      expect(
        PriceOfSize.fromJson({...size(null, null, 'Large', '12.00', '13.00'), 'menu': 'Lunch'}).listed,
        'Large, on Lunch',
      );
      expect(
        [for (final (category, sizes) in set.byCategory) (category, sizes.length)],
        [("Chef's Specials", 1), ('On Late night', 1), ('On Lunch', 2)],
      );
    });

    test('and is named to the hub as the third kind, wherever a set or a save is sent back', () {
      expect([for (final price in set.shown) price.toJson()], lunchShown);
      expect(set.shown[3].menu, 'Lunch');
      final save = PriceSave.fromJson(lunchRaised());
      expect(
        [for (final price in save.backs) price.toJson()],
        [
          {'kind': 'size', 'id': 'GTC:quart', 'price': '24.95'},
          {'kind': 'menu', 'id': lunchPint, 'price': '9.95'},
        ],
      );
      expect(WaitingPrice.of(set.shown[3], '11.50').toJson(), {'kind': 'menu', 'id': lunchPint, 'price': '11.50'});
      expect(WaitingPrice.of(set.shown.first, null).toJson(), {'kind': 'size', 'id': 'GTC:quart', 'price': null});
      expect(WaitingPrice.of(set.shown.last, '4').toJson(), {'kind': 'option', 'id': 'addons:shrimp', 'price': '4'});
    });

    test('what the hub can keep a price of, which a hub from before this does not say', () {
      Map<String, dynamic> read([Object? kinds]) => {
        'waiting': const <Object>[],
        'ran': const <Object>[],
        'revision': 7,
        'kinds': ?kinds,
      };
      final now = PricesAhead.fromJson(read(const ['size', 'option', 'menu']));
      expect((now.keepsMenus, now.kinds.length), (true, 3));
      expect(PricesAhead.fromJson(read()).keepsMenus, isFalse);
      expect(PricesAhead.fromJson(read(const ['size', 'option'])).keepsMenus, isFalse);
      expect(PricesAhead.fromJson(read('menu')).keepsMenus, isFalse); // (no list of them)
      expect(PricesAhead.fromJson(const {'waiting': []}).keepsMenus, isFalse);
      // the answer to keeping or changing a set says no word of it either: what was read stands
      final after = PricesAhead.fromJson(const {'waiting': []}).after(now);
      expect((after.keepsMenus, after.revision), (true, 7));
      expect(PricesAhead.fromJson(read()).after(now).keepsMenus, isFalse, reason: 'a whole answer says it itself');
    });

    test('what waits for a menu\'s own price waits for no size, and the other way round', () {
      final by = waitingByName(
        PricesAhead.fromJson({
          'waiting': [lunchWaits()],
        }),
      );
      expect(by.sizes.keys, ['GTC:quart']);
      expect(
        {for (final MapEntry(key: id, value: waits) in by.menus.entries) id: (waits.price, waits.day)},
        {
          latePint: ('12.95', DateTime(2027)),
          lunchRoll: ('4.95', DateTime(2027)),
          lunchPint: ('10.95', DateTime(2027)),
        },
      );
      expect(by.options.keys, ['addons:shrimp']);
      // the price box of Dishes sold holds what a size sells for as usual: a price that waits for Lunch is not
      // one that waits for it
      final list = PricesAhead.fromJson({
        'waiting': [lunchWaits()],
      });
      expect([for (final waits in waitingOfDish(list, 'GTC')) waits.price], ['27.45']);
      expect(waitingOfDish(list, 'EGGROLL'), isEmpty);
    });
  });

  group('Start on a day', () {
    testWidgets('keeps them with the others, each as what it is', (tester) async {
      final t = await pumpAhead(tester, fresh: fresh, size: tall, hub: keepsMenus);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 1 size, 2 prices on other menus and 1 option');
      await pickDay(tester, 31);
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['prices'], freshSent);
      expect(keptTimes, 1);
      // the list says them under their menus (this hub names a menu by its code)
      expect([for (final (what, _) in rows(tester)) what], ['GTC:quart', latePint, lunchPint, 'rice:brown']);
      expect(find.text('ON LATE'), findsOneWidget);
      expect(find.text('ON LUNCH'), findsOneWidget);
    });

    for (final (which, older) in [
      ('says it keeps no such price', (Hub hub) => hub.pricesKinds = ['size', 'option']),
      ('says no word of it', (Hub hub) => hub.pricesKinds = null),
      ('is older still', (Hub hub) => hub.pricesRan = null),
    ]) {
      testWidgets('a hub that $which is asked for nothing, and the screen says what it needs', (tester) async {
        final t = await pumpAhead(
          tester,
          fresh: fresh,
          hub: (hub) {
            keepsMenus(hub);
            older(hub);
          },
        );
        await pickDay(tester, 31);
        await pressKeep(tester);
        expect(await refused(tester), ('Not kept', pricesAheadOldHubMenus));
        expect(t.hub.pricesKept, isEmpty);
        expect(keptTimes, 0, reason: 'all of them stay in their boxes');
        expect(said(tester, 'prices-ahead-fresh'), startsWith('New price for 1 size, 2 prices on other menus'));
      });
    }

    testWidgets('such a hub keeps sizes and options as before', (tester) async {
      final t = await pumpAhead(tester, fresh: typed, hub: (hub) => hub.pricesRan = null);
      await pickDay(tester, 31);
      await pressKeep(tester);
      expect(t.hub.pricesKept, hasLength(1));
      expect(keptTimes, 1);
    });

    testWidgets('joining prices that wait for that day, they are added as what they are', (tester) async {
      final t = await pumpAhead(tester, waiting: [eveWaits()], fresh: [fresh[2]], size: tall, hub: keepsMenus);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 1 size on Lunch');
      await pickDay(tester, 31);
      await pressKeep(tester);
      await pressOver(tester, 'prices-add-yes');
      expect(t.hub.pricesAdded.single.$2['prices'], [freshSent[2]]);
      expect(find.text('ON LUNCH'), findsOneWidget);
      expect(rows(tester).last.$1, 'Brown rice'); // (the options stand after them)
    });

    testWidgets('and a hub from before this is not asked to add them: the box does not come', (tester) async {
      final t = await pumpAhead(
        tester,
        waiting: [eveWaits()],
        fresh: fresh,
        hub: (hub) => hub
          ..pricesRan = []
          ..pricesKinds = null,
      );
      await pickDay(tester, 31);
      await pressKeep(tester);
      expect(key('prices-add-box'), findsNothing);
      expect(await refused(tester), ('Not kept', pricesAheadOldHubMenus));
      expect(addings(t.hub), isEmpty);
      expect(t.hub.pricesKept, isEmpty);
    });

    testWidgets('lists them under their menus, after the sizes and before the options', (tester) async {
      await pumpAhead(tester, waiting: [lunchWaits()], size: tall, hub: keepsMenus);
      expect(rows(tester), [
        ('$gtc, Quart', r'$24.95 to $27.45'),
        ('$gtc, Pint', r'$11.95 to $12.95'),
        ('Egg Roll (2)', r'$4.50 to $4.95'),
        ('$gtc, Pint', r'$9.95 to $10.95'),
        ('Add shrimp', r'$3.00 to $3.50'),
      ]);
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      final headings = ["CHEF'S SPECIALS", 'ON LATE NIGHT', 'ON LUNCH', 'OPTIONS: ADD-ONS'];
      expect([
        for (final words in headings) top(words),
      ], orderedEquals([for (final words in headings) top(words)]..sort()));
    });

    testWidgets('one is changed while it waits, and the box and what is said name its menu', (tester) async {
      final t = await pumpAhead(tester, waiting: [lunchWaits()], hub: keepsMenus);
      await press(tester, lunchPintLine);
      final box = key('prices-ahead-price');
      expect(find.descendant(of: box, matching: find.text('$gtc, Pint, on Lunch')), findsOneWidget);
      expect(said(tester, 'prices-ahead-price-says'), r'The menu has $9.95 now. From Friday, January 1, 2027:');
      await tester.enterText(key('prices-ahead-price-box'), '11.5');
      await tester.pump();
      await pressOver(tester, 'prices-ahead-price-change');
      expect(t.hub.pricesChanged.single.$2, {
        'prices': [
          {'kind': 'menu', 'id': lunchPint, 'price': '11.50'},
        ],
      });
      expect(find.text('$gtc, Pint, on Lunch: \$11.50 from Friday, January 1, 2027.'), findsOneWidget);
      // that one alone: Late night's price for the same pint waits as it did
      expect([for (final (_, prices) in rows(tester)) prices].sublist(1, 4), [
        r'$11.95 to $12.95',
        r'$4.50 to $4.95',
        r'$9.95 to $11.50',
      ]);
    });

    testWidgets('one is taken out, and stays at the price its menu has', (tester) async {
      final t = await pumpAhead(tester, waiting: [lunchWaits()], hub: keepsMenus);
      await press(tester, lunchRollLine);
      await pressOver(tester, 'prices-ahead-price-out');
      expect(t.hub.pricesChanged.single.$2['prices'], [
        {'kind': 'menu', 'id': lunchRoll, 'price': null},
      ]);
      expect(find.text(r'Egg Roll (2), on Lunch is out of these prices and stays at $4.50.'), findsOneWidget);
      expect(rows(tester), hasLength(4));
      // typed back to the menu's own, the hub takes it out as well
      await change(tester, lunchRollLine, '9.95'); // (the pint's line, now that the egg roll's is gone)
      expect(find.text('$gtc, Pint, on Lunch is out of these prices and stays at \$9.95.'), findsOneWidget);
      expect(find.text('ON LUNCH'), findsNothing);
    });

    testWidgets('started now, the box lists them under their menus and the hub is told what it listed', (tester) async {
      final t = await pumpWaiting(tester, waiting: [lunchWaits(day: '2026-12-31')]);
      await openStart(tester, 3);
      expect(boxLines(tester).map((line) => line.$1), [
        '$gtc, Quart',
        '$gtc, Pint',
        'Egg Roll (2)',
        '$gtc, Pint',
        'Add shrimp',
      ]);
      expect(find.descendant(of: key('prices-end-box'), matching: find.text('ON LUNCH')), findsOneWidget);
      await pressOver(tester, 'prices-end-yes');
      expect(starts(t.hub), [
        [
          3,
          {'revision': 12, 'prices': lunchShown},
        ],
      ]);
      expect(endedTimes, 1);
    });

    testWidgets('prices of a holiday that come back are ended now the same way', (tester) async {
      final t = await ending.pumpRunning(
        tester,
        waiting: [
          {
            ...weekBack(),
            'sizes': [owned(lunchPint, 'Lunch', gtc, 'Pint', '7.95', '9.95')],
            'options': const <Object>[],
          },
        ],
      );
      await openEnd(tester);
      expect(boxLines(tester), [('$gtc, Pint', r'$7.95 to $9.95')]);
      await pressOver(tester, 'prices-end-yes');
      expect(t.hub.pricesEnded.single.$2['prices'], [
        {'kind': 'menu', 'id': lunchPint, 'price': '9.95'},
      ]);
    });

    testWidgets('those of a holiday that is over are kept again as what they are', (tester) async {
      final t = await pumpRan(
        tester,
        ran: [
          {
            ...thanksgiving(),
            'sizes': [owned(lunchPint, 'Lunch', gtc, 'Pint', '9.95', '12.95')],
          },
        ],
      );
      await openBox(tester);
      expect(find.text('ON LUNCH'), findsOneWidget);
      await pickFirst(tester, 31);
      await pressIn(tester, 'prices-ran-keep');
      expect(t.hub.pricesKept.single['prices'], [
        {'kind': 'menu', 'id': lunchPint, 'price': '12.95'},
        {'kind': 'option', 'id': 'rice:brown', 'price': '1.50'},
      ]);
    });
  });

  group('on the page of every price', () {
    Future<Terminal> pumpOwn(WidgetTester tester, {List<Map<String, dynamic>> waiting = const []}) => pumpPage(
      tester,
      waiting: waiting,
      hub: (hub) {
        hub.adminMenu = menuJson();
        keepsMenus(hub);
      },
    );

    testWidgets('one that waits says so beside its box, and its category counts it', (tester) async {
      await pumpOwn(tester, waiting: [lunchWaits(day: '2099-01-01')]);
      expect(under(tester, 'apps'), '1 waits for a day');
      expect(under(tester, 'mains'), '3 wait for a day'); // (the quart, and the pint on two menus)
      expect(under(tester, 'drinks'), isNull);
      await page.open(tester, 'apps');
      await page.open(tester, 'mains');
      expect(await ownWaitsOf(tester, lunchRoll), r'$4.95 waits for Thu, Jan 1, 2099');
      expect(await ownWaitsOf(tester, lunchPint), r'$10.95 waits for Thu, Jan 1, 2099');
      expect(await ownWaitsOf(tester, latePint), r'$12.95 waits for Thu, Jan 1, 2099');
      expect(await ownWaitsOf(tester, lateQuart), isNull);
      // and the sizes themselves say what waits for them: the egg roll has none, and the pint has none
      expect(key('prices-waits/EGGROLL:regular'), findsNothing);
      expect(key('prices-waits/GTC:pint'), findsNothing);
      // the boxes hold what the menus have: nothing is typed for anybody
      expect(ownBoxOf(tester, lunchPint), '9.95');
    });

    testWidgets('a raise is kept for a day with them: the boxes go back, and each says what waits for it', (
      tester,
    ) async {
      final t = await pumpOwn(tester);
      await openRaise(tester);
      await percent(tester, '10');
      await show(tester);
      await page.open(tester, 'mains');
      expect(ownBoxOf(tester, lunchPint), '10.95');
      await openAhead(tester);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 11 sizes and 4 prices on other menus');
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK')); // (tomorrow, as the calendar opens)
      await tester.pumpAndSettle();
      await pressKeep(tester);
      final sent = (t.hub.pricesKept.single['prices'] as List).cast<Map<String, dynamic>>();
      expect(
        {
          for (final price in sent)
            if (price['kind'] == 'menu') price['id']: price['price'],
        },
        {lunchRoll: '4.95', latePint: '13.15', lunchPint: '10.95', lateQuart: '15.40'},
      );
      await page.back(tester);
      await page.bring(tester, 'prices-own/$lunchPint');
      expect(ownBoxOf(tester, lunchPint), '9.95');
      expect(await ownWaitsOf(tester, lunchPint), startsWith(r'$10.95 waits for '));
      await page.bring(tester, 'prices-own/$lateQuart');
      expect(ownBoxOf(tester, lateQuart), '14.00');
      // nothing is left for Save, and no raise stands
      expect(find.text('Saved'), findsOneWidget);
      await openRaise(tester);
      expect(key('raise-back'), findsNothing);
    });

    testWidgets('typed by hand, one is kept for a day alone', (tester) async {
      final t = await pumpOwn(tester);
      await page.open(tester, 'mains');
      await typeOwn(tester, lunchPint, '10.5');
      await openAhead(tester);
      expect(said(tester, 'prices-ahead-fresh'), 'New price for 1 size on Lunch');
      await tester.tap(key('prices-ahead-day'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await pressKeep(tester);
      expect(t.hub.pricesKept.single['prices'], [
        {'kind': 'menu', 'id': lunchPint, 'price': '10.50'},
      ]);
    });

    testWidgets('on the dish\'s own page it is said under the box of that price, and nowhere else', (tester) async {
      final json = menuJson(), catalog = (json['catalog'] as Map).cast<String, dynamic>();
      // (the page says the dish's place on each menu: its section, and its number there)
      catalog['section'] = [
        for (final menu in ['food', 'lunch', 'late'])
          row('$menu/all', {
            'id': '$menu/all',
            'menu': menu,
            'names': {'en': 'All'},
            'sort': 0,
          }),
      ];
      for (final entry in (catalog['entry'] as List).cast<Map<String, dynamic>>()) {
        entry['section'] = '${entry['menu']}/all';
      }
      await pumpPage(
        tester,
        waiting: [lunchWaits(day: '2099-01-01')],
        open: false,
        size: const Size(1400, 1600),
        hub: (hub) {
          hub.adminMenu = json;
          keepsMenus(hub);
        },
      );
      await pick(tester, 'item:GTC');
      expect(said(tester, 'lunch:GTC/GTC:pint/own/waits'), r'$10.95 waits for Thu, Jan 1, 2099');
      expect(said(tester, 'late:GTC/GTC:pint/own/waits'), r'$12.95 waits for Thu, Jan 1, 2099');
      expect(key('late:GTC/GTC:quart/own/waits'), findsNothing);
      // close under its own box, and the size's own line is the size's
      final line = tester.getRect(key('lunch:GTC/GTC:pint/own/waits'));
      final box = tester.getRect(key('lunch:GTC/GTC:pint/own'));
      expect(line.left, box.left);
      expect(line.top, greaterThanOrEqualTo(box.bottom));
      expect(line.top - box.bottom, lessThan(12));
      expect(said(tester, 'GTC:quart/waits'), r'$27.45 waits for Thu, Jan 1, 2099');
      expect(key('GTC:pint/waits'), findsNothing);
    });
  });

  group('Prices that changed', () {
    testWidgets('lists them under their menus, and one that is gone says which menu\'s it was', (tester) async {
      await pumpList(tester, saves: [lunchRaised()]);
      expect(rows(tester), [
        ('$gtc, Quart', r'$24.95 to $27.45'),
        ('$gtc, Pint', r'$9.95 to $10.95'),
        ('Egg Roll (2)', r'$4.50 to $4.95'),
        ('Chicken Wings, 6 pieces', r'$8.95 to $9.45'),
        ('Large, on Lunch', r'$12.00 to $13.00'),
        ('Small', r'$7.00 to $8.00'),
      ]);
      expect(find.text('ON LUNCH'), findsOneWidget);
      expect(find.text('NO LONGER ON THE MENU'), findsOneWidget);
    });

    testWidgets('puts them back with the others: the box says which go back and which stay, and why', (tester) async {
      final t = await pumpList(tester, saves: [lunchRaised()]);
      await back.press(tester);
      expect(boxed(tester), [
        ('$gtc, Quart', r'$27.45 to $24.95', ''),
        ('$gtc, Pint', r'$10.95 to $9.95', ''),
        ('Egg Roll (2), on Lunch', r'$5.25', 'Changed again since'),
        ('Chicken Wings, 6 pieces, on Lunch', '', 'Has no price of its own there now'),
        ('Large, on Lunch', '', 'No longer on the menu'),
        ('Small', '', 'No longer on the menu'),
      ]);
      expect(find.descendant(of: key('prices-back-box'), matching: find.text('ON LUNCH')), findsOneWidget);
      await yes(tester);
      expect(t.hub.putBacks.single.$2['prices'], [
        {'kind': 'size', 'id': 'GTC:quart', 'price': '24.95'},
        {'kind': 'menu', 'id': lunchPint, 'price': '9.95'},
      ]);
      // the save that put them back is the newest, and says them under their menu too
      expect(rows(tester).take(2), [('$gtc, Quart', r'$27.45 to $24.95'), ('$gtc, Pint', r'$10.95 to $9.95')]);
    });

    test('why one of a menu\'s own stays as it is', () {
      String why({String? has, bool own = true, bool gone = false}) =>
          BackLine.stays('x', gone: gone, own: own, has: has, was: '9.95', now: '10.95').why;
      expect(why(), 'Has no price of its own there now');
      expect(why(own: false), 'Priced another way now');
      expect(why(gone: true), 'No longer on the menu');
      expect(why(has: '9.95'), 'Has its old price already');
      expect(why(has: '12.00'), 'Changed again since');
      expect(why(has: '10.95'), 'Its old price cannot be put back');
    });
  });
}
