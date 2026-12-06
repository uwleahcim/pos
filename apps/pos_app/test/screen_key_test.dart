import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/enrolled_screens.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Each screen's own key (docs/screens.md): the key a manager enrolled this screen with goes out with every
/// call, is kept on the device, and is forgotten when the hub says a manager took it back.
void main() {
  late List<http.Request> requests;
  late bool enrolledOnly; // the hub's rule
  late Set<String> revoked; // keys a manager took back
  const good = 'key-s1';

  http.Response refused(String error, String why) => http.Response(
    jsonEncode({
      'detail': {'error': error, 'message': 'words'},
    }),
    401,
    headers: {'x-pos-enroll': why},
  );

  http.Client hub() => MockClient((request) async {
    requests.add(request);
    final path = request.url.path;
    final key = request.headers['x-pos-screen'];
    if (path == '/health') return http.Response('{"status":"ok"}', 200);
    if (key != null && revoked.contains(key)) return refused('screen_revoked', 'revoked');
    final ok = key == good;
    if (!ok && enrolledOnly) return refused('not_enrolled', key == null ? 'none' : 'unknown');
    if (path == '/signin') {
      return http.Response(
        jsonEncode({'staff_id': 's1', 'name': 'Amy', 'role': 'server', 'method': 'pin', 'token': 'tok-s1'}),
        200,
      );
    }
    return http.Response('{}', 200);
  });

  Future<Settings> settings({String? key}) async {
    SharedPreferences.setMockInitialValues({
      'device': 'ipad1',
      'endpoints': ['http://hub1:8000'],
      if (key != null) 'screen_key': key,
      if (key != null) 'screen_id': 's1',
    });
    return Settings.load();
  }

  String? sent(String path) => requests.lastWhere((r) => r.url.path == path).headers['x-pos-screen'];

  setUp(() {
    requests = [];
    enrolledOnly = false;
    revoked = {};
  });

  group('the key goes out with every call', () {
    test('with a key, every call carries it; without one, none does', () async {
      final api = PosApi(await settings(key: good), client: hub());
      await api.health();
      await api.devicesSeen();
      expect(sent('/health'), good);
      expect(sent('/devices'), good);
      final bare = PosApi(await settings(), client: hub());
      await bare.devicesSeen();
      expect(sent('/devices'), isNull);
      expect(bare.enrollment.value, isNull);
    });

    test('a key saved on the device is there after the app starts again, and gone once forgotten', () async {
      SharedPreferences.setMockInitialValues({});
      final first = await Settings.load();
      expect(first.enrolled, isFalse);
      await first.saveScreenKey(key: good, screenId: 's1', name: 'ipad1', by: 'Mike', atMs: 1700000000000);
      final again = await Settings.load();
      expect(
        (again.screenKey, again.screenId, again.screenName, again.screenBy, again.screenMs),
        (good, 's1', 'ipad1', 'Mike', 1700000000000),
      );
      expect(again.enrolled, isTrue);
      await again.forgetScreenKey();
      final after = await Settings.load();
      expect((after.screenKey, after.screenId, after.screenName, after.enrolled), (null, '', '', false));
    });

    test('the sign-in token and the key are two headers, and a call with a key of its own keeps it', () async {
      final api = PosApi(await settings(key: good), client: hub());
      api.signedInToken = 'tok-s1';
      await api.devicesSeen();
      final call = requests.last;
      expect(call.headers['authorization'], 'Bearer tok-s1');
      expect(call.headers['x-pos-screen'], good);
    });
  });

  group('what the hub says when it turns a screen away', () {
    test('with the rule on, a screen without a key is told so and keeps nothing to forget', () async {
      enrolledOnly = true;
      final kept = await settings();
      final api = PosApi(kept, client: hub());
      await expectLater(api.devicesSeen(), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
      expect(api.enrollment.value, 'none');
      expect(kept.enrolled, isFalse);
      // the hub's own checks and the way to a key are still answered
      await api.health();
      expect(api.enrollment.value, isNull, reason: 'a call that got through says the trouble is over');
    });

    test('a key the hub did not sign is said, and kept: the other hub may still take it', () async {
      enrolledOnly = true;
      final kept = await settings(key: 'key-elsewhere');
      final api = PosApi(kept, client: hub());
      await expectLater(api.devicesSeen(), throwsA(isA<ApiException>()));
      expect(api.enrollment.value, 'unknown');
      expect(kept.screenKey, 'key-elsewhere');
    });

    test('a key a manager took back is forgotten on the spot', () async {
      revoked = {good};
      final kept = await settings(key: good);
      final api = PosApi(kept, client: hub());
      await expectLater(api.devicesSeen(), throwsA(isA<ApiException>()));
      expect(api.enrollment.value, 'revoked');
      expect(kept.enrolled, isFalse);
      expect(kept.screenKey, isNull);
      // the next call goes out with no key, and with the rule off it gets through
      await api.devicesSeen();
      expect(sent('/devices'), isNull);
      expect(api.enrollment.value, isNull);
    });

    test('an answer about a key this screen holds no more changes nothing', () async {
      revoked = {'key-old'};
      final kept = await settings(key: 'key-old');
      final api = PosApi(
        kept,
        client: MockClient((request) async {
          requests.add(request);
          // the hub's answer comes after a manager enrolled the screen again
          await kept.saveScreenKey(key: good, screenId: 's2', name: 'ipad1');
          return refused('screen_revoked', 'revoked');
        }),
      );
      await expectLater(api.devicesSeen(), throwsA(isA<ApiException>()));
      expect(kept.screenKey, good);
      expect(api.enrollment.value, isNull);
    });

    test('a sign-in turned away for want of a key says so, whole', () async {
      enrolledOnly = true;
      final kept = await settings();
      final session = Session(PosApi(kept, client: hub()));
      expect(await session.signInWithPin('ipad1', '1111'), 'Screen not enrolled');
      expect(session.enrollWords, 'words');
      expect(session.signedIn, isFalse);
      enrolledOnly = false;
      expect(await session.signInWithPin('ipad1', '1111'), isNull);
      expect(session.enrollWords, isNull);
    });
  });

  group('what the hub says of the screens, in words', () {
    final now = DateTime(2026, 12, 6, 18);
    int ms(DateTime at) => at.millisecondsSinceEpoch;

    test('a screen\'s line: who enrolled it, when, and when it was last heard from', () {
      final screen = EnrolledScreen(
        screenId: 's1',
        name: 'ipad1',
        enrolledBy: 'Mike',
        enrolledMs: ms(DateTime(2026, 12, 6, 9)),
        seenMs: ms(DateTime(2026, 12, 6, 17, 56)),
        thisScreen: true,
      );
      expect(screen.line(now), 'Enrolled by Mike today · heard 4 minutes ago · this screen');
      expect(
        EnrolledScreen(screenId: 's2', name: 'mac1', enrolledMs: ms(DateTime(2026, 11, 20))).line(now),
        'Enrolled Nov 20 · not heard from yet',
      );
      expect(
        EnrolledScreen(
          screenId: 's3',
          name: 'old',
          enrolledBy: 'Mike',
          enrolledMs: ms(DateTime(2026, 11, 20)),
          revokedMs: ms(DateTime(2026, 12, 5)),
          revokedBy: 'Holly',
        ).line(now),
        'Key taken back by Holly yesterday · Enrolled by Mike Nov 20',
      );
    });

    test('the list in one line, and what it knows of this screen', () {
      final list = EnrolledScreens.fromJson({
        'enrolled_only': false,
        'kept': true,
        'screens': [
          {'screen_id': 's1', 'name': 'ipad1', 'enrolled_by': 'Mike', 'enrolled_ms': 1, 'this': true},
          {'screen_id': 's2', 'name': 'mac1', 'enrolled_by': 'Mike', 'enrolled_ms': 1},
          {'screen_id': 's0', 'name': 'ipad1', 'enrolled_by': 'Mike', 'enrolled_ms': 1, 'revoked_ms': 2},
        ],
        'unenrolled': [
          {'device': 'laptop', 'seen_ms': 3},
        ],
      });
      expect(list.summary, '2 screens enrolled, 1 heard from without a key · every screen still let in');
      expect(list.thisEnrolled, isTrue);
      expect(list.revoked.map((s) => s.screenId), ['s0']);
      expect(list.unenrolled, ['laptop']);
      expect(
        const EnrolledScreens(screens: [], enrolledOnly: true).summary,
        '0 screens enrolled · enrolled screens only',
      );
    });

    test('what the hub makes of this screen, and a hub older than the keys', () {
      final mine = ScreenStanding.fromJson({'enrolled': true, 'key': 'ok', 'enrolled_only': true, 'name': 'ipad1'});
      expect((mine.enrolled, mine.key, mine.enrolledOnly, mine.older), (true, 'ok', true, false));
      expect(mine.ruleLine, 'The hub takes calls from enrolled screens only');
      final older = ScreenStanding.fromJson({'revision': 0});
      expect(older.older, isTrue);
      expect(older.ruleLine, contains('older than screen keys'));
    });
  });
}
