import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/comes_up_whole.dart';
import 'package:pos_app/screens/theme.dart';

import 'opens_test.dart' show standing;

/// A box that reads something first comes up whole (docs/nothing-shifts.md, "What a tap opens").
void main() {
  const wide = Key('wide');

  /// A button that opens a box, which is [ready] when it says so.
  Future<ValueNotifier<bool>> opens(WidgetTester tester, {bool ready = false}) async {
    final read = ValueNotifier(ready);
    addTearDown(read.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ValueListenableBuilder(
                valueListenable: read,
                builder: (_, read, _) => ComesUpWhole(
                  ready: read,
                  child: AlertDialog(
                    title: const Text('What it is'),
                    content: SizedBox(key: wide, height: read ? 300 : 40, child: Text(read ? 'All of it' : 'Reading')),
                    actions: [TextButton(onPressed: Navigator.of(context).pop, child: const Text('Done'))],
                  ),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    return read;
  }

  Set<String> said(WidgetTester tester) => standing(tester).words.difference({'Open'});
  Future<void> wait(WidgetTester tester, int ms) => tester.pump(Duration(milliseconds: ms));

  group('a box that reads something first', () {
    testWidgets('is not seen until it has read it, and then all of it stands where it stays', (tester) async {
      final read = await opens(tester);
      for (var ms = 0; ms < 100; ms += 20) {
        expect(said(tester), isEmpty, reason: 'after $ms ms');
        await wait(tester, 20);
      }
      read.value = true;
      await tester.pump();
      await wait(tester, 16);
      expect(said(tester), {'What it is', 'All of it', 'Done'});
      final there = standing(tester).places;
      await tester.pumpAndSettle();
      expect(standing(tester).places, there);
    });

    testWidgets('fades in once it is there, and does not jump out of nothing', (tester) async {
      final read = await opens(tester);
      await wait(tester, 160); // (the box itself, which the app would fade in from the tap on, is through by now)
      read.value = true;
      await tester.pump();
      double seen() => tester
          .widgetList<FadeTransition>(find.ancestor(of: find.text('What it is'), matching: find.byType(FadeTransition)))
          .fold(1, (all, fade) => all * fade.opacity.value);
      final steps = [seen()];
      for (var n = 0; n < 4; n++) {
        await wait(tester, 30);
        steps.add(seen());
      }
      expect(steps.first, 0);
      expect(steps, orderedEquals([...steps]..sort()));
      expect(steps[1], inExclusiveRange(0, 1));
      await wait(tester, 100);
      expect(seen(), 1);
    });

    testWidgets('comes up as it is once somebody has waited a fifth of a second', (tester) async {
      final read = await opens(tester);
      await wait(tester, 190);
      expect(said(tester), isEmpty);
      await wait(tester, 20);
      await wait(tester, 16);
      expect(said(tester), {'What it is', 'Reading', 'Done'});
      read.value = true;
      await tester.pump();
      expect(said(tester), {'What it is', 'All of it', 'Done'});
    });

    testWidgets('that had it before stands there from the first frame', (tester) async {
      await opens(tester, ready: true);
      await wait(tester, 16);
      expect(said(tester), {'What it is', 'All of it', 'Done'});
      final fades = find.ancestor(of: find.text('What it is'), matching: find.byType(FadeTransition));
      expect(tester.widgetList<FadeTransition>(find.descendant(of: find.byType(ComesUpWhole), matching: fades)), [
        isA<FadeTransition>().having((fade) => fade.opacity.value, 'how much of it is seen', 1),
      ]);
    });

    testWidgets('stays up while it reads again', (tester) async {
      final read = await opens(tester, ready: true);
      await tester.pumpAndSettle();
      read.value = false;
      await tester.pump();
      expect(said(tester), {'What it is', 'Reading', 'Done'});
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('What it is'), findsNothing);
    });

    testWidgets('takes no tap while nobody sees it, and is not closed by one', (tester) async {
      final read = await opens(tester);
      await tester.tap(find.text('Done'), warnIfMissed: false);
      await tester.tapAt(const Offset(4, 4)); // beside the box, which closes one that is up
      await wait(tester, 50);
      read.value = true;
      await tester.pumpAndSettle();
      expect(said(tester), {'What it is', 'All of it', 'Done'});
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('What it is'), findsNothing);
    });

    testWidgets('is not read out before it is seen', (tester) async {
      final read = await opens(tester);
      await wait(tester, 50);
      expect(find.semantics.byLabel('What it is'), findsNothing);
      read.value = true;
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('What it is'), findsOne);
    });

    testWidgets('that is closed before it came up leaves nothing behind', (tester) async {
      await opens(tester);
      await wait(tester, 20);
      await tester.binding.handlePopRoute();
      for (var ms = 20; ms < 180; ms += 10) {
        await wait(tester, 10);
      }
      expect(find.text('What it is', skipOffstage: false), findsNothing);
      await wait(tester, 100); // (past the moment at which it would have come up as it was)
    });
  });
}
