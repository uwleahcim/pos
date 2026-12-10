// The fields of an order a screen sets are named once, each with what it holds (lib/order_fields.dart).
//
// A screen wrote the fields it changed as a map, and the map was handed to the builder of the operation:
// `{'stage': 'out', 'driver': driver.name, ...}`. The analyzer reads a key as any string and a value as
// anything, so a field spelled another way, or a number where the hub keeps words, was found by the pretend
// hub only where a test happened to send it. A field is named from `Fields` now, with its kind in its type.
//
// Here: every field of that list is one the hub declares for a field that is set (`SetFieldSent` of
// test/operations.json, which the hub's tests write) and for an order that opens (`CreateSent`), holds the
// kind the hub declares, and can be taken off the order where the hub says it can and nowhere else. And
// what a form says of the fields (`Changed`) can be read, put together and compared without a key.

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
/// cleared, and `object` for a thing with keys of its own. Null where it declares no such key.
Set<String>? _declared(String schema, String key) {
  final properties = (_schemas[schema] as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
  final said = properties[key];
  if (said is! Map<String, dynamic>) return null;
  final kinds = [if (said['anyOf'] case final List<dynamic> one) ...one.cast<Map<String, dynamic>>() else said];
  return {for (final kind in kinds) kind.containsKey(r'$ref') ? 'object' : '${kind['type']}'};
}

/// A value of each kind a field's type can stand for.
const _samples = <String, Object>{'string': 'words', 'integer': 7, 'boolean': true, 'object': <String, dynamic>{}};

void main() {
  test('every field is one the hub declares, for a field that is set and for an order that opens', () {
    expect(Fields.all, isNotEmpty);
    expect({for (final field in Fields.all) field.key}.length, Fields.all.length, reason: 'a key named twice');
    for (final field in Fields.all) {
      expect(_declared('SetFieldSent', field.key), isNotNull, reason: '${field.key}: no field of a set_field');
      expect(_declared('CreateSent', field.key), isNotNull, reason: '${field.key}: no field of a create');
    }
  });

  test('a field holds one kind, and it is one the hub declares for it', () {
    for (final field in Fields.all) {
      final kinds = _declared('SetFieldSent', field.key)!.difference({'null'});
      final held = [
        for (final MapEntry(key: kind, value: sample) in _samples.entries)
          if (field.holds(sample)) kind,
      ];
      expect(held, hasLength(1), reason: '${field.key}: it holds $held');
      // (the hub keeps a table's id as it came, words or a number: the app's is words)
      expect(kinds, contains(held.single), reason: '${field.key} holds a ${held.single} ($kinds declared)');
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

  group('what was said of the fields can be read and put together', () {
    final opening = Changed([
      Fields.orderType('takeout'),
      Fields.channel('phone'),
      Fields.customerName('Chen'),
      Fields.email(''),
      Fields.eventGuests.off,
    ]);

    test('what a field is set to, and whether anything is said of it', () {
      expect(opening.of(Fields.channel), 'phone');
      expect(opening.of(Fields.eventGuests), isNull);
      expect(opening.says(Fields.eventGuests), isTrue, reason: 'taken off is said');
      expect(opening.of(Fields.phone), isNull);
      expect(opening.says(Fields.phone), isFalse);
      const Field<Object> any = Fields.customerName;
      expect(opening.of(any), 'Chen', reason: 'read without knowing its kind');
      expect(const Changed.nothing().isEmpty, isTrue);
    });

    test('two sayings together: the later one stands, and neither is changed by it', () {
      final later = Changed([Fields.channel('catering'), Fields.forLater(true)]);
      final both = opening.and(later);
      expect(both.carried, {
        'order_type': 'takeout',
        'channel': 'catering',
        'customer_name': 'Chen',
        'email': '',
        'event_guests': null,
        'for_later': true,
      });
      expect(opening.of(Fields.channel), 'phone');
      expect(later.says(Fields.customerName), isFalse);
    });

    test('only some fields of it, and all of it but some', () {
      expect(opening.only([Fields.channel, Fields.phone]).carried, {'channel': 'phone'});
      expect(opening.without([Fields.channel, Fields.eventGuests, Fields.email]).carried, {
        'order_type': 'takeout',
        'customer_name': 'Chen',
      });
    });

    test('what differs from what was read: a field set otherwise, one taken off, one newly said', () {
      final was = Changed([Fields.handover('pickup'), Fields.address(''), Fields.eventGuests(30)]);
      final now = Changed([
        Fields.handover('delivery'),
        Fields.address(''),
        Fields.eventGuests.off,
        Fields.eventNote('Side door'),
      ]);
      expect(now.otherThan(was).carried, {'handover': 'delivery', 'event_guests': null, 'event_note': 'Side door'});
      expect(was.otherThan(was).isEmpty, isTrue);
    });

    test('what a new order opens with says nothing of what was left empty or taken off', () {
      expect(opening.filled.carried, {'order_type': 'takeout', 'channel': 'phone', 'customer_name': 'Chen'});
      expect(Changed([Fields.forLater(false), Fields.guests(0)]).filled.carried, {'for_later': false, 'guests': 0});
    });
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
  final Field<Map<String, dynamic>> thing => thing(value as Map<String, dynamic>),
  _ => throw StateError('${field.key}: a field of a kind this test has no sample of'),
};
