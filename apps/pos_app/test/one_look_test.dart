// One job, one look (docs/one-look.md). The owner, 2026-12-01: "Keep the interface language the same through
// out the whole pos." A thing the app does in many places is done with one widget, so it looks and answers
// the same wherever it is met:
//
// - a screen comes in with `PosPageRoute`, whichever screen opened it;
// - a screen that is reading shows the app's loading mark, not a ring of the toolkit's;
// - a PIN is tapped on keys of one make, on the sign-in pad and in every box that asks for one, and the
//   erase key is drawn;
// - a picked button is lit, with no tick;
// - a report is a page of cards, with one card, one heading and one bar for every report;
// - what the menu editor has open is a page of the same cards, and its list has rows of one make;
// - a place with nothing in it says so in its middle, and a phone's pane comes up over its list, each
//   with one widget;
// - the sign-in screen asks for the PIN once.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/pad_key.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/prep_list_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/span_report.dart' show SpanReading;
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';

import 'hub.dart';

/// The files of the app whose code has [words] in it, by their path from the app's folder.
List<String> filesWith(Pattern words) => [
  for (final entry in Directory('lib').listSync(recursive: true))
    if (entry is File && entry.path.endsWith('.dart') && entry.readAsStringSync().contains(words))
      entry.path.replaceAll(r'\', '/'),
]..sort();

const pinBox = ValueKey('approval-pin');

/// A device with the app's own look, light or dark: a look is tested in the theme the devices show.
class Device {
  Device({bool? auto = true}) {
    hub.pinAuto = auto;
  }

  final hub = Hub();
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
  late final api = PosApi(settings, client: MockClient(hub.handle));
  late final session = Session(api);
}

Future<void> pumpSignIn(
  WidgetTester tester,
  Device device, {
  Size size = const Size(900, 760),
  ThemeData? theme,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? PosTheme.light(),
      home: SignInScreen(session: device.session, settings: device.settings, camera: NoCamera()),
    ),
  );
  await tester.pumpAndSettle();
}

/// A box that asks for a PIN, open over a screen. [send] takes what was typed, as whoever asks would.
Future<void> pumpBox(
  WidgetTester tester,
  Device device, {
  required Future<String?> Function(String pin) send,
  Size size = const Size(900, 760),
  ThemeData? theme,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? PosTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => PinPrompt(
                  api: device.api,
                  title: 'Manager approval',
                  action: 'Approve',
                  boxKey: pinBox,
                  send: send,
                ),
              ),
              child: const Text('Ask'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ask'));
  await tester.pumpAndSettle();
}

/// The pad's key that says [label] ('⌫' is the erase key, which is drawn).
Finder padKey(String label) => find.byWidgetPredicate((widget) => widget is PadKey && widget.label == label);

/// What a key looks like at rest, whatever its size: its make, its colours, its edge, and how round it is
/// for its height.
({Type make, Color? ground, Color? ink, BorderSide? edge, double roundFor}) lookOf(WidgetTester tester, String label) {
  final button = tester.widget<ButtonStyleButton>(
    find.descendant(of: padKey(label), matching: find.bySubtype<ButtonStyleButton>()),
  );
  final style = button.style!;
  final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
  final radius = (shape.borderRadius as BorderRadius).topLeft.x;
  return (
    make: button.runtimeType,
    ground: style.backgroundColor!.resolve({}),
    ink: style.foregroundColor!.resolve({}),
    edge: style.side?.resolve({}),
    roundFor: radius / tester.getSize(padKey(label)).height,
  );
}

const padLabels = ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'C', '0', '⌫'];

void main() {
  group('a screen comes in one way', () {
    test('nothing in lib/ pushes a screen with the plain route', () {
      expect(
        filesWith('MaterialPageRoute'),
        isEmpty,
        reason: 'push a screen with PosPageRoute (lib/screens/theme.dart): every screen comes in the same way',
      );
    });

    testWidgets('a pushed screen fades in on its way, and is all there when the move ends', (tester) async {
      // (where it comes from, a row or a button that was touched, is motion_test.dart's to measure)
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(PosPageRoute<void>(builder: (_) => const Scaffold(body: Text('The report')))),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: find.text('The report'), matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1), reason: 'on its way in');
      await tester.pumpAndSettle();
      expect(find.text('The report'), findsOneWidget);
      expect(find.text('Open'), findsNothing);
    });

    testWidgets('on a device set to reduce motion it is there at once, and nothing moves', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(PosPageRoute<void>(builder: (_) => const Scaffold(body: Text('The report')))),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      final at = tester.getTopLeft(find.text('The report'));
      expect(
        find.ancestor(of: find.text('The report'), matching: find.byType(SlideTransition)),
        findsNothing,
        reason: 'no slide is built for it',
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('The report')), at);
    });
  });

  group('a screen that is reading', () {
    test('no screen in lib/ centres a ring of the toolkit: only the camera and a video do, over black', () {
      expect(
        filesWith('Center(child: CircularProgressIndicator('),
        ['lib/camera.dart', 'lib/screens/text_video.dart'],
        reason:
            'a screen that is reading shows ExpressiveLoadingIndicator (lib/screens/expressive.dart); a ring '
            'is for the small wait inside a busy button or row',
      );
    });

    testWidgets('shows the app\'s loading mark until the hub has answered', (tester) async {
      final hub = Hub();
      final answer = Completer<void>();
      final api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000']),
        client: MockClient((request) async {
          await answer.future;
          return hub.handle(request);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: PrepListScreen(api: api, day: '2026-12-05', heading: 'Tomorrow'),
        ),
      );
      await tester.pump();
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      answer.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
    });

    // On the restaurant's network a page is there after a hundredth of a second or a few: the mark that stood until
    // then was a blink at every page that was opened (docs/nothing-shifts.md, "How a screen opens").
    for (final still in [false, true]) {
      testWidgets(
        'its mark comes up only when the wait lasts${still ? ', on a device set to reduce motion too' : ''}',
        (tester) async {
          if (still) {
            tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
              disableAnimations: true,
            );
            addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
          }
          await tester.pumpWidget(
            MaterialApp(
              theme: PosTheme.light(),
              home: const Scaffold(body: SpanReading(prefix: 'sales', many: true)),
            ),
          );
          // how much of [what] is seen: 0 is nothing, 1 is all of it
          double seen(Finder what) => [
            for (final fade in tester.widgetList<FadeTransition>(
              find.ancestor(of: what, matching: find.byType(FadeTransition)),
            ))
              fade.opacity.value,
          ].fold(1, (all, one) => all * one);
          final mark = find.byType(AnimatedBuilder).last, words = find.text('Adding up the days');
          final room = tester.getRect(find.byType(ExpressiveLoadingIndicator)), at = tester.getRect(words);
          expect((seen(mark), seen(words)), (0, 0));
          await tester.pump(const Duration(milliseconds: 200));
          expect((seen(mark), seen(words)), (0, 0));
          await tester.pump(const Duration(milliseconds: 180));
          expect((seen(mark), seen(words)), (1, 1));
          // (it had its room all the time)
          expect((tester.getRect(find.byType(ExpressiveLoadingIndicator)), tester.getRect(words)), (room, at));
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  });

  group('a PIN is tapped on keys of one make', () {
    for (final (name, theme) in [('light', PosTheme.light()), ('dark', PosTheme.dark())]) {
      testWidgets('$name: the sign-in pad and a box that asks for a PIN have the same twelve keys', (tester) async {
        await pumpSignIn(tester, Device(), theme: theme);
        expect(find.byType(PadKey), findsNWidgets(12));
        final onPad = {for (final label in padLabels) label: lookOf(tester, label)};
        // a digit is a filled pill; C and the erase key are outlined ones, C in the red of taking it all back
        expect(onPad['5']!.make, isNot(onPad['C']!.make));
        expect(onPad['5']!.roundFor, 0.5, reason: 'a pill: as round as it is high');
        expect(onPad['C']!.edge, isNotNull);
        expect(onPad['C']!.ground, isNot(onPad['⌫']!.ground));
        expect(tester.getSize(padKey('5')), const Size(76, 62));

        await pumpBox(tester, Device(), send: (_) async => null, theme: theme);
        expect(find.byType(PadKey), findsNWidgets(12));
        for (final label in padLabels) {
          expect(lookOf(tester, label), onPad[label], reason: 'the key $label');
        }
        // a little lower in the box; the same key all the same
        expect(tester.getSize(padKey('5')).height, 52);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      });
    }

    testWidgets('the erase key is drawn on both, and named for a screen reader', (tester) async {
      await pumpSignIn(tester, Device());
      Finder drawn() => find.descendant(of: padKey('⌫'), matching: find.byIcon(Icons.backspace_outlined));
      expect(drawn(), findsOneWidget);
      expect(tester.widget<Icon>(drawn()).semanticLabel, 'Erase');
      expect(find.text('⌫'), findsNothing, reason: 'typed as a character it came from whatever font had one');

      await pumpBox(tester, Device(), send: (_) async => null);
      expect(drawn(), findsOneWidget);
      expect(tester.widget<Icon>(drawn()).semanticLabel, 'Erase');
      expect(find.text('⌫'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('a key under a finger gives a little and squares its corners, on both', (tester) async {
      for (final open in [
        () => pumpSignIn(tester, Device()),
        () => pumpBox(tester, Device(), send: (_) async => null),
      ]) {
        await open();
        final finger = await tester.startGesture(tester.getCenter(padKey('7')));
        await tester.pump(const Duration(milliseconds: 60));
        final scale = tester.widget<AnimatedScale>(
          find.descendant(of: padKey('7'), matching: find.byType(AnimatedScale)),
        );
        expect(scale.scale, 0.92);
        final button = tester.widget<ButtonStyleButton>(
          find.descendant(of: padKey('7'), matching: find.bySubtype<ButtonStyleButton>()),
        );
        final rest = button.style!.shape!.resolve({})! as RoundedRectangleBorder;
        final pressed = button.style!.shape!.resolve({WidgetState.pressed})! as RoundedRectangleBorder;
        expect(
          (pressed.borderRadius as BorderRadius).topLeft.x,
          lessThan((rest.borderRadius as BorderRadius).topLeft.x),
        );
        await finger.up();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('in a box the keys type into it, the keyboard stays in it, and Tab passes the pad by', (tester) async {
      final sent = <String>[];
      await pumpBox(
        tester,
        Device(),
        send: (pin) async {
          sent.add(pin);
          return 'Wrong PIN';
        },
      );
      TextField box() => tester.widget<TextField>(find.byKey(pinBox));
      expect(box().focusNode!.hasFocus, isTrue);

      await tester.tap(padKey('1'));
      await tester.pump();
      await tester.tap(padKey('9'));
      await tester.pump();
      await tester.tap(padKey('⌫'));
      await tester.pump();
      expect(box().controller!.text, '1');
      await tester.tap(padKey('C'));
      await tester.pump();
      expect(box().controller!.text, '');
      expect(box().focusNode!.hasFocus, isTrue, reason: 'the pad took no focus: a keyboard still types here');

      // Tab leaves the box for Cancel, not for a key of the pad
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus!.context!;
      bool within(Finder finder) => finder.evaluate().any((element) {
        var inside = false;
        focused.visitAncestorElements((ancestor) {
          inside = ancestor == element;
          return !inside;
        });
        return inside || element == focused;
      });
      expect(within(find.byType(PadKey)), isFalse);
      expect(within(find.widgetWithText(TextButton, 'Cancel')), isTrue);

      // the fourth digit sends it; refused, the keys are there for the next try
      for (final digit in '2468'.split('')) {
        await tester.tap(padKey(digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(sent, ['2468']);
      expect(find.text('Wrong PIN'), findsOneWidget);
      expect(box().controller!.text, '');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('while a PIN is being sent the box\'s keys take no tap, as the pad\'s do not', (tester) async {
      final answer = Completer<String?>();
      final sent = <String>[];
      await pumpBox(
        tester,
        Device(),
        send: (pin) {
          sent.add(pin);
          return answer.future;
        },
      );
      for (final digit in '1357'.split('')) {
        await tester.tap(padKey(digit));
        await tester.pump();
      }
      expect(sent, ['1357']);
      for (final label in padLabels) {
        expect(tester.widget<PadKey>(padKey(label)).onTap, isNull, reason: 'the key $label, while it is sent');
      }
      await tester.tap(padKey('2'));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(pinBox)).controller!.text, '1357');

      answer.complete('Wrong PIN');
      await tester.pumpAndSettle();
      for (final label in padLabels) {
        expect(tester.widget<PadKey>(padKey(label)).onTap, isNotNull, reason: 'the key $label, after');
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('the box is no bigger for its keys: twelve of them fit a small phone with large type', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final device = Device();
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => PinPrompt(
                    api: device.api,
                    title: 'Manager approval',
                    action: 'Approve',
                    boxKey: pinBox,
                    send: (_) async => null,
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
      expect(tester.takeException(), isNull);
      expect(find.byType(PadKey), findsNWidgets(12));
      for (final label in padLabels) {
        expect(tester.getSize(padKey(label)).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(padKey(label)).width, greaterThan(60));
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });

  group('a picked button is lit, with no tick', () {
    test('the theme ticks no picked button, light or dark', () {
      expect(PosTheme.light().chipTheme.showCheckmark, isFalse);
      expect(PosTheme.dark().chipTheme.showCheckmark, isFalse);
    });

    test('and nothing in lib/ asks for a tick of its own', () {
      expect(
        filesWith(RegExp(r'showCheckmark:\s*true|checkmarkColor:')),
        isEmpty,
        reason: 'a picked button is highlighted as the theme has it: no tick, no colour of its own',
      );
    });

    test('and none is lit in a colour of its own: the theme says what lit looks like', () {
      // (the role of a person was the one that did: solid where every other picked button is the light of the theme)
      expect(filesWith('selectedColor:'), [
        'lib/screens/print_layouts_dialogs.dart', // a row of a list that is picked, in the same two colours
        'lib/screens/theme.dart',
      ]);
    });

    test('nor does a pair of the toolkit\'s joined buttons: each one in lib/ is told to show none', () {
      // (left to itself a SegmentedButton puts a tick on the picked one, and is wider for it)
      for (final file in filesWith('SegmentedButton<')) {
        final code = File(file).readAsStringSync();
        expect(
          'showSelectedIcon: false'.allMatches(code).length,
          'SegmentedButton<'.allMatches(code).length,
          reason: '$file: pass showSelectedIcon: false, or use ExpressiveButtonGroup (lib/screens/expressive.dart)',
        );
      }
    });

    test('a switch that is on has no tick on its thumb, light or dark', () {
      for (final theme in [PosTheme.light(), PosTheme.dark()]) {
        expect(theme.switchTheme.thumbIcon?.resolve({WidgetState.selected}), isNull);
      }
      expect(filesWith('thumbIcon:'), isEmpty, reason: 'a switch that is on is lit; none has a mark of its own');
    });

    test('nothing in lib/ is a tick box or a ticked line of a menu', () {
      expect(
        filesWith(RegExp(r'\bCheckbox(ListTile)?\(|\bCheckedPopupMenuItem\b')),
        isEmpty,
        reason: 'on or off is a switch, a pick is a lit button, and a line of a menu says what a tap on it does',
      );
    });

    test('a tick says that something is done, never that it is picked: every file that draws one is listed', () {
      // A tick drawn anywhere new fails here until its file is added: the moment to ask which of the two it
      // says. Picked is lit. Done (paid, made, saved, copied, printed, clocked in) is what is counted here,
      // with the buttons whose tap finishes something (Close, Bump all, keep what was typed).
      const done = {
        'lib/screens/day_report_screen.dart': 1, // every check of the day is closed
        'lib/screens/guest_display_screen.dart': 1, // paid in full
        'lib/screens/hub_keys/card.dart': 3, // a key is set, a way in is ready, a try went well
        'lib/screens/hub_keys/key_dialog.dart': 1, // copied
        'lib/screens/kitchen_screen.dart': 5, // made, everything made, Bump
        'lib/screens/menu_editor/saving.dart': 1, // the menu checks out
        'lib/screens/menu_editor/view.dart': 1, // a menu just saved
        'lib/screens/online_orders_screen.dart': 1, // nothing to look at
        'lib/screens/order/bar.dart': 2, // the button that bumps a check
        'lib/screens/order/view.dart': 1, // the button that closes a check
        'lib/screens/order_details.dart': 1, // the button that keeps a typed note
        'lib/screens/print_log_screen.dart': 1, // printed
        'lib/screens/printers/card.dart': 1, // the button that keeps a typed station
        'lib/screens/sales_screen.dart': 1, // copied
        'lib/screens/signin_screen.dart': 1, // a face signed in
        'lib/screens/time_clock_card.dart': 4, // a punch the hub recorded
        'lib/screens/waste_screen.dart': 1, // nothing wasted
      };
      final tick = RegExp(r'Icons\.(check(?!list)|done)\w*');
      expect({for (final file in filesWith(tick)) file: tick.allMatches(File(file).readAsStringSync()).length}, done);
    });
  });

  group('a report is a page of cards', () {
    // The reports of figures (docs/reports-look.md). A new one is added here.
    const reports = [
      'adjustments',
      'day_report',
      'dishes',
      'guests',
      'kitchen_times',
      'sales',
      'suggestions',
      'time_clock',
      'today',
      'waste',
    ];
    String code(String report) => File('lib/screens/${report}_screen.dart').readAsStringSync();

    test('every report is built of the shared pieces', () {
      for (final report in reports) {
        expect(code(report), contains("import 'report_cards.dart';"), reason: report);
      }
    });

    test('and none has a card, a heading or a rule between parts of its own', () {
      for (final report in reports) {
        expect(
          code(report),
          isNot(contains(RegExp(r'\bCard\(|class _Heading|Divider\(height: 28\)'))),
          reason: '$report: a part is a ReportCard under a ReportHeading',
        );
      }
    });

    test('a bar of a chart is MeterBar: no report, and nothing the reports share, sizes one of its own', () {
      for (final file in [for (final report in reports) '${report}_screen', 'span_report', 'report_cards']) {
        expect(
          File('lib/screens/$file.dart').readAsStringSync(),
          isNot(contains(RegExp(r'FractionallySizedBox|widthFactor|LinearProgressIndicator\(\s*value'))),
          reason: file,
        );
      }
    });
  });

  group('what the menu editor has open is a page of cards', () {
    // The editor's four pages (docs/menu-editor-look.md). A new one is added here.
    const editors = ['item_editor', 'category_editor', 'group_editor', 'words_editor'];
    String code(String part) => File('lib/screens/menu_editor/$part.dart').readAsStringSync();

    test('each is laid out by EditorParts, its parts the cards of a report', () {
      for (final editor in editors) {
        expect(code(editor), contains('EditorParts('), reason: editor);
        expect(code(editor), contains('ReportCard('), reason: editor);
      }
    });

    test('and none has a card, a heading, a rule between parts or a tick box of its own', () {
      for (final part in [...editors, 'blocks', 'parts']) {
        expect(
          code(part),
          isNot(contains(RegExp(r'\bCard\(|\bDivider\(|_heading\(|Checkbox(ListTile)?\('))),
          reason: '$part: a part is a ReportCard under a ReportHeading, and what is picked is lit',
        );
      }
    });

    test('which of its lists is up is said by the app\'s buttons for it, in every part of the editor', () {
      final parts = Directory('lib/screens/menu_editor').listSync().whereType<File>();
      expect(parts, isNotEmpty);
      for (final part in parts) {
        expect(part.readAsStringSync(), isNot(contains('SegmentedButton')), reason: part.path);
      }
    });
  });

  group('an empty place and a pane over its list are each of one make', () {
    test('the texting screen and the menu editor share them: neither keeps one of its own', () {
      expect(filesWith(RegExp(r'class _Middle\b|class _ComesOver\b')), isEmpty);
      for (final screen in ['texts_screen', 'menu_editor']) {
        final code = File('lib/screens/$screen.dart').readAsStringSync();
        expect(code, contains("import 'comes_over.dart';"), reason: screen);
        expect(code, contains("import 'middle_words.dart';"), reason: screen);
      }
    });

    test('the print layout editor\'s paper is over its editor the same way on a phone', () {
      // (the screen is in parts, test/screens_shape_test.dart: what it draws is `print_layouts/view.dart`)
      expect(File('lib/screens/print_layouts/view.dart').readAsStringSync(), contains('ComesOver('));
      final parts = Directory('lib/screens/print_layouts').listSync().whereType<File>();
      expect(parts, isNotEmpty);
      for (final part in [File('lib/screens/print_layouts_screen.dart'), ...parts]) {
        expect(
          part.readAsStringSync(),
          isNot(contains('SegmentedButton')),
          reason: '${part.path}: Edit and Preview are ExpressiveButtonGroup',
        );
      }
    });
  });

  group('a paper that is shown as it will print lies under a printer\'s slot', () {
    test('the print layout editor\'s paper is fed by PaperFeed, keyed by which paper was asked for', () {
      final code = File('lib/screens/print_layouts/preview.dart').readAsStringSync();
      expect(code, contains('PaperFeed('), reason: 'lib/screens/paper_feed.dart: the slot, and the paper coming out');
    });
  });

  group('the sign-in screen asks for the PIN once', () {
    Finder asks() => find.byWidgetPredicate((widget) => widget is Text && (widget.data ?? '').contains('PIN'));
    String hint(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('sign-in-hint'))).data!;

    for (final (name, size) in [('a tablet', const Size(900, 760)), ('a phone', const Size(390, 844))]) {
      testWidgets('on $name: over the dots, and the line under the picture keeps its room for the camera', (
        tester,
      ) async {
        await pumpSignIn(tester, Device(), size: size);
        expect(asks(), findsOneWidget);
        expect(tester.widget<Text>(asks()).data, 'Enter your PIN');
        expect(find.byKey(const ValueKey('pin-prompt')), findsOneWidget);
        expect(hint(tester), '', reason: 'the camera and the time clock have nothing to say');
        // the room of two lines is there all the same, so what the camera says later moves nothing
        expect(tester.getSize(find.byKey(const ValueKey('sign-in-hint-room'))).height, greaterThan(30));
      });
    }

    testWidgets('where a PIN waits for OK, the same line says so', (tester) async {
      await pumpSignIn(tester, Device(auto: false));
      expect(asks(), findsOneWidget);
      expect(tester.widget<Text>(asks()).data, 'Enter your PIN, then OK');
      expect(hint(tester), '');
      expect(find.byKey(const ValueKey('pin-ok')), findsOneWidget);
    });
  });
}
