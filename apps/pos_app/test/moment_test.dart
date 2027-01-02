// The moves of a screen that is watched, not worked (docs/motion.md, "What comes to a screen that is
// watched"), and the mark for what was just done (docs/one-look.md, "A moment for what was done"):
//
// - a shape with a sign on it springs in once where it says something just happened;
// - what has just come to the screen rises a little and stands lit for a moment, and takes no room doing it;
// - a figure that changed rolls to what it is now;
// - a device set to reduce motion gets none of it.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/moment.dart';
import 'package:pos_app/screens/theme.dart';

final _theme = PosTheme.light(); // one theme for every pump: a new one would itself be a move

/// A page with [child] under a line of words, and a line under it: what stands around it must not move.
Future<void> pumpIn(WidgetTester tester, Widget child, {bool reduce = false}) => tester.pumpWidget(
  MaterialApp(
    theme: _theme,
    builder: (context, page) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: page!,
    ),
    home: Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [const Text('over it'), child, const Text('under it')],
      ),
    ),
  ),
);

/// How strong the light of a [Fresh] is now: the share of its colour that is drawn, 0 for none.
double lit(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(of: find.byType(Fresh), matching: find.byType(DecoratedBox)).first,
  );
  final decoration = box.decoration as BoxDecoration;
  return (decoration.color ?? decoration.boxShadow!.single.color).a;
}

void main() {
  group('a shape with a sign on it', () {
    Widget badge({bool arrives = false}) => ShapeBadge(
      shape: ExpressiveShape.cookie8,
      size: 80,
      color: Colors.green,
      arrives: arrives,
      child: const SizedBox.square(key: ValueKey('sign'), dimension: 40),
    );

    testWidgets('stands as large as it is told, with what is on it in its middle', (tester) async {
      await pumpIn(tester, badge());
      final shape = tester.getRect(find.byType(ShapeBadge));
      expect(shape.size, const Size(80, 80));
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).center, shape.center);
      // and it is one of the Expressive shapes, not a circle with an icon
      final drawn = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(ShapeBadge), matching: find.byType(DecoratedBox)),
      );
      expect((drawn.decoration as ShapeDecoration).shape, isA<MorphPolygonBorder>());
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).size, const Size(40, 40)); // it does not move
    });

    testWidgets('where it arrives it springs in once: small at first, itself within half a second', (tester) async {
      await pumpIn(tester, badge(arrives: true));
      final under = tester.getTopLeft(find.text('under it'));
      // (0.4 of its 40, and turned a little: the box around it is a little wider than 16)
      final small = tester.getRect(find.byKey(const ValueKey('sign'))).width;
      expect(small, inExclusiveRange(16, 24));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).width, greaterThan(small));
      // it is drawn smaller, not laid out smaller: nothing around it moves
      expect(tester.getSize(find.byType(ShapeBadge)), const Size(80, 80));
      expect(tester.getTopLeft(find.text('under it')), under);
      await tester.pump(const Duration(milliseconds: 380));
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).size, const Size(40, 40));
      expect(tester.hasRunningAnimations, isFalse);
      // drawn again with the page, it does not spring again
      await pumpIn(tester, badge(arrives: true));
      await tester.pump();
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).size, const Size(40, 40));
    });

    testWidgets('on a device set to reduce motion it is simply there', (tester) async {
      await pumpIn(tester, badge(arrives: true), reduce: true);
      expect(tester.getRect(find.byKey(const ValueKey('sign'))).size, const Size(40, 40));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('what has just come to a screen that is watched', () {
    Widget row({required bool fresh, Object? mark, double ring = 0}) => Fresh(
      fresh: fresh,
      mark: mark,
      ring: ring,
      child: const SizedBox(key: ValueKey('row'), width: 200, height: 40),
    );

    testWidgets('rises a little as it fades in, stands lit, and the light goes: all in its own room', (tester) async {
      await pumpIn(tester, row(fresh: true));
      final under = tester.getTopLeft(find.text('under it'));
      final room = tester.getRect(find.byType(Fresh));
      expect(room.size, const Size(200, 40));
      // it starts a little under where it belongs, and clear
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))).dy, closeTo(room.top + 14, 0.01));
      expect(
        tester.widget<Opacity>(find.descendant(of: find.byType(Fresh), matching: find.byType(Opacity))).opacity,
        0,
      );
      expect(lit(tester), 0);
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))).dy, inExclusiveRange(room.top, room.top + 14));
      // risen, and lit: in about a third of a second
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))), room.topLeft);
      expect(lit(tester), closeTo(PosColors.light.highlightFlash.a, 0.001));
      // the light is the one a dish just rung has on the check
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(Fresh), matching: find.byType(DecoratedBox)).first,
      );
      expect(
        (box.decoration as BoxDecoration).color!.withValues(alpha: 1),
        PosColors.light.highlightFlash.withValues(alpha: 1),
      );
      // then it fades, and all of it is over within a second and a half
      await tester.pump(const Duration(milliseconds: 700));
      expect(lit(tester), inExclusiveRange(0, PosColors.light.highlightFlash.a));
      await tester.pump(const Duration(milliseconds: 350));
      expect(lit(tester), 0);
      expect(tester.hasRunningAnimations, isFalse);
      // it took no room and pushed nothing, from the first frame to the last
      expect(tester.getRect(find.byType(Fresh)), room);
      expect(tester.getTopLeft(find.text('under it')), under);
    });

    testWidgets('what is there when the screen is first drawn stands still, with no light', (tester) async {
      await pumpIn(tester, row(fresh: false));
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))), tester.getTopLeft(find.byType(Fresh)));
      expect(lit(tester), 0);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('when what it says changes it is lit again where it stands, and does not rise again', (tester) async {
      await pumpIn(tester, row(fresh: false, mark: 1));
      final at = tester.getTopLeft(find.byKey(const ValueKey('row')));
      // drawn again saying the same: nothing
      await pumpIn(tester, row(fresh: false, mark: 1));
      expect(tester.hasRunningAnimations, isFalse);
      await pumpIn(tester, row(fresh: false, mark: 2));
      expect(lit(tester), greaterThan(0));
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))), at);
      expect(
        tester.widget<Opacity>(find.descendant(of: find.byType(Fresh), matching: find.byType(Opacity))).opacity,
        1,
      );
      await tester.pump(const Duration(milliseconds: 1100));
      expect(lit(tester), 0);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('something with a ground of its own has the light as a ring around it', (tester) async {
      await pumpIn(tester, row(fresh: true, ring: 4));
      await tester.pump(const Duration(milliseconds: 400));
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: find.byType(Fresh), matching: find.byType(DecoratedBox)).first,
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, isNull);
      expect(decoration.boxShadow!.single.spreadRadius, 4);
      expect(decoration.boxShadow!.single.color.a, greaterThan(0));
      // a ring is drawn around it and takes no room either
      expect(tester.getSize(find.byType(Fresh)), const Size(200, 40));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(lit(tester), 0);
    });

    testWidgets('on a device set to reduce motion it neither rises nor is lit', (tester) async {
      await pumpIn(tester, row(fresh: true, mark: 1), reduce: true);
      expect(tester.getTopLeft(find.byKey(const ValueKey('row'))), tester.getTopLeft(find.byType(Fresh)));
      expect(lit(tester), 0);
      await pumpIn(tester, row(fresh: true, mark: 2), reduce: true);
      expect(lit(tester), 0);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('a figure that changed', () {
    Widget figure(String text) => Align(
      alignment: Alignment.centerRight,
      child: Rolling(text, textKey: const ValueKey('figure'), style: const TextStyle(fontSize: 40)),
    );

    testWidgets('rolls to what it is now: the old one goes up and out as the new one comes up', (tester) async {
      await pumpIn(tester, figure(r'$42.80'));
      expect(find.bySubtype<Text>(), findsNWidgets(3)); // the figure, and the two lines around it
      final was = tester.getRect(find.byKey(const ValueKey('figure')));
      final under = tester.getTopLeft(find.text('under it'));
      await pumpIn(tester, figure(r'$52.97'));
      // both are there for a moment; the one with the key is the figure as it is now
      expect(find.text(r'$42.80'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('figure'))).data, r'$52.97');
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(find.text(r'$42.80')).top, lessThan(was.top)); // going up
      expect(tester.getRect(find.byKey(const ValueKey('figure'))).top, greaterThan(was.top)); // coming up from under
      // a screen reader is told the figure once, as it is now
      expect(find.ancestor(of: find.text(r'$42.80'), matching: find.byType(ExcludeSemantics)), findsAtLeastNWidgets(1));
      // nothing around it moves, and it is not drawn outside its own line
      expect(tester.getTopLeft(find.text('under it')), under);
      expect(find.descendant(of: find.byType(Rolling), matching: find.byType(ClipRect)), findsOneWidget);
      // within about a quarter of a second there is one figure again, where the old one stood
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text(r'$42.80'), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('figure'))), was);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('is as wide as the figure it shows now, also while a longer one goes out', (tester) async {
      await pumpIn(tester, figure(r'$1,042.80'));
      final long = tester.getSize(find.byType(Rolling));
      await pumpIn(tester, figure(r'$9.50'));
      final short = tester.getSize(find.byType(Rolling));
      expect(short.width, lessThan(long.width));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSize(find.byType(Rolling)), short);
      // the one going out keeps its right edge on the new one's, as figures in a column do
      expect(tester.getRect(find.text(r'$1,042.80')).right, closeTo(tester.getRect(find.byType(Rolling)).right, 0.01));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(find.byType(Rolling)), short);
    });

    testWidgets('drawn again with the same figure it does not roll', (tester) async {
      await pumpIn(tester, figure(r'$42.80'));
      await pumpIn(tester, figure(r'$42.80'));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text(r'$42.80'), findsOneWidget);
    });

    testWidgets('on a device set to reduce motion the figure is simply the new one', (tester) async {
      await pumpIn(tester, figure(r'$42.80'), reduce: true);
      await pumpIn(tester, figure(r'$52.97'), reduce: true);
      expect(find.text(r'$42.80'), findsNothing);
      expect(find.text(r'$52.97'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });
}
