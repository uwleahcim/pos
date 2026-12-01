import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'pin_auto_test.dart' show Pad, pumpPad, tapKeys;

/// The PINs printed in the guide sign nobody in on a hub that is no demo (docs/staff.md, "The demo PINs").
/// Whoever types one at the pad is told so, and what to do, in the hub's own words: "Wrong PIN" would send a
/// whole staff looking for a typing mistake on the evening the hub was updated.
const said =
    'That PIN is from the guide, and this hub does not take those. Ask a manager for a PIN of your own. '
    "If no manager can sign in: at the hub, run sudo hubctl staff pin <a manager's name>.";
const box = ValueKey('guide-pin');

void main() {
  Pad pad() => Pad()..hub.guidePinsOff = said;

  test('the session keeps what the hub said of a PIN from the guide, and of no other PIN', () async {
    final session = pad().session;
    expect(await session.signInWithPin('t1', '9999'), 'That PIN is from the guide');
    expect(session.guidePin, said);
    expect(session.signedIn, isFalse);
    expect(await session.signInWithPin('t1', '0000'), 'Wrong PIN');
    expect(session.guidePin, isNull);
    expect(await session.signInWithPin('t1', '9999'), 'That PIN is from the guide');
    expect(await session.signInWithPin('t1', '1111'), isNull);
    expect(session.guidePin, isNull);
  });

  test('a hub that says nothing of it, or one older than the rule, is a wrong PIN as before', () async {
    final older = Pad();
    expect(await older.session.signInWithPin('t1', '9999'), 'Wrong PIN');
    expect(older.session.guidePin, isNull);
    final wordless = Pad()..hub.guidePinsOff = '';
    expect(await wordless.session.signInWithPin('t1', '9999'), 'Wrong PIN');
  });

  testWidgets('the pad says it in a line, and a box says what to do in the hub\'s words', (tester) async {
    final p = pad();
    await pumpPad(tester, p);
    await tapKeys(tester, '9999');
    expect(find.byKey(box), findsOneWidget);
    expect(find.descendant(of: find.byKey(box), matching: find.text(said)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('guide-pin-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(box), findsNothing);
    expect(find.text('That PIN is from the guide'), findsOneWidget); // the line under the dots stays
    // any other wrong PIN is a wrong PIN, with no box
    await tapKeys(tester, '0000');
    expect(find.byKey(box), findsNothing);
    expect(find.text('Wrong PIN'), findsOneWidget);
    // and a right one signs in
    await tapKeys(tester, '1111');
    expect(p.session.staff?.name, 'Amy');
  });

  testWidgets('on a small phone with large type the box holds all of it', (tester) async {
    final p = pad();
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPad(tester, p, size: const Size(320, 568));
    await tester.ensureVisible(find.widgetWithText(FilledButton, '9')); // the pad scrolls on a screen this short
    await tester.pumpAndSettle();
    await tapKeys(tester, '9999');
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: find.byKey(box), matching: find.text(said)), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('guide-pin-ok')));
    await tester.tap(find.byKey(const ValueKey('guide-pin-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(box), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
