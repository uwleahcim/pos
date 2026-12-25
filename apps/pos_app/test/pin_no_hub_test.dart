import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/discount_sheet.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/pad_key.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';

import 'hub.dart';

/// A manager's PIN while no hub answers (the audit of 2026-12-24, part 5, item 5): the box for an approval on
/// a check (`ApprovalDialog`) and the box for the back office (`ManagerPinDialog`) say "The hub is not
/// answering" in the line where they say "Wrong PIN", the box is emptied for the next try and stays as it
/// is, and nothing is pressed for anybody: a badge reader's Enter sends no PIN.
///
/// The audit read the boxes when a call that nothing answered carried the system's own words. Since then
/// the transport says it in the house words itself (`hubAway`), and the boxes show what it says: these
/// tests hold that, and passed on the boxes as they were.
///
/// The words are measured in the letters a device draws them in (Roboto, from the Flutter SDK's own
/// cache). A test's own letters are squares, each as wide as it is high: in those the 24 letters of "The
/// hub is not answering" are wider than the box on every phone, and take a second line that no device
/// gives them.

/// The device's letters, for every test of this file.
Future<void> deviceLetters() async {
  // (.../bin/cache/artifacts/engine/<platform>/flutter_tester, beside .../artifacts/material_fonts)
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final file = File('${artifacts.path}/material_fonts/Roboto-$weight.ttf');
    if (!file.existsSync()) fail('The Flutter SDK has no ${file.path}: these tests measure words in it.');
    loader.addFont(file.readAsBytes().then((bytes) => ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

typedef Phone = ({String name, Size size, double type});

const usual = (name: 'a phone', size: Size(390, 844), type: 1.0);
const small = (name: 'a small phone with large type', size: Size(320, 568), type: 1.3);

/// A hub that can be taken away, and what it was asked while it was there or not.
class Away {
  final hub = Hub();
  bool away = false;

  /// The hub knows nobody by the PIN that is typed (401), as the real one answers a wrong PIN.
  bool wrong = false;
  final asked = <String>[];
  List<String> endpoints = ['http://hub:8000'];

  late final api = PosApi(
    Settings(device: 't1', endpoints: endpoints),
    client: MockClient((request) async {
      asked.add(request.url.path);
      if (away) throw http.ClientException('Connection refused', request.url);
      if (wrong && (request.url.path == '/approvals' || request.url.path == '/admin/session')) {
        return json({
          'detail': {'error': 'unknown_credential'},
        }, 401);
      }
      return hub.handle(request);
    }),
  );

  /// The PINs that were sent, to a hub or to nobody.
  int get pinsSent => asked.where((path) => path == '/approvals' || path == '/admin/session').length;
}

const boxes = ['an approval on a check', 'the back office'];

Widget boxOf(String which, PosApi api) => which == boxes.first
    ? ApprovalDialog(api: api, device: 't1', orderId: 'o1', what: 'This discount')
    : ManagerPinDialog(api: api, device: 't1');

/// The box open over a screen on [phone], in the app's own look. What it closes with is in the list.
Future<List<Object?>> open(WidgetTester tester, Away a, String which, Phone phone) async {
  tester.view
    ..physicalSize = phone.size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(a.api.dispose);
  final closed = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(phone.type)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                closed.add(await showDialog<Object?>(context: context, builder: (_) => boxOf(which, a.api))),
            child: const Text('Ask'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ask'));
  await tester.pumpAndSettle();
  return closed;
}

final pinBox = find.byType(TextField);

TextField box(WidgetTester tester) => tester.widget<TextField>(pinBox);

Future<void> type(WidgetTester tester, String pin) async {
  await tester.enterText(pinBox, pin);
  await tester.pumpAndSettle();
}

/// Where the box, its keys and Cancel stand, and how large the card of the dialog is.
Map<String, Rect> places(WidgetTester tester) => {
  'the dialog': tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first),
  'the box': tester.getRect(pinBox),
  'the first key': tester.getRect(find.byType(PadKey).first),
  'the last key': tester.getRect(find.byType(PadKey).last),
  'Cancel': tester.getRect(find.text('Cancel')),
};

void main() {
  setUpAll(deviceLetters);
  DateTime clock = DateTime(2026, 12, 25, 18);
  setUp(() {
    clock = DateTime(2026, 12, 25, 18);
    PinPrompt.now = () => clock;
  });
  tearDown(() => PinPrompt.now = DateTime.now);

  for (final which in boxes) {
    for (final phone in <Phone>[usual, small]) {
      group('the PIN box for $which with no hub answering, on ${phone.name}', () {
        testWidgets('says so in the house words, in the line where it says a wrong PIN', (tester) async {
          final a = Away();
          final closed = await open(tester, a, which, phone);
          // a PIN the hub knows nobody by: where the box says so
          a.wrong = true;
          await type(tester, '1234');
          final line = tester.getRect(find.text('Wrong PIN'));
          a.wrong = false;

          a.away = true;
          await type(tester, '9999'); // the manager's own
          expect(a.pinsSent, 2);
          expect(box(tester).decoration!.errorText, hubAway);
          expect(find.text('The hub is not answering'), findsOneWidget);
          final said = tester.getRect(find.text(hubAway));
          expect((said.topLeft, said.height), (line.topLeft, line.height), reason: 'in the one line under the box');
          expect(find.textContaining('Exception'), findsNothing);
          expect(find.textContaining('refused'), findsNothing);
          // the box is still up, empty, with the keyboard in it: the next try is typed at once
          expect(closed, isEmpty);
          expect(box(tester).controller!.text, isEmpty);
          expect(box(tester).focusNode!.hasFocus, isTrue);

          // the words go with the first digit of the next try, and the hub is back for it
          a.away = false;
          await type(tester, '9');
          expect(find.text(hubAway), findsNothing);
          await type(tester, '9999');
          expect(closed, hasLength(1));
          expect(closed.single, isA<String>());
        });

        testWidgets('is as large with those words as with "Wrong PIN" and as with none', (tester) async {
          final a = Away();
          await open(tester, a, which, phone);
          final before = places(tester);
          a.wrong = true;
          await type(tester, '1234');
          expect(find.text('Wrong PIN'), findsOneWidget);
          expect(places(tester), before);
          a
            ..wrong = false
            ..away = true;
          await type(tester, '9999');
          expect(find.text(hubAway), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(places(tester), before, reason: 'the words took the line that was there');
          await type(tester, '9');
          expect(find.text(hubAway), findsNothing);
          expect(places(tester), before, reason: 'and left it there');
        });

        testWidgets('a badge held to the reader sends no PIN, to a hub or to nobody', (tester) async {
          final a = Away()..hub.pinAuto = false; // the location wants a button pressed: Enter would press it
          await open(tester, a, which, phone);
          a.away = true;
          // a reader types a tag's id and Enter with a few milliseconds between the keys (tags.dart)
          for (final key in '04A1B2C3'.split('')) {
            clock = clock.add(const Duration(milliseconds: 8));
            await tester.enterText(pinBox, '${box(tester).controller!.text}$key');
            await tester.pump();
          }
          clock = clock.add(const Duration(milliseconds: 8));
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(a.pinsSent, 0, reason: 'a badge reader\'s Enter presses nothing');
          expect(box(tester).controller!.text, isEmpty);
          expect(box(tester).decoration!.errorText, isNull, reason: 'and nothing is said of a PIN nobody typed');
        });
      });
    }

    testWidgets('the PIN box for $which says what the device itself can cure in its own words', (tester) async {
      // a device that keeps no address to ask is not told that the hub is away
      final a = Away()..endpoints = [];
      await open(tester, a, which, usual);
      await type(tester, '9999');
      expect(box(tester).decoration!.errorText, noHubAddress);
    });
  }
}
