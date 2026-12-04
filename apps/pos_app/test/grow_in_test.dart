import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/grow_in.dart';
import 'package:pos_app/screens/theme.dart';

/// What is shown as a length grows to it once, as what it is on opens ([GrowIn]), and the tint that says a
/// share of the most on the row of a count ([MeterFill]) (docs/motion.md, "A length grows in once").

final _theme = PosTheme.light(); // (one for every pump: a new theme is itself an animation)

const _tint = Color(0xFF2E7D32);

Widget _rows(
  Map<String, double> shares, {
  bool grows = true,
  bool reduce = false,
  TextDirection reads = TextDirection.ltr,
}) {
  final rows = Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final MapEntry(key: name, value: share) in shares.entries)
        SizedBox(
          width: 200,
          height: 40,
          child: MeterFill(key: ValueKey('fill:$name'), share: share, color: _tint, child: Text(name)),
        ),
    ],
  );
  return MaterialApp(
    theme: _theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: Directionality(textDirection: reads, child: child!),
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: grows ? GrowIn(child: rows) : rows,
      ),
    ),
  );
}

Finder _fill(String name) => find.byKey(ValueKey('fill:$name'));

/// The tint as it is drawn, in the row's own box: from the front, round at its end.
RRect _drawn(double from, double width, {double round = 10, bool rtl = false}) {
  final end = Radius.circular(round);
  final rect = Rect.fromLTWH(from, 0, width, 40);
  return rtl
      ? RRect.fromRectAndCorners(rect, topLeft: end, bottomLeft: end)
      : RRect.fromRectAndCorners(rect, topRight: end, bottomRight: end);
}

void main() {
  testWidgets('the lengths grow from nothing together, once, and stop at their own', (tester) async {
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.5}));
    final grown = GrowIn.of(tester.element(_fill('half')));
    expect(grown.value, 0);
    expect(tester.renderObject(_fill('most')), isNot(paints..rrect()), reason: 'nothing of it yet');
    expect(tester.hasRunningAnimations, isTrue);
    // part of the way: each is the same share of its own length, so the longest is still the longest
    await tester.pump(const Duration(milliseconds: 120));
    final part = grown.value;
    expect(part, inExclusiveRange(0, 1));
    expect(tester.renderObject(_fill('most')), paints..rrect(rrect: _drawn(0, 200 * part)));
    expect(tester.renderObject(_fill('half')), paints..rrect(rrect: _drawn(0, 100 * part)));
    // never past its place on the way: a bar that overshoots says a figure that is not so
    var last = part;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      expect(grown.value, greaterThanOrEqualTo(last));
      expect(grown.value, lessThanOrEqualTo(1));
      last = grown.value;
    }
    await tester.pump(GrowIn.lasts);
    expect(grown.value, 1);
    expect(tester.renderObject(_fill('most')), paints..rrect(rrect: _drawn(0, 200)));
    expect(tester.renderObject(_fill('half')), paints..rrect(rrect: _drawn(0, 100)));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a length that is another one later is simply that one: the growing was the open\'s', (tester) async {
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.5}));
    await tester.pump(GrowIn.lasts);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.8, 'new': 0.25}));
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.renderObject(_fill('half')), paints..rrect(rrect: _drawn(0, 160)));
    // a row that came is whole too: it did not open, it was added
    expect(tester.renderObject(_fill('new')), paints..rrect(rrect: _drawn(0, 50)));
  });

  testWidgets('the tint takes no room, and what stands on it does not move as it grows', (tester) async {
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.5}));
    final box = tester.getRect(_fill('half')), words = tester.getRect(find.text('half'));
    expect(box.size, const Size(200, 40));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.getRect(_fill('half')), box);
    expect(tester.getRect(find.text('half')), words);
    await tester.pump(GrowIn.lasts);
    expect(tester.getRect(_fill('half')), box);
    expect(tester.getRect(find.text('half')), words);
  });

  testWidgets('with nothing that opens around it a length is whole', (tester) async {
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.5}, grows: false));
    expect(GrowIn.of(tester.element(_fill('half'))).value, 1);
    expect(tester.renderObject(_fill('half')), paints..rrect(rrect: _drawn(0, 100)));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('on a device set to reduce motion every length is whole from the first frame', (tester) async {
    await tester.pumpWidget(_rows({'most': 1, 'half': 0.5}, reduce: true));
    expect(GrowIn.of(tester.element(_fill('half'))).value, 1);
    expect(tester.renderObject(_fill('most')), paints..rrect(rrect: _drawn(0, 200)));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('no share is no tint, more than the whole is the whole, and a sliver is not rounder than it is wide', (
    tester,
  ) async {
    await tester.pumpWidget(_rows({'none': 0, 'under': -1, 'over': 3, 'sliver': 0.04}, grows: false));
    expect(tester.renderObject(_fill('none')), isNot(paints..rrect()));
    expect(tester.renderObject(_fill('under')), isNot(paints..rrect()));
    expect(tester.renderObject(_fill('over')), paints..rrect(rrect: _drawn(0, 200)));
    expect(tester.renderObject(_fill('sliver')), paints..rrect(rrect: _drawn(0, 8, round: 4)));
  });

  testWidgets('where words run from the right, the tint fills from the right', (tester) async {
    await tester.pumpWidget(_rows({'half': 0.5}, grows: false, reads: TextDirection.rtl));
    expect(tester.renderObject(_fill('half')), paints..rrect(rrect: _drawn(100, 100, rtl: true)));
  });
}
