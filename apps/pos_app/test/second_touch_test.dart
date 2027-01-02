import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/fold_away.dart';
import 'package:pos_app/screens/second_touch.dart';
import 'package:pos_app/screens/tap_focus.dart';

/// A moment, drawn as a screen draws it: a picture every 10 ms.
Future<void> wait(WidgetTester tester, int ms) async {
  for (var gone = 0; gone < ms; gone += 10) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// The second tap of a double tap (docs/a-second-tap.md): it is for what the first one landed on, and never for
/// something that has only just come up under the finger. On the screens of the restaurant:
/// `second_touch_screens_test.dart`.
void main() {
  /// The app as `main.dart` puts it together, around [home].
  Future<void> app(WidgetTester tester, Widget home, {Widget Function(BuildContext, Widget)? over}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    final opened = NewBoxes();
    await tester.pumpWidget(
      SecondTouch(
        opened: opened,
        child: MaterialApp(
          navigatorObservers: [opened],
          builder: over == null ? null : (context, child) => over(context, child!),
          home: Scaffold(body: home),
        ),
      ),
    );
  }

  Widget button(String name, VoidCallback onTap, {Rect at = const Rect.fromLTWH(300, 250, 200, 60)}) =>
      Positioned.fromRect(
        rect: at,
        child: FilledButton(key: ValueKey(name), onPressed: onTap, child: Text(name)),
      );

  /// A button in the middle of the screen that opens a small box; the box does not lie over the button.
  Widget opens({Duration after = Duration.zero, List<Widget> inTheBox = const []}) => Builder(
    builder: (context) => Stack(
      children: [
        button('open', at: const Rect.fromLTWH(20, 20, 200, 60), () async {
          if (after != Duration.zero) await Future<void>.delayed(after);
          if (!context.mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(
              title: const Text('A box'),
              content: Column(mainAxisSize: MainAxisSize.min, children: inTheBox),
            ),
          );
        }),
      ],
    ),
  );

  const onOpen = Offset(120, 50);

  group('a box', () {
    testWidgets('opened by a double tap stays: the second tap, which lands beside it, does not shut it', (
      tester,
    ) async {
      await app(tester, opens());
      await tester.tapAt(onOpen);
      await wait(tester, 120);
      await tester.tapAt(onOpen);
      await wait(tester, 600);
      expect(find.text('A box'), findsOneWidget);
      // and a tap beside it shuts it as ever, once it has been there for a moment
      await tester.tapAt(onOpen);
      await wait(tester, 400);
      expect(find.text('A box'), findsNothing);
    });

    testWidgets('that came up a second after the tap is not shut by the one who tapped again just then', (
      tester,
    ) async {
      await app(tester, opens(after: const Duration(seconds: 1)));
      await tester.tapAt(onOpen);
      await wait(tester, 1050);
      expect(find.text('A box'), findsOneWidget);
      await tester.tapAt(onOpen);
      await wait(tester, 600);
      expect(find.text('A box'), findsOneWidget);
    });

    testWidgets('is not shut by a tap that was on its way to something else when it came up', (tester) async {
      await app(tester, opens());
      await tester.tapAt(onOpen);
      await wait(tester, 150);
      await tester.tapAt(const Offset(700, 500));
      await wait(tester, 600);
      expect(find.text('A box'), findsOneWidget);
    });

    testWidgets('takes a tap on a button of its own at once, as long as the finger went there', (tester) async {
      var pressed = 0;
      await app(
        tester,
        opens(
          inTheBox: [TextButton(onPressed: () => pressed++, child: const Text('Yes'))],
        ),
      );
      await tester.tapAt(onOpen);
      await wait(tester, 100);
      await tester.tap(find.text('Yes'));
      await wait(tester, 100);
      expect(pressed, 1);
    });

    testWidgets('that a tap shut does not hand its second tap to what lies underneath', (tester) async {
      var pressed = 0;
      await app(
        tester,
        Builder(
          builder: (context) => Stack(
            children: [
              button('open', at: const Rect.fromLTWH(20, 20, 200, 60), () {
                showDialog<void>(
                  context: context,
                  builder: (box) => Center(
                    child: FilledButton(onPressed: () => Navigator.pop(box), child: const Text('Close')),
                  ),
                );
              }),
              button('a dish', () => pressed++, at: const Rect.fromLTWH(200, 200, 400, 200)),
            ],
          ),
        ),
      );
      await tester.tapAt(onOpen);
      await wait(tester, 500);
      final close = tester.getCenter(find.text('Close'));
      await tester.tapAt(close);
      await wait(tester, 120);
      await tester.tapAt(close);
      await wait(tester, 500);
      expect(find.text('Close'), findsNothing);
      expect(pressed, 0);
      await tester.tapAt(close);
      expect(pressed, 1, reason: 'half a second later it is a tap like any other');
    });

    testWidgets('leaves what stands over every screen its taps: a call is taken while a box comes up', (tester) async {
      var answered = 0;
      await app(
        tester,
        opens(),
        over: (context, child) => Stack(
          textDirection: TextDirection.ltr,
          children: [
            child,
            Positioned(
              right: 0,
              bottom: 0,
              width: 200,
              height: 60,
              child: Material(
                child: TextButton(onPressed: () => answered++, child: const Text('Answer')),
              ),
            ),
          ],
        ),
      );
      await tester.tapAt(onOpen);
      await wait(tester, 100);
      await tester.tap(find.text('Answer'));
      expect(answered, 1);
    });
  });

  testWidgets('a double tap on the arrow of a menu opens the menu and chooses nothing from it', (tester) async {
    final chosen = <String>[];
    await app(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: PopupMenuButton<String>(
          onSelected: chosen.add,
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'fire', child: Text('Fire')),
            const PopupMenuItem(value: 'all', child: Text('Fire all')),
          ],
          child: const SizedBox(width: 80, height: 60, child: Text('More')),
        ),
      ),
    );
    await tester.tapAt(const Offset(40, 30));
    await wait(tester, 200);
    expect(
      tester.getRect(find.byWidgetPredicate((w) => w is PopupMenuItem<String>).first).contains(const Offset(40, 30)),
      true,
    );
    await tester.tapAt(const Offset(40, 30));
    await wait(tester, 400);
    expect(chosen, isEmpty);
    expect(find.text('Fire'), findsOneWidget);
  });

  group('within one screen', () {
    /// Tickets one under the other, each with its Done: the next one moves up under the finger.
    Widget tickets(List<String> done) {
      final left = ['one', 'two', 'three', 'four'];
      return StatefulBuilder(
        builder: (context, setState) => Column(
          children: [
            for (final ticket in left)
              SizedBox(
                key: ValueKey(ticket),
                width: 300,
                height: 80,
                child: FilledButton(
                  onPressed: () => setState(() {
                    done.add(ticket);
                    left.remove(ticket);
                  }),
                  child: Text('Done with $ticket'),
                ),
              ),
          ],
        ),
      );
    }

    testWidgets('a double tap on Done takes one ticket, not the next one too', (tester) async {
      final done = <String>[];
      await app(tester, tickets(done));
      final at = tester.getCenter(find.text('Done with one'));
      await tester.tapAt(at);
      await wait(tester, 120);
      await tester.tapAt(at + const Offset(12, -9));
      await wait(tester, 100);
      expect(done, ['one']);
    });

    testWidgets('whoever sees the next ticket and taps there again is heard', (tester) async {
      final done = <String>[];
      await app(tester, tickets(done));
      final at = tester.getCenter(find.text('Done with one'));
      for (var n = 0; n < 3; n++) {
        await tester.tapAt(at);
        await wait(tester, 350);
      }
      expect(done, ['one', 'two', 'three']);
    });

    testWidgets('a tap that was not taken does not begin the wait again', (tester) async {
      final done = <String>[];
      await app(tester, tickets(done));
      final at = tester.getCenter(find.text('Done with one'));
      for (var n = 0; n < 5; n++) {
        await tester.tapAt(at);
        await wait(tester, 160);
      }
      // taps at 0, 160, 320, 480 and 640 ms: the first, the third and the fifth count
      expect(done, ['one', 'two', 'three']);
    });

    testWidgets('the same button takes both taps: two of a dish, a number typed twice', (tester) async {
      var dishes = 0;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Stack(
            children: [
              button(at: const Rect.fromLTWH(100, 100, 200, 100), 'dish', () => setState(() => dishes++)),
              if (dishes > 0) Positioned(left: 180, top: 130, child: IgnorePointer(child: Text('$dishes ×'))),
            ],
          ),
        ),
      );
      for (var n = 0; n < 4; n++) {
        await tester.tapAt(const Offset(200, 150));
        await wait(tester, 90);
      }
      expect(dishes, 4);
    });

    testWidgets('two keys side by side take a tap each, however near the border the finger is', (tester) async {
      final typed = <int>[];
      await app(
        tester,
        Row(
          children: [
            for (final key in [1, 2])
              SizedBox(
                width: 90,
                height: 52,
                child: TextButton(onPressed: () => typed.add(key), child: Text('$key')),
              ),
          ],
        ),
      );
      final top = tester.getRect(find.widgetWithText(TextButton, '1')).center.dy;
      await tester.tapAt(Offset(86, top));
      await wait(tester, 60);
      await tester.tapAt(Offset(95, top));
      expect(typed, [1, 2]);
    });

    testWidgets('what came up under the finger takes a tap from elsewhere at once', (tester) async {
      final done = <String>[];
      await app(tester, tickets(done));
      await tester.tapAt(tester.getCenter(find.text('Done with one')));
      await wait(tester, 100);
      await tester.tapAt(tester.getCenter(find.text('Done with three')));
      expect(done, ['one', 'three']);
    });

    testWidgets('what a tap brings may take a while; what comes up after that is no answer to it', (tester) async {
      final heard = <String>[];
      var there = 'one';
      late StateSetter redraw;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            redraw = setState;
            return Stack(children: [button(there, () => heard.add(there))]);
          },
        ),
      );
      const at = Offset(400, 280);
      Future<void> comes(String name, {required int after}) async {
        await wait(tester, after);
        redraw(() => there = name);
        await tester.pump();
        await tester.tapAt(at);
      }

      await tester.tapAt(at);
      await comes('two', after: 2800);
      expect(heard, ['one'], reason: 'a hub may need that long');
      await wait(tester, 400);
      await tester.tapAt(at);
      await comes('three', after: 3200);
      expect(heard, ['one', 'two', 'three']);
    });
  });

  group('what is on or off, open or shut', () {
    testWidgets('a switch tapped twice in a row is turned once, and a moment later back', (tester) async {
      var on = false;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => ListView(
            children: [
              SwitchListTile(title: const Text('Ask'), value: on, onChanged: (now) => setState(() => on = now)),
            ],
          ),
        ),
      );
      for (final at in [tester.getCenter(find.text('Ask')), tester.getCenter(find.byType(Switch))]) {
        on = false;
        await tester.tapAt(at);
        await wait(tester, 120);
        await tester.tapAt(at);
        await wait(tester, 400);
        expect(on, true);
        await tester.tapAt(at);
        await wait(tester, 400);
        expect(on, false);
      }
    });

    testWidgets('takes the keyboard with it when it is tapped, as everything does', (tester) async {
      final open = FocusNode(debugLabel: 'the row'), box = FocusNode(debugLabel: 'the box');
      addTearDown(open.dispose);
      addTearDown(box.dispose);
      await app(
        tester,
        ListView(
          children: [
            TextField(focusNode: box),
            Semantics(
              expanded: false,
              child: ListTile(focusNode: open, title: const Text('Closed checks'), onTap: () {}),
            ),
          ],
        ),
        over: (context, child) => TapTakesFocus(child: child),
      );
      await tester.tap(find.byType(TextField));
      await wait(tester, 400);
      expect(box.hasPrimaryFocus, isTrue);
      await tester.tap(find.text('Closed checks'));
      await wait(tester, 400);
      expect(open.hasPrimaryFocus, isTrue, reason: 'and a phone puts its keyboard down');
    });

    testWidgets('a row that opens under a double tap stays open', (tester) async {
      var open = false;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => ListView(
            children: [
              InkWell(
                onTap: () => setState(() => open = !open),
                child: Row(
                  children: [
                    const Text('Noodles'),
                    FoldArrow(out: open),
                  ],
                ),
              ),
              if (open) const Text('Beef Lo Mein'),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Noodles'));
      await wait(tester, 120);
      await tester.tap(find.text('Noodles'));
      await wait(tester, 400);
      expect(find.text('Beef Lo Mein'), findsOneWidget);
      await tester.tap(find.text('Noodles'));
      await wait(tester, 100);
      expect(find.text('Beef Lo Mein'), findsNothing);
    });

    testWidgets('a button beside a switch is no switch: it takes both taps', (tester) async {
      var more = 0;
      await app(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 60,
            child: Row(
              children: [
                IconButton(onPressed: () => more++, icon: const Icon(Icons.add)),
                Switch(value: true, onChanged: (_) {}),
              ],
            ),
          ),
        ),
      );
      final plus = tester.getCenter(find.byIcon(Icons.add));
      await tester.tapAt(plus);
      await wait(tester, 100);
      await tester.tapAt(plus);
      expect(more, 2);
    });

    testWidgets('nor is a button that lies on a row that opens', (tester) async {
      var more = 0;
      await app(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: Semantics(
              expanded: false,
              child: InkWell(
                onTap: () {},
                child: Row(
                  children: [
                    const Text('Noodles'),
                    IconButton(onPressed: () => more++, icon: const Icon(Icons.add)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final plus = tester.getCenter(find.byIcon(Icons.add));
      await tester.tapAt(plus);
      await wait(tester, 100);
      await tester.tapAt(plus);
      expect(more, 2);
    });

    testWidgets('two of them side by side take a tap each, one right after the other', (tester) async {
      final on = <String>{};
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Row(
            children: [
              for (final what in ['Milk', 'Eggs'])
                Checkbox(
                  key: ValueKey(what),
                  value: on.contains(what),
                  onChanged: (_) => setState(() => on.remove(what) || on.add(what)),
                ),
            ],
          ),
        ),
      );
      final milk = tester.getRect(find.byKey(const ValueKey('Milk')));
      await tester.tapAt(milk.centerRight - const Offset(10, 0));
      await wait(tester, 100);
      await tester.tapAt(milk.centerRight + const Offset(10, 0));
      await wait(tester, 100);
      expect(on, {'Milk', 'Eggs'});
    });

    testWidgets('nor is what such a button stands in: the button says it for itself', (tester) async {
      var more = 0;
      await app(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: InkWell(
              onTap: () => more++,
              child: Row(
                children: [
                  const Text('Egg roll'),
                  IconButton(onPressed: () {}, icon: const FoldArrow(out: false)),
                ],
              ),
            ),
          ),
        ),
      );
      final dish = tester.getCenter(find.text('Egg roll'));
      await tester.tapAt(dish);
      await wait(tester, 100);
      await tester.tapAt(dish);
      expect(more, 2);
    });

    testWidgets('what a double tap picks stays picked, and what it puts back stays put back', (tester) async {
      var picked = false;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: Alignment.topLeft,
            child: FilterChip(
              label: const Text('Monday'),
              selected: picked,
              onSelected: (on) => setState(() => picked = on),
            ),
          ),
        ),
      );
      for (final now in [true, false]) {
        await tester.tap(find.text('Monday'));
        await wait(tester, 120);
        await tester.tap(find.text('Monday'));
        await wait(tester, 400);
        expect(picked, now);
      }
    });

    // (a tooltip listens for a finger that stays, inside the button and a hair's breadth smaller than that: until
    // 1 January 2027 it was taken for the button itself, which said nothing of being picked)
    testWidgets('so does one that says what it is for under a finger that stays', (tester) async {
      final on = <String>{};
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            void turn(String what) => setState(() => on.remove(what) || on.add(what));
            return Column(
              children: [
                FilterChip(
                  label: const Text('Mine'),
                  tooltip: 'Pick out my tables',
                  selected: on.contains('Mine'),
                  onSelected: (_) => turn('Mine'),
                ),
                ListTile(
                  title: const Text('Ask at every bill'),
                  trailing: Tooltip(
                    message: 'Whether a bill asks',
                    child: Switch(value: on.contains('Ask at every bill'), onChanged: (_) => turn('Ask at every bill')),
                  ),
                  onTap: () => turn('Ask at every bill'),
                ),
                Semantics(
                  expanded: on.contains('Changed'),
                  child: InkWell(
                    onTap: () => turn('Changed'),
                    child: const Row(
                      children: [
                        Text('Egg roll'),
                        Tooltip(message: 'Changed, not saved yet', child: Text('Changed')),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
      for (final what in ['Mine', 'Ask at every bill', 'Changed']) {
        for (final now in [true, false]) {
          await tester.tap(find.text(what));
          await wait(tester, 120);
          await tester.tap(find.text(what));
          await wait(tester, 400);
          expect(on.contains(what), now, reason: what);
        }
      }
    });

    testWidgets('what could be picked and was not by the first tap takes the second one too', (tester) async {
      var more = 0;
      await app(
        tester,
        ListView(
          children: [ListTile(title: const Text('Egg roll'), onTap: () => more++)],
        ),
      );
      await tester.tap(find.text('Egg roll'));
      await wait(tester, 100);
      await tester.tap(find.text('Egg roll'));
      expect(more, 2, reason: 'Flutter says of every row of a list that it is not picked');
    });

    testWidgets('a button that stops saying what it is for as it is tapped is the same one', (tester) async {
      var more = 0;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: Alignment.topLeft,
            child: ActionChip(
              label: const Text('One more'),
              tooltip: more == 0 ? 'The first one' : null,
              onPressed: () => setState(() => more++),
            ),
          ),
        ),
      );
      await tester.tap(find.text('One more'));
      await wait(tester, 100);
      await tester.tap(find.text('One more'));
      expect(more, 2);
    });

    testWidgets('a button that becomes another one is pressed once', (tester) async {
      var held = false;
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: Alignment.topLeft,
            child: Turns(
              child: TextButton(onPressed: () => setState(() => held = !held), child: Text(held ? 'Resume' : 'Hold')),
            ),
          ),
        ),
      );
      final at = tester.getCenter(find.text('Hold'));
      await tester.tapAt(at);
      await wait(tester, 120);
      await tester.tapAt(at);
      await wait(tester, 400);
      expect(held, true);
      await tester.tapAt(at);
      await wait(tester, 100);
      expect(held, false);
    });

    testWidgets('a row that only holds such a button takes both taps', (tester) async {
      var more = 0;
      await app(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: InkWell(
            onTap: () => more++,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('One more'),
                Turns(
                  child: IconButton(onPressed: () {}, icon: const Icon(Icons.pause)),
                ),
              ],
            ),
          ),
        ),
      );
      final at = tester.getCenter(find.text('One more'));
      await tester.tapAt(at);
      await wait(tester, 120);
      await tester.tapAt(at);
      await wait(tester, 400);
      expect(more, 2);
    });

    testWidgets('the mouse that clicked it still lights it', (tester) async {
      var on = false;
      final lit = <String>[];
      await app(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: MouseRegion(
                onEnter: (_) => lit.add('in'),
                onHover: (_) => lit.add('over'),
                onExit: (_) => lit.add('out'),
                child: SwitchListTile(
                  title: const Text('Ask'),
                  value: on,
                  onChanged: (now) => setState(() => on = now),
                ),
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(700, 500));
      await mouse.moveTo(tester.getCenter(find.text('Ask')));
      await wait(tester, 50);
      await mouse.down(tester.getCenter(find.text('Ask')));
      await mouse.up();
      await wait(tester, 50);
      await mouse.moveBy(const Offset(2, 0));
      await wait(tester, 50);
      expect(on, true);
      expect(lit, ['in', 'over', 'over'], reason: 'each move is heard once');
    });
  });

  group('what moves because somebody scrolls is no surprise', () {
    late List<int> tapped;
    late ScrollController scroll;
    Widget list() {
      tapped = [];
      scroll = ScrollController();
      addTearDown(scroll.dispose);
      return ListView.builder(
        controller: scroll,
        itemExtent: 60,
        itemCount: 200,
        itemBuilder: (_, n) => InkWell(key: ValueKey(n), onTap: () => tapped.add(n), child: Text('row $n')),
      );
    }

    testWidgets('the wheel, and a click on the row that came under the mouse', (tester) async {
      await app(tester, list());
      const at = Offset(100, 90);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await wait(tester, 400);
      final mouse = TestPointer(7, PointerDeviceKind.mouse)..hover(at);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await wait(tester, 50);
      expect(scroll.offset, 120);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      expect(tapped, [1, 3]);
    });

    testWidgets('two fingers on a trackpad, and a click on the row that came under the pointer', (tester) async {
      await app(tester, list());
      const at = Offset(100, 90);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await wait(tester, 400);
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(at);
      for (var n = 1; n < 7; n++) {
        await pad.panZoomUpdate(at, pan: Offset(0, -20.0 * n));
        await wait(tester, 10);
      }
      await wait(tester, 100);
      await pad.panZoomEnd();
      await wait(tester, 20);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      expect(tapped, [1, (scroll.offset + 90) ~/ 60]);
    });

    testWidgets('a finger that drags the list, and a tap on the row that is there then', (tester) async {
      await app(tester, list());
      const at = Offset(100, 90);
      await tester.tapAt(at);
      await wait(tester, 20);
      final finger = await tester.startGesture(at);
      for (var n = 0; n < 6; n++) {
        await finger.moveBy(const Offset(0, -20));
        await wait(tester, 10);
      }
      await wait(tester, 100);
      await finger.up();
      await wait(tester, 20);
      final there = 1 + scroll.offset ~/ 60;
      await tester.tapAt(const Offset(100, 60));
      expect(tapped, hasLength(2));
      expect(tapped.last, greaterThanOrEqualTo(there));
    });

    testWidgets('a finger laid on a list that runs stops it', (tester) async {
      await app(tester, list());
      const at = Offset(100, 300);
      await tester.tapAt(at);
      await wait(tester, 30);
      await tester.flingFrom(at, const Offset(0, -200), 3000);
      await wait(tester, 100);
      final before = scroll.offset;
      await wait(tester, 30);
      expect(scroll.offset, greaterThan(before), reason: 'it runs');
      await (await tester.startGesture(at)).up();
      await wait(tester, 20);
      final stopped = scroll.offset;
      await wait(tester, 200);
      expect(scroll.offset, stopped);
    });

    testWidgets('the wheel turned over what has only just come up moves it', (tester) async {
      await app(
        tester,
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 120,
              child: FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  PageRouteBuilder<void>(
                    transitionDuration: Duration.zero,
                    pageBuilder: (_, _, _) => Scaffold(body: list()),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      const at = Offset(100, 90);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await wait(tester, 60);
      expect(find.text('row 1'), findsOneWidget);
      final mouse = TestPointer(7, PointerDeviceKind.mouse)..hover(at);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await wait(tester, 20);
      expect(scroll.offset, 120);
    });

    testWidgets('two fingers on a trackpad move it too', (tester) async {
      await app(
        tester,
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              height: 120,
              child: FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  PageRouteBuilder<void>(
                    transitionDuration: Duration.zero,
                    pageBuilder: (_, _, _) => Scaffold(body: list()),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      const at = Offset(100, 90);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await wait(tester, 60);
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(at);
      for (var n = 1; n < 8; n++) {
        await pad.panZoomUpdate(at, pan: Offset(0, -20.0 * n));
        await wait(tester, 10);
      }
      await pad.panZoomEnd();
      await wait(tester, 20);
      expect(scroll.offset, greaterThan(80));
    });
  });

  testWidgets('it keeps nothing running once the app is gone', (tester) async {
    await app(tester, opens());
    await tester.tapAt(onOpen);
    await wait(tester, 30);
    await tester.pumpWidget(const SizedBox());
    // (a timer left behind fails the test by itself)
  });

  test('who only asks what stands in a place is told so, whatever was touched just now', () {
    final asks = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains('hitTestInView(')) file.path,
    ];
    // Asked of Flutter itself, the guard takes the question for a second touch: `SecondTouch.standsAt` is the way.
    expect(asks, ['lib/screens/second_touch.dart']);
  });
}
