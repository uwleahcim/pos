// How `package:pos_app/api.dart` is put together (audit of 2026-11-29, workstream 7, item 3).
//
// `lib/api.dart` was one file of four thousand lines with every call the app makes in one class. It is the
// list of its files now, and `PosApi` with the little that needs the whole of it; the calls are in
// `lib/api/`, a file for each part of the restaurant, and one of those files, `transport.dart`, is the only
// way out to the network. These tests hold it that way: a call written back into `api.dart`, or one that
// reaches the network around the transport, fails here by name.
//
// What the library offers is held by api_surface_test.dart, what the transport does by
// api_transport_test.dart and the older tests it names.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'api_surface.dart';

/// The file every call goes out through.
const transport = 'lib/api/transport.dart';

/// What sends a call, or reads one that is repeated: the transport's own verbs.
final sends = RegExp(r'\b_(get|getText|post|put|delete|aside|repeated|withFailover|send)\(');

void main() {
  final files = apiFiles();
  String read(String file) => File(file).readAsStringSync();

  /// The lines of [file] that are code: no comment says anything to the compiler.
  Iterable<String> code(String file) => read(file).split('\n').where((line) => !line.trimLeft().startsWith('//'));

  group('lib/api.dart', () {
    final lines = read('lib/api.dart').split('\n');

    test('stays small: what it imports, the files it is made of, and PosApi', () {
      expect(lines.length, lessThan(200), reason: 'a new call goes into the file of its part under lib/api/');
      final declared = lines.where((line) => line.startsWith(RegExp('[a-z]')) && !line.startsWith('import '));
      expect(declared.where((line) => !line.startsWith('part ')), [
        startsWith('class PosApi extends PosTransport'),
      ], reason: 'a model or a helper goes into a file under lib/api/ too');
    });

    test('holds no call: PosApi keeps the change feed, the guest display and the end of it all', () {
      expect(code('lib/api.dart').where(sends.hasMatch), isEmpty, reason: 'a call goes into the file of its part');
      expect(apiCode().keys, containsAll(['live', 'showing', 'dispose', 'listOrders', 'health', '_send']));
    });

    test('is made of every file under lib/api/, and of nothing else', () {
      final there = Directory('lib/api').listSync(recursive: true).whereType<File>().map((file) => file.path).toSet();
      expect(
        files.skip(1).toSet(),
        there,
        reason: 'a file under lib/api/ that api.dart does not name is no part of it',
      );
      for (final file in there) {
        expect(read(file), startsWith("part of '../api.dart';\n"), reason: file);
      }
      expect(files, contains(transport));
    });
  });

  group('the one way out', () {
    // What only the transport may name: the client as the app was given it (before who is signed in and the
    // two guards are put around it), a client of its own making, the guards themselves, and the state of
    // which address answers.
    final its = <String, RegExp>{
      'the bare client': RegExp(r'\b_plain\b'),
      'a client of its own': RegExp(r'\b(http\.Client|IOClient|HttpClient|_SignedIn)\('),
      'a call around the client': RegExp(r'\bhttp\.(get|post|put|patch|delete|head|read|readBytes)\('),
      'the guards': RegExp(r'\b(followRedirects|plainHttpAllowed)\b'),
      'which address answers': RegExp(
        r'\b(_answered|_back|_askedAhead|_askingAhead|_become|_candidates|_answeredBy|_aliveSince|_goBack|_askAhead)\b'
        r'|connection\.value\s*=[^=]',
      ),
      'the answers kept for a read with nothing new': RegExp(r'\b_answers\b'),
    };

    test('no file but the transport names the bare client, the guards or which address answers', () {
      for (final file in files.where((file) => file != transport)) {
        for (final MapEntry(key: what, value: named) in its.entries) {
          expect(code(file).where(named.hasMatch), isEmpty, reason: '$file names $what: that is $transport\'s');
        }
      }
    });

    test('the transport puts both guards around the client it was given, once, and uses no other', () {
      final lines = code(transport).toList();
      int times(String text) => lines.where((line) => line.contains(text)).length;
      expect(times('if (!plainHttpAllowed(request.url)) throw NotLocalException(request.url);'), 1);
      expect(times('request.followRedirects = false;'), 1);
      expect(
        times('late final http.Client _client = _SignedIn(_plain, '),
        1,
        reason: 'every call goes out through `_client`, which is the client the app was given inside `_SignedIn`',
      );
      // the constructor takes it, the field holds it, `_client` wraps it: nothing else touches it
      expect(lines.where(its['the bare client']!.hasMatch), hasLength(3));
      expect(
        lines.where(its['a client of its own']!.hasMatch),
        hasLength(3),
        reason: 'where _SignedIn is declared, `http.Client()` for an app that gives none, and `_SignedIn(` around it',
      );
    });

    test('a file of calls names the client only in what it hands the transport to send', () {
      // `_send` and `_withFailover` choose the address (`base`) and move the terminal when one does not
      // answer; a call that asked the client by itself would go around both.
      final calls = files.where((file) => file != transport && read(file).contains(' on PosTransport {')).toList();
      expect(calls, hasLength(13));
      var named = 0;
      for (final file in calls) {
        final lines = code(file).toList();
        for (var i = 0; i < lines.length; i++) {
          if (!lines[i].contains(RegExp(r'\b_client\b'))) continue;
          named++;
          final handed =
              lines[i].contains('(base) => _client.') || (i > 0 && lines[i - 1].trimRight().endsWith('(base) =>'));
          expect(handed, isTrue, reason: '$file: `${lines[i].trim()}` asks the client by itself');
        }
      }
      expect(named, greaterThan(50));
    });
  });

  test('the calls that are sent once are these, and no other', () {
    // What puts paper out, sends a text or dispatches a driver cannot be taken back or told from a second
    // time, so it passes `once: true` and is never sent to a second backend because the first was slow
    // (docs/which-backend.md). A call that lost the word would print twice on a busy night. So do the new
    // prices kept for a day: kept a second time they would be refused as waiting already, and the screen
    // would say "not kept" of prices that are. And a change to prices that wait: of a change the hub took
    // and did not answer, the screen says that it may have been made, never that it was not. And new prices
    // added to ones that wait, as the ones kept for a day. And the old prices of a save put back: put back
    // a second time they would be refused, and the screen would say "not put back" of prices that are.
    final once = [
      for (final MapEntry(key: name, value: code) in apiCode().entries)
        if (code.contains('once: true')) name,
    ]..sort();
    expect(
      once,
      [
        'addPricesAhead',
        'changePricesAhead',
        'endPricesNow',
        'keepPricesAhead',
        'printBagLabels',
        'printBill',
        'printBillSample',
        'printDay',
        'printLayoutSample',
        'printPackSheet',
        'printPrep',
        'printPriceChanges',
        'printPricesAhead',
        'putPricesBack',
        'reprint',
        'sendText',
        'shipdaySend',
        'startPricesNow',
        'testPrint',
        'textCard',
        'textFile',
        'textLink',
        'textLinkImage',
        'tryTexts',
      ],
      reason:
          'a call no longer says `once: true`, or a new one does: a new one is added here and to the calls '
          'failback_test.dart sends to a hub that is slow',
    );
  });
}
