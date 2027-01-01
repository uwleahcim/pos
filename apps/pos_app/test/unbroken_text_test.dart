import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/unbroken_text.dart';
import 'package:pos_app/screens/under_a_box.dart';

import 'pin_no_hub_test.dart' show deviceLetters;

/// A row that says when something was: its time, its day and its length of time stay in one piece where a line of it ends
/// (docs/one-look.md, "One clock, one way to write a day").
void main() {
  setUpAll(deviceLetters);

  /// [child] in a room of [wide], as the app draws it.
  Future<void> show(WidgetTester tester, double wide, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: wide, child: child),
        ),
      ),
    ),
  );

  /// The lines [text] is drawn on, each with the words that stand there.
  List<String> linesOf(WidgetTester tester, Finder text) {
    final drawn = tester.renderObject<RenderParagraph>(
      find.descendant(of: text, matching: find.byType(RichText), matchRoot: true),
    );
    final said = drawn.text.toPlainText();
    final lines = <double, String>{};
    for (var i = 0; i < said.length; i++) {
      final box = drawn.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1)).firstOrNull;
      if (box != null) lines.update(box.top, (it) => it + said[i], ifAbsent: () => said[i]);
    }
    return [for (final line in lines.values) line.replaceAll('\u00A0', ' ').trim()];
  }

  const row = 'Kelly Tran · 2 dishes · ready 7:34 PM';

  /// The narrowest room in which the first line holds [row] up to its "PM".
  double upToThePm(WidgetTester tester) {
    final words = TextPainter(
      text: TextSpan(
        text: row.substring(0, row.length - 3),
        style: DefaultTextStyle.of(tester.element(find.bySubtype<Text>().first)).style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(words.dispose);
    return words.width + 2;
  }

  testWidgets('a time goes on in the next line whole, where a plain text breaks it in two', (tester) async {
    await show(tester, 390, const Text(row));
    final room = upToThePm(tester);

    await show(tester, room, const Text(row));
    expect(linesOf(tester, find.bySubtype<Text>()), ['Kelly Tran · 2 dishes · ready 7:34', 'PM']);

    await show(tester, room, const UnbrokenText(row));
    expect(linesOf(tester, find.byType(UnbrokenText)), ['Kelly Tran · 2 dishes · ready', '7:34 PM']);
  });

  // (a sentence whose time goes on whole can take a line more than the same words that may be broken anywhere)
  testWidgets('the room kept for what a line under a box may come to say is the one those words take', (tester) async {
    const later = 'The kitchen closes at 9:30 PM on the days before a holiday';
    double tall() => tester.getSize(find.byType(LineUnderBox)).height;
    for (var wide = 90.0; wide <= 330; wide += 5) {
      await show(tester, wide, const LineUnderBox(later));
      final drawn = tall();
      await show(tester, wide, const LineUnderBox('Open', also: [later]));
      expect(tall(), drawn, reason: '$wide');
    }
  });

  testWidgets('it is found by the words it was given, once, and says them to whoever reads its words', (tester) async {
    await show(tester, 390, const UnbrokenText(row, key: ValueKey('it')));

    expect(find.text(row), findsOneWidget);
    expect(find.textContaining('ready 7:34 PM'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('it'))).data, row);
  });

  testWidgets('words in several styles keep them, and their times stay whole too', (tester) async {
    const quiet = TextStyle(fontWeight: FontWeight.w300);
    const loud = TextStyle(fontWeight: FontWeight.w900);
    await show(
      tester,
      390,
      const UnbrokenText.rich(
        TextSpan(
          style: quiet,
          children: [
            TextSpan(text: 'Out at 7:34 PM, '),
            TextSpan(text: 'back in 1 h 5 min', style: loud),
          ],
        ),
      ),
    );

    final drawn = tester.renderObject<RenderParagraph>(find.byType(RichText)).text;
    final said = <String, FontWeight?>{};
    void read(InlineSpan span, TextStyle over) {
      final style = over.merge(span.style);
      if (span case TextSpan(:final text?)) said[text] = style.fontWeight;
      for (final child in span is TextSpan ? span.children ?? const <InlineSpan>[] : const <InlineSpan>[]) {
        read(child, style);
      }
    }

    read(drawn, const TextStyle());
    expect(said, {'Out at 7:34\u00A0PM, ': FontWeight.w300, 'back in 1\u00A0h\u00A05\u00A0min': FontWeight.w900});
    expect(find.text('Out at 7:34 PM, back in 1 h 5 min'), findsOneWidget);
  });

  testWidgets('a part of it that can be tapped still can, and is read out in its own words', (tester) async {
    var taps = 0;
    final tap = TapGestureRecognizer()..onTap = () => taps++;
    addTearDown(tap.dispose);
    await show(
      tester,
      390,
      UnbrokenText.rich(TextSpan(text: '7:34 PM', recognizer: tap, semanticsLabel: 'half past seven')),
    );

    await tester.tapAt(tester.getTopLeft(find.byType(RichText)) + const Offset(10, 8));
    expect(taps, 1);
    expect(tester.widget<RichText>(find.byType(RichText)).text.toPlainText(), 'half past seven');
  });

  testWidgets('what a text is told of its lines and its look is kept', (tester) async {
    await show(
      tester,
      200,
      const UnbrokenText(
        'A long sentence that goes on for three lines or more, until 7:34 PM at the latest',
        style: TextStyle(fontSize: 20),
        textAlign: TextAlign.end,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );

    final drawn = tester.widget<RichText>(find.byType(RichText));
    expect(drawn.textAlign, TextAlign.end);
    expect(drawn.maxLines, 2);
    expect(drawn.overflow, TextOverflow.ellipsis);
    expect(drawn.text.style?.fontSize, 20);
  });
}
