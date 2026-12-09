// No screen spells an operation (audit of 2026-12-08, item 19).
//
// An operation is a kind and a map of keys, and the hub declares what each kind may carry
// (docs/operations.md). The screens spelled them where they said them: `_append('set_field', {...})` at
// seventeen places of the order screen, and loose records in its batches, on the home screen and where a
// to-go order is handed over. A key spelled wrong at one of them was found only by a test that happened to
// tap there. They ask for each by what it is for now: lib/order_ops.dart for what is said one at a time, and
// line_ops.dart, moves.dart, split.dart and kitchen_screen.dart for a line changed, a check moved, a check
// parted and a dish made. order_ops_test.dart holds what those make to the hub's declarations.
//
// This reads the screens for one that has gone back to spelling an operation, and says the file and the
// line.
//
// A screen that knows part of an operation hands it over in a type of its own: the word a void carries
// (`VoidWord` of lib/voids.dart) and what a chosen discount says of itself (`DiscountSaid` of
// lib/pricing.dart). Both were maps the screen spelled, key by key, in four files. The fields of an order
// are named from one list (`Fields` of lib/order_fields.dart) where a delivery is handed to its driver or
// taken back and where a to-go order moves a stage. What is still handed over as a map is named at the foot
// of this file: the fields an order opens with, the fields its details change, and what the menu was asked.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'operations.dart';

final String _kinds = (declaredKinds.toList()..sort()).join('|');

/// A record that opens with the name of a kind: `('fire', {'course': course})`. A call is not one (the
/// character before its bracket belongs to a name), so `capture('create', opId: id)` is let be.
final _record = RegExp("(?<![\\w>)\\]])\\(\\s*'($_kinds)'\\s*,");

/// The name of a kind with a map written out after it, whatever it is handed to:
/// `add(orderId, 'set_field', {'guests': 2})`.
final _kindThenMap = RegExp("'($_kinds)'\\s*,\\s*(?:<[^>]*>\\s*)?\\{");

/// The outbox's way in for one operation by its kind and its map. A screen hands over what a builder made.
final _oneByHand = RegExp(r'\boutbox\s*\.\s*add\(');

/// Where [source] spells an operation: the number of the line each one opens on, and the line. A line that
/// is a comment is not read.
List<String> spelled(String source) {
  final lines = source.split('\n');
  final starts = <int>[0];
  for (final line in lines) {
    starts.add(starts.last + line.length + 1);
  }
  int lineOf(int offset) => starts.lastIndexWhere((start) => start <= offset);
  final records = _record.allMatches(source).toList();
  final at = <int>{
    for (final match in records) lineOf(match.start),
    for (final match in _kindThenMap.allMatches(source))
      // (the record it is in was found already, on the line its bracket opens)
      if (!records.any((record) => record.start < match.start && match.start < record.end)) lineOf(match.start),
    for (final match in _oneByHand.allMatches(source)) lineOf(match.start),
  }.toList()..sort();
  return [
    for (final line in at)
      if (!lines[line].trimLeft().startsWith('//')) '${line + 1}: ${lines[line].trim()}',
  ];
}

void main() {
  test('the reading finds an operation spelled by hand, however it is handed over', () {
    expect(spelled("    await _append('set_field', {'guests': seats});"), hasLength(1));
    expect(spelled("      ('fire', {'course': course}),"), hasLength(1));
    expect(spelled("      ('add_line', _lineData(chosen, seat: line.seat)),"), hasLength(1));
    expect(spelled("    if (stage == 'picked_up') ('close', {}),"), hasLength(1));
    expect(spelled("    return [\n      (\n        'set_field',\n        {\n          'stage': stage,"), hasLength(1));
    expect(spelled("    await widget.outbox.add(orderId, 'create', {\n      ...fields,"), hasLength(1));
    expect(spelled('    await widget.outbox.add(orderId, kind, data);'), hasLength(1));
    expect(spelled("    final ops = <Op>[('pay', <String, dynamic>{'payment_id': id})];"), hasLength(1));
  });

  test('and lets be what is no operation, and an operation a builder made', () {
    expect(spelled("    unawaited(widget.photos.capture('create', opId: ids.first));"), isEmpty);
    expect(spelled('    await _append(guestsOp(seats));'), isEmpty);
    expect(spelled("    await _appendAll([..._settleQuote(order), fireOp('*')]);"), isEmpty);
    expect(spelled("    if (choice.op == 'remove_discount') return;"), isEmpty);
    expect(spelled("        if (kind == 'void_line' || (kind == 'set_line' && data.containsKey('qty')))"), isEmpty);
    expect(spelled("    // once it was ('fire', {'course': course}) here"), isEmpty);
    expect(spelled('    await widget.outbox.addAll(orderId, ops);'), isEmpty);
    expect(spelled("    widget.outbox.addListener(_onOutbox);"), isEmpty);
  });

  test('no screen spells an operation: each asks a builder for it', () {
    final files = Directory('lib/screens').listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThan(200), reason: 'the screens are read from lib/screens');
    final found = [
      for (final file in files)
        if (file.path.endsWith('.dart'))
          for (final where in spelled(file.readAsStringSync())) '${file.path}:$where',
    ];
    expect(found, isEmpty, reason: 'an operation spelled in a screen: ask lib/order_ops.dart for it');
  });

  test('no screen spells the word of a void or what a discount says of itself', () {
    // (both open with the reason, and no other map a screen writes has one)
    final reason = RegExp("(?<=[{,]\\s*)'reason'\\s*:");
    expect(reason.hasMatch("    return {'reason': reason.id, 'by': ?_staffName};"), isTrue);
    expect(reason.hasMatch("  data: {\n    'kind': kind,\n    'reason': rule.code,"), isTrue);
    expect(reason.hasMatch("    final word = many == 1 ? 'reason' : 'reasons';"), isFalse);
    expect(reason.hasMatch('    return VoidWord(reason: reason.id, by: _staffName);'), isFalse);
    final found = [
      for (final file in Directory('lib/screens').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && reason.hasMatch(file.readAsStringSync())) file.path,
    ]..sort();
    expect(found, isEmpty, reason: 'say it with VoidWord (lib/voids.dart) or DiscountSaid (lib/pricing.dart)');
  });

  test(
    'a builder is handed a map for what an order opens with, what its details change and what the menu was asked',
    () {
      // a parameter that is a map, and the function it is of
      final function = RegExp(r'^(?:  )?[\w<>?, ]+ (\w+)\(', multiLine: true);
      final handed = RegExp(r'(?:[(\[{,]\s*|required\s+)Map<String, dynamic>\s+(\w+)');
      final found = <String>[];
      for (final path in ['lib/order_ops.dart', 'lib/line_ops.dart']) {
        final source = File(path).readAsStringSync();
        final functions = function.allMatches(source).toList();
        for (final match in handed.allMatches(source)) {
          final of = functions.lastWhere((f) => f.start < match.start);
          found.add('${of.group(1)}: ${match.group(1)}');
        }
      }
      expect(found, ['createOp: opened', 'looseFieldsOp: changed', 'addLineOp: request']);
    },
  );

  test('only the order screen says fields as a map: its details, and the number of a guest at a table', () {
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && file.readAsStringSync().contains('looseFieldsOp(')) file.path,
    ]..sort();
    expect(found, ['lib/order_ops.dart', 'lib/screens/order/customer.dart', 'lib/screens/order/details.dart']);
  });
}
