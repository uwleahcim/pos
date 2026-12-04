import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/landed.dart';
import 'package:pos_app/screens/theme.dart';

/// The columns a kitchen screen's tickets stand in ([ClosingUp]): where each card stands, and that the ones
/// left glide to their new places when a tap took one away, and only then (docs/motion.md, "The tickets
/// close up").

final _theme = PosTheme.light(); // (one for every pump: a new theme is itself an animation)

const _gap = 10.0;
const _heights = {'a': 120.0, 'b': 60.0, 'c': 90.0, 'd': 50.0, 'e': 70.0};
final _taps = <String>[];

Widget _cards(List<String> ids, {Arrival? answers, bool reduce = false, int columns = 3}) => MaterialApp(
  theme: _theme,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(_gap, _gap, _gap, 0),
      child: ClosingUp(
        columns: columns,
        gap: _gap,
        answers: answers,
        ids: ids,
        children: [
          for (final id in ids)
            GestureDetector(
              key: ValueKey('card:$id'),
              onTap: () => _taps.add(id),
              child: Container(height: _heights[id], color: Colors.teal, child: Text(id)),
            ),
        ],
      ),
    ),
  ),
);

RenderClosingUp _columns(WidgetTester tester) => tester.renderObject<RenderClosingUp>(find.byType(ClosingUp));

/// Where a card stands: where it is laid out, and where a tap finds it.
Offset _stands(WidgetTester tester, String id) =>
    tester.getTopLeft(find.byKey(ValueKey('card:$id'))) - tester.getTopLeft(find.byType(ClosingUp));

/// Where a card is drawn.
Offset _drawn(WidgetTester tester, String id) => _columns(tester).drawnAt(id)!;

void main() {
  setUp(_taps.clear);

  Future<void> sized(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(650, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('cards stand across and then down, each column packing its own', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    // 650 wide, 10 at each side and between: three columns of 203
    expect(tester.getSize(find.byKey(const ValueKey('card:a'))).width, 203);
    expect(_stands(tester, 'a'), Offset.zero);
    expect(_stands(tester, 'b'), const Offset(213, 0));
    expect(_stands(tester, 'c'), const Offset(426, 0));
    expect(_stands(tester, 'd'), const Offset(0, 130), reason: 'under a, which is 120 tall');
    expect(_stands(tester, 'e'), const Offset(213, 70), reason: 'under b, which is 60 tall: no gap is left');
    // as tall as its tallest column, with the gap under the last card
    expect(tester.getSize(find.byType(ClosingUp)), const Size(630, 190));
    for (final id in _heights.keys) {
      expect(_drawn(tester, id), _stands(tester, id), reason: 'the first picture stands still');
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('one column on a phone', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c'], columns: 1));
    expect(tester.getSize(find.byKey(const ValueKey('card:b'))).width, 630);
    expect(_stands(tester, 'b'), const Offset(0, 130));
    expect(_stands(tester, 'c'), const Offset(0, 200));
  });

  testWidgets('when a tap took one away, the others glide to their places', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    final stood = {for (final id in _heights.keys) id: _stands(tester, id)};
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e'], answers: Arrival()));
    // each is laid out in its new place from the first frame
    expect(_stands(tester, 'a'), Offset.zero);
    expect(_stands(tester, 'c'), const Offset(213, 0));
    expect(_stands(tester, 'd'), const Offset(426, 0));
    expect(_stands(tester, 'e'), const Offset(0, 130));
    // and drawn where it stood
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), stood[id], reason: '$id sets out from where it was');
    }
    expect(tester.hasRunningAnimations, isTrue);
    // on its way: c goes left along its row, d comes up and across from the row below
    await tester.pump(const Duration(milliseconds: 100));
    expect(_drawn(tester, 'a'), Offset.zero, reason: 'a card that keeps its place stands still');
    expect(_drawn(tester, 'c').dx, inExclusiveRange(213, 426));
    expect(_drawn(tester, 'c').dy, 0);
    expect(_drawn(tester, 'd').dx, inExclusiveRange(0, 426));
    expect(_drawn(tester, 'd').dy, inExclusiveRange(0, 130));
    // a tap during the glide reaches what stands at the place, not what is drawn passing it
    await tester.tapAt(tester.getTopLeft(find.byType(ClosingUp)) + const Offset(213 + 20, 20));
    expect(_taps, ['c']);
    await tester.pump(const Duration(milliseconds: 400));
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), _stands(tester, id), reason: '$id is in its place');
    }
    expect(tester.hasRunningAnimations, isFalse);
    // the same tap, on a later picture: it has been answered
    await tester.pumpWidget(_cards(['a', 'c', 'e'], answers: null));
    await tester.pumpWidget(_cards(['a', 'e'], answers: null));
    expect(_drawn(tester, 'e'), _stands(tester, 'e'));
  });

  testWidgets('a card that leaves by itself moves the others at once', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e']));
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(_stands(tester, 'c'), const Offset(213, 0));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a card that comes is simply there, and moves no other', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd']));
    final stood = {
      for (final id in ['a', 'b', 'c', 'd']) id: _stands(tester, id),
    };
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e'], answers: Arrival()));
    for (final id in stood.keys) {
      expect(_stands(tester, id), stood[id]);
      expect(_drawn(tester, id), stood[id]);
    }
    expect(_drawn(tester, 'e'), _stands(tester, 'e'));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a tap of a moment ago answers nothing that happens now', (tester) async {
    await sized(tester);
    final tap = Arrival();
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e'], answers: tap));
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a tap that moved nothing does not move what the hub changes next', (tester) async {
    await sized(tester);
    final tap = Arrival();
    // (a dish of a ticket was tapped made: no card left)
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e'], answers: tap));
    expect(tester.hasRunningAnimations, isFalse);
    // the hub takes a ticket away a moment later, with the same tap still the last one answered
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e'], answers: tap));
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a second tap during a glide takes each card on from where it is', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e']));
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e'], answers: Arrival()));
    await tester.pump(const Duration(milliseconds: 100));
    final midway = {
      for (final id in ['c', 'd', 'e']) id: _drawn(tester, id),
    };
    await tester.pumpWidget(_cards(['c', 'd', 'e'], answers: Arrival()));
    expect(_stands(tester, 'c'), Offset.zero);
    for (final id in midway.keys) {
      expect(
        (_drawn(tester, id) - midway[id]!).distance,
        lessThan(0.01),
        reason: '$id does not jump as the second glide begins',
      );
    }
    await tester.pump(const Duration(milliseconds: 500));
    for (final id in midway.keys) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('on a device set to reduce motion every card is in its place at once', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e'], reduce: true));
    await tester.pumpWidget(_cards(['a', 'c', 'd', 'e'], answers: Arrival(), reduce: true));
    for (final id in ['a', 'c', 'd', 'e']) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a narrower screen lays the cards out anew, with no glide', (tester) async {
    await sized(tester);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e'], answers: Arrival()));
    tester.view.physicalSize = const Size(440, 600);
    await tester.pumpWidget(_cards(['a', 'b', 'c', 'd', 'e'], columns: 2));
    expect(_stands(tester, 'c'), const Offset(0, 130));
    for (final id in _heights.keys) {
      expect(_drawn(tester, id), _stands(tester, id));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });
}
