// Motion for the rest of the app (docs/motion.md):
//
// - a screen comes out of what was touched to open it, and goes back into it;
// - what a tap opens in a list unfolds under its line, and its arrow turns;
// - a dish's count gives a small jump as the dish lands on the check;
// - a device set to reduce motion gets none of it.
//
// Each move is asked for by a tap or a key, and nothing around it moves that the tap did not ask to move
// (docs/nothing-shifts.md, "Motion").
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/landed.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/screens/opened_from.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/row_card.dart';
import 'package:pos_app/screens/tap_focus.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'how_much_fits_test.dart' show category, menuOf, phone, table;
import 'hub.dart' hide table;
import 'one_look_test.dart' show filesWith;
import 'sales_by_server_test.dart' show pumpServed;

/// A list of rows, each opening a screen of its own, around which the app's listeners sit as in `main.dart`.
class _Rows extends StatefulWidget {
  const _Rows({this.reduce = false});

  final bool reduce;

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  var rows = ['Table 4', 'Table 7', 'Chen, to go', 'Bar 2'];

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: widget.reduce),
        child: OpenedFrom(child: TapTakesFocus(child: child!)),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Checks'),
            actions: [
              IconButton(
                key: const ValueKey('reports'),
                icon: const Icon(Icons.bar_chart),
                onPressed: () =>
                    Navigator.of(context).push(PosPageRoute<void>(builder: (_) => const _Opened('Reports'))),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final row in rows)
                Card(
                  key: ValueKey('row:$row'),
                  child: ListTile(
                    title: Text(row),
                    onTap: () => Navigator.of(context).push(
                      PosPageRoute<void>(
                        builder: (_) => _Opened(row, onPaid: () => setState(() => rows = [...rows]..remove(row))),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Opened extends StatelessWidget {
  const _Opened(this.name, {this.onPaid});

  final String name;
  final VoidCallback? onPaid;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('opened'),
      appBar: AppBar(title: Text('The check of $name')),
      body: Column(
        children: [
          TextButton(onPressed: onPaid, child: const Text('Paid')),
          TextButton(
            onPressed: () => Navigator.of(context).push(PosPageRoute<void>(builder: (_) => const _Opened('the split'))),
            child: const Text('Split'),
          ),
        ],
      ),
    );
  }
}

/// The edges the opened screen is drawn within just now: all of the app once it is in.
Rect edges(WidgetTester tester) {
  final clip = find.ancestor(of: find.byKey(const ValueKey('opened')), matching: find.byType(ClipRRect));
  return clip.evaluate().isEmpty
      ? tester.getRect(find.byKey(const ValueKey('opened')).last)
      : tester.getRect(clip.first);
}

bool grows(WidgetTester tester) => find
    .ancestor(of: find.byKey(const ValueKey('opened')).last, matching: find.byType(ClipRRect))
    .evaluate()
    .isNotEmpty;

bool slides(WidgetTester tester) => find
    .ancestor(of: find.byKey(const ValueKey('opened')).last, matching: find.byType(SlideTransition))
    .evaluate()
    .isNotEmpty;

Rect row(WidgetTester tester, String name) =>
    tester.getRect(find.descendant(of: find.byKey(ValueKey('row:$name')), matching: find.byType(InkWell)));

/// The first frame the screen just pushed is seen in. (The frame before it the app lays the screen out
/// where nobody sees it, as it does for every screen it pushes.)
Future<void> firstFrame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 1));
}

bool near(Rect a, Rect b, [double by = 3]) =>
    (a.left - b.left).abs() <= by &&
    (a.top - b.top).abs() <= by &&
    (a.right - b.right).abs() <= by &&
    (a.bottom - b.bottom).abs() <= by;

bool within(Rect inner, Rect outer) =>
    inner.left >= outer.left - 0.5 &&
    inner.top >= outer.top - 0.5 &&
    inner.right <= outer.right + 0.5 &&
    inner.bottom <= outer.bottom + 0.5;

void main() {
  const all = Rect.fromLTWH(0, 0, 800, 600);

  group('a screen comes out of what was touched to open it', () {
    testWidgets('its edges start at the row and end at the screen, and the list under it does not move', (
      tester,
    ) async {
      await tester.pumpWidget(const _Rows());
      final from = row(tester, 'Table 7');
      final other = row(tester, 'Bar 2');
      await tester.tap(find.text('Table 7'));
      await firstFrame(tester);
      expect(grows(tester), isTrue);
      expect(slides(tester), isFalse);
      expect(near(edges(tester), from), isTrue, reason: 'in its first frame it is where the row is');
      var last = from;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final now = edges(tester);
        expect(within(last, now), isTrue, reason: 'its edges only go outwards: $last then $now');
        expect(within(now, all), isTrue);
        expect(row(tester, 'Bar 2'), other, reason: 'the list under it stays');
        last = now;
      }
      expect(last.height, greaterThan(from.height * 2), reason: 'well on its way after a quarter of a second');
      await tester.pumpAndSettle();
      expect(edges(tester), all);
      expect(tester.getRect(find.byKey(const ValueKey('opened'))), all);
      expect(find.text('The check of Table 7'), findsOneWidget);
    });

    testWidgets('it is drawn smaller, not laid out again: its own size is the screen\'s from the first frame', (
      tester,
    ) async {
      await tester.pumpWidget(const _Rows());
      await tester.tap(find.text('Table 4'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getSize(find.byKey(const ValueKey('opened'))), all.size);
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: find.byKey(const ValueKey('opened')), matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1), reason: 'fading in on its way');
      await tester.pumpAndSettle();
    });

    testWidgets('going back it goes into the row again', (tester) async {
      await tester.pumpWidget(const _Rows());
      final from = row(tester, 'Chen, to go');
      await tester.tap(find.text('Chen, to go'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pump();
      var last = edges(tester);
      for (var i = 0; i < 7; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final now = edges(tester);
        expect(within(now, last), isTrue, reason: 'its edges only come inwards: $last then $now');
        expect(within(from, now), isTrue, reason: 'towards the row, which stays inside them');
        last = now;
      }
      expect(last.height, lessThan(all.height / 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('opened')), findsNothing);
      expect(row(tester, 'Chen, to go'), from);
    });

    testWidgets('a small button is a place to come out of as well', (tester) async {
      await tester.pumpWidget(const _Rows());
      final button = tester.getRect(find.byKey(const ValueKey('reports')));
      await tester.tap(find.byKey(const ValueKey('reports')));
      await firstFrame(tester);
      expect(grows(tester), isTrue);
      expect(within(edges(tester), button.inflate(3)), isTrue);
      await tester.pumpAndSettle();
      expect(edges(tester), all);
    });

    testWidgets('where the row is gone by the time the screen leaves, it sinks and fades as before', (tester) async {
      await tester.pumpWidget(const _Rows());
      await tester.tap(find.text('Table 7'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paid'));
      await tester.pump();
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(grows(tester), isFalse, reason: 'there is no row of Table 7 to go back into');
      expect(slides(tester), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Table 7'), findsNothing);
      expect(find.text('Table 4'), findsOneWidget);
    });

    testWidgets('a second screen opened from the first comes out of its own button, not out of the row', (
      tester,
    ) async {
      await tester.pumpWidget(const _Rows());
      await tester.tap(find.text('Table 4'));
      await tester.pumpAndSettle();
      final split = tester.getRect(find.widgetWithText(TextButton, 'Split'));
      await tester.tap(find.text('Split'));
      await firstFrame(tester);
      final clip = find.ancestor(of: find.text('The check of the split'), matching: find.byType(ClipRRect));
      expect(within(tester.getRect(clip.first), split.inflate(3)), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('with the keyboard it comes out of the row that had the focus when Enter went down', (tester) async {
      await tester.pumpWidget(const _Rows());
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus!.context!.findRenderObject()! as RenderBox;
      final from = focused.localToGlobal(Offset.zero) & focused.size;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await firstFrame(tester);
      expect(find.byKey(const ValueKey('opened')), findsOneWidget);
      expect(grows(tester), isTrue);
      expect(near(edges(tester), from), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('a screen nothing was touched for rises a little and fades in, as before', (tester) async {
      await tester.pumpWidget(const _Rows());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(PosPageRoute<void>(builder: (_) => const _Opened('nobody')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(grows(tester), isFalse);
      expect(slides(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('a touch on nothing forgets the row touched before it', (tester) async {
      await tester.pumpWidget(const _Rows());
      // a finger goes down on a row and moves off: nothing opens
      final gesture = await tester.startGesture(tester.getCenter(find.text('Table 7')));
      await gesture.moveBy(const Offset(300, 0));
      await gesture.up();
      await tester.pump();
      await tester.tapAt(const Offset(400, 560)); // the page under the list
      await tester.pump();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(PosPageRoute<void>(builder: (_) => const _Opened('nobody')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(grows(tester), isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('a screen the app opens by itself a while after a touch does not come out of what was touched', (
      tester,
    ) async {
      // (an order for a call picked up on the desk phone, minutes after the last tap)
      var now = DateTime(2026, 12, 4, 18);
      OpenedFrom.clock = () => now;
      addTearDown(() => OpenedFrom.clock = DateTime.now);
      await tester.pumpWidget(const _Rows());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      // a touch that opens nothing: a finger down on a row, and off again
      final gesture = await tester.startGesture(tester.getCenter(find.text('Table 4')));
      await gesture.cancel();
      await tester.pump();
      now = now.add(OpenedFrom.lasts);
      navigator.push(PosPageRoute<void>(builder: (_) => const _Opened('the caller')));
      await firstFrame(tester);
      await tester.pump(const Duration(milliseconds: 60));
      expect(grows(tester), isFalse, reason: 'the touch is too long ago to be why it opened');
      expect(slides(tester), isTrue);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // the same touch, and the screen within the time a hub may take to answer: out of the row
      final again = await tester.startGesture(tester.getCenter(find.text('Table 4')));
      await again.cancel();
      await tester.pump();
      now = now.add(OpenedFrom.lasts - const Duration(milliseconds: 1));
      navigator.push(PosPageRoute<void>(builder: (_) => const _Opened('Table 4')));
      await firstFrame(tester);
      expect(grows(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('on a device set to reduce motion the screen is there at once', (tester) async {
      await tester.pumpWidget(const _Rows(reduce: true));
      await tester.tap(find.text('Table 7'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(grows(tester), isFalse);
      expect(slides(tester), isFalse);
      expect(tester.getRect(find.byKey(const ValueKey('opened'))), all);
      await tester.pumpAndSettle();
    });
  });

  group('the app itself', () {
    test('has the listener around every screen, and pushes no screen another way', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('OpenedFrom('), reason: 'without it no screen knows what it was opened from');
      expect(
        main.indexOf('OpenedFrom('),
        lessThan(main.indexOf('PhoneBar(')),
        reason: 'around the call banner too: an order for a caller comes out of its button',
      );
    });

    testWidgets('a check comes out of its own row in the list of checks, and goes back into it', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = phone;
      t.hub.orders.addAll([for (var n = 1; n <= 4; n++) table(n)]);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => OpenedFrom(child: TapTakesFocus(child: child!)),
          home: OrdersScreen(
            api: t.api,
            outbox: t.outbox,
            settings: t.settings,
            session: t.session,
            camera: NoCamera(),
            photos: t.photos,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('List of checks'));
      await tester.pumpAndSettle();
      final third = tester.getRect(find.byType(RowCard).at(2));
      await tester.tap(find.byType(RowCard).at(2));
      await firstFrame(tester);
      final clip = find.ancestor(of: find.byType(OrderScreen), matching: find.byType(ClipRRect));
      expect(clip, findsWidgets);
      expect(near(tester.getRect(clip.first), third, 4), isTrue, reason: 'it starts where its row is');
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(OrderScreen)), phone);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final back = tester.getRect(find.ancestor(of: find.byType(OrderScreen), matching: find.byType(ClipRRect)).first);
      expect(within(third, back.inflate(1)), isTrue, reason: 'it closes in on its row: $back');
      expect(back.height, lessThan(phone.height / 2));
      await tester.pumpAndSettle();
      expect(find.byType(OrderScreen), findsNothing);
      await stop(tester);
    });
  });

  group('what a tap opens in a list unfolds under its line', () {
    Widget list({required bool open, bool reduce = false, VoidCallback? onInside, ValueChanged<int>? built}) {
      var builds = 0;
      return MaterialApp(
        theme: PosTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            children: [
              const SizedBox(key: ValueKey('line'), height: 50, child: Text('Amy')),
              Unfold(
                open: open,
                builder: (context) {
                  built?.call(++builds);
                  return Padding(
                    key: const ValueKey('more'),
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 40, child: Text('Average check')),
                        SizedBox(
                          height: 44,
                          child: TextButton(
                            key: const ValueKey('inside'),
                            onPressed: onInside,
                            child: const Text('Reprint'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(key: ValueKey('next'), height: 50, child: Text('Ben')),
            ],
          ),
        ),
      );
    }

    double top(WidgetTester tester, String name) => tester.getTopLeft(find.byKey(ValueKey(name))).dy;

    testWidgets('its edge comes down and the next line goes down with it; what is on it never moves', (tester) async {
      await tester.pumpWidget(list(open: false));
      expect(find.byKey(const ValueKey('more')), findsNothing);
      expect(top(tester, 'next'), 50);
      await tester.pumpWidget(list(open: true));
      expect(top(tester, 'next'), 50, reason: 'it starts from under its line');
      expect(tester.getRect(find.byKey(const ValueKey('more'))), const Rect.fromLTWH(0, 50, 800, 100));
      expect(tester.getSize(find.byKey(const ValueKey('more'))).width, 800, reason: 'laid out as wide as before');
      var last = 50.0;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final now = top(tester, 'next');
        expect(now, greaterThanOrEqualTo(last), reason: 'only down');
        expect(now, lessThanOrEqualTo(150), reason: 'and never further than it will stand');
        expect(top(tester, 'more'), 50);
        expect(top(tester, 'inside'), 98, reason: 'a button on it is where it will be');
        last = now;
      }
      expect(last, greaterThan(100));
      await tester.pumpAndSettle();
      expect(top(tester, 'next'), 150);
    });

    testWidgets('it goes back the way it came, takes no tap on its way, and is gone when it is folded', (tester) async {
      var taps = 0;
      var builds = 0;
      await tester.pumpWidget(list(open: true, onInside: () => taps++, built: (n) => builds = n));
      expect(top(tester, 'next'), 150, reason: 'open when it is first seen: simply there');
      await tester.tap(find.byKey(const ValueKey('inside')));
      expect(taps, 1);
      await tester.pumpWidget(list(open: false, onInside: () => taps++, built: (n) => builds = n));
      await tester.pump(const Duration(milliseconds: 60));
      expect(top(tester, 'next'), inExclusiveRange(50, 150));
      await tester.tap(find.byKey(const ValueKey('inside')), warnIfMissed: false);
      expect(taps, 1, reason: 'what is going takes no touch');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('more')), findsNothing);
      expect(top(tester, 'next'), 50);
      builds = 0;
      await tester.pumpWidget(list(open: false, built: (n) => builds = n));
      expect(builds, 0, reason: 'closed, what it holds is not even built');
    });

    testWidgets('on a device set to reduce motion it is there and gone at once', (tester) async {
      await tester.pumpWidget(list(open: false, reduce: true));
      await tester.pumpWidget(list(open: true, reduce: true));
      await tester.pump();
      expect(top(tester, 'next'), 150);
      await tester.pumpWidget(list(open: false, reduce: true));
      await tester.pump();
      expect(find.byKey(const ValueKey('more')), findsNothing);
      expect(top(tester, 'next'), 50);
    });

    testWidgets('the arrow turns as its line is tapped; one first seen open points up and stays', (tester) async {
      double turned() {
        final at = tester
            .widget<Transform>(find.descendant(of: find.byType(FoldArrow), matching: find.byType(Transform)))
            .transform;
        return math.atan2(at.entry(1, 0), at.entry(0, 0)).abs() / math.pi;
      }

      Widget arrow(bool out) => MaterialApp(
        home: Center(child: FoldArrow(out: out)),
      );
      await tester.pumpWidget(arrow(true));
      expect(turned(), closeTo(1, 0.001), reason: 'up from the start');
      await tester.pump(const Duration(milliseconds: 100));
      expect(turned(), closeTo(1, 0.001), reason: 'nobody asked it to move');
      await tester.pumpWidget(arrow(false));
      await tester.pump(const Duration(milliseconds: 80));
      expect(turned(), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(turned(), closeTo(0, 0.001));
    });

    testWidgets('the settings of whichever thing is picked fold away with the last one still on them', (tester) async {
      // (UnfoldLast: once nothing is picked there is nothing left to build them of)
      final theme = PosTheme.light(); // (one for every pump: a new theme is itself an animation)
      Widget row(String? picked) => MaterialApp(
        theme: theme,
        home: Scaffold(
          body: ListView(
            children: [
              const SizedBox(key: ValueKey('line'), height: 50, child: Text('Columns')),
              UnfoldLast(
                child: picked == null
                    ? null
                    : SizedBox(
                        key: const ValueKey('more'),
                        height: picked == 'Sent time' ? 140 : 100,
                        child: Text(picked),
                      ),
              ),
              const SizedBox(key: ValueKey('next'), height: 50, child: Text('Dishes')),
            ],
          ),
        ),
      );

      await tester.pumpWidget(row(null));
      expect(find.byKey(const ValueKey('more')), findsNothing);
      expect(top(tester, 'next'), 50);

      await tester.pumpWidget(row('Ticket #'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(top(tester, 'next'), inExclusiveRange(50, 150), reason: 'its edge comes down');
      await tester.pumpAndSettle();
      expect(top(tester, 'next'), 150);

      // another one picked while it is out: the same room with other words in it, at once
      await tester.pumpWidget(row('Sent time'));
      expect(find.text('Sent time'), findsOneWidget);
      expect(find.text('Ticket #'), findsNothing);
      expect(top(tester, 'next'), 190);
      expect(tester.binding.transientCallbackCount, 0, reason: 'nothing folds for that');

      // nothing picked: it folds away as it was
      await tester.pumpWidget(row(null));
      await tester.pump(const Duration(milliseconds: 60));
      expect(top(tester, 'next'), inExclusiveRange(50, 190));
      expect(find.text('Sent time'), findsOneWidget, reason: 'what was picked last is still on it on its way');
      await tester.pumpAndSettle();
      expect(top(tester, 'next'), 50);
      expect(find.byKey(const ValueKey('more')), findsNothing);
    });

    test('one arrow for it: no screen swaps one arrow for another to say that a row is open', () {
      expect(
        filesWith('Icons.expand_less'),
        ['lib/screens/menu/tiles.dart'],
        reason:
            'use FoldArrow (lib/screens/fold_away.dart), which turns. The tile of an open category of the menu '
            'says so with the arrow it always had.',
      );
    });

    testWidgets('a server\'s other figures: the rows under them go down with the edge, and come back up', (
      tester,
    ) async {
      await pumpServed(tester);
      Finder row(String id) => find.byKey(ValueKey('sales-server-row:$id'));
      Finder more(String id) => find.byKey(ValueKey('sales-server-more:$id'));
      final rows = find.byWidgetPredicate((w) => '${w.key}'.contains("'sales-server-row:"));
      final first = '${rows.evaluate().first.widget.key}'.split("'")[1].split(':')[1];
      final second = '${rows.evaluate().elementAt(1).widget.key}'.split("'")[1].split(':')[1];
      final closed = tester.getTopLeft(row(second)).dy;
      await tester.tap(row(first));
      await tester.pump();
      expect(more(first), findsOneWidget);
      final figures = tester.getRect(more(first));
      expect(tester.getTopLeft(row(second)).dy, closeTo(closed, 0.01), reason: 'nothing has jumped');
      var last = closed;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final now = tester.getTopLeft(row(second)).dy;
        expect(now, greaterThanOrEqualTo(last));
        expect(tester.getRect(more(first)), figures, reason: 'the figures are where they will be');
        last = now;
      }
      await tester.pumpAndSettle();
      final open = tester.getTopLeft(row(second)).dy;
      expect(open, closeTo(closed + figures.height, 0.01));
      await tester.tap(row(first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getTopLeft(row(second)).dy, inExclusiveRange(closed, open));
      await tester.pumpAndSettle();
      expect(more(first), findsNothing);
      expect(tester.getTopLeft(row(second)).dy, closeTo(closed, 0.01));
    });
  });

  group('a dish lands on the check', () {
    double scaleOf(WidgetTester tester, Finder count) => tester
        .widget<ScaleTransition>(find.ancestor(of: count, matching: find.byType(ScaleTransition)).first)
        .scale
        .value;

    Widget count(Arrival? arrival, {bool reduce = false, String id = 'a'}) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: child!,
      ),
      home: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Check'),
            Landed(
              landing: arrival,
              id: id,
              child: const Text('3', key: ValueKey('count')),
            ),
            const Text('Menu', key: ValueKey('after')),
          ],
        ),
      ),
    );
    final it = find.byKey(const ValueKey('count'));

    testWidgets('its count gives one small jump for the tap, and takes no room doing it', (tester) async {
      await tester.pumpWidget(count(null));
      final after = tester.getRect(find.byKey(const ValueKey('after')));
      expect(scaleOf(tester, it), 1);
      final tap = Arrival();
      await tester.pumpWidget(count(tap));
      var most = 1.0;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        most = math.max(most, scaleOf(tester, it));
        expect(tester.getRect(find.byKey(const ValueKey('after'))), after, reason: 'nothing beside it moves');
      }
      expect(most, inExclusiveRange(1.2, 1.4));
      await tester.pumpAndSettle();
      expect(scaleOf(tester, it), 1);
      // the same tap, shown again: it has had its jump
      await tester.pumpWidget(count(null));
      await tester.pumpWidget(count(tap));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester, it), 1);
    });

    testWidgets('a count first shown long after the tap stands still', (tester) async {
      final tap = Arrival();
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(count(tap));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester, it), 1);
    });

    testWidgets('on a screen that stood still for a while the tap is as fresh as on any other', (tester) async {
      // A screen nothing moves on draws no frames, so the last frame may be minutes old when the tap comes,
      // and a quick tap is over before the next one is drawn. The tap's time is that next frame.
      await tester.pumpWidget(count(null));
      await tester.binding.delayed(const Duration(seconds: 40)); // (time goes by and nothing is drawn)
      final tap = Arrival();
      await tester.pumpWidget(count(tap));
      var most = 1.0;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        most = math.max(most, scaleOf(tester, it));
      }
      expect(most, inExclusiveRange(1.2, 1.4));
      await tester.pumpAndSettle();
      // and it is still a tap of a moment ago two seconds on, whoever asks then
      await tester.binding.delayed(const Duration(seconds: 2));
      await tester.pumpWidget(count(tap, id: 'b'));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester, it), 1);
    });

    testWidgets('a tap nobody answered in its first frame is old a second after that frame', (tester) async {
      await tester.pumpWidget(count(null));
      await tester.binding.delayed(const Duration(seconds: 40));
      final tap = Arrival();
      await tester.pump(); // the frame that shows what the tap did, with no count that asks
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpWidget(count(tap));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester, it), 1);
    });

    testWidgets('on a device set to reduce motion it stands still', (tester) async {
      await tester.pumpWidget(count(null, reduce: true));
      await tester.pumpWidget(count(Arrival(), reduce: true));
      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleOf(tester, it), 1);
    });

    Future<void> pumpMenu(WidgetTester tester, {required int Function(MenuEntry) qtyOf}) async {
      tester.view
        ..physicalSize = const Size(800, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final menu = menuOf([category('c1', 'Soup', dishes: 3), category('c2', 'Rice', dishes: 2)]);
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        client: MockClient(
          (request) async =>
              http.Response.bytes(utf8.encode(jsonEncode(request.url.path == '/menu' ? menu : {'revision': 0})), 200),
        ),
      );
      late StateSetter again;
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                again = setState;
                return MenuPanel(api: api, onChosen: (_) => again(() {}), qtyOf: qtyOf);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s:c1')));
      await tester.pumpAndSettle();
      _again = again;
    }

    testWidgets('on the menu the count on the tile of the dish rung jumps, and no other', (tester) async {
      final rung = <String, int>{'ec1-1': 2};
      await pumpMenu(tester, qtyOf: (entry) => rung[entry.entryId] ?? 0);
      final other = find.byKey(const ValueKey('entry-qty:ec1-1:Ic1-1'));
      expect(scaleOf(tester, other), 1);
      rung['ec1-0'] = 1;
      await tester.tap(find.byKey(const ValueKey('e:ec1-0:Ic1-0')));
      await tester.pump();
      final mine = find.byKey(const ValueKey('entry-qty:ec1-0:Ic1-0'));
      expect(mine, findsOneWidget);
      var most = 1.0;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        most = math.max(most, scaleOf(tester, mine));
        expect(scaleOf(tester, other), 1, reason: 'the dish beside it was not rung');
      }
      expect(most, greaterThan(1.2));
      await tester.pumpAndSettle();
      expect(scaleOf(tester, mine), 1);
    });

    testWidgets('a count that goes up with no tap here (another terminal rang it) stands still', (tester) async {
      final rung = <String, int>{'ec1-1': 2};
      await pumpMenu(tester, qtyOf: (entry) => rung[entry.entryId] ?? 0);
      final other = find.byKey(const ValueKey('entry-qty:ec1-1:Ic1-1'));
      rung['ec1-1'] = 3;
      rung['ec1-2'] = 1;
      _again!(() {});
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(scaleOf(tester, other), 1);
        expect(scaleOf(tester, find.byKey(const ValueKey('entry-qty:ec1-2:Ic1-2'))), 1);
      }
      expect(find.text('3×'), findsOneWidget);
    });
  });

  group('on a phone, where the check is on another tab', () {
    testWidgets('the count on the Check tab jumps once for a dish rung on the Menu tab', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = phone;
      t.hub.orders.add(table(1));
      await pumpOrdersOn(tester, t, theme: PosTheme.light());
      await tester.tap(find.byType(RowCard).first);
      await tester.pumpAndSettle();
      expect(find.text('Menu'), findsOneWidget, reason: 'two tabs on a phone');
      expect(find.byKey(const ValueKey('check-tab-count')), findsNothing, reason: 'nothing is rung yet');
      await tester.tap(find.byKey(const ValueKey('s:dinner/apps')));
      await tester.pumpAndSettle();
      final count = find.byKey(const ValueKey('check-tab-count'));
      double scale() => tester
          .widget<ScaleTransition>(find.ancestor(of: count, matching: find.byType(ScaleTransition)).first)
          .scale
          .value;
      final menuTab = tester.getRect(find.text('Menu'));

      await tester.tap(find.byKey(const ValueKey('e:dinner:1:EGGROLL')));
      await tester.pump();
      var most = 1.0;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (count.evaluate().isNotEmpty) most = math.max(most, scale());
        expect(tester.getRect(find.text('Menu')), menuTab, reason: 'the tabs stay where they are');
      }
      expect(count, findsOneWidget);
      expect(most, greaterThan(1.2), reason: 'it says where the dish went');
      await tester.pumpAndSettle();
      expect(scale(), 1);
      expect(tester.widget<Text>(find.descendant(of: count, matching: find.bySubtype<Text>())).data, '1');

      // one more of it: the count is there already, and jumps again for the new tap
      await tester.tap(find.byKey(const ValueKey('e:dinner:1:EGGROLL')));
      await tester.pump();
      most = 1.0;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        most = math.max(most, scale());
      }
      expect(most, greaterThan(1.2));
      await tester.pumpAndSettle();
      expect(scale(), 1);
      await stop(tester);
    });
  });

  group('what is pressed', () {
    testWidgets('gives under the finger; on a device set to reduce motion it keeps its size', (tester) async {
      Widget pressed({required bool reduce}) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: child!,
        ),
        home: Center(
          child: PressableScale(
            child: FilledButton(onPressed: () {}, child: const Text('Send')),
          ),
        ),
      );
      double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
      await tester.pumpWidget(pressed(reduce: false));
      var finger = await tester.startGesture(tester.getCenter(find.text('Send')));
      await tester.pump();
      expect(scale(), lessThan(1));
      await finger.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(pressed(reduce: true));
      finger = await tester.startGesture(tester.getCenter(find.text('Send')));
      await tester.pump();
      expect(scale(), 1);
      await finger.up();
      await tester.pumpAndSettle();
    });
  });
}

StateSetter? _again;
