import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Who is at the screen goes with every call (docs/security.md, "Who is acting"): signing in gives the
/// screen a token the hub signed, the screen sends it with each call that carries no token of its own, and
/// when the hub says that sign-in holds no more the screen locks, as it does when it stood idle.
void main() {
  late List<http.Request> requests;
  late Set<String> gone; // the tokens the hub no longer takes
  late bool older; // a hub from before the token
  Completer<void>? held; // while set and not completed, the hub's answer about the notes is still on its way

  Map<String, dynamic> person(String id, String name) => {
    'staff_id': id,
    'name': name,
    'role': 'server',
    'method': 'pin',
    'preferences': <String, dynamic>{},
    if (!older) 'token': 'tok-$id',
    if (!older) 'expires': 1900000000.0,
  };

  http.Client hub() => MockClient((request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/signin') {
      final pin = (jsonDecode(request.body) as Map)['pin'];
      if (pin == '1111') return http.Response(jsonEncode(person('s1', 'Amy')), 200);
      if (pin == '2222') return http.Response(jsonEncode(person('s2', 'Ben')), 200);
      final seconds = pin == '0001' ? 60 : 240;
      return http.Response(
        jsonEncode({
          'detail': {'error': 'locked', 'seconds': seconds},
        }),
        423,
      );
    }
    final sent = request.headers['authorization'];
    if (path == '/notes') {
      await held?.future; // the answer is on its way for as long as the test holds it
      // a call in a person's name: the hub takes the person from the token
      if (!older && (sent == null || gone.contains(sent.replaceFirst('Bearer ', '')))) {
        return http.Response(
          jsonEncode({
            'detail': {'error': 'signed_out', 'message': 'Sign in again.'},
          }),
          401,
          headers: {'x-pos-signed-out': '1'},
        );
      }
      return http.Response(jsonEncode({'notes': <dynamic>[], 'unseen': 0}), 200);
    }
    if (path == '/orders/o1/history') {
      // a call with a token of its own (the back office's session); the hub may take that one no more either
      if (sent != null && gone.contains(sent.replaceFirst('Bearer ', ''))) {
        return http.Response(
          jsonEncode({
            'detail': {'error': 'signed_out', 'message': 'Sign in again.'},
          }),
          401,
          headers: {'x-pos-signed-out': '1'},
        );
      }
      return http.Response(jsonEncode({'detail': 'Not Found'}), 404);
    }
    return http.Response('{}', 200);
  });

  String? auth(String path) => requests.lastWhere((r) => r.url.path == path).headers['authorization'];

  Session session() => Session(
    PosApi(
      Settings(device: 'mac1', endpoints: const ['http://hub1:8000']),
      client: hub(),
    ),
  );

  setUp(() {
    requests = [];
    gone = {};
    older = false;
    held = null;
    SharedPreferences.setMockInitialValues({});
  });

  test('the sign-in goes with every call from then on, and with none before', () async {
    final s = session();
    await s.api.health();
    expect(auth('/health'), isNull);

    expect(await s.signInWithPin('mac1', '1111'), isNull);
    expect(auth('/signin'), isNull); // the PIN itself goes with nobody's token
    await s.api.shiftNotes('s1');
    expect(auth('/notes'), 'Bearer tok-s1');
    await s.api.health();
    expect(auth('/health'), 'Bearer tok-s1');
  });

  test('a call with a token of its own keeps it', () async {
    final s = session();
    await s.signInWithPin('mac1', '1111');
    try {
      await s.api.checkHistory('tok-admin', 'o1');
    } on ApiException {
      // this hub has no history; what was sent is the point
    }
    expect(auth('/orders/o1/history'), 'Bearer tok-admin');
  });

  test('signing out, locking and the next person each change whose it is', () async {
    final s = session();
    await s.signInWithPin('mac1', '1111');
    s.signOut();
    await s.api.health();
    expect(auth('/health'), isNull);

    await s.signInWithPin('mac1', '1111');
    s.lock(); // the screen stood idle
    await s.api.health();
    expect(auth('/health'), isNull);

    expect(await s.signInWithPin('mac1', '2222'), isNull); // Ben carries on at Amy's screen
    expect(auth('/signin'), isNull);
    await s.api.shiftNotes('s2');
    expect(auth('/notes'), 'Bearer tok-s2');
  });

  test('the screen locks when the hub says the sign-in holds no more', () async {
    final s = session();
    await s.signInWithPin('mac1', '1111');
    var told = 0;
    s.addListener(() => told++);
    expect(await s.api.shiftNotes('s1'), isNotNull);
    expect((s.locked, told), (false, 0));

    gone.add('tok-s1'); // the hub restarted with another key, or Amy was taken off the staff
    await expectLater(s.api.shiftNotes('s1'), throwsA(isA<ApiException>()));
    expect(s.signedIn, isFalse);
    expect(s.lockedFrom?.name, 'Amy'); // what she had open waits under the sign-in pad
    expect(told, 1);
    // and nothing goes out in her name while it is locked
    await s.api.health();
    expect(auth('/health'), isNull);

    // signing in again is a new sign-in
    gone.clear();
    expect(await s.signInWithPin('mac1', '1111'), isNull);
    expect(await s.api.shiftNotes('s1'), isNotNull);
    expect(s.locked, isFalse);
  });

  test("an answer about somebody's earlier sign-in does not lock out whoever is there now", () async {
    final s = session();
    await s.signInWithPin('mac1', '1111');
    gone.add('tok-s1');
    held = Completer<void>();
    final late = expectLater(s.api.shiftNotes('s1'), throwsA(isA<ApiException>())); // Amy's call is on its way...
    await s.signInWithPin('mac1', '2222'); // ...and Ben signs in before it is answered
    held!.complete();
    await late;
    expect(auth('/notes'), 'Bearer tok-s1'); // it was Amy's sign-in the hub turned away
    expect(s.staff?.name, 'Ben');
    expect(s.locked, isFalse);
  });

  test('a hub from before the token signs in as it did, and nothing is sent or locked', () async {
    older = true;
    final s = session();
    expect(await s.signInWithPin('mac1', '1111'), isNull);
    expect(s.staff?.name, 'Amy');
    expect(await s.api.shiftNotes('s1'), isNotNull);
    expect(auth('/notes'), isNull);
    expect(s.locked, isFalse);
  });

  test('a screen signed in before the hub was updated locks when the updated hub asks who is there', () async {
    older = true;
    final s = session();
    expect(await s.signInWithPin('mac1', '1111'), isNull); // no token came with it
    expect(await s.api.shiftNotes('s1'), isNotNull);
    var told = 0;
    s.addListener(() => told++);

    older = false; // `sudo hubctl update`, under a screen that stays signed in
    await expectLater(s.api.shiftNotes('s1'), throwsA(isA<ApiException>()));
    expect(auth('/notes'), isNull); // the call went out with nobody's token, and the hub said so
    expect(s.signedIn, isFalse);
    expect(s.lockedFrom?.name, 'Amy'); // locked as when it stood idle: what she had open waits
    expect(told, 1);

    // signing in again is a sign-in the updated hub knows
    expect(await s.signInWithPin('mac1', '1111'), isNull);
    expect(await s.api.shiftNotes('s1'), isNotNull);
    expect(auth('/notes'), 'Bearer tok-s1');
    expect(s.locked, isFalse);
  });

  test('an answer about a call from before the update does not lock out who signed in after it', () async {
    older = true;
    final s = session();
    await s.signInWithPin('mac1', '1111'); // Amy, with no token
    older = false; // the hub was updated
    held = Completer<void>();
    final late = expectLater(s.api.shiftNotes('s1'), throwsA(isA<ApiException>())); // her call is on its way...
    await s.signInWithPin('mac1', '2222'); // ...and Ben signs in, on the updated hub, before it is answered
    held!.complete();
    await late;
    expect(auth('/notes'), isNull);
    expect(s.staff?.name, 'Ben');
    expect(s.locked, isFalse);
  });

  test('a call that carried a token of its own locks nobody, whatever the hub says of that token', () async {
    for (final before in [true, false]) {
      older = before; // signed in with no token of the hub's, and with one
      final s = session();
      await s.signInWithPin('mac1', '1111');
      older = false;
      gone.add('tok-admin'); // the back office's session ran out; Amy's sign-in is another matter
      await expectLater(s.api.checkHistory('tok-admin', 'o1'), throwsA(isA<ApiException>()));
      expect(auth('/orders/o1/history'), 'Bearer tok-admin');
      expect(s.staff?.name, 'Amy');
      expect(s.locked, isFalse);
    }
  });

  test('with nobody signed in there is nobody to lock out', () async {
    final s = session();
    var told = 0;
    s.addListener(() => told++);
    await expectLater(s.api.shiftNotes('s1'), throwsA(isA<ApiException>()));
    expect((s.signedIn, s.locked, told), (false, false, 0));
  });

  test('a sign-in by face or at the time clock carries its token too', () async {
    final s = session();
    s.applySignIn(SignedIn.fromJson(person('s2', 'Ben'))); // as `POST /signin/face` and the time clock answer
    await s.api.shiftNotes('s2');
    expect(auth('/notes'), 'Bearer tok-s2');
  });

  test('a locked pad says how long, now that a lock can be longer than a minute', () async {
    final s = session();
    expect(await s.signInWithPin('mac1', '0001'), 'Too many tries. Wait a minute.');
    expect(await s.signInWithPin('mac1', '0004'), 'Too many tries. Wait 4 minutes.');
    expect(tooManyTries(ApiException('locked', status: 423)), 'Too many tries. Wait a minute.');
    expect(
      tooManyTries(ApiException('locked', status: 423, detail: {'seconds': 61})),
      'Too many tries. Wait 2 minutes.',
    );
    expect(
      tooManyTries(ApiException('locked', status: 423, detail: {'seconds': 900})),
      'Too many tries. Wait 15 minutes.',
    );
    expect(tooManyTries(ApiException('locked', status: 423, detail: {'seconds': 1})), 'Too many tries. Wait a minute.');
  });
}
