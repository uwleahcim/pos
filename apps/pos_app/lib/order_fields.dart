/// The fields of an order a screen sets, each named once with what it holds.
///
/// An order's fields reach the hub as keys of an operation (`set_field`, `create`), and the hub declares
/// what each may hold (docs/operations.md). A screen that spelled them wrote a map: a key spelled another
/// way, or a number where words go, was found only by a test that happened to tap there. A screen names a
/// field here and says what it is set to (`Fields.stage('out')`, `Fields.driver.off`), and hands the lot
/// over as a [Changed]. The analyzer refuses a field that is not in the list and a value of another kind,
/// and test/order_fields_test.dart holds the list to the hub's declarations.
library;

/// A field of an order: the [key] the hub keeps it under, and in its type what it holds.
final class Field<T extends Object> {
  const Field._(this.key);

  final String key;

  /// This field, set to [value].
  Said call(T value) => Said._(key, value);

  /// Whether [value] is of the kind this field holds.
  bool holds(Object? value) => value is T;
}

/// A field that can be taken off an order again: set to nothing, it is gone from it. The hub's declaration
/// says which fields can.
final class Loose<T extends Object> extends Field<T> {
  const Loose._(super.key) : super._();

  /// This field, taken off the order.
  Said get off => Said._(key, null);

  /// This field set to [value], or taken off the order where there is none.
  Said orOff(T? value) => Said._(key, value);
}

/// A field with what it is set to: nothing where it is taken off the order. Only a [Field] makes one.
final class Said {
  const Said._(this.key, this.value);

  final String key;
  final Object? value;
}

/// What is said of an order's fields in one go: what a form changed on it. A field said twice is set to
/// what was said last.
final class Changed {
  Changed(Iterable<Said> said) : _said = {for (final one in said) one.key: one.value};

  final Map<String, Object?> _said;

  bool get isEmpty => _said.isEmpty;

  /// The fields as an operation carries them, by their keys. For the builders of lib/order_ops.dart and for
  /// a test: a screen hands the [Changed] itself over.
  Map<String, dynamic> get carried => {..._said};
}

/// The fields a screen sets, by what they are for.
abstract final class Fields {
  /// Where a to-go order stands: `new`, `ready`, `out`, `picked_up`.
  static const stage = Field<String>._('stage');

  /// Who has a delivery that is out, by name and by staff id.
  static const driver = Loose<String>._('driver');
  static const driverId = Loose<String>._('driver_id');

  /// When a delivery left with its driver (ms).
  static const outAt = Field<int>._('out_at');

  /// Every field there is here, for the test that holds each to the hub's declaration.
  static const all = <Field<Object>>[stage, driver, driverId, outAt];
}
