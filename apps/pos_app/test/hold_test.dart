import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';

import 'check_history_test.dart' show words;
import 'comp_test.dart' as comps show rules;
import 'hub.dart';
import 'lot_test.dart' as lot show check;
import 'lot_test.dart' show dataOf, dropOn, pickUp, target;
import 'move_lines_test.dart' show inList, moveTo, rowHeight, settleRows;
import 'voids_test.dart' as voids show rules;

/// A dish kept back from the kitchen (docs/hold.md, the owner's ask of 2026-12-01): with dishes in hand the
/// foot of the check offers Hold beside Move, Comp and Void. A dish let go there is left by the next fire,
/// even the fire of its own course; once that fire sent other dishes the hold is over and the dish goes with
/// the fire after. The hub decides all of it; these tests are about the screen offering it, marking the dish
/// in the room its row always has, and the Fire button counting what a fire would send.

/// Four dishes on table A1 with Amy signed in, on a hub that keeps holds unless told not to: the egg roll and
/// the rice not sent yet, the duck and the tea at the kitchen. All four are appetizers unless [lines] says.
Future<Terminal> pumpCheck(
  WidgetTester tester, {
  Map<String, dynamic>? lines,
  Map<String, dynamic>? order,
  bool holds = true,
  Size? size,
  ThemeData? theme,
}) async {
  final t = await terminal(tester);
  if (size != null) tester.view.physicalSize = size;
  t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
  t.hub.voids = voids.rules;
  t.hub.rules = comps.rules;
  t.hub.check = {
    ...lot.check,
    'discounts': <Map<String, dynamic>>[],
    'discount_total': '0.00',
    'moves': true,
    if (holds) 'on_hold': true,
  };
  t.hub.orders.add(
    order ??
        table(
          'o1',
          lines ??
              {
                'L1': line('Egg roll', course: '1', rank: 1),
                'L2': line('Peking Duck', course: '1', fired: true, rank: 2),
                'L3': line('Hot tea', course: '1', fired: true, rank: 3),
                'L4': line('Fried rice', course: '1', rank: 4),
              },
        ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

Finder mark(String lineId) => find.byKey(ValueKey('hold-mark:$lineId'));

/// What the pretend hub keeps of a line.
Map<String, dynamic> kept(Terminal t, String lineId) =>
    ((t.hub.orders.first['lines'] as Map)[lineId] as Map).cast<String, dynamic>();

Future<void> openFire(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Fire'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> op(String kind, Map<String, dynamic> data, {int at = 1000}) => {
  'kind': kind,
  'hlc': '$at-0000-t1',
  'data': data,
};

Order orderOf(Map<String, dynamic> lines) => Order.fromJson(table('o1', lines));

void main() {
  group('what the screen lays over a read, as the hub will read it', () {
    final three = {
      'L1': line('Egg roll', course: '1', rank: 1),
      'L2': line('Fried rice', course: '1', rank: 2),
      'L3': line('Peking Duck', course: '2', rank: 3),
    };
    Map<String, (bool, bool)> said(Order order) => {for (final l in order.lines) l.lineId: (l.fired, l.onHold)};

    test('a hub says which dishes are on hold, and one that says nothing has none', () {
      final order = orderOf({'L1': line('Egg roll', onHold: true), 'L2': line('Fried rice')});
      expect(said(order), {'L1': (false, true), 'L2': (false, false)});
      expect(Check.fromJson({...lot.check, 'on_hold': true}).holds, isTrue);
      expect(Check.fromJson(lot.check).holds, isFalse); // a hub older than holds: no Hold is offered
    });

    test('a dish on hold stays when its course is fired, and goes with the fire after', () {
      final first = withLocalOps(orderOf(three), [
        op('set_line', {'line_id': 'L1', 'on_hold': true}),
        op('fire', {'course': '1'}, at: 2000),
      ]);
      // the rice went; the egg roll was left, and its hold is over with that fire
      expect(said(first), {'L1': (false, false), 'L2': (true, false), 'L3': (false, false)});
      expect(first.lines[1].sentMs, 2000);
      final second = withLocalOps(first, [
        op('fire', {'course': '1'}, at: 3000),
      ]);
      expect(said(second)['L1'], (true, false));
      expect(second.lines.first.sentMs, 3000);
    });

    test('fire everything leaves it too, and any fire that sent a dish ends every hold on the check', () {
      final all = withLocalOps(orderOf(three), [
        op('set_line', {'line_id': 'L1', 'on_hold': true}),
        op('fire', {'course': '*'}),
      ]);
      expect(said(all), {'L1': (false, false), 'L2': (true, false), 'L3': (true, false)});
      // the duck is an entree on hold: the appetizers' fire sends nothing of it, and its hold is over
      final other = withLocalOps(orderOf(three), [
        op('set_line', {'line_id': 'L3', 'on_hold': true}),
        op('fire', {'course': '1'}),
      ]);
      expect(said(other), {'L1': (true, false), 'L2': (true, false), 'L3': (false, false)});
    });

    test('a fire that sent nothing leaves the holds as they are', () {
      final order = withLocalOps(orderOf(three), [
        op('set_line', {'line_id': 'L1', 'on_hold': true}),
        op('set_line', {'line_id': 'L2', 'on_hold': true}),
        op('fire', {'course': '1'}), // both appetizers are on hold: nothing goes
        op('fire', {'course': '3'}), // nothing is a dessert
      ]);
      expect(said(order), {'L1': (false, true), 'L2': (false, true), 'L3': (false, false)});
    });

    test('only a plain yes is a hold, only on a dish the kitchen was not sent, and no takes it off', () {
      final order = withLocalOps(orderOf({...three, 'L4': line('Hot tea', fired: true)}), [
        op('set_line', {'line_id': 'L1', 'on_hold': 'yes'}),
        op('set_line', {'line_id': 'L2', 'on_hold': true}),
        op('set_line', {'line_id': 'L2', 'qty': 3}), // changed while on hold: still on hold
        op('set_line', {'line_id': 'L3', 'on_hold': true}),
        op('set_line', {'line_id': 'L3', 'on_hold': false}),
        op('set_line', {'line_id': 'L4', 'on_hold': true}),
      ]);
      expect(said(order), {'L1': (false, false), 'L2': (false, true), 'L3': (false, false), 'L4': (true, false)});
      expect(order.lines[1].qty, 3);
    });

    test('a dish changed while it was on hold is still kept back', () {
      final order = withLocalOps(orderOf(three), [
        op('set_line', {'line_id': 'L1', 'on_hold': true}),
        op('void_line', {'line_id': 'L1'}),
        op('add_line', {'line_id': 'L9', 'item': 'Egg roll', 'course': '1', 'replaces': 'L1'}),
        op('fire', {'course': '*'}),
      ]);
      final changed = order.lines.firstWhere((l) => l.lineId == 'L9');
      expect((changed.fired, changed.onHold), (false, false)); // left by the fire, which ended its hold
      expect(order.lines.firstWhere((l) => l.lineId == 'L2').fired, isTrue);
    });
  });

  group('the check history', () {
    test('says who put a dish on hold, who took the hold off, and what a fire left behind', () {
      expect(
        words('changed', {
          'dish': 'Egg roll',
          'changes': [
            {'field': 'on_hold', 'was': false, 'now': true},
          ],
        }).last,
        'Put on hold',
      );
      expect(
        words('changed', {
          'dish': 'Egg roll',
          'changes': [
            {'field': 'on_hold', 'was': true, 'now': false},
          ],
        }).last,
        'Hold taken off',
      );
      expect(
        words('sent', {
          'course': 'Appetizers',
          'dishes': [
            {'dish': 'Fried rice', 'qty': 1},
          ],
          'held_back': [
            {'dish': 'Egg roll', 'qty': 2},
            {'dish': 'Hot tea', 'qty': 1},
          ],
        }),
        ['Sent Appetizers to the kitchen', 'Fried rice', 'On hold, not sent: 2 × Egg roll, Hot tea'],
      );
      // a fire that left nothing behind says nothing of it, and neither does a hub older than holds
      final plain = {
        'course': null,
        'dishes': [
          {'dish': 'Fried rice', 'qty': 1},
        ],
      };
      expect(words('sent', {...plain, 'held_back': <Object>[]}), ['Sent to the kitchen', 'Fried rice']);
      expect(words('sent', plain), ['Sent to the kitchen', 'Fried rice']);
    });
  });

  testWidgets('with dishes in hand the foot of the check offers Hold, between Move and Comp', (tester) async {
    final t = await pumpCheck(tester);
    final (gesture, _) = await pickUp(tester, 'Egg roll');
    expect(find.descendant(of: target('hold'), matching: find.text('Hold')), findsOneWidget);
    final places = [
      for (final id in const ['move', 'hold', 'comp', 'void']) tester.getCenter(target(id)).dx,
    ];
    expect(places, [...places]..sort());
    // in the amber of what waits to be sent: told apart from the three others by more than its word
    final colors = PosColors.of(tester.element(target('hold')));
    expect((tester.widget<AnimatedContainer>(target('hold')).decoration! as BoxDecoration).color, colors.waiting);

    await tester.tap(inList('Fried rice'));
    await settleRows(tester);
    expect(find.descendant(of: target('hold'), matching: find.text('Hold 2')), findsOneWidget);
    // the kitchen has the duck: there is nothing of it to keep back, so Hold still counts two
    await tester.tap(inList('Peking Duck'));
    await settleRows(tester);
    expect(find.descendant(of: target('hold'), matching: find.text('Hold 2')), findsOneWidget);
    expect(find.descendant(of: target('comp'), matching: find.text('Comp 3')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(t.hub.opsFor('o1').where((op) => dataOf(op).containsKey('on_hold')), isEmpty);
    await stop(tester);
  });

  testWidgets('no Hold for dishes the kitchen already has, on a hub that keeps none, or on a to-go order', (
    tester,
  ) async {
    await pumpCheck(tester);
    var (gesture, _) = await pickUp(tester, 'Peking Duck', ['Hot tea']);
    expect(target('void'), findsOneWidget);
    expect(target('hold'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    await stop(tester);

    await pumpCheck(tester, holds: false);
    (gesture, _) = await pickUp(tester, 'Egg roll');
    expect(target('void'), findsOneWidget);
    expect(target('hold'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    await stop(tester);

    // a to-go order is sent whole, for its bag
    await pumpCheck(
      tester,
      order: {
        'order_id': 'o1',
        'status': 'open',
        'fields': {'order_type': 'takeout', 'order_no': 7, 'customer_name': 'Linda', 'channel': 'phone'},
        'lines': {'L1': line('Egg roll', rank: 1), 'L4': line('Fried rice', rank: 4)},
        'fired': <String, dynamic>{},
      },
    );
    (gesture, _) = await pickUp(tester, 'Egg roll');
    expect(target('void'), findsOneWidget);
    expect(target('hold'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    await stop(tester);
  });

  testWidgets('let go over Hold, the dishes not sent are kept back and marked, with nothing asked', (tester) async {
    final t = await pumpCheck(tester);
    expect(mark('L1'), findsNothing);
    final (gesture, from) = await pickUp(tester, 'Egg roll', ['Peking Duck', 'Fried rice']);
    await dropOn(tester, gesture, from, 'hold');
    expect(find.byType(AlertDialog), findsNothing);
    final ops = t.hub.opsFor('o1').where((op) => dataOf(op).containsKey('on_hold')).toList();
    expect(ops.map((op) => op['kind']), ['set_line', 'set_line']);
    expect(ops.map(dataOf), [
      {'line_id': 'L1', 'on_hold': true, 'by': 'Amy', 'by_id': 's1'},
      {'line_id': 'L4', 'on_hold': true, 'by': 'Amy', 'by_id': 's1'},
    ]);
    expect(t.hub.batches.last.length, 2); // one change
    expect(mark('L1'), findsOneWidget);
    expect(mark('L4'), findsOneWidget);
    expect(mark('L2'), findsNothing); // the duck is at the kitchen
    // where a dish said "not sent yet" it says "on hold", in the same place
    expect(find.text('on hold'), findsNWidgets(2));
    expect(find.text('not sent yet'), findsNothing);
    expect(tester.widget<Semantics>(mark('L1')).properties.label, 'On hold: the next fire leaves it');
    await stop(tester);
  });

  testWidgets('a dish on hold offers Unhold, and let go there it goes with the next fire again', (tester) async {
    final t = await pumpCheck(
      tester,
      lines: {
        'L1': line('Egg roll', course: '1', rank: 1, onHold: true),
        'L2': line('Peking Duck', course: '1', fired: true, rank: 2),
        'L3': line('Hot tea', course: '1', fired: true, rank: 3),
        'L4': line('Fried rice', course: '1', rank: 4),
      },
    );
    expect(mark('L1'), findsOneWidget);
    expect(mark('L4'), findsNothing);

    // one on hold and one not: Hold, and only the one that is not is changed
    var (gesture, from) = await pickUp(tester, 'Egg roll');
    expect(find.descendant(of: target('hold'), matching: find.text('Unhold')), findsOneWidget);
    await tester.tap(inList('Fried rice'));
    await settleRows(tester);
    expect(find.descendant(of: target('hold'), matching: find.text('Hold 2')), findsOneWidget);
    await dropOn(tester, gesture, from, 'hold');
    Iterable<Map<String, dynamic>> held() =>
        t.hub.opsFor('o1').map(dataOf).where((data) => data.containsKey('on_hold'));
    expect(held(), [
      {'line_id': 'L4', 'on_hold': true, 'by': 'Amy', 'by_id': 's1'},
    ]);
    expect(mark('L1'), findsOneWidget);
    expect(mark('L4'), findsOneWidget);

    // both on hold now: Unhold 2, and both are let go
    (gesture, from) = await pickUp(tester, 'Egg roll', ['Fried rice']);
    expect(find.descendant(of: target('hold'), matching: find.text('Unhold 2')), findsOneWidget);
    await dropOn(tester, gesture, from, 'hold');
    expect(held().skip(1), [
      {'line_id': 'L1', 'on_hold': false, 'by': 'Amy', 'by_id': 's1'},
      {'line_id': 'L4', 'on_hold': false, 'by': 'Amy', 'by_id': 's1'},
    ]);
    expect(mark('L1'), findsNothing);
    expect(mark('L4'), findsNothing);
    expect((kept(t, 'L1')['on_hold'], kept(t, 'L4')['on_hold']), (false, false));
    await stop(tester);
  });

  testWidgets('a fire leaves the dish on hold, the menu says so first, and the hold is over with it', (tester) async {
    final t = await pumpCheck(
      tester,
      lines: {
        'L1': line('Egg roll', course: '1', rank: 1, onHold: true),
        'L4': line('Fried rice', course: '1', rank: 4),
        'L5': line('Peking Duck', course: '2', rank: 5),
      },
    );
    // the appetizers and the entrees each have a dish a fire would send
    expect(find.text('Fire (2 held)'), findsOneWidget);
    await openFire(tester);
    expect(find.byKey(const ValueKey('fire-leaves-on-hold')), findsOneWidget);
    expect(find.text('1 on hold stays back'), findsOneWidget);
    expect(find.text('Fire Appetizers'), findsOneWidget);
    await tester.tap(find.text('Fire Appetizers'));
    await tester.pumpAndSettle();
    expect(t.hub.opsFor('o1').map((op) => op['kind']), ['fire']);
    expect(t.hub.opsFor('o1').map(dataOf), [
      {'course': '1'},
    ]);
    // the rice went and the egg roll stayed; its hold is over, so the next fire of its course takes it
    expect((kept(t, 'L4')['fired'], kept(t, 'L1')['fired'], kept(t, 'L1')['on_hold']), (true, false, false));
    expect(mark('L1'), findsNothing);
    expect(find.text('not sent yet'), findsOneWidget);
    await openFire(tester);
    expect(find.byKey(const ValueKey('fire-leaves-on-hold')), findsNothing);
    await tester.tap(find.text('Fire Appetizers'));
    await tester.pumpAndSettle();
    expect(kept(t, 'L1')['fired'], isTrue);
    await stop(tester);
  });

  testWidgets('a course with nothing but dishes on hold is not offered, and the button does not count them', (
    tester,
  ) async {
    await pumpCheck(
      tester,
      lines: {
        'L1': line('Egg roll', course: '1', rank: 1, onHold: true),
        'L5': line('Peking Duck', course: '2', rank: 5),
        'L6': line('Fried rice', course: '2', rank: 6, onHold: true),
      },
    );
    expect(find.text('Fire (1 held)'), findsOneWidget); // the entrees: the duck would go
    await openFire(tester);
    expect(find.text('2 on hold stay back'), findsOneWidget);
    expect(find.text('Fire Appetizers'), findsNothing);
    expect(find.text('Fire Entrees'), findsOneWidget);
    expect(find.text('Fire everything'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await stop(tester);
  });

  testWidgets('once only dishes on hold are left, Fire counts them and sends them', (tester) async {
    final t = await pumpCheck(
      tester,
      lines: {
        'L1': line('Egg roll', course: '1', rank: 1, onHold: true),
        'L2': line('Peking Duck', course: '2', fired: true, rank: 2),
        'L4': line('Fried rice', course: '2', rank: 4, onHold: true),
      },
    );
    expect(find.text('Fire (2 on hold)'), findsOneWidget);
    await openFire(tester);
    expect(find.byKey(const ValueKey('fire-leaves-on-hold')), findsNothing);
    expect(find.text('Fire everything'), findsNothing);
    expect(find.text('Fire the 2 on hold and leave'), findsOneWidget);
    await tester.tap(find.text('Fire the 2 on hold'));
    await tester.pumpAndSettle();
    // their holds are taken off by hand and they go, as one change
    expect(t.hub.batches.last.map((op) => op['kind']), ['set_line', 'set_line', 'fire']);
    expect(t.hub.batches.last.map(dataOf), [
      {'line_id': 'L1', 'on_hold': false, 'by': 'Amy', 'by_id': 's1'},
      {'line_id': 'L4', 'on_hold': false, 'by': 'Amy', 'by_id': 's1'},
      {'course': '*'},
    ]);
    expect((kept(t, 'L1')['fired'], kept(t, 'L4')['fired']), (true, true));
    expect(find.text('Fire'), findsOneWidget);
    await stop(tester);
  });

  testWidgets('a hold comes and goes without moving a dish on the check', (tester) async {
    // the entrees are all waiting (their dishes say nothing under their names), the appetizers are half sent
    // (the egg roll says "not sent yet")
    final t = await pumpCheck(
      tester,
      lines: {
        'L1': line('Egg roll', course: '1', rank: 1),
        'L2': line('Hot tea', course: '1', fired: true, rank: 2),
        'L4': line('Fried rice', course: '2', rank: 4),
        'L5': line('Peking Duck', course: '2', rank: 5),
        'L6': line('Ice cream', course: '3', rank: 6),
      },
    );
    Map<String, double> tops() => {
      for (final id in const ['L1', 'L2', 'L4', 'L5'])
        id: tester.getTopLeft(find.byKey(ValueKey('check-row:line:$id'))).dy,
    };
    Map<String, double> heights() => {
      for (final id in const ['L1', 'L2', 'L4', 'L5']) id: rowHeight(tester, id),
    };
    final (before, tall) = (tops(), heights());
    Size box(String id) => tester.getSize(find.byKey(ValueKey('qty-$id')));
    final boxes = (box('L1'), box('L4'));

    var (gesture, from) = await pickUp(tester, 'Egg roll', ['Fried rice']);
    await dropOn(tester, gesture, from, 'hold');
    expect(mark('L1'), findsOneWidget);
    expect(mark('L4'), findsOneWidget);
    expect(tops(), before);
    expect(heights(), tall);
    expect((box('L1'), box('L4')), boxes); // the mark stands over the box's corner and takes no room

    // the dessert goes: every hold on the check is over, and still no dish has moved or changed its height
    // (the egg roll says "not sent yet" again where it said "on hold")
    await openFire(tester);
    await tester.tap(find.text('Fire Dessert'));
    await tester.pumpAndSettle();
    expect((kept(t, 'L6')['fired'], kept(t, 'L1')['fired'], kept(t, 'L4')['fired']), (true, false, false));
    expect(mark('L1'), findsNothing);
    expect(mark('L4'), findsNothing);
    expect(find.text('not sent yet'), findsOneWidget);
    expect(tops(), before);
    expect(heights(), tall);
    await stop(tester);
  });

  for (final (name, size) in const [
    ('a phone', Size(390, 844)),
    ('a small phone', Size(320, 568)),
    ('a tablet', Size(1100, 800)),
  ]) {
    testWidgets('the four places fit $name, each with its whole word', (tester) async {
      await pumpCheck(tester, size: size);
      if (size.width < 600) {
        await tester.tap(find.textContaining('Check')); // a phone shows the check and the menu as two tabs
        await tester.pumpAndSettle();
      }
      final (gesture, from) = await pickUp(tester, 'Egg roll', ['Fried rice']);
      expect(tester.takeException(), isNull);
      for (final (id, label) in const [
        ('move', 'Move 2'),
        ('hold', 'Hold 2'),
        ('comp', 'Comp 2'),
        ('void', 'Take off 2'),
      ]) {
        final word = find.descendant(of: target(id), matching: find.text(label));
        expect(word, findsOneWidget, reason: id);
        // drawn whole inside its place: not cut short, and not past its edges
        final (place, drawn) = (tester.getRect(target(id)), tester.getRect(word));
        expect(drawn.left >= place.left && drawn.right <= place.right, isTrue, reason: '$id: $drawn in $place');
        expect(drawn.top >= place.top && drawn.bottom <= place.bottom, isTrue, reason: '$id: $drawn in $place');
        expect(tester.renderObject<RenderParagraph>(word).didExceedMaxLines, isFalse, reason: id);
      }
      // the place under the finger is filled in
      final colors = PosColors.of(tester.element(target('hold')));
      await moveTo(tester, gesture, from, tester.getCenter(target('hold')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        (tester.widget<AnimatedContainer>(target('hold')).decoration! as BoxDecoration).color,
        colors.waitingText, // a light check: the dark of the amber, so the word stands out on it
      );
      await moveTo(tester, gesture, tester.getCenter(target('hold')), from);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  }
}
