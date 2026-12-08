import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'costs_page_test.dart' show CostsHub, key, pumpCosts, said;
import 'option_cost_test.dart' show OptionsHub, label, openGroupPage, typedIn;

/// The boxes for dollars and cents in the menu editor's own pages (docs/prices-page.md, "A box that holds no
/// amount"): a size's price and its cost on a dish's page, what an option adds and what it costs on its
/// group's page. What is typed is kept only while it is an amount. These tests hold what the row has while
/// it is not: what the menu has for it, and never the last amount the box held on the way there. A price of
/// $24.95 emptied a key at a time passes "2", and a dish must not be saved at two dollars for that.

/// Types [text] over what the box holds, in one go.
Future<void> put(WidgetTester tester, String box, String text) async {
  await tester.ensureVisible(key(box));
  await tester.enterText(key(box), text);
  await tester.pumpAndSettle();
}

/// Empties the box a key at a time, as a hand on Backspace does: it holds every text there is on the way.
Future<void> empty(WidgetTester tester, String box) async {
  await tester.ensureVisible(key(box));
  var holds = typedIn(tester, box);
  while (holds.isNotEmpty) {
    holds = holds.substring(0, holds.length - 1);
    await tester.enterText(key(box), holds);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Types [text] after what the box holds a key at a time.
Future<void> keys(WidgetTester tester, String box, String text) async {
  await tester.ensureVisible(key(box));
  final holds = typedIn(tester, box);
  for (var n = 1; n <= text.length; n++) {
    await tester.enterText(key(box), holds + text.substring(0, n));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> openDish(WidgetTester tester, String name) async {
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

/// Leaves the dish or the group that is open for [other] of the list and comes back to [name]: its boxes
/// are built anew, with what the rows have by then.
Future<void> awayAndBack(WidgetTester tester, String other, String name) async {
  await tester.tap(find.text(other).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).first);
  await tester.pumpAndSettle();
}

/// The changes of a save as (id, price, cost), in the order they were sent: `base_price` of a size, `price`
/// of an option.
List<(String, String?, String?)> sent(Map<String, dynamic> body) => [
  for (final change in (body['changes'] as List).cast<Map<String, dynamic>>())
    (
      '${change['data']['id']}',
      (change['data']['base_price'] ?? change['data']['price']) as String?,
      change['data']['cost'] as String?,
    ),
];

void main() {
  group('a size\'s price on a dish\'s own page', () {
    testWidgets('emptied a key at a time, the size keeps the price the menu has', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      expect(typedIn(tester, 'GTC:quart/price'), '24.95');
      // "24.9", "24.", "24" and "2" are each a price, and the empty box is none
      await empty(tester, 'GTC:quart/price');
      expect(label(tester, 'GTC:quart/price'), ('Not a price', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'prices-tile-count'), 'New price for 0 of 10 sizes');
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $20.85 · food cost 16.4%'); // (of 24.95 still)
      // typed again, it is a price and counts
      await keys(tester, 'GTC:quart/price', '26');
      expect(label(tester, 'GTC:quart/price'), ('Price', false));
      expect(find.text('Save 1'), findsOneWidget);
      expect(said(tester, 'prices-tile-count'), 'New price for 1 of 10 sizes');
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $21.90 · food cost 15.8%');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('GTC:quart', '26.00', '4.10')]);
    });

    testWidgets('what is no price after a price was typed leaves the menu\'s price, not the one typed', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/price', '26.5');
      expect(find.text('Save 1'), findsOneWidget);
      // "26.55" on the way to "26.555" is a price; the size has neither
      await keys(tester, 'GTC:quart/price', '55');
      expect((label(tester, 'GTC:quart/price'), typedIn(tester, 'GTC:quart/price')), (('Not a price', true), '26.555'));
      expect(find.text('Saved'), findsOneWidget);
      // the other sizes of the dish are as they were, and so is the cost
      await put(tester, 'GTC:lunch/price', '12.5');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('GTC:lunch', '12.50', null)]);
    });

    testWidgets('after a save, what is no price leaves the price that was saved', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/price', '26');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('GTC:quart', '26.00', '4.10')]);
      await openDish(tester, "General Tso's Chicken");
      expect(typedIn(tester, 'GTC:quart/price'), '26.00');
      await empty(tester, 'GTC:quart/price');
      expect(label(tester, 'GTC:quart/price'), ('Not a price', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, hasLength(1));
    });

    testWidgets('what changes nothing is no change: the mark of a menu just saved stays', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/price', '26');
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      await openDish(tester, "General Tso's Chicken");
      expect(key('menu-saved'), findsOneWidget);
      // what is no price leaves the size as it is, and so does the price it has, typed another way
      await put(tester, 'GTC:quart/price', '');
      expect(label(tester, 'GTC:quart/price'), ('Not a price', true));
      expect(key('menu-saved'), findsOneWidget);
      await put(tester, 'GTC:quart/price', '26');
      expect(label(tester, 'GTC:quart/price'), ('Price', false));
      expect(key('menu-saved'), findsOneWidget);
      // another price is a change
      await put(tester, 'GTC:quart/price', '27');
      expect(key('menu-saved'), findsNothing);
      expect(find.text('Save 1'), findsOneWidget);
    });

    testWidgets('typed, the dish left and opened again: what is no price leaves the menu\'s, not the typed one', (
      tester,
    ) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/price', '26');
      expect(find.text('Save 1'), findsOneWidget);
      // the box is built anew, and holds the price that was typed
      await awayAndBack(tester, 'Egg Roll (2)', "General Tso's Chicken");
      expect(typedIn(tester, 'GTC:quart/price'), '26.00');
      await put(tester, 'GTC:quart/price', '');
      expect(label(tester, 'GTC:quart/price'), ('Not a price', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $20.85 · food cost 16.4%');
      expect(hub.sent, isEmpty);
    });

    testWidgets('a space beside a price is no part of it', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/price', ' 26 ');
      expect(label(tester, 'GTC:quart/price'), ('Price', false));
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('GTC:quart', '26.00', '4.10')]);
    });

    testWidgets('an emptied box that is left still says so on its own edge', (tester) async {
      await pumpCosts(tester, CostsHub(), page: false);
      await openDish(tester, "General Tso's Chicken");
      await empty(tester, 'GTC:quart/price');
      // (the words of a box's label go into an empty box that is left, at the size of what is typed: there
      // "Not a price" does not fit a box as narrow as this one)
      final words = find.descendant(of: key('GTC:quart/price'), matching: find.text('Not a price'));
      final stood = tester.getRect(words);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      // (the outline of a box that is entered is a pixel thicker, and its label stands half of that lower)
      final stands = tester.getRect(words);
      expect((stands.size, stands.left), (stood.size, stood.left));
      expect(stands.top, closeTo(stood.top, 0.5));
      // and that is the box's own edge: the outline runs through the middle of the words
      expect(stands.center.dy, closeTo(tester.getRect(key('GTC:quart/price')).top, 1));
      expect(label(tester, 'GTC:quart/price'), ('Not a price', true));
    });

    testWidgets('a size that is new goes back to the price it was added with', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, 'Egg Roll (2)');
      await tester.ensureVisible(find.text('Add a size'));
      await tester.tap(find.text('Add a size'));
      await tester.pumpAndSettle();
      expect(find.text('Save 1'), findsOneWidget);
      // (it is added with the price of the size before it, 4.95)
      final added = [
        for (final box in tester.widgetList<TextFormField>(find.byType(TextFormField)))
          if (box.key case ValueKey<String>(:final value) when value.endsWith('/price')) value,
      ].last;
      expect(added, isNot('EGGROLL:regular/price'));
      expect(typedIn(tester, added), '4.95');
      await put(tester, added, '6');
      await keys(tester, added, '.999');
      expect(label(tester, added), ('Not a price', true));
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect([for (final (_, price, _) in sent(hub.sent.single)) price], ['4.95']);
    });
  });

  group('a size\'s cost on a dish\'s own page', () {
    testWidgets('what is no amount leaves the cost the menu has, and an empty box is still no cost', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      expect(typedIn(tester, 'GTC:quart/cost'), '4.10');
      // "4.12" on the way to "4.123" is an amount; the size keeps the 4.10 the menu has
      await put(tester, 'GTC:quart/cost', '4.');
      await keys(tester, 'GTC:quart/cost', '123');
      expect(label(tester, 'GTC:quart/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $20.85 · food cost 16.4%');
      // a size that had no cost has none: "1.2" of "1.2.3" is not made its cost
      await keys(tester, 'GTC:lunch/cost', '1.2.3');
      expect(label(tester, 'GTC:lunch/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'costs-tile-count'), 'Cost typed for 3 of 11 sizes');
      // an empty box is not a mistake: it says nobody knows the cost, and that is kept
      await empty(tester, 'GTC:quart/cost');
      expect(label(tester, 'GTC:quart/cost'), ('Cost to make', false));
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('GTC:quart', '24.95', null)]);
    });

    testWidgets('typed, the dish left and opened again: what is no amount leaves the menu\'s cost', (tester) async {
      final hub = CostsHub();
      await pumpCosts(tester, hub, page: false);
      await openDish(tester, "General Tso's Chicken");
      await put(tester, 'GTC:quart/cost', '5');
      expect(find.text('Save 1'), findsOneWidget);
      await awayAndBack(tester, 'Egg Roll (2)', "General Tso's Chicken");
      expect(typedIn(tester, 'GTC:quart/cost'), '5.00');
      await put(tester, 'GTC:quart/cost', '5.123');
      expect(label(tester, 'GTC:quart/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(said(tester, 'GTC:quart/leaves'), r'Leaves $20.85 · food cost 16.4%');
      expect(hub.sent, isEmpty);
    });
  });

  group('an option on its group\'s page', () {
    testWidgets('what it adds, emptied a key at a time, stays what the menu has', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      expect(typedIn(tester, 'addons:sauce/price'), '0.50');
      // "0.5", "0." and "0" are each an amount: an option that adds nothing
      await empty(tester, 'addons:sauce/price');
      expect(label(tester, 'addons:sauce/price'), ('Not a price', true));
      expect(find.text('Saved'), findsOneWidget);
      await put(tester, 'addons:sauce/price', '0.75');
      expect(label(tester, 'addons:sauce/price'), ('Adds', false));
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      expect(sent(hub.sent.single), [('addons:sauce', '0.75', null)]);
    });

    testWidgets('what it costs: what is no amount leaves the cost the menu has', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      expect(typedIn(tester, 'addons:shrimp/cost'), '1.20');
      await put(tester, 'addons:shrimp/cost', '1.');
      await keys(tester, 'addons:shrimp/cost', '234');
      expect(label(tester, 'addons:shrimp/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      // an option that had no cost has none
      await keys(tester, 'addons:sauce/cost', '0.8.');
      expect(label(tester, 'addons:sauce/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });

    testWidgets('typed, the group left and opened again: what is no amount leaves what the menu has', (tester) async {
      final hub = OptionsHub();
      await pumpCosts(tester, hub, page: false);
      await openGroupPage(tester, 'Add-ons');
      await put(tester, 'addons:sauce/price', '0.75');
      expect(find.text('Save 1'), findsOneWidget);
      await awayAndBack(tester, 'Choice of side', 'Add-ons');
      expect(typedIn(tester, 'addons:sauce/price'), '0.75');
      await put(tester, 'addons:sauce/price', '');
      expect(label(tester, 'addons:sauce/price'), ('Not a price', true));
      expect(find.text('Saved'), findsOneWidget);
      // and what the option costs
      await put(tester, 'addons:shrimp/cost', '2');
      expect(find.text('Save 1'), findsOneWidget);
      await awayAndBack(tester, 'Choice of side', 'Add-ons');
      expect(typedIn(tester, 'addons:shrimp/cost'), '2.00');
      await put(tester, 'addons:shrimp/cost', '2.345');
      expect(label(tester, 'addons:shrimp/cost'), ('Not an amount', true));
      expect(find.text('Saved'), findsOneWidget);
      expect(hub.sent, isEmpty);
    });
  });
}
