import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/grow_in.dart';
import 'package:pos_app/screens/theme.dart';

/// What is shown as a length grows to it once, as what it is on opens ([GrowIn]), and the tint that says a
/// share of the most on the row of a count ([MeterFill]) and the bar of a report's chart ([MeterBar])
/// (docs/motion.md, "A length grows in once").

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
  return _shown(rows, grows: grows, reduce: reduce, reads: reads);
}

Widget _shown(Widget lengths, {bool grows = true, bool reduce = false, TextDirection reads = TextDirection.ltr}) =>
    MaterialApp(
      theme: _theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: Directionality(textDirection: reads, child: child!),
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: grows ? GrowIn(child: lengths) : lengths,
        ),
      ),
    );

/// The bars of a chart 200 wide, each under its name.
Widget _bars(
  Map<String, double> shares, {
  double height = 12,
  bool grows = true,
  bool reduce = false,
  TextDirection reads = TextDirection.ltr,
}) => _shown(
  SizedBox(
    width: 200,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final MapEntry(key: name, value: share) in shares.entries) ...[
          Text(name),
          MeterBar(key: ValueKey('bar:$name'), share: share, color: _tint, height: height),
        ],
      ],
    ),
  ),
  grows: grows,
  reduce: reduce,
  reads: reads,
);

Finder _bar(String name) => find.byKey(ValueKey('bar:$name'));

/// A bar as it is drawn, in its own box: from the front, round at both ends.
RRect _drawnBar(double from, double width, {double height = 12}) =>
    RRect.fromRectAndRadius(Rect.fromLTWH(from, 0, width, height), Radius.circular(math.min(height, width) / 2));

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

  group("a chart's bar", () {
    testWidgets('is as long as its share of the room, thick, and round at both ends', (tester) async {
      await tester.pumpWidget(_bars({'most': 1, 'half': 0.5}, grows: false));
      expect(tester.getSize(_bar('most')), const Size(200, 12));
      expect(tester.renderObject(_bar('most')), paints..rrect(rrect: _drawnBar(0, 200), color: _tint));
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(0, 100), color: _tint));
      // the thin one under it, of the days before, is the same bar at another height
      await tester.pumpWidget(_bars({'before': 0.25}, height: 5, grows: false));
      expect(tester.getSize(_bar('before')), const Size(200, 5));
      expect(tester.renderObject(_bar('before')), paints..rrect(rrect: _drawnBar(0, 50, height: 5)));
    });

    testWidgets('grows in with the others as its page opens, in a box that is its own from the start', (tester) async {
      await tester.pumpWidget(_bars({'most': 1, 'half': 0.5}));
      final grown = GrowIn.of(tester.element(_bar('half')));
      final box = tester.getRect(_bar('half')), name = tester.getRect(find.text('half'));
      expect(grown.value, 0);
      expect(tester.renderObject(_bar('most')), isNot(paints..rrect()), reason: 'nothing of it yet');
      await tester.pump(const Duration(milliseconds: 120));
      final part = grown.value;
      expect(part, inExclusiveRange(0, 1));
      expect(tester.renderObject(_bar('most')), paints..rrect(rrect: _drawnBar(0, 200 * part)));
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(0, 100 * part)));
      expect(tester.getRect(_bar('half')), box);
      expect(tester.getRect(find.text('half')), name);
      await tester.pump(GrowIn.lasts);
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(0, 100)));
      expect(tester.getRect(_bar('half')), box);
      expect(tester.hasRunningAnimations, isFalse);
      // another figure later is simply that length: the growing was the open's
      await tester.pumpWidget(_bars({'most': 1, 'half': 0.8}));
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(0, 160)));
    });

    testWidgets('on a device set to reduce motion it is whole from the first frame', (tester) async {
      await tester.pumpWidget(_bars({'half': 0.5}, reduce: true));
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(0, 100)));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('nothing is no bar, more than the whole is the whole, and a sliver is a dot, not a pill', (
      tester,
    ) async {
      await tester.pumpWidget(
        _bars({'none': 0, 'under': -1, 'no number': double.nan, 'over': 3, 'sliver': 0.02}, grows: false),
      );
      expect(tester.renderObject(_bar('none')), isNot(paints..rrect()));
      expect(tester.renderObject(_bar('under')), isNot(paints..rrect()));
      expect(tester.renderObject(_bar('no number')), isNot(paints..rrect()));
      expect(tester.renderObject(_bar('over')), paints..rrect(rrect: _drawnBar(0, 200)));
      expect(tester.renderObject(_bar('sliver')), paints..rrect(rrect: _drawnBar(0, 4)));
      expect(_drawnBar(0, 4).tlRadiusX, 2);
    });

    testWidgets('where words run from the right, it grows from the right', (tester) async {
      await tester.pumpWidget(_bars({'half': 0.5}, grows: false, reads: TextDirection.rtl));
      expect(tester.renderObject(_bar('half')), paints..rrect(rrect: _drawnBar(100, 100)));
    });
  });
}
