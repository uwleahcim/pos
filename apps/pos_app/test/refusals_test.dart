// The words the app tells apart are words the hub says, and the app's tests refuse as a hub does
// (docs/refusals.md, "The app's side").
//
// `test/refusals.json` is the hub's list of the words it refuses with, as the hub's tests write it out. Here:
//
// - every name of `Refusal` (lib/api/refusals.dart) is a listed word, of a refused call or of an operation
//   refused in a batch that went well, and each is matched somewhere;
// - where a line of the app says a status beside a name, it is a status the hub gives the word with;
// - nothing under `lib/` reads a refusal's word but through `ApiException.word`, or matches one as bare text;
// - a refusal a test writes out by hand carries a listed word, and the pretend hub's are read as they are
//   given (test/refusals.dart): that reading finds what it is there to find.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pos_app/api.dart';

import 'hub.dart';
import 'refusals.dart';

/// The names of `Refusal` and the word each stands for, as lib/api/refusals.dart declares them.
Map<String, String> named() => {
  for (final found in RegExp(
    r"static const (\w+) = '([a-z_]+)';",
  ).allMatches(File('lib/api/refusals.dart').readAsStringSync()))
    found.group(1)!: found.group(2)!,
};

/// The app's source but the names themselves, by file, each line less its comment.
Map<String, List<String>> source() => {
  for (final file in Directory(
    'lib',
  ).listSync(recursive: true).whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path)))
    if (file.path.endsWith('.dart') && file.path != 'lib/api/refusals.dart')
      file.path: [for (final line in file.readAsLinesSync()) line.replaceFirst(RegExp(r'\s*//.*$'), '')],
};

final _name = RegExp(r'\bRefusal\.(\w+)');
final _status = RegExp(r'\b[45]\d\d\b');

/// Where a refusal's word is read: the exception's word, its message (which is the word where the hub said
/// one) and the answer's `error` itself.
const _read = r"(?:\.word\b|\.message\b|\['error'\])";
final _compared = RegExp("$_read\\s*[!=]=\\s*'[a-z_]+'|'[a-z_]+'\\s*[!=]=\\s*[\\w.?]*$_read");
final _switched = RegExp('^(\\s*).*\\bswitch \\(.*$_read.*\\) \\{\\s*\$');
final _text = RegExp(r"'[a-z_]+'");

/// The lines of [lines] that match a refusal's word as bare text, by number from 1: a comparison of the
/// word with text, and text in a pattern of a `switch` on the word.
List<int> bare(List<String> lines) {
  final found = <int>[];
  for (var at = 0; at < lines.length; at++) {
    if (_compared.hasMatch(lines[at])) found.add(at + 1);
    final opened = _switched.firstMatch(lines[at]);
    if (opened == null) continue;
    final closes = RegExp('^${opened.group(1)}\\}');
    for (var arm = at + 1; arm < lines.length && !closes.hasMatch(lines[arm]); arm++) {
      final line = lines[arm];
      final pattern = line.contains('=>')
          ? line.substring(0, line.indexOf('=>'))
          : (line.trimLeft().startsWith('case ') ? line : '');
      if (_text.hasMatch(pattern)) found.add(arm + 1);
    }
  }
  return found;
}

void main() {
  test('the app has the hub\'s list: the words of a refused call, each with its statuses', () {
    expect(listedRefusals.length, greaterThan(100));
    expect(listedRefusals['unknown_order'], [404]);
    expect(listedRefusals['busy'], [409, 503]); // a word may come with two
    expect(listedRefusedOperations, contains('invalid_line'));
  });

  test('every name of Refusal is a word the hub lists, and no two names are one word', () {
    final names = named();
    expect(names.length, greaterThan(20)); // the reading of the file finds them
    expect(
      {
        for (final MapEntry(key: name, value: word) in names.entries)
          // (a refused call's word, or the word of an operation refused in a batch that went well)
          if (!listedRefusals.containsKey(word) && !listedRefusedOperations.contains(word)) name: word,
      },
      isEmpty,
      reason:
          'lib/api/refusals.dart names a word the hub does not refuse with (test/refusals.json). If the hub '
          'renamed it, follow it here; a tablet may run this app against an older hub that still says the '
          'old word, so think of keeping both.',
    );
    expect(names.values.toSet(), hasLength(names.length));
    // and the names are the words: what a screen compares with is what the hub sends
    expect(Refusal.unknownStaff, 'unknown_staff');
    expect(names['unknownStaff'], Refusal.unknownStaff);
  });

  test('every name is matched somewhere in the app', () {
    final used = {
      for (final lines in source().values)
        for (final line in lines)
          for (final found in _name.allMatches(line)) found.group(1)!,
    };
    expect(named().keys.toSet().difference(used), isEmpty, reason: 'names nothing matches: take them off');
    expect(used.difference(named().keys.toSet()), isEmpty);
  });

  test('where the app says a status beside a name, the hub gives the word with it', () {
    final names = named();
    final other = <String>[];
    var read = 0;
    for (final MapEntry(key: path, value: lines) in source().entries) {
      for (final (at, line) in lines.indexed) {
        final statuses = [for (final found in _status.allMatches(line)) int.parse(found.group(0)!)];
        for (final found in _name.allMatches(line)) {
          final word = names[found.group(1)!]!;
          for (final status in statuses) {
            read++;
            // (the word of a refused operation comes with no status of its own: the batch went well)
            if (!(listedRefusals[word] ?? const []).contains(status)) {
              other.add('$path:${at + 1}: "$word" with $status; the hub gives it with ${listedRefusals[word]}');
            }
          }
        }
      }
    }
    expect(read, greaterThan(10)); // the reading finds them
    expect(other, isEmpty);
  });

  test('nothing in the app reads a refusal\'s word but through the exception, or matches one as bare text', () {
    final direct = RegExp(r"detail\??\['error'\]");
    final found = <String>[];
    for (final MapEntry(key: path, value: lines) in source().entries) {
      found.addAll([for (final at in bare(lines)) '$path:$at: ${lines[at - 1].trim()}']);
      if (path == 'lib/api/transport.dart') continue; // where the word is taken out of the answer
      found.addAll([
        for (final (at, line) in lines.indexed)
          if (direct.hasMatch(line)) '$path:${at + 1}: ${line.trim()}',
      ]);
    }
    expect(
      found,
      isEmpty,
      reason:
          'a refusal\'s word is read as err.word and matched by its name in lib/api/refusals.dart '
          '(Refusal.unknownStaff), so that the names are held to the words the hub lists',
    );
  });

  test('the reading of the source finds a word matched as bare text, and leaves the rest', () {
    expect(bare(["if (err.status == 404 && err.word == 'unknown_staff') return;"]), [1]);
    expect(bare(["final busy = refused.detail?['error'] != 'busy';"]), [1]);
    expect(bare(["off = err.status == 409 && err.message == 'off';"]), [1]);
    expect(bare(["if ('gone' == err.word) return;"]), [1]);
    expect(
      bare([
        '  words = switch ((err.status, err.word)) {',
        "    (409, _) => 'This hub has no key.',",
        "    (404, 'unknown_staff') => 'The hub does not know who is signed in.',",
        '    (404, Refusal.unknownOrder) =>',
        "      'The hub does not know that check.',",
        "    _ => 'Nothing was sent: \${err.message}.',",
        '  };',
        "  final after = 'unknown_staff';",
      ]),
      [3],
    );
    expect(
      bare([
        '    switch (err.message) {',
        "      case 'stopped':",
        '        return;',
        '      case Refusal.tooLong:',
        '        return;',
        '    }',
      ]),
      [2],
    );
    // by name, by status alone, and words that are no refusal's
    expect(bare(['if (err.status == 404 && err.word == Refusal.unknownStaff) return;']), isEmpty);
    expect(bare(["return switch (err.status) {", "  401 => 'Wrong PIN',", "  _ => err.message,", '};']), isEmpty);
    expect(bare(["if (order.status == 'open' && json['error'] == null) return;"]), isEmpty);
    expect(bare(["final said = err.message == '' ? 'refused' : err.message;"]), isEmpty);
  });

  test('a refusal a test writes out by hand carries a word the hub lists', () {
    final written = RegExp(r"'detail':\s*(?:const\s*)?(?:<String,\s*\w+>\s*)?\{\s*'error':\s*'([a-z_]+)'");
    final unlistedWords = <String>[];
    var read = 0;
    for (final file in Directory('test').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path == 'test/refusals_test.dart') continue;
      final text = file.readAsStringSync();
      for (final found in written.allMatches(text)) {
        read++;
        final word = found.group(1)!;
        if (!listedRefusals.containsKey(word)) {
          unlistedWords.add('${file.path}:${'\n'.allMatches(text.substring(0, found.start)).length + 1}: "$word"');
        }
      }
    }
    expect(read, greaterThan(100)); // the reading finds them
    expect(unlistedWords, isEmpty, reason: 'refusals written in a test with a word the hub does not list');
  });

  test('a refusal with a listed word and its status is let through, and counted', () {
    final before = refusalsRead['unknown_order'] ?? 0;
    expect(
      unlisted(404, {
        'detail': {'error': 'unknown_order', 'message': 'There is no such check.'},
      }),
      isEmpty,
    );
    expect(
      unlisted(503, {
        'detail': {'error': 'busy'},
      }),
      isEmpty,
    );
    expect(
      unlisted(202, {
        'accepted': ['a'],
        'refused': [
          {'op_id': 'b', 'error': 'invalid_line', 'problems': []},
        ],
      }),
      isEmpty,
    );
    expect(refusalsRead['unknown_order'], before + 1);
  });

  test('a word the hub does not list is said, and so is a listed word with another status', () {
    expect(
      unlisted(403, {
        'detail': {'error': 'forbidden'},
      }),
      ['403 "forbidden": the hub lists no such word'],
    );
    expect(
      unlisted(410, {
        'detail': {'error': 'unknown_order'},
      }),
      ['410 "unknown_order": the hub lists the word with 404, not with 410'],
    );
    expect(
      unlisted(400, {
        'detail': {'error': 'busy'},
      }),
      ['400 "busy": the hub lists the word with 409 and 503, not with 400'],
    );
    expect(
      unlisted(202, {
        'accepted': [],
        'refused': [
          {'op_id': 'a', 'error': 'invalid_op'},
          {'op_id': 'b', 'error': 'invalid_line'},
        ],
      }),
      ['an operation was refused with "invalid_op", which is no word the hub refuses an operation with'],
    );
  });

  test('an answer that says no word is not read', () {
    expect(unlisted(404, {'detail': 'Not Found'}), isEmpty); // a path nothing serves, an older hub
    expect(unlisted(404, {'detail': 'no such order'}), isEmpty); // a line of text
    expect(
      unlisted(422, {
        'detail': [
          {
            'loc': ['body', 'qty'],
            'msg': 'Field required',
          },
        ],
      }),
      isEmpty,
    );
    expect(unlisted(200, {'error': 'paper out', 'refused': null}), isEmpty); // an answer that went well
    expect(unlisted(502, '<html>Bad Gateway</html>'), isEmpty); // a page that is not the hub's
  });

  test('the pretend hub\'s answers are read as it gives them', () async {
    final hub = Hub()..refuseBill = 'No printer is set for bills.';
    final before = refusalsRead['no_printer'] ?? 0;
    final answer = await hub.handle(http.Request('POST', Uri.parse('http://hub:8000/orders/o1/bill'))..body = '{}');
    expect(answer.statusCode, 409);
    expect(refusalsRead['no_printer'], before + 1);
    expect(takeUnlisted(), isEmpty);

    // a refusal with a word no hub says fails the test it was given in, when that test ends
    json({
      'detail': {'error': 'forbidden'},
    }, 403);
    expect(takeUnlisted(), ['403 "forbidden": the hub lists no such word']);

    // and a test that says so first has the hub say what it likes
    anyRefusal();
    json({
      'detail': {'error': 'a_word_of_next_year'},
    }, 409);
    expect(takeUnlisted(), isEmpty);
  });

  test('the word of an exception is the word of the answer, where it says one', () {
    expect(ApiException('unknown_order', status: 404, detail: {'error': 'unknown_order'}).word, 'unknown_order');
    expect(ApiException('refused', status: 404, detail: {'message': 'no word'}).word, isNull);
    expect(ApiException('7', status: 404, detail: {'error': 7}).word, isNull);
    expect(ApiException('no such order', status: 404, said: 'no such order').word, isNull);
    expect(ApiException('The hub is not answering').word, isNull);
  });
}
