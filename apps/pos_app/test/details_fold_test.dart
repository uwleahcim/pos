import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/fold_away.dart';

import 'address_list_test.dart' show lines, type;
import 'delivery_fee_test.dart' show pumpForm;
import 'delivery_test.dart' show addressOn, created, elm, key, typed;
import 'details.dart';
import 'hub.dart';

/// The rest of a to-go order's details folds away when something else on the screen is touched (Mike,
/// 2026-12-04: "address fields should collapse if clicked outside"), and what was typed in it is kept
/// (docs/order-details.md, "Put away by a touch elsewhere"). The sheet comes out from under its line and
/// folds back into it, and its arrow turns with it ([FoldAway], [FoldArrow]). What is asked on it stays in
/// its groups.

const phone = Size(390, 844);

Future<void> tapKey(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// The sheet as it is drawn: its paper, which grows out of the line and shrinks back into it.
Finder get paper => find.descendant(of: find.byType(FoldAway), matching: find.byType(Material)).first;

/// Whether the sheet is on its way back into the line: it is still drawn, and takes no touch.
bool folding(WidgetTester tester) => tester
    .widget<IgnorePointer>(find.descendant(of: find.byType(FoldAway), matching: find.byType(IgnorePointer)).first)
    .ignoring;

/// How far round the arrow is, in half turns: 0 points down, 1 points up.
double turned(WidgetTester tester) {
  final at = tester
      .widget<Transform>(find.descendant(of: find.byType(FoldArrow), matching: find.byType(Transform)))
      .transform;
  return math.atan2(at.entry(1, 0), at.entry(0, 0)).abs() / math.pi;
}

/// A sheet by itself under a line, with a button on it and a box, and a count of the button's taps.
class Sheet {
  int taps = 0;
  bool out = false;
  bool still = false;
  late StateSetter _set;

  Widget build() => MaterialApp(
    home: StatefulBuilder(
      builder: (context, setState) {
        _set = setState;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FoldArrow(out: out),
                    FoldAway(
                      sheet: out
                          ? SizedBox(
                              height: 200,
                              child: Column(
                                children: [
                                  TextButton(onPressed: () => taps++, child: const Text('on the sheet')),
                                  const TextField(key: ValueKey('box'), autofocus: true),
                                ],
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  void put(bool out) => _set(() => this.out = out);
}

void main() {
  group('a touch elsewhere', () {
    testWidgets('folds the details away, keeps what was typed, and still does what it does', (tester) async {
      final t = await pumpForm(tester, size: const Size(1400, 900));
      await tapKey(tester, 'handover:delivery');
      await tester.enterText(key('event-address'), elm);
      await tester.pump();
      // a category of the menu, beside the sheet
      await tester.tap(key('s:dinner/apps').hitTestable());
      await tester.pumpAndSettle();
      expect(detailsOpen(tester), isFalse);
      expect(key('e:dinner:1:EGGROLL'), findsOneWidget); // the category opened: the touch was not eaten
      // and what was typed is on the sheet when it is opened again
      await openDetails(tester);
      expect(addressOn(tester), elm);
      await leaveOrder(tester);
      expect((created(t.hub)['handover'], created(t.hub)['address']), ('delivery', elm));
      await stop(tester);
    });

    testWidgets('a touch on the sheet, on its line, or on what opens it leaves it out', (tester) async {
      await pumpForm(tester);
      await tapKey(tester, 'handover:delivery');
      // each as the finger comes down: that is when a touch elsewhere puts the sheet away
      for (final at in [
        tester.getRect(paper).bottomLeft + const Offset(6, -6), // the paper itself, beside what is on it
        tester.getCenter(key('locale:zh')),
        tester.getCenter(key('takeout-phone')),
        tester.getCenter(key('when-strip')), // "Delivery · no address yet", over the line
        tester.getCenter(key('leaving-chip').hitTestable()), // "Delivery", over the menu
      ]) {
        final finger = await tester.startGesture(at);
        await tester.pump();
        expect((detailsOpen(tester), folding(tester)), (true, false), reason: 'down at $at');
        await finger.up();
        await tester.pumpAndSettle();
        expect((detailsOpen(tester), folding(tester)), (true, false), reason: 'up at $at');
      }
      await stop(tester);
    });

    testWidgets('the list under an address being typed is not elsewhere', (tester) async {
      final t = await pumpForm(tester);
      t.hub.addressLists = Hub.elmLists;
      await tapKey(tester, 'handover:delivery');
      await type(tester, '12 el');
      expect(lines(tester).first, elm);
      await tapKey(tester, 'address-suggestion:0');
      expect((detailsOpen(tester), addressOn(tester)), (true, elm));
      // nor is the list of states
      await tapKey(tester, 'event-address:state');
      await tapKey(tester, 'state-option:NH');
      expect((detailsOpen(tester), typed(tester, 'event-address:state')), (true, 'NH'));
      await stop(tester);
    });

    testWidgets('a box that came up over the screen is not elsewhere', (tester) async {
      await pumpForm(tester);
      await tapKey(tester, 'channel:catering');
      await tapKey(tester, 'takeout-time');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(detailsOpen(tester), isTrue);
      await stop(tester);
    });

    testWidgets('on a phone the sheet goes back under a slim line, and the keyboard goes with it', (tester) async {
      final t = await pumpForm(tester, size: phone);
      await tester.enterText(key('takeout-name'), 'Linda');
      await tester.pump();
      expect(tester.getRect(paper).bottom, lessThan(780)); // the screen shows under the sheet
      await tester.tapAt(const Offset(195, 800));
      await tester.pumpAndSettle();
      expect(detailsOpen(tester), isFalse);
      expect(key('takeout-name-line'), findsOneWidget);
      expect(key('takeout-name'), findsNothing);
      expect(find.descendant(of: key('takeout-name-line'), matching: find.text('Linda')), findsOneWidget);

      // the boxes of the line alone: a touch elsewhere folds them back too
      await tapKey(tester, 'takeout-name-line');
      expect(tester.widget<TextField>(key('takeout-name')).focusNode!.hasFocus, isTrue);
      await tester.enterText(key('takeout-name'), 'Linda Chen');
      await tester.tapAt(const Offset(195, 800));
      await tester.pumpAndSettle();
      expect(key('takeout-name-line'), findsOneWidget);
      expect(key('takeout-name'), findsNothing);
      await leaveOrder(tester);
      expect(created(t.hub)['customer_name'], 'Linda Chen');
      await stop(tester);
    });
  });

  group('the sheet', () {
    testWidgets('comes out from under the line as the arrow is tapped, and the arrow turns with it', (tester) async {
      await pumpForm(tester);
      final whole = tester.getSize(paper).height;
      expect(turned(tester), closeTo(1, 0.001));
      await closeDetails(tester);
      expect(turned(tester), closeTo(0, 0.001));

      await tester.tap(key('details-more'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.getSize(paper).height, inExclusiveRange(0, whole)); // part of the way out
      expect(turned(tester), inExclusiveRange(0, 1)); // part of the way round
      await tester.pumpAndSettle();
      expect(tester.getSize(paper).height, whole);
      expect(turned(tester), closeTo(1, 0.001));

      // and back: it is still drawn on its way, with what was on it, and takes no touch
      await tester.tap(key('details-more'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(folding(tester), isTrue);
      expect(key('locale:zh'), findsOneWidget);
      expect(tester.getSize(paper).height, inExclusiveRange(0, whole));
      expect(key('locale:zh').hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(key('locale:zh'), findsNothing);
      await stop(tester);
    });

    testWidgets('by itself: it grows to what is on it, and is gone when it is folded', (tester) async {
      final sheet = Sheet();
      await tester.pumpWidget(sheet.build());
      expect(find.text('on the sheet'), findsNothing);
      sheet.put(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.getSize(paper).height, inExclusiveRange(0, 200));
      await tester.pumpAndSettle();
      expect(tester.getSize(paper).height, 200);
      await tester.tap(find.text('on the sheet'));
      expect(sheet.taps, 1);
      expect(tester.widget<TextField>(key('box')).focusNode, isNull); // its own: the box asked for the keyboard
      expect(tester.testTextInput.isVisible, isTrue);

      sheet.put(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('on the sheet'), findsOneWidget); // on its way
      await tester.tap(find.text('on the sheet'), warnIfMissed: false);
      expect(sheet.taps, 1); // it takes no touch
      expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>())); // nor the keyboard
      await tester.pumpAndSettle();
      expect(find.text('on the sheet'), findsNothing);
      expect(find.descendant(of: find.byType(FoldAway), matching: find.byType(Material)), findsNothing);
    });

    testWidgets('where the device asks for less motion it is there and gone at once', (tester) async {
      final sheet = Sheet()..still = true;
      await tester.pumpWidget(sheet.build());
      sheet.put(true);
      await tester.pump();
      expect(tester.getSize(paper).height, 200);
      expect(turned(tester), closeTo(1, 0.001));
      sheet.put(false);
      await tester.pump();
      expect(find.text('on the sheet'), findsNothing);
      expect(turned(tester), closeTo(0, 0.001));
    });
  });

  group('what is asked on the sheet', () {
    testWidgets('stays in its groups: the two languages are never on two rows', (tester) async {
      for (final size in const [phone, Size(320, 640), Size(1100, 800)]) {
        await pumpForm(tester, size: size);
        final channel = tester.getRect(key('details-channel')), language = tester.getRect(key('details-language'));
        expect(tester.getRect(key('locale:en')).top, tester.getRect(key('locale:zh')).top, reason: '$size');
        // beside how the order came in where both fit on the row, under it and at the edge where they do not
        if (language.top == channel.top) {
          expect(language.left, greaterThanOrEqualTo(channel.right + 20), reason: '$size');
        } else {
          expect(language.left, channel.left, reason: '$size');
          expect(language.top, greaterThan(channel.bottom), reason: '$size');
        }
        expect(typed(tester, 'takeout-name'), isEmpty);
        await stop(tester);
      }
    });
  });
}
