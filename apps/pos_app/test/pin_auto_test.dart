import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/screens/discount_sheet.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/time_clock_card.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/settings.dart';

import 'coursing_test.dart' show pumpLocation;
import 'hub.dart';
import 'location_rows.dart';
import 'time_clock_test.dart' show clockOn;

/// Auto-confirm (docs/location-settings.md, "Auto-confirm PINs"). The owner, 2026-11-28: "Anytime a pin is
/// required, enable Auto-confirm unlock like on iPhones", and then: "Make it a toggle option".
///
/// - On, as it starts: the sign-in pad and every box that asks for a PIN (a manager's approval on a check,
///   a session for the back office, the time clock) send the PIN the moment its fourth digit is typed, with
///   nothing more to press.
/// - Off: the pad has an OK button, the boxes have their button back, and a PIN waits for it (or for Enter).
/// - Either way a wrong PIN empties what was typed, says so, and the next try is typed at once.
/// - The switch is the location's, under Staff and PINs on Location settings, and every screen follows it:
///   with no hub answering, the way it was last read.
/// - A badge reader typing a tag's id into a box that asks for a PIN sends nothing: it is not a PIN.

const pinBox = ValueKey('approval-pin');
const approveButton = ValueKey('approve');
const pinOk = ValueKey('pin-ok');
const autoSwitch = ValueKey('pin-auto');

/// A device at the sign-in pad.
class Pad {
  Pad({bool? auto = true}) {
    hub.pinAuto = auto;
  }

  final hub = Hub();
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
  late final api = PosApi(settings, client: MockClient(hub.handle));
  late final session = Session(api);
}

Future<void> pumpPad(WidgetTester tester, Pad pad, {Size size = const Size(900, 760)}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: SignInScreen(session: pad.session, settings: pad.settings, camera: NoCamera()),
    ),
  );
  await tester.pumpAndSettle();
}

/// Taps keys of the pad, one after the other.
Future<void> tapKeys(WidgetTester tester, String keys) async {
  for (final key in keys.split('')) {
    await tester.tap(
      key == '⌫'
          ? find.widgetWithIcon(OutlinedButton, Icons.backspace_outlined) // the erase key is drawn, not typed
          : find.widgetWithText(key == 'C' ? OutlinedButton : FilledButton, key),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Taps the pad's OK, scrolled to where the screen is too short to show it.
Future<void> tapOk(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(pinOk));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(pinOk));
  await tester.pumpAndSettle();
}

/// How many of the pad's four dots are filled.
int dots(WidgetTester tester) => tester
    .widgetList<AnimatedContainer>(
      find.descendant(of: find.byType(SignInScreen), matching: find.byType(AnimatedContainer)),
    )
    .where((dot) => dot.constraints?.maxWidth == 16)
    .length;

/// A screen with one button that opens [box] as a dialog; what the dialog closed with lands in [got].
Future<List<Object?>> pumpBox(WidgetTester tester, Widget box) async {
  final got = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async => got.add(await showDialog<Object?>(context: context, builder: (_) => box)),
              child: const Text('Ask'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ask'));
  await tester.pumpAndSettle();
  return got;
}

/// The hub and the api of a screen that asks for a PIN in a box.
(Hub, PosApi) terminalFor({bool? auto = true}) {
  final hub = Hub()..pinAuto = auto;
  final api = PosApi(
    Settings(device: 't1', endpoints: ['http://hub:8000']),
    client: MockClient(hub.handle),
  );
  return (hub, api);
}

ApprovalDialog approval(PosApi api) => ApprovalDialog(api: api, device: 't1', orderId: 'o1', what: 'This discount');

/// Types [text] into the box in one go, as a paste does and as a test's keyboard does.
Future<void> type(WidgetTester tester, String text, {Key box = pinBox}) async {
  await tester.enterText(find.byKey(box), text);
  await tester.pumpAndSettle();
}

/// Types [text] into the box a key at a time, [gap] apart on the clock the box reads.
Future<void> keys(WidgetTester tester, String text, Duration gap, {Key box = pinBox}) async {
  for (final key in text.split('')) {
    clock = clock.add(gap);
    final field = tester.widget<TextField>(find.byKey(box));
    await tester.enterText(find.byKey(box), '${field.controller!.text}$key');
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// The time the boxes read, which a test moves.
DateTime clock = DateTime(2026, 11, 28, 18);

String boxText(WidgetTester tester, {Key box = pinBox}) => tester.widget<TextField>(find.byKey(box)).controller!.text;
String? boxError(WidgetTester tester, {Key box = pinBox}) =>
    tester.widget<TextField>(find.byKey(box)).decoration!.errorText;
bool boxHasKeyboard(WidgetTester tester, {Key box = pinBox}) =>
    tester.widget<TextField>(find.byKey(box)).focusNode!.hasFocus;

void main() {
  setUp(() {
    clock = DateTime(2026, 11, 28, 18);
    PinPrompt.now = () => clock;
  });
  tearDown(() => PinPrompt.now = DateTime.now);

  group('the sign-in pad', () {
    testWidgets('on: the fourth digit signs in, and nothing else is there to press', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      expect(find.byKey(pinOk), findsNothing);
      expect(find.text('Enter your PIN'), findsOneWidget);

      await tapKeys(tester, '111');
      expect(pad.hub.pins, isEmpty, reason: 'three digits are not a PIN yet');
      expect(dots(tester), 3);
      await tapKeys(tester, '1');
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('on: a wrong PIN empties the dots and says so, and the next try is tapped at once', (tester) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await tapKeys(tester, '1234');
      expect(pad.hub.pins, ['1234']);
      expect(pad.session.staff, isNull);
      expect(dots(tester), 0);
      expect(find.text('Wrong PIN'), findsOneWidget);

      await tapKeys(tester, '1');
      expect(find.text('Wrong PIN'), findsNothing, reason: 'the first digit of the next try clears the words');
      await tapKeys(tester, '111');
      expect(pad.hub.pins, ['1234', '1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('off: the PIN waits for OK, which is there only then', (tester) async {
      final pad = Pad(auto: false);
      await pumpPad(tester, pad);
      expect(find.text('Enter your PIN, then OK'), findsOneWidget);
      FilledButton ok() => tester.widget<FilledButton>(find.byKey(pinOk));
      expect(ok().onPressed, isNull, reason: 'nothing to send yet');

      await tapKeys(tester, '111');
      expect(ok().onPressed, isNull);
      await tapKeys(tester, '1');
      expect(pad.hub.pins, isEmpty, reason: 'four digits are not sent by themselves');
      expect(dots(tester), 4);
      expect(ok().onPressed, isNotNull);

      // a fifth digit is not part of a PIN, and a digit taken back leaves nothing to send
      await tapKeys(tester, '9');
      expect(dots(tester), 4);
      await tapKeys(tester, '⌫');
      expect(dots(tester), 3);
      expect(ok().onPressed, isNull);
      await tapKeys(tester, '1');

      await tapOk(tester);
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('off: a wrong PIN empties the dots after OK, and the next try is tapped at once', (tester) async {
      final pad = Pad(auto: false);
      await pumpPad(tester, pad);
      await tapKeys(tester, '1234');
      await tapOk(tester);
      expect(pad.hub.pins, ['1234']);
      expect(pad.session.staff, isNull);
      expect(dots(tester), 0);
      expect(find.text('Wrong PIN'), findsOneWidget);

      await tapKeys(tester, '1111');
      await tapOk(tester);
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('off: the time clock on the pad waits for OK too', (tester) async {
      final pad = Pad(auto: false);
      pad.hub.timeClock = clockOn();
      await pumpPad(tester, pad);
      await tester.tap(find.byKey(const ValueKey('time-clock')));
      await tester.pumpAndSettle();
      await tapKeys(tester, '1111');
      expect(find.byKey(const ValueKey('clock-card')), findsNothing);
      await tapOk(tester);
      expect(find.byKey(const ValueKey('clock-card')), findsOneWidget);
      expect(pad.session.staff, isNull, reason: 'the clock signs nobody in');
    });

    testWidgets('a hub older than the switch: the fourth digit signs in, as it always did', (tester) async {
      final pad = Pad(auto: null);
      await pumpPad(tester, pad);
      expect(find.byKey(pinOk), findsNothing);
      await tapKeys(tester, '1111');
      expect(pad.session.staff?.name, 'Amy');
    });

    testWidgets('turned off at another screen while the pad is up: OK comes, and goes when it is on again', (
      tester,
    ) async {
      final pad = Pad();
      await pumpPad(tester, pad);
      await tapKeys(tester, '11');
      pad.hub.pinAuto = false;
      await pad.api.readPinAuto(); // what the hub's word that a setting changed makes the pad do
      await tester.pumpAndSettle();
      expect(find.byKey(pinOk), findsOneWidget);
      await tapKeys(tester, '11');
      expect(pad.hub.pins, isEmpty);

      // on again with a whole PIN waiting for an OK that is gone: it is sent, as on its last digit
      pad.hub.pinAuto = true;
      await pad.api.readPinAuto();
      await tester.pumpAndSettle();
      expect(find.byKey(pinOk), findsNothing);
      expect(pad.hub.pins, ['1111']);
      expect(pad.session.staff?.name, 'Amy');
    });

    test('with no hub answering, a screen stands the way the location last had it', () async {
      final dir = await Directory.systemTemp.createTemp('pos_pin_auto');
      addTearDown(() => dir.delete(recursive: true));
      final cache = await ReadCache.open(dir);
      final settings = Settings(device: 't1', endpoints: const ['http://hub:8000']);
      final hub = Hub()..pinAuto = false;
      expect(await PosApi(settings, client: MockClient(hub.handle), cache: cache).readPinAuto(), isFalse);

      // the app starts again with nothing answering: off, from what was read last
      final down = MockClient((_) async => throw const SocketException('down'));
      final away = PosApi(settings, client: down, timeout: const Duration(milliseconds: 50), cache: cache);
      expect(away.pinAuto.value, isTrue, reason: 'until anything is read');
      expect(await away.readPinAuto(), isFalse);

      // and a screen that never read anything sends a PIN on its last digit, as it always did
      final fresh = PosApi(settings, client: down, timeout: const Duration(milliseconds: 50));
      expect(await fresh.readPinAuto(), isTrue);
    });

    for (final (name, size) in const [('a small phone', Size(320, 568)), ('a phone', Size(390, 844))]) {
      testWidgets('off, on $name: the pad and its OK fit the width, and OK is reached', (tester) async {
        final pad = Pad(auto: false);
        await pumpPad(tester, pad, size: size);
        expect(tester.takeException(), isNull);
        await tapKeys(tester, '1111');
        await tester.ensureVisible(find.byKey(pinOk));
        await tester.pumpAndSettle();
        final ok = tester.getRect(find.byKey(pinOk));
        expect(ok.left >= 0 && ok.right <= size.width, isTrue, reason: 'OK is inside the screen: $ok');
        await tapOk(tester);
        expect(pad.session.staff?.name, 'Amy');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group("a manager's approval on a check", () {
    testWidgets('on: the fourth digit approves, and the box has no button for it', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, approval(api));
      expect(find.byKey(approveButton), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      expect(boxHasKeyboard(tester), isTrue);

      await keys(tester, '999', const Duration(milliseconds: 300));
      expect(hub.pins, isEmpty, reason: 'three digits are not a PIN yet');
      expect(got, isEmpty);
      await keys(tester, '9', const Duration(milliseconds: 300));
      expect(hub.pins, ['9999']);
      expect(got, ['tok-o1']);
      expect(find.byKey(pinBox), findsNothing);
    });

    testWidgets('on: a wrong PIN empties the box and says so, and the next try is typed at once', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, approval(api));
      await type(tester, '1111'); // Amy, a server: not hers to approve
      expect(hub.pins, ['1111']);
      expect((boxText(tester), boxError(tester)), ('', 'Only a manager can approve this'));
      expect(boxHasKeyboard(tester), isTrue, reason: 'no tap on the box before the next try');
      expect(got, isEmpty);

      await type(tester, '9');
      expect(boxError(tester), isNull, reason: 'the first digit of the next try clears the words');
      await type(tester, '9999');
      expect(got, ['tok-o1']);
    });

    testWidgets('on: the box takes digits only, and no more of them than a PIN has', (tester) async {
      final (hub, api) = terminalFor();
      await pumpBox(tester, approval(api));
      await type(tester, 'ab1 2');
      expect(boxText(tester), '12');
      expect(hub.pins, isEmpty);
      final field = tester.widget<TextField>(find.byKey(pinBox));
      expect(field.inputFormatters!.whereType<LengthLimitingTextInputFormatter>().single.maxLength, 4);
      expect(field.obscureText, isTrue);
    });

    testWidgets('off: four digits wait for Approve', (tester) async {
      final (hub, api) = terminalFor(auto: false);
      final got = await pumpBox(tester, approval(api));
      await type(tester, '9999');
      expect(hub.pins, isEmpty);
      expect(got, isEmpty);
      await tester.tap(find.byKey(approveButton));
      await tester.pumpAndSettle();
      expect(hub.pins, ['9999']);
      expect(got, ['tok-o1']);
    });

    testWidgets('off: Enter sends it too, and a wrong PIN leaves the keyboard in the emptied box', (tester) async {
      final (hub, api) = terminalFor(auto: false);
      final got = await pumpBox(tester, approval(api));
      await type(tester, '1111');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(hub.pins, ['1111']);
      expect((boxText(tester), boxError(tester)), ('', 'Only a manager can approve this'));
      expect(boxHasKeyboard(tester), isTrue);

      // and after the button, which took the keyboard's focus when it was tapped
      await type(tester, '1234');
      await tester.tap(find.byKey(approveButton));
      await tester.pumpAndSettle();
      expect((boxText(tester), boxHasKeyboard(tester)), ('', true));

      await type(tester, '9999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(got, ['tok-o1']);
    });

    testWidgets('turned off while the box is open: its button comes back', (tester) async {
      final (hub, api) = terminalFor();
      await pumpBox(tester, approval(api));
      expect(find.byKey(approveButton), findsNothing);
      hub.pinAuto = false;
      await api.readPinAuto();
      await tester.pumpAndSettle();
      expect(find.byKey(approveButton), findsOneWidget);
    });

    testWidgets('the box asks the hub as it opens, so a switch flipped at another screen is followed', (tester) async {
      final (hub, api) = terminalFor(auto: false);
      expect(api.pinAuto.value, isTrue, reason: 'this screen has not heard yet');
      await pumpBox(tester, approval(api));
      expect(api.pinAuto.value, isFalse);
      expect(find.byKey(approveButton), findsOneWidget);
      expect(hub.requests.where((r) => r.contains('/settings/pin_entry')), hasLength(1));
    });
  });

  group('a session for the back office', () {
    ManagerPinDialog box(PosApi api) =>
        ManagerPinDialog(api: api, device: 't1', action: 'Open location settings', what: 'change the settings');

    testWidgets('on: the fourth digit opens it', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, box(api));
      expect(find.text('Open location settings'), findsNothing);
      await tester.enterText(find.byType(TextField), '9999');
      await tester.pumpAndSettle();
      expect(hub.pins, ['9999']);
      expect(got, ['tok-admin']);
    });

    testWidgets('on: a wrong PIN empties the box for the next try', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, box(api));
      await tester.enterText(find.byType(TextField), '1111');
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '');
      expect(field.decoration!.errorText, 'Only a manager can change the settings');
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.enterText(find.byType(TextField), '9999');
      await tester.pumpAndSettle();
      expect(hub.pins, ['1111', '9999']);
      expect(got, ['tok-admin']);
    });

    testWidgets('off: it waits for its button', (tester) async {
      final (hub, api) = terminalFor(auto: false);
      final got = await pumpBox(tester, box(api));
      await tester.enterText(find.byType(TextField), '9999');
      await tester.pumpAndSettle();
      expect(hub.pins, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Open location settings'));
      await tester.pumpAndSettle();
      expect(hub.pins, ['9999']);
      expect(got, ['tok-admin']);
    });
  });

  group('the time clock from inside the POS', () {
    const clockPin = ValueKey('clock-pin');
    const clockOpen = ValueKey('clock-open');

    testWidgets("on: the fourth digit opens the person's card", (tester) async {
      final (hub, api) = terminalFor();
      hub.timeClock = clockOn();
      await pumpBox(tester, TimeClockDialog(api: api, device: 't1'));
      expect(find.byKey(clockOpen), findsNothing);
      await type(tester, '1111', box: clockPin);
      expect(find.byType(TimeClockCard), findsOneWidget);
      expect(find.byKey(clockPin), findsNothing);
    });

    testWidgets('on: a wrong PIN empties the box for the next try', (tester) async {
      final (hub, api) = terminalFor();
      hub.timeClock = clockOn();
      await pumpBox(tester, TimeClockDialog(api: api, device: 't1'));
      await type(tester, '7777', box: clockPin);
      expect((boxText(tester, box: clockPin), boxError(tester, box: clockPin)), ('', 'Wrong PIN'));
      expect(boxHasKeyboard(tester, box: clockPin), isTrue);
      await type(tester, '1111', box: clockPin);
      expect(find.byType(TimeClockCard), findsOneWidget);
    });

    testWidgets('off: it waits for Open', (tester) async {
      final (hub, api) = terminalFor(auto: false);
      hub.timeClock = clockOn();
      await pumpBox(tester, TimeClockDialog(api: api, device: 't1'));
      await type(tester, '1111', box: clockPin);
      expect(find.byType(TimeClockCard), findsNothing);
      await tester.tap(find.byKey(clockOpen));
      await tester.pumpAndSettle();
      expect(find.byType(TimeClockCard), findsOneWidget);
    });
  });

  group('a badge held to the reader while a box asks for a PIN', () {
    // a reader types a tag's id and Enter with a few milliseconds between the keys (tags.dart)
    const readerPace = Duration(milliseconds: 8);

    // ids as readers type them: digits alone, and the letters and digits of most tags (the letters never
    // reach a box that takes digits only, and the tag is one all the same)
    for (final (auto, id) in [
      for (final auto in [true, false])
        for (final id in ['0012345678', '04A1B2C3D4E5F6', 'AB12CDEF']) (auto, id),
    ]) {
      testWidgets('${auto ? 'on' : 'off'}: tag $id is not a PIN, and nothing is sent', (tester) async {
        final (hub, api) = terminalFor(auto: auto);
        final got = await pumpBox(tester, approval(api));
        await keys(tester, id, readerPace);
        clock = clock.add(readerPace);
        await tester.testTextInput.receiveAction(TextInputAction.done); // the Enter that ends the tag
        await tester.pumpAndSettle();
        expect(hub.pins, isEmpty, reason: 'a tag is not a wrong PIN');
        expect((boxText(tester), boxError(tester)), ('', null));
        expect(got, isEmpty);

        // and the manager's own PIN, typed after it, is taken as ever
        clock = clock.add(const Duration(seconds: 2));
        await keys(tester, '9999', const Duration(milliseconds: 250));
        if (!auto) {
          clock = clock.add(const Duration(milliseconds: 400));
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }
        expect(hub.pins, ['9999']);
        expect(got, ['tok-o1']);
      });
    }

    testWidgets('on: quick fingers are not a reader', (tester) async {
      final (hub, api) = terminalFor();
      final got = await pumpBox(tester, approval(api));
      await keys(tester, '9999', const Duration(milliseconds: 90));
      expect(hub.pins, ['9999']);
      expect(got, ['tok-o1']);
    });
  });

  group('the switch on Location settings', () {
    bool on(WidgetTester tester) => tester.widget<SwitchListTile>(find.byKey(autoSwitch)).value;

    testWidgets('stands under Staff and PINs, on to start, and waits for Save', (tester) async {
      final t = await pumpLocation(tester);
      await bringUp(tester, 'pin-auto');
      expect(on(tester), isTrue);
      expect(find.text('Auto-confirm PINs'), findsOneWidget);
      expect(
        find.text('A PIN is taken the moment its fourth digit is typed, with nothing more to tap'),
        findsOneWidget,
      );
      final staff = tester.getRect(find.byKey(const ValueKey('staff-list')));
      final row = tester.getRect(find.byKey(autoSwitch));
      final powers = tester.getRect(find.byKey(const ValueKey('powers')));
      expect(staff.bottom <= row.top && row.bottom <= powers.top, isTrue);

      await tester.tap(find.byKey(autoSwitch));
      await tester.pumpAndSettle();
      expect(on(tester), isFalse);
      expect(find.text('A PIN waits for OK after its fourth digit'), findsOneWidget);
      expect((t.hub.pinAuto, t.hub.pinAutoAuth), (true, null), reason: 'nothing is sent before Save');
      expect(t.api.pinAuto.value, isTrue);
      expect(saveWaiting(tester), 'Not saved: auto-confirm');

      await saveLocation(tester);
      expect((t.hub.pinAuto, t.hub.pinAutoAuth), (false, 'Bearer tok-admin'));
      expect(t.api.pinAuto.value, isFalse, reason: 'this screen follows at once');
      expect(find.text('Auto-confirm saved'), findsOneWidget);
      expect(saveWaiting(tester), isNull);

      // and back on
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.byKey(autoSwitch));
      await tester.pumpAndSettle();
      await saveLocation(tester);
      expect((t.hub.pinAuto, t.api.pinAuto.value), (true, true));
      await stop(tester);
    });

    testWidgets('put back as it was, nothing waits', (tester) async {
      await pumpLocation(tester);
      await bringUp(tester, 'pin-auto');
      await tester.tap(find.byKey(autoSwitch));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(autoSwitch));
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), isNull);
      await stop(tester);
    });

    testWidgets('a hub older than the switch has none to flip', (tester) async {
      await pumpLocation(tester, setUp: (hub) => hub.pinAuto = null);
      await bringUp(tester, 'pin-auto');
      expect(on(tester), isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(autoSwitch)).onChanged, isNull);
      expect(find.text('The hub has not answered about auto-confirm (an older hub: update it)'), findsOneWidget);
      await stop(tester);
    });

    for (final (name, size) in const [('a small phone', Size(320, 568)), ('a phone', Size(390, 844))]) {
      testWidgets('reads whole on $name', (tester) async {
        await pumpLocation(tester);
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await bringUp(tester, 'pin-auto');
        expect(find.text('Auto-confirm PINs'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    test('the search of Location finds it by what people call it', () {
      final entry = locationSettings.singleWhere((e) => e.row == 'pin-auto');
      expect(entry.title, 'Auto-confirm PINs');
      for (final word in ['passcode', 'unlock', 'ok', 'confirm']) {
        expect(entry.also.split(' '), contains(word));
      }
    });
  });
}
