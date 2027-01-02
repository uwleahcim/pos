import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/faces.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/settings.dart';

import 'hub.dart';

/// A camera that comes up when told, as a phone's does after the screen's first build.
class LateCamera extends EventCamera {
  bool live = false;
  @override
  bool get ready => live;
  @override
  String? error;
  @override
  Widget preview() => const SizedBox();
  @override
  Future<Uint8List?> snap() async => null;

  void up() {
    live = true;
    notifyListeners();
  }

  void fails(String why) {
    error = why;
    notifyListeners();
  }
}

const twoEnrolledOff = {
  'enabled': false,
  'ready': true,
  'active': false,
  'enrolled': 2,
  'model': 'w600k_r50',
  'error': null,
};

Future<Hub> pumpSettings(
  WidgetTester tester, {
  EventCamera? camera,
  bool olderHub = false,
  Map<String, dynamic>? status,
}) async {
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
  final hub = Hub()..faces = !olderHub;
  if (status != null) hub.faceStatus = Map.of(status);
  final api = PosApi(settings, client: MockClient(hub.handle));
  tester.view
    ..physicalSize = const Size(900, 1800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(settings: settings, api: api, camera: camera),
    ),
  );
  await tester.pump(); // the hub's answer
  return hub;
}

/// Settings of a terminal whose hub prints at the counter and at the woks ([at]), and what `/print/test` answers for
/// each.
Future<void> pumpPrinters(
  WidgetTester tester,
  Future<http.Response> Function(String printer) prints, {
  List<String> at = const ['Front', 'Wok'],
}) async {
  tester.view
    ..physicalSize = const Size(900, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
  final api = PosApi(
    settings,
    client: MockClient(
      (request) async => switch (request.url.path) {
        '/print/printers' => http.Response(
          jsonEncode({
            'printers': [
              for (final name in at) {'name': name, 'address': '$name.local:9100', 'dialect': 'escpos'},
            ],
            'direct': true,
          }),
          200,
        ),
        '/print/test' => await prints((jsonDecode(request.body) as Map)['printer'] as String),
        _ => http.Response('{}', 404),
      },
    ),
  );
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(settings: settings, api: api),
    ),
  );
  await tester.pumpAndSettle();
}

String faceLine(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('face-line'))).data!;

void main() {
  test('the status line says what keeps the sign-in screens from looking', () {
    expect(
      FaceStatus.fromJson(twoEnrolledOff).line,
      'Hub ready · 2 enrolled · switched off: no screen looks until the switch is on',
    );
    expect(
      FaceStatus.fromJson({...twoEnrolledOff, 'enabled': true, 'active': true}).line,
      'Hub ready · 2 enrolled · the sign-in screens are looking',
    );
    expect(FaceStatus.fromJson({...twoEnrolledOff, 'enrolled': 0}).line, 'Hub ready, nobody enrolled yet');
    expect(
      FaceStatus.fromJson({...twoEnrolledOff, 'ready': false, 'model': null}).line,
      'The hub has no face models yet (update the hub, or wait while they load)',
    );
    expect(
      FaceStatus.fromJson({...twoEnrolledOff, 'ready': false, 'error': 'no such file'}).line,
      'The hub could not load its face models: no such file',
    );
  });

  group('a test print on every printer', () {
    Future<void> press(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Test print on every printer'));
      await tester.tap(find.text('Test print on every printer'));
      await tester.pumpAndSettle();
    }

    http.Response queued() => http.Response(jsonEncode({'job_id': 'test', 'status': 'queued', 'tickets': 1}), 202);

    testWidgets('says where the demo tickets are queued', (tester) async {
      await pumpPrinters(tester, (_) async => queued());
      await press(tester);
      expect(find.text('Demo ticket queued for Front, Wok'), findsOneWidget);
    });

    testWidgets('says in words what stopped it, and where one is queued all the same', (tester) async {
      http.Response wok() => throw const SocketException('Connection refused', port: 8000);
      var front = queued, back = wok;
      await pumpPrinters(tester, (printer) async => printer == 'Front' ? front() : back());

      await press(tester);
      expect(
        find.text('Demo ticket queued for Front. The hub is not answering: nothing more was printed.'),
        findsOneWidget,
      );

      back = () =>
          http.Response('{"detail": {"error": "no_such_printer", "message": "No printer is called Wok"}}', 404);
      await press(tester);
      expect(find.text('Demo ticket queued for Front. No printer is called Wok'), findsOneWidget);

      // one that the hub took and answered in a way this app cannot read may be printing
      front = () => http.Response('not what this app knows', 200);
      await press(tester);
      expect(
        find.text(
          "The hub's answer could not be read. A demo ticket may still have printed: look before printing again.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('with no printer set says where one is added', (tester) async {
      await pumpPrinters(tester, (_) async => queued(), at: const []);
      await press(tester);
      expect(find.text('No printers set yet: a manager adds them under Location settings › Printers'), findsOneWidget);
    });
  });

  testWidgets('the settings screen says how face sign-in stands, and follows the camera', (tester) async {
    final camera = LateCamera();
    await pumpSettings(tester, camera: camera, status: twoEnrolledOff);
    expect(
      faceLine(tester),
      "Hub ready · 2 enrolled · switched off: no screen looks until the switch is on. This terminal's camera: starting.",
    );
    camera.up();
    await tester.pump();
    expect(faceLine(tester), endsWith("This terminal's camera is up."));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a camera that did not come up says why in words, and what to do about it', (tester) async {
    final camera = LateCamera();
    await pumpSettings(tester, camera: camera, status: twoEnrolledOff);
    for (final (error, says) in const [
      (
        'CameraException(CameraAccessDenied, User denied the camera access request.)',
        "This terminal's camera is off for this app: turn it on in the device's settings.",
      ),
      // (as an iPhone says it under a parent's or a company's rules, and as Android does)
      (
        'CameraException(CameraAccessRestricted, Camera access is restricted.)',
        "This terminal's camera is off for this app: turn it on in the device's settings.",
      ),
      (
        'CameraException(cameraPermission, MediaRecorderCamera permission not granted)',
        "This terminal's camera is off for this app: turn it on in the device's settings.",
      ),
      (PhoneCamera.none, 'This terminal has no camera: PIN only.'),
      ('CameraException(cameraNotReadable, null)', "This terminal's camera did not come up: another app may have it."),
    ]) {
      camera.fails(error);
      await tester.pump();
      expect(faceLine(tester), endsWith(says));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an older hub, and a terminal without a camera', (tester) async {
    await pumpSettings(tester, camera: NoCamera(), olderHub: true);
    expect(
      faceLine(tester),
      'Face sign-in could not be read. The hub and this app may be of different versions. '
      'This terminal has no camera: PIN only.',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
