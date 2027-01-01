import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/screens/pad_keys.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/reader_keys.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/tap_focus.dart';
import 'package:pos_app/screens/text_arrows.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/tags.dart';

import 'idle_lock_test.dart' show Desk, amy, pumpApp;
import 'pin_auto_test.dart' show Pad, approval, boxText, dots, pinBox, pinOk, pumpBox, tapKeys, terminalFor, type;
import 'time_clock_test.dart' show clockOn;

/// A keyboard at the sign-in pad. The owner, 2026-12-01: "allow using keyboard and/or other input device to
/// enter pin on the login screen".
///
/// - The digits of the row over the letters and of the number pad type the PIN, as a tap on the pad's own
///   keys does: the fourth signs in, or waits for OK where the location has auto-confirm off.
/// - Backspace takes one digit back, Escape all of them, and Enter is OK where the pad has one.
/// - Nothing has to be clicked first: the keys are heard wherever the keyboard's focus is. Not while another
///   screen lies over the pad, and not while a text box has the keyboard.
/// - A badge reader types too, far faster than fingers: a tag's digits are never a PIN.

/// The time the pad reads, which a test moves: a person's keys are far apart on it, a reader's are not.
DateTime now = DateTime(2026, 12, 1, 11);

const fingers = Duration(milliseconds: 250);

/// A digit's key on the row over the letters, or on the number pad.
LogicalKeyboardKey digitKey(String digit, {bool keypad = false}) => switch ((digit, keypad)) {
  ('0', false) => LogicalKeyboardKey.digit0,
  ('1', false) => LogicalKeyboardKey.digit1,
  ('2', false) => LogicalKeyboardKey.digit2,
  ('3', false) => LogicalKeyboardKey.digit3,
  ('4', false) => LogicalKeyboardKey.digit4,
  ('5', false) => LogicalKeyboardKey.digit5,
  ('6', false) => LogicalKeyboardKey.digit6,
  ('7', false) => LogicalKeyboardKey.digit7,
  ('8', false) => LogicalKeyboardKey.digit8,
  ('9', false) => LogicalKeyboardKey.digit9,
  ('0', true) => LogicalKeyboardKey.numpad0,
  ('1', true) => LogicalKeyboardKey.numpad1,
  ('2', true) => LogicalKeyboardKey.numpad2,
  ('3', true) => LogicalKeyboardKey.numpad3,
  ('4', true) => LogicalKeyboardKey.numpad4,
  ('5', true) => LogicalKeyboardKey.numpad5,
  ('6', true) => LogicalKeyboardKey.numpad6,
  ('7', true) => LogicalKeyboardKey.numpad7,
  ('8', true) => LogicalKeyboardKey.numpad8,
  ('9', true) => LogicalKeyboardKey.numpad9,
  _ => throw ArgumentError(digit),
};

/// Somebody types [digits] on a keyboard, a key at a time, at a person's pace. On the number pad with
/// [keypad]; [typing] false is a number pad whose keys type nothing (Num Lock off).
Future<void> typeDigits(WidgetTester tester, String digits, {bool keypad = false, bool typing = true}) async {
  for (final digit in digits.split('')) {
    now = now.add(fingers);
    final key = digitKey(digit, keypad: keypad);
    await tester.sendKeyDownEvent(key, character: typing ? digit : null);
    await tester.sendKeyUpEvent(key);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// One key that is no digit, at a person's pace.
Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  now = now.add(fingers);
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// The pad as the app has it: the rules of the keyboard's focus around every screen (`main.dart`), with the
/// device's badge reader when it has one.
Future<void> pumpPad(WidgetTester tester, Pad pad, {WedgeTagReader? reader, Widget? above}) async {
  tester.view
    ..physicalSize = const Size(900, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final screen = SignInScreen(session: pad.session, settings: pad.settings, camera: NoCamera());
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => TapTakesFocus(
        child: ReaderKeysPressNothing(
          typed: reader?.typed,
          child: ArrowsLeaveTextBoxes(child: child!),
        ),
      ),
      home: above == null
          ? screen
          : Material(
              child: Column(
                children: [
                  above,
                  Expanded(child: screen),
                ],
              ),
            ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    now = DateTime(2026, 12, 1, 11);
    SignInScreen.now = () => now;
    PinPrompt.now = () => now;
  });
  tearDown(() {
    SignInScreen.now = DateTime.now;
    PinPrompt.now = DateTime.now;
  });

  group('what a key is to the pad', () {
    KeyDownEvent down(LogicalKeyboardKey key, [String? character]) => KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: key,
      character: character,
      timeStamp: Duration.zero,
    );

    test('a digit wherever it is typed, and the keys that take digits back', () {
      expect(padKeyOf(down(LogicalKeyboardKey.digit7, '7')), '7');
      expect(padKeyOf(down(LogicalKeyboardKey.numpad7, '7')), '7');
      expect(padKeyOf(down(LogicalKeyboardKey.numpad0)), '0', reason: 'a number pad with Num Lock off');
      expect(padKeyOf(down(LogicalKeyboardKey.digit3)), '3', reason: 'a platform that leaves the character out');
      expect(padKeyOf(down(LogicalKeyboardKey.backspace)), '⌫');
      expect(padKeyOf(down(LogicalKeyboardKey.delete)), '⌫');
      expect(padKeyOf(down(LogicalKeyboardKey.escape)), 'C');
      expect(padKeyOf(down(LogicalKeyboardKey.clear)), 'C');
      expect(padKeyOf(down(LogicalKeyboardKey.enter)), padEnter);
      expect(padKeyOf(down(LogicalKeyboardKey.numpadEnter)), padEnter);
    });

    test('Clear on an Apple number pad, which a Mac and an iPad report as Num Lock', () {
      for (final apple in [TargetPlatform.macOS, TargetPlatform.iOS]) {
        expect(padKeyOf(down(LogicalKeyboardKey.numLock), platform: apple), 'C');
      }
      expect(padKeyOf(down(LogicalKeyboardKey.numLock), platform: TargetPlatform.android), isNull);
    });

    test('a layout that wants Shift for its digits: what the key types counts, not where it is', () {
      expect(padKeyOf(down(LogicalKeyboardKey.ampersand, '&')), isNull);
      expect(padKeyOf(down(LogicalKeyboardKey.digit1, '1')), '1');
      // and Shift on a keyboard whose row types '!' for it is no digit
      expect(padKeyOf(down(LogicalKeyboardKey.digit1, '!')), isNull);
      expect(padKeyOf(down(LogicalKeyboardKey.exclamation, '!')), isNull);
    });

    test('nothing else is a key of the pad', () {
      for (final (key, character) in [
        (LogicalKeyboardKey.keyA, 'a'),
        (LogicalKeyboardKey.space, ' '),
        (LogicalKeyboardKey.tab, null),
        (LogicalKeyboardKey.arrowDown, null),
        (LogicalKeyboardKey.numpadDecimal, '.'),
        (LogicalKeyboardKey.numpadAdd, '+'),
        (LogicalKeyboardKey.f1, null),
      ]) {
        expect(padKeyOf(down(key, character)), isNull, reason: key.debugName);
      }
    });
  });

  group('on: a PIN typed on a keyboard', () {
    testWidgets('the row of digits: the fourth signs in, with nothing clicked first', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '111');
      expect(pad.hub.pins, isEmpty, reason: 'three digits are not a PIN yet');
      expect(dots(tester), 3);
      await typeDigits(tester, '1');
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('the number pad signs in too, typing its digits or not', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '11', keypad: true);
      await typeDigits(tester, '11', keypad: true, typing: false);
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('keys and taps make one PIN between them', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '1');
      await tapKeys(tester, '11');
      expect(dots(tester), 3);
      await typeDigits(tester, '1', keypad: true);
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('Backspace and Delete take one digit back, Escape all of them', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '123');
      await press(tester, LogicalKeyboardKey.backspace);
      expect(dots(tester), 2);
      await press(tester, LogicalKeyboardKey.delete);
      expect(dots(tester), 1);
      await typeDigits(tester, '11');
      await press(tester, LogicalKeyboardKey.escape);
      expect(dots(tester), 0);
      await press(tester, LogicalKeyboardKey.backspace); // nothing to take back
      expect(dots(tester), 0);
      expect(pad.hub.pins, isEmpty);

      await typeDigits(tester, '1111');
      expect(pad.hub.pins, ['1111'], reason: 'the digits taken back are no part of the PIN');
    });

    testWidgets('a wrong PIN empties the dots and says so, and the next try is typed at once', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '1234');
      expect(pad.hub.pins, ['1234']);
      expect(pad.session.staff, isNull);
      expect(dots(tester), 0);
      expect(find.text('Wrong PIN'), findsOneWidget);

      await typeDigits(tester, '1');
      expect(find.text('Wrong PIN'), findsNothing, reason: 'the first digit of the next try clears the words');
      await typeDigits(tester, '111');
      expect(pad.hub.pins, ['1234', '1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('a key held down counts once', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.digit1);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
      await tester.pumpAndSettle();
      expect(dots(tester), 1);
      expect(pad.hub.pins, isEmpty);
    });

    testWidgets('a digit with Command or Control is a shortcut, and letters are nothing', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      for (final held in [LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altLeft]) {
        await tester.sendKeyDownEvent(held);
        await typeDigits(tester, '1');
        await tester.sendKeyUpEvent(held);
      }
      now = now.add(fingers);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
      await tester.pumpAndSettle();
      expect(dots(tester), 0);

      // Shift types the digits of some keyboards, and is no shortcut
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await typeDigits(tester, '1111');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('Enter sends nothing: the fourth digit does', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '11');
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.numpadEnter);
      expect(pad.hub.pins, isEmpty);
      expect(dots(tester), 2);
    });

    testWidgets('the time clock on the pad takes a typed PIN, and the card that opens takes no digits', (tester) async {
      final pad = Pad();
      pad.hub.timeClock = clockOn();
      await pumpPad(tester, pad);
      await tester.tap(find.byKey(const ValueKey('time-clock')));
      await tester.pumpAndSettle();
      await typeDigits(tester, '1111');
      expect(find.byKey(const ValueKey('clock-card')), findsOneWidget);
      expect(pad.session.staff, isNull, reason: 'the clock signs nobody in');
      final sent = pad.hub.pins.length;

      await typeDigits(tester, '2222');
      expect(pad.hub.pins.length, sent, reason: 'the pad is not on the screen: nothing is typed into it');
      expect(pad.session.staff, isNull);
    });

    testWidgets('nothing is typed into the pad once somebody is signed in', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await typeDigits(tester, '1111');
      expect(pad.session.staff?.name, 'Amy');
      // (this test keeps the pad on the screen; the app takes it away over a quarter of a second)
      await typeDigits(tester, '2222');
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });
  });

  group('off: a PIN typed on a keyboard waits for OK', () {
    testWidgets('Enter is OK, on either Enter key', (tester) async {
      for (final enter in [LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter]) {
        final pad = Pad(auto: false);
        await pumpPad(tester, pad);
        await typeDigits(tester, '111');
        await press(tester, enter);
        expect(pad.hub.pins, isEmpty, reason: 'three digits are not a PIN');
        expect(dots(tester), 3);
        await typeDigits(tester, '1');
        expect(pad.hub.pins, isEmpty, reason: 'four digits are not sent by themselves');
        expect(dots(tester), 4);
        await typeDigits(tester, '9'); // a fifth digit is not part of a PIN
        expect(dots(tester), 4);

        await press(tester, enter);
        expect(pad.hub.pins, ['1111']);
        expect(pad.session.staff?.name, 'Amy');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the OK button takes a typed PIN as well', (tester) async {
      final pad = Pad(auto: false);
      await pumpPad(tester, pad);
      await typeDigits(tester, '1111');
      await tester.tap(find.byKey(pinOk));
      await tester.pumpAndSettle();
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('a wrong PIN empties the dots after Enter, and the next try is typed at once', (tester) async {
      final pad = Pad(auto: false);
      await pumpPad(tester, pad);
      await typeDigits(tester, '1234');
      await press(tester, LogicalKeyboardKey.enter);
      expect(pad.hub.pins, ['1234']);
      expect(dots(tester), 0);
      expect(find.text('Wrong PIN'), findsOneWidget);

      await typeDigits(tester, '1111');
      await press(tester, LogicalKeyboardKey.enter);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('Enter that sends the PIN does not also press the button clicked last', (tester) async {
      final pad = Pad(auto: false);
      pad.hub.timeClock = clockOn();
      await pumpPad(tester, pad);
      // to the time clock and back: the button keeps the keyboard's focus, and Enter would press it again
      await tester.tap(find.byKey(const ValueKey('time-clock')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('time-clock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('clock-note')), findsNothing);

      await typeDigits(tester, '1111');
      await press(tester, LogicalKeyboardKey.enter);
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
      expect(find.byKey(const ValueKey('clock-note')), findsNothing, reason: 'Enter was the PIN’s alone');
    });

    testWidgets('with no whole PIN waiting, Enter is left to the button that has the focus', (tester) async {
      final pad = Pad(auto: false);
      pad.hub.timeClock = clockOn();
      await pumpPad(tester, pad);
      await tester.tap(find.byKey(const ValueKey('time-clock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('clock-note')), findsOneWidget);
      await typeDigits(tester, '11');
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byKey(const ValueKey('clock-note')), findsNothing, reason: 'Enter pressed the button again');
      expect(pad.hub.pins, isEmpty);
    });
  });

  group('where the keys are not the pad’s', () {
    testWidgets('another screen over the pad: what is typed there is not typed into the pad', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Settings')))));
      await tester.pumpAndSettle();
      await typeDigits(tester, '1111');
      expect(pad.hub.pins, isEmpty);
      expect(pad.session.staff, isNull);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(dots(tester), 0, reason: 'nothing waited in the pad meanwhile');
      await typeDigits(tester, '1111');
      expect(pad.session.staff?.name, 'Amy', reason: 'back on the pad, the keys are its own again');
    });

    testWidgets('a text box with the keyboard keeps its keys', (tester) async {
      final pad = Pad();
      const box = ValueKey('a-box');
      await pumpPad(tester, pad, above: const TextField(key: box));
      await tester.tap(find.byKey(box));
      await tester.pumpAndSettle();
      await typeDigits(tester, '1111');
      expect(dots(tester), 0);
      expect(pad.hub.pins, isEmpty);

      // a tap on the pad takes the keyboard from the box, and the keys are the pad's
      await tapKeys(tester, '1');
      await typeDigits(tester, '111');
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('a locked screen: the pad over it is typed into, and unlocks', (tester) async {
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final desk = Desk(minutes: 5);
      await pumpApp(
        tester,
        desk,
        realPad: true,
        home: const Scaffold(body: Center(child: TextField(autofocus: true))),
      );
      desk.session.applySignIn(SignedIn.fromJson(amy));
      await tester.pumpAndSettle();
      desk.session.lock();
      await tester.pumpAndSettle();
      expect(find.text('Locked · t1'), findsOneWidget);

      await typeDigits(tester, '2222');
      expect(find.text('Wrong PIN'), findsOneWidget);
      expect(desk.session.locked, isTrue);
      await typeDigits(tester, '1111');
      expect((desk.session.locked, desk.session.staff?.name), (false, 'Amy'));
      expect(find.text('Locked · t1'), findsNothing);
      desk.lock.dispose();
    });
  });

  group('a badge held to the reader at the pad', () {
    late WedgeTagReader reader;
    final tags = <String>[];
    setUp(() {
      tags.clear();
      reader = WedgeTagReader(onTag: tags.add, clock: () => now)..install();
    });
    tearDown(() => reader.uninstall());

    /// The reader types [id] and Enter, a key every five milliseconds. With [shift], it holds Shift for each
    /// letter, as a reader that types capitals does.
    Future<void> badge(WidgetTester tester, String id, {bool shift = false}) async {
      now = now.add(const Duration(seconds: 2));
      for (final ch in id.split('')) {
        final digit = '0123456789'.contains(ch);
        final key = digit ? digitKey(ch) : LogicalKeyboardKey(ch.toLowerCase().codeUnitAt(0));
        if (shift && !digit) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyDownEvent(key, character: ch);
        await tester.sendKeyUpEvent(key);
        if (shift && !digit) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        now = now.add(const Duration(milliseconds: 5));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      now = now.add(const Duration(seconds: 2));
    }

    // ids as readers type them: digits alone, and the letters and digits of most tags
    for (final (auto, id, shift) in [
      for (final auto in [true, false])
        for (final (id, shift) in [
          ('0012345678', false),
          ('04A1B2C3D4E5F6', false),
          ('04A1B2C3D4E5F6', true),
          ('AB12CDEF', false),
          ('1111', false),
        ])
          (auto, id, shift),
    ]) {
      testWidgets('${auto ? 'on' : 'off'}: tag $id${shift ? ', typed with Shift' : ''} is a tag and no PIN', (
        tester,
      ) async {
        final pad = Pad(auto: auto);
        await pumpPad(tester, pad, reader: reader);
        await badge(tester, id, shift: shift);
        expect(tags, [id], reason: 'the tag goes to the sign-in as ever');
        expect(pad.hub.pins, isEmpty, reason: 'a tag is not a wrong PIN');
        expect(dots(tester), 0, reason: 'none of its digits stays in the pad');
        expect(find.text('Wrong PIN'), findsNothing);

        // and a PIN typed after it is taken as ever
        await typeDigits(tester, '1111');
        if (!auto) await press(tester, LogicalKeyboardKey.enter);
        expect(pad.hub.pins, ['1111']);
        expect(pad.session.staff?.name, 'Amy');
      });
    }

    testWidgets('quick fingers are not a reader', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad, reader: reader);
      for (final digit in '1111'.split('')) {
        now = now.add(const Duration(milliseconds: 90));
        await tester.sendKeyEvent(digitKey(digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(tags, isEmpty);
      expect(pad.session.staff?.name, 'Amy');
    });
  });

  group('the boxes that ask for a PIN', () {
    testWidgets('on: Enter on half a PIN sends nothing, and the digits stay for the rest', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, approval(api));
      await type(tester, '99');
      now = now.add(fingers);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(hub.pins, isEmpty, reason: 'half a PIN is not a wrong PIN');
      expect(boxText(tester), '99');

      await type(tester, '9999');
      expect(hub.pins, ['9999']);
      expect(got, ['tok-o1']);
      expect(find.byKey(pinBox), findsNothing);
    });
  });
}
