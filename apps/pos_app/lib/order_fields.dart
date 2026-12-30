/// The fields of an order a screen sets, each named once with what it holds.
///
/// An order's fields reach the hub as keys of an operation (`set_field`, `create`), and the hub declares
/// what each may hold (docs/operations.md). A screen that spelled them wrote a map: a key spelled another
/// way, or a number where words go, was found only by a test that happened to tap there. A screen names a
/// field here and says what it is set to (`Fields.stage('out')`, `Fields.driver.off`), and hands the lot
/// over as a [Changed]. The analyzer refuses a field that is not in the list and a value of another kind,
/// and test/order_fields_test.dart holds the list to the hub's declarations.
library;

import 'dart:math' as math;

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

/// What is said of an order's fields in one go: what a form changed on it, or what a new order opens with.
/// A field said twice is set to what was said last. It is never changed: [and], [only], [without] and the
/// rest each give another.
final class Changed {
  Changed(Iterable<Said> said) : _said = {for (final one in said) one.key: one.value};

  const Changed.nothing() : _said = const {};

  const Changed._(this._said);

  final Map<String, Object?> _said;

  bool get isEmpty => _said.isEmpty;

  /// Whether something is said of [field] here, be it that it is taken off.
  bool says(Field<Object> field) => _said.containsKey(field.key);

  /// What [field] is set to here: nothing where it is taken off, and where nothing is said of it.
  T? of<T extends Object>(Field<T> field) => switch (_said[field.key]) {
    final T value => value,
    _ => null,
  };

  /// This, and what [more] says: where both say a field, [more] stands.
  Changed and(Changed more) => Changed._({..._said, ...more._said});

  /// What this says of [fields], and of no other.
  Changed only(Iterable<Field<Object>> fields) {
    final keys = {for (final field in fields) field.key};
    return Changed._({
      for (final MapEntry(:key, :value) in _said.entries)
        if (keys.contains(key)) key: value,
    });
  }

  /// This, saying nothing of [fields].
  Changed without(Iterable<Field<Object>> fields) {
    final keys = {for (final field in fields) field.key};
    return Changed._({
      for (final MapEntry(:key, :value) in _said.entries)
        if (!keys.contains(key)) key: value,
    });
  }

  /// What this says that [was] does not say the same: what a form changed, of what it read.
  Changed otherThan(Changed was) => Changed._({
    for (final MapEntry(:key, :value) in _said.entries)
      if (value != was._said[key]) key: value,
  });

  /// Only what is set to something: a field taken off, and one set to no words, is left out. What a new
  /// order opens with says nothing of what was left empty.
  Changed get filled => Changed._({
    for (final MapEntry(:key, :value) in _said.entries)
      if (value != null && value != '') key: value,
  });

  /// The fields as an operation carries them, by their keys. For the builders of lib/order_ops.dart, for an
  /// order shown before any hub has it, and for a test: a screen hands the [Changed] itself over.
  Map<String, dynamic> get carried => {..._said};
}

/// The fields a screen sets, by what they are for.
abstract final class Fields {
  // --- what kind of check it is -----------------------------------------------------------------------------------

  /// `dine_in` or `takeout`.
  static const orderType = Field<String>._('order_type');

  /// A check with no table: a bar tab.
  static const tab = Field<bool>._('tab');

  /// The table's id on the floor, and how many sit at it.
  static const table = Field<String>._('table');
  static const guests = Field<int>._('guests');

  /// How many of the [guests] nobody counted: the seats of a table that was opened with a tap
  /// (docs/order-details.md, "A table"). A number of guests said without it was counted.
  static const guestsGuessed = Loose<int>._('guests_guessed');

  /// Whose check it is, by name and by staff id.
  static const server = Field<String>._('server');
  static const serverId = Field<String>._('server_id');

  // --- a to-go order's customer, and how it came ----------------------------------------------------------------

  /// How it came: `counter`, `phone`, `catering`.
  static const channel = Field<String>._('channel');

  static const customerName = Loose<String>._('customer_name');
  static const phone = Loose<String>._('phone');
  static const email = Field<String>._('email');

  /// The language its customer is written to in.
  static const locale = Field<String>._('locale');

  // --- when it is for ---------------------------------------------------------------------------------------------

  /// The customer named its time.
  static const forLater = Field<bool>._('for_later');

  /// When it is promised for (ms), and how many minutes it was quoted.
  static const promisedAt = Loose<int>._('promised_at');
  static const quotedMinutes = Field<int>._('quoted_minutes');

  // --- how it leaves ----------------------------------------------------------------------------------------------

  /// `pickup` or `delivery`, where to, and the note for the driver or about the event.
  static const handover = Field<String>._('handover');
  static const address = Field<String>._('address');
  static const eventNote = Field<String>._('event_note');

  /// How many a catering order feeds. Not a table's [guests].
  static const eventGuests = Loose<int>._('event_guests');

  /// What the delivery costs, as a form picked it (`FeePick.field` of lib/delivery_fee.dart).
  static const deliveryFee = Loose<Map<String, dynamic>>._('delivery_fee');

  /// Where a to-go order stands: `new`, `ready`, `out`, `picked_up`.
  static const stage = Field<String>._('stage');

  /// Who has a delivery that is out, by name and by staff id.
  static const driver = Loose<String>._('driver');
  static const driverId = Loose<String>._('driver_id');

  /// When a delivery left with its driver (ms).
  static const outAt = Field<int>._('out_at');

  /// Every field there is here, for the test that holds each to the hub's declaration.
  static const all = <Field<Object>>[
    orderType,
    tab,
    table,
    guests,
    guestsGuessed,
    server,
    serverId,
    channel,
    customerName,
    phone,
    email,
    locale,
    forLater,
    promisedAt,
    quotedMinutes,
    handover,
    address,
    eventNote,
    eventGuests,
    deliveryFee,
    stage,
    driver,
    driverId,
    outAt,
  ];
}

/// How many of the guests a check with these [fields] counts nobody counted (`Fields.guestsGuessed`): none
/// where the number is somebody's, and never more than there are.
int guessedGuests(Map<String, dynamic> fields) => switch ((fields['guests'], fields['guests_guessed'])) {
  (final int guests, final int guessed) when guests > 0 && guessed > 0 => math.min(guests, guessed),
  _ => 0,
};

/// Whether a check came from the old DOS POS (`old_pos` among its fields, which only the hub writes): the
/// list of checks and the floor map mark such a check "DOS".
bool fromOldPos(Map<String, dynamic> fields) => fields['old_pos'] is Map;

/// The number a check has on the old DOS POS and the business day it was rung there (`2026-12-13`); null for a
/// check that did not come from it.
({String number, String day})? oldPosOrigin(Map<String, dynamic> fields) => switch (fields['old_pos']) {
  final Map<dynamic, dynamic> from => (number: '${from['number'] ?? ''}'.trim(), day: '${from['day'] ?? ''}'),
  _ => null,
};

/// The server of a check that came from the old POS (`old_pos` among its fields, which only the hub writes),
/// as the old POS names them (`MGR`); null for any other check, and for one the old POS named no server on.
/// Nobody signed in here opened such a check, so its row in the list and its own screen say whose it is.
String? oldPosServer(Map<String, dynamic> fields) {
  if (!fromOldPos(fields)) return null;
  final server = fields['server']?.toString().trim() ?? '';
  return server.isEmpty ? null : server;
}
