// Every refusal the app's pretend hub gives carries a word the hub lists (docs/refusals.md, "The app's side").
//
// The hub lists the words it refuses with (`backend/src/pos/api/refusals.py`), and its own tests hold every
// refusal they are given to that list. `test/refusals.json` is the list, written out by the hub's tests
// (`backend/tests/contract/test_refusals.py`); it changes when a word does, and then the app's tests run.
//
// The pretend hub of the screen tests (`test/hub.dart`) hands every answer it makes to [readRefusal]:
//
// - an answer of 400 or more that says a word under `detail.error` says a listed word, with a status the
//   list gives for it;
// - and each entry of `refused`, in an answer that went well, says one of the words an operation is
//   refused with.
//
// So a screen is tested against refusals a hub can give, and a word the hub renames fails here before a
// screen stops knowing it. The test that was answered fails when it ends, whatever it is about, and says
// which word. An answer that says no word is not read: a line of text, a page that is not the hub's.
//
// A test that has the hub say what no hub of ours says, on purpose, says so first: [anyRefusal].

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final Map<String, dynamic> _file = jsonDecode(File('test/refusals.json').readAsStringSync()) as Map<String, dynamic>;

/// Each word the hub refuses a call with (under `detail.error`), and every status it comes with.
final Map<String, List<int>> listedRefusals = {
  for (final MapEntry(key: word, value: statuses) in (_file['refusals'] as Map<String, dynamic>).entries)
    word: (statuses as List).cast<int>(),
};

/// Each word the hub refuses an operation with (under `error` of an entry of `refused`).
final Set<String> listedRefusedOperations = (_file['refused_operations'] as List).cast<String>().toSet();

/// How many times each word was read in this run of a test file.
final Map<String, int> refusalsRead = {};

/// What an answer with [status] and the JSON [body] says that the hub's list does not, a line for each
/// thing. None when all it says is listed, and when it says no word.
List<String> unlisted(int status, Object? body) {
  if (body is! Map) return const [];
  if (status < 400) {
    final refused = body['refused'];
    if (refused is! List) return const [];
    final found = <String>[];
    for (final entry in refused) {
      final word = entry is Map ? entry['error'] : null;
      if (word is! String) continue;
      if (listedRefusedOperations.contains(word)) {
        refusalsRead[word] = (refusalsRead[word] ?? 0) + 1;
      } else {
        found.add('an operation was refused with "$word", which is no word the hub refuses an operation with');
      }
    }
    return found;
  }
  final detail = body['detail'];
  final word = detail is Map ? detail['error'] : null;
  if (word is! String) return const [];
  final statuses = listedRefusals[word];
  if (statuses == null) return ['$status "$word": the hub lists no such word'];
  if (!statuses.contains(status)) {
    return ['$status "$word": the hub lists the word with ${statuses.join(' and ')}, not with $status'];
  }
  refusalsRead[word] = (refusalsRead[word] ?? 0) + 1;
  return const [];
}

final List<String> _found = [];
bool _telling = false;
bool _anything = false;

/// Reads an answer the pretend hub is about to give. A refusal with a word the hub does not list, or a
/// listed word with another status, fails the test that is running, when it ends: the answer goes out as
/// it was meanwhile, so the test goes on as it would.
void readRefusal(int status, Object? body) {
  if (_anything) return;
  _found.addAll(unlisted(status, body));
  if (_found.isEmpty || _telling) return;
  _telling = true;
  addTearDown(() {
    _telling = false;
    final said = takeUnlisted();
    if (said.isNotEmpty) {
      fail(
        'the pretend hub refused with a word the hub does not list (backend/src/pos/api/refusals.py):\n  '
        '${said.take(20).join('\n  ')}\n'
        'Have it say what the hub says there. If the hub is to say something new, list the word in the hub '
        'first, and write test/refusals.json again (POS_ROUTES_WRITE=1 pytest tests/contract). A test that '
        'has the hub say what no hub of ours says, on purpose, calls anyRefusal() first.',
      );
    }
  });
}

/// What the answers read so far said that is not listed, taken off: nothing is left to fail the test with.
/// For the test of this reading itself (test/refusals_test.dart).
List<String> takeUnlisted() {
  final said = List.of(_found);
  _found.clear();
  return said;
}

/// The test that is running has the hub refuse as it likes: one about what the app does with a word no hub
/// of ours says (another server at the address, a hub newer than the app).
void anyRefusal() {
  _anything = true;
  addTearDown(() => _anything = false);
}
