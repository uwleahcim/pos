// What is closed while the hub's answer is on its way does nothing more when the answer comes (audit of
// 2026-11-29, 3.2): no listener told, no camera held, no timer left.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/face_signin.dart';
import 'package:pos_app/push.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'face_signin_test.dart' show FrameCamera, active;

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  group('the face sign-in', () {
    Future<(FaceSignIn, FrameCamera, Session, Completer<void>, List<String>)> faces(
      http.Response Function(http.Request request) answer,
    ) async {
      final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
      final gate = Completer<void>();
      final asked = <String>[];
      final api = PosApi(
        settings,
        client: MockClient((request) async {
          asked.add(request.url.path);
          await gate.future;
          return answer(request);
        }),
      );
      final session = Session(api);
      final camera = FrameCamera();
      return (FaceSignIn(api, settings, camera, session), camera, session, gate, asked);
    }

    test('closed while the hub is asked whether it looks for faces: the camera is not taken', () async {
      final (signIn, camera, _, gate, asked) = await faces(
        (request) => request.url.path == '/faces/status'
            ? http.Response(jsonEncode(active), 200)
            : http.Response('{"detail":"no"}', 404),
      );
      var told = 0;
      signIn.addListener(() => told++);
      signIn.start();
      await settle();
      expect(asked, ['/faces/status']);
      signIn.dispose();
      gate.complete();
      await settle();
      expect(camera.watching, 0, reason: 'a camera watched by nobody streams for ever');
      expect(camera.frames, 0);
      expect(told, 0);
      expect(asked, ['/faces/status'], reason: 'and it asks the hub nothing more');
    });

    test('closed while a tag is at the hub: an unknown tag is not shouted into a closed screen', () async {
      final (signIn, _, session, gate, _) = await faces((_) => http.Response('{"detail":"unknown"}', 401));
      final held = signIn.tag('04A1B2C3');
      await settle();
      signIn.dispose();
      gate.complete();
      await held; // nothing thrown
      expect(signIn.notice, isNull);
      expect(session.signedIn, isFalse);
    });

    test('closed while a tag is at the hub: the person it names is not signed in behind the screen\'s back', () async {
      final (signIn, _, session, gate, _) = await faces(
        (_) => http.Response(
          jsonEncode({
            'staff_id': 's2',
            'name': 'Ben',
            'role': 'bartender',
            'preferences': {'text_scale': 1.0, 'high_contrast': false, 'locale': 'en'},
          }),
          200,
        ),
      );
      final held = signIn.tag('04A1B2C3');
      await settle();
      signIn.dispose();
      gate.complete();
      await held;
      expect(session.signedIn, isFalse);
    });
  });

  test('a push registration closed while the hub is asked tells nobody when the answer comes', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 'iphone1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final gate = Completer<void>();
    var asked = 0;
    final api = PosApi(
      settings,
      client: MockClient((request) async {
        asked += 1;
        await gate.future;
        return http.Response(jsonEncode({'ok': true, 'configured': true}), 200);
      }),
    );
    final push = PushRegistrar(api, settings, platform: 'ios');
    push.start();
    push.token('alert', 'bbbbbbbbbbbbbbbb');
    await settle();
    expect(asked, 1);
    final syncing = push.sync();
    push.dispose();
    gate.complete();
    await syncing; // nothing thrown at a closed registrar
    await settle();
    expect(asked, 1);
  });
}
