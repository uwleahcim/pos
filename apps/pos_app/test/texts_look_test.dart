import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/one_line.dart';
import 'package:pos_app/screens/theme.dart';

import 'hub.dart';
import 'texts_test.dart' show at, key, lee, pat, pumpTexts, tapKey, twoConversations;

/// How the Texts screen looks and moves (docs/text-inbox.md, "How it reads"): a conversation reads as one
/// thing, what is asked under it stands where the thumb is, and what moves on it was asked for and moves
/// nothing else (docs/nothing-shifts.md, "Motion").

const tablet = Size(1400, 900);
const phone = Size(390, 844);

/// That time [daysAgo] days before the day of the pretend hub's clock (16 November 2026).
int on(int daysAgo, int hour, [int minute = 0]) =>
    DateTime(2026, 11, 16 - daysAgo, hour, minute).millisecondsSinceEpoch;

/// The words under a text; null where the next text says them for both.
String? under(WidgetTester tester, String id) {
  final found = key('text-under:$id');
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The day that stands over a text; null where it is not the first of its day.
String? day(WidgetTester tester, String id) {
  final found = key('text-day:$id');
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The corners of the text's own shape.
BorderRadius corners(WidgetTester tester, String id) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: key('text:$id'),
          matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null),
        )
        .first,
  );
  return (box.decoration! as BoxDecoration).borderRadius! as BorderRadius;
}

/// The shape of the text itself, without the room around it.
Rect shape(WidgetTester tester, String id) => tester.getRect(
  find
      .descendant(of: key('text:$id'), matching: find.byWidgetPredicate((w) => w is Container && w.decoration != null))
      .first,
);

/// How much of a text that is coming in is seen: null where it is simply there.
double? comingIn(WidgetTester tester, String id) {
  final fades = find.descendant(of: key('text:$id'), matching: find.byType(FadeTransition));
  return fades.evaluate().isEmpty ? null : tester.widget<FadeTransition>(fades.first).opacity.value;
}

/// Pat wrote three times in a row, was answered twice by Amy and once by Ben.
void aRun(Hub hub) {
  hub.conversation(pat, name: 'Pat Sullivan', [
    Hub.aText('t1', pat, 'Hi', atMs: at(15, 40)),
    Hub.aText('t2', pat, 'Can I get two egg rolls?', atMs: at(15, 41)),
    Hub.aText('t3', pat, 'For pickup', atMs: at(15, 43)),
    Hub.aText('t4', pat, 'Sure!', atMs: at(15, 44), inbound: false, by: 'Amy'),
    Hub.aText('t5', pat, 'Ready in 15 minutes.', atMs: at(15, 45), inbound: false, by: 'Amy'),
    Hub.aText('t6', pat, 'It is on the shelf.', atMs: at(15, 46), inbound: false, by: 'Ben'),
  ]);
}

/// Thirty conversations, so the list is longer than a phone.
void many(Hub hub) {
  for (var n = 10; n < 40; n++) {
    final number = '+178155501$n';
    hub.conversation(number, name: 'Guest $n', [Hub.aText('m$n', number, 'Text $n', atMs: at(12, n))]);
  }
}

double listAt(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const ValueKey('texts-list'), skipOffstage: false),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position
    .pixels;

void main() {
  group('a conversation reads as one', () {
    testWidgets('texts that go on from one another stand close, and say once what is under them', (tester) async {
      await pumpTexts(tester, hub: aRun, open: pat);
      expect(under(tester, 't1'), isNull);
      expect(under(tester, 't2'), isNull);
      expect(under(tester, 't3'), '3:43 PM');
      expect(under(tester, 't4'), isNull);
      expect(under(tester, 't5'), 'Amy · 3:45 PM · Delivered');
      expect(under(tester, 't6'), 'Ben · 3:46 PM · Delivered', reason: 'somebody else sent it: it is said');
      const round = Radius.circular(18), tight = Radius.circular(5);
      // the customer's are on the left, and the corners between them are the tight ones
      expect(
        corners(tester, 't1'),
        const BorderRadius.only(topLeft: round, bottomLeft: tight, topRight: round, bottomRight: round),
      );
      expect(
        corners(tester, 't2'),
        const BorderRadius.only(topLeft: tight, bottomLeft: tight, topRight: round, bottomRight: round),
      );
      expect(
        corners(tester, 't3'),
        const BorderRadius.only(topLeft: tight, bottomLeft: round, topRight: round, bottomRight: round),
      );
      // ours are on the right
      expect(
        corners(tester, 't4'),
        const BorderRadius.only(topLeft: round, bottomLeft: round, topRight: round, bottomRight: tight),
      );
      expect(
        corners(tester, 't5'),
        const BorderRadius.only(topLeft: round, bottomLeft: round, topRight: tight, bottomRight: round),
      );
      expect(corners(tester, 't6'), BorderRadius.circular(18));
      final close = shape(tester, 't2').top - shape(tester, 't1').bottom;
      final apart = shape(tester, 't4').top - shape(tester, 't3').bottom;
      expect(close, lessThan(4));
      expect(apart, greaterThan(close + 8), reason: 'the other side answering is seen as a gap');
      await stop(tester);
    });

    testWidgets('the day stands once over the first text of each day', (tester) async {
      await pumpTexts(
        tester,
        open: pat,
        hub: (hub) => hub.conversation(pat, name: 'Pat', [
          Hub.aText('d1', pat, 'Do you cater?', atMs: on(2, 18, 5)),
          Hub.aText('d2', pat, 'We do.', atMs: on(2, 18, 9), inbound: false, by: 'Amy'),
          Hub.aText('d3', pat, 'Thirty people on Friday', atMs: on(1, 23, 58)),
          Hub.aText('d4', pat, 'Are you there?', atMs: on(0, 0, 1)),
          Hub.aText('d5', pat, 'Hello?', atMs: on(0, 9, 30)),
        ]),
      );
      expect(day(tester, 'd1'), 'Sat, Nov 14');
      expect(day(tester, 'd2'), isNull);
      expect(day(tester, 'd3'), 'Yesterday');
      expect(day(tester, 'd4'), 'Today');
      expect(day(tester, 'd5'), isNull);
      // no text says its day again, and one does not go on from another across midnight
      expect(under(tester, 'd1'), '6:05 PM');
      expect(under(tester, 'd2'), 'Amy · 6:09 PM · Delivered');
      expect(under(tester, 'd3'), '11:58 PM');
      expect(under(tester, 'd4'), '12:01 AM');
      await stop(tester);
    });

    testWidgets('a text that was not sent always says so under it', (tester) async {
      await pumpTexts(
        tester,
        open: pat,
        hub: (hub) => hub.conversation(pat, name: 'Pat', [
          Hub.aText('f1', pat, 'Your order is ready.', atMs: at(15, 40), inbound: false, by: 'Amy'),
          Hub.aText(
            'f2',
            pat,
            'It is on the shelf.',
            atMs: at(15, 41),
            inbound: false,
            by: 'Amy',
            state: 'failed',
            said: 'Not a mobile number',
          ),
          Hub.aText('f3', pat, 'Did you get my text?', atMs: at(15, 42), inbound: false, by: 'Amy'),
        ]),
      );
      expect(under(tester, 'f1'), 'Amy · 3:40 PM · Delivered');
      expect(under(tester, 'f2'), 'Amy · 3:41 PM · Not sent: Not a mobile number');
      expect(under(tester, 'f3'), 'Amy · 3:42 PM · Delivered');
      expect(corners(tester, 'f2'), BorderRadius.circular(18), reason: 'it is not drawn as part of what went');
      await stop(tester);
    });

    testWidgets('on a wide screen it keeps to a column down its middle, and so does what is under it', (tester) async {
      await pumpTexts(tester, hub: aRun, open: pat, size: const Size(1600, 900));
      final pane = tester.getRect(key('text-thread'));
      expect(pane.width, greaterThan(1200));
      final left = pane.center.dx - 360, right = pane.center.dx + 360;
      for (final id in ['t1', 't2', 't3']) {
        expect(shape(tester, id).left, closeTo(left, 0.5), reason: '$id stands on the left of the column');
      }
      for (final id in ['t4', 't5', 't6']) {
        expect(shape(tester, id).right, closeTo(right, 0.5), reason: '$id stands on the right of the column');
      }
      expect(tester.getRect(key('text-box-edge')).left, greaterThanOrEqualTo(left));
      expect(tester.getRect(key('text-send')).right, lessThanOrEqualTo(right));
      expect(tester.getRect(key('text-start-order')).left, greaterThanOrEqualTo(left));
      await stop(tester);
    });

    testWidgets('on a phone it has the whole width', (tester) async {
      await pumpTexts(tester, hub: aRun, size: phone);
      await tapKey(tester, 'text-thread:$pat');
      expect(shape(tester, 't1').left, 12);
      expect(shape(tester, 't6').right, 390 - 12);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });

  group('under a conversation', () {
    testWidgets('Start order and Book a table stand over the box, as wide as their words on every screen', (
      tester,
    ) async {
      final widths = <(double, double)>[];
      for (final size in [tablet, phone, const Size(320, 640)]) {
        await pumpTexts(tester, size: size);
        await tapKey(tester, 'text-thread:$pat');
        final order = tester.getRect(key('text-start-order'));
        final table = tester.getRect(key('text-book-table'));
        final box = tester.getRect(key('text-box-edge'));
        final texts = tester.getRect(key('text-thread'));
        for (final button in [order, table]) {
          expect(button.top, greaterThanOrEqualTo(texts.bottom), reason: 'under the texts');
          expect(button.bottom, lessThanOrEqualTo(box.top), reason: 'over the box');
          expect(button.left, greaterThanOrEqualTo(box.left), reason: 'from the left, where the box starts');
        }
        expect(order.top <= table.top && (order.top < table.top || order.left < table.left), isTrue);
        expect(tester.takeException(), isNull, reason: 'nothing runs off at ${size.width}');
        widths.add((order.width, table.width));
        await stop(tester);
      }
      // a button stretched to its share of the screen would be wider where the screen is
      expect(widths.toSet(), hasLength(1));
      expect(widths.first.$1, lessThan(300));
    });

    testWidgets('the box is drawn as one thing with its picture button, and its edge says where the keyboard is', (
      tester,
    ) async {
      await pumpTexts(tester, theme: PosTheme.light());
      await tapKey(tester, 'text-thread:$pat');
      final scheme = PosTheme.light().colorScheme;
      BoxDecoration edge() => tester.widget<DecoratedBox>(key('text-box-edge')).decoration as BoxDecoration;
      expect(edge().border!.top.color, Colors.transparent);
      final was = (tester.getRect(key('text-box-edge')), tester.getRect(key('text-send')));
      await tester.tap(key('text-box'));
      await tester.pumpAndSettle();
      expect(edge().border!.top.color, scheme.primary);
      expect(
        (tester.getRect(key('text-box-edge')), tester.getRect(key('text-send'))),
        was,
        reason: 'the edge takes no room',
      );
      await stop(tester);
    });
  });

  group('what moves', () {
    testWidgets('a text sent while the conversation is open comes in softly; the ones it opened with are there', (
      tester,
    ) async {
      final (t, _) = await pumpTexts(tester);
      await tapKey(tester, 'text-thread:$pat');
      expect(comingIn(tester, 't1'), isNull);
      expect(comingIn(tester, 't2'), isNull);
      final old = shape(tester, 't2');
      await tester.enterText(key('text-box'), 'See you soon.');
      await tester.pump();
      await tester.tap(key('text-send'));
      await tester.pump(); // the hub answers
      await tester.pump(); // and the text is on the screen
      final id = t.hub.textPosts.single.$2['id'] as String;
      await tester.pump(const Duration(milliseconds: 60));
      expect(comingIn(tester, id), allOf(greaterThan(0), lessThan(1)));
      final place = tester.getRect(key('text:$id'));
      final moved = shape(tester, 't2');
      expect(moved.top, lessThan(old.top), reason: 'the older texts made room at once');
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(key('text:$id')), place, reason: 'it does not slide');
      expect(shape(tester, 't2'), moved, reason: 'and nothing else moves while it comes');
      await tester.pumpAndSettle();
      expect(comingIn(tester, id), 1);
      expect(comingIn(tester, 't2'), isNull);
      await stop(tester);
    });

    testWidgets('where the device asks for less motion a new text is simply there', (tester) async {
      final (t, _) = await pumpTexts(tester, still: true);
      await tapKey(tester, 'text-thread:$pat');
      await tester.enterText(key('text-box'), 'See you soon.');
      await tester.pump();
      await tester.tap(key('text-send'));
      await tester.pump();
      await tester.pump();
      final id = t.hub.textPosts.single.$2['id'] as String;
      expect(key('text:$id'), findsOneWidget);
      expect(comingIn(tester, id), isNull);
      await stop(tester);
    });

    testWidgets('on a phone the conversation comes up over the list, which keeps its place for the way back', (
      tester,
    ) async {
      await pumpTexts(tester, hub: many, size: phone);
      await tester.drag(key('texts-list'), const Offset(0, -700));
      await tester.pumpAndSettle();
      final scrolled = listAt(tester);
      expect(scrolled, greaterThan(300));
      final row = find
          .byWidgetPredicate((w) {
            final k = w.key;
            return k is ValueKey<String> && k.value.startsWith('text-thread:');
          })
          .at(2);
      final number = (tester.widget(row).key! as ValueKey<String>).value.substring(12);
      await tester.tap(row);
      await tester.pump(); // the tap
      await tester.pump(const Duration(milliseconds: 60));
      // part of the way up: the list is still under it
      final over = find.ancestor(of: key('texts-over'), matching: find.byType(FadeTransition)).first;
      expect(tester.widget<FadeTransition>(over).opacity.value, allOf(greaterThan(0), lessThan(1)));
      expect(key('texts-list'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.widget<FadeTransition>(over).opacity.value, 1);
      expect(
        tester.getTopLeft(key('texts-over')).dy,
        tester.getTopLeft(find.byKey(const ValueKey('texts-under'), skipOffstage: false)).dy,
      );
      expect(key('texts-list'), findsNothing, reason: 'wholly covered, the list is not drawn');
      expect(find.byKey(const ValueKey('texts-list'), skipOffstage: false), findsOneWidget, reason: 'but it is kept');
      expect(tester.widget<OneLine>(key('text-thread-title')).words, startsWith('Guest'));
      // back: it goes down, takes no touch on its way, and the list is where it was
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(key('texts-list'), findsOneWidget);
      expect(tester.widget<FadeTransition>(over).opacity.value, lessThan(1));
      expect(
        tester
            .widget<IgnorePointer>(find.ancestor(of: key('texts-over'), matching: find.byType(IgnorePointer)).first)
            .ignoring,
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(key('texts-over'), findsNothing);
      expect(listAt(tester), scrolled);
      expect(key('text-thread:$number'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('where the device asks for less motion the conversation is there and gone at once', (tester) async {
      await pumpTexts(tester, size: phone, still: true);
      await tester.tap(key('text-thread:$pat'));
      await tester.pump();
      await tester.pump();
      final over = find.ancestor(of: key('texts-over'), matching: find.byType(FadeTransition)).first;
      expect(tester.widget<FadeTransition>(over).opacity.value, 1);
      expect(key('texts-list'), findsNothing);
      await tester.pageBack();
      await tester.pump();
      await tester.pump();
      expect(key('texts-over'), findsNothing);
      expect(key('texts-list'), findsOneWidget);
      await tester.pumpAndSettle();
      await stop(tester);
    });
  });

  group('the list', () {
    testWidgets('each conversation is a card with who it is; the open one is lit, and none has a check mark', (
      tester,
    ) async {
      final theme = PosTheme.light();
      await pumpTexts(
        tester,
        theme: theme,
        hub: (hub) {
          twoConversations(hub);
          hub.conversation('+17815550123', name: 'Pat Sullivan', [
            Hub.aText('p1', '+17815550123', 'Thanks!', atMs: at(14)),
          ]);
        },
      );
      Card card(String number) =>
          tester.widget<Card>(find.descendant(of: key('text-thread:$number'), matching: find.byType(Card)));
      expect(find.descendant(of: key('text-thread:+17815550123'), matching: find.text('PS')), findsOneWidget);
      expect(find.descendant(of: key('text-thread:$pat'), matching: find.text('P')), findsOneWidget);
      // a number the POS has no name for has a person where the letters would be
      expect(find.descendant(of: key('text-thread:$lee'), matching: find.byIcon(Icons.person_outline)), findsOneWidget);
      expect(card(pat).color, isNull);
      await tapKey(tester, 'text-thread:$pat');
      expect(card(pat).color, theme.colorScheme.secondaryContainer);
      expect(card(lee).color, isNull);
      expect(find.byIcon(Icons.check), findsNothing);
      // the dot of a conversation nobody has read is on its mark, so the name keeps the row's whole width
      final dot = tester.getRect(key('text-unread:$lee'));
      final mark = tester.getRect(
        find.descendant(of: key('text-thread:$lee'), matching: find.byIcon(Icons.person_outline)),
      );
      expect(dot.center.dx, greaterThan(mark.center.dx));
      expect(dot.center.dy, lessThan(mark.center.dy));
      await stop(tester);
    });

    testWidgets('a card is the same height on a phone and a tablet, and nothing runs off a narrow one', (tester) async {
      await pumpTexts(tester, size: tablet);
      final wide = tester.getSize(key('text-thread:$pat')).height;
      await stop(tester);
      await pumpTexts(tester, size: const Size(320, 640));
      expect(tester.getSize(key('text-thread:$pat')).height, wide);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  });
}
