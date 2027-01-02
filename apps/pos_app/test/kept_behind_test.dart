import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/comes_over.dart';
import 'package:pos_app/screens/from_the_top.dart';
import 'package:pos_app/screens/kept_behind.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart';

/// A list that is kept behind what is shown in its place stays where it was, whatever is done to what is shown
/// (`lib/screens/kept_behind.dart`).
///
/// A tap at the top of an iPad's or iPhone's screen brings a page back to its top, and Page Down on a keyboard goes
/// down a page of it: Flutter does both to every list of the page that has no controller of its own. A list kept
/// behind was one of them: it lost its place, and the key did nothing. And a phone's keyboard, up for the Search
/// of a list, stayed up over the page that was opened from it, and what was typed went into the list's box.
void main() {
  late StateSetter say;
  late bool behind;

  ScrollPosition where(WidgetTester tester, String list) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byKey(ValueKey(list), skipOffstage: false),
          matching: find.byType(Scrollable, skipOffstage: false),
        ),
      )
      .first // (the boxes in its rows scroll too)
      .position;

  Widget rows(String name) => ListView.builder(
    key: ValueKey(name),
    itemCount: 200,
    itemExtent: 60,
    itemBuilder: (_, i) => TextField(controller: TextEditingController(text: '$name $i')),
  );

  /// A list that is kept behind another one, each scrolled down. With [typing] something is being typed in the first
  /// as the other comes.
  Future<void> open(WidgetTester tester, Widget Function() page, {bool typing = false}) async {
    tester.view.padding = FakeViewPadding(top: 40 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPadding);
    behind = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            autofocus: true, // (as in the box of a search, which stands beside the list and not in it)
            child: StatefulBuilder(
              builder: (context, setState) {
                say = setState;
                return page();
              },
            ),
          ),
        ),
      ),
    );
    where(tester, 'kept').jumpTo(3000);
    await tester.pump();
    if (typing) {
      await tester.showKeyboard(find.byType(TextField).at(2));
      expect(tester.testTextInput.isVisible, isTrue);
    }
    say(() => behind = true);
    await tester.pump();
    if (typing) expect(tester.testTextInput.isVisible, isFalse, reason: 'it goes down as the page comes up');
    await tester.pumpAndSettle();
    where(tester, 'shown').jumpTo(1000);
    await tester.pump();
  }

  Future<void> back(WidgetTester tester) async {
    say(() => behind = false);
    await tester.pumpAndSettle();
  }

  final iPad = TargetPlatformVariant.only(TargetPlatform.iOS);
  final pages = <String, Widget Function()>{
    'the whole list behind what was found': () =>
        FromTheTop(of: behind ? 'e' : null, child: rows(behind ? 'shown' : 'kept')),
    "a phone's list behind the page over it": () =>
        ComesOver(over: behind, under: rows('kept'), child: behind ? rows('shown') : null),
  };

  for (final MapEntry(key: name, value: page) in pages.entries) {
    testWidgets('$name stays where it was when the top of the screen is tapped', (tester) async {
      await open(tester, page);
      tester.simulateStatusBarTap();
      await tester.pumpAndSettle();
      expect(where(tester, 'shown').pixels, 0, reason: 'what is shown goes to its top');
      expect(where(tester, 'kept').pixels, 3000);
      await back(tester);
      expect(where(tester, 'kept').pixels, 3000);
      // shown again, it is the one that a tap there brings to its top
      tester.simulateStatusBarTap();
      await tester.pumpAndSettle();
      expect(where(tester, 'kept').pixels, 0);
    }, variant: iPad);

    testWidgets('$name leaves Page Down to what is shown', (tester) async {
      await open(tester, page);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(where(tester, 'shown').pixels, greaterThan(1000));
      expect(where(tester, 'kept').pixels, 3000);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets("$name has not the keyboard's letters any more", (tester) async {
      await open(tester, page, typing: true);
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final at = FocusManager.instance.primaryFocus!.context!;
      expect(at.findAncestorWidgetOfExactType<ListView>()?.key, isNot(const ValueKey('kept')));
    });
  }

  // The pages that a search of their own stands over.
  for (final (scene, opens) in const [('Location', 'location-search'), ('Settings', 'settings-search')]) {
    testWidgets('$scene stays where it was when the top of the screen is tapped over what its search found', (
      tester,
    ) async {
      final stood = <double>[];
      final page = switch (scene) {
        'Location' => find.byType(ListView),
        _ => find.byType(SingleChildScrollView),
      };
      ScrollPosition at() => tester
          .state<ScrollableState>(find.descendant(of: page, matching: find.byType(Scrollable), matchRoot: true).first)
          .position;
      final wrong = await draw(
        tester,
        scenes.singleWhere((it) => it.name == scene),
        PosTheme.light(),
        tabletSide,
        drawn: () async {
          tester.view.padding = FakeViewPadding(top: 40 * tester.view.devicePixelRatio);
          await tester.pumpAndSettle();
          at().jumpTo(300);
          await tester.pump();
          await tester.tap(find.byKey(ValueKey(opens)));
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(const ValueKey('location-search-box')), 'time');
          await tester.pumpAndSettle();
          tester.simulateStatusBarTap();
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(const ValueKey('location-search-box')), '');
          await tester.pumpAndSettle();
          stood.add(at().pixels);
          tester.view.resetPadding();
        },
      );
      expect(wrong, isEmpty);
      expect(stood, [300]);
    }, variant: iPad);
  }

  testWidgets('a mark that turns stands still behind, and no frame is drawn for it', (tester) async {
    behind = true;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            say = setState;
            return KeptBehind(behind: behind, child: const CircularProgressIndicator());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    say(() => behind = false);
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
  });
}
