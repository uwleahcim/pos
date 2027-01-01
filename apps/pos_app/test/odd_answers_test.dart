// An answer of another shape than this app knows (docs/hub-reliability.md, "An answer this app does not know"): a
// hub that was updated while this screen was not rebuilt yet, or the other way about.
//
// Such an answer was an error of the program's own, which no screen is written for: a page stood on its loading mark
// for good, a Save button never came back. Whichever call it was, it is a failure of the call now, said in words. That
// every call is read that way is held by the program itself: what comes back is an `_Answer`, which has no other way
// to be read (lib/api/transport.dart). Here is one call of each kind.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/why_not.dart';

PosApi hears(Map<String, dynamic> answer) => PosApi(
  Settings(device: 't1', endpoints: const ['http://hub:8000']),
  client: MockClient((_) async => http.Response(jsonEncode(answer), 200)),
);

/// What a call comes to: what it gave, or the error it ended with.
Future<Object?> comesTo(Map<String, dynamic> answer, Future<Object?> Function(PosApi api) call) async {
  final api = hears(answer);
  try {
    return await call(api);
  } on Object catch (error) {
    return error;
  } finally {
    api.dispose();
  }
}

void main() {
  group('what is read', () {
    for (final (what, call, answer) in <(String, Future<Object?> Function(PosApi api), Map<String, dynamic>)>[
      ('a setting', (api) => api.kitchenMinutes(), {'warn': 'soon'}),
      ('a list picked out of the answer', (api) => api.devicesSeen(), {'devices': 7}),
      (
        'rows of a list',
        (api) => api.extensions(),
        {
          'extensions': ['200'],
        },
      ),
      // (it was read as a hub from before allergies, and nobody could tell the kitchen of one)
      ('a list that is not there', (api) => api.allergens(), {'allergies': <Object>[]}),
      ('one word of it', (api) => api.menuRevision(), {'revision': 'seven'}),
      ('a switch', (api) => api.faceSetting(), {'enabled': 'yes'}),
      ('an order', (api) => api.lastOrder(phone: '7815550100'), {'order': 'o1'}),
      ('a page of the back office', (api) => api.wasteReport('token'), {'days': 7, 'entries': 'none'}),
    ]) {
      test(what, () async {
        final err = await comesTo(answer, call);
        expect(err, isA<ApiException>());
        err as ApiException;
        expect((err.message, err.status, err.unsure), (hubUnreadable, 200, false));
        expect(err.cause, isNotNull, reason: 'what it tripped over, for whoever looks into it');
        expect(
          notRead(err, 'The list'),
          'The list could not be read. The hub and this app may be of different versions.',
        );
      });
    }
  });

  // The app was updated, and what is on this device was written by the one from before.
  test('what this device saved in another shape is no copy: with no hub, the hub is what is missing', () async {
    final folder = Directory.systemTemp.createTempSync('pos_odd');
    addTearDown(() => folder.deleteSync(recursive: true));
    final cache = await ReadCache.open(folder);
    await cache.put('floor', {'tables': 7});
    final api = PosApi(
      Settings(device: 't1', endpoints: const ['http://hub:8000']),
      client: MockClient((_) async => throw const SocketException('Connection refused')),
      cache: cache,
    );
    addTearDown(api.dispose);
    for (final when in ['asked of the hub', 'in an outage that is known']) {
      final err = await api.floor().then<Object?>((_) => null, onError: (Object error) => error);
      expect(err, isA<ApiException>().having((e) => e.away, 'nobody answered', isTrue), reason: when);
      expect(api.connection.value.isOnline, isFalse);
    }
  });

  // The hub said yes, in words this app does not know: nobody may be told that nothing happened.
  group('what was done', () {
    for (final (what, call, answer) in <(String, Future<Object?> Function(PosApi api), Map<String, dynamic>)>[
      (
        'a setting saved',
        (api) => api.saveKitchenMinutes('token', const KitchenMinutes(warn: 8, late: 15)),
        {'warn': 'soon'},
      ),
      ('a switch turned', (api) => api.saveFaceSetting('token', enabled: true), {'enabled': 'yes'}),
      ('a note kept', (api) => api.saveCustomerNote('7815550100', 'no MSG'), {'note': 7}),
      ('a tag given', (api) => api.setTag('token', 's1', tagUid: '04A1'), {'tag': 'A1'}),
      ('a tag forgotten', (api) => api.forgetTag('token', 's1'), {'removed': 'one'}),
    ]) {
      test(what, () async {
        final err = await comesTo(answer, call);
        expect(err, isA<ApiException>());
        err as ApiException;
        expect((err.message, err.unsure, err.again), (hubUnreadable, true, true));
        expect(
          notDone(err, 'nothing was saved'),
          "The hub's answer could not be read. It may be done all the same: try again to be sure.",
        );
      });
    }

    test('one that is sent once is not to be sent again blindly: a bill', () async {
      final err = await comesTo({'printer': 7, 'bills': 'two'}, (api) => api.printBill('o1'));
      expect(err, isA<ApiException>());
      err as ApiException;
      expect((err.message, err.unsure, err.again), (hubUnreadable, true, false));
      expect(
        tookTooLong(err, may: 'The bill may still have printed', again: 'printing'),
        "The hub's answer could not be read. The bill may still have printed: look before printing again.",
      );
    });

    test('nor is one whose answer is no answer at all', () async {
      final api = PosApi(
        Settings(device: 't1', endpoints: const ['http://hub:8000']),
        client: MockClient((_) async => http.Response('<html>Welcome to the guest network</html>', 200)),
      );
      final err = await api.printBill('o1').then<Object?>((_) => null, onError: (Object error) => error);
      expect(err, isA<ApiException>().having((e) => (e.message, e.unsure), 'said', (hubUnreadable, true)));
      api.dispose();
    });
  });
}
