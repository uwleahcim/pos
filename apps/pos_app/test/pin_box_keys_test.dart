import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/pad_key.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/theme.dart';

import 'hub.dart';
import 'pin_no_hub_test.dart' show deviceLetters;

/// The keys of a box that asks for a PIN (docs/one-look.md, "A PIN is tapped on keys of one make"): as tall as a
/// finger needs, all twelve in sight with the longest sentence such a box has, and no keyboard of the device over
/// them. Until 2026-12-27 they were 31 high, since the device's own number keyboard rose under the box as well.
void main() {
  setUpAll(deviceLetters);

  const longest = 'Giving 10,000 points needs a manager. It is kept under their name.';

  /// The box, open on a screen of [size] with type at [type], and what was typed into it so far.
  Future<List<String>> open(
    WidgetTester tester,
    Size size, {
    double type = 1,
    bool mac = false,
    bool auto = true,
    String? about = longest,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink()); // the box of the screen before is gone
    final t = await terminal(tester);
    t.api.pinAuto.value = auto;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: mac ? PosTheme.light().copyWith(visualDensity: VisualDensity.compact) : PosTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(type)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PinPrompt(
                  api: t.api,
                  title: 'Manager PIN',
                  about: about,
                  action: 'Give',
                  send: (pin) async {
                    sent.add(pin);
                    return 'Wrong PIN';
                  },
                ),
              ),
              child: const Text('Ask'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();
    return sent;
  }

  Finder pad(String label) => find.byWidgetPredicate((widget) => widget is PadKey && widget.label == label);
  double tall(WidgetTester tester) => tester.getSize(pad('5')).height;

  /// How far the box can be scrolled: nothing where all of it is in sight.
  double hidden(WidgetTester tester) => tester
      .state<ScrollableState>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).first)
      .position
      .maxScrollExtent;

  const phone = Size(390, 844), smallPhone = Size(320, 568);

  testWidgets('a key is as tall as a finger needs, and more where the screen has the room', (tester) async {
    for (final (name, size, type, height) in [
      ('a phone', phone, 1.0, 52.0),
      ('a phone with large type', phone, 1.3, 52.0),
      ('a small phone', smallPhone, 1.0, 44.0),
      ('a small phone with large type', smallPhone, 1.3, 44.0),
      ('an upright iPad', const Size(820, 1180), 1.0, 52.0),
      ('an iPad on its side', const Size(1180, 820), 1.0, 52.0),
    ]) {
      await open(tester, size, type: type);
      for (final label in ['1', '9', 'C', '0', '⌫']) {
        expect(tester.getSize(pad(label)).height, height, reason: '$label on $name');
        expect(tester.getSize(pad(label)).width, greaterThanOrEqualTo(60), reason: '$label on $name');
      }
    }
  });

  testWidgets('all of the box is in sight, with the longest sentence and with large type, sent by itself or not', (
    tester,
  ) async {
    for (final auto in [true, false]) {
      for (final (name, size, type) in [
        ('a phone', phone, 1.0),
        ('a phone with large type', phone, 1.3),
        ('a small phone', smallPhone, 1.0),
        ('a small phone with large type', smallPhone, 1.3),
        ('an upright iPad', const Size(820, 1180), 1.0),
        ('an iPad on its side', const Size(1180, 820), 1.0),
        ('a Mac', const Size(1440, 900), 1.0),
      ]) {
        await open(tester, size, type: type, auto: auto);
        expect(tester.takeException(), isNull, reason: name);
        expect(hidden(tester), 0, reason: name);
        expect(tester.getRect(pad('0')).bottom, lessThan(tester.getRect(find.text('Cancel')).top), reason: name);
      }
    }
  });

  testWidgets('on a small phone on its side the line gives way to the keys beside it', (tester) async {
    for (final type in [1.0, 1.3]) {
      await open(tester, const Size(568, 320), type: type);
      expect(tester.takeException(), isNull, reason: 'at $type');
      final keys = tester.getRect(pad('3')), line = tester.getRect(find.byType(TextField));
      expect(line.right, lessThanOrEqualTo(tester.getRect(pad('1')).left - 16), reason: 'at $type');
      expect(keys.width, greaterThanOrEqualTo(64), reason: 'at $type');
    }
    await stop(tester);
  });

  testWidgets('on a phone on its side the keys are lower, and a box with no sentence is whole there', (tester) async {
    await open(tester, const Size(844, 390), about: null);
    expect(tester.takeException(), isNull);
    expect(tall(tester), greaterThanOrEqualTo(36));
    expect(hidden(tester), 0);
  });

  testWidgets('on a Mac, where a pointer points, they are a little lower', (tester) async {
    await open(tester, const Size(1440, 900), mac: true);
    expect(tall(tester), 44);
  });

  /// What the field asks the device for as it takes the keyboard.
  String asked(WidgetTester tester) =>
      (tester.testTextInput.setClientArgs!['inputType'] as Map<String, dynamic>)['name'] as String;

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('no keyboard of the device rises beside them, on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final sent = await open(tester, phone);
        expect(asked(tester), 'TextInputType.none');
        // the box has the keyboard all the same: one on a cable, or paired, types into it
        expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
        await tester.enterText(find.byType(TextField), '1234');
        await tester.pumpAndSettle();
        expect(sent, ['1234']);
        // and a refused PIN is typed again at once, on the keys or on that keyboard
        for (final digit in ['9', '9', '9', '9']) {
          await tester.tap(pad(digit));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(sent, ['1234', '9999']);
        expect(asked(tester), 'TextInputType.none');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('a Mac has no keyboard to rise: its field is as it was', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await open(tester, const Size(1440, 900), mac: true);
      expect(asked(tester), 'TextInputType.number');
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
