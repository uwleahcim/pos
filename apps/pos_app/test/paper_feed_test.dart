import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/paper_feed.dart';
import 'package:pos_app/screens/theme.dart';

/// A paper coming out of its printer ([PaperFeed], docs/motion.md, "A paper comes out of its printer"): the
/// slot across its top edge, the paper coming down out of it once as it is first shown and when another
/// paper is asked for, drawn coming and never laid out coming.

final _light = PosTheme.light(); // (one for every pump: a new theme is itself an animation)
final _dark = PosTheme.dark();

const _paper = ValueKey('paper');
const _slot = ValueKey('paper-slot');
const _wide = 200.0;

/// A printer at the top of the screen with a paper of [height] in it.
Widget _printer({
  Object feed = 'ticket',
  double height = 400,
  String words = 'WOK 1',
  bool reduce = false,
  bool dark = false,
  VoidCallback? onTap,
}) => MaterialApp(
  theme: dark ? _dark : _light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
    child: child!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 40),
        child: PaperFeed(
          feed: feed,
          child: GestureDetector(
            onTap: onTap,
            child: Container(key: _paper, width: _wide, height: height, color: Colors.white, child: Text(words)),
          ),
        ),
      ),
    ),
  ),
);

RenderPaperFed _fed(WidgetTester tester) => tester.allRenderObjects.whereType<RenderPaperFed>().toSet().single;

/// How far above its place the paper is drawn at each frame from now until it stands, a frame every 40 ms.
Future<List<double>> _coming(WidgetTester tester) async {
  final raised = [_fed(tester).raised];
  for (var frame = 0; frame < 20 && tester.binding.hasScheduledFrame; frame++) {
    await tester.pump(const Duration(milliseconds: 40));
    raised.add(_fed(tester).raised);
  }
  return raised;
}

void main() {
  testWidgets('as it is first shown the paper is drawn its travel higher, and comes down to where it stands', (
    tester,
  ) async {
    await tester.pumpWidget(_printer());
    final box = tester.getRect(find.byKey(_paper));
    final whole = tester.getSize(find.byType(PaperFeed));
    expect(_fed(tester).raised, PaperFeed.travel);

    final raised = [_fed(tester).raised];
    var frames = 0;
    while (tester.binding.hasScheduledFrame) {
      await tester.pump(const Duration(milliseconds: 40));
      raised.add(_fed(tester).raised);
      // (it is drawn coming: its box is the whole paper's, where it stands, at every frame)
      expect(tester.getRect(find.byKey(_paper)), box);
      expect(tester.getSize(find.byType(PaperFeed)), whole);
      expect(++frames, lessThan(20));
    }
    for (var n = 1; n < raised.length; n++) {
      expect(raised[n], lessThanOrEqualTo(raised[n - 1]), reason: 'it only comes down: $raised');
    }
    expect(raised[1], lessThan(PaperFeed.travel));
    expect(raised.last, 0);
    // it is out in the time of the app's slow moves, and then it stands: nothing keeps drawing
    expect(frames * 40, lessThanOrEqualTo(PosMotion.slowDuration.inMilliseconds + 80));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a paper shorter than the travel comes its own height', (tester) async {
    await tester.pumpWidget(_printer(height: 60));
    expect(_fed(tester).raised, 60);
    await tester.pumpAndSettle();
    expect(_fed(tester).raised, 0);
  });

  testWidgets('what is still in the printer is cut off at the slot, and the paper is whole once it stands', (
    tester,
  ) async {
    await tester.pumpWidget(_printer());
    await tester.pump(const Duration(milliseconds: 80));
    expect(_fed(tester).raised, greaterThan(0));
    // cut at its own top edge, where the slot is; its sides and its foot are left their shadow
    expect(_fed(tester), paints..clipRect(rect: const Rect.fromLTRB(-40, 0, _wide + 40, 400 + 40)));

    await tester.pumpAndSettle();
    expect(_fed(tester), isNot(paints..clipRect()));
  });

  testWidgets('a tap finds the paper where it stands while it comes, and the slot takes none', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_printer(onTap: () => taps++));
    await tester.pump(const Duration(milliseconds: 40));
    expect(_fed(tester).raised, greaterThan(0));
    final box = tester.getRect(find.byKey(_paper));

    await tester.tapAt(box.bottomCenter - const Offset(0, 4)); // (its foot is not drawn there yet)
    expect(taps, 1);
    await tester.tapAt(box.topCenter + const Offset(0, 2)); // (under the slot)
    expect(taps, 2);
    await tester.pumpAndSettle();
  });

  testWidgets('another paper feeds again; the same paper with other words on it does not', (tester) async {
    await tester.pumpWidget(_printer());
    await tester.pumpAndSettle();

    // an edit: other words, a longer paper
    await tester.pumpWidget(_printer(words: 'WOK 2', height: 460));
    expect(_fed(tester).raised, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);

    // another paper
    await tester.pumpWidget(_printer(feed: 'bill', words: 'TOTAL', height: 460));
    final raised = await _coming(tester);
    expect(raised.first, PaperFeed.travel);
    expect(raised.last, 0);

    // one asked for while the last is still coming starts from the slot
    await tester.pumpWidget(_printer(feed: 'label', height: 460));
    await tester.pump(const Duration(milliseconds: 120));
    expect(_fed(tester).raised, inExclusiveRange(0, PaperFeed.travel));
    await tester.pumpWidget(_printer(feed: 'pack', height: 460));
    expect(_fed(tester).raised, PaperFeed.travel);
    await tester.pumpAndSettle();
    expect(_fed(tester).raised, 0);
  });

  testWidgets('on a device set to reduce motion the paper stands from the start, another one too', (tester) async {
    await tester.pumpWidget(_printer(reduce: true));
    expect(_fed(tester).raised, 0);
    expect(_fed(tester), isNot(paints..clipRect()));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0, reason: 'nothing moves it');

    await tester.pumpWidget(_printer(reduce: true, feed: 'bill'));
    expect(_fed(tester).raised, 0);
    await tester.pump();
    expect(_fed(tester).raised, 0);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the slot lies across the paper\'s top edge, wider than the paper, dark by day and told in the dark', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      await tester.pumpWidget(_printer(dark: dark));
      await tester.pumpAndSettle();
      final paper = tester.getRect(find.byKey(_paper));
      final slot = tester.getRect(find.byKey(_slot));
      expect(slot.left, paper.left - PaperFeed.past);
      expect(slot.right, paper.right + PaperFeed.past);
      expect(slot.height, PaperFeed.slot);
      expect(slot.center.dy, paper.top, reason: 'the paper\'s top edge is inside the slot');
      // the room it takes is the paper's and half the slot above it: nothing around it is pushed by the rest
      expect(tester.getSize(find.byType(PaperFeed)), Size(_wide, 400 + PaperFeed.slot / 2));

      final look = tester.widget<DecoratedBox>(find.byKey(_slot)).decoration as BoxDecoration;
      final ground = Theme.of(tester.element(find.byKey(_slot))).scaffoldBackgroundColor;
      expect(look.color!.computeLuminance(), lessThan(0.1), reason: 'a printer\'s mouth is dark');
      if (dark) {
        expect(
          look.color!.computeLuminance(),
          greaterThan(ground.computeLuminance()),
          reason: 'it is lighter than a dark room, or it would not be seen',
        );
      }
    }
  });
}
