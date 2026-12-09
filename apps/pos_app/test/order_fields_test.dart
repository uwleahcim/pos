// The fields of an order a screen sets are named once, each with what it holds (lib/order_fields.dart).
//
// A screen wrote the fields it changed as a map, and the map was handed to the builder of the operation:
// `{'stage': 'out', 'driver': driver.name, ...}`. The analyzer reads a key as any string and a value as
// anything, so a field spelled another way, or a number where the hub keeps words, was found by the pretend
// hub only where a test happened to send it. A field is named from `Fields` now, with its kind in its type.
//
// Here: every field of that list is one the hub declares for a field that is set (`SetFieldSent` of
// test/operations.json, which the hub's tests write) and for an order that opens (`CreateSent`), holds the
// kind the hub declares, and can be taken off the order where the hub says it can and nowhere else.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/order_ops.dart';

import 'operations.dart';

final Map<String, dynamic> _schemas =
    (jsonDecode(File('test/operations.json').readAsStringSync()) as Map<String, dynamic>)['schemas']
        as Map<String, dynamic>;

/// What the hub declares of a key of [schema]: the kinds it may hold, `null` among them where it may be
/// cleared. Null where it declares no such key.
Set<String>? _declared(String schema, String key) {
  final properties = (_schemas[schema] as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
  final said = properties[key];
  if (said is! Map<String, dynamic>) return null;
  final kinds = [if (said['anyOf'] case final List<dynamic> one) ...one.cast<Map<String, dynamic>>() else said];
  return {for (final kind in kinds) '${kind['type'] ?? kind[r'$ref']}'};
}

/// A value of each kind a field's type can stand for.
const _samples = <String, Object>{'string': 'words', 'integer': 7, 'boolean': true};

void main() {
  test('every field is one the hub declares, for a field that is set and for an order that opens', () {
    expect(Fields.all, isNotEmpty);
    expect({for (final field in Fields.all) field.key}.length, Fields.all.length, reason: 'a key named twice');
    for (final field in Fields.all) {
      expect(_declared('SetFieldSent', field.key), isNotNull, reason: '${field.key}: no field of a set_field');
      expect(_declared('CreateSent', field.key), isNotNull, reason: '${field.key}: no field of a create');
    }
  });

  test('a field holds the kind the hub declares for it, and no other', () {
    for (final field in Fields.all) {
      final kinds = _declared('SetFieldSent', field.key)!.difference({'null'});
      for (final MapEntry(key: kind, value: sample) in _samples.entries) {
        expect(field.holds(sample), kinds.contains(kind), reason: '${field.key} and a $kind ($kinds declared)');
      }
      expect(field.holds(null), isFalse, reason: '${field.key}: nothing is no value of a field');
    }
  });

  test('a field can be taken off the order where the hub says it can, and nowhere else', () {
    for (final field in Fields.all) {
      final clears = _declared('SetFieldSent', field.key)!.contains('null');
      expect(field is Loose, clears, reason: '${field.key}: the hub ${clears ? 'lets' : 'does not let'} it be cleared');
    }
  });

  test('what is said of the fields goes under their keys, and what is said last stands', () {
    final said = Changed([Fields.stage('out'), Fields.driver('Tom'), Fields.outAt(1234), Fields.stage('ready')]);
    expect(said.carried, {'stage': 'ready', 'driver': 'Tom', 'out_at': 1234});
    expect(said.isEmpty, isFalse);
    expect(Changed(const []).isEmpty, isTrue);
    expect(Changed(const []).carried, isEmpty);
  });

  test('a field taken off is carried as nothing, set or not', () {
    expect(Changed([Fields.driver.off]).carried, {'driver': null});
    expect(Changed([Fields.driver.orOff(null), Fields.driverId.orOff('d1')]).carried, {
      'driver': null,
      'driver_id': 'd1',
    });
  });

  test('what is carried is a copy: nobody changes what was said through it', () {
    final said = Changed([Fields.stage('ready')]);
    said.carried['stage'] = 'out';
    expect(said.carried, {'stage': 'ready'});
  });

  test('every field, set to a value of its kind, fits what the hub declares for a field that is set', () {
    for (final field in Fields.all) {
      final sample = _samples.values.firstWhere(field.holds);
      final (kind, data) = fieldsOp(Changed([_set(field, sample)]));
      expect(misfits(kind, data), isEmpty, reason: field.key);
      if (field is Loose) expect(misfits(kind, fieldsOp(Changed([field.off])).$2), isEmpty, reason: field.key);
    }
  });
}

/// [field] set to [value], for a test that goes through every field without knowing its kind.
Said _set(Field<Object> field, Object value) => switch (field) {
  final Field<String> words => words(value as String),
  final Field<int> number => number(value as int),
  final Field<bool> yes => yes(value as bool),
  _ => throw StateError('${field.key}: a field of a kind this test has no sample of'),
};
