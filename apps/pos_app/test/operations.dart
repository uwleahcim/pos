// Every operation the app's tests send is read against what its kind declares (docs/operations.md).
//
// The hub declares what each kind of operation carries in its `data` (`backend/src/pos/api/operations.py`),
// and its own tests hold every operation they store to that. `test/operations.json` is those declarations,
// written out by the hub's tests (`backend/tests/contract/test_operations.py`); it changes when a declared
// kind does, and then the app's tests run.
//
// The pretend hub of the screen tests (`test/hub.dart`) hands every batch it is sent to [readOperations].
// An operation may carry:
//
// - no key its kind does not declare, at any depth (a new key: say it in the hub's declaration first, so the
//   hub's side knows of it);
// - every key its kind always has (a dish's `line_id`, a payment's `payment_id`);
// - no value of another kind: a number where a string is declared, `null` where none is allowed.
//
// The test that sent it fails when it ends, whatever the test is about, and says which key.
//
// A test that sends what no screen writes, on purpose, says so first: [anyOperation].

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final Map<String, dynamic> _file = jsonDecode(File('test/operations.json').readAsStringSync()) as Map<String, dynamic>;
final Map<String, dynamic> _schemas = _file['schemas'] as Map<String, dynamic>;
final Map<String, dynamic> _kinds = _file['kinds'] as Map<String, dynamic>;

/// Every kind of operation the hub declares.
Set<String> get declaredKinds => _kinds.keys.toSet();

/// How many operations of each kind [readOperations] has read in this run of a test file.
final Map<String, int> operationsRead = {};

/// What [data] carries that an operation of [kind] does not declare, a line for each thing: where it is,
/// what is wrong and what is there. None when it fits.
List<String> misfits(String kind, Object? data) {
  final name = _kinds[kind];
  if (name is! String) return ['no kind of operation is called "$kind"'];
  final found = <String>[];
  _read(data, _schemas[name] as Map<String, dynamic>, '', found);
  return found;
}

/// What a declaration says its value is: `object`, `string`, ... or null where it says nothing or several.
String? _kindOf(Map<String, dynamic> schema) {
  final ref = schema[r'$ref'];
  if (ref is String) return _kindOf(_schemas[ref.split('/').last] as Map<String, dynamic>);
  final type = schema['type'];
  return type is String ? (type == 'integer' ? 'number' : type) : null;
}

String _kindOfValue(Object? value) => switch (value) {
  null => 'null',
  bool() => 'boolean',
  num() => 'number',
  String() => 'string',
  List() => 'array',
  _ => 'object',
};

String _shown(Object? value) {
  final text = jsonEncode(value);
  return text.length > 60 ? '${text.substring(0, 60)}...' : text;
}

void _read(Object? value, Map<String, dynamic> schema, String at, List<String> found) {
  final ref = schema[r'$ref'];
  if (ref is String) {
    _read(value, _schemas[ref.split('/').last] as Map<String, dynamic>, at, found);
    return;
  }
  final oneOf = schema['anyOf'];
  if (oneOf is List) {
    // It fits when it fits one of them. When it fits none: what was said by the nearest of them, which is
    // one of the value's own kind where there is one (an object is read as the object it should be, and
    // not told it should be null).
    List<String>? nearest;
    var ofItsKind = false;
    for (final one in oneOf.cast<Map<String, dynamic>>()) {
      final said = <String>[];
      _read(value, one, at, said);
      if (said.isEmpty) return;
      final kind = _kindOf(one) == _kindOfValue(value);
      if (nearest == null || (kind && !ofItsKind) || (kind == ofItsKind && said.length < nearest.length)) {
        nearest = said;
        ofItsKind = kind;
      }
    }
    found.addAll(nearest ?? const []);
    return;
  }
  final where = at.isEmpty ? '(the data)' : at;
  void wrong(String what) => found.add('$where: should be $what (it is ${_shown(value)})');
  switch (schema['type']) {
    case null:
      return; // anything: the declaration says nothing of its kind
    case 'null':
      if (value != null) wrong('null');
    case 'boolean':
      if (value is! bool) wrong('true or false');
    case 'integer':
      if (value is! int) wrong('a whole number');
    case 'number':
      if (value is! num) wrong('a number');
    case 'string':
      final pattern = schema['pattern'];
      if (value is! String) {
        wrong('a string');
      } else if (pattern is String && !RegExp(pattern).hasMatch(value)) {
        wrong('a string like $pattern');
      }
    case 'array':
      if (value is! List) {
        wrong('a list');
      } else if (schema['items'] is Map<String, dynamic>) {
        for (var i = 0; i < value.length; i++) {
          _read(value[i], schema['items'] as Map<String, dynamic>, at.isEmpty ? '$i' : '$at.$i', found);
        }
      }
    case 'object':
      if (value is! Map) {
        wrong('an object');
        return;
      }
      final properties = schema['properties'] as Map<String, dynamic>?;
      final others = schema['additionalProperties'];
      for (final key in (schema['required'] as List? ?? const []).cast<String>()) {
        if (!value.containsKey(key)) found.add('${at.isEmpty ? key : '$at.$key'}: is always there, and is not');
      }
      for (final entry in value.entries) {
        final key = '${entry.key}';
        final here = at.isEmpty ? key : '$at.$key';
        if (properties != null && properties.containsKey(key)) {
          _read(entry.value, properties[key] as Map<String, dynamic>, here, found);
        } else if (others is Map<String, dynamic>) {
          _read(entry.value, others, here, found);
        } else if (properties != null) {
          found.add('$here: the declaration names no such key (it is ${_shown(entry.value)})');
        }
      }
    default:
      throw StateError('test/operations.dart reads no "${schema['type']}" yet ($where)');
  }
}

final List<String> _found = [];
bool _telling = false;
bool _anything = false;

/// Reads a batch the pretend hub was sent. An operation that does not fit its kind fails the test that is
/// running, when it ends: the hub answers as a hub does meanwhile, so the test goes on as it would.
void readOperations(Iterable<Map<String, dynamic>> ops) {
  if (_anything) return;
  for (final op in ops) {
    final kind = '${op['kind']}';
    operationsRead[kind] = (operationsRead[kind] ?? 0) + 1;
    _found.addAll([for (final said in misfits(kind, op['data'])) '$kind ${op['op_id']}: $said']);
  }
  if (_found.isEmpty || _telling) return;
  _telling = true;
  addTearDown(() {
    _telling = false;
    final said = takeMisfits();
    if (said.isNotEmpty) {
      fail(
        'the app sent an operation its kind does not declare (backend/src/pos/api/operations.py):\n  '
        '${said.take(20).join('\n  ')}\n'
        'If the operation is right, say so in the hub\'s declaration, and write test/operations.json again '
        '(POS_ROUTES_WRITE=1 pytest tests/contract). A test that sends what no screen writes, on purpose, '
        'calls anyOperation() first.',
      );
    }
  });
}

/// What the operations read so far did not fit, taken off: nothing is left to fail the test with. For the
/// test of this reading itself (test/operations_test.dart).
List<String> takeMisfits() {
  final said = List.of(_found);
  _found.clear();
  return said;
}

/// The test that is running sends what it likes: one about what the app does with an operation no screen
/// of ours writes (a queue from an older build, a made-up kind).
void anyOperation() {
  _anything = true;
  addTearDown(() => _anything = false);
}
