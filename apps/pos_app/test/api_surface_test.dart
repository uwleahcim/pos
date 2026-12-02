// What `package:pos_app/api.dart` offers, held in one list (audit of 2026-11-29, workstream 7, item 3).
//
// test/api_surface.txt has a line for every public name of the library (`PosApi`, `Order`, `Line`, `isoDay`
// and the rest) and for every public member of each: what it is called, what it takes and what it gives, as
// its declaration says it. Two hundred files of the app and its tests are written against these, so a call
// that goes missing, changes its name or takes something else is found here by name.
//
// The list was written from `lib/api.dart` as it stood in one file of four thousand lines, before that file
// was taken apart into a transport and a file of calls for each part of the restaurant, and the library that
// was put together again had to give the same list. It holds every later change to that too: moving a call
// to another file changes nothing here, and a call that is new, gone, renamed or shaped differently changes
// a line. When that is meant:
//
//     POS_API_WRITE=1 flutter test test/api_surface_test.dart
//
// writes the list again; read the difference before it is committed. The words of a call (its comment) are
// no part of its line.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'api_surface.dart';

const head = '''
# Every public name of package:pos_app/api.dart and every public member of its types, as declared. Written by
#   POS_API_WRITE=1 flutter test test/api_surface_test.dart
# and held by that test: a line changes only when a name is new, gone, renamed or shaped differently.
''';

void main() {
  final file = File('test/api_surface.txt');

  test('api.dart offers what it offered: every public name, and every call as it was', () {
    final now = apiSurface();
    if (Platform.environment['POS_API_WRITE'] == '1') {
      file.writeAsStringSync('$head${now.join('\n')}\n');
      return;
    }
    final was = file.readAsLinesSync().where((line) => line.isNotEmpty && !line.startsWith('#')).toList();
    final gone = was.toSet().difference(now.toSet()).toList()..sort();
    final added = now.toSet().difference(was.toSet()).toList()..sort();
    expect(
      [...gone.map((line) => '- $line'), ...added.map((line) => '+ $line')],
      isEmpty,
      reason:
          'package:pos_app/api.dart no longer offers what test/api_surface.txt lists (-: no longer there as it '
          'was, +: not in the list). If the change is meant, write the list again with\n'
          '  POS_API_WRITE=1 flutter test test/api_surface_test.dart\n'
          'and read the difference before it is committed.',
    );
    expect(now, was, reason: 'the same lines in another order: write the list again');
  });

  test('the list is not empty-handed: it knows the calls, the models and the names beside them', () {
    final names = apiSurface().map((line) => line.split(': ').first).toSet();
    expect(names.length, greaterThan(350));
    expect(
      names,
      containsAll([
        'PosApi',
        'PosApi.new',
        'PosApi.listOrders',
        'PosApi.appendOps',
        'PosApi.connection',
        'PosApi.signedInToken',
        'PosApi.savedTaxesFor',
        'PosApi.neverReached',
        'PosApi.bagsMost',
        'PosApi.dispose',
        'Order',
        'Order.fromJson',
        'Line',
        'Payment',
        'AppendResult',
        'Connection',
        'ConnectionLevel',
        'ApiException',
        'ApiException.unsure',
        'tookTooLong',
        'tooManyTries',
        'guidePinWords',
        'checkNumbers',
        'splitItems',
        'isoDay',
        'httpDateMs',
      ]),
    );
    expect(names.where((name) => name.split('.').last.startsWith('_')), isEmpty);
  });
}
