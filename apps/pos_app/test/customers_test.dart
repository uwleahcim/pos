import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/money.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/screens/guest_tag_mark.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'counter_test.dart';
import 'details.dart';
import 'phone_test.dart';

/// A customer per phone number (the Toast comparison, 2026-11-15): the to-go form shows who is at the number
/// the moment a call is answered or a number is typed, with the note kept about them and their past orders;
/// Same again starts the new order with a past order's dishes; the note shows on the order's screen. The
/// tags a manager put on the customer in the guest list ("VIP") show in both places too (2026-11-23).

const lindaDigits = '7815551234';
final day = DateTime(2026, 11, 15, 18, 0);
int ms(int year, int month, int d) => DateTime(year, month, d, 18, 30).millisecondsSinceEpoch;

/// Linda as the hub knows her: twelve orders since March of last year, a note, and her two latest orders.
Map<String, dynamic> linda({String note = 'no MSG, side door'}) => {
  'phone': lindaDigits,
  'known': true,
  'name': 'Linda Chen',
  'note': note,
  'orders': 12,
  'first_ms': ms(2025, 3, 9),
  'last_ms': ms(2026, 11, 3),
  'recent': [
    {
      'order_id': 'p2',
      'opened_ms': ms(2026, 11, 3),
      'order_no': 41,
      'status': 'closed',
      'channel': 'phone',
      'total': '42.80',
      'items': [
        {'qty': 2, 'item': "General Tso's Chicken (Qt)"},
        {'qty': 1, 'item': 'California roll'},
        {'qty': 1, 'item': 'California roll'},
      ],
    },
    {
      'order_id': 'p1',
      'opened_ms': ms(2026, 10, 20),
      'order_no': 17,
      'status': 'closed',
      'channel': 'phone',
      'total': '18.20',
      'items': [
        {'qty': 1, 'item': 'Egg roll'},
      ],
    },
  ],
};

const gtc = {
  'variant_id': 'GTC:qt',
  'entry_id': 'dinner:87',
  'selections': [
    {'group_id': 'rice', 'option_id': 'rice:brown'},
  ],
};
const roll = {'variant_id': 'CALROLL:roll', 'selections': <Object>[]};

/// What the hub answers for "same again" on Linda's latest order: the chicken costs a dollar more now, the
/// rolls are as they were, and the candle that was typed in is left off.
const againP2 = {
  'order_id': 'p2',
  'lines': [
    {
      'item': "General Tso's Chicken (Qt)",
      'qty': 2,
      'note': 'extra crispy',
      'request': gtc,
      'unit_price': '13.95',
      'was': '12.95',
    },
    {'item': 'California roll', 'qty': 1, 'note': '', 'request': roll, 'unit_price': '6.50', 'was': '6.50'},
  ],
  'missing': [
    {'item': 'Birthday candle', 'qty': 1, 'why': 'It was typed in, not picked from the menu.'},
  ],
};

String text(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

/// The tags marked inside the widget with this key, as they read, in their order.
List<String> tagsIn(WidgetTester tester, String key) => [
  for (final mark in tester.widgetList<GuestTagMark>(
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(GuestTagMark)),
  ))
    mark.tag,
];

/// The form, opened from the To go button, with [phone] typed and the hub asked about it.
Future<void> typeNumber(WidgetTester tester, String phone) async {
  await tester.enterText(find.byKey(const ValueKey('takeout-phone')), phone);
  await tester.pump(const Duration(milliseconds: 500)); // the typing pauses
  await tester.pumpAndSettle();
}

/// A new to-go order from the To go button, with its details open.
Future<void> openForm(WidgetTester tester) async {
  await tester.tap(find.text('To go'));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('order-details')), findsOneWidget);
  await openDetails(tester);
}

void main() {
  group('what the hub knows of a customer', () {
    test('a number is matched by its digits, without the 1 in front', () {
      expect(phoneDigits('+1 (781) 555-1234'), lindaDigits);
      expect(phoneDigits('781.555.1234'), lindaDigits);
      expect(phoneDigits('12'), '12');
      expect(phoneDigits(null), '');
    });

    test('the card reads how often they ordered, since when, and what they had', () {
      final card = CustomerCard.fromJson(linda());
      expect((card.known, card.name, card.note, card.orders), (true, 'Linda Chen', 'no MSG, side door', 12));
      expect(card.summary(day), '12 orders since Mar 2025, the last on Nov 3');
      expect(card.recent.map((o) => o.orderId), ['p2', 'p1']);
      // the same dish rung twice is counted together
      expect(card.recent.first.dishes, "2 General Tso's Chicken (Qt), 2 California roll");
      expect(card.recent.last.dishes, 'Egg roll');

      final once = CustomerCard.fromJson({
        ...linda(),
        'orders': 1,
        'first_ms': ms(2026, 11, 14),
        'last_ms': ms(2026, 11, 14),
      });
      expect(once.summary(day), '1 order, yesterday');
      final never = CustomerCard.fromJson({'phone': '7815550155', 'known': false});
      expect(never.summary(day), 'No orders from this number yet');
      expect(never.recent, isEmpty);
    });

    test('the orders the list from before this POS counts are counted in, and said', () {
      // (docs/customer-list.md) the hub says them apart, as `before`; a hub older than the list says none
      expect(CustomerCard.fromJson(linda()).before, isNull);
      String said(Map<String, dynamic> more) => CustomerCard.fromJson({...linda(), ...more}).summary(day);
      Map<String, dynamic> list(int orders, {int? first, int? last}) => {
        'before': {'orders': orders, 'first_ms': first, 'last_ms': last},
      };
      const none = {'orders': 0, 'first_ms': null, 'last_ms': null};

      // both: the earlier first, the later last, and how many of them the POS itself never took
      expect(
        said(list(38, first: ms(2012, 3, 4), last: ms(2026, 10, 12))),
        '50 orders since Mar 2012, the last on Nov 3, 38 of them before this POS',
      );
      // the list alone: a number this POS has taken no order from yet
      expect(
        said({...none, ...list(38, first: ms(2012, 3, 4), last: ms(2026, 10, 12))}),
        '38 orders since Mar 2012, the last on Oct 12, all before this POS',
      );
      expect(
        said({...none, ...list(1, first: ms(2025, 6, 1), last: ms(2025, 6, 1))}),
        '1 order before this POS, on Jun 1, 2025',
      );
      // the website's part of the list says when they ordered last, never first: no "since" is made up,
      // also not from the orders taken here
      expect(said({...none, ...list(7, last: ms(2026, 9, 30))}), '7 orders, the last on Sep 30, all before this POS');
      expect(said(list(7, last: ms(2026, 9, 30))), '19 orders, the last on Nov 3, 7 of them before this POS');
      expect(said({...none, ...list(1, last: ms(2026, 11, 14))}), '1 order before this POS, yesterday');
      // a list with no days in it
      expect(said({...none, ...list(7)}), '7 orders, all before this POS');
      expect(said({...none, ...list(1)}), '1 order before this POS');
      // in the list, with no order counted there or here: said so, since the name came from somewhere
      expect(said({...none, ...list(0)}), 'On the customer list, no orders yet');
      // and an order counted there that is the later one
      expect(
        said(list(2, first: ms(2026, 11, 10), last: ms(2026, 11, 14))),
        '14 orders since Mar 2025, the last yesterday, 2 of them before this POS',
      );
      // what a hub says that is not a list's part is no list's part
      expect(CustomerCard.fromJson({...linda(), 'before': 'yes'}).before, isNull);
      expect(said({'before': <String, dynamic>{}}), '12 orders since Mar 2025, the last on Nov 3');
    });

    test('the card reads the tags a manager put on them, and none from a hub older than tags', () {
      expect(CustomerCard.fromJson(linda()).tags, isEmpty); // the hub said no `tags` at all
      final tagged = CustomerCard.fromJson({
        ...linda(),
        'tags': ['Catering client', 'VIP'],
      });
      expect(tagged.tags, ['Catering client', 'VIP']); // in the hub's order
      // what is no word is no tag
      expect(
        CustomerCard.fromJson({
          ...linda(),
          'tags': ['VIP', 7, null, '  '],
        }).tags,
        ['VIP'],
      );
      expect(CustomerCard.fromJson({...linda(), 'tags': 'VIP'}).tags, isEmpty);
    });

    test('a look-up that nothing answered is told from one that says nobody is known there', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      var how = 'known';
      final api = PosApi(
        settings,
        client: MockClient((request) async {
          if (how == 'lost' && request.url.path == '/customers/lookup') throw http.ClientException('cut');
          if (request.url.path != '/customers/lookup') return http.Response('{"status": "ok"}', 200);
          return switch (how) {
            'known' => http.Response(jsonEncode(linda()), 200),
            'older' => http.Response('{}', 200),
            _ => http.Response('{"detail": "Not Found"}', 404),
          };
        }),
      );
      addTearDown(api.dispose);
      final said = <(String, bool, bool)>[];
      for (final (next, phone) in [
        ('known', '781 555 1234'),
        ('lost', '781 555 1234'),
        ('older', '781 555 1234'),
        ('lost', '781 555 1234'),
        ('refused', '781 555 1234'),
        ('lost', '781 555 1234'),
        ('too short', '781'),
      ]) {
        how = next;
        said.add((next, await api.customer(phone) != null, api.customerLost));
      }
      expect(said, [
        ('known', true, false),
        ('lost', false, true),
        ('older', false, false),
        ('lost', false, true),
        ('refused', false, false),
        ('lost', false, true),
        ('too short', false, false),
      ]);
      // (and one that says nothing of booked tables has none for this number, where a lost answer is null)
      expect((await api.callerTables('781 555 1234'))?.booked, isEmpty);
    });

    test('same again says what went on, which prices moved and what was left off', () {
      final again = Again.fromJson(againP2);
      expect(again.lines.map((l) => (l.item, l.qty, l.priceMoved)), [
        ("General Tso's Chicken (Qt)", 2, true),
        ('California roll', 1, false),
      ]);
      expect(
        again.said,
        'Same again: 3 dishes added. '
        "General Tso's Chicken (Qt) is \$13.95 now, was \$12.95. "
        'NOT added: Birthday candle. It was typed in, not picked from the menu.',
      );
      expect(again.needsTelling, isTrue);

      final plain = Again.fromJson({
        'lines': [(againP2['lines'] as List)[1]],
        'missing': <Object>[],
      });
      expect((plain.said, plain.needsTelling), ('Same again: 1 dish added.', false));
      final none = Again.fromJson({
        'lines': <Object>[],
        'missing': [
          {'item': 'California roll', 'qty': 2, 'why': 'It is sold out today.'},
        ],
      });
      expect(none.said, 'Nothing was added. NOT added: 2 California roll. It is sold out today.');

      // choices kept in a shape this app cannot draw: the dish is left off and named, not put on the check
      final old = Again.fromJson({
        'missing': <Object>[],
        'lines': [
          {
            'item': 'Old dish',
            'qty': 1,
            'request': {
              'variant_id': 'OLD:1',
              'selections': [
                {'group_id': 'x'},
              ],
            },
          },
        ],
      });
      expect(old.lines, isEmpty);
      expect(old.said, 'Nothing was added. NOT added: Old dish. Its choices could not be read. Ring it in by hand.');
    });
  });

  group('on the to-go form', () {
    late FakeStack stack;
    late PhoneClient phone;

    setUp(() async {
      stack = FakeStack();
      phone = PhoneClient(stack, clock: () => day);
      await phone.apply(active);
      stack.events!.registered();
    });

    testWidgets('a caller the restaurant knows is on screen the moment the call is answered', (tester) async {
      final t = await pumpOrders(
        tester,
        const [],
        phone: phone,
        before: (hub) async => hub.customers[lindaDigits] = linda(),
      );
      stack.events!.incomingCall('c1', number: '+17815551234', name: 'WIRELESS CALLER');
      await tester.pump();
      phone.answer();
      stack.events!.callAccepted('c1');
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('order-details')), findsOneWidget);
      await openDetails(tester);
      expect(t.hub.customersAsked, [lindaDigits]);
      expect(text(tester, 'takeout-name'), 'Linda Chen'); // the name on her orders, not the trunk's
      expect(text(tester, 'takeout-phone'), '781 555 1234');
      expect(find.byKey(const ValueKey('customer-card')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('customer-summary'))).data,
        startsWith('12 orders since Mar 2025'),
      );
      expect(text(tester, 'customer-note'), 'no MSG, side door');
      expect(find.byKey(const ValueKey('customer-note-save')), findsNothing); // nothing changed, nothing to save
      expect(find.text("2 General Tso's Chicken (Qt), 2 California roll"), findsOneWidget);
      expect(find.textContaining('\$42.80'), findsOneWidget);
      expect(find.text('Egg roll'), findsOneWidget);
      expect(find.text('Same again'), findsNWidgets(2));
      await stop(tester);
    });

    testWidgets('Same again starts the order with those dishes and says what changed', (tester) async {
      final t = await pumpOrders(
        tester,
        const [],
        before: (hub) async {
          hub.customers[lindaDigits] = linda();
          hub.again['p2'] = againP2;
        },
      );
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      expect(text(tester, 'takeout-name'), 'Linda Chen'); // nothing was typed there: hers fills it

      await tester.ensureVisible(find.byKey(const ValueKey('again:p2')));
      await tester.tap(find.byKey(const ValueKey('again:p2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      final kinds = [for (final (_, op) in t.hub.sent) op['kind']];
      expect(kinds, ['create', 'add_line', 'add_line']);
      final ops = [for (final (_, op) in t.hub.sent) op['data'] as Map<String, dynamic>];
      expect(
        (ops[0]['customer_name'], ops[0]['phone'], ops[0]['order_type']),
        ('Linda Chen', '781 555 1234', 'takeout'),
      );
      expect(ops[1]['item'], "General Tso's Chicken (Qt)");
      expect(ops[1]['qty'], 2);
      expect(ops[1]['note'], 'extra crispy');
      expect(ops[1]['request'], gtc); // the dish and its choices as they were
      expect((ops[1]['by'], ops[1]['by_id']), ('Mike', 's3'));
      // a to-go order is not coursed (`Order.isCoursed`): its dishes are rung in with no course
      expect(ops[1].containsKey('course') || ops[2].containsKey('course'), isFalse);
      expect((ops[2]['item'], ops[2]['qty']), ('California roll', 1));
      expect(ops[2]['request'], roll);
      expect(ops[2].containsKey('note'), isFalse);
      expect({for (final (id, _) in t.hub.sent) id}, hasLength(1)); // all on the one new order
      expect(t.hub.notesKept, isEmpty); // the note was not touched

      final said = tester.widget<Text>(
        find.descendant(of: find.byKey(const ValueKey('again-said')), matching: find.bySubtype<Text>()),
      );
      expect(said.data, contains('Same again: 3 dishes added.'));
      expect(said.data, contains('is \$13.95 now, was \$12.95.'));
      expect(said.data, contains('NOT added: Birthday candle.'));
      expect(find.textContaining('Linda Chen'), findsWidgets); // the check is open
      expect(detailsOpen(tester), isFalse); // the rest of the details went: the dishes are to be seen
      expect(find.textContaining("General Tso's Chicken (Qt)"), findsWidgets); // with the dishes on it
      // and what they come to today, before the hub has priced them: the customer asks while they are on the line
      expect(find.text('27.90'), findsOneWidget);
      expect(find.text('6.50'), findsOneWidget);
      expect(find.text('34.40'), findsWidgets);
      await stop(tester);
    });

    testWidgets('Same again says what it comes to at once, before a hub has priced it', (tester) async {
      final t = await pumpOrders(
        tester,
        const [],
        before: (hub) async {
          hub.customers[lindaDigits] = linda();
          hub.again['p2'] = againP2;
        },
      );
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      t.hub.holdsOps = Completer<void>(); // (the order is on its way for as long as this test looks)
      await tester.ensureVisible(find.byKey(const ValueKey('again:p2')));
      await tester.tap(find.byKey(const ValueKey('again:p2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // 2 at 13.95 and 1 at 6.50; the tax is not known on a device that never read a check
      final foot = find.byKey(const ValueKey('check-foot'));
      expect(find.descendant(of: foot, matching: find.text('34.40')), findsOneWidget);
      expect(find.descendant(of: foot, matching: find.text(notKnown)), findsWidgets);
      expect(find.widgetWithText(TextButton, 'Pay & send'), findsOneWidget);
      t.hub.holdsOps!.complete();
      await tester.pumpAndSettle();
      await stop(tester);
    });

    testWidgets('a past order that cannot be read adds nothing and says so', (tester) async {
      final t = await pumpOrders(tester, const [], before: (hub) async => hub.customers[lindaDigits] = linda());
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      await tester.ensureVisible(find.byKey(const ValueKey('again:p1')));
      await tester.tap(find.byKey(const ValueKey('again:p1'))); // the hub lists no such order now
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(t.hub.sent, isEmpty);
      expect(
        find.text('The past order could not be read. The hub said: no such order. Nothing was added.'),
        findsOneWidget,
      );
      // her number was said: the order is kept when it is left, with nothing on it yet
      await leaveOrder(tester);
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['create']);
      await stop(tester);
    });

    testWidgets('a note is written for a new number, kept at once by the tick, and read back', (tester) async {
      final t = await pumpOrders(tester, const []);
      await openForm(tester);
      expect(find.byKey(const ValueKey('customer-card')), findsNothing); // no number, nobody to know
      await typeNumber(tester, '781 55');
      expect(find.byKey(const ValueKey('customer-card')), findsNothing); // half a number
      expect(t.hub.customersAsked, isEmpty);
      await typeNumber(tester, '781 555 0155');
      expect(t.hub.customersAsked, ['7815550155']);
      expect(find.text('No orders from this number yet'), findsOneWidget);
      expect(find.text('Same again'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('customer-note')), '  calls ahead   for 12 ');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('customer-note-save')));
      await tester.pumpAndSettle();
      expect(t.hub.notesKept, [('7815550155', 'calls ahead for 12', 'Mike')]); // on one line, with who wrote it
      expect(find.byKey(const ValueKey('customer-note-save')), findsNothing);
      // the order is left with nothing rung in: the note is kept all the same, and so is the order, for
      // the number that was typed on it
      await leaveOrder(tester);
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['create']);

      await openForm(tester);
      await typeNumber(tester, '(781) 555-0155');
      expect(text(tester, 'customer-note'), 'calls ahead for 12');
      await stop(tester);
    });

    testWidgets('the tags a manager put on the customer stand over the note on the form, to read', (tester) async {
      final t = await pumpOrders(
        tester,
        const [],
        before: (hub) async {
          hub.customers[lindaDigits] = {
            ...linda(),
            'tags': ['Catering client', 'VIP'],
          };
          // a number that never ordered and has no note, tagged ahead of its first call
          hub.customers['7815550155'] = {
            'phone': '7815550155',
            'known': true,
            'name': '',
            'note': '',
            'tags': ['Friend of the house'],
            'orders': 0,
            'first_ms': null,
            'last_ms': null,
            'recent': <Object>[],
          };
        },
      );
      await openForm(tester);
      expect(find.byKey(const ValueKey('customer-tags')), findsNothing); // nobody yet
      await typeNumber(tester, '781 555 1234');
      expect(tagsIn(tester, 'customer-tags'), ['Catering client', 'VIP']);
      // over the note, under how well the restaurant knows them
      final summary = tester.getRect(find.byKey(const ValueKey('customer-summary')));
      final tags = tester.getRect(find.byKey(const ValueKey('customer-tags')));
      final note = tester.getRect(find.byKey(const ValueKey('customer-note')));
      expect(summary.bottom <= tags.top && tags.bottom <= note.top, isTrue);
      // they are read here and written in the guest list: a tap on one does nothing, and nothing is sent
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('customer-tags')), matching: find.text('VIP')));
      await tester.pumpAndSettle();
      expect(tagsIn(tester, 'customer-tags'), ['Catering client', 'VIP']);
      expect(t.hub.notesKept, isEmpty);

      // another number: its own tags, and none of hers
      await typeNumber(tester, '781 555 0155');
      expect(find.text('No orders from this number yet'), findsOneWidget);
      expect(tagsIn(tester, 'customer-tags'), ['Friend of the house']);
      // and a number nobody tagged shows none
      await typeNumber(tester, '781 555 0177');
      expect(find.byKey(const ValueKey('customer-tags')), findsNothing);
      await stop(tester);
    });

    testWidgets('a note changed in the details is kept when the order is left', (tester) async {
      final t = await pumpOrders(tester, const [], before: (hub) async => hub.customers[lindaDigits] = linda());
      await openForm(tester);
      await tester.enterText(find.byKey(const ValueKey('takeout-name')), 'Bob');
      await typeNumber(tester, '781 555 1234');
      expect(text(tester, 'takeout-name'), 'Bob'); // a name that was typed is left alone
      await tester.enterText(find.byKey(const ValueKey('customer-note')), 'no MSG, back door');
      await tester.pump();
      await leaveOrder(tester);
      await tester.pumpAndSettle();
      expect(t.hub.notesKept, [(lindaDigits, 'no MSG, back door', 'Mike')]);
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['create']);
      await stop(tester);
    });

    testWidgets('a note the hub will not keep is said, and the order is kept all the same', (tester) async {
      final t = await pumpOrders(tester, const [], before: (hub) async => hub.customers[lindaDigits] = linda());
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      t.hub.notesRefused = true;
      await tester.enterText(find.byKey(const ValueKey('customer-note')), 'side door only');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('customer-note-save')));
      await tester.pumpAndSettle();
      expect(find.text('Not saved. Try again.'), findsOneWidget);
      await leaveOrder(tester);
      await tester.pumpAndSettle();
      expect(find.text('The note about the customer was not saved. The hub is not answering.'), findsOneWidget);
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['create']);
      await stop(tester);
    });

    testWidgets('and one whose answer was lost is not said to be lost with it', (tester) async {
      final t = await pumpOrders(tester, const [], before: (hub) async => hub.customers[lindaDigits] = linda());
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      await tester.enterText(find.byKey(const ValueKey('customer-note')), 'side door only');
      await tester.pump();
      t.hub.notesDeaf = true;
      await leaveOrder(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('The note about the customer may not be saved. The hub took too long to answer.'),
        findsOneWidget,
      );
      expect(t.hub.notesKept, isNotEmpty);
      await stop(tester);
    });

    testWidgets('a hub older than customers leaves the form as it was', (tester) async {
      final t = await pumpOrders(tester, const [], before: (hub) async => hub.customersOld = true);
      await openForm(tester);
      await typeNumber(tester, '781 555 1234');
      expect(find.byKey(const ValueKey('customer-card')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('takeout-name')), 'Linda');
      await tester.pump();
      await leaveOrder(tester);
      await tester.pumpAndSettle();
      expect([for (final (_, op) in t.hub.sent) op['kind']], ['create']);
      expect(t.hub.notesKept, isEmpty);
      await stop(tester);
    });
  });

  group('on the order', () {
    Future<Terminal> pumpToGo(WidgetTester tester, {String? phone, Map<String, dynamic>? customer, Size? size}) async {
      final t = await terminal(tester);
      if (size != null) tester.view.physicalSize = size;
      final order = takeout('o5', no: 12, name: 'Linda', channel: 'phone');
      if (phone != null) (order['fields'] as Map<String, dynamic>)['phone'] = phone;
      t.hub.orders.add(order);
      if (customer != null) t.hub.customers[customer['phone'] as String] = customer;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o5', staffName: 'Amy'),
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('the note about the customer is on the screen of their order', (tester) async {
      final t = await pumpToGo(tester, phone: '781 555 1234', customer: linda());
      expect(t.hub.customersAsked, [lindaDigits]);
      expect(find.byKey(const ValueKey('customer-note-strip')), findsOneWidget);
      expect(find.text('Customer note: no MSG, side door'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // the order is read again and again: the customer once
      await tester.pump();
      expect(t.hub.customersAsked, [lindaDigits]);
      await stop(tester);
    });

    testWidgets('the tags a manager put on the customer stand in the strip before the note', (tester) async {
      await pumpToGo(
        tester,
        phone: '781 555 1234',
        customer: {
          ...linda(),
          'tags': ['Catering client', 'VIP'],
        },
      );
      expect(tagsIn(tester, 'customer-note-strip'), ['Catering client', 'VIP']);
      // the labels first, the note after them on the same line where there is room
      final vip = tester.getRect(find.byKey(const ValueKey('customer-tag:VIP')));
      final note = tester.getRect(find.text('Customer note: no MSG, side door'));
      expect(vip.right <= note.left && vip.center.dy > note.top && vip.center.dy < note.bottom, isTrue);
      expect(tester.getSize(find.byKey(const ValueKey('customer-note-strip'))).height, lessThan(30)); // one line
      await stop(tester);
    });

    testWidgets('tags and no note: the strip says the tags alone', (tester) async {
      await pumpToGo(
        tester,
        phone: '781 555 1234',
        customer: {
          ...linda(note: ''),
          'tags': ['VIP'],
        },
      );
      expect(tagsIn(tester, 'customer-note-strip'), ['VIP']);
      expect(find.textContaining('Customer note'), findsNothing);
      await stop(tester);
    });

    testWidgets('on a small phone six long tags and a long note all stay on the strip', (tester) async {
      const tags = [
        'Catering client',
        'Friend of the house',
        'Knows the owner well',
        'Regular at the bar',
        'Sushi counter regular',
        'VIP',
      ];
      await pumpToGo(
        tester,
        size: const Size(320, 568),
        phone: '781 555 1234',
        customer: {
          ...linda(note: 'Allergic to peanuts and shellfish, calls from the car, rings twice at the side door'),
          'tags': tags,
        },
      );
      expect(tester.takeException(), isNull); // nothing runs off the screen
      final strip = tester.getRect(find.byKey(const ValueKey('customer-note-strip')));
      expect(strip.width, 320);
      // every label is on it, and the note has a line of its own under them: neither hides the other
      expect(tagsIn(tester, 'customer-note-strip'), tags);
      final note = tester.getRect(find.textContaining('Customer note: Allergic to peanuts'));
      for (final tag in tags) {
        final mark = tester.getRect(find.byKey(ValueKey('customer-tag:$tag')));
        expect(mark.left >= strip.left && mark.right <= strip.right && mark.bottom <= note.top, isTrue, reason: tag);
      }
      expect(note.right <= strip.right && note.bottom <= strip.bottom, isTrue);
      expect(note.height, lessThan(24)); // the note keeps to one line, as it always did
      await stop(tester);
    });

    testWidgets('no note, no number: no strip', (tester) async {
      var t = await pumpToGo(
        tester,
        phone: '781 555 1234',
        customer: linda(note: ''),
      );
      expect(find.byKey(const ValueKey('customer-note-strip')), findsNothing);
      await stop(tester);
      t = await pumpToGo(tester);
      expect(find.byKey(const ValueKey('customer-note-strip')), findsNothing);
      expect(t.hub.customersAsked, isEmpty); // an order without a number asks nothing
      await stop(tester);
    });
  });
}
