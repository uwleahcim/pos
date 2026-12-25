import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'customers_test.dart' show linda, lindaDigits;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;
import 'tabs_test.dart' show tab;

/// The details of a to-go order in the house look (docs/nothing-shifts.md, docs/how-much-fits.md):
///
/// - a note about the customer that could not be kept is said on the edge of its own box, where it stays
///   until the note is kept, and nothing under the box moves for it;
/// - the arrow that opens the details is the one arrow of the app and takes a finger on 44 by 44, on a
///   phone's slim line too, which is no taller for it.

/// A phone: its size, and how large its type is set.
typedef Phone = ({String name, Size size, double type});

const usual = (name: 'a phone', size: Size(390, 844), type: 1.0);
const small = (name: 'a small phone with large type', size: Size(320, 568), type: 1.3);
const tablet = (name: 'a tablet', size: Size(1180, 820), type: 1.0);

Finder key(String name) => find.byKey(ValueKey(name));

/// What the hub is asked about a number: who is at it, and the tables it has booked.
bool about(Uri url) => url.path == '/customers/lookup' || url.path == '/reservations/caller';

/// Where the hub keeps the note about Linda.
bool note(Uri url) => url.path == '/customers/$lindaDigits';

/// Linda's phone order for pickup with one dish on it, at her number.
Map<String, dynamic> toGo() => {
  'order_id': 'o1',
  'status': 'open',
  'fields': {
    'order_type': 'takeout',
    'order_no': 14,
    'customer_name': 'Linda Chen',
    'phone': '781 555 1234',
    'channel': 'phone',
  },
  'lines': {'L1': line('Egg roll')..['seat'] = null},
  'fired': <String, dynamic>{},
};

/// A terminal whose hub knows Linda (twelve orders, a note, her two latest orders) and a table she booked.
/// The hub can be kept from answering one call or another.
Future<(Terminal, Slow)> lindasHub(WidgetTester tester) async {
  final (t, slow) = await slowTerminal(tester, about);
  t.hub
    ..customers[lindaDigits] = linda()
    ..bookings = [Hub.booking('b1', 'Chen', 4, day: '2026-11-17', time: '18:30', table: 'A8', phone: '781 555 1234')]
    ..orders.add(toGo());
  return (t, slow);
}

/// Linda's order on [phone], in the app's own look.
Future<void> show(WidgetTester tester, Terminal t, Phone phone) async {
  tester.view
    ..physicalSize = phone.size
    ..devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(phone.type)),
        child: child!,
      ),
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  // (a check waits four tenths of a second, at the most, for what the hub says of its customer)
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Future<void> stop(WidgetTester tester) => tester.pumpWidget(const SizedBox()); // stops the refresh timers

bool detailsOpen(WidgetTester tester) => key('order-details-more').evaluate().isNotEmpty;

/// Where the things under the hub's words stand: the buttons a finger is on its way to.
Map<String, Rect> under(WidgetTester tester) => {
  for (final name in ['channel:counter', 'channel:phone', 'locale:en', 'handover:pickup', 'handover:delivery'])
    name: tester.getRect(key(name)),
};

void main() {
  for (final phone in <Phone>[usual, small]) {
    group('a note about the customer that could not be kept, on ${phone.name}', () {
      /// The details open on Linda's card, with [typed] in the note box.
      Future<Slow> typedNote(WidgetTester tester, String typed) async {
        final (t, slow) = await lindasHub(tester);
        await show(tester, t, phone);
        await tester.tap(key('details-more'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(key('customer-note'));
        await tester.pumpAndSettle();
        await tester.enterText(key('customer-note'), typed);
        await tester.pumpAndSettle();
        return slow;
      }

      InputDecoration look(WidgetTester tester) => tester.widget<TextField>(key('customer-note')).decoration!;

      /// The box, the tick in it, and what stands under the box.
      Map<String, Rect> places(WidgetTester tester) => {
        'the note': tester.getRect(key('customer-note')),
        'the tick': tester.getRect(key('customer-note-save')),
        'Same again': tester.getRect(key('again:p2')),
        ...under(tester),
      };

      testWidgets('is said on the edge of its box, and nothing moves for it', (tester) async {
        final slow = await typedNote(tester, 'no MSG, back door');
        final before = places(tester);
        expect(look(tester).labelText, 'Note about this customer');
        expect(find.byTooltip('Save the note now'), findsOneWidget);

        slow.away = note; // no hub takes it
        await tester.tap(key('customer-note-save'));
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsOneWidget);
        expect(look(tester).labelText, 'Not saved. Try again.', reason: 'on the edge of the box');
        expect(look(tester).errorText, isNull, reason: 'no line comes under the box');
        expect(places(tester), before);
        // the tick in the box is the way to try again, and says so
        expect(find.byTooltip('Try again'), findsOneWidget);
        expect(find.byTooltip('Save the note now'), findsNothing);
        // in the colour of a mistake
        final scheme = PosTheme.light().colorScheme;
        final words = tester.renderObject<RenderParagraph>(find.text('Not saved. Try again.'));
        expect(words.text.style?.color, scheme.error);
        await stop(tester);
      });

      testWidgets('stays there while the note is typed on, until the hub has the note', (tester) async {
        final slow = await typedNote(tester, 'no MSG, back door');
        final before = places(tester);
        slow.away = note;
        await tester.tap(key('customer-note-save'));
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsOneWidget);

        await tester.enterText(key('customer-note'), 'no MSG, back door!');
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsOneWidget, reason: 'the note is still not kept');
        expect(places(tester), before);

        // the tick in the box is the way to try again: the hub is back, and takes it
        slow
          ..away = ((_) => false)
          ..refuse = (url) => note(url) ? json({'phone': lindaDigits, 'note': 'no MSG, back door!', 'max': 120}) : null;
        await tester.tap(key('customer-note-save'));
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsNothing);
        expect(look(tester).labelText, 'Note about this customer');
        expect(key('customer-note-save'), findsNothing, reason: 'kept: nothing is left to save');
        expect(tester.getRect(key('customer-note')), before['the note']);
        expect(under(tester), {
          for (final MapEntry(key: name, value: at) in before.entries)
            if (name.contains(':') && !name.startsWith('again')) name: at,
        });
        await stop(tester);
      });

      testWidgets('is gone when the note is put back as the hub has it', (tester) async {
        final slow = await typedNote(tester, 'no MSG, back door');
        slow.away = note;
        await tester.tap(key('customer-note-save'));
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsOneWidget);
        await tester.enterText(key('customer-note'), 'no MSG, side door');
        await tester.pumpAndSettle();
        expect(find.text('Not saved. Try again.'), findsNothing, reason: 'there is nothing left to keep');
        expect(look(tester).labelText, 'Note about this customer');
        await stop(tester);
      });
    });

    group('the arrow of the details, on ${phone.name}', () {
      testWidgets('is the one arrow, and the slim line is no taller for the finger it takes', (tester) async {
        final (t, _) = await lindasHub(tester);
        await show(tester, t, phone);
        final arrow = find.descendant(of: key('details-more'), matching: find.byType(FoldArrow));
        expect(arrow, findsOneWidget);
        expect(tester.widget<FoldArrow>(arrow).out, isFalse);
        // one slim row of small type: the menu keeps the room
        final line = tester.getSize(key('order-details')).height;
        expect(line, lessThan(44));
        expect(line, phone.type == 1.0 ? 31 : lessThan(40)); // (30 and the rule under it)
        await stop(tester);
      });

      testWidgets('takes a finger anywhere on 44 by 44 at the end of the slim line', (tester) async {
        final (t, _) = await lindasHub(tester);
        await show(tester, t, phone);
        final line = tester.getRect(key('order-details'));
        // the box a finger gets: 44 across at the end of the line, 44 down from the line's top
        final finger = Rect.fromLTWH(line.right - 44, line.top, 44, 44);
        expect(line.height, lessThan(44), reason: 'the line itself is slimmer than a finger');
        // the arrow is as high as its line (less the rule under it), and the strip under the line makes 44 of
        // it, to the point: with large type the line is taller and the strip shorter
        expect(tester.getSize(key('details-more')), Size(44, line.height - 1));
        expect(
          tester.getRect(key('details-more-reach')),
          Rect.fromLTRB(line.right - 44, line.bottom, line.right, line.top + 44),
        );
        for (final at in [
          finger.center,
          finger.topLeft + const Offset(1, 1),
          finger.topRight + const Offset(-1, 1),
          finger.bottomLeft + const Offset(1, -1),
          finger.bottomRight + const Offset(-1, -1),
        ]) {
          expect(detailsOpen(tester), isFalse);
          await tester.tapAt(at);
          await tester.pumpAndSettle();
          expect(detailsOpen(tester), isTrue, reason: 'a finger at $at in $finger opens the details');
          await tester.tap(key('details-more'));
          await tester.pumpAndSettle();
        }
        await stop(tester);
      });

      testWidgets('and no further: a finger under that box is on what is under the line', (tester) async {
        final (t, _) = await lindasHub(tester);
        await show(tester, t, phone);
        final line = tester.getRect(key('order-details'));
        await tester.tapAt(Offset(line.right - 22, line.top + 44 + 2));
        await tester.pumpAndSettle();
        expect(detailsOpen(tester), isFalse);
        await tester.tapAt(Offset(line.right - 44 - 2, line.bottom + 4));
        await tester.pumpAndSettle();
        expect(detailsOpen(tester), isFalse);
        await stop(tester);
      });

      testWidgets('takes a finger on 44 by 44 beside the boxes too, where it closes them', (tester) async {
        final (t, _) = await lindasHub(tester);
        await show(tester, t, phone);
        await tester.tap(key('details-more'));
        await tester.pumpAndSettle();
        final arrow = find.descendant(of: key('details-more'), matching: find.byType(FoldArrow));
        expect(tester.widget<FoldArrow>(arrow).out, isTrue);
        expect(tester.getSize(key('details-more')), const Size(44, 44));
        // the row is as high as its boxes make it, with 5 over and under them and the rule: no higher for
        // the arrow, which needs no strip under this line
        expect(tester.getSize(key('order-details')).height, tester.getSize(key('takeout-name')).height + 10 + 1);
        expect(key('details-more-reach'), findsNothing);
        final middle = tester.getCenter(key('details-more'));
        for (final off in const [Offset(-21, -21), Offset(21, -21), Offset(-21, 21), Offset(21, 21)]) {
          if (!detailsOpen(tester)) {
            await tester.tap(key('details-more'));
            await tester.pumpAndSettle();
          }
          await tester.tapAt(middle + off);
          await tester.pumpAndSettle();
          expect(detailsOpen(tester), isFalse, reason: 'a finger $off from the arrow closes the details');
        }
        await stop(tester);
      });
    });
  }

  testWidgets('a bar tab has no arrow, and nothing under its line takes a finger for one', (tester) async {
    final (t, _) = await lindasHub(tester);
    t.hub.orders
      ..clear()
      ..add(tab('o1', 'Dana'));
    await show(tester, t, usual);
    expect(key('tab-name-line'), findsOneWidget);
    expect(key('details-more'), findsNothing);
    expect(key('details-more-reach'), findsNothing);
    await stop(tester);
  });

  testWidgets('on a tablet the arrow beside the boxes takes a finger on 44 by 44', (tester) async {
    final (t, _) = await lindasHub(tester);
    await show(tester, t, tablet);
    expect(find.descendant(of: key('details-more'), matching: find.byType(FoldArrow)), findsOneWidget);
    final middle = tester.getCenter(key('details-more'));
    for (final off in const [Offset(-21, -21), Offset(21, -21), Offset(-21, 21), Offset(21, 21)]) {
      if (detailsOpen(tester)) {
        await tester.tap(key('details-more'));
        await tester.pumpAndSettle();
      }
      await tester.tapAt(middle + off);
      await tester.pumpAndSettle();
      expect(detailsOpen(tester), isTrue, reason: 'a finger $off from the arrow opens the details');
    }
    await stop(tester);
  });
}
