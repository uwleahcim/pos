/// What the restaurant says of itself (`GET/PUT /settings/restaurant`): its name, where it is, how to reach
/// it and when it is open. A manager types these once (Location settings, "Restaurant details") and the
/// papers print them: a bill's layout has a piece for each, and a custom text or a 2D barcode on any paper
/// can ask for one (`{restaurant_phone}`).
library;

import 'package:flutter/foundation.dart';

import 'words.dart' show together;

/// The most lines the address or the hours take, and the longest line of any detail, as the hub holds them.
const maxRestaurantLines = 8;
const maxRestaurantLine = 64;

/// A box's text as the lines the hub keeps: an empty line between two others is a gap on the paper, the ones
/// at either end are dropped.
List<String> restaurantLines(String text) {
  final lines = [for (final line in text.split('\n')) line.trim().replaceAll(RegExp(r'\s+'), ' ')];
  while (lines.isNotEmpty && lines.first.isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines;
}

@immutable
class RestaurantDetails {
  const RestaurantDetails({
    this.name = '',
    this.address = const [],
    this.phone = '',
    this.fax = '',
    this.email = '',
    this.website = '',
    this.hours = const [],
    this.saved = true,
    this.madeUp = false,
  });

  factory RestaurantDetails.fromJson(Map<String, dynamic> json) => RestaurantDetails(
    name: json['name'] as String? ?? '',
    address: [for (final line in json['address'] as List) line.toString()],
    phone: json['phone'] as String? ?? '',
    fax: json['fax'] as String? ?? '',
    email: json['email'] as String? ?? '',
    website: json['website'] as String? ?? '',
    hours: [for (final line in json['hours'] as List) line.toString()],
    saved: json['saved'] as bool? ?? true,
    madeUp: json['made_up'] as bool? ?? false,
  );

  /// The restaurant on a sample paper while a hub says nothing of it (an older hub): a name, an address and
  /// the rest, so that every piece of a layout has something to show. As the hub's own made-up one.
  static const sample = RestaurantDetails(
    name: 'Golden Dragon Kitchen',
    address: ['142 Harbor Ave', 'Winchester, MA 01890'],
    phone: '(781) 555-0199',
    fax: '(781) 555-0198',
    email: 'hello@goldendragon.example',
    website: 'goldendragon.example',
    hours: ['Mon-Thu 11:30 AM - 9:30 PM', 'Fri-Sat 11:30 AM - 10:30 PM', 'Sun 12:00 PM - 9:30 PM'],
    madeUp: true,
  );

  final String name;

  /// Where it is, a line each, as on an envelope.
  final List<String> address;
  final String phone;
  final String fax;
  final String email;
  final String website;

  /// When it is open, a line for each stretch of the week.
  final List<String> hours;

  /// False until a manager has saved the details once: the name and the address are then the lines that
  /// were typed at the top of the bill, which the hub carries over so that the bill prints as it did.
  final bool saved;

  /// On a sample: the hub made these up, because the location has said nothing of itself yet.
  final bool madeUp;

  /// Nothing was typed at all.
  bool get isEmpty =>
      name.isEmpty &&
      address.every((line) => line.isEmpty) &&
      phone.isEmpty &&
      fax.isEmpty &&
      email.isEmpty &&
      website.isEmpty &&
      hours.every((line) => line.isEmpty);

  /// The details as the hub takes them.
  Map<String, dynamic> toJson() => {
    'name': name,
    'address': address,
    'phone': phone,
    'fax': fax,
    'email': email,
    'website': website,
    'hours': hours,
  };

  /// Each detail as the words a custom text or a 2D barcode puts in for its placeholder, as the hub does:
  /// the address on one line and the hours a line each.
  Map<String, String> get words => {
    'restaurant_address': address.where((line) => line.isNotEmpty).join(', '),
    'restaurant_phone': phone,
    'restaurant_fax': fax,
    'restaurant_email': email,
    'restaurant_website': website,
    'restaurant_hours': hours.join('\n'),
  };

  /// One line on the details for the row that opens them: the name, the street and the phone number.
  String get line {
    final said = [name, address.where((line) => line.isNotEmpty).firstOrNull ?? '', together(phone)];
    final known = said.where((part) => part.isNotEmpty).join(' · ');
    return known.isEmpty ? 'Nothing typed yet: the bill has no heading' : known;
  }

  @override
  bool operator ==(Object other) =>
      other is RestaurantDetails &&
      other.name == name &&
      listEquals(other.address, address) &&
      other.phone == phone &&
      other.fax == fax &&
      other.email == email &&
      other.website == website &&
      listEquals(other.hours, hours) &&
      other.saved == saved &&
      other.madeUp == madeUp;

  @override
  int get hashCode =>
      Object.hash(name, Object.hashAll(address), phone, fax, email, website, Object.hashAll(hours), saved, madeUp);
}
