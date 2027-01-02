import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/words_room.dart';

// The room kept for words that become other words by themselves (docs/nothing-shifts.md, "What a tap opens"): that of
// the longest of them, whichever stands first in the list.
void main() {
  const style = TextStyle(fontSize: 14);

  Future<BuildContext> context(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    return tester.element(find.byType(Scaffold));
  }

  testWidgets('it is as tall as the tallest of them, wherever that one stands', (tester) async {
    final at = await context(tester);
    const short = 'Hold still', long = 'Turn the head a little: to a side, up, down, and back';
    final one = tallestOf(at, const [short], style, 160), several = tallestOf(at, const [long], style, 160);
    expect(several, greaterThan(one), reason: 'one of the two takes more lines');
    expect(tallestOf(at, const [short, long], style, 160), several);
    expect(tallestOf(at, const [long, short], style, 160), several);
  });

  testWidgets('and as wide as the widest, or as wide as it is told to be at the least', (tester) async {
    final at = await context(tester);
    final short = columnWide(at, const ['Cancel'], style), long = columnWide(at, const ['Stop here'], style);
    expect(long, greaterThan(short));
    expect(columnWide(at, const ['Cancel', 'Stop here'], style), long);
    expect(columnWide(at, const ['Stop here', 'Cancel'], style), long);
    expect(columnWide(at, const ['Cancel'], style, least: 200), 200);
  });
}
