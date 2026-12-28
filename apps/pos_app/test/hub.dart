import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/customers.dart' show customerDigits, phoneDigits;
import 'package:pos_app/device_keys.dart';
import 'package:pos_app/menu_admin.dart' show keyOf;
import 'package:pos_app/money.dart' show cents, money;
import 'package:pos_app/outbox.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/powers.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/print_sizes.dart';
import 'package:pos_app/printers.dart' show PrinterConfig;
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/restaurant.dart';
import 'package:pos_app/screens/home_bar.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'operations.dart';
import 'refusals.dart';

/// What a call that makes a new thing carried, without the id the screen named the thing by (`MadeOnce`).
/// The id is checked here: every such call has one, in the one shape the hub takes (`pos.api.once`).
Map<String, dynamic> unnamed(Map<String, dynamic> body) {
  expect(
    body['id'],
    matches(RegExp(r'^[0-9a-f]{32}$')),
    reason: "a new thing goes to the hub under an id of the screen's making",
  );
  return {...body}..remove('id');
}

/// A pretend hub and a terminal talking to it, for the screen tests.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// An answer as the hub sends it: JSON in UTF-8, said to be JSON, so that a name in Chinese or a "·" reads
/// in the app as it was written. Where it refuses with a word, the word is one the hub lists
/// (test/refusals.dart).
http.Response json(Object body, [int status = 200]) {
  readRefusal(status, body);
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const {'content-type': 'application/json'},
  );
}

/// What a call runs into that finds no way to the hub at all (the pretend hub's `…Down`): it never left, so what it
/// was to change is as it was. An answer that is lost on its way back is another thing ([Hub.deaf]).
const noWay = SocketException('No route to host');

/// What a hub answers a manager's call it turns away with [status]: its word for who must sign in (401) or
/// who may not (403), and for anything else its words alone, as a hub's fault or a line of text comes.
http.Response turnedAway(int status, String? message) => json({
  'detail': switch (status) {
    401 => {'error': 'sign_in', 'message': message},
    403 => {'error': 'not_allowed', 'message': message},
    _ => message ?? 'Internal Server Error',
  },
}, status);

const standard = [
  {'id': 'drinks', 'name': 'Drinks'},
  {'id': '1', 'name': 'Appetizers'},
  {'id': '2', 'name': 'Entrees'},
  {'id': '3', 'name': 'Dessert'},
];

Map<String, dynamic> table(String id, Map<String, dynamic> lines) => {
  'order_id': id,
  'status': 'open',
  'fields': {'table': 'A1', 'guests': 2, 'order_type': 'dine_in'},
  'lines': lines,
  'fired': <String, dynamic>{},
  'payments': <String, dynamic>{},
};

/// An order as a hub answers it: what a test left out of its own ([Hub.orders]) is there all the same, and empty.
Map<String, dynamic> answeredOrder(Map<String, dynamic> order) => {
  for (final part in const ['fields', 'lines', 'fired', 'discounts', 'charges', 'payments']) part: <String, dynamic>{},
  'allergies': const [],
  ...order,
};

/// An order as the app has it from a hub ([answeredOrder]).
Order readOrder(Map<String, dynamic> order) => Order.fromJson(answeredOrder(order));

/// A line as the hub lists it. [sentMs] is when the kitchen got it, as a hub that tells the time says;
/// with it the line is sent whatever [fired] says. A line that is `fired` with no time is an older hub's.
Map<String, dynamic> line(
  String item, {
  String? course,
  bool fired = false,
  int? sentMs,
  double? rank,
  bool onHold = false,
}) => {
  'item': item,
  'qty': 1,
  'seat': 1,
  'course': ?course,
  'status': 'active',
  'fired': fired || sentMs != null,
  'sent_ms': ?sentMs,
  'rank': ?rank,
  if (onHold) 'on_hold': true, // kept back from the next fire (docs/hold.md)
};

/// A pretend hub: its orders, the coursing and quote settings it keeps, and what the terminal sends it.
class Hub {
  final orders = <Map<String, dynamic>>[];

  /// Whether a line says when it was sent (`sent_ms`); false for a hub from before the check showed it.
  bool tellsSent = true;
  final sent = <(String, Map<String, dynamic>)>[];

  /// The tables another screen opened a check at since this screen read its map, each with that check's
  /// id: what the hub knows and the map does not show yet ([_tableTaken]).
  final seatedSince = <String, String>{};

  /// The operations of each call that brought some, as they came: what was sent together is one change.
  final batches = <List<Map<String, dynamic>>>[];
  final pins = <String>[];
  Map<String, dynamic> coursing = {'enabled': true, 'default': '1', 'courses': standard};
  Map<String, dynamic> quotes = {
    'minutes': {'counter': 15, 'phone': 20, 'online': 25, 'delivery': 45},
    'pay_at_pickup': ['phone'],
  };

  /// Whether it marks an order that is brought to the customer on its papers (docs/delivery.md), and says
  /// so with its quotes, as the real hub does; false for a hub older than deliveries. [quotesOut] is what
  /// it answers: the quotes it keeps, and that word.
  bool delivers = true;
  Map<String, dynamic> get quotesOut => {...quotes, if (delivers) 'delivers': true, if (emails) 'emails': true};

  /// Whether it keeps an email address on an order and says so with its quotes (docs/order-details.md),
  /// as the real hub does; a test turns it on, and without it this is a hub older than the address.
  bool emails = false;

  /// Whether it keeps a to-go order's step as it is told (ready, out with a driver, delivered and closed),
  /// as the real hub does, so a screen that reads the orders again shows it. Off, a step is only among
  /// what was [sent], which is all the tests of the list of checks look at.
  bool keepsStages = false;
  String? coursingAuth;

  /// While set, no answer about the coursing goes out until a test completes it.
  Completer<void>? coursingHeld;

  /// Whether the menu serves a dish in a course of its own, as the hub works it out for each answer
  /// (docs/own-course.md): coursing is on, and a tile of the menu names one of the courses listed.
  bool get coursesDishes {
    if (coursing['enabled'] != true) return false;
    final listed = {for (final c in (coursing['courses'] as List).cast<Map<String, dynamic>>()) c['id']};
    bool serves(List<dynamic> sections) => sections.cast<Map<String, dynamic>>().any(
      (s) =>
          (s['entries'] as List? ?? const []).cast<Map<String, dynamic>>().any((e) => listed.contains(e['course'])) ||
          serves(s['sections'] as List? ?? const []),
    );
    return ((menu ?? fixture('menu'))['menus'] as List).cast<Map<String, dynamic>>().any(
      (m) => serves(m['sections'] as List? ?? const []),
    );
  }

  String? refuse; // a reason the hub refuses the next coursing save with

  /// Whether a table has seats (`GET/PUT /settings/seats`); null is a hub older than the setting, which
  /// answers as it does for anything it has no word for. [seatsAuth] is who last set it.
  bool? seats = true;
  String? seatsAuth;

  /// Whether a PIN is sent on its last digit (`GET/PUT /settings/pin_entry`); null is a hub older than the
  /// setting, which answers as it does for anything it has no word for. [pinAutoAuth] is who last set it.
  bool? pinAuto = true;
  String? pinAutoAuth;

  /// Whether what Shipday says of a delivery moves its check (`GET/PUT /settings/shipday`, docs/shipday.md);
  /// null is a hub older than that, which answers 404. [shipdayMovesAuth] is who last set it. The picture
  /// `GET /shipday` gives says the same once it is set here.
  bool? shipdayMoves = true;
  String? shipdayMovesAuth;

  /// Whether a delivery's check marked Ready tells Shipday it is ready for pickup (the same call); null is a
  /// hub from before that, which says nothing of it and keeps nothing it is sent. [shipdaySaved] is every
  /// body the setting was saved with, as it was sent.
  bool? shipdayTells = true;
  final List<Map<String, dynamic>> shipdaySaved = [];

  /// What a manager typed of the restaurant for Shipday (the same call's `pickup_name`, `pickup_address`),
  /// and what the hub knows of it anyway ([shipdayPickupKnown]), which stands in for what is left empty; a
  /// null [shipdayPickup] is a hub from before the POS's own deliveries were sent to Shipday, which says
  /// nothing of it and keeps nothing it is sent.
  Map<String, String>? shipdayPickup = {'name': '', 'address': ''};
  Map<String, String> shipdayPickupKnown = {'name': 'China Sky', 'address': '12 Main Street, Winchester, MA 01890'};

  /// What Shipday would be told of the restaurant as it stands.
  Map<String, String> get shipdayPickupTold => {
    for (final part in const ['name', 'address'])
      part: (shipdayPickup?[part] ?? '').isNotEmpty ? shipdayPickup![part]! : shipdayPickupKnown[part] ?? '',
  };

  /// What it knows of a customer, by the number's digits (`GET /customers/lookup`): a number it does not
  /// list is answered as everything is that this hub has no word for.
  final customers = <String, Map<String, dynamic>>{};

  /// The list of numbers while one is typed (`POST /customers/match`): the numbers this hub knows, by their
  /// digits, each with the name it calls that guest ('' where it knows none), the likeliest first. Null is
  /// a hub older than the list, which answers as the real one does to a call it has no word for under
  /// `/customers/`. It lists the way the hub does: the number itself, then the numbers that begin with the
  /// digits typed, then the ten-digit ones that go on that way after their area code, [numbersMost] at
  /// most. Every body it was asked with is in [numberAsks], and what each call was signed with in
  /// [numberAuths]; [numberWaits], when set, holds each answer back until it completes; [numbersDown] fails
  /// the call as if no hub answered.
  Map<String, String>? numbers;
  final numberAsks = <Map<String, dynamic>>[];
  final numberAuths = <String?>[];
  Completer<void>? numberWaits;
  bool numbersDown = false;
  static const numbersMost = 6;

  /// A hub that knows six numbers: five guests by name, one of them in another area code, and a number
  /// nobody is named for.
  static Map<String, String> get guestNumbers => {
    '7815550142': 'Linda Chen',
    '7815550187': 'Wei Zhang',
    '7815550199': '',
    '7815559321': 'Rosa Alvarez',
    '6175550142': 'Sam Okafor',
    '7815550110': 'Dana Whitfield',
  };

  Future<http.Response> _matchNumbers(http.Request request) async {
    final known = numbers;
    if (known == null) return json({'detail': 'Method Not Allowed'}, 405);
    if (numbersDown) throw noWay;
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    numberAsks.add(body);
    numberAuths.add(request.headers['authorization']);
    await numberWaits?.future;
    final typed = '${body['typed']}'.replaceAll(RegExp(r'\D'), '');
    final starts = {typed, if (typed.length > 3 && typed.startsWith('1')) typed.substring(1)};
    bool begins(String phone) => starts.any(phone.startsWith);
    final listed = typed.length < 3
        ? const <String>[]
        : [
            ...known.keys.where(starts.contains),
            ...known.keys.where((phone) => begins(phone) && !starts.contains(phone)),
            if (typed.length <= 7)
              ...known.keys.where((phone) => phone.length == 10 && !begins(phone) && phone.startsWith(typed, 3)),
          ];
    return json({
      'typed': typed,
      'from': 3,
      'most': numbersMost,
      'matches': [
        for (final phone in listed.take(numbersMost)) {'phone': phone, 'name': known[phone]},
      ],
    });
  }

  /// The tags on a number, and nothing else about it (`GET /customers/tags`, what a call that rings asks):
  /// by the number's digits; null is a hub older than the call, which answers as it does for anything it
  /// has no word for. [tagAsks] are the numbers asked about, as their digits. [tagsDown] fails the call as
  /// if no hub answered.
  Map<String, List<String>>? ringTags;
  final tagAsks = <String>[];
  bool tagsDown = false;

  /// The tags of the guests seated on a check (`GET /orders/{id}/tags`, what a table's check asks): the
  /// tags [ringTags] has for the number of every reservation and every party seated with that check's id,
  /// each once, as the real hub answers. A hub with no [ringTags] is older than the call too.
  /// [tableTagAsks] are the checks asked about; [tableTagsDown] fails the call as if no hub answered.
  final tableTagAsks = <String>[];
  bool tableTagsDown = false;

  /// Who sits on a check (`GET /orders/{id}/seated`): every reservation and every party seated with that
  /// check's id, the first to sit first, each with its name, size, note and the tags of its number, and
  /// all their tags together, as the real hub answers. A hub that keeps no book and no waitlist has no
  /// such call, and with [seatedCall] off neither has one that keeps them: a hub that says the tags and
  /// not yet who. [seatedAsks] are the checks asked about; [tableTagsDown] fails this call too.
  bool seatedCall = true;
  final seatedAsks = <String>[];

  /// Who pays a check (`POST /orders/{id}/payer`): with [payerCall] on, the hub takes the word, and its
  /// answer about who sits says for each party the `key` it is known by, whether it left a number
  /// (`listed`) and whether it `pays`, as the real hub does. Off, as every hub before it: none of that, and
  /// no such call. [payers] is the party that pays each check, by its key; [payerSaid] every word taken, as
  /// (check, party, pays, by whom); [payerDown] fails the call as if no hub answered.
  bool payerCall = false;
  bool payerDown = false;
  final payers = <String, String>{};
  final payerSaid = <(String, String, bool, String)>[];

  /// Who paid, said afterwards from the guest list (`GET /reports/guests/payers`, `GET` and `POST
  /// /reports/guests/payers/{id}`). [paidChecks] is every check the hub noted guests on, by its id, each as
  /// the hub answers one; null is a hub older than this, which says no `waiting` in the guest list either.
  /// The ones that `waits` are the list, the newest first, and what the guest list says of them
  /// (`waiting`) is counted from them. A word is kept as the real hub keeps it: that guest pays and no
  /// other, said by [paidBy]; taken back, the number typed on the check pays, or its only guest, or it
  /// waits. [paidSaid] is every word taken, as (check, guest, pays); [paidAsks] the checks read one by one;
  /// [paidListAsks] how often the list was read; [paidAuth] the token of the last of these calls;
  /// [paidDown] fails these calls as if no hub answered, and [refusePaid] answers the word with that status.
  Map<String, Map<String, dynamic>>? paidChecks;
  final paidSaid = <(String, String, bool)>[];
  final paidAsks = <String>[];
  int paidListAsks = 0;
  String? paidAuth;
  String paidBy = 'Mike';
  bool paidDown = false;
  int? refusePaid;

  /// Table timers: the setting it keeps (`GET/PUT /settings/table_timers`; null for a hub older than them),
  /// the token the last save carried and a reason to refuse the next save with.
  Map<String, dynamic>? tableTimers = {
    'enabled': true,
    'stages': {
      'sat': {'warn': 5, 'late': 10},
      'unsent': {'warn': 5, 'late': 10},
      'held': {'warn': 15, 'late': 25},
      'fired': {'warn': 25, 'late': 0},
    },
  };
  String? tableTimersAuth;
  String? refuseTableTimers;

  /// What a delivery costs the customer (`GET/PUT /settings/delivery_fee`, docs/delivery.md, "The delivery
  /// fee"), the token the last save carried and a reason to refuse the next save with. Null is a hub older
  /// than the fee, which charges none: what the tests written before it still run against. [milesFees] is
  /// a list by miles, as a location might set it.
  Map<String, dynamic>? deliveryFees;
  String? deliveryFeesAuth;
  String? refuseDeliveryFees;

  /// [milesFees] on a hub that lets the fee of a delivery further than the last band be typed ("A custom
  /// fee for a delivery further away"), and [mapFees] on one: what a hub of today says. [milesFees] and
  /// [mapFees] themselves say nothing of it, as a hub older than the custom fee does.
  static Map<String, dynamic> get customFees => {...milesFees, 'custom': true};
  static Map<String, dynamic> get customMapFees => {...mapFees, 'custom': true};

  /// Six prices by miles: more than a form shows as a button each ("More than four prices").
  static Map<String, dynamic> get manyFees => {
    'enabled': true,
    'by': 'miles',
    'bands': [
      {'up_to': '0.5', 'fee': '0.00'},
      {'up_to': '1', 'fee': '2.00'},
      {'up_to': '2', 'fee': '3.00'},
      {'up_to': '3', 'fee': '4.00'},
      {'up_to': '4.5', 'fee': '5.00'},
      {'up_to': '8', 'fee': '8.50'},
    ],
    'taxed': false,
    'custom': true,
  };

  static Map<String, dynamic> get milesFees => {
    'enabled': true,
    'by': 'miles',
    'bands': [
      {'up_to': '2', 'fee': '3.00'},
      {'up_to': '4.5', 'fee': '5.00'},
      {'up_to': '8', 'fee': '8.50'},
    ],
    'taxed': false,
  };

  /// [milesFees] on a hub with a map service and the restaurant's own address: a delivery's distance is
  /// looked up (docs/delivery.md, "Looking the distance up").
  static Map<String, dynamic> get mapFees => {
    ...milesFees,
    'origin': '1 Restaurant Row, Winchester',
    'maps': true,
    'lookup': true,
    'services': ['geocodio'],
  };

  /// [mapFees] on a hub with a second map service, asked when the first gives no distance ("A second map
  /// service"): what it alone knows is in [secondDistances].
  static Map<String, dynamic> get twoMapFees => {
    ...mapFees,
    'services': ['geocodio', 'google'],
  };

  /// [twoMapFees] on a hub where a manager turned live traffic on ("Live traffic"): a delivery for now is
  /// also told how long the drive is at this minute ([drivesNow]). [quietFees] is such a hub with live
  /// traffic left off.
  static Map<String, dynamic> get liveFees => {...twoMapFees, 'live': true};
  static Map<String, dynamic> get quietFees => {...twoMapFees, 'live': false};

  /// How long the drive to each address is right now, in minutes, as the service that knows the roads
  /// says it. An address not in it is one nobody could say for, and so is every address while [noRoads].
  final drivesNow = <String, int>{'12 Elm St, Winchester': 14, '4 Oak Rd, Woburn': 30, '3 Newbuild Way, Winchester': 6};
  bool noRoads = false;

  /// Live traffic as the hub has it (`GET/PUT /settings/live_drive`), the token the last save carried and
  /// a reason to refuse the next save with. Null is a hub older than live traffic. [liveOn] is one that
  /// has all it takes and is turned on; [liveOff] one that has all it takes and is off.
  Map<String, dynamic>? liveDrive;
  String? liveDriveAuth;
  String? refuseLiveDrive;
  static Map<String, dynamic> get liveOn => {
    'enabled': true,
    'before': 25,
    'traffic': true,
    'origin': true,
    'live': true,
  };
  static Map<String, dynamic> get liveOff => {...liveOn, 'enabled': false, 'live': false};

  /// Who is asked how far a delivery goes and who the drive right now (`GET/PUT /settings/drive_lookups`,
  /// docs/delivery.md, "Which service is asked first"): under `distance` and `traffic`, every service of
  /// that kind in the order they are asked, each with whether it is on, whether the hub has its key and
  /// what it has left today. Null is a hub older than the order. [driveLookupsSaved] is what each save
  /// sent, [driveLookupsAuth] the token of the last, and [refuseDriveLookups] a reason to refuse the next
  /// save with. On such a hub an answer about an address says who measured it and what that one has left.
  Map<String, dynamic>? driveLookups;
  String? driveLookupsAuth;
  final driveLookupsSaved = <Map<String, dynamic>>[];
  String? refuseDriveLookups;

  /// What each map service for the drive is called, and the words its terms want beside its figures.
  static const driveTitles = {
    'geocodio': 'Geocodio',
    'google': 'Google Maps',
    'mapbox': 'Mapbox',
    'azure': 'Azure Maps',
  };
  static const driveCredits = {
    'google': 'Google Maps',
    'mapbox': '\u00a9 Mapbox \u00a9 OpenStreetMap',
    'azure': 'Azure Maps',
  };

  /// One service as the hub says it stands: [left] of its day's [most] lookups, all of them unless said.
  static Map<String, dynamic> driveService(
    String name, {
    bool on = true,
    bool key = true,
    int most = 500,
    int? left,
    String? failing,
  }) => {
    'name': name,
    'title': driveTitles[name],
    'credit': driveCredits[name],
    'on': on,
    'key': key,
    'asks': on && key,
    'asked_today': key ? most - (left ?? most) : 0,
    'failed_today': failing == null ? 0 : 1,
    'daily_most': key ? most : null,
    'left': key ? left ?? most : null,
    'last_failure': key ? failing : null,
    'failing': key ? failing : null,
  };

  /// These services, asked one thing, in this order.
  static Map<String, dynamic> driveOrderOf(List<Map<String, dynamic>> services) => {
    'order': [for (final one in services) one['name']],
    'services': services,
  };

  /// A hub with a key for all four, as it stands before anybody changed a thing: Geocodio and then Google
  /// are asked how far, Google the roads, and Mapbox and Azure Maps wait to be turned on.
  static Map<String, dynamic> get driveLookupsUsual => {
    'distance': driveOrderOf([
      driveService('geocodio', left: 488),
      driveService('google', most: 100, left: 97),
      driveService('mapbox', on: false),
      driveService('azure', on: false, most: 15),
    ]),
    'traffic': driveOrderOf([
      driveService('google', most: 150, left: 141),
      driveService('mapbox', on: false),
      driveService('azure', on: false, most: 15),
    ]),
  };

  /// The names of the services that are asked for [purpose], in the order they are.
  List<String> driveAsking(String purpose) => [
    for (final one in ((driveLookups?[purpose] as Map?)?['services'] as List? ?? const []).cast<Map>())
      if (one['asks'] == true) one['name'] as String,
  ];

  /// What an answer says of the service that gave it, for the badge beside its figure.
  Map<String, dynamic> _driveLeft(String purpose, String name) {
    final one = ((driveLookups?[purpose] as Map?)?['services'] as List? ?? const [])
        .cast<Map>()
        .where((one) => one['name'] == name)
        .firstOrNull;
    return {'title': driveTitles[name] ?? name, 'left': one?['left'], 'daily_most': one?['daily_most']};
  }

  Future<http.Response> _driveLookups(http.Request request) async {
    final had = driveLookups;
    if (had == null) return json({'detail': 'Not Found'}, 404);
    if (request.method == 'PUT') {
      driveLookupsAuth = request.headers['authorization'];
      if (refuseDriveLookups != null) {
        return json({
          'detail': {'error': 'bad_value', 'message': refuseDriveLookups},
        }, 422);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      driveLookupsSaved.add(body);
      driveLookups = {
        for (final purpose in ['distance', 'traffic'])
          purpose: () {
            final all = ((had[purpose] as Map)['services'] as List).cast<Map<String, dynamic>>();
            final sent = body[purpose] as Map<String, dynamic>?;
            if (sent == null) return had[purpose];
            // one that is not named stays as it is, and one the order leaves out follows as it stood
            final asked = sent['order'] is List ? (sent['order'] as List).cast<String>() : const <String>[];
            return driveOrderOf([
              for (final one in [
                for (final name in asked) ...all.where((one) => one['name'] == name),
                ...all.where((one) => !asked.contains(one['name'])),
              ])
                {
                  ...one,
                  'on': sent[one['name']] is bool ? sent[one['name']] : one['on'],
                  'asks': (sent[one['name']] is bool ? sent[one['name']] : one['on']) == true && one['key'] == true,
                },
            ]);
          }(),
      };
      // the fee's setting and live traffic's say who is asked now
      final distance = driveAsking('distance'), traffic = driveAsking('traffic');
      final fees = deliveryFees;
      if (fees != null && fees.containsKey('maps')) {
        deliveryFees = {
          ...fees,
          'maps': distance.isNotEmpty,
          'lookup': distance.isNotEmpty && '${fees['origin'] ?? ''}'.isNotEmpty,
          'services': distance,
        };
      }
      final live = liveDrive;
      if (live != null) {
        final on = live['enabled'] == true && traffic.isNotEmpty && live['origin'] == true;
        liveDrive = {...live, 'traffic': traffic.isNotEmpty, 'live': on};
        if (deliveryFees?.containsKey('live') ?? false) deliveryFees = {...deliveryFees!, 'live': on};
      }
    }
    return json(driveLookups!);
  }

  /// How far the addresses it knows are (`POST /delivery/distance`): what the map says of each, as
  /// `{'miles': '3.2', 'minutes': 9}`. An address it does not know is one the map could not find. Every
  /// body it was asked with is in [distanceAsks]; [refuseDistance] is a reason the map gives no distance
  /// for ("unreachable"), and [distanceWaits], when set, holds each answer back until it completes.
  final distances = <String, Map<String, dynamic>>{
    '12 Elm St, Winchester': {'miles': '3.2', 'minutes': 9},
    '4 Oak Rd, Woburn': {'miles': '9.3', 'minutes': 21},
    '9 Main St, Winchester': {'miles': '1.1', 'minutes': 4},
  };
  final distanceAsks = <Map<String, dynamic>>[];
  String? refuseDistance;
  Completer<void>? distanceWaits;

  /// What customers' own earlier deliveries say ("Customers who order again"): by the number's digits and
  /// then the address, what the map said that time. A form that sends the number is answered from here,
  /// `saved`, and the map is not asked (so [refuseDistance] does not matter), unless it says `fresh`.
  final savedDistances = <String, Map<String, Map<String, dynamic>>>{};

  /// Who measured a distance and from where, as the hub says beside every answer and is sent back with
  /// the pick.
  static const mapMark = {'service': 'geocodio', 'from': '0a1b2c3d'};

  /// What the second map service says of the addresses the first gives no distance for ("A second map
  /// service"), on a hub whose fees name two services. Its answers say who measured them, the name to
  /// show beside them, and that they are not to be kept ([secondSays]).
  final secondDistances = <String, Map<String, dynamic>>{
    '3 Newbuild Way, Winchester': {'miles': '1.6', 'minutes': 5},
    '70 Far End Rd, Burlington': {'miles': '9.4', 'minutes': 22},
  };
  static const secondSays = {'service': 'google', 'from': '0a1b2c3d', 'credit': 'Google Maps', 'keep': false};

  /// The list of addresses while typing (`POST /addresses/suggest`): what the hub lists for the letters
  /// typed, by those letters on one line and in small letters. Null is a hub older than the list. Every
  /// body it was asked with is in [addressAsks]; [addressWaits], when set, holds each answer back until it
  /// completes; [addressesDown] fails the call as if no hub answered. For the restaurant's own address
  /// (`own` false) only a map service's lines are listed.
  Map<String, List<Map<String, dynamic>>>? addressLists;
  final addressAsks = <Map<String, dynamic>>[];
  Completer<void>? addressWaits;
  bool addressesDown = false;

  /// One line of such a list, as the hub says it. [parts] are the address's parts where the map service
  /// told them apart (`street`, `unit`, `city`, `state`, `zip`), and [ref] the service's own name for the
  /// place where its list leaves the ZIP out and the hub can be asked for it ([addressWholes]).
  static Map<String, dynamic> addressLine(
    String address, {
    String from = 'orders',
    String? main,
    String rest = '',
    Map<String, String>? parts,
    String? ref,
  }) => {'address': address, 'main': main ?? address, 'rest': rest, 'from': from, 'parts': ?parts, 'ref': ?ref};

  /// The parts of a tapped line that its list left out (`POST /addresses/whole`), by the service's own name
  /// for the place. A name that is not in it gets `parts` null, as from a service that did not answer.
  /// Every body the hub was asked with is in [wholeAsks]; [wholeWaits], when set, holds each answer back
  /// until it completes. A hub older than the parts ([addressWholes] null) has no such call.
  Map<String, Map<String, String>>? addressWholes = {};
  final wholeAsks = <Map<String, dynamic>>[];
  Completer<void>? wholeWaits;

  /// A hub that knows Elm Street from its own orders and two more from Google, for "12 el" and "12 elm".
  static Map<String, List<Map<String, dynamic>>> get elmLists {
    final listed = [
      addressLine('12 Elm St, Winchester', from: 'customer'),
      addressLine('12 Elm Ct, Woburn'),
      addressLine('12 Elm Street, Medford, MA', from: 'google', main: '12 Elm Street', rest: 'Medford, MA'),
      addressLine('12 Elmwood Road, Winchester, MA', from: 'google', main: '12 Elmwood Road', rest: 'Winchester, MA'),
    ];
    return {'12 el': listed, '12 elm': listed, '12 elm s': listed.sublist(0, 3)};
  }

  /// The list's setting (`GET/PUT /settings/address_list`) and the token the last save carried; null is a
  /// hub older than the list. Under `services`, every map service in the order they are asked, each with
  /// whether a manager turned it on and whether the hub has a key for it; a setting without them is a hub
  /// from before there were several, which knows Google alone. [addressTry] is what a try of a map service
  /// says (`POST /settings/address_list/try`), [addressTries] how often one was tried and [addressTried]
  /// which service each try named (null for a try that named none).
  Map<String, dynamic>? addressList;
  String? addressListAuth;
  Map<String, dynamic> addressTry = {'ok': true, 'found': 3, 'reason': null, 'message': '', 'left': 9411};
  int addressTries = 0;
  final addressTried = <String?>[];

  /// What each save of the list's setting sent, on a hub that knows the services.
  final addressSaved = <Map<String, dynamic>>[];

  /// What each map service is called, and the words under a list with one of its answers.
  static const addressTitles = {'google': 'Google Maps', 'mapbox': 'Mapbox', 'azure': 'Azure Maps'};
  static const addressCredits = {
    'google': 'Google Maps',
    'mapbox': '\u00a9 Mapbox \u00a9 OpenStreetMap',
    'azure': 'Azure Maps',
  };
  static const addressMost = {'google': 9500, 'mapbox': 95000, 'azure': 47500};

  /// One map service under `services`, as the hub says it stands.
  static Map<String, dynamic> addressService(
    String name, {
    bool on = false,
    bool key = true,
    int? left,
    bool resting = false,
  }) {
    final most = addressMost[name]!;
    final had = key ? (left ?? most) : null;
    return {
      'name': name,
      'title': addressTitles[name],
      'credit': addressCredits[name],
      'on': on,
      'key': key,
      'asks': on && key,
      'left': had,
      'monthly_most': most,
      'used_up': had != null && had < 1,
      'resting': key && resting,
    };
  }

  /// A hub with keys for Google and Mapbox and none for Azure Maps, all three off.
  static Map<String, dynamic> get addressListOff =>
      addressListOf([addressService('google'), addressService('mapbox'), addressService('azure', key: false)]);

  /// The setting of these services, with what an app from before there were several reads beside them.
  /// [near] is how far around the restaurant addresses come first (null: a hub that does not say), and
  /// [origin] whether the hub knows the restaurant's own address. The services stand in the order they are
  /// asked, which the hub says under `order` unless it is one from before the order was the location's
  /// own ([ordered] false).
  static Map<String, dynamic> addressListOf(
    List<Map<String, dynamic>> services, {
    double? near = 4.0,
    bool origin = true,
    bool ordered = true,
  }) {
    final google = services.firstWhere((one) => one['name'] == 'google');
    return {
      for (final one in services) one['name'] as String: one['on'],
      if (near != null) ...{'near_miles': near, 'origin_set': origin},
      if (ordered) 'order': [for (final one in services) one['name']],
      'service': google['key'],
      'asks': google['asks'],
      'credit': 'Google Maps',
      'services': services,
    };
  }

  /// A hub from before there were several services: Google alone.
  static Map<String, dynamic> get addressListOld => {
    'google': false,
    'service': true,
    'asks': false,
    'credit': 'Google Maps',
  };

  /// How many free lookups the service that answered a list has left this month; null is a hub that does
  /// not say (one from before there were several).
  int? addressLeft = 9412;

  /// The rules of the points (docs/points.md; `GET/PUT /settings/points`); null is a hub older than points.
  /// A save is kept as the real hub keeps it: the rate, what earns and the days as sent, in force from
  /// [pointsToday] by [pointsKeeper]. [pointsSaves] is every save as it was sent and [pointsAuth] the token
  /// of the last; [refusePoints] answers the next save with the hub's words for a value it does not take,
  /// and [pointsDown] fails it as if no hub answered.
  Map<String, dynamic>? points;

  /// The food cost the location aims for (docs/food-cost-aim.md; `GET/PUT /settings/food_cost`): none to
  /// start with, and null is a hub older than it. A save is kept as the real hub keeps it. [foodCostSaves] is
  /// every save as it was sent, [foodCostAuth] the token of the last read or save and [foodCostAsks] how
  /// many times it was read; [refuseFoodCost] answers the next save with the hub's words for a value it does
  /// not take, and [foodCostDown] fails it as if no hub answered.
  Map<String, dynamic>? foodCost = {
    'aim_percent': null,
    'categories': <String, dynamic>{},
    'dishes': <String, dynamic>{},
  };

  /// One dish's own food cost by itself (`PUT /settings/food_cost/dish`; docs/food-cost-aim.md, "A dish's
  /// number from Dishes sold"): kept among the `dishes` of [foodCost] as the real hub keeps it, and nothing
  /// else of it touched. [dishFoodCostAuths] is the token of every try; only a manager's or an owner's is
  /// taken (403 for anybody else's, 401 for one the hub never gave or one of [expiredTokens], whose hour is
  /// over), and [dishFoodCostSaves] is every one taken, as it was sent. [refuseDishFoodCost] answers the
  /// next with the hub's words for a value it does not take, [dishFoodCostDown] fails it as if no hub
  /// answered, and [noDishFoodCost] makes it a hub from before the call. [onDishFoodCost] runs once one is
  /// kept: a test changes there what the days read after it say. While [dishFoodCostHeld] is set no answer
  /// goes out until a test completes it.
  final dishFoodCostSaves = <Map<String, dynamic>>[];
  final dishFoodCostAuths = <String?>[];
  final expiredTokens = <String>{};
  String? refuseDishFoodCost;
  bool dishFoodCostDown = false;
  bool noDishFoodCost = false;
  void Function(Map<String, dynamic> sent)? onDishFoodCost;
  Completer<void>? dishFoodCostHeld;

  /// One category's own food cost by itself (`PUT /settings/food_cost/category`; "A category's number from
  /// Dishes sold"): kept among the `categories` of [foodCost] in the same way, by the same rules and under
  /// the same switches as a dish's ([refuseDishFoodCost], [dishFoodCostDown], [onDishFoodCost],
  /// [dishFoodCostHeld], [expiredTokens]). [categoryFoodCostAuths] is the token of every try and
  /// [categoryFoodCostSaves] every one taken, as it was sent; [noCategoryFoodCost] makes it a hub from
  /// before this call that has a dish's.
  final categoryFoodCostSaves = <Map<String, dynamic>>[];
  final categoryFoodCostAuths = <String?>[];
  bool noCategoryFoodCost = false;

  /// The menu as the menu editor reads it (`GET /admin/menu`), which the page of a food cost for each
  /// category lists the categories of; null answers as a hub in trouble. [adminMenuAsks] counts the reads.
  Map<String, dynamic>? adminMenu;
  int adminMenuAsks = 0;

  /// The menu is read and saved by whoever may edit it alone, a manager or an owner here, as a food cost to
  /// aim for is ([_noManager]: 403 for anybody else's session, 401 for one the hub never gave or one of
  /// [expiredTokens]). [adminMenuAuths] is the token of every read; [adminMenuDown] fails a read as if no hub
  /// answered, and while [adminMenuHeld] is set no answer to one goes out until a test completes it.
  final adminMenuAuths = <String?>[];
  bool adminMenuDown = false;
  Completer<void>? adminMenuHeld;

  /// A save of the menu (`POST /admin/menu/changes`), as the menu editor sends it and as the box of a dish's
  /// cost in Dishes sold does: each definition put stands in the place of the one of [adminMenu] with its
  /// key, and the menu is one revision on. One sent from another revision than the menu has now is refused
  /// (409 `stale`: somebody saved meanwhile). [menuSaveAuths] is the token of every try and [menuSaves]
  /// every one taken, as it was sent; [refuseMenuSave] answers with a mistake the hub's check found in the
  /// menu (422), [menuSaveDown] fails as if no hub answered, [menuSaveHeld] holds the answer back, and
  /// [onMenuSave] runs once one is kept: a test changes there what the days read after it say.
  final menuSaves = <Map<String, dynamic>>[];
  final menuSaveAuths = <String?>[];
  String? refuseMenuSave;
  bool menuSaveDown = false;
  Completer<void>? menuSaveHeld;
  void Function(Map<String, dynamic> sent)? onMenuSave;

  /// The prices that saves of the menu changed (docs/price-changes.md; `GET /admin/menu/price-changes`):
  /// the saves the hub lists, newest first, and null is a hub older than the list (404). They are read by
  /// whoever may edit the menu alone ([_noManager]). [priceChangeAsks] is how many saves each read asked
  /// for, [priceChangesDown] fails a read as if no hub answered, and while [priceChangesHeld] is set no
  /// answer to one goes out until a test completes it (it then says the list as it was when asked for). `POST /admin/menu/price-changes/print` keeps its
  /// body in [pricePrints] and answers the printer [pricePrinter], 409 `no_printer` when that is null, and
  /// 404 `no_such_save` for a save that is not among [priceChanges]; [pricePrintHeld] holds its answer
  /// back.
  List<Map<String, dynamic>>? priceChanges = [];
  final priceChangeAsks = <String>[];
  bool priceChangesDown = false;
  Completer<void>? priceChangesHeld;
  final pricePrints = <Map<String, dynamic>>[];
  String? pricePrinter = 'Takeout';
  Completer<void>? pricePrintHeld;

  /// The menu's history in words (docs/menu-editor-look.md; `GET /admin/menu/history`): every save the hub has,
  /// newest first, and null is a hub older than it (404). It hands out [menuHistoryPage] of them at a time (a real
  /// one 30), those before the save `before` names where a read asks for them ([menuHistoryAsks]), and says whether
  /// there are older ones. [menuHistoryDown] fails a read as if no hub answered, and while [menuHistoryHeld] is set
  /// no answer to one goes out.
  List<Map<String, dynamic>>? menuHistory = [];
  int menuHistoryPage = 30;
  final menuHistoryAsks = <String?>[];
  bool menuHistoryDown = false;
  Completer<void>? menuHistoryHeld;

  /// Putting the old prices of a save back (`POST /admin/menu/price-changes/{save}/back`): the list says
  /// the menu's revision with its saves ([priceRevision]; null is a hub from before this, whose list says
  /// none), and each line of a save says what the menu has and what it would go back to as a test wrote
  /// them (`has`, `back`). The save's number and the body go to [putBacks] and the session to
  /// [putBackAuths]. The hub puts back what the lines say, as the screen must have shown it: 404
  /// `no_such_save` for a save that is not listed, 409 `stale` for another revision than [priceRevision],
  /// 409 `ends_by_itself` for a save that says `ends`, 422 `nothing_new` where no line would go back, and
  /// 409 `stale` for other prices than the lines say. Then a save of [putBackBy] at [putBackAt] is the first of
  /// the list, with each of those prices from what it was to what it is again (and it can be put back in
  /// its turn); the lines of the save put back have what they had before and go back no further; and the
  /// menu's revision is one more.
  /// [noPutBack] is a hub from before this (404, in no words of the hub's), [refusePutBack] what the
  /// hub answers instead, [putBackDeaf] puts them back and lets no answer out, and [putBackHeld]
  /// holds the answer.
  int? priceRevision = 7;
  final putBacks = <(int, Map<String, dynamic>)>[];
  final putBackAuths = <String?>[];
  bool noPutBack = false;
  (int, Map<String, dynamic>)? refusePutBack;
  bool putBackDeaf = false;
  Completer<void>? putBackHeld;
  String putBackBy = 'Mike';
  String putBackAt = '2026-12-08T14:00:00';

  /// New prices that start on a day (docs/prices-ahead.md; `/admin/menu/prices-ahead`): the sets that wait
  /// as the hub lists them, the soonest day first, and null is a hub older than them (404). They are for
  /// whoever may edit the menu alone ([_noManager]). [pricesAheadAsks] counts the reads,
  /// [pricesAheadDown] fails one as if no hub answered, and while [pricesAheadHeld] is set no answer to one
  /// goes out until a test completes it.
  ///
  /// A `POST` keeps a set: its body goes to [pricesKept] and the session it came with to
  /// [pricesKeptAuths]; the set is listed from then on, with each price named by its id (the hub names
  /// them from its menu, which this one does not read) and kept by "Mike". [refusePricesKept] is what the
  /// hub answers instead, a status and what stands under `detail`; [pricesKeptDeaf] takes the set and
  /// lets no answer back; [pricesKeptHeld] holds the answer.
  ///
  /// A `DELETE` takes a set back: its number goes to [pricesTakenBack], 404 `no_such_set` for one that is
  /// not listed, and [pricesStarted] are the sets whose day came meanwhile (409 `started`).
  /// `POST .../print` keeps its body in [pricesAheadPrints] and answers the printer [pricePrinter], 409
  /// `no_printer` when that is null, 404 `no_such_set` for a set that is not listed.
  ///
  /// A `PUT` changes a set that waits: the set's number and the body go to [pricesChanged] and the session
  /// to [pricesChangedAuths]. As the hub does, a price is found by the `id` of its line (422 `bad_price`
  /// for one the set has not), a price of none or the one the menu has (`was`) takes the line out, a set
  /// keeps one price at the least (422 `nothing_new`), and the set says who changed it ([pricesChangedBy])
  /// and when. [pricesChangeOld] is a hub from before sets could be changed (405), [refusePricesChange]
  /// what the hub answers instead, [pricesChangeDeaf] changes the set and lets no answer back, and
  /// [pricesChangeHeld] holds the answer.
  ///
  /// A set is kept with the last day it was sent with (`last`), and a `PUT` gives a set one, another, or
  /// none ("none"); 422 `bad_day` for a last day of prices that come back (a set with `back_from`).
  /// [pricesNoLast] is a hub from before a last day. The set that the hub keeps by itself as such prices
  /// start is one a test lists itself.
  List<Map<String, dynamic>>? pricesAhead = [];
  int pricesAheadAsks = 0;
  final pricesAheadAuths = <String?>[]; // the token of every read of the list
  bool pricesAheadDown = false;
  Completer<void>? pricesAheadHeld;
  final pricesKept = <Map<String, dynamic>>[];
  final pricesKeptAuths = <String?>[];
  (int, Map<String, dynamic>)? refusePricesKept;
  bool pricesKeptDeaf = false;
  Completer<void>? pricesKeptHeld;
  final pricesTakenBack = <int>[];
  final pricesStarted = <int>{};
  final pricesAheadPrints = <Map<String, dynamic>>[];
  Completer<void>? pricesBackHeld;
  final pricesChanged = <(int, Map<String, dynamic>)>[];
  final pricesChangedAuths = <String?>[];
  String pricesChangedBy = 'Holly';

  /// A hub from before prices could be kept with a last day (docs/prices-ahead.md, "Prices that end by
  /// themselves"): it reads none in what it is sent, and its list names none.
  bool pricesNoLast = false;

  /// The last day this hub keeps for a set that is given one, whatever day was asked for: what a screen
  /// says afterwards is what the hub answered, not what was picked.
  String? pricesLastAs;

  /// The sets that ran for a stretch of days that is over, as the hub lists them with what waits to be
  /// kept again (docs/prices-ahead.md, "Use holiday prices again"), the latest first, and the menu's
  /// revision it says with them ([pricesRevision]). Null is a hub from before they were listed: its list
  /// names neither. A `POST` is refused as stale (409, no words) where it comes with another revision than
  /// [pricesRevision] while [pricesStaleChecked] is set, as the hub refuses prices typed or shown against a
  /// menu that was saved since.
  List<Map<String, dynamic>>? pricesRan;
  int pricesRevision = 7;

  /// What this hub can keep a price of, as it says with what ran (docs/prices-ahead.md, "The prices a menu has
  /// of its own"): sizes, options, and the prices menus have of their own ("menu", whose lines stand among the
  /// sizes and say their `menu`; [_kindOf]). Null is a hub from before those, which says no word of it. A set
  /// kept or added to with one lists it under "On Lunch", the menu its id begins with.
  List<String>? pricesKinds = ['size', 'option', 'menu'];
  bool pricesStaleChecked = false;

  /// A name for prices kept for a day (docs/prices-ahead.md, "A name for a holiday's prices"). A set is
  /// kept under the name it was sent with (`name`), on one line as the hub keeps one. A `PUT .../{id}/name`
  /// names a set that waits or one of [pricesRan], or with no name takes its name away: the set's number
  /// and the body go to [pricesNamed] and the session to [pricesNamedAuths], and the answer is what a read
  /// answers, with `named` and `name`; 404 `no_such_set` for a set in neither list. The prices that come
  /// back after a stretch share its name at the hub: a test that wants both named lists both so.
  /// [pricesNoName] is a hub from before names: it reads none in what it is sent, its list names none, and
  /// it has no such call (404, in no words of the hub's). [refusePricesName] is what the hub answers
  /// instead, [pricesNameDown] fails the call as if no hub answered, and [pricesNameHeld] holds the answer.
  bool pricesNoName = false;

  /// The name this hub keeps for a set that is given one, whatever was asked for: what a screen says
  /// afterwards is what the hub answered, not what was typed.
  String? pricesNameAs;
  final pricesNamed = <(int, Map<String, dynamic>)>[];
  final pricesNamedAuths = <String?>[];
  (int, Map<String, dynamic>)? refusePricesName;
  bool pricesNameDown = false;
  Completer<void>? pricesNameHeld;

  /// Ending a stretch of days at a press (docs/prices-ahead.md, "End holiday prices early"):
  /// `POST .../{id}/now` puts the prices that come back, a set with `back_from`, on the menu. The set's
  /// number and the body go to [pricesEnded] and the session to [pricesEndedAuths]. As the hub does, it
  /// answers 404 `no_such_set` for a set that is not listed, 409 `started` for one of [pricesStarted], 409
  /// `not_running` for a set that is no prices that come back, and refuses as stale (409, no words) a
  /// revision other than [pricesRevision] and prices other than the set lists. Then the set waits no
  /// longer, the menu has another revision ([pricesRevision] is one more), and the stretch is the first of
  /// what ran where a test says how it is listed ([pricesEndRan]). The answer is what a read answers, with
  /// `ended`. [pricesNoEnd] is a hub from before this (404, in no words of the hub's), [refusePricesEnd]
  /// what the hub answers instead, [pricesEndDeaf] ends them and lets no answer back, and [pricesEndHeld]
  /// holds the answer. (The call is sent once: a hub that was never reached is [down].)
  final pricesEnded = <(int, Map<String, dynamic>)>[];
  final pricesEndedAuths = <String?>[];
  bool pricesNoEnd = false;
  (int, Object)? refusePricesEnd;
  bool pricesEndDeaf = false;
  Completer<void>? pricesEndHeld;
  Map<String, dynamic>? pricesEndRan;

  /// Starting prices that wait for their first day at a press ("Start prices early" in that guide):
  /// `POST .../{id}/start` puts a set without `back_from` on the menu, and answers a set with one 409
  /// `comes_back`; everything else as an end is answered. The set's number and the body go to
  /// [pricesBegun] and the session to [pricesBegunAuths]. Then the set waits no longer, the menu has
  /// another revision, and what a test says the hub keeps to come back after it ([pricesBegunBack], of a
  /// set with a last day) waits in its place. The answer is what a read answers, with `started`.
  /// [pricesNoStart] is a hub from before this, [refusePricesStart] what the hub answers instead,
  /// [pricesStartDeaf] starts them and lets no answer back, and [pricesStartHeld] holds the answer.
  final pricesBegun = <(int, Map<String, dynamic>)>[];
  final pricesBegunAuths = <String?>[];
  Map<String, dynamic>? pricesBegunBack;
  bool pricesNoStart = false;
  (int, Object)? refusePricesStart;
  bool pricesStartDeaf = false;
  Completer<void>? pricesStartHeld;
  bool pricesChangeOld = false;
  (int, Map<String, dynamic>)? refusePricesChange;

  /// Adding to prices that wait ("Add to prices that wait" in that guide): `POST .../{id}/prices` adds the
  /// prices it is sent to a set that waits for its first day. The set's number and the body go to
  /// [pricesAdded] and the session to [pricesAddedAuths]. As the hub does, it answers 404 `no_such_set`
  /// for a set that is not listed, 409 `started` for one of [pricesStarted], refuses as stale (409, no
  /// words) another revision than [pricesRevision] while [pricesStaleChecked] is set, and answers 409
  /// `comes_back` for a set with `back_from`, 409 `changed` where the day or the last day it is sent is
  /// not the set's, and 409 `already_waits` for a price that this set or another has. Then the set lists
  /// the new prices after its own, each named by its id as a kept one is, and says who changed it
  /// ([pricesChangedBy]) and when. The answer is the set as `added` and what waits. [pricesNoAdd] is a
  /// hub from before this (404, in no words of the hub's), [refusePricesAdd] what the hub answers instead,
  /// [pricesAddDeaf] adds them and lets no answer back, and [pricesAddHeld] holds the answer. (The call is
  /// sent once: a hub that was never reached is [down].)
  final pricesAdded = <(int, Map<String, dynamic>)>[];
  final pricesAddedAuths = <String?>[];
  bool pricesNoAdd = false;
  (int, Object)? refusePricesAdd;
  bool pricesAddDeaf = false;
  Completer<void>? pricesAddHeld;
  bool pricesChangeDeaf = false;
  Completer<void>? pricesChangeHeld;
  final foodCostSaves = <Map<String, dynamic>>[];
  String? foodCostAuth;
  int foodCostAsks = 0;
  String? refuseFoodCost;
  bool foodCostDown = false;

  /// A save of [foodCost] is a manager's or an owner's alone, as a dish's number is: [foodCostSaveAuths] is
  /// the token of every try (403 for anybody else's, 401 for one the hub never gave or one of
  /// [expiredTokens]), and [foodCostSaves] holds only the ones taken. [onFoodCost] runs once one is kept: a
  /// test changes there what the days read after it say. While [foodCostHeld] is set no answer goes out
  /// until a test completes it.
  final foodCostSaveAuths = <String?>[];
  void Function(Map<String, dynamic> sent)? onFoodCost;
  Completer<void>? foodCostHeld;

  /// What the hub answers a session that may not save a food cost to aim for, null for a manager's or an
  /// owner's: 401 for one it never gave or whose hour is over, 403 for anybody else's.
  http.Response? _noManager(String? auth) {
    final token = (auth ?? '').replaceFirst('Bearer ', '');
    final role = expiredTokens.contains(token)
        ? null
        : token == 'tok-admin'
        ? 'manager'
        : people.values.where((person) => 'tok-${person.$1}' == token).firstOrNull?.$3;
    if (role == null) {
      return json({
        'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
      }, 401);
    }
    if (!alwaysRoles.contains(role)) {
      return json({
        'detail': {'error': 'not_allowed', 'role': role, 'power': settingsPower},
      }, 403);
    }
    return null;
  }

  final pointsSaves = <Map<String, dynamic>>[];
  String? pointsAuth;
  String? refusePoints;
  bool pointsDown = false;
  String pointsToday = '2026-11-16';
  String pointsKeeper = 'Mike';

  /// The points of each guest by the digits of their number, for who sits on a check (`points` of a party
  /// in `GET /orders/{id}/seated`): a number not listed has 0. Null, as on a hub where no rate was ever
  /// set, says nothing of points there.
  Map<String, int>? guestPoints;

  /// The bonus for coming back that is due each guest, by the digits of their number, for who sits on a
  /// check (`back_due` of a party in `GET /orders/{id}/seated`): a number not listed is due none. Null, as
  /// on a hub from before it, says nothing of it there.
  Map<String, int>? guestBackDue;

  /// The bonus for a first visit that is due each number that is new, by its digits, for who sits on a
  /// check (`first_due` of a party in `GET /orders/{id}/seated`): a number not listed is due none. Null,
  /// as on a hub from before it, says nothing of it there.
  Map<String, int>? guestFirstDue;

  /// Whether this hub says the bonus that is due a party before it sits, where a screen asks for it
  /// (`bonus=true` on the book and the waitlist; docs/points.md, "The bonus in the host's book"): each
  /// standing reservation of today and each party still waiting then says `back_due` and `first_due`, by
  /// [guestBackDue] and [guestFirstDue] (a number in neither is due none, and one in both is back). False
  /// is a hub from before it, which takes no notice of the ask.
  bool hostBonus = true;

  /// Every call that asked for it, as its method and path: `GET /waitlist`, `POST /reservations/b1/arrived`.
  final bonusAsks = <String>[];

  /// A row of the book or the list with what is due its number, as a hub that was asked says it.
  Map<String, dynamic> _withDue(Map<String, dynamic> row) {
    final digits = phoneDigits(row['phone'] as String?);
    final back = guestBackDue?[digits] ?? 0;
    return {...row, 'back_due': back, 'first_due': back > 0 ? 0 : guestFirstDue?[digits] ?? 0};
  }

  /// Whether this call asked for the bonus, and this hub says it. The ask is noted either way.
  bool _bonusAsked(http.Request request) {
    if (request.url.queryParameters['bonus'] != 'true') return false;
    bonusAsks.add('${request.method} ${request.url.path}');
    return hostBonus;
  }

  /// What a hub says of the points before anybody set a rate.
  static Map<String, dynamic> get pointsOff => {
    'on': false,
    'ever': false,
    'per_dollar': '0',
    'alcohol': false,
    'dine_in': true,
    'takeout': true,
    'delivery': true,
    'catering': true,
    'days': 365,
    'from': null,
    'by': '',
    'since': null,
    'earlier': <Map<String, dynamic>>[],
    'today': '2026-11-16',
    'per_dollar_most': '100',
    'days_least': 30,
    'days_most': 365,
  };

  /// One point a dollar since the first of November, set by Mike.
  static Map<String, dynamic> get pointsOn => {
    ...pointsOff,
    'on': true,
    'ever': true,
    'per_dollar': '1',
    'from': '2026-11-01',
    'by': 'Mike',
    'since': '2026-11-01',
  };

  /// The same, with points that can be spent: 100 of them take $10.00 off, nothing off alcoholic drinks, a
  /// manager's PIN to spend, set by Mike on the tenth. A hub that says no `spend` is one from before spending.
  /// The bill says nothing of points (`on_bill`: a hub that does not say it is one from before that) and
  /// asks for no number (`ask_number`, likewise). No dish can be had for points (`rewards`, likewise), and
  /// the bill names none (`rewards_on_bill`, likewise). A first visit earns no bonus (`first_visit`,
  /// likewise), and every day earns alike (`slow`, likewise); no bill names a slow day (`slow_on_bill`,
  /// likewise), and coming back earns no bonus (`back`, likewise; 60 days away where one is set). No date
  /// earns more (`dates`, likewise), and none comes back every year (`yearly`, likewise).
  static Map<String, dynamic> get pointsSpent => {
    ...pointsOn,
    'spend': {'on': true, 'worth': '10', 'alcohol': false, 'pin': true},
    'spend_by': 'Mike',
    'spend_since': '2026-11-10',
    'worth_most': '100',
    'on_bill': false,
    'ask_number': false,
    'rewards': <Map<String, dynamic>>[],
    'rewards_most': 30,
    'reward_points_most': 100000,
    'rewards_on_bill': false,
    'first_visit': 0,
    'first_visit_most': 10000,
    'slow': <Map<String, dynamic>>[],
    'slow_most': 4,
    'times_most': '10',
    'slow_on_bill': false,
    'back': 0,
    'back_days': 60,
    'back_most': 10000,
    'back_days_least': 7,
    'back_days_most': 365,
    'dates': <Map<String, dynamic>>[],
    'dates_most': 12,
    'dates_ahead': 365,
    'yearly': <Map<String, dynamic>>[],
    'yearly_most': 12,
    'yearly_bill_days': 30,
    'date_name_most': 30,
    'slow_name_most': 30,
  };

  /// A hub from before points on the bill: it spends points and says no `on_bill`.
  static Map<String, dynamic> get pointsBeforeBill => {...pointsBeforeAsk}..remove('on_bill');

  /// A hub from before asking for a number on the bill: its bills can say points, and it says no `ask_number`.
  static Map<String, dynamic> get pointsBeforeAsk => {...pointsBeforeRewards}..remove('ask_number');

  /// A hub from before the bonus for a first visit: its bills can name dishes, and it says no `first_visit`.
  static Map<String, dynamic> get pointsBeforeFirstVisit => {...pointsBeforeSlow}
    ..remove('first_visit')
    ..remove('first_visit_most');

  /// A hub from before a name for a slow time: its dates can carry a name, and it says no `slow_name_most`.
  static Map<String, dynamic> get pointsBeforeSlowNames => {...pointsSpent}..remove('slow_name_most');

  /// A hub from before a name for a date: its dates can come back every year, and it says no
  /// `date_name_most`.
  static Map<String, dynamic> get pointsBeforeNames => {...pointsBeforeSlowNames}..remove('date_name_most');

  /// A hub from before dates that come back every year: single dates earn more, and it says no `yearly`.
  static Map<String, dynamic> get pointsBeforeYearly => {...pointsBeforeNames}
    ..remove('yearly')
    ..remove('yearly_most')
    ..remove('yearly_bill_days');

  /// A hub from before dates that earn more: it gives a bonus for coming back, and says no `dates`.
  static Map<String, dynamic> get pointsBeforeDates => {...pointsBeforeYearly}
    ..remove('dates')
    ..remove('dates_most')
    ..remove('dates_ahead');

  /// A hub from before the bonus for coming back: its bills can name the slow days, and it says no `back`.
  static Map<String, dynamic> get pointsBeforeComingBack => {...pointsBeforeDates}
    ..remove('back')
    ..remove('back_days')
    ..remove('back_most')
    ..remove('back_days_least')
    ..remove('back_days_most');

  /// A hub from before slow days on the bill: it has slow times, and says no `slow_on_bill`.
  static Map<String, dynamic> get pointsBeforeSlowOnBill => {...pointsBeforeComingBack}..remove('slow_on_bill');

  /// A hub from before slow times: it gives a bonus for a first visit, and says no `slow`.
  static Map<String, dynamic> get pointsBeforeSlow => {...pointsBeforeSlowOnBill}
    ..remove('slow')
    ..remove('slow_most')
    ..remove('times_most');

  /// A hub from before dishes on the bill: guests trade points for dishes, and it says no `rewards_on_bill`.
  static Map<String, dynamic> get pointsBeforeDishesOnBill => {...pointsBeforeFirstVisit}..remove('rewards_on_bill');

  /// A hub from before dishes for points: its bills can ask for a number, and it says no `rewards`.
  static Map<String, dynamic> get pointsBeforeRewards => {...pointsBeforeDishesOnBill}
    ..remove('rewards')
    ..remove('rewards_most')
    ..remove('reward_points_most');

  /// The dishes a list of rewards can name, as the hub's menu calls them and their sizes, and which of them
  /// are alcoholic drinks.
  static const rewardDishes = <String, (String, Map<String, String>)>{
    'EGGROLL': ('Egg roll', {'EGGROLL:regular': '2 pc'}),
    'SPRINGROLL': ('Spring roll', {'SPRINGROLL:regular': '2 pc'}),
    'GTC': ("General Tso's Chicken", {'GTC:pint': 'Pint', 'GTC:quart': 'Quart'}),
    'TSINGTAO': ('Tsingtao', {'TSINGTAO:bottle': 'Bottle'}),
    'MAITAI': ('Mai Tai', {'MAITAI:glass': 'Glass'}),
  };
  static const rewardDrinks = {'TSINGTAO', 'MAITAI'};

  /// One dish to be had for points as the hub says it (`rewards` of `GET /settings/points`). A dish with
  /// one size is listed for any size, as the hub lists it.
  static Map<String, dynamic> reward(
    String item,
    int points, {
    String variant = '',
    bool gone = false,
    bool barred = false,
    String? name,
  }) {
    final (said, sizes) = rewardDishes[item] ?? (name ?? item, const <String, String>{});
    final size = sizes.length > 1 ? variant : '';
    return {
      'id': size.isEmpty ? item : size,
      'item': item,
      'variant': size,
      'points': points,
      'name': name ?? said,
      'size': sizes[size] ?? '',
      'gone': gone,
      'barred': barred,
    };
  }

  /// The same on a hub that can spend points where nobody set what they are worth yet.
  static Map<String, dynamic> get pointsUnspent => {
    ...pointsOn,
    'spend': {'on': false, 'worth': '0', 'alcohol': false, 'pin': true},
    'spend_by': '',
    'spend_since': null,
    'worth_most': '100',
    'on_bill': false,
    'ask_number': false,
    'rewards': <Map<String, dynamic>>[],
    'rewards_most': 30,
    'reward_points_most': 100000,
    'rewards_on_bill': false,
    'first_visit': 0,
    'first_visit_most': 10000,
    'slow': <Map<String, dynamic>>[],
    'slow_most': 4,
    'times_most': '10',
    'slow_on_bill': false,
    'back': 0,
    'back_days': 60,
    'back_most': 10000,
    'back_days_least': 7,
    'back_days_most': 365,
    'dates': <Map<String, dynamic>>[],
    'dates_most': 12,
    'dates_ahead': 365,
    'yearly': <Map<String, dynamic>>[],
    'yearly_most': 12,
    'yearly_bill_days': 30,
    'date_name_most': 30,
    'slow_name_most': 30,
  };

  /// What a hub answers about spending points on a check (`GET /orders/{id}/points`): by default Linda's 240
  /// points, 100 of them worth $10.00, on a check that takes up to 175 of them ($17.45), with a manager's PIN.
  static Map<String, dynamic> spendable({
    bool on = true,
    String worth = '10',
    bool alcohol = false,
    bool pin = true,
    bool guest = true,
    int? points = 240,
    int most = 175,
    String amount = '17.45',
    String why = '',
    Map<String, dynamic>? spent,
    Map<String, dynamic>? rewards,
  }) => {
    'on': on,
    'worth': worth,
    'alcohol': alcohol,
    'pin': pin,
    'guest': guest,
    'points': points,
    'most': {'points': most, 'amount': amount},
    'spent': spent,
    'why': why,
    // a hub from before dishes for points says nothing of them
    'rewards': ?rewards,
  };

  /// What it says of dishes for points on a check (the `rewards` of that answer): by default egg rolls for
  /// 60 points and a quart of General Tso's for 90 are to be had, Linda has 240 points, and the egg roll on
  /// her check (line M1, $2.50) can be traded, with a manager's PIN.
  static Map<String, dynamic> rewardsOffer({
    bool on = true,
    bool pin = true,
    int? points = 240,
    List<Map<String, dynamic>>? listed,
    List<Map<String, dynamic>>? lines,
    List<Map<String, dynamic>> had = const [],
    String why = '',
  }) => {
    'on': on,
    'pin': pin,
    'listed':
        listed ??
        [
          if (on) ...[
            {'id': 'EGGROLL', 'name': 'Egg roll', 'size': '', 'points': 60},
            {'id': 'GTC:quart', 'name': "General Tso's Chicken", 'size': 'Quart', 'points': 90},
          ],
        ],
    'points': points,
    'lines': lines ?? [if (on && why.isEmpty) rewardLine()],
    'had': had,
    'why': on ? why : 'no_rewards',
  };

  /// A dish of a check that can be had for points: by default the egg roll on line M1.
  static Map<String, dynamic> rewardLine({
    String reward = 'EGGROLL',
    String lineId = 'M1',
    String name = 'Egg roll',
    int points = 60,
    String amount = '2.50',
    int short = 0,
  }) => {'reward': reward, 'line_id': lineId, 'name': name, 'points': points, 'amount': amount, 'short': short};

  /// What it says of spending points on a check (docs/points.md, "Spending points"); null is a hub from
  /// before spending (404). [spendAsks] are the checks asked about. A `discount` that spends points is
  /// judged as the real hub judges it, in small: [refuseSpend] refuses the next whatever it carries (a code
  /// and the hub's words), and one without a manager's approval is refused where the offer asks for a PIN.
  /// Otherwise the points go on the [check] it serves as a row called Points (what they take off at the
  /// offer's worth, never more than the most the offer says), the offer says they are spent, and the guest
  /// at the check's number in [customers] has that many fewer. Taking the row off undoes all three.
  ///
  /// A `discount` that trades points for a dish (it names a `reward` and a `line_id`) is judged the same
  /// way against the offer's `rewards`: the dish must be one of its `lines` and the guest not short of it.
  /// The row goes on that dish, the dish moves from `lines` to `had`, and the guest has that many points
  /// fewer. Taking the row off undoes it.
  Map<String, dynamic>? spendOffer;
  final spendAsks = <String>[];
  (String, String)? refuseSpend;
  (Map<String, dynamic>? check, Map<String, dynamic> offer)? _beforeSpend;
  final _beforeTrade = <String, (Map<String, dynamic>? check, Map<String, dynamic> offer, int points)>{};

  /// Why a trade of points for a dish is refused, as the hub says it; null where it goes through.
  (String, String)? _noTrade(String orderId, Map<String, dynamic> data, Map<String, dynamic>? line, bool pin) {
    if (refuseSpend != null) return refuseSpend;
    if (line == null) {
      return ('not_that_dish', 'That dish is not on this check any more, or it is not the dish to be had for points.');
    }
    if (pin && data['approval'] != 'tok-$orderId') {
      return ('needs_approval', "Trading points for a dish needs a manager's PIN.");
    }
    if ((line['short'] as int) > 0) return ('not_enough', 'This guest has too few points for ${line['name']}.');
    return null;
  }

  /// Points traded for a dish: the refusal, or null once the row is on the dish.
  (String, String)? _trade(String orderId, Map<String, dynamic> data, Map<String, dynamic>? known) {
    final offer = spendOffer!;
    final dishes = (offer['rewards'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final lines = ((dishes['lines'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final line = lines.where((l) => l['line_id'] == data['line_id'] && l['reward'] == data['reward']).firstOrNull;
    final problem = _noTrade(orderId, data, line, dishes['pin'] == true);
    if (problem != null || line == null) return problem;
    final points = line['points'] as int;
    final cents = (double.parse('${line['amount']}') * 100).round();
    final now = check ?? {'lines': [], 'subtotal': '0.00', 'tax_rate_pct': '7.00', 'tax': '0.00', 'total': '0.00'};
    final off = (double.parse('${now['discount_total'] ?? 0}') * 100).round() + cents;
    final taxed = (double.parse('${now['subtotal']}') * 100).round() - off;
    final tax = (taxed * double.parse('${now['tax_rate_pct']}') / 100).round();
    _beforeTrade['${data['discount_id']}'] = (check, offer, points);
    check = {
      ...now,
      'discounts': [
        {
          'discount_id': data['discount_id'],
          'reason': 'points',
          'name': 'Points',
          'kind': 'amount',
          'value': line['amount'],
          'line_id': line['line_id'],
          'amount': line['amount'],
          'points': points,
          'reward': line['reward'],
          'applied_by': data['applied_by'],
          if (data['approval'] != null) 'approved_by': {'staff_id': 's3', 'name': 'Mike'},
        },
        ...?(now['discounts'] as List?),
      ],
      'discount_total': (off / 100).toStringAsFixed(2),
      'tax': (tax / 100).toStringAsFixed(2),
      'total': ((taxed + tax) / 100).toStringAsFixed(2),
    };
    final left = offer['points'] is int ? (offer['points'] as int) - points : null;
    spendOffer = {
      ...offer,
      'points': left ?? offer['points'],
      'rewards': {
        ...dishes,
        'points': left ?? dishes['points'],
        'lines': [
          for (final other in lines)
            if (!identical(other, line)) {...other, if (left != null) 'short': max((other['points'] as int) - left, 0)},
        ],
        'had': [
          ...((dishes['had'] as List?) ?? const []),
          {...line, 'discount_id': data['discount_id']}..remove('short'),
        ],
      },
    };
    if (known?['points'] is int) known!['points'] = (known['points'] as int) - points;
    return null;
  }

  List<Map<String, dynamic>> _spend(String orderId, List<Map<String, dynamic>> ops) {
    final refused = <Map<String, dynamic>>[];
    final order = orders.where((o) => o['order_id'] == orderId).firstOrNull;
    final known = customers[phoneDigits((order?['fields'] as Map?)?['phone']?.toString())];
    for (final op in ops) {
      final offer = spendOffer;
      if (offer == null) return refused;
      final data = (op['data'] as Map).cast<String, dynamic>();
      final spent = offer['spent'] as Map?;
      // points traded for a dish, and such a trade taken off again
      final traded = op['kind'] == 'remove_discount' ? _beforeTrade.remove('${data['discount_id']}') : null;
      if (traded != null) {
        check = traded.$1;
        spendOffer = traded.$2;
        if (known?['points'] is int) known!['points'] = (known['points'] as int) + traded.$3;
        continue;
      }
      if (op['kind'] == 'discount' && data['reason'] == 'points' && data['reward'] != null) {
        final problem = _trade(orderId, data, known);
        if (problem != null) {
          refused.add({
            'op_id': op['op_id'],
            'error': 'invalid_adjustment',
            'problems': [
              {'code': problem.$1, 'message': problem.$2},
            ],
          });
        }
        continue;
      }
      if (op['kind'] == 'remove_discount') {
        final before = _beforeSpend;
        if (spent == null || before == null || spent['discount_id'] != data['discount_id']) continue;
        check = before.$1;
        spendOffer = before.$2;
        _beforeSpend = null;
        if (known?['points'] is int) known!['points'] = (known['points'] as int) + (spent['points'] as int);
        continue;
      }
      if (op['kind'] != 'discount' || data['reason'] != 'points') continue;
      final problem =
          refuseSpend ??
          (offer['pin'] == true && data['approval'] != 'tok-$orderId'
              ? ('needs_approval', "Spending points needs a manager's PIN.")
              : null);
      if (problem != null) {
        refused.add({
          'op_id': op['op_id'],
          'error': 'invalid_adjustment',
          'problems': [
            {'code': problem.$1, 'message': problem.$2},
          ],
        });
        continue;
      }
      // what they take off, in cents: the worth of that many, held to the most this check takes
      final most = offer['most'] as Map;
      final worth = (double.parse('${offer['worth']}') * 100).round(); // cents a hundred points take off
      final cents = min((data['points'] as int) * worth ~/ 100, (double.parse('${most['amount']}') * 100).round());
      final points = (cents * 100 / worth).ceil();
      final amount = (cents / 100).toStringAsFixed(2);
      final now = check ?? {'lines': [], 'subtotal': '0.00', 'tax_rate_pct': '7.00', 'tax': '0.00', 'total': '0.00'};
      final off = (double.parse('${now['discount_total'] ?? 0}') * 100).round() + cents;
      final taxed = (double.parse('${now['subtotal']}') * 100).round() - off;
      final tax = (taxed * double.parse('${now['tax_rate_pct']}') / 100).round();
      _beforeSpend = (check, offer);
      check = {
        ...now,
        'discounts': [
          ...?(now['discounts'] as List?),
          {
            'discount_id': data['discount_id'],
            'reason': 'points',
            'name': 'Points',
            'kind': 'amount',
            'value': amount,
            'line_id': null,
            'amount': amount,
            'points': points,
            'applied_by': data['applied_by'],
            if (data['approval'] != null) 'approved_by': {'staff_id': 's3', 'name': 'Mike'},
          },
        ],
        'discount_total': (off / 100).toStringAsFixed(2),
        'tax': (tax / 100).toStringAsFixed(2),
        'total': ((taxed + tax) / 100).toStringAsFixed(2),
      };
      spendOffer = {
        ...offer,
        'points': offer['points'] is int ? (offer['points'] as int) - points : offer['points'],
        'most': {'points': 0, 'amount': '0.00'},
        'spent': {'discount_id': data['discount_id'], 'points': points, 'amount': amount},
        'why': 'spent',
      };
      if (known?['points'] is int) known!['points'] = (known['points'] as int) - points;
    }
    return refused;
  }

  Future<http.Response> _points(http.Request request) async {
    final had = points;
    if (had == null) return json({'detail': 'Not Found'}, 404);
    if (request.method != 'PUT') return json(had);
    if (pointsDown) throw noWay;
    pointsAuth = request.headers['authorization'];
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    pointsSaves.add(body);
    if (refusePoints != null) {
      return json({
        'detail': {'error': 'bad_value', 'message': refusePoints},
      }, 422);
    }
    // the dishes for points, on a hub that knows of them: an alcoholic drink only where points pay for those
    final drinks = body['spend_alcohol'] ?? (had['spend'] as Map?)?['alcohol'] ?? false;
    final listed = had.containsKey('rewards') && body['rewards'] is List
        ? (body['rewards'] as List).cast<Map<String, dynamic>>()
        : null;
    final drink = listed?.where((row) => rewardDrinks.contains(row['item'])).firstOrNull;
    if (drink != null && drinks != true) {
      return json({
        'detail': {
          'error': 'bad_value',
          'message':
              '${rewardDishes[drink['item']]!.$1} is an alcoholic drink, and points pay for none. Turn on '
              '"Points pay for alcoholic drinks" first, or leave it off the list.',
        },
      }, 422);
    }
    final earning = [
      'per_dollar',
      'alcohol',
      'dine_in',
      'takeout',
      'delivery',
      'catering',
      // the bonus for a first visit is part of what earns, on a hub that knows of it
      if (had.containsKey('first_visit')) 'first_visit',
      // and so are the slow times
      if (had.containsKey('slow')) 'slow',
      // and the bonus for coming back, with its days
      if (had.containsKey('back')) ...['back', 'back_days'],
      // and the dates that earn more
      if (had.containsKey('dates')) 'dates',
      // and the ones that come back every year
      if (had.containsKey('yearly')) 'yearly',
    ];
    final on = (double.tryParse('${body['per_dollar'] ?? had['per_dollar']}') ?? 0) > 0;
    // a date's name is no part of what earns: one typed or taken off makes no version of the rules, and a
    // hub from before names keeps none; a slow time's likewise, on a hub that keeps those
    final names = had.containsKey('date_name_most');
    final slowNames = had.containsKey('slow_name_most');
    Object? bare(Object? value) => value is List
        ? [
            for (final one in value)
              if (one is Map) ({...one}..remove('name')) else one,
          ]
        : value;
    final changed = earning.any(
      (name) => body.containsKey(name) && jsonEncode(bare(body[name])) != jsonEncode(bare(had[name])),
    );
    final was = had['on'] == true || had['ever'] == true;
    points = {
      ...had,
      for (final name in [...earning, 'days'])
        if (body.containsKey(name)) name: (name == 'slow' ? slowNames : names) ? body[name] : bare(body[name]),
      'on': on,
      'ever': was || on,
      // whether the bill says points, on a hub that can
      if (had.containsKey('on_bill') && body['on_bill'] is bool) 'on_bill': body['on_bill'],
      // and whether the bill of a check with no guest asks for a number
      if (had.containsKey('ask_number') && body['ask_number'] is bool) 'ask_number': body['ask_number'],
      // and whether the bill names the dishes to be had for points
      if (had.containsKey('rewards_on_bill') && body['rewards_on_bill'] is bool)
        'rewards_on_bill': body['rewards_on_bill'],
      // and whether a bill that says what its check earns names the slow times
      if (had.containsKey('slow_on_bill') && body['slow_on_bill'] is bool) 'slow_on_bill': body['slow_on_bill'],
      // the dishes for points, as one list, named by the menu
      if (listed != null)
        'rewards': [
          for (final row in listed)
            reward(row['item'] as String, row['points'] as int, variant: (row['variant'] ?? '') as String),
        ],
      // what points are worth when spent, on a hub that knows of spending: kept as sent, by whoever saved
      if (had['spend'] case final Map spent when ['worth', 'spend_alcohol', 'spend_pin'].any(body.containsKey)) ...{
        'spend': {
          'worth': '${body['worth'] ?? spent['worth']}',
          'alcohol': body['spend_alcohol'] ?? spent['alcohol'],
          'pin': body['spend_pin'] ?? spent['pin'],
          'on': (double.tryParse('${body['worth'] ?? spent['worth']}') ?? 0) > 0,
        },
        'spend_by': pointsKeeper,
        'spend_since': pointsToday,
      },
      if (changed && (was || on)) ...{
        'from': pointsToday,
        'by': pointsKeeper,
        'since': had['since'] ?? pointsToday,
        'earlier': [
          if (was && had['from'] != pointsToday)
            {
              for (final name in earning) name: had[name],
              'from': had['from'],
              'by': had['by'],
              'until': DateTime.parse(pointsToday).subtract(const Duration(days: 1)).toIso8601String().substring(0, 10),
            },
          ...(had['earlier'] as List? ?? const []),
        ],
      },
    };
    return json(points!);
  }

  Future<http.Response> _suggest(http.Request request) async {
    final lists = addressLists;
    if (lists == null) return json({'detail': 'Not Found'}, 404);
    if (addressesDown) throw noWay;
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    addressAsks.add(body);
    await addressWaits?.future;
    final typed = '${body['typed']}'.trim().replaceAll(RegExp(r'\s+'), ' ');
    final listed = lists[typed.toLowerCase()] ?? const <Map<String, dynamic>>[];
    bool own(Map<String, dynamic> one) => one['from'] == 'customer' || one['from'] == 'orders';
    final shown = [
      for (final one in listed)
        if (body['own'] != false || !own(one)) one,
    ];
    final answered = shown.where((one) => !own(one)).map((one) => one['from'] as String).firstOrNull;
    return json({
      'typed': typed,
      'suggestions': shown,
      'credit': addressCredits[answered],
      if (addressLeft != null) ...{
        'service': answered,
        'title': addressTitles[answered],
        'left': answered == null ? null : addressLeft,
        'monthly_most': addressMost[answered],
      },
    });
  }

  Future<http.Response> _distance(http.Request request) async {
    final fees = deliveryFees;
    if (fees == null || !fees.containsKey('lookup')) return json({'detail': 'Not Found'}, 404);
    if (fees['lookup'] != true) {
      return json({
        'detail': {'error': 'no_lookup', 'message': 'this hub has no map service to ask'},
      }, 409);
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    distanceAsks.add(body);
    await distanceWaits?.future;
    final kept = body['fresh'] == true ? null : savedDistances[body['phone']]?[body['address']];
    final first = kept ?? (refuseDistance == null ? distances[body['address']] : null);
    // whatever the first says, the second is tried
    final second = first == null && (fees['services'] as List? ?? const []).length > 1
        ? secondDistances[body['address']]
        : null;
    final said = first ?? second;
    if (said == null) {
      final reason = refuseDistance ?? 'not_found';
      return json({
        'detail': {
          'error': 'lookup_failed',
          'reason': reason,
          'message': reason == 'not_found'
              ? 'The map service could not find that address. Check it, or pick the fee by hand.'
              : 'The map service is not answering. Pick the fee by hand.',
        },
      }, 424);
    }
    final far = fees['by'] == 'minutes' ? (said['minutes'] as int).toDouble() : double.parse('${said['miles']}');
    final charged = fees['enabled'] == true && (fees['bands'] as List).isNotEmpty;
    Map? band;
    if (charged) {
      for (final listed in (fees['bands'] as List).cast<Map>()) {
        if (far <= double.parse('${listed['up_to']}')) {
          band = listed;
          break;
        }
      }
    }
    // on a hub that knows the order: the first that is asked measured what the first knows, the next one
    // the rest; and the first that is asked about the roads says the drive right now
    final asking = driveAsking('distance'), roads = driveAsking('traffic').firstOrNull;
    final who = driveLookups == null
        ? null
        : kept != null
        ? 'geocodio'
        : second != null && asking.length > 1
        ? asking[1]
        : asking.firstOrNull;
    return json({
      ...said,
      'by': fees['by'],
      'band': band,
      'beyond': charged && band == null,
      ...mapMark,
      // a hub that knows of second services says both of every answer
      if (fees.containsKey('services')) ...{'credit': null, 'keep': true},
      if (second != null) ...secondSays,
      if (who != null) ...{
        'service': who,
        'credit': driveCredits[who],
        'keep': who == 'geocodio',
        ..._driveLeft('distance', who),
      },
      'saved': kept != null,
      // a hub that knows of live traffic says the drive right now, or that nobody could say
      if (fees.containsKey('live'))
        'drive_now': fees['live'] == true && body['now'] == true && !noRoads && drivesNow[body['address']] != null
            ? {
                'minutes': drivesNow[body['address']],
                'before': liveDrive?['before'] ?? 25,
                'credit': driveLookups == null ? 'Google Maps' : driveCredits[roads],
                if (driveLookups != null && roads != null) ...{'service': roads, ..._driveLeft('traffic', roads)},
              }
            : null,
    });
  }

  /// A band's reach as the hub writes it: "2", "2.5".
  static String _reach(Object? value) => double.parse('$value').toString().replaceFirst(RegExp(r'\.0$'), '');

  /// A picked fee as the hub fills it in from its prices: the band's price, what it goes by, whether it is
  /// taxed. No band: no fee on purpose. A band it does not list: nothing is kept.
  Map<String, dynamic>? _feeFor(Object? picked) {
    if (picked is! Map) return null;
    // what the map said of the address travels with the pick, and is kept beside it
    final told = {if (picked['measured'] case final Map measured) 'measured': measured};
    final fees = deliveryFees;
    // a custom fee, for a delivery further than the bands reach: the amount as it was typed
    if (picked['custom'] case final String typed) {
      return {'by': 'custom', 'up_to': null, 'amount': typed, 'taxed': fees?['taxed'] == true, ...told};
    }
    if (picked['up_to'] == null) return {'up_to': null, 'amount': '0.00', ...told};
    for (final band in (fees?['bands'] as List? ?? const []).cast<Map>()) {
      if (band['up_to'] == _reach(picked['up_to'])) {
        return {
          'by': fees!['by'],
          'up_to': band['up_to'],
          'amount': band['fee'],
          'taxed': fees['taxed'] == true,
          ...told,
        };
      }
    }
    return null;
  }

  /// The to-go question it keeps (`GET/PUT /settings/bag`, docs/to-go-question.md), the token the last save
  /// carried and a reason to refuse the next save with. Null is a hub older than the question, which a
  /// terminal sends its to-go orders to with nothing asked: what the tests written before it still run
  /// against. [standardBag] is the question as a new hub has it.
  Map<String, dynamic>? bag;
  String? bagAuth;
  String? refuseBag;
  static Map<String, dynamic> get standardBag => {
    'enabled': true,
    'question': 'What goes in the bag?',
    'choices': [
      {'id': 'chopsticks', 'name': 'Chopsticks'},
      {'id': 'forks', 'name': 'Forks'},
      {'id': 'napkins', 'name': 'Napkins'},
    ],
  };

  /// How it rounds to the cent (`GET/PUT /settings/cent_rounding`, docs/rounding.md): the rule it keeps, the
  /// token the last save carried and a reason to refuse the next save with. Null is a hub older than the
  /// setting, which rounds the one standard way: what the tests written before it still run against.
  String? centRule;
  String? centRuleAuth;
  String? refuseCentRule;
  static const centRules = [
    'half_up',
    'half_down',
    'half_away_from_zero',
    'half_toward_zero',
    'half_even',
    'ceiling',
    'floor',
  ];

  /// The one-tap notes to the kitchen it keeps (`GET/PUT /settings/kitchen_notes`, docs/kitchen-notes.md),
  /// the token the last save carried and a reason to refuse the next save with. Null is a hub older than the
  /// notes, on which a dish's note is typed: what the tests written before them still run against.
  List<String>? kitchenNotes;
  String? kitchenNotesAuth;
  String? refuseKitchenNotes;
  static List<String> get standardKitchenNotes => [
    'Rush',
    'Split for 2',
    'Well done',
    'Less oil',
    'Less salt',
    'See server',
  ];

  /// The void rules it keeps (`GET/PUT /settings/voids`), the token the last save carried and a reason to
  /// refuse the next save with. Null is a hub older than the rules, which a terminal voids on with the
  /// operator's word alone: what the tests written before the rules still run against. [purposes] is what
  /// each manager's PIN was asked for (`POST /approvals`), and [report] what it says came off the register.
  Map<String, dynamic>? voids;
  String? voidsAuth;
  String? refuseVoids;
  final purposes = <String>[];
  Map<String, dynamic>? report;

  /// The allergens the menu names (`GET /menu/allergens`): what a server picks from when a guest tells of an
  /// allergy. Null is a hub older than allergies on the order (404). An `allergy` operation is kept on the
  /// order, and each dish is marked with what its `priced.contains` has of it, as the real hub does.
  List<Map<String, dynamic>>? allergens = [
    {'code': 'milk', 'name': 'Milk'},
    {'code': 'egg', 'name': 'Eggs'},
    {'code': 'fish', 'name': 'Fish'},
    {'code': 'crustacean', 'name': 'Crustacean shellfish'},
    {'code': 'tree_nut', 'name': 'Tree nuts'},
    {'code': 'peanut', 'name': 'Peanuts'},
    {'code': 'wheat', 'name': 'Wheat'},
    {'code': 'soy', 'name': 'Soybeans'},
    {'code': 'sesame', 'name': 'Sesame'},
  ];

  /// The time clock (docs/time-clock.md). [timeClock] is the setting it keeps (`GET/PUT /settings/time_clock`;
  /// null for a hub older than the clock) and [timeClockAuth] the token its last save carried. A PIN at the
  /// clock (`POST /timeclock/punch`) is Amy's 1111 or Ben's 2222; each punch that came is in [punches], and
  /// the hub's own clock is [clockNow], which a test moves. [shifts] are the shifts it holds, as the report
  /// lists them (`GET /timeclock/report`, whose asks are in [clockAsks]); [unended] is what a person's answer
  /// carries as the shift nobody clocked them out of. A manager's add, correction or removal is kept in
  /// [shiftChanges] as (method, path, body), and refused with [refuseShift] (an error code and its message).
  Map<String, dynamic>? timeClock;
  String? timeClockAuth;
  final punches = <Map<String, dynamic>>[];
  int clockNow = DateTime(2026, 11, 16, 16, 2).millisecondsSinceEpoch;
  final shifts = <Map<String, dynamic>>[];
  final unended = <String, Map<String, dynamic>>{};
  final clockAsks = <Map<String, String>>[];
  final shiftChanges = <(String, String, Map<String, dynamic>)>[];
  (String, String)? refuseShift;
  String? clockAuth;
  final _punched = <String, String>{}; // punch id -> staff id
  static const _atClock = {
    '1111': {'staff_id': 's1', 'name': 'Amy', 'role': 'server'},
    '2222': {'staff_id': 's2', 'name': 'Ben', 'role': 'bartender'},
  };

  /// The day's report (docs/day-report.md). [days] answers `GET /reports/day` by the day asked for ("" for
  /// the running one, which is [dayRunning]); a day it has nothing for reads all zeroes, and null is a hub
  /// older than the report. Each ask is in [dayAsks] ("" for none) and the token of the last one in
  /// [dayAuth]. `POST /reports/day/print` keeps its body in [dayPrints] and answers the printer
  /// [dayPrinter], or 409 `no_printer` when that is null. [refuseDay] answers both with a status instead.
  Map<String, Map<String, dynamic>>? days = {};
  String dayRunning = '2026-11-16';
  final dayAsks = <String>[];
  String? dayAuth;
  final dayPrints = <Map<String, dynamic>>[];
  String? dayPrinter = 'Takeout';
  int? refuseDay;

  /// Today so far (docs/today.md). [today] answers `GET /reports/today`; null is a hub older than it. Each
  /// ask's token is in [todayAuth] and they are counted in [todayAsks]. [refuseToday] answers with a status
  /// instead: 403 as the hub words a power taken back.
  Map<String, dynamic>? today;
  int todayAsks = 0;
  String? todayAuth;
  int? refuseToday;

  /// The rush (`PUT /settings/rush`), on a hub whose quotes name one (`'rush': null` for none): the minutes
  /// it was set to, in order, and the token of the last ask.
  final rushSet = <int>[];
  String? rushAuth;

  /// Sales over a span of days (docs/sales-report.md). [sales] answers `GET /reports/sales` by the days asked
  /// for, written "2026-11-09..2026-11-15" ("" when none were named: the running day); a span it has nothing
  /// for reads all zeroes beside the same days whole weeks earlier, and null is a hub older than the
  /// report. Each ask is in [salesAsks] and the token of the last one in [salesAuth]. [refuseSales] answers
  /// with a status instead, saying [salesRefusal]. While [salesHeld] is set no answer goes out until a test
  /// completes it: a hub still adding up.
  Map<String, Map<String, dynamic>>? sales = {};
  Completer<void>? salesHeld;
  final salesAsks = <String>[];
  String? salesAuth;
  int? refuseSales;
  String salesRefusal = 'sign in with a manager PIN';

  /// The same days as a table for a spreadsheet (docs/sales-report.md, "For the accountant"). [sheets]
  /// answers `GET /reports/sales/sheet` by the days asked for, written as [sales] writes them; a span it has
  /// nothing for reads a line of zeroes for each of its days, and null is a hub older than the table. Each
  /// ask is in [sheetAsks] and the token of the last one in [sheetAuth]. [refuseSheet] answers with a status
  /// instead. While [sheetHeld] is set no answer goes out until a test completes it.
  Map<String, Map<String, dynamic>>? sheets = {};
  Completer<void>? sheetHeld;
  final sheetAsks = <String>[];
  String? sheetAuth;
  int? refuseSheet;

  /// Dishes sold over a span of days (docs/dishes-sold.md). [dishes] answers `GET /reports/dishes` by the
  /// days asked for, written as [sales] writes them; a span it has nothing for lists no dish, and null is a
  /// hub older than the list. Each ask is in [dishesAsks] and the token of the last one in [dishesAuth].
  /// [refuseDishes] answers with a status instead. While [dishesHeld] is set no answer goes out until a test
  /// completes it.
  Map<String, Map<String, dynamic>>? dishes = {};
  Completer<void>? dishesHeld;
  final dishesAsks = <String>[];
  String? dishesAuth;
  int? refuseDishes;

  /// The food cost week after week (docs/food-cost-aim.md). [weeks] answers `GET /reports/dishes/weeks`, each
  /// week written as [dishes] writes a span, without its dishes; null is a hub older than it. The asks are
  /// counted in [weeksAsks] and the token of the last one is in [weeksAuth]. While [weeksHeld] is set no
  /// answer goes out until a test completes it, and the answer is of what [weeks] is by then.
  List<Map<String, dynamic>>? weeks = [];
  Completer<void>? weeksHeld;
  int weeksAsks = 0;
  String? weeksAuth;

  /// One dish week after week: the weeks of each dish asked for with `?dish=`, by its code, each week with
  /// the dish's own row in `dishes`; a code that is not here is refused as the hub refuses one the menu does
  /// not have. Null is a hub that reads the weeks and not yet a dish's own: it answers [weeks], and says no
  /// dish back. The dish of each asking is in [weeksDishes], null where none was asked for. With
  /// [weeksDishSaid] the hub says that code back whatever dish was asked for: an answer for another dish.
  Map<String, List<Map<String, dynamic>>>? dishWeeks = {};
  final List<String?> weeksDishes = [];
  String? weeksDishSaid;

  /// Each size week after week: the sizes the hub names of a dish asked for with `?dish=`, by the dish's
  /// code, each with its `variant` and its `name` (none for a dish of one size). A dish that is not here
  /// is answered by a hub from before it, which names no sizes at all. What is under `''` is named with
  /// no dish asked for, which no hub does: the app is to take no notice of it.
  Map<String, List<Map<String, dynamic>>> dishSizes = {};

  /// Suggestions taken over a span of days (docs/goes-with.md). [suggestions] answers
  /// `GET /reports/suggestions` by the days asked for, written as [sales] writes them; a span it has nothing
  /// for took nothing, and null is a hub older than the report. Each ask is in [suggestionsAsks] and the
  /// token of the last one in [suggestionsAuth]. [refuseSuggestions] answers with a status instead. While
  /// [suggestionsHeld] is set no answer goes out until a test completes it.
  Map<String, Map<String, dynamic>>? suggestions = {};
  Completer<void>? suggestionsHeld;
  final suggestionsAsks = <String>[];
  String? suggestionsAuth;
  int? refuseSuggestions;

  /// How long the kitchen took over a span of days (docs/kitchen-times.md). [kitchenTimes] answers
  /// `GET /reports/kitchen` by the days asked for, written as [sales] writes them; a span it has nothing for
  /// timed nothing, and null is a hub older than the report. Each ask is in [kitchenTimesAsks] and the token
  /// of the last one in [kitchenTimesAuth]. [refuseKitchenTimes] answers with a status instead. While
  /// [kitchenTimesHeld] is set no answer goes out until a test completes it.
  Map<String, Map<String, dynamic>>? kitchenTimes = {};
  Completer<void>? kitchenTimesHeld;
  final kitchenTimesAsks = <String>[];
  String? kitchenTimesAuth;
  int? refuseKitchenTimes;

  /// The guest list (docs/guest-list.md). [guests] answers `GET /reports/guests`; null is a hub older than
  /// the list. [guestDetails] answers `GET /reports/guests/<digits>` by the number asked for; one it has
  /// nothing for is `no_guest`. How often the list was asked is [guestsAsks], the numbers read closely are
  /// in [guestAsks], and the token of the last ask of either in [guestsAuth]. [refuseGuests] answers the
  /// list with a status instead, and [refuseGuest] one guest. While [guestsHeld] is set the list does not go
  /// out until a test completes it, and while [guestHeld] is set no guest does.
  Map<String, dynamic>? guests = {};
  Map<String, Map<String, dynamic>> guestDetails = {};
  Completer<void>? guestsHeld;
  Completer<void>? guestHeld;
  int guestsAsks = 0;
  final guestAsks = <String>[];
  String? guestsAuth;
  int? refuseGuests;
  int? refuseGuest;

  /// What the guest list writes about a guest (`PUT /reports/guests/<digits>`): every call is in
  /// [guestKeeps], the number with what was sent. The hub keeps it as the real one does: the guest's row in
  /// [guests] and in [guestDetails] gets the note and the tags sent (one left out stays), the tags each
  /// once and in the order of the alphabet, with [guestKeeper] as who wrote what changed at [clockNow].
  /// [refuseKeep] answers with that status instead and keeps nothing, [keepRefusal] its reason; while
  /// [keepHeld] is set no answer goes out until a test completes it.
  final guestKeeps = <(String, Map<String, dynamic>)>[];
  String guestKeeper = 'Mike';

  /// What a manager typed about a guest themselves (docs/guest-list.md, "A guest's name, e-mail and
  /// address"), by the number and by what it is ("name", "email", "address"), each as the real hub says
  /// it: `said`, `by`, `at_ms`. A hub whose list says `name_max` keeps it ([typing] makes one of a list):
  /// the `details` sent with a guest are kept here, each that is not as it was typed before, an e-mail
  /// address that is none and a text that looks like a card number are refused (422) and keep nothing, the
  /// guest's name in the list is the one typed, a guest read closely says `email`, `address` and `typed`,
  /// a number of no guest that is typed in gets a row among the `tagged` with `typed`, and one nothing
  /// typed stands about any more, with no tag, leaves it. The answer then has `guest` too, as the real one.
  final guestTyped = <String, Map<String, Map<String, dynamic>>>{};

  /// The guest list of [answer] as a hub answers it that keeps what is typed about a guest.
  static Map<String, dynamic> typing(Map<String, dynamic> answer) => {
    ...answer,
    'name_max': 60,
    'email_max': 254,
    'address_max': 200,
  };

  bool get _types => guests?['name_max'] is num;

  /// The name each number was tagged by (the `name` sent with its tags), kept while it carries a tag, as
  /// the real hub does. A hub whose list says `tagged` (the numbers that carry a tag and have no order in
  /// the year) keeps that list too: a number of no guest that is given a tag gets a row there under its
  /// name, and one whose last tag is taken off leaves it.
  final tagNames = <String, String>{};

  /// The row the real hub lists for a number that carries a tag and has no visit in the year.
  static Map<String, dynamic> taggedRow(
    String phone,
    String name,
    List<String> tags, {
    String note = '',
    int? sinceMs,
    int ordersEver = 0,
  }) => {
    'phone': phone,
    'name': name,
    'note': note,
    'tags': tags,
    'visits': 0,
    'spent': '0.00',
    'per_visit': null,
    'last': null,
    'first': null,
    'since_ms': sinceMs,
    'orders_ever': ordersEver,
    'lately': 0,
    'regular': false,
    'lapsed': false,
    'new': false,
    'favourites': <Map<String, dynamic>>[],
  };

  /// A row of the hub's list of the customers from before this POS (`before` of [guests],
  /// docs/customer-list.md): one with no visit in the year and no tag, lean as the hub sends it, with
  /// every word left out that says nothing. [last] is the day of their latest order before this POS;
  /// [sinceKnown] false is a customer whose first order nobody dated.
  static Map<String, dynamic> beforeRow(
    String phone,
    String name, {
    int orders = 0,
    String? last,
    int? sinceMs,
    bool sinceKnown = true,
    String note = '',
    int? ordersEver,
  }) => {
    'phone': phone,
    if (name.isNotEmpty) 'name': name,
    if (note.isNotEmpty) 'note': note,
    'since_ms': ?sinceMs,
    if ((ordersEver ?? orders) > 0) 'orders_ever': ordersEver ?? orders,
    if (!sinceKnown) 'since_known': false,
    if (orders > 0) 'orders_before': orders,
    'last_before': ?last,
  };

  /// The row the hub answers for a customer from before this POS where it is not lean: among the tagged,
  /// and read closely. [lean] is their row of [beforeRow].
  static Map<String, dynamic> wholeBefore(Map<String, dynamic> lean, {List<String> tags = const [], String? name}) => {
    ...taggedRow(
      lean['phone'] as String,
      name ?? lean['name'] as String? ?? '',
      tags,
      note: lean['note'] as String? ?? '',
      sinceMs: lean['since_ms'] as int?,
      ordersEver: lean['orders_ever'] as int? ?? 0,
    ),
    'since_known': lean['since_known'] ?? true,
    'orders_before': lean['orders_before'] ?? 0,
    'last_before': lean['last_before'],
  };

  /// What the list of the customers from before calls each number that stands among the tagged now.
  final beforeNames = <String, String>{};
  int? refuseKeep;
  String keepRefusal = 'a guest carries 6 tags at most';
  Completer<void>? keepHeld;

  /// The box that tags a guest from their reservation or the waitlist (`GET /reports/guests/tags`,
  /// docs/guest-list.md): [tagBox] false is a hub older than it, which takes "tags" for a guest's number
  /// and knows none. It offers the two standard tags and every tag some number of [ringTags] carries, each
  /// with how many do, and says what the number asked about carries. [tagBoxAsks] are the numbers asked
  /// about, each with the token its ask carried; [refuseTagBox] answers with that status instead, and
  /// [tagBoxDown] fails the call as if no hub answered. A tag kept for a number ([_keepGuest]) is then on
  /// that number in [ringTags] and on its reservations and its parties, as the real hub answers them.
  bool tagBox = true;
  final tagBoxAsks = <(String, String?)>[];
  int? refuseTagBox;
  bool tagBoxDown = false;

  /// Points given or taken by hand (docs/points.md, "By hand"). [handChanges] is every change the hub
  /// keeps, the first first, each as the real hub says one; null is a hub from before them, which takes
  /// "points" for a guest's number and has no such guest. `POST /reports/guests/<digits>/points` makes one
  /// as the real hub does. Every call is in [handPosts], the number with what was sent. The PIN is weighed
  /// against [people] and kept in [pins]: a manager's makes the change, anybody else's is `not_allowed`, one
  /// nobody has is 401, and while [handLocked] is set the terminal is locked whatever was typed. A number
  /// the list has no guest for is `no_guest`; more taken than the guest has is refused in the hub's words;
  /// an `id` it has kept already changes nothing. A change moves the guest's points in their row of [guests]
  /// and in [guestDetails], stands first among their `points_changes`, and counts in `points_by_hand` and
  /// the `totals` of the list; it is kept under the name the PIN is, at [clockNow]. [refuseHand] answers
  /// with that status, code and sentence before any PIN is weighed, and [handDown] fails the call as if no
  /// hub answered. `GET /reports/guests/points` lists them, the newest first: [handListAsks] counts the
  /// asks, [handListAuth] is the token of the last, [refuseHandList] answers with a status instead, and
  /// [handMore] says the hub cut the list at its newest.
  List<Map<String, dynamic>>? handChanges;
  final handPosts = <(String, Map<String, dynamic>)>[];
  bool handLocked = false;
  (int, String, String)? refuseHand;
  bool handDown = false;
  int handListAsks = 0;
  String? handListAuth;
  int? refuseHandList;
  bool handMore = false;

  /// What a hub that takes changes by hand says with the rules of the points.
  static const byHand = {'most': 10000, 'reason_max': 120};

  /// One change as the real hub keeps it.
  static Map<String, dynamic> handChange(
    String id,
    String phone,
    int points,
    String reason, {
    String by = 'Mike',
    required int atMs,
  }) => {
    'id': id,
    'phone': phone,
    'points': points,
    'reason': reason,
    'by': by,
    'at_ms': atMs,
    'day': DateTime.fromMillisecondsSinceEpoch(atMs).toIso8601String().substring(0, 10),
  };

  http.Response _handList(http.Request request) {
    handListAuth = request.headers['authorization'];
    if (refuseHandList != null) {
      return json({
        'detail': {'error': refuseHandList == 403 ? 'not_allowed' : 'sign_in', 'message': salesRefusal},
      }, refuseHandList!);
    }
    handListAsks++;
    final kept = handChanges!;
    return json({
      'first': '2025-11-17',
      'last': '2026-11-16',
      'now_ms': clockNow,
      'changes': kept.reversed.toList(),
      'more': handMore,
      'given': kept.fold<int>(0, (sum, one) => sum + ((one['points'] as int) > 0 ? one['points'] as int : 0)),
      'taken': kept.fold<int>(0, (sum, one) => sum + ((one['points'] as int) < 0 ? -(one['points'] as int) : 0)),
      ...byHand,
    });
  }

  http.Response _byHand(http.Request request, String phone) {
    final sent = jsonDecode(request.body) as Map<String, dynamic>;
    handPosts.add((phone, sent));
    if (handDown) throw noWay;
    http.Response no(int status, Map<String, dynamic> detail) => json({'detail': detail}, status);
    if (refuseHand case (final status, final code, final words)?) return no(status, {'error': code, 'message': words});
    pins.add(sent['pin'] as String? ?? '');
    if (handLocked) return no(423, {'error': 'locked', 'seconds': 60});
    final who = people[sent['pin']];
    if (who == null) return no(401, {'error': 'unknown_credential'});
    if (who.$3 != 'manager' && who.$3 != 'owner') {
      return no(403, {'error': 'not_allowed', 'role': who.$3, 'power': 'points'});
    }
    final rows = [
      ...(guests?['guests'] as List? ?? const []).cast<Map<String, dynamic>>(),
      if (guests?['tagged'] is List) ...(guests!['tagged'] as List).cast<Map<String, dynamic>>(),
    ];
    final listed = rows.where((row) => row['phone'] == phone).firstOrNull;
    final detail = guestDetails[phone];
    final closely = detail?['guest'] as Map?;
    if (listed == null && closely == null) {
      return no(404, {'error': 'no_guest', 'message': 'No visit from this number in the last year.'});
    }
    final kept = handChanges!;
    if (kept.any((one) => one['id'] == sent['id'])) return json(detail ?? {'guest': listed});
    final points = sent['points'] as int;
    final has = (closely ?? listed!)['points'] as int? ?? 0;
    if (points < 0 && -points > has) {
      final name = (closely ?? listed!)['name'] as String? ?? '';
      final called = name.isEmpty ? 'This guest' : name;
      return no(422, {
        'error': 'bad_value',
        'message': has <= 0
            ? '$called has no points to take.'
            : '$called has $has point${has == 1 ? '' : 's'}: no more than that can be taken.',
      });
    }
    final change = handChange(
      sent['id'] as String,
      phone,
      points,
      sent['reason'] as String,
      by: who.$2,
      atMs: clockNow,
    );
    kept.add(change);
    for (final Map row in [?listed, ?closely]) {
      row['points'] = has + points;
    }
    if (detail != null) {
      detail['points_changes'] = [
        {...change, if (points > 0) 'until': '2027-11-15', 'gone': false},
        ...?(detail['points_changes'] as List?),
      ];
    }
    final all = guests;
    if (all != null) {
      final was = all['points_by_hand'] as Map? ?? const {};
      all['points_by_hand'] = {
        'changes': (was['changes'] as int? ?? 0) + 1,
        'given': (was['given'] as int? ?? 0) + (points > 0 ? points : 0),
        'taken': (was['taken'] as int? ?? 0) + (points < 0 ? -points : 0),
      };
      if (all['totals'] case final Map totals when totals['points'] is int) {
        all['totals'] = {...totals, 'points': (totals['points'] as int) + points};
      }
    }
    return json(detail ?? {'guest': listed});
  }

  http.Response _tagBox(http.Request request) {
    if (tagBoxDown) throw noWay;
    final digits = phoneDigits(request.url.queryParameters['phone']);
    tagBoxAsks.add((digits, request.headers['authorization']));
    if (refuseTagBox != null) {
      return json({
        'detail': {'error': refuseTagBox == 403 ? 'not_allowed' : 'sign_in', 'message': 'sign in with a manager PIN'},
      }, refuseTagBox!);
    }
    final kept = ringTags ?? const <String, List<String>>{};
    final counts = <String, int>{'VIP': 0, 'Friend of the house': 0};
    for (final tags in kept.values) {
      for (final tag in tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final offered = counts.entries.toList()
      ..sort((a, b) => a.value != b.value ? b.value - a.value : a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    final carried = kept[digits] ?? const <String>[];
    return json({
      'tags': [
        for (final one in offered) {'tag': one.key, 'guests': one.value},
      ],
      'tag_max': 24,
      'tags_most': 6,
      'phone': digits,
      'carried': carried,
      'tags_by': carried.isEmpty ? '' : guestKeeper,
      'tags_ms': carried.isEmpty ? null : clockNow,
    });
  }

  /// The checks that wait for who paid, the newest first.
  List<Map<String, dynamic>> _waitingChecks() =>
      [
        for (final check in paidChecks!.values)
          if (check['waits'] == true) check,
      ]..sort((a, b) {
        final day = (b['day'] as String).compareTo(a['day'] as String);
        return day != 0 ? day : (b['opened_ms'] as int? ?? 0).compareTo(a['opened_ms'] as int? ?? 0);
      });

  /// What the guest list says of them: how many, and what they come to.
  Map<String, dynamic> _waiting() {
    final waits = _waitingChecks();
    final cents = waits.fold<int>(0, (sum, check) => sum + (double.parse(check['net'] as String) * 100).round());
    return {'checks': waits.length, 'net': (cents / 100).toStringAsFixed(2)};
  }

  http.Response _paid(http.Request request, String path) {
    paidAuth = request.headers['authorization'];
    if (paidDown) throw noWay;
    if (path == '/reports/guests/payers') {
      paidListAsks++;
      return json({'first': '2025-11-17', 'last': '2026-11-16', 'now_ms': clockNow, 'checks': _waitingChecks()});
    }
    final id = path.substring('/reports/guests/payers/'.length);
    final check = paidChecks![id];
    if (request.method == 'GET') paidAsks.add(id);
    if (check == null) {
      return json({
        'detail': {
          'error': 'no_check',
          'message': 'This check is no visit of the last year, or the hub noted no guest on it.',
        },
      }, 404);
    }
    if (request.method == 'GET') return json(check);
    if (refusePaid != null) {
      return json({
        'detail': {'error': 'sign_in', 'message': salesRefusal},
      }, refusePaid!);
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final key = body['guest'] as String? ?? '';
    final pays = body['pays'] != false;
    final guests = (check['guests'] as List).cast<Map<String, dynamic>>();
    if (guests.every((guest) => guest['key'] != key)) {
      return json({
        'detail': {'error': 'unknown_guest', 'message': 'This guest is not a guest of this check any more.'},
      }, 404);
    }
    paidSaid.add((id, key, pays));
    final one = guests.firstWhere((guest) => guest['key'] == key);
    final wasBy = check['said_by'] as String? ?? '';
    // the guest somebody said: this one now, or whoever was said before when the word taken back is not theirs
    final before = wasBy.isEmpty ? null : guests.where((guest) => guest['pays'] == true).firstOrNull;
    final said = pays ? (one['typed'] == true ? null : one) : (identical(before, one) ? null : before);
    // for want of a word: the number typed on the check, or its only guest
    final byItself =
        guests.where((guest) => guest['typed'] == true).firstOrNull ?? (guests.length == 1 ? guests.single : null);
    final payer = said ?? byItself;
    paidChecks![id] = {
      ...check,
      'guests': [
        for (final guest in guests) {...guest, 'pays': identical(guest, payer)},
      ],
      'waits': payer == null,
      'said_by': said == null ? '' : (pays ? paidBy : wasBy),
    };
    return json(paidChecks![id]!);
  }

  Future<http.Response> _keepGuest(http.Request request, String phone) async {
    guestsAuth = request.headers['authorization'];
    final sent = jsonDecode(request.body) as Map<String, dynamic>;
    guestKeeps.add((phone, sent));
    if (keepHeld != null) await keepHeld!.future;
    if (refuseKeep != null) {
      return json({
        'detail': {'error': refuseKeep == 422 ? 'bad_value' : 'sign_in', 'message': keepRefusal},
      }, refuseKeep!);
    }
    // what was typed about the guest themselves is looked at before anything is kept
    final details = <String, String>{};
    if (sent['details'] case final Map typedNow when _types) {
      http.Response no(String words) => json({
        'detail': {'error': 'bad_value', 'message': words},
      }, 422);
      for (final MapEntry(:key, :value) in typedNow.entries) {
        if (value is! String) continue;
        final words = value.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (RegExp(r'(?:\d[ -]?){13,19}').hasMatch(words)) {
          return no('That looks like a payment card number. The POS keeps none: take it out.');
        }
        if (key == 'email' && words.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(words)) {
          return no('That is not an e-mail address.');
        }
        details['$key'] = words;
      }
    }
    final ordered = (guests?['guests'] as List? ?? const []).cast<Map<String, dynamic>>();
    final others = guests?['tagged'] is List ? (guests!['tagged'] as List).cast<Map<String, dynamic>>() : null;
    final old = guests?['before'] is List ? (guests!['before'] as List).cast<Map<String, dynamic>>() : null;
    final rows = [...ordered, ...?others, ...?old];
    final listed = rows.where((row) => row['phone'] == phone).firstOrNull;
    final detail = guestDetails[phone];
    final row = listed ?? (detail?['guest'] as Map<String, dynamic>?) ?? <String, dynamic>{'phone': phone};
    final was = (
      note: row['note'] as String? ?? '',
      tags: [...?((row['tags'] as List?)?.cast<String>() ?? ringTags?[phone])],
    );
    final note = sent.containsKey('note') ? (sent['note'] as String).trim().replaceAll(RegExp(r'\s+'), ' ') : was.note;
    final tags = sent.containsKey('tags')
        ? ({for (final tag in (sent['tags'] as List).cast<String>()) tag.toLowerCase(): tag}.values.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())))
        : was.tags;
    final sameNote = note == was.note, sameTags = '$tags' == '${was.tags}';
    final before = detail ?? const <String, dynamic>{};
    final answer = <String, dynamic>{
      'phone': phone,
      'note': note,
      'note_by': sameNote ? (before['note_by'] ?? '') : guestKeeper,
      'note_ms': note.isEmpty ? null : (sameNote ? before['note_ms'] : clockNow),
      'tags': tags,
      'tags_by': sameTags ? (before['tags_by'] ?? '') : guestKeeper,
      'tags_ms': tags.isEmpty ? null : (sameTags ? before['tags_ms'] : clockNow),
    };
    for (final kept in [?listed, ?(detail?['guest'] as Map<String, dynamic>?)]) {
      kept['note'] = note;
      kept['tags'] = tags;
    }
    // the name comes with the tags and stays while the number carries one
    final said = (sent['name'] as String? ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (tags.isEmpty) {
      tagNames.remove(phone);
    } else if (said.isNotEmpty) {
      tagNames[phone] = said;
    }
    // A customer from before this POS is in the list whatever they carry: among the tagged while they
    // carry a tag, and among the customers from before while they carry none.
    if (old != null && others != null && ordered.every((row) => row['phone'] != phone)) {
      final lean = old.where((row) => row['phone'] == phone).firstOrNull;
      final whole = others.where((row) => row['phone'] == phone && row.containsKey('orders_before')).firstOrNull;
      if (lean != null && tags.isNotEmpty) {
        old.remove(lean);
        beforeNames[phone] = lean['name'] as String? ?? '';
        others.add(wholeBefore({...lean, 'note': note}, tags: tags));
      } else if (whole != null && tags.isEmpty) {
        old.insert(
          0,
          beforeRow(
            phone,
            beforeNames.remove(phone) ?? '',
            orders: whole['orders_before'] as int? ?? 0,
            ordersEver: whole['orders_ever'] as int? ?? 0,
            last: whole['last_before'] as String?,
            sinceMs: whole['since_ms'] as int?,
            sinceKnown: whole['since_known'] != false,
            note: note,
          ),
        );
      }
    }
    // what was typed, each thing that is not as it was typed before, with who typed it and when
    final typed = guestTyped[phone] ?? <String, Map<String, dynamic>>{};
    for (final MapEntry(key: what, value: words) in details.entries) {
      if (typed[what]?['said'] == words) continue;
      typed[what] = {'said': words, 'by': guestKeeper, 'at_ms': clockNow};
    }
    if (typed.isNotEmpty) guestTyped[phone] = typed;
    final stands = typed.values.any((one) => (one['said'] as String).isNotEmpty);
    final typedName = typed['name']?['said'] as String?;
    if (others != null && ordered.every((row) => row['phone'] != phone)) {
      // a number is among these for a tag it carries, or for what was typed about it
      others.removeWhere((row) => row['phone'] == phone && tags.isEmpty && !stands);
      final mine = others.where((row) => row['phone'] == phone).firstOrNull;
      final lean = old?.where((row) => row['phone'] == phone).firstOrNull;
      if (mine != null) {
        mine['name'] = typedName ?? tagNames[phone] ?? beforeNames[phone] ?? '';
      } else if (tags.isNotEmpty || (stands && lean == null)) {
        others.add(taggedRow(phone, typedName ?? tagNames[phone] ?? '', tags, note: note));
      }
      others.sort((a, b) {
        final one = a['name'] as String, other = b['name'] as String;
        if (one.isEmpty != other.isEmpty) return one.isEmpty ? 1 : -1;
        final named = one.toLowerCase().compareTo(other.toLowerCase());
        return named != 0 ? named : (a['phone'] as String).compareTo(b['phone'] as String);
      });
    }
    // the tags are the number's wherever it turns up: on its call, its reservations and its parties
    ringTags?[phone] = tags;
    for (final row in [...?bookings, ...?parties]) {
      if (row.containsKey('tags') && phoneDigits(row['phone'] as String?) == phone) row['tags'] = tags;
    }
    if (detail != null) {
      for (final name in ['note_by', 'note_ms', 'tags_by', 'tags_ms']) {
        detail[name] = answer[name];
      }
    }
    if (!_types || !sent.containsKey('details')) return json(answer);
    // What the list says of the guest now, and how they are reached: their row wherever it stands, with
    // the name that was typed, and said to be typed while something typed stands.
    final now = [...ordered, ...?others, ...?old].where((row) => row['phone'] == phone).firstOrNull;
    if (now == null) {
      guestDetails.remove(phone);
      return json({...answer, 'guest': null, 'email': '', 'address': '', 'typed': typed});
    }
    final closely = guestDetails.putIfAbsent(
      phone,
      () => {
        'guest': now,
        'note_by': answer['note_by'],
        'note_ms': answer['note_ms'],
        'tags_by': answer['tags_by'],
        'tags_ms': answer['tags_ms'],
        'latest': <Map<String, dynamic>>[],
      },
    );
    final whole = closely['guest'] as Map<String, dynamic>;
    for (final row in {now, whole}) {
      if (typedName != null && typedName.isEmpty && !identical(row, whole)) {
        row.remove('name'); // a lean row leaves out what says nothing
      } else if (typedName != null) {
        row['name'] = typedName;
      }
      if (stands) {
        row['typed'] = true;
      } else {
        row.remove('typed');
      }
    }
    closely['email'] = typed['email']?['said'] ?? closely['email'] ?? '';
    closely['address'] = typed['address']?['said'] ?? closely['address'] ?? '';
    closely['typed'] = typed;
    return json({...answer, 'guest': whole, 'email': closely['email'], 'address': closely['address'], 'typed': typed});
  }

  /// Notes for the shift (docs/shift-notes.md). [shiftNotes] are the notes that are up, the newest first,
  /// each as the hub answers it plus `seen_by`: the ids of the staff who have seen it. Null is a hub older
  /// than the notes. `GET /notes` answers them for one person (each ask is in [notesAsks]) and
  /// `POST /notes/seen` marks them ([notesSeenPosts]; [refuseNotesSeen] answers with a status instead and
  /// marks nothing). A manager's calls ([notesAuth] is the token of the last) read the board with who has
  /// seen each of [notesStaff], put a note up ([notesWritten]), change one ([notesChanged]: new words show
  /// it to everybody again) and take one down ([notesDown]), which moves it to [notesEarlier].
  /// [refuseNotes] answers every manager's call with a status and [refuseNote] one write with a reason.
  List<Map<String, dynamic>>? shiftNotes = [];
  List<Map<String, dynamic>> notesEarlier = [];
  Map<String, String> notesStaff = {'s1': 'Amy', 's2': 'Ben', 's3': 'Mike', 's4': 'Holly'};
  final notesAsks = <String>[];
  final notesSeenPosts = <(String, List<String>)>[];
  final notesWritten = <Map<String, dynamic>>[];
  final notesChanged = <(String, Map<String, dynamic>)>[];
  final notesDown = <String>[];
  String? notesAuth;
  int? refuseNotes;
  int? refuseNotesSeen;
  (int, String, String)? refuseNote;

  // Twilio's way in, as the last paragraph but one of the words over [hubKeys] says.
  bool? textsWayOn = false;
  int textsWayMade = 0;
  bool? textsWayDoor = true;
  int? textsWayCalledMs;
  Map<String, dynamic> textsWayTried = {
    'door': {'ok': true, 'reason': null, 'code': 200},
    'outside': null,
  };
  int textsWayTries = 0;

  /// The hub's word for Twilio, as the address it made last carries it.
  String get textsWayWord => 'w${textsWayMade}XuW3q0c9fHk2mLr8sTz5vYb1nGd4jPa7eQo6iUx';

  /// Twilio's way in as the hub says it beside its keys.
  Map<String, dynamic>? get textsWaySaid {
    final on = textsWayOn;
    if (on == null) return null;
    final address = wayIn?['address'] as String? ?? '';
    return {
      'on': on,
      'address': address,
      'url': on && address.isNotEmpty ? 'https://$address/twilio/$textsWayWord/text' : null,
      'door': textsWayDoor,
      'called_ms': textsWayCalledMs,
    };
  }

  /// The hub's keys (docs/hub-keys.md). [hubKeys] is how each stands, by name, as `GET /hub/keys` says it;
  /// null is a hub older than keys typed in the app. Only Mike's token reads or changes them
  /// ([hubKeysAuth] keeps the last one sent). `PUT /hub/keys/<name>` puts the typed key in force as one typed
  /// in the app by Mike at [keysAtMs], keeping its last four characters (and for Apple's its ids) and never
  /// the key: what was typed is in [keysTyped]. [refuseHubKey] answers 422 with these words instead.
  /// `DELETE` removes it ([keysRemoved]). [hubKeysKept] false is a hub with nowhere to keep one.
  ///
  /// The restaurant's accounts with GloriaFood ("Several accounts", docs/online-orders.md): the first one
  /// is always there, called [firstAccountName] and for testing when [firstAccountTest], with the key
  /// `online`. [onlineAccounts] are the further ones (`{id, name, test}`), each with the key `online:<id>`
  /// kept in [accountKeys]; null is a hub from before there could be several, which lists none and knows
  /// none of the calls. `POST /hub/online/accounts` adds one ([accountsAdded] keeps what was typed, the key
  /// too), `PUT` names it or says it is for testing ([accountsChanged]) and `DELETE` removes it with its key
  /// ([accountsRemoved]). [refuseAccount] answers 422 with these words instead.
  ///
  /// The way in for GloriaFood's pushes (docs/online-orders.md, "Push"): the keys `online_push` and
  /// `online_tunnel`, and beside the keys [wayIn], which is the address GloriaFood sends to, whether the push
  /// door could be told its key, and how the tunnel stands ([tunnelStands]). Null is a hub from before these
  /// were typed in the app: it lists neither key, says nothing of the way in and knows none of its calls.
  /// A typed token starts the tunnel (`starting`, with [tunnelShown] as the start of its id), and every look
  /// at the keys after that takes the next of [tunnelNext] as how it stands ([hubKeysAsks] counts the looks).
  /// `PUT /hub/online/push/address` remembers the address ([addressesTyped]; [refuseAddress] answers 422
  /// with these words instead), and `POST /hub/online/push/try` answers [wayTried] ([wayTries] counts them),
  /// or 409 while the hub has no key for pushes.
  ///
  /// The texts to customers (docs/texts.md): the key `texts` is the restaurant's Twilio account, and beside
  /// the keys [texts] says how the texts are doing. Null is a hub from before texts really went out: it
  /// lists no such key, says nothing of the texts and does not know the try. A typed account turns the
  /// texts on (`provider` becomes `twilio`, sent from what was typed) and a removed one turns them off.
  /// `POST /hub/texts/try` answers [textTried] ([textTries] keeps the numbers typed), or 409 without an
  /// account.
  ///
  /// Twilio's way in (docs/text-inbox.md, "Instant delivery and pictures"): [textsWayOn] says whether a
  /// manager turned it on, [textsWayWord] is the hub's word in the address it made (a new one each time it is
  /// made: [textsWayMade] counts them), [textsWayDoor] whether the door could be told and [textsWayCalledMs]
  /// when Twilio last called. Null [textsWayOn] is a hub from before it: it says nothing of it and knows
  /// none of its calls. `POST /hub/texts/way` turns it on (`again` makes a new word; 409 without a Twilio
  /// account), `DELETE` turns it off, and `POST /hub/texts/way/try` answers [textsWayTried]
  /// ([textsWayTries] counts them), or 409 while it is off.
  ///
  /// Shipday (docs/shipday.md): the key `shipday`, and beside the keys how the hub's asking goes, worked out
  /// from [shipday] ([shipdayAbout]). `POST /hub/shipday/try` answers [shipdayTried] ([shipdayTries] counts
  /// them), or 409 without the key. A hub from before Shipday ([shipday] null) lists no such key.
  Map<String, Map<String, dynamic>>? hubKeys = {
    for (final name in [
      'maps',
      'maps_google',
      'maps_mapbox',
      'maps_azure',
      'online',
      'online_push',
      'online_tunnel',
      'push_apple',
      'texts',
      'shipday',
    ])
      name: noKey(name),
  };

  /// Shipday's deliveries and drivers as the hub answers `GET /shipday` (docs/shipday.md): null is a hub
  /// older than reading Shipday (404). [shipdayAsks] counts the reads and [shipdayLooks] the ones that said
  /// a screen is looking. `POST /shipday/ask` answers [shipdayAsked] with the picture ([shipdayAskCount]
  /// counts them; [shipdayOnAsk] runs first, to change the picture as Shipday's answer would), or 409 while
  /// the picture says the hub has no key. [shipdayDown] makes every one of these calls fail.
  ///
  /// A delivery is given to a driver (`POST /shipday/orders/{id}/driver`) and taken back (`.../driver/back`)
  /// in the picture itself, as Shipday's own list would read after it, and answered with the picture; each
  /// is written down in [shipdayChanges] ("give 7001 501 s1"). [shipdayOnChange] runs first: what somebody
  /// else did in Shipday meanwhile. [shipdayChangeSays] is answered instead, with nothing done: what the
  /// hub or Shipday would not do. [shipdayChangeStatus] makes the call fail with that status, and while
  /// [shipdayChangeHeld] is not done no answer comes. A hub whose picture lists no `can` only reads: 405.
  ///
  /// A delivery is marked as it goes (`POST /shipday/orders/{id}/status`) the same way, on a hub whose `can`
  /// lists `status` ("mark 7001 PICKED_UP s1 was STARTED"): it stands where the mark says, with the time
  /// of it ([shipdayAnsweredMs]), and one that was ended is the first of the finished ones from then on.
  Map<String, dynamic>? shipday = shipdayStands(on: false);
  final shipdayChanges = <String>[];
  void Function()? shipdayOnChange;
  Map<String, dynamic>? shipdayChangeSays;
  int? shipdayChangeStatus;
  Completer<void>? shipdayChangeHeld;
  int shipdayAsks = 0;
  int shipdayLooks = 0;
  int shipdayAskCount = 0;
  bool shipdayDown = false;
  void Function()? shipdayOnAsk;
  Map<String, dynamic> shipdayAsked = {'asked': true, 'answered': true, 'soon': false, 'reason': null, 'said': ''};
  Map<String, dynamic> shipdayTried = {
    'ok': true,
    'reason': null,
    'said': '',
    'orders': 0,
    'drivers': 0,
    'on_shift': 0,
  };
  int shipdayTries = 0;

  /// The picture `GET /shipday` gives. [unsent] are the POS's own deliveries that are not in Shipday
  /// ([shipdayUnsent]) and [pickup] what Shipday would be told of the restaurant with one: a hub that sends
  /// them says both, and lists `send` in [can].
  static Map<String, dynamic> shipdayStands({
    bool on = true,
    bool read = true,
    Map<String, dynamic>? trouble,
    String eta = 'off',
    List<String>? can = const ['driver', 'status', 'ready'],
    bool? moves = true,
    bool? tells = true,
    bool? readyMarks = true,
    List<Map<String, dynamic>> orders = const [],
    List<Map<String, dynamic>> done = const [],
    List<Map<String, dynamic>> drivers = const [],
    List<Map<String, dynamic>>? unsent,
    Map<String, String>? pickup,
  }) => {
    'on': on,
    'read': on && read,
    'trouble': trouble,
    'eta': eta,
    'can': ?can, // null: a hub that only reads Shipday says nothing of what it changes
    'moves_checks': ?moves, // null: a hub from before Shipday moved a check says nothing of it
    'tells_ready': ?tells, // null: a hub from before a check marked Ready told Shipday
    'ready_marks': ?readyMarks, // null: a hub from before Ready for pickup marked the check Ready too
    'orders': orders,
    'done': done,
    'drivers': drivers,
    'unsent': ?unsent, // null: a hub from before the POS's own deliveries were sent to Shipday
    'pickup': ?pickup,
  };

  /// What a hub that sends the POS's own deliveries to Shipday changes there.
  static const shipdayCanSend = ['driver', 'status', 'ready', 'send'];

  /// Where the drivers pick up, as the hub says it beside the deliveries it would send.
  static const shipdayPickupUsual = {'name': 'China Sky', 'address': '12 Main Street, Winchester, MA 01890'};

  /// A delivery taken at the POS that is not in Shipday, as the hub lists it. [why] is what it lacks
  /// (`no_phone`, `no_pickup`); null for one that can be sent as it stands.
  static Map<String, dynamic> shipdayUnsent(
    String orderId,
    int? orderNo, {
    String name = 'Raj Patel',
    String address = '4 Oak Road, Winchester, MA 01890',
    String phone = '781 555 0102',
    int? promisedMs,
    String total = '42.75',
    String? due,
    int items = 3,
    String? why,
  }) => {
    'order_id': orderId,
    'order_no': orderNo,
    'name': name,
    'address': address,
    'phone': phone,
    'promised_ms': promisedMs,
    'total': total,
    'due': due ?? total,
    'items': items,
    'why': why,
  };

  /// What the hub lets a delivery be marked as from where it stands (`steps_of` in the hub's board.py): only
  /// forward, a driver's steps on the way only with a driver, and one nobody has only ended (delivered by
  /// somebody of the restaurant's own, or not delivered).
  static List<String> shipdayStepsOf(String state, {required bool driver}) {
    const ends = ['ALREADY_DELIVERED', 'FAILED_DELIVERY', 'INCOMPLETE'];
    if (state == 'NOT_ASSIGNED') return driver ? const [] : ends;
    if (!driver) return const [];
    return switch (state) {
      'NOT_ACCEPTED' || 'NOT_STARTED_YET' => ['STARTED', 'PICKED_UP', ...ends],
      'STARTED' => ['PICKED_UP', ...ends],
      'PICKED_UP' => ['READY_TO_DELIVER', ...ends],
      'READY_TO_DELIVER' => ends,
      _ => const [],
    };
  }

  /// One of Shipday's deliveries as the hub tells a screen. [check] is the check it is on the POS
  /// ([shipdayCheck]). [steps] is what it can be marked as: what the hub would say from where it stands,
  /// unless given (none for one that ended).
  static Map<String, dynamic> shipdayOrder(
    int id,
    String number, {
    String state = 'NOT_ASSIGNED',
    String name = 'Linda Chen',
    String address = '12 Elm St, Winchester, MA 01890',
    String phone = '+17815550101',
    Map<String, dynamic>? driver,
    int? placedMs,
    int? dueMs,
    int? assignedMs,
    int? startedMs,
    int? pickedUpMs,
    int? arrivedMs,
    int? deliveredMs,
    int? endedMs,
    int? etaMs,
    String etaSaid = '',
    String? total = '42.75',
    String payment = 'CREDIT_CARD',
    String note = '',
    Map<String, dynamic>? check,
    List<String>? steps,
    int? readyMs,
    bool? canReady,
  }) => {
    'id': id,
    'number': number,
    'state': state,
    'name': name,
    'address': address,
    'phone': phone,
    'driver': driver == null ? null : {'id': driver['id'], 'name': driver['name'], 'phone': driver['phone']},
    'placed_ms': placedMs,
    'due_ms': dueMs,
    'assigned_ms': assignedMs,
    'started_ms': startedMs,
    'picked_up_ms': pickedUpMs,
    'arrived_ms': arrivedMs,
    'delivered_ms': deliveredMs,
    'ended_ms': ?endedMs,
    'eta_ms': etaMs,
    'eta_said': etaSaid,
    'total': total,
    'fee': '4.00',
    'tip': '5.00',
    'payment': payment,
    'items': 3,
    'note': note,
    'tracking': '',
    'scheduled': false,
    'pos': check,
    'steps': steps ?? (endedMs != null ? const <String>[] : shipdayStepsOf(state, driver: driver != null)),
    'ready_ms': readyMs,
    'can_ready': canReady ?? (endedMs == null && readyMs == null && shipdayWaits(state)),
  };

  /// Where a delivery stands before it is picked up (`WAITING` in the hub's board.py): it can be said to be
  /// ready for pickup.
  static bool shipdayWaits(String state) =>
      const ['NOT_ASSIGNED', 'NOT_ACCEPTED', 'NOT_STARTED_YET', 'STARTED'].contains(state);

  /// A driver of the Shipday account as the hub tells a screen.
  static Map<String, dynamic> shipdayDriver(
    int id,
    String name, {
    bool onShift = true,
    bool active = true,
    int orders = 0,
  }) => {
    'id': id,
    'name': name,
    'phone': '+1781555${(id % 10000).toString().padLeft(4, '0')}',
    'on_shift': onShift,
    'active': active,
    'orders': orders,
  };

  /// The check on the POS a delivery is, as the hub says it beside the delivery.
  static Map<String, dynamic> shipdayCheck(
    String orderId,
    int? orderNo, {
    String status = 'open',
    String stage = 'new',
    String by = 'number',
  }) => {'order_id': orderId, 'order_no': orderNo, 'status': status, 'stage': stage, 'by': by};

  /// How the asking of Shipday goes, as the hub says it beside its keys: worked out from [shipday], with
  /// the last answer at [answeredMs].
  Map<String, dynamic>? shipdayAbout({int? answeredMs}) {
    final picture = shipday;
    if (picture == null) return null;
    final drivers = (picture['drivers'] as List).cast<Map<String, dynamic>>();
    final on = picture['on'] == true;
    return {
      'on': on,
      'running': on,
      'asked_ms': on ? answeredMs ?? shipdayAnsweredMs : null,
      'answered_ms': on && picture['read'] == true ? answeredMs ?? shipdayAnsweredMs : null,
      'trouble': picture['trouble'],
      'eta': picture['eta'],
      'orders': (picture['orders'] as List).length,
      'drivers': drivers.length,
      'on_shift': drivers.where((driver) => driver['on_shift'] == true).length,
    };
  }

  /// When Shipday last answered the hub, for the page of the keys.
  int shipdayAnsweredMs = DateTime(2026, 11, 16, 18, 30).millisecondsSinceEpoch;

  Future<http.Response> _shipday(http.Request request) async {
    final picture = shipday;
    if (picture == null) return json({'detail': 'Not Found'}, 404);
    if (shipdayDown) throw noWay;
    if (request.url.path == '/shipday' && request.method == 'GET') {
      shipdayAsks += 1;
      if (request.url.queryParameters['looking'] == 'true') shipdayLooks += 1;
      return json(picture);
    }
    if (request.url.path == '/shipday/ask' && request.method == 'POST') {
      if (picture['on'] != true) {
        return json({
          'detail': {'error': 'no_key', 'message': 'this hub has no key for Shipday yet'},
        }, 409);
      }
      shipdayAskCount += 1;
      shipdayOnAsk?.call();
      return json({...shipdayAsked, 'shipday': shipday});
    }
    if (request.url.path == '/shipday/send' &&
        request.method == 'POST' &&
        (picture['can'] as List?)?.contains('send') == true) {
      return _shipdaySend(request);
    }
    final change = RegExp(r'^/shipday/orders/(\d+)/(driver|driver/back|status|ready)$').firstMatch(request.url.path);
    final marks = change?.group(2) == 'status';
    final readies = change?.group(2) == 'ready';
    if (change != null &&
        request.method == 'POST' &&
        picture['can'] is List &&
        (!marks || (picture['can'] as List).contains('status')) &&
        (!readies || (picture['can'] as List).contains('ready'))) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final staff = body['staff_id'];
      final orderId = int.parse(change.group(1)!);
      final driverId = body['driver_id'];
      final status = body['status'];
      final was = body['was'];
      final back = change.group(2) == 'driver/back';
      const statuses = [
        'STARTED',
        'PICKED_UP',
        'READY_TO_DELIVER',
        'ALREADY_DELIVERED',
        'FAILED_DELIVERY',
        'INCOMPLETE',
      ];
      if (staff is! String ||
          (readies
              ? false
              : marks
              ? !statuses.contains(status) || was is! String
              : driverId is! int)) {
        return json({'detail': 'Unprocessable'}, 422);
      }
      if (!(roster ?? const <Map<String, dynamic>>[]).any((person) => person['staff_id'] == staff)) {
        return json({
          'detail': {'error': 'unknown_staff', 'message': 'Nobody here has this id.'},
        }, 404);
      }
      if (picture['on'] != true) {
        return json({
          'detail': {'error': 'no_key', 'message': 'this hub has no key for Shipday yet'},
        }, 409);
      }
      shipdayChanges.add(
        readies
            ? 'ready $orderId $staff'
            : marks
            ? 'mark $orderId $status $staff was $was'
            : '${back ? 'back' : 'give'} $orderId $driverId $staff',
      );
      if (shipdayChangeHeld != null) await shipdayChangeHeld!.future;
      if (shipdayChangeStatus != null) return json({'detail': 'Something went wrong'}, shipdayChangeStatus!);
      shipdayOnChange?.call();
      final said = shipdayChangeSays;
      if (said != null) {
        return json({
          'done': false,
          'sent': false,
          'shown': false,
          'said': '',
          'told': '',
          ...said,
          'shipday': shipday,
        });
      }
      final now = shipday!;
      final drivers = [
        for (final each in now['drivers'] as List) Map<String, dynamic>.of(each as Map<String, dynamic>),
      ];
      final orders = [for (final each in now['orders'] as List) Map<String, dynamic>.of(each as Map<String, dynamic>)];
      final done = [for (final each in now['done'] as List) each as Map<String, dynamic>];
      final order = orders.firstWhere((each) => each['id'] == orderId);
      var markedReady = false;
      if (readies) {
        // Shipday's list reads as before: the hub says that it told, and when
        order['ready_ms'] = shipdayAnsweredMs;
        // and a hub that does so marks its check Ready with it, where that check is still cooking
        final check = order['pos'];
        if (now['ready_marks'] == true && check is Map && check['status'] == 'open' && check['stage'] == 'new') {
          order['pos'] = {...check, 'stage': 'ready'};
          markedReady = true;
        }
      } else if (marks) {
        order['state'] = status;
        final at = switch (status) {
          'STARTED' => 'started_ms',
          'PICKED_UP' => 'picked_up_ms',
          'READY_TO_DELIVER' => 'arrived_ms',
          'ALREADY_DELIVERED' => 'delivered_ms',
          _ => null,
        };
        if (at != null) order[at] = shipdayAnsweredMs;
        if (const ['ALREADY_DELIVERED', 'FAILED_DELIVERY', 'INCOMPLETE'].contains(status)) {
          // it ended: off the active ones, the first of the finished, and its driver has one less out
          orders.remove(order);
          order['ended_ms'] = shipdayAnsweredMs;
          done.insert(0, order);
          final has = (order['driver'] as Map?)?['id'];
          for (final driver in drivers) {
            if (driver['id'] == has) driver['orders'] = (driver['orders'] as int) - 1;
          }
        }
      } else {
        final driver = drivers.firstWhere((each) => each['id'] == driverId);
        order['driver'] = back ? null : {'id': driver['id'], 'name': driver['name'], 'phone': driver['phone']};
        order['state'] = back ? 'NOT_ASSIGNED' : 'NOT_ACCEPTED';
        driver['orders'] = (driver['orders'] as int) + (back ? -1 : 1);
      }
      order['steps'] = order['ended_ms'] != null
          ? const <String>[]
          : shipdayStepsOf(order['state'] as String, driver: order['driver'] != null);
      order['can_ready'] =
          order['ended_ms'] == null && order['ready_ms'] == null && shipdayWaits(order['state'] as String);
      shipday = {...now, 'orders': orders, 'done': done, 'drivers': drivers};
      return json({
        'done': true,
        'sent': true,
        'shown': !readies, // nothing Shipday lists says that a delivery was said ready
        'reason': null,
        'said': '',
        'told': '',
        if (readies && now['ready_marks'] == true) 'check': markedReady ? 'ready' : null,
        'shipday': shipday,
      });
    }
    return json({'detail': 'Method Not Allowed'}, 405);
  }

  /// A check taken at the POS is sent to Shipday (`POST /shipday/send`), on a hub whose `can` lists `send`:
  /// written down in [shipdayChanges] ("send o-14 s1"), held, failed or refused as any change is
  /// ([shipdayChangeHeld], [shipdayChangeStatus], [shipdayChangeSays]). Otherwise the check leaves the ones
  /// that are not in Shipday and is a delivery there that nobody has, known by the check's number and four
  /// letters, on its check `by: sent`.
  Future<http.Response> _shipdaySend(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final staff = body['staff_id'];
    final orderId = body['order_id'];
    if (staff is! String || orderId is! String) return json({'detail': 'Unprocessable'}, 422);
    if (!(roster ?? const <Map<String, dynamic>>[]).any((person) => person['staff_id'] == staff)) {
      return json({
        'detail': {'error': 'unknown_staff', 'message': 'Nobody here has this id.'},
      }, 404);
    }
    if (shipday!['on'] != true) {
      return json({
        'detail': {'error': 'no_key', 'message': 'this hub has no key for Shipday yet'},
      }, 409);
    }
    shipdayChanges.add('send $orderId $staff');
    if (shipdayChangeHeld != null) await shipdayChangeHeld!.future;
    if (shipdayChangeStatus != null) return json({'detail': 'Something went wrong'}, shipdayChangeStatus!);
    shipdayOnChange?.call();
    final now = shipday!;
    final unsent = [for (final each in now['unsent'] as List? ?? const []) each as Map<String, dynamic>];
    final row = unsent.where((each) => each['order_id'] == orderId).firstOrNull;
    final number = '${row?['order_no'] ?? 'POS'}-K7QD';
    final said = shipdayChangeSays;
    if (said != null) {
      return json({
        'done': false,
        'sent': false,
        'shown': false,
        'said': '',
        'told': '',
        'id': null,
        'number': number,
        ...said,
        'shipday': shipday,
      });
    }
    if (row == null) {
      return json({
        'detail': {'error': 'unknown_order', 'message': 'There is no such check.'},
      }, 404);
    }
    final id = 7100 + shipdayChanges.where((change) => change.startsWith('send ')).length;
    final made = shipdayOrder(
      id,
      number,
      name: row['name'] as String,
      address: row['address'] as String,
      phone: row['phone'] as String,
      placedMs: shipdayAnsweredMs,
      total: row['total'] as String,
      payment: (double.tryParse(row['due'] as String) ?? 0) > 0 ? 'CASH' : 'CREDIT_CARD',
      check: shipdayCheck(orderId, row['order_no'] as int?, by: 'sent'),
    );
    shipday = {
      ...now,
      'unsent': [...unsent]..remove(row),
      'orders': [...now['orders'] as List, made],
    };
    return json({
      'done': true,
      'sent': true,
      'shown': true,
      'reason': null,
      'said': '',
      'told': '',
      'id': id,
      'number': number,
      'shipday': shipday,
    });
  }

  Map<String, dynamic>? texts = textsStand();
  Map<String, dynamic> textTried = {'ok': true, 'state': 'delivered', 'code': null, 'said': ''};
  final textTries = <String>[];

  /// How the texts are doing, as the hub says it: off without a [sender], and with one the last day's
  /// count and the last text that did not go.
  static Map<String, dynamic> textsStand({
    String sender = '',
    int texts = 0,
    int failed = 0,
    Map<String, dynamic>? lastFailed,
  }) => sender.isEmpty
      ? {'provider': 'log', 'sender': '', 'day': null, 'last_failed': null}
      : {
          'provider': 'twilio',
          'sender': sender,
          'day': {'texts': texts, 'delivered': texts - failed, 'failed': failed},
          'last_failed': lastFailed,
        };
  Map<String, dynamic>? wayIn = {'address': '', 'door': true, 'tunnel_told': true, 'tunnel': tunnelStands('off')};
  final tunnelNext = <Map<String, dynamic>>[];
  String tunnelShown = '6ff42ae2';
  int hubKeysAsks = 0;
  final addressesTyped = <String>[];
  String? refuseAddress;
  Map<String, dynamic> wayTried = {
    'door': {'ok': true, 'reason': null, 'code': 401},
    'outside': null,
  };
  int wayTries = 0;

  /// How the tunnel stands, as the hub's tunnel program says it.
  static Map<String, dynamic> tunnelStands(
    String state, {
    bool there = true,
    int? sinceMs,
    String? reason,
    String said = '',
  }) => {'there': there, 'state': state, 'since_ms': sinceMs, 'reason': reason, 'said': said, 'version': '2026.10.0'};

  /// The two keys of the way in, which a hub from before them does not list.
  static const wayInKeys = {'online_push', 'online_tunnel'};
  List<Map<String, dynamic>>? onlineAccounts = [];
  String firstAccountName = '';
  bool firstAccountTest = false;
  final accountKeys = <String, Map<String, dynamic>>{};
  final accountsAdded = <Map<String, dynamic>>[];
  final accountsChanged = <(String, Map<String, dynamic>)>[];
  final accountsRemoved = <String>[];
  String? refuseAccount;
  int _accountIds = 0;
  bool hubKeysKept = true;
  String? hubKeysAuth;
  String? refuseHubKey;
  int keysAtMs = 1795000000000;
  final keysTyped = <(String, Map<String, dynamic>)>[];
  final keysRemoved = <String>[];

  /// A key nobody set, and one put on the hub in its terminal.
  static Map<String, dynamic> noKey(String name) => {
    'name': name,
    'set': false,
    'source': null,
    'ending': '',
    'shown': <String, dynamic>{},
    'by': '',
    'at_ms': null,
    'removed': false,
    'unreadable': false,
  };
  static Map<String, dynamic> hubKey(String name, {String ending = ''}) => {
    ...noKey(name),
    'set': true,
    'source': 'hub',
    'ending': ending,
  };

  /// The staff a manager changes in the app (docs/staff.md). [staffKept] is everybody on the list as
  /// `GET /hub/staff` says them; null is a hub older than the staff kept in the app. [staffSource] says
  /// whose list signs in (`hub`, `demo`, `app`) and [staffRoles] the roles the manager asking can give. Only
  /// Mike's token reads or changes it ([staffAuth] keeps the last one sent). `POST /hub/staff` adds
  /// somebody ([staffAdded] keeps what was typed, the PIN too, which no answer has), `PUT` changes a name, a
  /// role or a PIN ([staffChanged]) and `DELETE` takes somebody off ([staffRemoved]); each makes the list
  /// the app's, with a PIN set by Mike at [staffAtMs]. [refuseStaff] answers with this status, error and
  /// words instead.
  List<Map<String, dynamic>>? staffKept = [
    onStaff('s1', 'Amy', 'server'),
    onStaff('s2', 'Ben', 'bartender'),
    onStaff('s3', 'Mike', 'manager', you: true),
    onStaff('s4', 'Holly', 'host'),
  ];
  String staffSource = 'hub';

  /// What this hub says of a PIN from the guide typed at the sign-in pad, where it takes none of those and
  /// somebody is still left with only that (401 `demo_pin`; docs/staff.md, "The demo PINs"). Null: a PIN
  /// nobody has is a wrong PIN, whichever it is.
  String? guidePinsOff;

  /// Whether this hub takes the PINs from the guide (`demo` in what `GET /hub/staff` answers): false on a
  /// hub as it is installed, where somebody with only that PIN cannot sign in. Null is a hub from before it
  /// said so, which took them.
  bool? staffDemo;
  List<String> staffRoles = ['server', 'bartender', 'host', 'cashier', 'kitchen', 'driver', 'manager', 'owner'];
  final staffAdded = <Map<String, dynamic>>[];
  final staffChanged = <(String, Map<String, dynamic>)>[];
  final staffRemoved = <String>[];
  (int, String, String)? refuseStaff;
  String? staffAuth;
  int staffAsks = 0;
  static const staffAtMs = 1795000000000;

  /// One person as `GET /hub/staff` lists them: where their PIN is [from], and what the manager asking may
  /// do to them ([you]: not their own role, not take themselves off; [ownerOnly]: nothing at all;
  /// [firstOwner]: nobody is an owner yet, so [you] may make themselves one).
  static Map<String, dynamic> onStaff(
    String id,
    String name,
    String role, {
    bool you = false,
    bool ownerOnly = false,
    bool firstOwner = false,
    String from = 'hub',
    String by = '',
    int? atMs,
  }) => {
    'staff_id': id,
    'name': name,
    'role': role,
    'you': you,
    'pin': {'from': from, 'by': by, 'at_ms': atMs},
    'can': {
      'change': !ownerOnly,
      'role': !ownerOnly && (!you || firstOwner),
      'remove': !ownerOnly && !you,
      'why': ownerOnly
          ? 'owner_only'
          : you
          ? 'yourself'
          : null,
    },
  };

  /// Makes its staff the demo staff, whose PINs are in the guide.
  void demoStaff() {
    staffSource = 'demo';
    staffKept = [
      for (final person in staffKept!)
        {
          ...person,
          'pin': {'from': 'demo', 'by': '', 'at_ms': null},
        },
    ];
  }

  /// What `GET /hub/staff` answers, and every call that changes the staff after it.
  Map<String, dynamic> staffSaid() => {
    'staff': staffKept,
    'source': staffSource,
    'roles': staffRoles,
    'demo_pins': staffKept!.where((person) => (person['pin'] as Map)['from'] == 'demo').length,
    'demo': ?staffDemo,
  };

  http.Response _staff(http.Request request) {
    if (staffKept == null) return json({'detail': 'Not Found'}, 404);
    staffAuth = request.headers['authorization'];
    if (staffAuth != 'Bearer tok-admin') {
      return json({
        'detail': {'error': 'not_allowed', 'power': 'settings'},
      }, staffAuth == null ? 401 : 403);
    }
    final id = request.url.pathSegments.length > 2 ? request.url.pathSegments[2] : null;
    if (request.method == 'GET') {
      staffAsks++;
      return json(staffSaid());
    }
    final typed = request.method == 'DELETE'
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;
    if (request.method == 'POST') staffAdded.add(typed);
    if (request.method == 'PUT') staffChanged.add((id!, typed));
    if (request.method == 'DELETE') staffRemoved.add(id!);
    final refused = refuseStaff;
    if (refused != null) {
      return json({
        'detail': {'error': refused.$2, 'message': refused.$3},
      }, refused.$1);
    }
    const byMike = {'from': 'app', 'by': 'Mike', 'at_ms': staffAtMs};
    final kept = staffKept!;
    if (request.method == 'POST') {
      final made = 's${kept.length + staffRemoved.length + 1}';
      kept.add({...onStaff(made, typed['name'] as String, typed['role'] as String), 'pin': byMike});
      staffSource = 'app';
      return json({...staffSaid(), 'added': made});
    }
    final at = kept.indexWhere((person) => person['staff_id'] == id);
    if (at < 0) {
      return json({
        'detail': {'error': 'unknown_staff', 'message': 'Nobody on the staff has this id.'},
      }, 404);
    }
    if (request.method == 'DELETE') {
      kept.removeAt(at);
    } else {
      kept[at] = {
        ...kept[at],
        if (typed['name'] != null) 'name': typed['name'],
        if (typed['role'] != null) 'role': typed['role'],
        if (typed['pin'] != null) 'pin': byMike,
      };
    }
    staffSource = 'app';
    return json(staffSaid());
  }

  Future<http.Response> _keys(http.Request request) async {
    if (hubKeys == null) return json({'detail': 'Not Found'}, 404);
    hubKeysAuth = request.headers['authorization'];
    if (hubKeysAuth != 'Bearer tok-admin') {
      return json({
        'detail': {'error': 'not_allowed', 'power': 'settings'},
      }, hubKeysAuth == null ? 401 : 403);
    }
    if (request.url.path.startsWith('/hub/online/accounts')) return _accounts(request);
    if (request.url.path.startsWith('/hub/online/push/')) return _wayIn(request);
    if (request.url.path.startsWith('/hub/texts/way')) {
      if (textsWayOn == null) return json({'detail': 'Not Found'}, 404);
      if (request.url.path.endsWith('/try')) {
        textsWayTries += 1;
        if (textsWayOn != true) {
          return json({
            'detail': {'error': 'off', 'message': "Twilio's way in is not turned on yet"},
          }, 409);
        }
        final outside = textsWayTried['outside'] as Map<String, dynamic>?;
        final address = wayIn?['address'] as String? ?? '';
        return json({
          ...hubKeysSaid(),
          'way_tried': {
            'door': textsWayTried['door'],
            // from outside only where the door opened and the hub has a name to be called by
            'outside': address.isEmpty || (textsWayTried['door'] as Map)['ok'] != true
                ? null
                : {
                    'address': address,
                    ...(outside ?? const {'ok': true, 'reason': null, 'code': 200}),
                  },
          },
        });
      }
      if (request.method == 'DELETE') {
        textsWayOn = false;
        return json(hubKeysSaid());
      }
      if (hubKeys!['texts']!['set'] != true) {
        return json({
          'detail': {'error': 'no_service', 'message': 'this hub has no Twilio account yet'},
        }, 409);
      }
      final again = request.body.isNotEmpty && (jsonDecode(request.body) as Map)['again'] == true;
      if (again || textsWayOn != true) textsWayMade += 1;
      textsWayOn = true;
      return json(hubKeysSaid());
    }
    if (request.url.path == '/hub/texts/try') {
      if (texts == null) return json({'detail': 'Not Found'}, 404);
      textTries.add((jsonDecode(request.body) as Map<String, dynamic>)['to'] as String);
      if (hubKeys!['texts']!['set'] != true) {
        return json({
          'detail': {'error': 'no_service', 'message': 'this hub has no Twilio account yet'},
        }, 409);
      }
      return json({...hubKeysSaid(), 'tried': textTried});
    }
    if (request.url.path == '/hub/shipday/try') {
      if (shipday == null) return json({'detail': 'Not Found'}, 404);
      shipdayTries += 1;
      if (hubKeys!['shipday']!['set'] != true) {
        return json({
          'detail': {'error': 'no_key', 'message': 'this hub has no key for Shipday yet'},
        }, 409);
      }
      return json({...hubKeysSaid(), 'shipday_tried': shipdayTried});
    }
    final name = request.url.pathSegments.length > 2 ? request.url.pathSegments[2] : null;
    // an account's own key: `online:<id>`, of an account this hub has
    final further = name != null && name.startsWith('online:') ? name.substring(7) : null;
    final ofAccount = further != null && (onlineAccounts ?? const []).any((account) => account['id'] == further);
    final held = ofAccount ? accountKeys : hubKeys!;
    final older =
        (wayIn == null && wayInKeys.contains(name)) ||
        (texts == null && name == 'texts') ||
        (shipday == null && name == 'shipday');
    if (name != null && !ofAccount && (!hubKeys!.containsKey(name) || older)) {
      return json({
        'detail': {'error': 'unknown_key', 'message': 'this hub holds no key of that name'},
      }, 404);
    }
    if (request.method == 'PUT' && name != null) {
      final typed = jsonDecode(request.body) as Map<String, dynamic>;
      keysTyped.add((name, typed));
      if (refuseHubKey != null) {
        return json({
          'detail': {'error': 'bad_value', 'message': refuseHubKey},
        }, 422);
      }
      final key = typed['key'] as String;
      held[name] = {
        ...noKey(name),
        'set': true,
        'source': 'app',
        'ending': name == 'push_apple' || key.length < 16 ? '' : key.substring(key.length - 4),
        'shown': name == 'push_apple'
            ? {
                'key_id': typed['key_id'],
                'team_id': typed['team_id'],
                'bundle_id': '${typed['bundle_id'] ?? ''}'.isEmpty ? 'org.chinasky.posApp' : typed['bundle_id'],
              }
            : name == 'online_tunnel'
            ? {'tunnel': tunnelShown}
            : name == 'texts'
            ? {'account': typed['account'], 'sender': typed['sender'], 'key_sid': typed['key_sid'] ?? ''}
            : <String, dynamic>{},
        'by': 'Mike',
        'at_ms': keysAtMs,
      };
      if (name == 'texts') {
        held[name] = {...held[name]!, 'ending': ''};
        texts = textsStand(sender: typed['sender'] as String);
      }
      // the tunnel's program has not looked at the new token yet
      if (name == 'online_tunnel') wayIn = {...wayIn!, 'tunnel': tunnelStands('starting')};
      // the hub asks Shipday from now on, and has not heard from it yet
      if (name == 'shipday') shipday = {...shipday!, 'on': true, 'read': false};
    }
    if (request.method == 'DELETE' && name != null) {
      keysRemoved.add(name);
      held[name] = {...noKey(name), 'by': 'Mike', 'at_ms': keysAtMs, 'removed': true};
      if (name == 'online_tunnel') wayIn = {...wayIn!, 'tunnel': tunnelStands('off')};
      if (name == 'texts') texts = textsStand();
      if (name == 'shipday') shipday = shipdayStands(on: false);
    }
    if (request.method == 'GET') {
      hubKeysAsks += 1;
      if (wayIn != null && tunnelNext.isNotEmpty) wayIn = {...wayIn!, 'tunnel': tunnelNext.removeAt(0)};
    }
    return json(hubKeysSaid());
  }

  http.Response _wayIn(http.Request request) {
    if (wayIn == null) return json({'detail': 'Not Found'}, 404);
    final typed = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    if (request.url.path == '/hub/online/push/address' && request.method == 'PUT') {
      final address = typed['address'] as String;
      addressesTyped.add(address);
      if (refuseAddress != null) {
        return json({
          'detail': {'error': 'bad_value', 'message': refuseAddress},
        }, 422);
      }
      // as the hub cleans it: no https:// before it, no path after
      final name = address.trim().toLowerCase().replaceFirst(RegExp('^https?://'), '').split('/').first;
      wayIn = {...wayIn!, 'address': name};
      return json(hubKeysSaid());
    }
    if (request.url.path == '/hub/online/push/try' && request.method == 'POST') {
      wayTries += 1;
      if (hubKeys!['online_push']!['set'] != true) {
        return json({
          'detail': {'error': 'no_key', 'message': 'this hub has no key for pushes'},
        }, 409);
      }
      return json({...hubKeysSaid(), 'tried': wayTried});
    }
    return json({'detail': 'Method Not Allowed'}, 405);
  }

  /// What `GET /hub/keys` answers, and every call that changes a key or an account after it.
  Map<String, dynamic> hubKeysSaid() => {
    'keys': [
      for (final key in hubKeys!.values)
        if ((wayIn != null || !wayInKeys.contains(key['name'])) &&
            (texts != null || key['name'] != 'texts') &&
            (shipday != null || key['name'] != 'shipday'))
          key,
    ],
    'kept': hubKeysKept,
    'way_in': ?wayIn,
    'texts': ?texts,
    'texts_way': ?textsWaySaid,
    'shipday': ?shipdayAbout(),
    if (onlineAccounts != null)
      'online_accounts': [
        {'id': 'main', 'name': firstAccountName, 'test': firstAccountTest, 'key': hubKeys!['online']},
        for (final account in onlineAccounts!)
          {...account, 'key': accountKeys['online:${account['id']}'] ?? noKey('online:${account['id']}')},
      ],
  };

  http.Response _accounts(http.Request request) {
    final accounts = onlineAccounts;
    if (accounts == null) return json({'detail': 'Not Found'}, 404);
    final id = request.url.pathSegments.length > 3 ? request.url.pathSegments[3] : null;
    final typed = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    http.Response refused() => json({
      'detail': {'error': 'bad_value', 'message': refuseAccount},
    }, 422);
    if (request.method == 'POST' && id == null) {
      accountsAdded.add(typed);
      if (refuseAccount != null) return refused();
      final made = 'a${_accountIds += 1}';
      final key = typed['key'] as String;
      accounts.add({'id': made, 'name': typed['name'], 'test': typed['test'] == true});
      accountKeys['online:$made'] = {
        ...noKey('online:$made'),
        'set': true,
        'source': 'app',
        'ending': key.length < 16 ? '' : key.substring(key.length - 4),
        'by': 'Mike',
        'at_ms': keysAtMs,
      };
      return json({...hubKeysSaid(), 'added': made});
    }
    final at = accounts.indexWhere((account) => account['id'] == id);
    if (id != 'main' && at < 0) {
      return json({
        'detail': {'error': 'unknown_account', 'message': 'this hub has no such account'},
      }, 404);
    }
    if (request.method == 'PUT') {
      accountsChanged.add((id!, typed));
      if (refuseAccount != null) return refused();
      if (id == 'main') {
        if (typed['name'] != null) firstAccountName = typed['name'] as String;
        if (typed['test'] != null) firstAccountTest = typed['test'] == true;
      } else {
        accounts[at] = {
          ...accounts[at],
          if (typed['name'] != null) 'name': typed['name'],
          if (typed['test'] != null) 'test': typed['test'] == true,
        };
      }
      return json(hubKeysSaid());
    }
    if (request.method == 'DELETE') {
      if (id == 'main') {
        return json({
          'detail': {'error': 'first_account', 'message': 'the first account stays: remove its key instead'},
        }, 409);
      }
      accountsRemoved.add(id!);
      accounts.removeAt(at);
      accountKeys.remove('online:$id');
      return json(hubKeysSaid());
    }
    return json({'detail': 'Method Not Allowed'}, 405);
  }

  /// The push relay as the keys page tries it: [pushDevices] are the screens that registered for
  /// notifications (`GET /push/status`), [pushTests] the ones a test went to (`POST /push/test`), and
  /// [pushRefused] is what Apple said instead of taking it ("BadDeviceToken").
  List<String> pushDevices = [];
  final pushTests = <String>[];
  String? pushRefused;

  http.Response _push(http.Request request) {
    if (request.url.path == '/push/test') {
      final device = (jsonDecode(request.body) as Map)['device'] as String;
      pushTests.add(device);
      final ok = pushRefused == null;
      return json({
        'device': device,
        'kind': 'alert',
        'configured': true,
        'tokens': 1,
        'sent': ok ? 1 : 0,
        'results': [
          {'ok': ok, 'status': ok ? 200 : 400, 'reason': pushRefused},
        ],
      });
    }
    return json({
      'configured': hubKeys?['push_apple']?['set'] == true,
      'list': [
        for (final device in pushDevices)
          for (final kind in ['alert', 'voip'])
            {'device': device, 'platform': 'ios', 'kind': kind, 'extension': '', 'token': 'abcd1234…'},
      ],
    });
  }

  /// Who may do what (docs/roles.md). [powers] is the table `GET /settings/powers` answers, for each power
  /// the roles it is handed to; null is a hub older than the table, where only Mike's PIN opens or approves
  /// anything. `PUT` lays the powers it names over it ([powersAuth] keeps its token; only Mike's is taken;
  /// [refusePowers] answers 422 with these words instead). [people] are the staff the pretend hub knows by
  /// PIN: `POST /admin/session` gives each a token of their own (`tok-admin` for Mike, `tok-<id>` for the
  /// rest) when the table hands their role the `power` asked for, or with none asked anything a session is
  /// for, and says which powers they hold ([sessionsFor] keeps each `power` asked); `POST /approvals` takes
  /// their PIN by the same table.
  Map<String, List<String>>? powers = {for (final id in powersById.keys) id: Powers.standard.handedTo(id)};

  /// The roles it hands powers to. A hub older than drivers (docs/delivery.md) knows [firstRoles] and has
  /// no `deliver` in its table: see [olderThanDrivers].
  List<String> handed = handedRoles;

  /// Makes it a hub from before drivers: five roles, no `deliver` in the table, a staff list that says
  /// nothing of who delivers.
  void olderThanDrivers() {
    handed = firstRoles;
    powers = {...?powers}..remove('deliver');
    roster = [
      for (final row in roster ?? const <Map<String, dynamic>>[]) {...row}..remove('delivers'),
    ];
  }

  /// Makes its staff a restaurant's that delivers: Tom and Wei are drivers, Mike the manager can take one
  /// out too, and nobody else is offered.
  void withDrivers() {
    roster = [
      for (final row in roster ?? const <Map<String, dynamic>>[]) {...row, 'delivers': row['role'] == 'manager'},
      {
        'staff_id': 'd1',
        'name': 'Tom',
        'role': 'driver',
        'takes_tables': false,
        'assigns_tables': false,
        'delivers': true,
      },
      {
        'staff_id': 'd2',
        'name': 'Wei',
        'role': 'driver',
        'takes_tables': false,
        'assigns_tables': false,
        'delivers': true,
      },
    ];
  }

  String? powersAuth;
  String? refusePowers;
  final sessionsFor = <String?>[];
  static const people = {
    '9999': ('s3', 'Mike', 'manager'),
    '1111': ('s1', 'Amy', 'server'),
    '2222': ('s2', 'Ben', 'bartender'),
    '3333': ('s4', 'Holly', 'host'),
  };

  /// What a role holds by [powers], as the hub lists it with a session: every power for a manager, and the
  /// settings after them.
  List<String> heldBy(String role) => [
    for (final id in powersById.keys)
      if (Powers(powers ?? Powers.standard.roles).holds(role, id)) id,
    if (alwaysRoles.contains(role)) settingsPower,
  ];

  /// Contests for the staff (docs/contests.md). [contests] is the location's list as the hub keeps it; null
  /// is a hub older than contests. `GET /settings/contests` answers it, each with where it stands on
  /// [contestsToday], and what a form needs. `PUT /settings/contests` keeps the list sent ([contestsSaved]
  /// holds each body, [contestsAuth] the token of the last): a new one is given an id from its name and
  /// what it counts is named from [contestDishes] and [contestCategories]; [refuseContests] answers 422
  /// with these words instead. [contestBoards] holds each contest's rows by its id (the one in front first)
  /// and [contestOthers] what the people outside it rang. `GET /contests?staff_id=` answers the contests on
  /// the staff's screens as that person may see each ([contestAsks] keeps who asked), and
  /// `GET /reports/contests/<id>` the whole board ([contestBoardAsks] keeps the ids, [contestBoardAuth] the
  /// token of the last; [refuseContestBoard] is a status it answers with instead).
  List<Map<String, dynamic>>? contests = [];
  String contestsToday = '2026-11-16';
  final contestsSaved = <Map<String, dynamic>>[];
  String? contestsAuth;
  String? refuseContests;
  final contestBoards = <String, List<Map<String, dynamic>>>{};
  final contestOthers = <String, Map<String, dynamic>>{};
  final contestAsks = <String>[];
  final contestBoardAsks = <String>[];
  String? contestBoardAuth;
  int? refuseContestBoard;
  static const contestDishes = {'TSINGTAO': 'Tsingtao', 'MAITAI': 'Mai Tai', 'WINGS': 'Chicken wings'};
  static const contestCategories = [
    {'code': 'sides', 'name': 'Appetizers', 'menu': 'Food'},
    {'code': 'chefs', 'name': "Chef's Specials", 'menu': 'Food'},
    {'code': 'beer', 'name': 'Beer', 'menu': 'Drinks'},
    {'code': 'cocktails', 'name': 'Cocktails', 'menu': 'Drinks'},
  ];

  /// A contest as the hub keeps it: on sales, for the Monday the tests run on, unless said otherwise.
  static Map<String, dynamic> contest(
    String id,
    String name, {
    String counts = 'sales',
    String? item,
    String? category,
    String what = '',
    String first = '2026-11-16',
    String last = '2026-11-16',
    List<String> roles = const ['server', 'bartender'],
    String board = 'own',
    String note = '',
  }) => {
    'id': id,
    'name': name,
    'note': note,
    'counts': counts,
    'item': item,
    'category': category,
    'what': what,
    'first': first,
    'last': last,
    'roles': roles,
    'board': board,
    'set_by': 'Mike',
    'set_ms': DateTime(2026, 11, 16, 15).millisecondsSinceEpoch,
  };

  /// A row of a board: [place] null is somebody with nothing yet.
  static Map<String, dynamic> contestRow(
    String staffId,
    String name,
    int? place, {
    int count = 0,
    String amount = '0.00',
    String role = 'server',
  }) => {'staff_id': staffId, 'name': name, 'role': role, 'count': count, 'amount': amount, 'place': place};

  Map<String, dynamic> _contestAbout(Map<String, dynamic> contest) {
    final today = DateTime.parse(contestsToday);
    final first = DateTime.parse(contest['first'] as String), last = DateTime.parse(contest['last'] as String);
    return {
      ...contest,
      'state': today.isBefore(first) ? 'coming' : (today.isAfter(last) ? 'over' : 'running'),
      'shown': !today.isAfter(last.add(const Duration(days: 7))),
      'days': last.difference(first).inDays + 1,
    };
  }

  Map<String, dynamic> _contestList() => {
    'contests': [for (final contest in contests!) _contestAbout(contest)],
    'today': contestsToday,
    'roles': ['server', 'bartender', 'host', 'cashier', 'kitchen', 'driver', 'manager', 'owner'],
    'standard_roles': ['server', 'bartender'],
    'categories': contestCategories,
    'limits': {'contests': 12, 'name': 40, 'note': 80, 'days': 92, 'shown_days': 7},
  };

  static final _contestBoard = RegExp(r'^/reports/contests/([^/]+)$');

  /// Contests: the location's list, a save of it, what one person sees, and one whole board.
  http.Response _contests(http.Request request) {
    final path = request.url.path;
    if (contests == null) return json({'detail': 'Not Found'}, 404);
    List<Map<String, dynamic>> rows(String id) => contestBoards[id] ?? const [];
    List<String> front(String id) => [
      for (final row in rows(id))
        if (row['place'] == 1) row['name'] as String,
    ];
    final whole = _contestBoard.firstMatch(path)?.group(1);
    if (whole != null) {
      contestBoardAuth = request.headers['authorization'];
      contestBoardAsks.add(whole);
      if (contestBoardAuth == null || refuseContestBoard != null) {
        return turnedAway(refuseContestBoard ?? 401, 'sign in with a manager PIN');
      }
      final contest = contests!.where((c) => c['id'] == whole).firstOrNull;
      if (contest == null) {
        return json({
          'detail': {'error': 'unknown_contest', 'message': 'There is no such contest.'},
        }, 404);
      }
      var count = 0, amount = 0.0;
      for (final row in rows(whole)) {
        count += row['count'] as int;
        amount += double.parse(row['amount'] as String);
      }
      return json({
        ..._contestAbout(contest),
        'standings': rows(whole),
        'total': {'count': count, 'amount': amount.toStringAsFixed(2)},
        'others': contestOthers[whole] ?? {'count': 0, 'amount': '0.00'},
        'front': front(whole),
        'of': rows(whole).length,
        'today': contestsToday,
        'now_ms': clockNow,
      });
    }
    if (path == '/contests') {
      final staffId = request.url.queryParameters['staff_id'] ?? '';
      contestAsks.add(staffId);
      return json({
        'contests': [
          for (final contest in contests!.map(_contestAbout))
            if (contest['shown'] == true)
              {
                ...contest,
                'takes_part': rows(contest['id'] as String).any((row) => row['staff_id'] == staffId),
                'me': rows(contest['id'] as String).where((row) => row['staff_id'] == staffId).firstOrNull,
                'of': rows(contest['id'] as String).length,
                'front': front(contest['id'] as String),
                'standings': contest['board'] == 'all' ? rows(contest['id'] as String) : null,
              },
        ],
        'today': contestsToday,
        'now_ms': clockNow,
      });
    }
    if (request.method == 'PUT') {
      contestsAuth = request.headers['authorization'];
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      contestsSaved.add(body);
      if (contestsAuth == null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, 401);
      }
      if (refuseContests != null) {
        return json({
          'detail': {'error': 'bad_value', 'message': refuseContests},
        }, 422);
      }
      final before = {for (final contest in contests!) contest['id']: contest};
      contests = [
        for (final sent in (body['contests'] as List).cast<Map<String, dynamic>>())
          {
            ...?before[sent['id']],
            ...sent,
            'id':
                sent['id'] ??
                (sent['name'] as String)
                    .toLowerCase()
                    .replaceAll(RegExp('[^a-z0-9]+'), '-')
                    .replaceAll(RegExp(r'^-|-$'), ''),
            'what': switch (sent['counts']) {
              'dish' => contestDishes[sent['item']] ?? before[sent['id']]?['what'] ?? '',
              'category' =>
                contestCategories.where((c) => c['code'] == sent['category']).firstOrNull?['name'] ??
                    before[sent['id']]?['what'] ??
                    '',
              _ => '',
            },
            'set_by': before[sent['id']]?['set_by'] ?? 'Mike',
            'set_ms': before[sent['id']]?['set_ms'] ?? clockNow,
          },
      ];
    }
    return json(_contestList());
  }

  /// The waste log (docs/waste-log.md). [waste] holds today's entries, the newest first; null is a hub older
  /// than the log. `GET /waste` answers them with [wasteReasons]. `POST /waste` writes one at the top by
  /// whoever the body names ([wasteWritten] keeps the bodies), a dish named and priced from [wasteDishes];
  /// [refuseWaste] answers 422 with these words instead. `POST /waste/<id>/strike` strikes one out
  /// ([wasteStruck]: the entry, the staff id and the token it came with); [refuseWasteStrike] answers 409
  /// with these words instead. `GET /reports/waste` adds [waste] up, or answers [wasteReport] when a test
  /// set one ([wasteAsks] keeps each ask's days, [wasteAuth] the token of the last, and [refuseWasteReport]
  /// answers with a status instead). `GET` and `PUT
  /// /settings/waste` keep [wasteReasons] ([wasteReasonsAuth], [refuseWasteReasons]). [wasteDays] holds the
  /// entries of earlier days by their day, which `GET /waste?day=` answers ([wasteDayAsks] keeps the days
  /// asked) and a strike finds too.
  List<Map<String, dynamic>>? waste = [];
  final wasteDays = <String, List<Map<String, dynamic>>>{};
  final wasteDayAsks = <String?>[];
  List<String> wasteReasons = ['Dropped', 'Burnt', 'Made wrong', 'Expired', 'Spoiled', 'Staff meal'];
  final wasteWritten = <Map<String, dynamic>>[];
  final wasteStruck = <(String, String, String?)>[];
  final wasteAsks = <Map<String, String>>[];
  Map<String, dynamic>? wasteReport;
  String? wasteAuth;
  String? wasteReasonsAuth;
  String? refuseWaste;
  int? refuseWasteReport; // a status `GET /reports/waste` answers with instead
  String? refuseWasteStrike;
  String? refuseWasteReasons;
  static const wasteDishes = {
    'GTC:quart': ("General Tso's Chicken (Quart)", 'GTC', '24.95'),
    'GTC:pint': ("General Tso's Chicken (Pint)", 'GTC', '13.95'),
    'EGGROLL:regular': ('Egg roll', 'EGGROLL', '3.50'),
    'WINGS:6pc': ('Chicken wings', 'WINGS', '8.95'),
    'BB:regular': ('Beef with Broccoli', 'BB', '14.95'),
  };
  static const wasteStaff = {'s1': 'Amy', 's2': 'Ben', 's3': 'Mike', 's4': 'Holly', 's5': 'Wei'};

  /// An entry of the waste log as the hub answers it, written at [atMs] (now when left out).
  Map<String, dynamic> wasteEntry(
    String id,
    String name,
    int qty,
    String reason, {
    String? each,
    String by = 'Amy',
    String byId = 's1',
    String note = '',
    int? atMs,
    int? struckMs,
    String struckBy = '',
    String? variantId,
  }) => {
    'id': id,
    'at_ms': atMs ?? clockNow,
    'day': '2026-11-16',
    'name': name,
    'qty': qty,
    'reason': reason,
    'item': each == null ? null : (variantId ?? name).split(':').first,
    'variant_id': variantId,
    'each': each,
    'value': each == null ? null : (double.parse(each) * qty).toStringAsFixed(2),
    'note': note,
    'by_id': byId,
    'by': by,
    'struck_ms': struckMs,
    'struck_by': struckBy,
  };

  static Map<String, dynamic> _wasteTotal(Iterable<Map<String, dynamic>> entries) {
    var count = 0, unpriced = 0, value = 0.0, n = 0;
    for (final entry in entries) {
      n++;
      count += entry['qty'] as int;
      if (entry['value'] == null) {
        unpriced += entry['qty'] as int;
      } else {
        value += double.parse(entry['value'] as String);
      }
    }
    return {'entries': n, 'count': count, 'value': value.toStringAsFixed(2), 'unpriced': unpriced};
  }

  static final _wasteStrike = RegExp(r'^/waste/([^/]+)/strike$');

  /// The waste log: the day, a new entry, an entry struck out, the days added up.
  http.Response _waste(http.Request request) {
    final path = request.url.path;
    if (waste == null) return json({'detail': 'Not Found'}, 404);
    final standing = [
      for (final entry in waste!)
        if (entry['struck_ms'] == null) entry,
    ];
    if (path == '/reports/waste') {
      wasteAuth = request.headers['authorization'];
      wasteAsks.add(request.url.queryParameters);
      if (wasteAuth == null || refuseWasteReport != null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, refuseWasteReport ?? 401);
      }
      if (wasteReport != null) return json(wasteReport!);
      List<Map<String, dynamic>> by(String Function(Map<String, dynamic>) key, {bool dishes = false}) {
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final entry in standing) {
          groups.putIfAbsent(key(entry), () => []).add(entry);
        }
        final rows = [
          for (final group in groups.values)
            {
              'name': dishes ? group.last['name'] : key(group.first),
              if (dishes) 'typed': group.last['item'] == null,
              ..._wasteTotal(group),
            },
        ];
        rows.sort((a, b) => double.parse(b['value'] as String).compareTo(double.parse(a['value'] as String)));
        return rows;
      }

      final from = request.url.queryParameters['from'] ?? '2026-11-16';
      final to = request.url.queryParameters['to'] ?? from;
      return json({
        'from': from,
        'to': to,
        'total': _wasteTotal(standing),
        'struck': waste!.length - standing.length,
        'days': [
          if (from != to) {'day': from, ..._wasteTotal(const [])},
          {'day': to, ..._wasteTotal(standing)},
        ],
        'reasons': by((e) => e['reason'] as String),
        'dishes': by(
          (e) => (e['variant_id'] ?? 'typed:${(e['name'] as String).toLowerCase()}') as String,
          dishes: true,
        ),
        'max_days': 92,
        'now_ms': clockNow,
      });
    }
    final strike = _wasteStrike.firstMatch(path)?.group(1);
    if (strike != null) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final token = request.headers['authorization'];
      wasteStruck.add((strike, body['staff_id'] as String? ?? '', token));
      if (refuseWasteStrike != null) {
        return json({
          'detail': {'error': 'not_yours', 'message': refuseWasteStrike},
        }, 409);
      }
      final entry = [...waste!, ...wasteDays.values.expand((day) => day)].where((e) => e['id'] == strike).firstOrNull;
      if (entry == null) {
        return json({
          'detail': {'error': 'unknown_entry', 'message': 'There is no such entry.'},
        }, 404);
      }
      entry['struck_ms'] ??= clockNow;
      entry['struck_by'] = token != null ? 'Mike' : (wasteStaff[body['staff_id']] ?? '');
      return json(entry);
    }
    if (request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      wasteWritten.add(body);
      if (refuseWaste != null) {
        return json({
          'detail': {'error': 'bad_reason', 'message': refuseWaste},
        }, 422);
      }
      final again = madeUnder[body['id']];
      if (again != null) return json(again); // sent twice: written once
      final dish = wasteDishes[body['variant_id']];
      final entry = wasteEntry(
        'w-new-${wasteWritten.length}',
        dish?.$1 ?? body['name'] as String,
        body['qty'] as int,
        body['reason'] as String,
        each: dish?.$3,
        variantId: body['variant_id'] as String?,
        note: body['note'] as String? ?? '',
        byId: body['staff_id'] as String,
        by: wasteStaff[body['staff_id']] ?? '',
      );
      waste!.insert(0, entry);
      if (body['id'] case final String id) madeUnder[id] = entry;
      return json(entry);
    }
    final asked = request.url.queryParameters['day'];
    wasteDayAsks.add(asked);
    if (asked != null && asked != '2026-11-16') {
      final entries = wasteDays[asked] ?? const <Map<String, dynamic>>[];
      return json({
        'day': asked,
        'today': false,
        'entries': entries,
        'total': _wasteTotal(entries.where((e) => e['struck_ms'] == null)),
        'reasons': wasteReasons,
        'limits': {'name': 60, 'note': 120, 'qty': 999},
        'now_ms': clockNow,
      });
    }
    return json({
      'day': '2026-11-16',
      'today': true,
      'entries': waste,
      'total': _wasteTotal(standing),
      'reasons': wasteReasons,
      'limits': {'name': 60, 'note': 120, 'qty': 999},
      'now_ms': clockNow,
    });
  }

  /// Online orders (docs/online-orders.md): how they are doing, as the hub answers `GET /online/status`
  /// ([onlineStatus] makes one); null is a hub older than online orders, which the tests written before
  /// them run against. [onlineAsks] counts the asks. `POST /online/seen` keeps who looked in [onlineSeenBy],
  /// and from then on no row is new; a hub that cannot write ([onlineReadOnly]) refuses that with 503.
  /// [onlineDown] fails every call of these as if no hub answered, while the rest of the hub goes on.
  Map<String, dynamic>? online;

  /// How the hub's machine is (`GET /hub/machine`, docs/hub-operations.md), as [aMachine] makes one; null for a
  /// hub older than it. [machineAsks] is the sign-in each reading of it came with.
  Map<String, dynamic>? machine;
  final machineAsks = <String?>[];

  static Map<String, dynamic> aMachine({
    List<String> trouble = const [],
    List<Map<String, dynamic>> again = const [],
    int? backupMs,
    int? copies = 1,
    int? copyMs,
    int? disk = 34,
    bool nightly = true,
    bool watched = true,
  }) => {
    'known': true,
    'watched': watched,
    'disk_used': disk,
    'nightly': nightly,
    'backup_ms': backupMs,
    'copies': copies,
    'copy_ms': copyMs,
    'again': again,
    'trouble': trouble,
  };
  int onlineAsks = 0;
  final onlineSeenBy = <String>[];
  bool onlineReadOnly = false;
  bool onlineDown = false;

  /// "Ask now" (`POST /online/fetch`): [onlineFetches] counts the presses that reached the hub, each
  /// answered with [onlineFetched] (what that round did) and the status as [online] has it then, after
  /// [onlineOnFetch] ran (a test moves the status there, as the round would). While [onlineFetchHeld] is
  /// set the answer waits for it. A hub with no key for asking refuses with 409.
  int onlineFetches = 0;
  Map<String, dynamic> onlineFetched = const {
    'asked': true,
    'answered': true,
    'reason': null,
    'soon': false,
    'came': 0,
    'known': 0,
    'placed': 0,
    'booked': 0,
    'kept': 0,
    'failed': 0,
  };
  void Function()? onlineOnFetch;
  Completer<void>? onlineFetchHeld;

  /// How the online orders are doing, as a hub with both keys says it on a quiet day: [look] are the ones
  /// to look at ([onlineLook] makes one) and [trouble] what is wrong right now.
  static Map<String, dynamic> onlineStatus({
    bool asks = true,
    bool pushes = true,
    bool running = true,
    bool writable = true,
    int? answeredMs,
    int? pushedMs,
    int came = 0,
    int byPush = 0,
    int placed = 0,
    int booked = 0,
    int kept = 0,
    int failed = 0,
    int unread = 0,
    int waiting = 0,
    List<Map<String, dynamic>> look = const [],
    List<Map<String, dynamic>> trouble = const [],
    List<Map<String, dynamic>>? accounts,
  }) {
    // (as the real one does: a made-up hub that counts one and lists none has the screen say two things at once)
    assert(failed == 0 || look.any((row) => row['state'] == 'failed'), 'a hub lists what it could not put on');
    return {
      'accounts': ?accounts,
      'configured': asks,
      'source': asks ? 'gloriafood' : null,
      'running': asks && running,
      'writable': writable,
      'asked_ms': answeredMs,
      'answered_ms': answeredMs,
      'last_failure': null,
      'push': {'configured': pushes, 'pushed_ms': pushedMs, 'refused': null},
      'today': {
        'came': came,
        'by_push': byPush,
        'by_poll': came - byPush,
        'placed': placed,
        'booked': booked, // tables booked on the website that went into the reservation book
        'kept': kept,
        'failed': failed,
        'unread': unread,
      },
      'waiting': waiting,
      'look': look,
      'seen_ms': 0,
      'news': look.where((row) => row['new'] == true).length,
      'trouble': trouble,
    };
  }

  /// One of the restaurant's accounts as the status lists it: whether the hub has its key, when GloriaFood
  /// last answered for it, why it does not ([reason]) and how many orders it brought today.
  static Map<String, dynamic> onlineAccount(
    String id, {
    String name = '',
    bool test = false,
    bool configured = true,
    int? answeredMs,
    String? reason,
    int came = 0,
  }) => {
    'id': id,
    'name': name,
    'test': test,
    'configured': configured,
    'asked_ms': answeredMs,
    'answered_ms': answeredMs,
    'last_failure': reason == null ? null : {'at_ms': answeredMs ?? 0, 'reason': reason},
    'came': came,
  };

  /// One to look at, by the website's number: what became of it ([state]), since when, and what the hub says.
  /// [store] and [test] say which of several accounts brought it.
  static Map<String, dynamic> onlineLook(
    String id, {
    required int atMs,
    String kind = 'pickup',
    String state = 'failed',
    String? orderId,
    String said = '',
    bool isNew = true,
    String? store,
    bool test = false,
  }) => {
    'store': ?store,
    if (test) 'test': true,
    'source': 'gloriafood',
    'id': id,
    'kind': kind,
    'state': state,
    'order_id': orderId,
    'said': said,
    'tries': 5,
    'fetched_ms': atMs,
    'settled_ms': atMs,
    'via': 'push',
    'at_ms': atMs,
    'new': isNew,
  };

  http.Response _online(http.Request request) {
    final status = online;
    if (status == null) return json({'detail': 'Not Found'}, 404);
    if (onlineDown) throw noWay;
    if (request.url.path == '/online/status' && request.method == 'GET') {
      onlineAsks += 1;
      return json(status);
    }
    if (request.url.path == '/online/fetch' && request.method == 'POST') {
      if (status['configured'] != true) {
        return json({
          'detail': {'error': 'no_key', 'message': 'This hub has no key for online orders.'},
        }, 409);
      }
      onlineFetches += 1;
      onlineOnFetch?.call();
      return json({...onlineFetched, 'status': online});
    }
    if (request.url.path == '/online/seen' && request.method == 'POST') {
      if (onlineReadOnly) {
        return json({
          'detail': {'error': 'read_only', 'message': 'This hub cannot write that down now.'},
        }, 503);
      }
      onlineSeenBy.add((jsonDecode(request.body) as Map)['by'] as String? ?? '');
      return json(
        online = {
          ...status,
          'seen_ms': clockNow,
          'news': 0,
          'look': [
            for (final row in (status['look'] as List).cast<Map<String, dynamic>>()) {...row, 'new': false},
          ],
        },
      );
    }
    return json({'detail': 'Not Found'}, 404);
  }

  /// The waitlist (docs/waitlist.md). [parties] are tonight's parties in the order they came, each as the hub
  /// answers it ([waitParty] makes one); null is a hub older than the list, which the tests written before
  /// it run against. `GET /waitlist` answers them ([waitAsks] counts the asks) and every change that came is
  /// in [waitPosts], as its method and path and what it carried. The hub's clock is [clockNow].
  /// [refuseWait] answers the next change with a status and a reason, and [waitDown] fails every call of the
  /// list as if no hub answered, while the rest of the hub goes on.
  ///
  /// [waitSuggest] are the waits `GET /waitlist/suggest` suggests, a row for each band of sizes ([suggested]
  /// makes one); null is a hub older than the suggestion, which refuses the call as such a hub does (405: it
  /// knows the path only for putting a party right). [suggestAsks] counts the asks.
  ///
  /// A hub that keeps conversations ([textThreads]) says of each waiting party what became of the text that
  /// its table is ready and what the guest wrote since it came, read from the conversation under its number
  /// ([_textOf]), and sends that text for whoever may ([mayText]; a 403 otherwise). One without them is a hub
  /// older than that. [partyTextHeld] holds its answer back until it is completed.
  List<Map<String, dynamic>>? parties;
  bool mayText = true;
  Completer<void>? partyTextHeld;
  List<Map<String, dynamic>>? waitSuggest;
  int suggestAsks = 0;
  int waitAsks = 0;
  final waitPosts = <(String, Map<String, dynamic>)>[];
  (int, String, String)? refuseWait;
  bool waitDown = false;

  /// A wait the hub suggests for parties of [from] to [to] guests, and what it goes by.
  static Map<String, dynamic> suggested(
    int from,
    int to,
    int minutes, {
    int? about,
    String by = 'pace',
    int ahead = 0,
    int each = 5,
    int? longest,
    int seated = 4,
    bool like = true,
  }) => {
    'from': from,
    'to': to,
    'minutes': minutes,
    'about_minutes': about ?? minutes,
    'by': by,
    'ahead': ahead,
    'each_minutes': each,
    'longest_minutes': longest,
    'seated': seated,
    'like': like,
  };

  /// A waiting party as the hub answers it: [quoted] minutes told (none when null), counted from [atMs].
  static Map<String, dynamic> waitParty(
    String id,
    String name,
    int size, {
    required int atMs,
    int? quoted,
    String phone = '',
    String note = '',
    String by = 'Holly',
    int? calledMs,
    List<String>? tags, // what its number carries in the guest list; null from a hub older than that
  }) => {
    'id': id,
    'name': name,
    'size': size,
    'phone': phone,
    'quoted_minutes': quoted,
    'note': note,
    'tags': ?tags,
    'at_ms': atMs,
    'by': by,
    'called_ms': calledMs,
    'status': 'waiting',
    'due_ms': quoted == null ? null : atMs + quoted * 60000,
    'amber_ms': quoted == null ? null : atMs + (quoted > 5 ? quoted - 5 : 0) * 60000,
    'seated_ms': null,
    'table': '',
    'table_label': '',
    'order_id': '',
    'left_ms': null,
    'left_why': '',
    'ended_by': '',
    'waited_minutes': null,
  };

  /// The reservation book (docs/reservations.md). [bookings] are its reservations, each as the hub answers
  /// it ([booking] makes one); null is a hub older than the book, which the tests written before it run
  /// against. The hub's day of service is [bookToday]. `GET /reservations` answers a day's book (each day
  /// asked for is in [bookAsks], null for today's) and every change that came is in [bookPosts], as its
  /// method and path and what it carried. [refuseBook] answers the next change with a status and a reason,
  /// and [bookDown] fails every call of the book as if no hub answered, while the rest of the hub goes on.
  List<Map<String, dynamic>>? bookings;
  String bookToday = '2026-11-16';
  final bookAsks = <String?>[];
  final bookPosts = <(String, Map<String, dynamic>)>[];
  (int, String, String)? refuseBook;
  bool bookDown = false;

  /// Who calls (`GET /reservations/caller`): the numbers it was asked about, as their digits. A hub with
  /// the book but [callersOld] has no such call yet, and answers as it did before it (405).
  final callersAsked = <String>[];
  bool callersOld = false;

  /// The moment a table is booked for: [time] ("18:30") in [day]'s service ("2026-11-16"), where a time
  /// before four in the morning is after that day's midnight.
  static int bookedAt(String day, String time) {
    final on = DateTime.parse(day);
    final hour = int.parse(time.split(':')[0]), minute = int.parse(time.split(':')[1]);
    return DateTime(on.year, on.month, on.day + (hour < 4 ? 1 : 0), hour, minute).millisecondsSinceEpoch;
  }

  /// The time of a reservation at [ms] as the hub says it, to 24 hours: "18:30".
  static String timeAt(int ms) {
    final at = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  }

  /// A standing reservation as the hub answers it.
  static Map<String, dynamic> booking(
    String id,
    String name,
    int size, {
    String day = '2026-11-16',
    required String time,
    String table = '',
    String phone = '',
    String note = '',
    String by = 'Holly',
    String online = '',
    int? arrivedMs,
    int? atMs,
    List<String>? tags, // what its number carries in the guest list; null from a hub older than that
  }) {
    // [atMs] is for a test that runs by the real clock: the moment itself, with [time] as its words
    final at = atMs ?? bookedAt(day, time);
    return {
      'id': id,
      'name': name,
      'size': size,
      'phone': phone,
      'note': note,
      'tags': ?tags,
      'at_ms': at,
      'day': day,
      'time': time,
      'table': table,
      'table_label': table,
      'made_ms': at - 86400000,
      'by': online.isEmpty ? by : 'the website',
      'online': online, // the website's own number for one that was booked there
      'status': 'booked',
      'soon_ms': at - 15 * 60000,
      'late_ms': at + 15 * 60000,
      'arrived_ms': arrivedMs,
      'seated_ms': null,
      'seated_table': '',
      'seated_label': '',
      'order_id': '',
      'ended_ms': null,
      'ended_by': '',
    };
  }

  /// The tables booked for today, as the hub tells the floor map (`holds` of `GET /floor`): under each
  /// table, the standing reservations of [bookToday] that hold it, the earliest first.
  Map<String, List<Map<String, dynamic>>> get tableHolds {
    final held = [
      for (final b in bookings ?? const <Map<String, dynamic>>[])
        if (b['day'] == bookToday && b['status'] == 'booked' && b['table'] != '') b,
    ]..sort((a, b) => (a['at_ms'] as int).compareTo(b['at_ms'] as int));
    final holds = <String, List<Map<String, dynamic>>>{};
    for (final b in held) {
      holds.putIfAbsent(b['table'] as String, () => []).add(holdOf(b));
    }
    return holds;
  }

  /// Who sits at the tables, as the hub tells the floor map (`seated` of `GET /floor`): under the id of each
  /// open check on the floor, the reservations and the parties of the waitlist that were seated with it,
  /// the first to sit first, each by its name with the tags its number carries ([ringTags]). No number and
  /// no note. With [seatedOnFloor] off the hub is older than it and says nothing.
  bool seatedOnFloor = true;
  Map<String, List<Map<String, dynamic>>> get floorSeated {
    final open = {
      for (final checks in ((floor ?? fixture('floor'))['status'] as Map? ?? const {}).values)
        for (final check in checks as List) (check as Map)['order_id'],
    };
    final sat = [
      for (final row in [...?bookings, ...?parties])
        if (row['seated_ms'] != null && open.contains(row['order_id'])) row,
    ]..sort((a, b) => (a['seated_ms'] as int).compareTo(b['seated_ms'] as int));
    final seated = <String, List<Map<String, dynamic>>>{};
    for (final row in sat) {
      seated.putIfAbsent(row['order_id'] as String, () => []).add({
        'name': row['name'],
        'tags': [...?ringTags?[phoneDigits(row['phone'] as String?)]],
      });
    }
    return seated;
  }

  /// What the floor map is told of a reservation that holds a table: no number and no note.
  static Map<String, dynamic> holdOf(Map<String, dynamic> booking) {
    final at = booking['at_ms'] as int;
    return {
      'id': booking['id'],
      'name': booking['name'],
      'size': booking['size'],
      'at_ms': at,
      'time': booking['time'],
      'arrived_ms': booking['arrived_ms'],
      'held_ms': at - 90 * 60000,
      'soon_ms': at - 15 * 60000,
      'late_ms': at + 15 * 60000,
      'until_ms': at + 90 * 60000,
    };
  }

  /// The manager's log (docs/shift-notes.md). [logbook] holds the entries, the newest first; null is a hub
  /// older than the log. `GET /logbook` answers [logPage] of them at a time, by subject and by the words
  /// asked for (each ask's query is in [logAsks]), `POST /logbook` writes one at the top ([logWritten]) and
  /// `POST /logbook/<id>/strike` strikes one out ([logStruck]). [logAuth] is the token of the last call and
  /// [refuseLog] answers with a status instead.
  List<Map<String, dynamic>>? logbook = [];
  int logPage = 50;
  final logAsks = <Map<String, String>>[];
  final logWritten = <Map<String, dynamic>>[];
  final logStruck = <String>[];
  String? logAuth;
  int? refuseLog;
  static const logSubjects = [
    ('guests', 'Guests'),
    ('staff', 'Staff'),
    ('kitchen', 'Kitchen'),
    ('bar', 'Bar'),
    ('repairs', 'Repairs'),
    ('deliveries', 'Deliveries'),
    ('money', 'Money'),
    ('other', 'Other'),
  ];

  /// A check's history (docs/check-history.md). [histories] answers `GET /orders/<id>/history` by the order
  /// asked for; one it has nothing for is `unknown_id`, and null is a hub older than the history. Each ask
  /// is in [historyAsks] and the token of the last one in [historyAuth]; [refuseHistory] answers with a
  /// status instead. [eventPhotos] answers `GET /events/photos/<id>` with a picture's bytes, 404 otherwise, and
  /// [photoAuthOver] refuses them all: the manager's hour ended since the history was read.
  Map<String, Map<String, dynamic>>? histories = {};
  final historyAsks = <String>[];
  String? historyAuth;

  /// The token the report of voids and comps (`GET /reports/adjustments`) and a step's picture
  /// (`GET /events/photos/<id>`) were last asked with. Neither is answered without one (401 `sign_in`).
  String? reportAuth;
  String? photoAuth;
  static const _signIn = {
    'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
  };
  int? refuseHistory;
  final eventPhotos = <String, List<int>>{};
  bool photoAuthOver = false;

  /// An order's recorded calls (docs/call-recordings.md). [calls] answers `GET /orders/<id>/calls` by the
  /// order asked for, each call as the hub lists it ([recorded] makes one); an order it has nothing for has
  /// none, and null is a hub older than call recordings. [callsProblem] is the hub's word for a phone server
  /// that did not answer its last look. Each ask is in [callsAsks]. [callAudio] answers
  /// `GET /orders/<id>/calls/<call>/audio` with a recording's bytes, to a session whose holder may listen
  /// (the power `calls` in [powers]): each ask is in [audioAsks] and the token of the last in [audioAuth];
  /// [refuseAudio] answers with that status and error instead, once when [refuseAudioOnce].
  Map<String, List<Map<String, dynamic>>>? calls = {};
  String? callsProblem;
  final callsAsks = <String>[];
  final callAudio = <String, List<int>>{};
  final audioAsks = <String>[];
  String? audioAuth;
  (int, String)? refuseAudio;
  bool refuseAudioOnce = false;

  /// A recorded call as the hub lists it.
  static Map<String, dynamic> recorded(
    String id,
    int startedMs, {
    bool out = false,
    int? seconds = 95,
    bool stereo = false,
    bool opened = false,
  }) => {
    'id': id,
    'direction': out ? 'out' : 'in',
    'started_ms': startedMs,
    'seconds': seconds,
    'stereo': stereo,
    'extension': out ? '200' : '',
    'opened': opened,
  };

  /// Unreachable: every call fails, as with the hub's cable pulled.
  bool down = false;

  /// It takes what it is sent and the answer never arrives: the cable pulled after the request left.
  bool deaf = false;

  /// It takes what it is sent and says nothing this app can read, as a hub of another version may.
  bool garbled = false;

  /// The paths this hub fails on, with everything else as it was: the fault is its own (500), and it says no more.
  final failsOn = <String>{};
  final failed = <String>[]; // the paths of the calls it failed on, one for each

  /// The paths whose next call is cut on its way: one answer lost on the Wi-Fi, with the hub there. (Not for a call
  /// that would be a terminal's first: that one is an outage at once.)
  final cut = <String>{};

  /// What each new thing a screen named was made as (`pos.api.once`): a party, a reservation, a note, an
  /// entry of the log or of the waste log, by the `id` its call carried. A call that carries one of these
  /// again makes nothing and is answered with the first, as it stands. The hub keeps the thing under the
  /// screen's id itself; here a thing keeps the short name the tests read (`p4`, `b2`), and this says which.
  final madeUnder = <String, Map<String, dynamic>>{};

  /// The staff by name and role (`GET /staff`): who a table can be given to and who gives tables out. Null
  /// for a hub older than the list.
  List<Map<String, dynamic>>? roster = [
    {'staff_id': 's1', 'name': 'Amy', 'role': 'server', 'takes_tables': true, 'assigns_tables': false},
    {'staff_id': 's2', 'name': 'Ben', 'role': 'bartender', 'takes_tables': true, 'assigns_tables': false},
    {'staff_id': 's3', 'name': 'Mike', 'role': 'manager', 'takes_tables': true, 'assigns_tables': true},
    {'staff_id': 's4', 'name': 'Holly', 'role': 'host', 'takes_tables': false, 'assigns_tables': true},
  ];

  /// Tonight's turn for a table (`turn` of `GET /floor`, docs/table-servers.md): the staff ids of the people
  /// in it, whose turn it is first. Null for a hub older than the turn. Every word a host said of it
  /// (`POST /floor/turn`) is kept in [turnSaid]: somebody put in goes to the end, somebody taken out is
  /// gone. A reason in [refuseTurn] refuses every word with it.
  List<String>? turn;
  final turnSaid = <Map<String, dynamic>>[];
  String? refuseTurn;

  /// The floor it serves when a test changed it (the fixture otherwise), and what each person saved of their
  /// own settings (`PUT /staff/<id>/preferences`), in order.
  Map<String, dynamic>? floor;

  /// The floor editor (`GET/PUT/DELETE /settings/floor_plan`): whether the hub has it at all (an older one
  /// has not), the plan a manager saved (null for the hub's own), every plan that was sent, the token the
  /// last change carried, the tables in use, and a refusal for the next save: (status, error, message).
  bool floorEditor = true;
  Map<String, dynamic>? floorDrawn;
  final floorPlansSent = <Map<String, dynamic>>[];
  String? floorPlanAuth;
  List<String> floorBusy = [], floorBooked = [];
  (int, String, String)? refuseFloorPlan;

  /// The plan as the floor editor is told it.
  Map<String, dynamic> get floorPlanNow {
    final plan = floorDrawn ?? floor ?? fixture('floor');
    return {
      'width': plan['width'],
      'height': plan['height'],
      'rooms': plan['rooms'],
      'tables': plan['tables'],
      'edited': floorDrawn != null,
      'by': floorDrawn == null ? '' : 'Mike',
      'saved_ms': floorDrawn == null ? 0 : clockNow,
      'busy': floorBusy,
      'booked': floorBooked,
    };
  }

  /// What the hub makes of a plan the editor sent: a new room gets an id from its name, a table said to be
  /// in room "#2" is in the third room, and the plan is as large as its tables reach.
  static Map<String, dynamic> _cleanFloor(Map<String, dynamic> sent) {
    final rooms = [
      for (final room in (sent['rooms'] as List).cast<Map<String, dynamic>>())
        {
          'id': room['id'] ?? (room['name'] as String).toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-'),
          'name': room['name'],
        },
    ];
    final tables = [
      for (final table in (sent['tables'] as List).cast<Map<String, dynamic>>())
        {
          ...table,
          'room': switch (table['room']) {
            final String room when room.startsWith('#') => rooms[int.parse(room.substring(1))]['id'],
            final room => room,
          },
        },
    ];
    // (the hub keeps the plan a margin of 60 from its corner: every table moves by the same amount)
    double near(String at, String size) => tables.fold(
      double.infinity,
      (least, table) => min(least, (table[at] as num).toDouble() - (table[size] as num).toDouble() / 2),
    );
    final dx = tables.isEmpty ? 0.0 : 60 - near('x', 'w'), dy = tables.isEmpty ? 0.0 : 60 - near('y', 'h');
    for (final table in tables) {
      table['x'] = (table['x'] as num).toDouble() + dx;
      table['y'] = (table['y'] as num).toDouble() + dy;
    }
    double far(String at, String size) =>
        tables.fold(0, (most, table) => max(most, (table[at] as num).toDouble() + (table[size] as num).toDouble() / 2));
    return {'width': far('x', 'w') + 60, 'height': far('y', 'h') + 60, 'rooms': rooms, 'tables': tables};
  }

  final prefsSaved = <(String, Map<String, dynamic>)>[];

  /// Desk phones: the links it keeps, the token the last save carried, a reason to refuse the next save with,
  /// and how it stands with the PBX (`GET /phones/status`).
  Map<String, dynamic> deskPhones = {'links': []};
  String? deskPhonesAuth;
  String? refuseDeskPhones;
  Map<String, dynamic> pbxStatus = {'configured': false, 'connected': false, 'answers': 0, 'pops': 0, 'links': 0};

  /// The PBX's extensions (`GET /phones/extensions`, with whether the hub reaches the PBX) and the screens the
  /// hub hears from (`GET /devices`), for the pull-downs under Desk phones.
  List<Map<String, dynamic>> extensions = [];
  bool extensionsConnected = false;
  List<String> devices = [];

  // The screens' own keys (docs/screens.md). [screensKept] is the list as the hub keeps it; null is a hub
  // from before the keys. A key is `key-<screen_id>`; [enrolledOnly] is the rule. [screenKeys] are the keys
  // the calls came with, in order, and [screensAuth] the last session a change to the list came with.
  List<Map<String, dynamic>>? screensKept = [];
  bool enrolledOnly = false;

  /// The hub's https (docs/tls.md): whether it serves it (and tells the screens its authority), the rule on
  /// plain http, and what came over https.
  bool servesTls = false;
  bool encryptedOnly = false;
  static const tls = {
    'ca': '-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n',
    'port': 8443,
    'fingerprint': '3A:CC:7E:DD:29:E2:67:ED:AE:28:36:5D',
  };
  final List<String> overHttps = [];
  bool screensKeptKeys = true; // false: a hub without a secret, whose keys do not outlast a restart
  final screenKeys = <String?>[];
  bool screenListed = true; // false: a hub with no line for the screen (the cloud), which makes no key again
  final expiredKeys = <String>{}; // keys the hub signed that ran out, where it has no line for the screen
  String? renewScreenKey; // the key made again, on every answer to a good key (`x-pos-screen-renewed`)
  String? screensAuth;
  int screensMade = 0;
  String? refuseScreens; // the hub's words for refusing a change to the screens, with [refuseScreensStatus]
  int refuseScreensStatus = 422;

  /// A key shaped as the real hub makes them (`pos.identity.screens.ScreenKeys`): a body that names the
  /// screen and when the key runs out (seconds), then a signature. The app reads `expires` from it.
  static String screenToken(String screenId, {String name = 't1', double expires = 1900000000.0}) {
    final body = jsonEncode({'screen_id': screenId, 'name': name, 'expires': expires, 'terminal': false});
    return '${base64Url.encode(utf8.encode(body)).replaceAll('=', '')}.signature';
  }

  /// The screen a key shaped like [screenToken] names; null for a key shaped otherwise.
  static String? screenIdIn(String key) {
    try {
      final said = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(key.split('.').first))));
      return said is Map ? said['screen_id'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  /// A screen on the list, as the hub lists it.
  static Map<String, dynamic> onScreens(
    String screenId,
    String name, {
    String by = 'Mike',
    int? atMs,
    int? revokedMs,
    String revokedBy = '',
    int? seenMs,
  }) => {
    'screen_id': screenId,
    'name': name,
    'enrolled_by': by,
    'enrolled_ms': atMs ?? staffAtMs,
    'revoked_ms': revokedMs,
    'revoked_by': revokedBy,
    'seen_ms': seenMs,
  };

  /// What a request's key says of the screen: `ok` and its line, else `none`, `unknown` or `revoked`.
  (String, Map<String, dynamic>?) _screenOf(http.Request request) {
    final key = request.headers['x-pos-screen'];
    if (key == null || key.isEmpty) return ('none', null);
    if (expiredKeys.contains(key)) return ('expired', null);
    final id = key.startsWith('key-') ? key.substring(4) : screenIdIn(key);
    if (id == null) return ('unknown', null);
    final row = screensKept?.where((row) => row['screen_id'] == id).firstOrNull;
    if (row == null) return ('unknown', null);
    if (row['revoked_ms'] != null) return ('revoked', null);
    return ('ok', row);
  }

  /// The gate the real hub puts before every route (`pos.api.screens.ScreenGate`): null to let the call
  /// through, else the answer that turns it away.
  http.Response? _screenGate(http.Request request) {
    if (screensKept == null) return null; // an older hub: no gate
    final path = request.url.path;
    screenKeys.add(request.headers['x-pos-screen']);
    const open = {'/health', '/admin/session', '/screens/enroll', '/screens/me', '/online/push'};
    final (standing, _) = _screenOf(request);
    if (standing == 'ok' || open.contains(path) || path.startsWith('/twilio/')) return null;
    if (standing == 'revoked') {
      return http.Response(
        jsonEncode({
          'detail': {'error': 'screen_revoked', 'message': "This screen's key was taken back."},
        }),
        401,
        headers: {'content-type': 'application/json', 'x-pos-enroll': 'revoked'},
      );
    }
    if (!enrolledOnly) return null;
    final expired = standing == 'expired';
    return http.Response(
      jsonEncode({
        'detail': {
          'error': expired ? 'screen_expired' : 'not_enrolled',
          'message': expired
              ? "This screen's key ran out, and this hub has no list to make it again from."
              : 'This hub takes calls from enrolled screens only.',
        },
      }),
      401,
      headers: {'content-type': 'application/json', 'x-pos-enroll': standing},
    );
  }

  /// `/screens/me`, `/screens`, `/screens/enroll`, `/screens/{id}/revoke` and `/screens/rule`.
  http.Response _screens(http.Request request) {
    if (screensKept == null) return json({'detail': 'Not Found'}, 404);
    final path = request.url.path;
    final (standing, mine) = _screenOf(request);
    if (path == '/screens/me') {
      return json({
        'enrolled': mine != null,
        'key': standing,
        'enrolled_only': enrolledOnly,
        'encrypted_only': encryptedOnly,
        'tls': servesTls ? tls : null,
        'encrypted': request.url.isScheme('https'),
        if (mine != null) 'screen_id': mine['screen_id'],
        if (mine != null) 'name': mine['name'],
        if (mine != null) 'expires': 1900000000.0,
        if (mine != null) 'listed': screenListed,
      });
    }
    screensAuth = request.headers['authorization'];
    if (screensAuth != 'Bearer tok-admin') {
      return json({
        'detail': {'error': screensAuth == null ? 'sign_in' : 'not_allowed', 'power': 'settings'},
      }, screensAuth == null ? 401 : 403);
    }
    if (refuseScreens != null) {
      return json({
        'detail': {'error': 'bad_value', 'message': refuseScreens},
      }, refuseScreensStatus);
    }
    if (path == '/screens' && request.method == 'GET') {
      final live = {
        for (final row in screensKept!)
          if (row['revoked_ms'] == null) (row['name'] as String).toLowerCase(),
      };
      return json({
        'enrolled_only': enrolledOnly,
        'encrypted_only': encryptedOnly,
        'tls': servesTls,
        'kept': screensKeptKeys,
        'screens': [
          for (final row in screensKept!) {...row, 'this': mine != null && mine['screen_id'] == row['screen_id']},
        ],
        'unenrolled': [
          for (final device in devices)
            if (!live.contains(device.toLowerCase())) {'device': device, 'seen_ms': 1730000000000},
        ],
      });
    }
    if (path == '/screens/enroll' && request.method == 'POST') {
      final name = (jsonDecode(request.body) as Map)['device'] as String? ?? '';
      if (!RegExp(r'^[A-Za-z0-9]{1,40}$').hasMatch(name)) {
        return json({
          'detail': {'error': 'bad_value', 'message': "a screen's name is letters and digits, up to forty"},
        }, 422);
      }
      for (final row in screensKept!) {
        if (row['revoked_ms'] == null && (row['name'] as String).toLowerCase() == name.toLowerCase()) {
          row['revoked_ms'] = staffAtMs;
          row['revoked_by'] = 'Mike';
        }
      }
      final id = 's${++screensMade}';
      final row = onScreens(id, name);
      screensKept!.add(row);
      return json({...row, 'token': 'key-$id', 'expires': 1900000000.0, 'kept': screensKeptKeys});
    }
    if (path == '/screens/rule' &&
        request.method == 'PUT' &&
        (jsonDecode(request.body) as Map).containsKey('encrypted_only')) {
      final on = (jsonDecode(request.body) as Map)['encrypted_only'] == true;
      if (on && !request.url.isScheme('https')) {
        return json({
          'detail': {'error': 'encrypted_first', 'message': 'This screen reaches the hub in plain http.'},
        }, 409);
      }
      encryptedOnly = on;
      return json({'enrolled_only': enrolledOnly, 'encrypted_only': encryptedOnly});
    }
    if (path == '/screens/rule' && request.method == 'PUT') {
      final on = (jsonDecode(request.body) as Map)['enrolled_only'] == true;
      if (on && mine == null) {
        return json({
          'detail': {'error': 'this_screen_first', 'message': 'Enroll this screen before turning the rule on.'},
        }, 409);
      }
      enrolledOnly = on;
      return json({'enrolled_only': enrolledOnly});
    }
    final revoke = RegExp(r'^/screens/([^/]+)/revoke$').firstMatch(path);
    if (revoke != null && request.method == 'POST') {
      final id = revoke.group(1)!;
      if (mine != null && mine['screen_id'] == id) {
        return json({
          'detail': {'error': 'this_screen', 'message': "To replace this screen's key, enroll it again."},
        }, 409);
      }
      final row = screensKept!.where((row) => row['screen_id'] == id).firstOrNull;
      if (row == null) {
        return json({
          'detail': {'error': 'unknown_screen'},
        }, 404);
      }
      if (row['revoked_ms'] == null) {
        row['revoked_ms'] = staffAtMs;
        row['revoked_by'] = 'Mike';
      }
      return json(row);
    }
    return json({'detail': 'Not Found'}, 404);
  }

  /// The menu it serves when a test changed it (the fixture otherwise), and the revision it is at.
  Map<String, dynamic>? menu;
  int revision = 0;

  /// What the hub says when it will not price a dish as it stands (`POST /menu/price`): a size that left
  /// the menu since the sheet opened. Null prices every dish.
  String? refusePrice;

  /// What it says of a dish that still waits for a choice, by the group's id ("rice": "Choose rice"), for as long as
  /// nothing of the group is picked.
  final mustChoose = <String, String>{};

  /// The dishes it describes that have no fixture (`GET /menu/items/<code>`), by code, and every line it was
  /// asked to price (`POST /menu/price`). Like the real hub, it prices a dish that came with a typed price
  /// at that price and calls it what was typed for it.
  final items = <String, Map<String, dynamic>>{};
  final priced = <Map<String, dynamic>>[];

  /// The 86 board it lists (`GET /menu/86`) and every change a terminal asked for (`POST /menu/86`), which
  /// also takes the row off the board when it brings the dish back with no number.
  List<Map<String, dynamic>> board = [];
  final boardChanges = <Map<String, dynamic>>[];

  /// The check it serves for every order (where a test gave none: [_addedUp]), and its pricing rules. One that says
  /// `exempts` is a hub that can mark a check tax exempt; [refuseExempt] is a code and the words it refuses
  /// the next mark with, whatever PIN came.
  Map<String, dynamic>? check;
  (String, String)? refuseExempt;

  /// The orders ahead it lists (`GET /orders/ahead`, docs/catering.md). Null is a hub older than the list,
  /// which takes "ahead" for the id of an order it does not have.
  Map<String, dynamic>? ahead;

  /// The checks that were left open (docs/left-open.md): open, and nobody has touched them for three days of
  /// service. Each is as the day's report names an open check, under the day it counts on. It lists them
  /// (`GET /orders/left-open`), leaves them out of a list that asks for the `recent` checks and counts them
  /// there (`left_open`), and closes them on a manager's word (`POST /orders/left-open/close`), the oldest
  /// first and [closesAtOnce] a call; [leftClosings] are the bodies of those calls. [holdLeftClosing] is
  /// waited for before each is answered, and with [wordsRunOut] the manager's word is too old by then. Null is
  /// a hub older than that: it takes "left-open" for the id of an order it does not have, and its lists hold
  /// every open check and count none.
  Map<String, List<Map<String, dynamic>>>? leftOpen;
  final leftClosings = <Map<String, dynamic>>[];
  int closesAtOnce = 100;
  Future<void> Function()? holdLeftClosing;
  bool wordsRunOut = false;

  int get _leftCount => leftOpen!.values.fold(0, (n, rows) => n + rows.length);

  /// The [report] of a day as the real hub gives it to a screen that asked for the recent checks: the running
  /// day's says how many are older.
  Map<String, dynamic> _countsLeft(http.Request request, Map<String, dynamic> report) => {
    ...report,
    if (leftOpen != null && request.url.queryParameters['recent'] == 'true' && report['today'] == true)
      'left_open': _leftCount,
  };

  /// How many [rows] are, how many of them owe money, and how much together, as the real hub says it.
  static Map<String, dynamic> _leftSums(Iterable<Map<String, dynamic>> rows) {
    final due = [for (final row in rows) cents(row['due'] as String)];
    return {
      'count': rows.length,
      'unpaid': due.where((owed) => owed > 0).length,
      'due': money(due.fold(0, (sum, owed) => sum + owed)),
    };
  }

  /// The left-open checks as `GET /orders/left-open` answers them: the newest day first.
  Map<String, dynamic> _leftList() => {
    'since': '2026-12-26',
    ..._leftSums(leftOpen!.values.expand((rows) => rows)),
    'days': [
      for (final day in leftOpen!.keys.toList()..sort((a, b) => b.compareTo(a)))
        if (leftOpen![day]!.isNotEmpty) {'day': day, ..._leftSums(leftOpen![day]!), 'orders': leftOpen![day]},
    ],
  };

  /// One of them as a list of every check has it.
  static Map<String, dynamic> _leftListed(Map<String, dynamic> row) => answeredOrder({
    'order_id': row['order_id'],
    'status': 'open',
    'opened_ms': row['opened_ms'],
    'fields': {
      for (final key in ['table', 'order_no', 'customer_name', 'server', 'order_type']) key: ?row[key],
    },
    if (row['order_type'] == 'takeout') 'due': row['due'],
  });

  Future<http.Response> _closeLeft(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    leftClosings.add(body);
    await holdLeftClosing?.call();
    if (wordsRunOut || body['approval'] != 'tok-left-open') {
      return json({
        'detail': {
          'error': 'needs_approval',
          'message': "A manager's PIN is needed to close the checks that were left open.",
        },
      }, 403);
    }
    final days = leftOpen!.keys.where((day) => body['day'] == null || body['day'] == day).toList()..sort();
    var closed = 0;
    for (final day in days) {
      final rows = leftOpen![day]!;
      while (rows.isNotEmpty && closed < closesAtOnce) {
        rows.removeAt(0);
        closed++;
      }
    }
    return json({'closed': closed, 'left': days.fold<int>(0, (n, day) => n + leftOpen![day]!.length)});
  }

  /// The prep lists it makes, by day of service (`GET /orders/ahead/prep?day=`, docs/catering.md); a day it
  /// has none for is a day with no dish ahead. Null is a hub older than the prep list (404). [prepPrints] are
  /// the lists printed (the day, the printer asked for) and [refusePrep] a reason to refuse the next with.
  Map<String, Map<String, dynamic>>? prep = {};
  final prepPrints = <(String, String?)>[];
  String? refusePrep;

  /// The drivers' runs it lists, by day of service (`GET /deliveries/runs?day=`, docs/delivery.md); asked
  /// with no day, the ones of [runsToday], the day it says is running. A day it has none for is a day nobody
  /// delivered on. Null is a hub older than the runs (404).
  Map<String, Map<String, dynamic>>? runs = {};
  String runsToday = '2026-11-16';

  /// Guest displays (docs/guest-display.md). [showing] is the order each screen said it has open
  /// (`POST /guest-display/showing`), by the screen's name in small letters, and [showingSaid] every such
  /// word as it came, (screen, order). `GET /guest-display?of=` answers the display linked to a screen:
  /// the order that screen has open and, from [guestViews], what a guest reads of it (an order with no
  /// view there has nothing to show yet), under the restaurant's own lines ([guestHead]); a screen named
  /// in [screensOff] is one the hub does not hear from. It also answers the order that screen had open
  /// before ([guestLeft], kept by [screenShows]) and whether that one is paid in full now. [guestDisplays]
  /// off is a hub older than all of it (404 for both calls). [guestHosts] is how to greet the guest of an
  /// order (`{'name': 'Linda', 'back': true}`); an order with none there names nobody.
  /// [guestDisplayRules] is the setting (`GET/PUT /settings/guest_display`: whether a tip is suggested,
  /// the percentages and what they are of), with the token the last save carried and a reason to refuse
  /// the next save with; null is a hub older than the setting (404). [guestReadBy] is the name each display
  /// said as it read (`by`), [guestDisplaysSeen] what `GET /guest-display/displays` answers (null: a hub
  /// older than that), and [guestTaps] every tap on a tip as it came (`POST /guest-display/tip`), which
  /// [onGuestTap] answers with a status after changing [guestViews] as the hub would (200 with none).
  bool guestDisplays = true;
  final showing = <String, String>{};
  final showingSaid = <(String, String?)>[];
  final guestViews = <String, Map<String, dynamic>>{};
  final guestHosts = <String, Map<String, dynamic>>{};
  final guestLeft = <String, String>{};
  List<String> guestHead = const ['China Sky'];
  final screensOff = <String>{};
  Map<String, dynamic>? guestDisplayRules = {
    'tips': false,
    'tip_percents': [18, 20, 25],
    'tip_base': 'before_tax',
  };
  String? guestDisplayRulesAuth;
  String? refuseGuestDisplayRules;
  final guestReadBy = <String>[];
  List<Map<String, dynamic>>? guestDisplaysSeen = [];
  final guestTaps = <Map<String, dynamic>>[];
  int Function(Map<String, dynamic> tap)? onGuestTap;

  /// The screen [screen] has [order] open now (none: null), as the hub keeps it: the order it had open
  /// before is the one it left.
  void screenShows(String screen, String? order) {
    final name = screen.toLowerCase();
    final before = showing[name];
    if (before != null && before != order) guestLeft[name] = before;
    order == null ? showing.remove(name) : showing[name] = order;
  }

  /// The stations' screens (`GET /kitchen/screen?stations=`, docs/kitchen-screens.md): every ticket in the
  /// kitchen, as the hub words it, each line with the `stations` that make it and the ones that `made` it. A
  /// screen is answered with the tickets that have a dish of its stations, the finished ones under `recent`.
  /// Null is a hub older than the screens (404). A `done` operation marks the dishes it names, as on the hub.
  /// The pass (`GET /kitchen/pass?stations=`) is answered from the same tickets: every dish of the stations
  /// it watches (none named: all), each with its `cooks`, `done` once a `done` named `*pass` said it went
  /// out. [kitchenPassKnown] false is a hub older than the pass (404).
  /// [kitchenMinutes] is the setting (`GET/PUT /settings/kitchen_screens`), with the token the last save
  /// carried and a reason to refuse the next save with. With its `marks_ready` on, the kitchen's last mark on
  /// a to-go order marks it Ready as the hub does ("Ready by itself"): a ticket still to make says `readies`
  /// where marking the rest of it does, and an order so finished is off every screen and in [kitchenReadied].
  /// Without the key it is a hub older than that switch.
  List<Map<String, dynamic>>? kitchen = [];
  bool kitchenPassKnown = true;

  /// A reason the hub refuses the marks it is sent with, while this is set.
  String? refuseMarks;

  /// What the hub says of a payment on a check that owes nothing any more, while this is set (docs/voids.md,
  /// "A check that is paid already"): it writes down none. [stepsHeld] is what its answer to any step waits for.
  String? paidAlready;
  Completer<void>? stepsHeld;
  Map<String, dynamic> kitchenMinutes = {'warn': 10, 'late': 20, 'marks_ready': false};
  String? kitchenMinutesAuth;
  String? refuseKitchenMinutes;

  /// The to-go orders the kitchen's last mark marked Ready, in the order it did.
  final kitchenReadied = <String>[];

  /// Whether a dish of a to-go order is marked where its bag is packed: at the takeout station, or sent out.
  static bool _packed(Map<String, dynamic> line) =>
      line['out'] == true || (line['made'] as List? ?? const []).contains('takeout');

  /// Whether marking the rest of [ticket] at the screen of [codes] (or the pass) marks its order Ready.
  bool _readies(Map<String, dynamic> ticket, List<String> codes, bool pass) {
    if (kitchenMinutes['marks_ready'] != true || ticket['to_go'] != true) return false;
    if (!pass && !codes.contains('takeout')) return false;
    return kitchen!
        .where((other) => other['order_id'] == ticket['order_id'] && !identical(other, ticket))
        .every((other) => (other['lines'] as List).cast<Map<String, dynamic>>().every(_packed));
  }

  /// The screen of [codes] as the hub answers it; with [pass], the pass that watches them (none: all).
  Map<String, dynamic> _kitchenScreen(List<String> codes, {bool pass = false}) {
    final open = <Map<String, dynamic>>[], made = <Map<String, dynamic>>[];
    final names = {for (final station in stations['stations'] as List) (station as Map)['code']: station['name']};
    for (final ticket in kitchen!) {
      final rows = <Map<String, dynamic>>[];
      for (final line in (ticket['lines'] as List).cast<Map<String, dynamic>>()) {
        final here = [
          for (final station in line['stations'] as List)
            if (codes.contains(station) || (pass && codes.isEmpty)) station,
        ];
        if (here.isEmpty) continue;
        final out = line['out'] == true;
        final said = [
          for (final station in line['made'] as List? ?? const [])
            if (here.contains(station)) station,
        ];
        // (a dish that went out is made at its stations too)
        final done = pass ? out : out || said.length == here.length;
        if (done && line['void'] == true) continue;
        rows.add(
          {
              ...line,
              'stations': pass ? ['*pass'] : here,
              'made': pass ? [if (out) '*pass'] : (out ? here : said),
              'done': done,
              'done_ms': !done ? null : (out ? line['out_ms'] : line['done_ms']),
              if (pass)
                'cooks': [
                  for (final station in here)
                    {'code': station, 'name': names[station] ?? station, 'made': said.contains(station)},
                ],
            }
            ..remove('out')
            ..remove('out_ms'),
        );
      }
      if (rows.isEmpty) continue;
      final all = rows.every((row) => row['done'] == true);
      final listed = {
        ...ticket,
        'id': '${ticket['order_id']}:${ticket['since_ms']}',
        'lines': rows,
        if (pass && codes.isEmpty) 'also_at': const <String>[], // every station is on it: nobody else cooks
      };
      if (all) {
        listed['done_ms'] = rows.map((row) => row['done_ms'] as int? ?? 0).reduce(max);
        made.add(listed);
      } else {
        if (_readies(ticket, codes, pass)) listed['readies'] = true;
        open.add(listed);
      }
    }
    open.sort((a, b) => (a['since_ms'] as int).compareTo(b['since_ms'] as int));
    made.sort((a, b) => (b['done_ms'] as int).compareTo(a['done_ms'] as int));
    return {
      if (pass) 'pass': true,
      'stations': [
        for (final code in [...codes]..sort()) {'code': code, 'name': names[code] ?? code},
      ],
      'warn': kitchenMinutes['warn'],
      'late': kitchenMinutes['late'],
      'tickets': open,
      'recent': made.take(10).toList(),
    };
  }

  /// A station's word on some dishes of an order: made, or not after all.
  void _made(String orderId, List<Map<String, dynamic>> ops) {
    for (final op in ops) {
      if (op['kind'] != 'done') continue;
      final data = (op['data'] as Map).cast<String, dynamic>();
      final at = int.parse((op['hlc'] as String).split('-').first);
      for (final ticket in kitchen ?? const <Map<String, dynamic>>[]) {
        if (ticket['order_id'] != orderId) continue;
        for (final line in (ticket['lines'] as List).cast<Map<String, dynamic>>()) {
          if (!(data['line_ids'] as List).contains(line['line_id'])) continue;
          if (data['station'] == '*pass') {
            line['out'] = data['done'] != false;
            line['out_ms'] = at;
            continue;
          }
          if (!(line['stations'] as List).contains(data['station'])) continue;
          final said = {...(line['made'] as List? ?? const [])};
          data['done'] == false ? said.remove(data['station']) : said.add(data['station']);
          line['made'] = said.toList();
          line['done_ms'] = at;
        }
      }
      // Ready by itself: the mark that leaves nothing of a to-go order to pack marks it Ready, and it is off
      // every screen of the kitchen, the last ones too
      final its = [
        for (final ticket in kitchen ?? const <Map<String, dynamic>>[])
          if (ticket['order_id'] == orderId) ticket,
      ];
      if (kitchenMinutes['marks_ready'] == true &&
          data['done'] != false &&
          its.isNotEmpty &&
          its.every((ticket) => ticket['to_go'] == true) &&
          its.every((ticket) => (ticket['lines'] as List).cast<Map<String, dynamic>>().every(_packed))) {
        kitchen!.removeWhere((ticket) => ticket['order_id'] == orderId);
        kitchenReadied.add(orderId);
      }
    }
  }

  /// The orders whose pack sheet was printed (`POST /orders/{id}/pack-sheet`); null is a hub older than pack
  /// sheets (404), and [refusePack] a reason to refuse the next with.
  List<String>? packSheets = [];
  String? refusePack;

  /// The labels that were printed for the bags of a to-go order (`POST /orders/{id}/bag-labels`): the order
  /// and how many bags; null is a hub older than labels (404), and [refuseLabels] a reason to refuse the
  /// next with.
  List<(String, Object?)>? bagLabels = [];
  String? refuseLabels;

  /// Every audit photo a terminal sent (`POST /events/photos`).
  final photosPut = <Map<String, dynamic>>[];
  Map<String, dynamic>? rules;

  /// Face sign-in: how the hub stands (`GET /faces/status`), the location's switch, what it answers to each
  /// frame (in order, the last one repeating), the staff it lists for a manager, what it answers to each
  /// enrollment view (in order, the last one repeating), and what it received.
  Map<String, dynamic> faceStatus = {
    'enabled': false,
    'ready': false,
    'active': false,
    'enrolled': 0,
    'model': null,
    'error': null,
  };
  Map<String, dynamic> facesSetting = {'enabled': false};
  List<Map<String, dynamic>> faceAnswers = [];
  final frames = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> staffList = [];
  List<Map<String, dynamic>> enrollAnswers = [];

  /// Tags: whose each id is (`POST /signin` with `tag_uid`), the ids a manager gave people, and the id
  /// another person already has (a 409 on giving it again).
  Map<String, Map<String, dynamic>> tags = {};

  /// While set, the hub has locked tag sign-in for so many seconds (too many wrong tags): 423 `locked`.
  int? tagsLockedFor;
  final tagged = <(String, String)>[]; // (staff id, tag id) per PUT
  final tagsForgotten = <String>[];
  String? tagTakenBy;
  Map<String, dynamic> handsFree = {'switch': true, 'away_seconds': 60};

  /// Printers: the setting it keeps (`GET/PUT /settings/printers`), the token the last save carried, a reason
  /// to refuse the next save with, the stations it lists (`GET /print/stations`), what a scan finds, what it
  /// says about an address, and the test prints asked for.
  Map<String, dynamic> printers = {'printers': [], 'takeout_station': 'takeout', 'source': 'none'};
  String? printersAuth;
  String? refusePrinters;

  /// The print log (`GET /print/log`, `GET /print/log/paper`, `POST /print/log/reprint`): the prints it has,
  /// newest first, and the paper of each by its job; null is a hub older than the log (404). [printLogAsks] is
  /// what each read of the log asked for, [paperAsks] the jobs whose paper was read, [reprints] what was
  /// asked to be printed again, with the token each carried in [printLogAuth]. [logPrinters] are the printers
  /// it names for a reprint, and [refuseReprint] the words it refuses the next one with (409).
  /// [printLogTypes] are the types it reads its log by (`type`), and it searches it (`q`): in a print's
  /// title, its printer and who asked for it, then on the lines of its paper, which it then says (`found`).
  /// Null is a hub from before both: it says no `types` and reads neither. While [papersHeld] is set no
  /// paper goes out until a test completes it; [papersAtOnce] is the most papers that were ever being
  /// asked for at the same time.
  List<Map<String, dynamic>>? printLog = [];
  List<String>? printLogTypes = ['kitchen', 'bar', 'bill', 'reprint', 'other'];
  final papers = <String, List<List<Map<String, dynamic>>>>{};
  List<Map<String, dynamic>> logPrinters = [];
  final printLogAsks = <Map<String, String>>[];
  final paperAsks = <String>[];
  Completer<void>? papersHeld;
  int papersAtOnce = 0;
  int _papersOut = 0;
  final reprints = <Map<String, dynamic>>[];
  String? printLogAuth;
  String? refuseReprint;

  /// The types the log lists a print under, as the hub works them out.
  static Set<String> _printTypes(Map<String, dynamic> p) {
    final places = [for (final place in p['places'] as List? ?? const []) '$place'];
    return {
      if ((p['sort'] ?? 'ticket') == 'ticket' && places.isNotEmpty)
        ...places
      else
        p['sort'] == 'bill' ? 'bill' : 'other',
      if ('${p['reprint_of'] ?? ''}'.isNotEmpty) 'reprint',
    };
  }

  /// Where a search finds its words in a print: nothing to show when its own line has them, the line of
  /// its paper when that does, null when neither.
  String? _printFound(Map<String, dynamic> p, String q) {
    final about = [p['title'], p['name'], p['by']].join(' ').toLowerCase();
    if (about.contains(q)) return '';
    for (final page in papers[p['job_id']] ?? const <List<Map<String, dynamic>>>[]) {
      for (final step in page) {
        final wrote = step['k'] == 'cols' ? '${step['left']}  ${step['right']}' : '${step['text'] ?? ''}';
        final said = wrote.trim().split(RegExp(r'\s+')).join(' '); // a line of the paper, one space between words
        if (said.toLowerCase().contains(q)) return said;
      }
    }
    return null;
  }

  /// What the tickets say beyond their dishes (`GET/PUT /settings/tickets`), the token the last save carried
  /// and a reason to refuse the next save with. Null is a hub older than the setting (404); one with no `paid`
  /// is a hub older than PAID / NOT PAID on the takeout ticket, and one with no `moved` is older than the
  /// MOVED slip a kitchen gets when a table moves.
  Map<String, dynamic>? ticketWords = {'numbered': true, 'also_at': true, 'paid': true, 'moved': true};
  String? ticketWordsAuth;
  String? refuseTicketWords;

  /// The stations each screen prints no ticket at (`GET/PUT /settings/ticket_skips`), the token the last save
  /// carried and a reason to refuse the next save with. Null is a hub older than the setting (404). Like the
  /// hub, it drops a screen saved with no station.
  Map<String, dynamic>? ticketSkips = {'screens': <Map<String, dynamic>>[]};
  String? ticketSkipsAuth;
  String? refuseTicketSkips;

  /// The guest's bill (`GET/PUT /settings/bill`): the setting with the printers by name; null is a hub older
  /// than the bill (404). The token the last save or sample carried, a reason to refuse the next one with,
  /// the bills asked for (order id, the printer the screen asked for or null) and the samples tried. A
  /// bill may be asked for one check of a split table ([billChecks], null for the whole table), and the
  /// hub answers how many bills went: one for each check its [check] lists, when none was asked for.
  Map<String, dynamic>? bill = {
    'printer': null,
    'header': <String>[],
    'footer': ['Thank you!'],
    'printers': [
      {'id': 'p1', 'name': 'Takeout'},
      {'id': 'p2', 'name': 'Bar'},
    ],
    'prints_at': 'p1',
    'usual': 'p1',
  };
  String? billAuth;
  String? refuseBill;

  /// What the restaurant says of itself (`GET/PUT /settings/restaurant`): its details, and `saved` once a
  /// manager saved them; null is a hub older than them (404), which heads a bill with the bill's own lines.
  /// The token the last save carried, a reason to refuse the next one with, and what each save sent. While
  /// it says nothing, a layout's sample speaks of a made-up restaurant, as the hub's does.
  Map<String, dynamic>? restaurant = {
    'name': '',
    'address': <String>[],
    'phone': '',
    'fax': '',
    'email': '',
    'website': '',
    'hours': <String>[],
    'saved': false,
  };
  String? restaurantAuth;
  String? refuseRestaurant;
  final restaurantSaves = <Map<String, dynamic>>[];

  /// What a layout's sample says of the restaurant: its own details once it has any, else made-up ones.
  Map<String, dynamic>? get sampledRestaurant {
    final own = restaurant;
    if (own == null) return null;
    final said = RestaurantDetails.fromJson(own);
    return said.isEmpty
        ? {...RestaurantDetails.sample.toJson(), 'made_up': true}
        : {...said.toJson(), 'made_up': false};
  }

  final bills = <(String, String?)>[];
  final billChecks = <int?>[];
  final billSamples = <Map<String, dynamic>>[];

  Map<String, dynamic>? printLayouts = defaultPrintLayouts();

  /// Whether the hub prints the scale of ten sizes and makes a line tall or wide; false is a hub from before
  /// them, which takes six sizes and lists no scale.
  bool textScale = true;
  String? printLayoutsAuth;
  String? refusePrintLayouts;
  final layoutSamples = <Map<String, dynamic>>[];

  /// The layouts a hub starts with. [dishLanguages] false is a hub from before a dish had a ticket name in
  /// each language: its Dishes fields have no switch for either, and no choice of how to arrange the two.
  /// [dishArrangement] false is a hub that has the two switches and not yet those choices.
  static Map<String, dynamic> defaultPrintLayouts({bool dishLanguages = true, bool dishArrangement = true}) {
    Map<String, dynamic> dishOptions() => {
      if (dishLanguages) ...{'show_english': true, 'show_chinese': true},
      if (dishLanguages && dishArrangement) ...{'names_stacked': false, 'english_first': false},
      'show_seats': true,
      'show_modifiers': true,
      'show_notes': true,
      'mod_size': 'normal',
    };

    Map<String, dynamic> fEl(
      String field, {
      bool enabled = true,
      String size = 'normal',
      bool bold = false,
      bool invert = false,
      String align = 'left',
      Map<String, dynamic>? options,
    }) => {
      'id': 'field:$field',
      'kind': 'field',
      'field': field,
      'enabled': enabled,
      'size': size,
      'bold': bold,
      'invert': invert,
      'align': align,
      'options': ?options,
    };

    Map<String, dynamic> gRow(String id, List<(Map<String, dynamic>, int)> cols) => {
      'id': id,
      'kind': 'grid_row',
      'enabled': true,
      'border': 'none',
      'valign': 'top',
      'gap': 16,
      'padding': 6,
      'collapse_empty': true,
      'cells': [
        for (final (i, (el, flex)) in cols.indexed)
          {
            'id': '$id-c${i + 1}',
            'flex': flex,
            'invert': false,
            'elements': [el],
          },
      ],
    };

    List<Map<String, dynamic>> ticketEls() => [
      fEl('station_header', size: 'large', bold: true, align: 'center'),
      gRow('grid:ticket_meta', [
        (fEl('ticket_number'), 3),
        (fEl('order_type'), 5),
        (fEl('ticket_time', align: 'right'), 4),
      ]),
      gRow('grid:order_banner', [
        (fEl('order_number', size: 'large', bold: true), 4),
        (fEl('customer_name', size: 'large', bold: true), 8),
      ]),
      gRow('grid:table_channel', [
        (fEl('table_name', bold: true), 4),
        (fEl('guest_count', bold: true), 4),
        (fEl('channel', bold: true), 4),
      ]),
      fEl('delivery_address', enabled: false, bold: true),
      fEl('customer_phone', enabled: false, bold: true, options: {'show_label': true}),
      fEl('delivery_note', enabled: false, bold: true),
      fEl('server'),
      fEl('course'),
      fEl('top_rule', options: {'style': 'dashed'}),
      fEl('allergies', size: 'large', bold: true, invert: true, align: 'center'),
      fEl('dishes', size: 'large', options: dishOptions()),
      fEl('bottom_rule', options: {'style': 'dashed'}),
      gRow('grid:footer_stamp', [(fEl('order_id_stamp'), 5), (fEl('print_timestamp', align: 'right'), 7)]),
    ];

    List<Map<String, dynamic>> billEls() => [
      fEl('restaurant_name', size: 'large', bold: true, align: 'center'),
      fEl('restaurant_address', align: 'center'),
      fEl('restaurant_phone', align: 'center', options: {'show_label': false}),
      fEl('restaurant_fax', enabled: false, align: 'center', options: {'show_label': true}),
      fEl('restaurant_email', enabled: false, align: 'center'),
      fEl('restaurant_website', enabled: false, align: 'center'),
      fEl('restaurant_hours', enabled: false, align: 'center'),
      fEl('header_rule', options: {'style': 'dashed'}),
      gRow('grid:order_info', [
        (fEl('table_order', bold: true), 4),
        (fEl('guests_customer', bold: true), 5),
        (fEl('check_time', bold: true, align: 'right'), 3),
      ]),
      gRow('grid:server_date', [(fEl('channel'), 3), (fEl('server'), 5), (fEl('check_date', align: 'right'), 4)]),
      fEl('split_note'),
      fEl('delivery_banner', size: 'large', bold: true, options: {'top_divider': true}),
      fEl('delivery_address', bold: true),
      fEl('customer_phone', bold: true, options: {'show_label': true, 'all_orders': false}),
      fEl('delivery_note', bold: true),
      fEl('items_rule', options: {'style': 'dashed'}),
      fEl('items', options: {'show_modifiers': true, 'show_discounts': true, 'mod_size': 'normal'}),
      fEl('totals_rule', options: {'style': 'dashed'}),
      fEl('subtotal'),
      fEl('discounts'),
      fEl('service_charges'),
      fEl('tax'),
      fEl('total_rule', options: {'style': 'dashed'}),
      fEl('total', size: 'large', bold: true),
      fEl('payments'),
      fEl('amount_due', size: 'large', bold: true, align: 'center'),
      fEl('footer', align: 'center'),
      gRow('grid:footer_stamp', [(fEl('order_id_stamp'), 5), (fEl('print_timestamp', align: 'right'), 7)]),
    ];

    List<Map<String, dynamic>> defs() => [
      {
        'id': 'ticket-takeout',
        'name': 'To-go & bag ticket',
        'doc_type': 'ticket',
        'enabled': true,
        'is_default': false,
        'paper_width': '80mm',
        'match': {
          'order_types': ['takeout', 'catering'],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': true,
          'payment_state': 'any',
        },
        'elements': ticketEls(),
      },
      {
        'id': 'ticket-default',
        'name': 'Kitchen ticket',
        'doc_type': 'ticket',
        'enabled': true,
        'is_default': true,
        'paper_width': '80mm',
        'match': {
          'order_types': <String>[],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': null,
          'payment_state': 'any',
        },
        'elements': ticketEls(),
      },
      {
        'id': 'bill-receipt',
        'name': 'Paid receipt',
        'doc_type': 'bill',
        'enabled': true,
        'is_default': false,
        'paper_width': '80mm',
        'match': {
          'order_types': <String>[],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': null,
          'payment_state': 'paid',
        },
        'elements': billEls(),
      },
      {
        'id': 'bill-default',
        'name': 'Guest bill',
        'doc_type': 'bill',
        'enabled': true,
        'is_default': true,
        'paper_width': '80mm',
        'match': {
          'order_types': <String>[],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': null,
          'payment_state': 'any',
        },
        'elements': billEls(),
      },
      {
        'id': 'pack-default',
        'name': 'Pack sheet',
        'doc_type': 'pack',
        'enabled': true,
        'is_default': true,
        'paper_width': '80mm',
        'match': {
          'order_types': <String>[],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': null,
          'payment_state': 'any',
        },
        'elements': [
          fEl('pack_header', size: 'large', bold: true, align: 'center'),
          gRow('grid:customer_banner', [
            (fEl('order_number', size: 'large', bold: true), 4),
            (fEl('customer_name', size: 'large', bold: true), 8),
          ]),
          fEl('promised_time', bold: true),
          fEl('handover_mode', size: 'large', bold: true),
          fEl('delivery_address', bold: true),
          gRow('grid:contact_guests', [
            (fEl('channel', bold: true), 4),
            (fEl('guest_count', bold: true), 4),
            (fEl('customer_phone', bold: true, align: 'right', options: {'show_label': false}), 4),
          ]),
          fEl('dishes', size: 'large', options: dishOptions()),
          fEl('packed_by'),
          fEl('checked_by'),
          gRow('grid:footer_stamp', [(fEl('order_id_stamp'), 5), (fEl('print_timestamp', align: 'right'), 7)]),
        ],
      },
      {
        'id': 'labels-default',
        'name': 'Bag labels',
        'doc_type': 'labels',
        'enabled': true,
        'is_default': true,
        'paper_width': '80mm',
        'match': {
          'order_types': <String>[],
          'stations': <String>[],
          'ticket_kinds': <String>[],
          'bag_copy': null,
          'payment_state': 'any',
        },
        'elements': [
          gRow('grid:order_customer', [
            (fEl('order_number', size: 'large', bold: true), 4),
            (fEl('customer_name', size: 'large', bold: true), 8),
          ]),
          fEl('bag_index', size: 'large', bold: true, invert: true, align: 'center'),
          fEl('delivery_badge', size: 'large', bold: true),
          fEl('delivery_address', enabled: false, bold: true),
          fEl('customer_phone', enabled: false, bold: true, options: {'show_label': true}),
          gRow('grid:footer_stamp', [(fEl('order_id_stamp'), 5), (fEl('print_timestamp', align: 'right'), 7)]),
        ],
      },
    ];

    Map<String, dynamic> fSpec(
      String field,
      String label,
      String about, {
      String size = 'normal',
      bool bold = false,
      bool invert = false,
      String align = 'left',
      bool defaultEnabled = true,
      Map<String, dynamic>? options,
    }) => {
      'field': field,
      'label': label,
      'about': about,
      'size': size,
      'bold': bold,
      if (invert) 'invert': true,
      'align': align,
      if (!defaultEnabled) 'default_enabled': false,
      'options': ?options,
    };

    return {
      'profiles': defs(),
      'logos': <Map<String, dynamic>>[],
      'printers': [
        {'id': 'p1', 'name': 'Takeout'},
        {'id': 'p2', 'name': 'Bar'},
      ],
      'stations': [
        {'code': 'wok1', 'name': 'Wok 1'},
        {'code': 'bar', 'name': 'Bar'},
        {'code': 'takeout', 'name': 'Takeout'},
      ],
      'catalog': {
        'fields': {
          'ticket': [
            fSpec(
              'station_header',
              'Station & ticket type',
              'Station heading',
              size: 'large',
              bold: true,
              align: 'center',
            ),
            fSpec('ticket_number', 'Ticket #', '#3412'),
            fSpec('order_type', 'Order type', 'dine in / takeout / delivery'),
            fSpec('ticket_time', 'Sent time', '6:42 PM', align: 'right'),
            fSpec('order_number', 'Order #', '#42', size: 'large', bold: true),
            fSpec('customer_name', 'Customer / tab name', 'LINDA P.', size: 'large', bold: true),
            fSpec('table_name', 'Table', 'Table 12', bold: true),
            fSpec('guest_count', 'Guest count', '4 guests', bold: true),
            fSpec('channel', 'Order channel', 'Online / Phone', bold: true),
            fSpec('delivery_address', 'Delivery address', 'Customer street address', bold: true, defaultEnabled: false),
            fSpec(
              'customer_phone',
              'Customer phone',
              'Customer phone number',
              bold: true,
              defaultEnabled: false,
              options: {'show_label': true},
            ),
            fSpec('delivery_note', 'Delivery / driver note', 'Driver note', bold: true, defaultEnabled: false),
            fSpec('server', 'Server name', 'Server Amy'),
            fSpec('course', 'Course', 'Course: Entrees'),
            fSpec('top_rule', 'Header divider', 'Rule above the dishes', options: {'style': 'dashed'}),
            fSpec(
              'allergies',
              'Allergy alert block',
              'Allergies',
              size: 'large',
              bold: true,
              invert: true,
              align: 'center',
            ),
            fSpec('dishes', 'Dishes, choices & notes', 'Dishes', size: 'large', options: dishOptions()),
            fSpec('bottom_rule', 'Footer divider', 'Rule below the dishes', options: {'style': 'dashed'}),
            fSpec('order_id_stamp', 'Short order ID', '8-char ID'),
            fSpec('print_timestamp', 'Print timestamp', 'Timestamp', align: 'right'),
          ],
          'bill': [
            fSpec('restaurant_name', 'Restaurant name', 'Top heading line', size: 'large', bold: true, align: 'center'),
            fSpec(
              'restaurant_address',
              'Restaurant address',
              'Its address, a line each, from Restaurant details',
              align: 'center',
            ),
            fSpec(
              'restaurant_phone',
              'Restaurant phone',
              'Its phone number, from Restaurant details',
              align: 'center',
              options: {'show_label': false},
            ),
            fSpec(
              'restaurant_fax',
              'Restaurant fax',
              'Its fax number, from Restaurant details',
              align: 'center',
              defaultEnabled: false,
              options: {'show_label': true},
            ),
            fSpec(
              'restaurant_email',
              'Restaurant email',
              'Its email address, from Restaurant details',
              align: 'center',
              defaultEnabled: false,
            ),
            fSpec(
              'restaurant_website',
              'Restaurant website',
              'Its website, from Restaurant details',
              align: 'center',
              defaultEnabled: false,
            ),
            fSpec(
              'restaurant_hours',
              'Restaurant hours',
              'When it is open, a line each, from Restaurant details',
              align: 'center',
              defaultEnabled: false,
            ),
            fSpec('header_rule', 'Header divider', 'Rule below heading', options: {'style': 'dashed'}),
            fSpec('table_order', 'Table / order #', 'Table 12 / Order #88', bold: true),
            fSpec('guests_customer', 'Guests / customer', '4 guests / Marcus Chen', bold: true),
            fSpec('check_time', 'Check time', '6:42 PM', bold: true, align: 'right'),
            fSpec('channel', 'Order channel', 'Phone / Online'),
            fSpec('server', 'Server name', 'Server Amy'),
            fSpec('check_date', 'Check date', 'Dec 2, 2026', align: 'right'),
            fSpec('split_note', 'Split check note', 'Check 1 of 2'),
            fSpec(
              'delivery_banner',
              'Delivery heading',
              'DELIVERY',
              size: 'large',
              bold: true,
              options: {'top_divider': true},
            ),
            fSpec('delivery_address', 'Delivery address', 'Customer street address', bold: true),
            fSpec(
              'customer_phone',
              'Customer phone',
              'Customer phone number',
              bold: true,
              options: {'show_label': true, 'all_orders': false},
            ),
            fSpec('delivery_note', 'Delivery / driver note', 'Driver note', bold: true),
            fSpec('items_rule', 'Top divider', 'Rule', options: {'style': 'dashed'}),
            fSpec(
              'items',
              'Itemized dishes & prices',
              'Dishes',
              options: {'show_modifiers': true, 'show_discounts': true, 'mod_size': 'normal'},
            ),
            fSpec('totals_rule', 'Subtotal divider', 'Rule', options: {'style': 'dashed'}),
            fSpec('subtotal', 'Subtotal', 'Subtotal'),
            fSpec('discounts', 'Discounts & comps', 'Discounts'),
            fSpec('service_charges', 'Service & delivery charges', 'Service & delivery fees'),
            fSpec('tax', 'Sales tax', 'Sales tax'),
            fSpec('total_rule', 'Total divider', 'Rule', options: {'style': 'dashed'}),
            fSpec('total', 'Total', 'TOTAL', size: 'large', bold: true),
            fSpec('payments', 'Payments & change', 'Paid tenders'),
            fSpec(
              'amount_due',
              'Balance due / paid status',
              'DUE or PAID IN FULL',
              size: 'large',
              bold: true,
              align: 'center',
            ),
            fSpec('footer', 'Closing lines', 'Thank you!', align: 'center'),
            fSpec('order_id_stamp', 'Short order ID', '8-char ID'),
            fSpec('print_timestamp', 'Print timestamp', 'Timestamp', align: 'right'),
          ],
          'pack': [
            fSpec('pack_header', 'PACK SHEET heading', 'PACK SHEET', size: 'large', bold: true, align: 'center'),
            fSpec('order_number', 'Order #', '#54', size: 'large', bold: true),
            fSpec('customer_name', 'Customer name', 'HARBOR TECH OFFICE', size: 'large', bold: true),
            fSpec('promised_time', 'Promised event time', 'FOR 12:00 PM', bold: true),
            fSpec('handover_mode', 'Pickup / delivery mode', 'DELIVERY', size: 'large', bold: true),
            fSpec('delivery_address', 'Delivery address', 'Address', bold: true),
            fSpec('channel', 'Order channel', 'Catering', bold: true),
            fSpec('guest_count', 'Guest count', '18 guests', bold: true),
            fSpec(
              'customer_phone',
              'Customer phone',
              'Phone',
              bold: true,
              align: 'right',
              options: {'show_label': false},
            ),
            fSpec('dishes', 'Dish checklist', 'Dishes', size: 'large', options: dishOptions()),
            fSpec('packed_by', 'Packed by line', 'Packed by'),
            fSpec('checked_by', 'Checked by line', 'Checked by'),
            fSpec('order_id_stamp', 'Short order ID', '8-char ID'),
            fSpec('print_timestamp', 'Print timestamp', 'Timestamp', align: 'right'),
          ],
          'labels': [
            fSpec('order_number', 'Order #', '#42', size: 'large', bold: true),
            fSpec('customer_name', 'Customer name', 'LINDA P.', size: 'large', bold: true),
            fSpec('bag_index', 'Bag counter', 'BAG 1 OF 2', size: 'large', bold: true, invert: true, align: 'center'),
            fSpec('delivery_badge', 'Delivery badge', 'DELIVERY', size: 'large', bold: true),
            fSpec('delivery_address', 'Delivery address', 'Address', bold: true, defaultEnabled: false),
            fSpec(
              'customer_phone',
              'Customer phone',
              'Phone',
              bold: true,
              defaultEnabled: false,
              options: {'show_label': true},
            ),
            fSpec('order_id_stamp', 'Short order ID', '8-char ID'),
            fSpec('print_timestamp', 'Print timestamp', 'Timestamp', align: 'right'),
          ],
        },
        'placeholders': [
          {'token': '{address}', 'label': 'Delivery address', 'about': 'Customer street address'},
          {'token': '{maps_url}', 'label': 'Delivery Maps link', 'about': 'Maps URL'},
          {'token': '{phone}', 'label': 'Customer phone', 'about': 'Customer phone'},
          {'token': '{delivery_note}', 'label': 'Delivery / driver note', 'about': 'Driver note'},
          {'token': '{order_no}', 'label': 'Order #', 'about': 'Order number'},
          {'token': '{table}', 'label': 'Table', 'about': 'Table'},
          {'token': '{total}', 'label': 'Total', 'about': 'Total'},
          {'token': '{due}', 'label': 'Due', 'about': 'Due'},
          {'token': '{location}', 'label': 'Restaurant name', 'about': 'Its name'},
          {'token': '{restaurant_phone}', 'label': 'Restaurant phone', 'about': 'Its phone number'},
          {'token': '{restaurant_hours}', 'label': 'Restaurant hours', 'about': 'When it is open, a line each'},
        ],
      },
      'defaults': defs(),
    };
  }

  static Map<String, dynamic> _stepToJson(PaperStep step) => switch (step.kind) {
    'paper' => {'k': 'paper', 'cols': step.columns},
    'line' => {
      'k': 'line',
      'text': step.text,
      if (step.bold) 'bold': true,
      if (step.big) 'big': true,
      if (step.center) 'center': true,
      if (step.invert) 'invert': true,
      if (step.size != null) 'size': step.size,
      if (step.align != null) 'align': step.align,
    },
    'cols' => {
      'k': 'cols',
      'left': step.text,
      'right': step.right,
      if (step.bold) 'bold': true,
      if (step.big) 'big': true,
      if (step.invert) 'invert': true,
      if (step.size != null) 'size': step.size,
    },
    'rule' => {'k': 'rule', 'style': step.ruleStyle},
    'feed' => {'k': 'feed', 'n': step.count},
    'barcode' => {
      'k': 'barcode',
      'sym': step.sym,
      'data': step.text,
      'size': step.graphicSize,
      if (step.align != null) 'align': step.align,
      'w': step.gridWidth,
      'h': step.gridHeight,
      'bits': step.bits,
    },
    'bitmap' => {
      'k': 'bitmap',
      'size': step.graphicSize,
      if (step.align != null) 'align': step.align,
      'w': step.gridWidth,
      'h': step.gridHeight,
      'bits': step.bits,
    },
    'grid' => {
      'k': 'grid',
      if (step.border != 'none') 'border': step.border,
      if (step.valign != 'top') 'valign': step.valign,
      if (step.gap != 16) 'gap': step.gap,
      if (step.padding != 6) 'padding': step.padding,
      'cells': [
        for (final c in step.cells)
          {
            'flex': c.flex,
            if (c.invert) 'invert': true,
            'steps': [for (final s in c.steps) _stepToJson(s)],
          },
      ],
    },
    'box' => {
      'k': 'box',
      if (step.ruleStyle != 'solid') 'style': step.ruleStyle,
      if (step.margin != 12) 'margin': step.margin,
      if (step.padding != 12) 'padding': step.padding,
      if (step.invert) 'invert': true,
      'steps': [for (final s in step.steps) _stepToJson(s)],
    },
    _ => {'k': step.kind},
  };

  /// The name of the printer a bill comes out of: the one asked for when it is there, else the location's.
  Map<String, dynamic> _billAt(String? asked) {
    final printers = (bill!['printers'] as List).cast<Map<String, dynamic>>();
    Map<String, dynamic>? named(Object? id) => printers.where((p) => p['id'] == id).firstOrNull;
    return named(asked) ?? named(bill!['printer']) ?? named(bill!['usual']) ?? {'id': '', 'name': ''};
  }

  Map<String, dynamic> stations = {'stations': [], 'missing': [], 'takeout_station': 'takeout'};
  List<Map<String, dynamic>> found = [];
  Map<String, dynamic> identity = {'reachable': false};
  final scans = <Map<String, dynamic>>[];
  final identified = <String>[]; // the addresses `/print/identify` was asked about, in order
  final testPrints = <String>[];
  final enrolled = <(String, bool)>[]; // (staff id, replace) per view posted
  final forgotten = <String>[];
  String? faceAuth; // the token the last manager call about faces carried
  bool faces = true; // false: an older hub, which has none of the face calls

  static final _ops = RegExp(r'^/orders/([^/]+)/ops$');
  static final _prefs = RegExp(r'^/staff/([^/]+)/preferences$');
  static final _samples = RegExp(r'^/admin/staff/([^/]+)/face/samples$');
  static final _face = RegExp(r'^/admin/staff/([^/]+)/face$');
  static final _tag = RegExp(r'^/admin/staff/([^/]+)/tag$');
  static final _check = RegExp(r'^/orders/([^/]+)/check$');
  static final _bill = RegExp(r'^/orders/([^/]+)/bill$');
  static final _pack = RegExp(r'^/orders/([^/]+)/pack-sheet$');
  static final _labels = RegExp(r'^/orders/([^/]+)/bag-labels$');
  static final _order = RegExp(r'^/orders/([^/]+)$');
  static final _tableTags = RegExp(r'^/orders/([^/]+)/tags$');
  static final _seatedOn = RegExp(r'^/orders/([^/]+)/seated$');
  static final _payerOf = RegExp(r'^/orders/([^/]+)/payer$');
  static final _spendOn = RegExp(r'^/orders/([^/]+)/points$');

  /// Who sits on the check [id], as the hub answers it.
  Map<String, dynamic> _whoSits(String id) {
    List<String> carried(Map<String, dynamic> row) => [...?ringTags?[phoneDigits(row['phone'] as String?)]];
    String from(Map<String, dynamic> row) => row.containsKey('seated_table') ? 'reservation' : 'waitlist';
    final sat = [
      for (final row in [...?bookings, ...?parties])
        if (row['seated_ms'] != null && row['order_id'] == id) row,
    ]..sort((a, b) => (a['seated_ms'] as int).compareTo(b['seated_ms'] as int));
    final all = <String, String>{};
    for (final row in sat) {
      for (final tag in carried(row)) {
        all.putIfAbsent(tag.toLowerCase(), () => tag);
      }
    }
    return {
      'order_id': id,
      'parties': [
        for (final row in sat)
          {
            'from': from(row),
            'name': row['name'],
            'size': row['size'],
            'note': row['note'],
            'tags': carried(row),
            if (payerCall) ...{
              'key': '${from(row)}:${row['id']}',
              'listed': phoneDigits(row['phone'] as String?).length >= customerDigits,
              'pays': payers[id] == '${from(row)}:${row['id']}',
            },
            // a count where a rate was ever set and the party left a number: never the number itself
            if (guestPoints != null)
              'points': phoneDigits(row['phone'] as String?).length >= customerDigits
                  ? guestPoints![phoneDigits(row['phone'] as String?)] ?? 0
                  : null,
            // and the bonus that is due them for coming back: a count too
            if (guestBackDue != null) 'back_due': guestBackDue![phoneDigits(row['phone'] as String?)] ?? 0,
            // or, where their number is new, the one for a first visit
            if (guestFirstDue != null) 'first_due': guestFirstDue![phoneDigits(row['phone'] as String?)] ?? 0,
          },
      ],
      'tags': all.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      if (payerCall) 'payer': true,
    };
  }

  static final _history = RegExp(r'^/orders/([^/]+)/history$');
  static final _calls = RegExp(r'^/orders/([^/]+)/calls$');
  static final _callAudio = RegExp(r'^/orders/([^/]+)/calls/([^/]+)/audio$');
  static final _photo = RegExp(r'^/events/photos/([^/]+)$');
  static final _shift = RegExp(r'^/timeclock/shifts/([^/]+)$');

  /// A shift as the hub answers it, with what it comes to counted at [clockNow].
  Map<String, dynamic> _counted(Map<String, dynamic> shift) {
    final paid = timeClock?['breaks_paid'] == true;
    final inMs = shift['in_ms'] as int;
    final outMs = shift['out_ms'] as int?;
    final end = outMs ?? clockNow;
    final breaks = (shift['breaks'] as List? ?? const []).cast<Map<String, dynamic>>();
    final breakMs = breaks.fold<int>(0, (sum, b) => sum + ((b['end_ms'] as int?) ?? end) - (b['start_ms'] as int));
    final removed = shift['removed'] == true;
    final onBreak = outMs == null && breaks.isNotEmpty && breaks.last['end_ms'] == null;
    return {
      'closed_by': '',
      'edited': false,
      'removed': false,
      ...shift,
      'breaks': breaks,
      'state': removed
          ? 'removed'
          : onBreak
          ? 'break'
          : outMs == null
          ? 'in'
          : 'out',
      'unended': shift['closed_by'] == 'system' && !removed,
      'span_ms': end - inMs,
      'break_ms': breakMs,
      'worked_ms': end - inMs - (paid ? 0 : breakMs),
    };
  }

  Map<String, dynamic>? _openOf(String staffId) =>
      shifts.where((s) => s['staff_id'] == staffId && s['out_ms'] == null && s['removed'] != true).firstOrNull;

  /// `POST /timeclock/punch`: who the PIN is, and where they stand after what they asked.
  http.Response _punch(Map<String, dynamic> body) {
    punches.add(body);
    if (timeClock?['enabled'] != true) {
      return json({
        'detail': {'error': 'off', 'message': 'This location does not use the time clock'},
      }, 409);
    }
    final who = _atClock[body['pin']];
    pins.add(body['pin'] as String? ?? '');
    if (who == null) {
      return json({
        'detail': {'error': 'unknown_credential'},
      }, 401);
    }
    final id = who['staff_id']!;
    final action = body['action'] as String? ?? 'state';
    final punchId = body['punch_id'] as String?;
    var shown = _openOf(id);
    http.Response refused(String code, String message) => json({
      'detail': {'error': code, 'message': message},
    }, 409);
    if (action != 'state' && (punchId == null || !_punched.containsKey(punchId))) {
      final open = _openOf(id);
      switch (action) {
        case 'in':
          if (open != null) return refused('already_in', '${who['name']} is already on the clock');
          shown = {'shift_id': 'sh${shifts.length + 1}', ...who, 'in_ms': clockNow, 'out_ms': null, 'breaks': []};
          shifts.add(shown);
        case 'out':
          if (open == null) return refused('not_in', '${who['name']} is not on the clock');
          final breaks = (open['breaks'] as List).cast<Map<String, dynamic>>();
          if (breaks.isNotEmpty && breaks.last['end_ms'] == null) breaks.last['end_ms'] = clockNow;
          open['out_ms'] = clockNow;
          open['closed_by'] = 'self';
        case 'break_start':
          if (open == null) return refused('not_in', '${who['name']} is not on the clock');
          (open['breaks'] as List).add(<String, dynamic>{'start_ms': clockNow, 'end_ms': null});
        case 'break_end':
          if (open == null) return refused('not_in', '${who['name']} is not on the clock');
          final breaks = (open['breaks'] as List).cast<Map<String, dynamic>>();
          if (breaks.isEmpty || breaks.last['end_ms'] != null) {
            return refused('not_on_break', '${who['name']} is not on a break');
          }
          breaks.last['end_ms'] = clockNow;
      }
      if (punchId != null) _punched[punchId] = id;
    }
    final current = _openOf(id);
    final counted = current == null ? null : _counted(current);
    final breaks = (current?['breaks'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    return json({
      'staff': {...who, 'method': 'pin', 'preferences': <String, dynamic>{}},
      'breaks_paid': timeClock?['breaks_paid'] == true,
      'state': counted?['state'] ?? 'out',
      'since_ms': counted == null
          ? null
          : counted['state'] == 'break'
          ? breaks.last['start_ms']
          : current!['in_ms'],
      'now_ms': clockNow,
      'shift': counted ?? (shown == null ? null : _counted(shown)),
      'unended': unended[id] == null ? null : _counted(unended[id]!),
      'punched': action == 'state' ? null : action,
    });
  }

  /// `GET /timeclock/report`: the shifts that began in the time asked for, and what they come to.
  http.Response _clockReport(Uri url) {
    clockAsks.add(url.queryParameters);
    final since = int.parse(url.queryParameters['since']!), until = int.parse(url.queryParameters['until']!);
    final listed = [
      for (final s in shifts)
        if ((s['in_ms'] as int) >= since && (s['in_ms'] as int) < until) _counted(s),
    ];
    final people = <String, Map<String, dynamic>>{};
    for (final s in listed.where((s) => s['removed'] != true)) {
      final person = people.putIfAbsent(
        s['staff_id'] as String,
        () => {
          'staff_id': s['staff_id'],
          'name': s['name'],
          'role': s['role'],
          'worked_ms': 0,
          'break_ms': 0,
          'shifts': 0,
          'unended': 0,
          'open': 0,
        },
      );
      person['worked_ms'] = (person['worked_ms'] as int) + (s['worked_ms'] as int);
      person['break_ms'] = (person['break_ms'] as int) + (s['break_ms'] as int);
      person['shifts'] = (person['shifts'] as int) + 1;
      person['unended'] = (person['unended'] as int) + (s['unended'] == true ? 1 : 0);
      person['open'] = (person['open'] as int) + (s['out_ms'] == null ? 1 : 0);
    }
    return json({
      'since_ms': since,
      'until_ms': until,
      'now_ms': clockNow,
      'breaks_paid': timeClock?['breaks_paid'] == true,
      'on_now': [
        for (final s in shifts)
          if (s['out_ms'] == null && s['removed'] != true) _counted(s),
      ],
      'people': people.values.toList(),
      'worked_ms': people.values.fold<int>(0, (sum, p) => sum + (p['worked_ms'] as int)),
      'break_ms': people.values.fold<int>(0, (sum, p) => sum + (p['break_ms'] as int)),
      'unended': people.values.fold<int>(0, (sum, p) => sum + (p['unended'] as int)),
      'shifts': listed,
      'enabled': timeClock?['enabled'] == true,
      'week_starts': timeClock?['week_starts'] ?? 'mon',
    });
  }

  /// A manager's add (`POST /timeclock/shifts`), correction (`PUT`) or removal (`DELETE`) of a shift.
  http.Response _changeShift(http.Request request, String? shiftId) {
    clockAuth = request.headers['authorization'];
    final body = request.method == 'DELETE'
        ? <String, dynamic>{...request.url.queryParameters}
        : jsonDecode(request.body) as Map<String, dynamic>;
    shiftChanges.add((request.method, request.url.path, body));
    final refusal = refuseShift;
    if (refusal != null) {
      return json({
        'detail': {'error': refusal.$1, 'message': refusal.$2},
      }, refusal.$1.startsWith('bad_') ? 422 : 409);
    }
    if ((body['reason'] as String? ?? '').trim().isEmpty) {
      return json({
        'detail': {'error': 'reason_needed', 'message': 'Say why: the log keeps it with the change'},
      }, 409);
    }
    final entry = {
      'entry_id': 'e${shiftChanges.length}',
      'at_ms': clockNow,
      'by_id': 's3',
      'by': 'Mike',
      'device': body['device'] ?? '',
      'reason': body['reason'],
    };
    Map<String, dynamic> times(Map<String, dynamic> of) => {
      'in_ms': of['in_ms'],
      'out_ms': of['out_ms'],
      'breaks': of['breaks'] ?? [],
    };
    if (shiftId == null) {
      final who = (roster ?? const []).where((s) => s['staff_id'] == body['staff_id']).firstOrNull;
      if (who == null) {
        return json({
          'detail': {'error': 'unknown_staff', 'message': 'Nobody on the staff has that id'},
        }, 404);
      }
      final shift = <String, dynamic>{
        'shift_id': 'sh${shifts.length + 1}',
        'staff_id': who['staff_id'],
        'name': who['name'],
        'role': who['role'],
        ...times(body),
        'closed_by': body['out_ms'] == null ? '' : 'manager',
        'edited': true,
        'log': [
          {...entry, 'action': 'add', 'before': null, 'after': times(body)},
        ],
      };
      shifts.add(shift);
      return json(_counted(shift));
    }
    final shift = shifts.where((s) => s['shift_id'] == shiftId).firstOrNull;
    if (shift == null) {
      return json({
        'detail': {'error': 'unknown_shift', 'message': 'No such shift'},
      }, 404);
    }
    final before = times(shift);
    final log = [...(shift['log'] as List? ?? const [])];
    if (request.method == 'DELETE') {
      shift['removed'] = true;
      shift['out_ms'] ??= clockNow;
      log.add({...entry, 'action': 'remove', 'before': before, 'after': null});
    } else {
      shift.addAll(times(body));
      shift['closed_by'] = body['out_ms'] == null ? '' : 'manager';
      log.add({...entry, 'action': 'edit', 'before': before, 'after': times(body)});
    }
    shift['edited'] = true;
    shift['log'] = log;
    return json(_counted(shift));
  }

  /// Every request that reached the hub, as `METHOD path?query`, and how many of its reads it answered with
  /// "nothing new" (304).
  final requests = <String>[];
  int unchanged = 0;

  /// Whether the hub names its answers (an `ETag` on every read, 304 for a read the terminal already has),
  /// as hubs do since 2026-11-12. Off, it is an older hub: every read comes in full.
  bool namesAnswers = true;

  /// The price at which it sells every dish of a check that a screen opened. With one it keeps such a check, as a real
  /// hub does, and numbers it where it is to go (No. 62); null, for a test that looks at what was sent alone, it has no
  /// such order.
  String? sellsNewAt;

  /// What becomes of the body of an answer, by its path, before it goes out: a test's own numbers in what this hub
  /// says anyway.
  String Function(String path, String body)? retold;

  /// What the check of the order [id] says where a test gave none: every dish on it, as a real hub lists them, at the
  /// price the order carries for it (one without a price at 0.00), and what they come to with the tax.
  Map<String, dynamic> _addedUp(String id) {
    final order = orders.where((order) => order['order_id'] == id).firstOrNull;
    int cents(Object? price) => (double.parse('${price ?? 0}') * 100).round();
    String said(int cents) => (cents / 100).toStringAsFixed(2);
    var subtotal = 0;
    final lines = [
      for (final MapEntry(key: id, value: line as Map) in ((order?['lines'] as Map?) ?? const {}).entries)
        if (line case {'item': final String name} when (line['status'] ?? 'active') == 'active')
          () {
            final priced = line['priced'] as Map? ?? const {}, qty = line['qty'] as int? ?? 1;
            final total = cents(priced['unit_price']) * qty;
            subtotal += total;
            return {
              'line_id': id,
              'name': priced['name'] ?? name,
              'qty': qty,
              'seat': line['seat'],
              'unit_price': priced['unit_price'] ?? '0',
              'total': said(total),
              'modifiers': priced['modifiers'] ?? const <Object>[],
              'tax_class': priced['tax_class'],
            };
          }(),
    ];
    final tax = (subtotal * 7 / 100).round(), total = subtotal + tax;
    final payments = [
      for (final MapEntry(key: id, value: payment as Map) in ((order?['payments'] as Map?) ?? const {}).entries)
        {'payment_id': id, ...payment},
    ];
    final paid = payments.fold(0, (sum, payment) => sum + cents(payment['amount']));
    return {
      'lines': lines,
      'subtotal': said(subtotal),
      'tax_rate_pct': '7.00',
      'tax': said(tax),
      'total': said(total),
      'payments': payments,
      'paid': said(paid),
      'due': said(max(0, total - paid)),
    };
  }

  /// The hub as the terminal reaches it: [answer], with every read named like the real hub names them.
  Future<http.Response> handle(http.Request request) async {
    if (down) throw http.ClientException('connection refused', request.url);
    if (cut.remove(request.url.path)) {
      throw http.ClientException('Connection closed before full header was received', request.url);
    }
    if (failsOn.contains(request.url.path)) {
      failed.add(request.url.path);
      return json({'detail': 'Internal Server Error'}, 500);
    }
    requests.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
    var answered = _screenGate(request) ?? await answer(request);
    if (retold case final told?) {
      final body = told(request.url.path, utf8.decode(answered.bodyBytes));
      answered = http.Response.bytes(utf8.encode(body), answered.statusCode, headers: answered.headers);
    }
    // a key made again rides on the answer to a good key, whatever the answer (`pos.api.screens.ScreenGate`)
    final renewed = renewScreenKey;
    final response = renewed == null || _screenOf(request).$1 != 'ok'
        ? answered
        : http.Response.bytes(
            answered.bodyBytes,
            answered.statusCode,
            headers: {...answered.headers, 'x-pos-screen-renewed': renewed},
          );
    if (deaf) throw http.ClientException('no answer came back', request.url);
    if (garbled) return http.Response('not what this app knows', 200);
    if (!namesAnswers || request.method != 'GET' || response.statusCode != 200) return response;
    final etag = 'W/"${base64Encode(response.bodyBytes).hashCode}-${response.bodyBytes.length}"';
    if (request.headers['if-none-match'] == etag) {
      unchanged += 1;
      return http.Response('', 304, headers: {'etag': etag});
    }
    return http.Response.bytes(response.bodyBytes, 200, headers: {...response.headers, 'etag': etag});
  }

  static final _partyPath = RegExp(r'^/waitlist/([^/]+)(?:/(called|text|seat|left|back))?$');

  /// The number a party left, as the hub keeps conversations by; null for one no text can go to.
  static String? _partyNumber(Map<String, dynamic> party) {
    final digits = (party['phone'] as String).replaceAll(RegExp(r'\D'), '');
    return digits.length == 10 ? '+1$digits' : null;
  }

  /// What the list says of the texts with a waiting [party]: null without a Twilio account or a number.
  Map<String, dynamic>? _textOf(Map<String, dynamic> party) {
    final phone = _partyNumber(party);
    if (!textsOn || phone == null) return null;
    final since = [
      for (final text in textsOf[phone] ?? const <Map<String, dynamic>>[])
        if ((text['at_ms'] as int) >= (party['at_ms'] as int)) text,
    ];
    final ours = since.where((text) => text['kind'] == 'table').lastOrNull;
    final came = since.where((text) => text['inbound'] == true).toList();
    final thread = textThreads!.where((thread) => thread['phone'] == phone).firstOrNull;
    final unread = min(thread?['unread'] as int? ?? 0, came.length);
    final fresh = unread > 0 || ours == null || (came.isNotEmpty && since.indexOf(came.last) > since.indexOf(ours));
    return {
      'can': mayText,
      'stopped': mayText && thread?['stopped_ms'] != null,
      'state': ours?['state'] ?? '',
      'at_ms': ours?['at_ms'],
      'said': ours?['said'] ?? '',
      'wrote': mayText && came.isNotEmpty && fresh
          ? {
              'body': came.last['body'],
              'at_ms': came.last['at_ms'],
              'inbound': true,
              'state': came.last['state'],
              'pictures_n': came.last['pictures_n'],
              'kinds': [for (final file in came.last['pictures'] as List) (file as Map)['kind']],
              'kind': '',
            }
          : null,
      'unread': mayText ? unread : 0,
    };
  }

  /// What became of the newest text that went to [phone]: [state], and why it did not go ([said]).
  void textBecame(String phone, String state, {String said = ''}) =>
      textsOf[phone]!.lastWhere((text) => text['inbound'] != true).addAll({'state': state, 'said': said});

  /// The guest at [phone] writes [body]: nobody has read it yet.
  void guestWrites(String phone, String body, {List<String> pictures = const []}) {
    final had = textThreads!.where((thread) => thread['phone'] == phone).firstOrNull;
    conversation(
      phone,
      [...?textsOf[phone], aText('in${textsOf[phone]?.length ?? 0}', phone, body, atMs: clockNow, pictures: pictures)],
      name: had?['name'] as String? ?? '',
      unread: (had?['unread'] as int? ?? 0) + 1,
      stoppedMs: had?['stopped_ms'] as int?,
    );
  }

  /// A host's tap: the [party] is texted that its table is ready, or the text is taken back before it goes.
  /// Answers the text while it can be taken back, or a refusal.
  Object? _sayReady(Map<String, dynamic> party, Map<String, dynamic> body, String who) {
    ({int status, String error, String message}) no(int status, String error, String message) =>
        (status: status, error: error, message: message);
    if (!mayText) return no(403, 'not_allowed', '');
    final phone = _partyNumber(party);
    if (!textsOn) return no(409, 'no_service', 'This hub has no Twilio account yet: Location, Keys and connections.');
    if (phone == null) return no(422, 'no_number', '${party['name']} left no number a text can go to.');
    final texts = textsOf[phone] ??= [];
    if (body['on'] == false) {
      final text = texts.where((text) => text['id'] == body['id']).firstOrNull;
      if (text == null) return null; // it was taken back already
      if (text['state'] != 'waiting') return no(409, 'already_sent', 'The text has gone already.');
      texts.remove(text);
      return null;
    }
    final thread = textThreads!.where((thread) => thread['phone'] == phone).firstOrNull;
    if (thread?['stopped_ms'] != null) {
      return no(409, 'stopped', 'They answered STOP: no text goes to them until they text START.');
    }
    var text = texts
        .where((text) => text['kind'] == 'table' && (text['at_ms'] as int) >= (party['at_ms'] as int))
        .lastOrNull;
    if (text == null || text['state'] == 'failed' || (body['again'] == true && text['id'] != body['id'])) {
      final words =
          'Hi ${party['name']}, your table at China Sky is ready. Please see the host. '
          'Need a few more minutes? Reply to this text.${texts.isEmpty ? '\nReply STOP to opt out.' : ''}';
      text = aText(
        body['id'] as String,
        phone,
        words,
        atMs: clockNow,
        inbound: false,
        state: 'waiting',
        kind: 'table',
        by: who,
      );
      conversation(
        phone,
        [...texts, text],
        name: (thread?['name'] as String?)?.isNotEmpty ?? false ? thread!['name'] as String : party['name'] as String,
        unread: thread?['unread'] as int? ?? 0,
      );
    }
    return text['state'] == 'waiting' ? {'id': text['id'], 'words': text['body'], 'seconds': 5} : null;
  }

  /// Tonight's list as the hub answers it, with the [party] a change was made to.
  Map<String, dynamic> _waitOut([Map<String, dynamic>? party, bool bonus = false]) {
    int ended(Map<String, dynamic> p) => (p['seated_ms'] ?? p['left_ms']) as int;
    Map<String, dynamic> told(Map<String, dynamic> p) => {
      ...bonus ? _withDue(p) : p,
      if (textThreads != null) 'text': _textOf(p),
    };
    final waiting = [
      for (final p in parties!)
        if (p['status'] == 'waiting') told(p),
    ];
    if (party != null && party['status'] == 'waiting') party = told(party);
    final earlier = [
      for (final p in parties!)
        if (p['status'] != 'waiting') p,
    ]..sort((a, b) => ended(b).compareTo(ended(a)));
    final waits = [
      for (final p in earlier)
        if (p['status'] == 'seated') (p['seated_ms'] as int) - (p['at_ms'] as int),
    ];
    return {
      'waiting': waiting,
      'earlier': earlier,
      'counts': {
        'waiting': waiting.length,
        'guests': waiting.fold<int>(0, (sum, p) => sum + (p['size'] as int)),
        'seated': waits.length,
        'left': earlier.length - waits.length,
        'average_wait_minutes': waits.isEmpty ? null : (waits.reduce((a, b) => a + b) / waits.length / 60000).round(),
      },
      'quotes': [5, 10, 15, 20, 30, 45, 60, 90],
      'most': 60,
      'most_guests': 60,
      'name_max': 40,
      'note_max': 60,
      'party': ?party,
    };
  }

  /// The waitlist: the list, and each change to a party of it.
  http.Response _waitlist(http.Request request) {
    final path = request.url.path;
    if (parties == null) return json({'detail': 'Not Found'}, 404);
    if (waitDown) throw noWay;
    http.Response refused(int status, String error, String message) => json({
      'detail': {'error': error, 'message': message},
    }, status);
    if (path == '/waitlist' && request.method == 'GET') {
      waitAsks += 1;
      return json(_waitOut(null, _bonusAsked(request)));
    }
    if (path == '/waitlist/suggest' && request.method == 'GET') {
      suggestAsks += 1;
      final rows = waitSuggest;
      if (rows == null) return json({'detail': 'Method Not Allowed'}, 405);
      return json({
        'suggest': rows,
        'quotes': [5, 10, 15, 20, 30, 45, 60, 90],
      });
    }
    final body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
    waitPosts.add(('${request.method} $path', body));
    final refuse = refuseWait;
    if (refuse != null) {
      refuseWait = null;
      return refused(refuse.$1, refuse.$2, refuse.$3);
    }
    final who = notesStaff[body['staff_id']];
    if (who == null) return refused(404, 'unknown_staff', 'Nobody here has this id.');
    Map<String, dynamic> told(Map<String, dynamic> party) {
      final quoted = body['quoted_minutes'] as int?;
      final at = party['at_ms'] as int;
      return party..addAll({
        'name': (body['name'] as String).trim(),
        'size': body['size'],
        'phone': body['phone'] ?? '',
        'quoted_minutes': quoted,
        'note': body['note'] ?? '',
        'due_ms': quoted == null ? null : at + quoted * 60000,
        'amber_ms': quoted == null ? null : at + (quoted > 5 ? quoted - 5 : 0) * 60000,
      });
    }

    if (path == '/waitlist') {
      final again = madeUnder[body['id']];
      if (again != null) return json(_waitOut(again, _bonusAsked(request))); // sent twice: on the list once
      if ((body['name'] as String).trim().isEmpty) return refused(422, 'no_name', 'The name cannot be left empty.');
      final party = told(waitParty('p${parties!.length + 1}', '', 1, atMs: clockNow, by: who));
      parties!.add(party);
      if (body['id'] case final String id) madeUnder[id] = party;
      return json(_waitOut(party, _bonusAsked(request)));
    }
    final match = _partyPath.firstMatch(path);
    final party = match == null ? null : parties!.where((p) => p['id'] == match.group(1)).firstOrNull;
    if (match == null || party == null) {
      return refused(404, 'unknown_party', "This party is not on tonight's list.");
    }
    final waiting = party['status'] == 'waiting';
    final gone = refused(409, 'not_waiting', '${party['name']} is off the list. Put them back first.');
    void ends(String status) => party.addAll({
      'status': status,
      'ended_by': who,
      'waited_minutes': (clockNow - (party['at_ms'] as int)) ~/ 60000,
    });
    switch (match.group(2)) {
      case null:
        if (!waiting) return gone;
        told(party);
      case 'text':
        if (!waiting) return gone;
        final held = _sayReady(party, body, who);
        if (held case (:final int status, :final String error, :final String message)) {
          if (status != 403) return refused(status, error, message);
          return json({
            'detail': {'error': error, 'role': 'server', 'power': 'texts'},
          }, 403);
        }
        return json({..._waitOut(party, _bonusAsked(request)), 'held': held});
      case 'called':
        if (!waiting) return gone;
        party['called_ms'] = body['on'] == false ? null : party['called_ms'] ?? clockNow;
      case 'seat':
        if (party['status'] == 'left') return gone;
        if (waiting) {
          ends('seated');
          party.addAll({
            'seated_ms': clockNow,
            'table': body['table'],
            'table_label': body['table'],
            'order_id': body['order_id'] ?? '',
          });
        }
      case 'left':
        if (party['status'] == 'seated') return gone;
        if (waiting) {
          ends('left');
          party.addAll({'left_ms': clockNow, 'left_why': body['why'] ?? 'left'});
        }
      case 'back':
        party.addAll({
          'status': 'waiting',
          'seated_ms': null,
          'table': '',
          'table_label': '',
          'order_id': '',
          'left_ms': null,
          'left_why': '',
          'ended_by': '',
          'waited_minutes': null,
        });
    }
    return json(_waitOut(party, _bonusAsked(request)));
  }

  static final _bookingPath = RegExp(r'^/reservations/([^/]+)(?:/(arrived|seat|cancel|back))?$');

  /// A day's book as the hub answers it, with the [changed] reservation a change was made to.
  Map<String, dynamic> _bookOut(String day, [Map<String, dynamic>? changed, bool bonus = false]) {
    bonus = bonus && day == bookToday; // what a check of today would earn says nothing of another day
    int at(Map<String, dynamic> b) => b['at_ms'] as int;
    int ended(Map<String, dynamic> b) => (b['seated_ms'] ?? b['ended_ms']) as int;
    final ofDay = [
      for (final b in bookings!)
        if (b['day'] == day) b,
    ];
    final booked = [
      for (final b in ofDay)
        if (b['status'] == 'booked') b,
    ]..sort((a, b) => at(a).compareTo(at(b)));
    final earlier = [
      for (final b in ofDay)
        if (b['status'] != 'booked') b,
    ]..sort((a, b) => ended(b).compareTo(ended(a)));
    Map<String, dynamic> out(Map<String, dynamic> b) {
      final near = [
        for (final other in booked)
          if (b['status'] == 'booked' && b['table'] != '' && other['id'] != b['id'] && other['table'] == b['table'])
            if ((at(other) - at(b)).abs() < 90 * 60000) other,
      ]..sort((x, y) => (at(x) - at(b)).abs().compareTo((at(y) - at(b)).abs()));
      return {
        ...(bonus && b['status'] == 'booked' ? _withDue(b) : b),
        'clash': near.isEmpty ? null : {'id': near.first['id'], 'name': near.first['name'], 'at_ms': at(near.first)},
      };
    }

    final ahead = <String, (int, int)>{};
    for (final b in bookings!) {
      final on = b['day'] as String;
      if (b['status'] != 'booked' || on.compareTo(bookToday) < 0) continue;
      final (parties, guests) = ahead[on] ?? (0, 0);
      ahead[on] = (parties + 1, guests + (b['size'] as int));
    }
    int count(String status) => earlier.where((b) => b['status'] == status).length;
    return {
      'day': day,
      'today': bookToday,
      'booked': [for (final b in booked) out(b)],
      'earlier': [for (final b in earlier) out(b)],
      'counts': {
        'booked': booked.length,
        'guests': booked.fold<int>(0, (sum, b) => sum + (b['size'] as int)),
        'seated': count('seated'),
        'cancelled': count('cancelled'),
        'no_show': count('no_show'),
      },
      'ahead': [
        for (final on in ahead.keys.toList()..sort()) {'day': on, 'parties': ahead[on]!.$1, 'guests': ahead[on]!.$2},
      ],
      'whys': [
        {'id': 'cancelled', 'name': 'Cancelled'},
        {'id': 'no_show', 'name': 'No-show'},
      ],
      'hold_minutes': 90,
      'most_guests': 60,
      'most_ahead_days': 366,
      'name_max': 40,
      'note_max': 80,
      'booking': ?(changed == null ? null : out(changed)),
    };
  }

  /// A day's book as this hub answers it.
  Map<String, dynamic> bookFor(String day) => _bookOut(day);

  /// The reservation book: a day of it, and each change to a reservation.
  http.Response _reservations(http.Request request) {
    final path = request.url.path;
    if (bookings == null) return json({'detail': 'Not Found'}, 404);
    if (bookDown) throw noWay;
    http.Response refused(int status, String error, String message) => json({
      'detail': {'error': error, 'message': message},
    }, status);
    if (path == '/reservations' && request.method == 'GET') {
      final day = request.url.queryParameters['day'];
      bookAsks.add(day);
      return json(_bookOut(day ?? bookToday, null, _bonusAsked(request)));
    }
    if (path == '/reservations/caller' && request.method == 'GET') {
      if (callersOld) return json({'detail': 'Method Not Allowed'}, 405);
      final digits = phoneDigits(request.url.queryParameters['phone']);
      callersAsked.add(digits);
      final theirs = [
        for (final b in bookings!)
          if (b['status'] == 'booked' && (b['day'] as String).compareTo(bookToday) >= 0)
            if (digits.length >= 7 && phoneDigits(b['phone'] as String?) == digits) b,
      ]..sort((a, b) => (a['at_ms'] as int).compareTo(b['at_ms'] as int));
      return json({'phone': digits, 'today': bookToday, 'booked': theirs});
    }
    final body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
    bookPosts.add(('${request.method} $path', body));
    final refuse = refuseBook;
    if (refuse != null) {
      refuseBook = null;
      return refused(refuse.$1, refuse.$2, refuse.$3);
    }
    final who = notesStaff[body['staff_id']];
    if (who == null) return refused(404, 'unknown_staff', 'Nobody here has this id.');
    Map<String, dynamic> told(Map<String, dynamic> b) {
      final day = body['day'] as String, time = (body['time'] as String).padLeft(5, '0');
      final at = bookedAt(day, time);
      return b..addAll({
        'name': (body['name'] as String).trim(),
        'size': body['size'],
        'phone': body['phone'] ?? '',
        'note': body['note'] ?? '',
        'at_ms': at,
        'day': day,
        'time': time,
        'table': body['table'] ?? '',
        'table_label': body['table'] ?? '',
        'soon_ms': at - 15 * 60000,
        'late_ms': at + 15 * 60000,
        if (day != bookToday) 'arrived_ms': null,
      });
    }

    if (path == '/reservations') {
      final again = madeUnder[body['id']];
      // sent twice: in the book once
      if (again != null) return json(_bookOut(again['day'] as String, again, _bonusAsked(request)));
      if ((body['name'] as String).trim().isEmpty) return refused(422, 'no_name', 'The name cannot be left empty.');
      if ((body['day'] as String).compareTo(bookToday) < 0) {
        return refused(422, 'past_day', 'A table is booked for today or a later day.');
      }
      final made = told(booking('b${bookings!.length + 1}', '', 1, time: '12:00', by: who))..['made_ms'] = clockNow;
      bookings!.add(made);
      if (body['id'] case final String id) madeUnder[id] = made;
      return json(_bookOut(made['day'] as String, made, _bonusAsked(request)));
    }
    final match = _bookingPath.firstMatch(path);
    final b = match == null ? null : bookings!.where((b) => b['id'] == match.group(1)).firstOrNull;
    if (match == null || b == null) return refused(404, 'unknown_booking', 'This reservation is not in the book.');
    final standing = b['status'] == 'booked';
    final gone = refused(409, 'not_booked', "${b['name']}'s reservation is not standing. Put it back first.");
    final notToday = refused(409, 'not_today', 'This reservation is for another day.');
    final today = b['day'] == bookToday;
    switch (match.group(2)) {
      case null:
        if (!standing) return gone;
        told(b);
      case 'arrived':
        if (!standing) return gone;
        if (!today) return notToday;
        b['arrived_ms'] = body['on'] == false ? null : b['arrived_ms'] ?? clockNow;
      case 'seat':
        if (b['status'] != 'seated') {
          if (!standing) return gone;
          if (!today) return notToday;
          b.addAll({
            'status': 'seated',
            'seated_ms': clockNow,
            'seated_table': body['table'],
            'seated_label': body['table'],
            'order_id': body['order_id'] ?? '',
            'ended_by': who,
          });
        }
      case 'cancel':
        final why = body['why'] as String? ?? 'cancelled';
        if (b['status'] == 'seated') return gone;
        if (why == 'no_show' && !today) return notToday;
        if (b['status'] != why) b.addAll({'status': why, 'ended_ms': clockNow, 'ended_by': who});
      case 'back':
        b.addAll({
          'status': 'booked',
          'seated_ms': null,
          'seated_table': '',
          'seated_label': '',
          'order_id': '',
          'ended_ms': null,
          'ended_by': '',
        });
    }
    return json(_bookOut(b['day'] as String, b, _bonusAsked(request)));
  }

  static final _note = RegExp(r'^/notes/([^/]+)$');
  static final _strike = RegExp(r'^/logbook/([^/]+)/strike$');

  Map<String, dynamic> _noteOut(Map<String, dynamic> note) => {
    for (final entry in note.entries)
      if (entry.key != 'seen_by') entry.key: entry.value,
  };

  Map<String, dynamic> _notesFor(String staffId) => {
    'notes': [
      for (final note in shiftNotes!)
        {..._noteOut(note), 'seen': (note['seen_by'] as List? ?? const []).contains(staffId)},
    ],
    'unseen': shiftNotes!.where((note) => !(note['seen_by'] as List? ?? const []).contains(staffId)).length,
    'now_ms': clockNow,
  };

  /// Notes for the shift: what one person reads and marks, and a manager's board and changes.
  http.Response _notes(http.Request request) {
    final path = request.url.path;
    if (shiftNotes == null) return json({'detail': 'Not Found'}, 404);
    if (path == '/notes' && request.method == 'GET') {
      final staffId = request.url.queryParameters['staff_id'] ?? '';
      notesAsks.add(staffId);
      return json(_notesFor(staffId));
    }
    if (path == '/notes/seen') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final staffId = body['staff_id'] as String;
      final ids = [...(body['note_ids'] as List).cast<String>()];
      if (refuseNotesSeen != null) {
        return json({
          'detail': {'error': 'read_only'},
        }, refuseNotesSeen!);
      }
      notesSeenPosts.add((staffId, ids));
      for (final note in shiftNotes!) {
        final seen = note['seen_by'] as List? ?? (note['seen_by'] = <String>[]);
        if (ids.contains(note['id']) && !seen.contains(staffId)) seen.add(staffId);
      }
      return json(_notesFor(staffId));
    }
    // the rest is a manager's
    notesAuth = request.headers['authorization'];
    if (refuseNotes != null) {
      return json({
        'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
      }, refuseNotes!);
    }
    if (path == '/notes/board') {
      return json({
        'notes': [
          for (final note in shiftNotes!)
            {
              ..._noteOut(note),
              'seen': [
                for (final id in (note['seen_by'] as List? ?? const []).cast<String>())
                  if (notesStaff.containsKey(id)) {'staff_id': id, 'name': notesStaff[id], 'at_ms': note['at_ms']},
              ],
              'waiting': [
                for (final entry in notesStaff.entries)
                  if (!(note['seen_by'] as List? ?? const []).contains(entry.key)) entry.value,
              ],
            },
        ],
        'earlier': [for (final note in notesEarlier) _noteOut(note)],
        'staff': notesStaff.length,
        'most': 12,
        'text_max': 500,
        'earlier_days': 14,
        'now_ms': clockNow,
      });
    }
    if (path == '/notes' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      notesWritten.add(body);
      if (refuseNote != null) {
        return json({
          'detail': {'error': refuseNote!.$2, 'message': refuseNote!.$3},
        }, refuseNote!.$1);
      }
      final again = madeUnder[body['id']];
      if (again != null) return json(_noteOut(again)); // sent twice: up once
      final note = <String, dynamic>{
        'id': 'n${notesWritten.length}',
        'text': body['text'],
        'by': 'Mike',
        'at_ms': clockNow,
        'until_ms': body['lasts'] == 'stays' ? null : clockNow + 12 * 3600 * 1000,
        'lasts': body['lasts'],
        'edited_ms': null,
        'seen_by': <String>['s3'],
      };
      shiftNotes!.insert(0, note);
      if (body['id'] case final String id) madeUnder[id] = note;
      return json(_noteOut(note));
    }
    final id = _note.firstMatch(path)?.group(1);
    final note = shiftNotes!.where((n) => n['id'] == id).firstOrNull;
    if (note == null) {
      final ended = notesEarlier.any((n) => n['id'] == id);
      return json({
        'detail': ended
            ? {'error': 'ended', 'message': 'This note has come down. Write it again as a new note.'}
            : {'error': 'unknown_note', 'message': 'There is no such note.'},
      }, ended ? 409 : 404);
    }
    if (request.method == 'PUT') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      notesChanged.add((id!, body));
      if (body['text'] != note['text']) {
        note['edited_ms'] = clockNow;
        note['seen_by'] = <String>['s3'];
      }
      note['text'] = body['text'];
      note['lasts'] = body['lasts'];
      note['until_ms'] = body['lasts'] == 'stays' ? null : clockNow + 12 * 3600 * 1000;
      return json(_noteOut(note));
    }
    if (request.method == 'DELETE') {
      notesDown.add(id!);
      shiftNotes!.remove(note);
      notesEarlier.insert(0, {
        ...note,
        'ended_ms': clockNow,
        'removed_by': 'Mike',
        'seen_count': (note['seen_by'] as List? ?? const []).length,
      });
      return json({..._noteOut(note), 'removed_ms': clockNow, 'removed_by': 'Mike'});
    }
    return json({'detail': 'Method Not Allowed'}, 405);
  }

  /// The manager's log: a page of it by subject and by words, a new entry, an entry struck out.
  http.Response _logbook(http.Request request) {
    final path = request.url.path;
    if (logbook == null) return json({'detail': 'Not Found'}, 404);
    logAuth = request.headers['authorization'];
    if (refuseLog != null) {
      return json({
        'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
      }, refuseLog!);
    }
    final strike = _strike.firstMatch(path)?.group(1);
    if (strike != null) {
      final entry = logbook!.where((e) => e['id'] == strike).firstOrNull;
      if (entry == null) {
        return json({
          'detail': {'error': 'unknown_entry', 'message': 'There is no such entry.'},
        }, 404);
      }
      logStruck.add(strike);
      entry['struck_ms'] ??= clockNow;
      entry['struck_by'] = 'Mike';
      return json(entry);
    }
    if (request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      logWritten.add(body);
      final again = madeUnder[body['id']];
      if (again != null) return json(again); // sent twice: written once
      final at = DateTime.fromMillisecondsSinceEpoch(clockNow).subtract(const Duration(hours: 4));
      final entry = <String, dynamic>{
        'id': 'e-new-${logWritten.length}',
        'subject': body['subject'],
        'subject_name': logSubjects.firstWhere((s) => s.$1 == body['subject']).$2,
        'text': body['text'],
        'by': 'Mike',
        'at_ms': clockNow,
        'day': at.toIso8601String().substring(0, 10),
        'struck_ms': null,
        'struck_by': '',
      };
      logbook!.insert(0, entry);
      if (body['id'] case final String id) madeUnder[id] = entry;
      return json(entry);
    }
    final query = request.url.queryParameters;
    logAsks.add(query);
    final words = (query['q'] ?? '').toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
    bool holds(Map<String, dynamic> e) => words.every((w) => '${e['text']} ${e['by']}'.toLowerCase().contains(w));
    final counts = <String, int>{};
    for (final entry in logbook!) {
      if (entry['struck_ms'] == null && holds(entry)) {
        counts[entry['subject'] as String] = (counts[entry['subject']] ?? 0) + 1;
      }
    }
    var found = [
      for (final entry in logbook!)
        if ((query['subject'] == null || entry['subject'] == query['subject']) && holds(entry)) entry,
    ];
    final before = query['before'];
    if (before != null) {
      final at = found.indexWhere((e) => e['id'] == before);
      found = at < 0 ? [] : found.sublist(at + 1);
    }
    return json({
      'subjects': [
        for (final (id, name) in logSubjects) {'id': id, 'name': name, 'count': counts[id] ?? 0},
      ],
      'count': counts.values.fold<int>(0, (sum, n) => sum + n),
      'entries': found.take(logPage).toList(),
      'more': found.length > logPage,
      'text_max': 2000,
    });
  }

  /// Conversations by text with customers (docs/text-inbox.md). [textThreads] are the conversations as
  /// `GET /texts` lists them, the one with the newest text first; null is a hub older than them (404).
  /// [textsOf] are the texts of each, by its number, the oldest first. [textsOn] false is a hub with no
  /// Twilio account, [textsNumber] the number the restaurant texts from, [textsListening] whether Twilio
  /// answers the hub. [textPosts] are the texts sent from a screen (the number, what the call carried),
  /// [textReads] the conversations opened (the number, who), [refuseText] what the next text is refused
  /// with (status, error, words), [textPictures] the pictures by text and place (`t1/0`), and [textAsks]
  /// how often the count for the button was asked for. [textSend] is what a text typed here can carry
  /// (`pictures` true once Twilio can fetch them from the hub); null is a hub from before pictures in the
  /// staff's texts, which says nothing of it. One that says nothing of `files` is a hub from before files
  /// in the staff's texts ([sendsFiles] is what a hub that knows of them says once it can be reached). What it finds of
  /// words looked for comes once [textsFoundHeld] is done. [textsNotFor] are the people it will not count them for.
  List<Map<String, dynamic>>? textThreads;
  Completer<void>? textsFoundHeld;
  final textsOf = <String, List<Map<String, dynamic>>>{};
  final textsNotFor = <String>{};
  bool textsOn = true;
  String textsNumber = '+17815550100';
  Map<String, dynamic> textsListening = {'ok': true, 'at_ms': 0, 'said': ''};
  final textPosts = <(String, Map<String, dynamic>)>[];
  final textReads = <(String, String)>[];
  (int, String, String)? refuseText;
  final textPictures = <String, List<int>>{};
  int textAsks = 0;
  Map<String, dynamic>? textSend = {'pictures': false, 'most': 5, 'bytes': 4500000};

  /// What a hub that sends files says a text can carry (docs/text-inbox.md, "Files the staff send"): the
  /// endings of the kinds the phone companies carry in a text, and how much of them together.
  static const sendsFiles = <String, dynamic>{
    'pictures': true,
    'most': 5,
    'bytes': 4500000,
    'files': true,
    'carried': ['pdf', 'csv', 'vcf', 'ics', 'rtf', 'mp3', 'm4a', 'amr', 'ogg', 'wav', 'mp4', 'mov', '3gp'],
    'file_bytes': 600000,
    'link_days': 30,
  };

  /// The token in a link to a file the staff sent: 28 letters, as the hub makes them.
  static const textLinkToken = 'q7Jm2Xw9LkT4bVn8Rz3cHd5FyGpA';

  /// What a file the staff send is, by the ending of its name.
  static String typeOf(String name) => switch (name.split('.').last.toLowerCase()) {
    'pdf' => 'application/pdf',
    'csv' => 'text/csv',
    'vcf' => 'text/vcard',
    'ics' => 'text/calendar',
    'rtf' => 'text/rtf',
    'txt' => 'text/plain',
    'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'mp3' => 'audio/mpeg',
    'mp4' => 'video/mp4',
    _ => 'application/octet-stream',
  };

  /// What a text carries besides pictures, and what its links lead to (docs/text-inbox.md, "What a text can
  /// carry" and "Links in a text"). [textCards] is what the hub read of a file, by text and place (`t1/0`),
  /// and [textSentCards] what it reads of a file sent from a screen, by the file's name ([textSentPages]:
  /// the first page it makes of a PDF sent from a screen);
  /// [textCardRefusals] what it refuses one with instead (status, error, words). [textMade] is a file as the
  /// hub makes it for a screen, by text, place and what (`t1/0/sound`, `t1/0/page/2`); one it has none of is
  /// refused as a file it cannot read, and while [textMadeHeld] is set no answer to one goes out until a test
  /// completes it. [textLinks] is what a link leads to, by text and place, and
  /// [textLinkImages] the picture that goes with it. [textFileAsks] is every such call, in order
  /// (`card t1/0`, `sound t1/0`, `link t1/0`, `image t1/0`). [textPreviews] is the location's setting; null
  /// is a hub older than it, which says nothing of previews. [textFilesOld] is a hub from before all this:
  /// its texts name no kind and no links, and it knows neither a card nor a made file.
  final textCards = <String, Map<String, dynamic>>{};
  final textSentCards = <String, Map<String, dynamic>>{};
  final textSentPages = <String, List<int>>{};
  final textCardRefusals = <String, (int, String, String)>{};
  final textMade = <String, List<int>>{};
  Completer<void>? textMadeHeld;
  final textLinks = <String, Map<String, dynamic>>{};
  final textLinkImages = <String, List<int>>{};
  final textFileAsks = <String>[];
  Map<String, bool>? textPreviews = {'links': true, 'maps': true};
  String? textPreviewsAuth;
  bool textFilesOld = false;

  /// What a file of a text is to a screen, as the hub sorts them by their type.
  static String kindOf(String type) => switch (type.split(';').first.trim().toLowerCase()) {
    final t when t.startsWith('image/') => 'picture',
    final t when t.startsWith('audio/') => 'sound',
    final t when t.startsWith('video/') => 'video',
    'text/vcard' || 'text/x-vcard' || 'text/directory' => 'card',
    'text/calendar' => 'invite',
    'application/pdf' => 'pages',
    'text/plain' || 'text/csv' || 'text/rtf' => 'words',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' || 'application/vnd.ms-excel' => 'sheet',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document' || 'application/msword' => 'doc',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation' ||
    'application/vnd.ms-powerpoint' => 'slides',
    _ => 'file',
  };

  /// A text as the hub lists it.
  static Map<String, dynamic> aText(
    String id,
    String phone,
    String body, {
    required int atMs,
    bool inbound = true,
    String? state,
    String kind = '',
    String orderId = '',
    String by = '',
    String channel = 'sms',
    List<String> pictures = const [],
    Map<int, String> names = const {}, // what a file the staff sent is called, by its place
    Set<int> asLinks = const {}, // the places of the files that went as a link
    List<String> links = const [],
    int? code,
    String said = '',
  }) => {
    'id': id,
    'phone': phone,
    'inbound': inbound,
    'body': body,
    'at_ms': atMs,
    'state': state ?? (inbound ? 'received' : 'delivered'),
    'channel': channel,
    'pictures': [
      for (final (n, type) in pictures.indexed)
        {
          'n': n,
          'type': type,
          'image': type.startsWith('image/'),
          'kind': kindOf(type),
          'name': names[n] ?? '',
          'link': asLinks.contains(n),
        },
    ],
    'pictures_n': pictures.length,
    'links': links,
    'code': code,
    'said': said,
    'kind': kind,
    'order_id': orderId,
    'by': by,
  };

  /// Puts a conversation on the hub: its [texts] the oldest first, [unread] of the customer's not opened.
  void conversation(
    String phone,
    List<Map<String, dynamic>> texts, {
    String name = '',
    int unread = 0,
    int? stoppedMs,
  }) {
    textsOf[phone] = [...texts];
    final threads = textThreads ??= [];
    threads.removeWhere((thread) => thread['phone'] == phone);
    threads.add(_textThread(phone, name: name, unread: unread, stoppedMs: stoppedMs));
    _sortThreads();
  }

  Map<String, dynamic> _textThread(String phone, {String name = '', int unread = 0, int? stoppedMs}) {
    final last = textsOf[phone]?.lastOrNull;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return {
      'phone': phone,
      'digits': digits.length == 11 && digits.startsWith('1') ? digits.substring(1) : digits,
      'name': name,
      'unread': unread,
      'read_by': '',
      'stopped_ms': stoppedMs,
      'last': last == null
          ? null
          : {
              'body': last['body'],
              'at_ms': last['at_ms'],
              'inbound': last['inbound'],
              'state': last['state'],
              'pictures_n': last['pictures_n'],
              'kind': last['kind'],
              if (!textFilesOld) 'kinds': [for (final file in last['pictures'] as List) (file as Map)['kind']],
            },
    };
  }

  /// A text as a hub from before the kinds and the links lists it.
  static Map<String, dynamic> _oldText(Map<String, dynamic> text) => {
    for (final MapEntry(:key, :value) in text.entries)
      if (key == 'pictures')
        key: [
          for (final file in value as List)
            {
              for (final MapEntry(key: name, value: said) in (file as Map).entries)
                if (name != 'kind' && name != 'name' && name != 'link') name: said,
            },
        ]
      else if (key != 'links')
        key: value,
  };

  void _sortThreads() => textThreads!.sort(
    (a, b) => ((b['last'] as Map?)?['at_ms'] as int? ?? 0).compareTo((a['last'] as Map?)?['at_ms'] as int? ?? 0),
  );

  static final _textsWith = RegExp(r'^/texts/with/([^/]+)(/read)?$');
  static final _textPicture = RegExp(r'^/texts/picture/([^/]+)/(\d+)$');
  static final _textCard = RegExp(r'^/texts/card/([^/]+)/(\d+)$');
  static final _textLink = RegExp(r'^/texts/link/([^/]+)/(\d+)(/image)?$');

  http.Response _texts(http.Request request) {
    final threads = textThreads;
    if (threads == null) return json({'detail': 'Not Found'}, 404);
    final path = request.url.path;
    final unread = threads.where((thread) => (thread['unread'] as int) > 0).length;
    if (path == '/texts/unread') {
      textAsks += 1;
      if (textsNotFor.contains(request.url.queryParameters['staff_id'])) {
        return json({
          'detail': {'error': 'not_allowed', 'role': 'server', 'power': 'texts'},
        }, 403);
      }
      return json({'on': textsOn, 'unread': unread});
    }
    if (path == '/texts') {
      final q = (request.url.queryParameters['q'] ?? '').toLowerCase();
      bool holds(Map<String, dynamic> thread) => [
        thread['name'],
        thread['phone'],
        for (final text in textsOf[thread['phone']] ?? const <Map<String, dynamic>>[]) text['body'],
      ].join(' ').toLowerCase().contains(q);
      return json({
        'on': textsOn,
        'number': textsOn ? textsNumber : '',
        'listening': textsListening,
        'send': ?textSend,
        'unread': unread,
        'threads': [
          for (final thread in threads)
            if (holds(thread)) thread,
        ],
      });
    }
    final card = _textCard.firstMatch(path);
    if (card != null) {
      if (textFilesOld) return json({'detail': 'Not Found'}, 404);
      final at = '${card.group(1)}/${card.group(2)}';
      textFileAsks.add('card $at');
      final refused = textCardRefusals[at];
      if (refused != null) {
        return json({
          // a fault says no word (test/refusals.dart): the hub's own answer to one is a line of text
          'detail': refused.$2.isEmpty ? refused.$3 : {'error': refused.$2, 'message': refused.$3},
        }, refused.$1);
      }
      final read = textCards[at];
      if (read == null) {
        return json({
          'detail': {'error': 'unknown_picture', 'message': 'There is no such file.'},
        }, 404);
      }
      return json(read);
    }
    final link = _textLink.firstMatch(path);
    if (link != null) {
      if (textFilesOld) return json({'detail': 'Not Found'}, 404);
      final at = '${link.group(1)}/${link.group(2)}';
      if (link.group(3) != null) {
        textFileAsks.add('image $at');
        final bytes = textLinkImages[at];
        if (bytes == null) {
          return json({
            'detail': {'error': 'unknown_link', 'message': 'There is no picture for that link.'},
          }, 404);
        }
        return http.Response.bytes(bytes, 200, headers: const {'content-type': 'image/jpeg'});
      }
      textFileAsks.add('link $at');
      if (!(textPreviews?['links'] ?? false)) return json({'is': 'none'});
      return json(textLinks[at] ?? {'is': 'none'});
    }
    final picture = _textPicture.firstMatch(path);
    final as = request.url.queryParameters['as'] ?? '';
    if (picture != null && as.isNotEmpty && !textFilesOld) {
      final at = '${picture.group(1)}/${picture.group(2)}';
      final page = request.url.queryParameters['page'];
      textFileAsks.add('$as $at${page == null || page == '1' ? '' : '/$page'}');
      final bytes = textMade['$at/$as${page == null || page == '1' ? '' : '/$page'}'];
      if (bytes == null) {
        return json({
          'detail': {'error': 'not_read', 'message': 'The hub cannot read that file.'},
        }, 422);
      }
      final type = as == 'sound' ? 'audio/mpeg' : (as == 'video' ? 'video/mp4' : 'image/jpeg');
      return http.Response.bytes(bytes, 200, headers: {'content-type': type});
    }
    if (picture != null) {
      final bytes = textPictures['${picture.group(1)}/${picture.group(2)}'];
      if (bytes == null) {
        return json({
          'detail': {'error': 'unknown_picture', 'message': 'There is no such picture.'},
        }, 404);
      }
      return http.Response.bytes(bytes, 200, headers: const {'content-type': 'image/png'});
    }
    final one = _textsWith.firstMatch(path);
    if (one == null) return json({'detail': 'Not Found'}, 404);
    final phone = Uri.decodeComponent(one.group(1)!);
    final texts = textsOf[phone] ??= [];
    Map<String, dynamic> thread() =>
        threads.where((thread) => thread['phone'] == phone).firstOrNull ?? _textThread(phone);
    if (request.method == 'GET') {
      final before = int.tryParse(request.url.queryParameters['before_ms'] ?? '');
      final limit = int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 100;
      final shown = [
        for (final text in texts)
          if (before == null || (text['at_ms'] as int) < before) text,
      ];
      final page = shown.length > limit ? shown.sublist(shown.length - limit) : shown;
      return json({
        'on': textsOn,
        'send': ?textSend,
        if (!textFilesOld) 'previews': ?textPreviews,
        'thread': thread(),
        'texts': textFilesOld ? [for (final text in page) _oldText(text)] : page,
        'more': shown.length > limit,
        'wrap': texts.isEmpty
            ? {'before': 'China Sky: ', 'after': '\nReply STOP to opt out.'}
            : {'before': '', 'after': ''},
      });
    }
    final body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
    final staffId = body['staff_id'] as String? ?? '';
    if (one.group(2) != null) {
      textReads.add((phone, staffId));
      final at = threads.indexWhere((thread) => thread['phone'] == phone);
      if (at >= 0) threads[at] = {...threads[at], 'unread': 0};
      return json(thread());
    }
    textPosts.add((phone, body));
    final refused = refuseText;
    if (refused != null) {
      refuseText = null;
      return json({
        'detail': {'error': refused.$2, 'message': refused.$3},
      }, refused.$1);
    }
    final sent = [for (final picture in body['pictures'] as List? ?? const []) base64Decode(picture as String)];
    // A file goes in the text where its kind is carried and the text's files still fit, as a link at the
    // end of the words otherwise. A text lists its pictures, then the files in it, then the linked ones.
    final carried = (textSend?['carried'] as List?)?.cast<String>() ?? const <String>[];
    var room = textSend?['file_bytes'] as int? ?? 0;
    final inside = <(String, List<int>)>[], linked = <(String, List<int>)>[];
    for (final file in (body['files'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final name = file['name'] as String, data = base64Decode(file['data'] as String);
      if (carried.contains(name.split('.').last.toLowerCase()) && data.length <= room) {
        room -= data.length;
        inside.add((name, data));
      } else {
        linked.add((name, data));
      }
    }
    final files = [...inside, ...linked];
    final typed = [
      body['body'] as String,
      for (final (name, _) in linked) 'https://hub.example.com/f/$textLinkToken/${name.replaceAll(' ', '-')}',
    ].where((line) => line.isNotEmpty).join('\n');
    final by = (roster ?? const <Map<String, dynamic>>[]).where((row) => row['staff_id'] == staffId).firstOrNull;
    final text = aText(
      body['id'] as String,
      phone,
      // the first text says who it is from and how to stop them; a picture alone, the name without a colon
      texts.isEmpty ? '${typed.isEmpty ? 'China Sky' : 'China Sky: $typed'}\nReply STOP to opt out.' : typed,
      atMs: clockNow,
      inbound: false,
      state: 'waiting',
      by: by?['name'] as String? ?? '',
      channel: sent.isEmpty && inside.isEmpty ? 'sms' : 'mms',
      pictures: [for (final _ in sent) 'image/jpeg', for (final (name, _) in files) typeOf(name)],
      names: {for (final (n, (name, _)) in files.indexed) sent.length + n: name},
      asLinks: {for (var n = 0; n < linked.length; n++) sent.length + inside.length + n},
    );
    for (final (n, picture) in [...sent, for (final (_, data) in files) data].indexed) {
      textPictures['${body['id']}/$n'] = picture;
    }
    // the hub reads a file the staff sent as it reads a customer's
    for (final (n, (name, _)) in files.indexed) {
      final at = '${body['id']}/${sent.length + n}';
      textCards[at] = textSentCards[name] ?? {'is': 'file'};
      if (textSentPages[name] case final page?) textMade['$at/page'] = page;
    }
    texts.add(text);
    final had = thread();
    threads.removeWhere((thread) => thread['phone'] == phone);
    threads.add(
      _textThread(
        phone,
        name: (had['name'] as String).isEmpty ? body['name'] as String? ?? '' : had['name'] as String,
        unread: had['unread'] as int,
        stoppedMs: had['stopped_ms'] as int?,
      ),
    );
    _sortThreads();
    return json(text);
  }

  static final _priceBack = RegExp(r'^/admin/menu/price-changes/(\d+)/back$');

  /// The call that puts the old prices of a save back ([putBacks]).
  Future<http.Response> _putPricesBack(http.Request request, int id) async {
    final auth = request.headers['authorization'];
    final listed = priceChanges;
    putBackAuths.add(auth);
    if (putBackHeld case final held?) await held.future;
    if (listed == null || noPutBack) return json({'detail': 'Not Found'}, 404);
    if (_noManager(auth) case final refused?) return refused;
    final sent = jsonDecode(request.body) as Map<String, dynamic>;
    putBacks.add((id, sent));
    if (refusePutBack case (final status, final detail)?) return json({'detail': detail}, status);
    final save = listed.where((save) => save['save'] == id).firstOrNull;
    if (save == null) {
      return json({
        'detail': {'error': 'no_such_save', 'message': 'That save is not in the list any more.'},
      }, 404);
    }
    // (the menu's revision is held first, under its lock: on another menu nothing else is looked at)
    if (sent['revision'] != priceRevision) {
      return json({
        'detail': {'error': 'stale', 'revision': priceRevision},
      }, 409);
    }
    if (save['ends'] != null) {
      return json({
        'detail': {
          'error': 'ends_by_itself',
          'message':
              'These prices end by themselves: the prices from before come back on their day. To have them '
              'back now, press End now under "Prices come back" on "Start on a day".',
        },
      }, 409);
    }
    final lines = {
      for (final line in (save['sizes'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (line['back'] != null) '${_kindOf(line)} ${line['id']}': line,
      for (final line in (save['options'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (line['back'] != null) 'option ${line['id']}': line,
    };
    if (lines.isEmpty) {
      return json({
        'detail': {
          'error': 'nothing_new',
          'message': 'There is nothing to put back: the menu has none of these prices as that change left them.',
        },
      }, 422);
    }
    // (what the screen showed against what the lines say: every line, at the price it would have)
    final shown = {
      for (final price in (sent['prices'] as List).cast<Map<String, dynamic>>())
        '${price['kind']} ${price['id']}': price['price'],
    };
    final asShown = shown.length == lines.length && shown.entries.every((one) => lines[one.key]?['back'] == one.value);
    if (!asShown) {
      return json({
        'detail': {'error': 'stale', 'revision': priceRevision},
      }, 409);
    }
    Map<String, dynamic> again(Map<String, dynamic> line) => {
      ...line,
      'was': line['now'],
      'now': line['back'],
      'has': line['back'],
      'back': line['now'], // (the menu has what this save left: it can be put back in its turn)
    };
    final sizes = [
      for (final MapEntry(:key, value: line) in lines.entries)
        if (!key.startsWith('option ')) again(line),
    ];
    final options = [
      for (final MapEntry(:key, value: line) in lines.entries)
        if (key.startsWith('option ')) again(line),
    ];
    bool up(Map<String, dynamic> line) => double.parse('${line['now']}') > double.parse('${line['was']}');
    final all = [...sizes, ...options];
    for (final line in lines.values) {
      line['has'] = line['back'];
      line['back'] = null;
    }
    listed.insert(0, {
      'save': listed.map((save) => save['save'] as int).reduce((a, b) => a > b ? a : b) + 1,
      'at': putBackAt,
      'by': putBackBy,
      'up': all.where(up).length,
      'down': all.where((line) => !up(line)).length,
      'sizes': sizes,
      'options': options,
    });
    priceRevision = priceRevision! + 1;
    if (putBackDeaf) throw http.ClientException('no answer came back', request.url);
    return json({'put_back': id, 'prices': all.length, 'saves': listed, 'revision': priceRevision});
  }

  /// What a line among the sizes is called in what a screen sends of it: a size, and a menu's own price for one
  /// where the line says the menu.
  static String _kindOf(Map<String, dynamic> line) => line['menu'] == null ? 'size' : 'menu';

  /// What a read of the prices that wait says beside them: what ran, the menu's revision, and what this hub can
  /// keep a price of. (Nothing of a hub from before it listed what ran.)
  Map<String, dynamic> get _aheadSays => {
    if (pricesRan != null) ...{'ran': pricesRan, 'revision': pricesRevision, 'kinds': ?pricesKinds},
  };

  /// The lines of a set for the [prices] a screen sent to be kept, each named by its id.
  static List<Map<String, dynamic>> _keptSizes(List<Map<String, dynamic>> prices) => [
    for (final price in prices)
      if (price['kind'] != 'option')
        {
          'id': price['id'],
          'category': price['kind'] == 'size' ? 'Kept' : 'On ${_menuOf(price)}',
          if (price['kind'] == 'menu') 'menu': _menuOf(price),
          'dish': price['id'],
          'size': null,
          'was': '1.00',
          'now': price['price'],
        },
  ];
  static String _menuOf(Map<String, dynamic> price) {
    final code = '${price['id']}'.split(':').first;
    return code[0].toUpperCase() + code.substring(1);
  }

  static List<Map<String, dynamic>> _keptOptions(List<Map<String, dynamic>> prices) => [
    for (final price in prices)
      if (price['kind'] == 'option')
        {'id': price['id'], 'group': 'Kept options', 'option': price['id'], 'was': '1.00', 'now': price['price']},
  ];

  static final _aheadSet = RegExp(r'^/admin/menu/prices-ahead/(\d+)$');
  static final _aheadName = RegExp(r'^/admin/menu/prices-ahead/(\d+)/name$');
  static final _aheadNow = RegExp(r'^/admin/menu/prices-ahead/(\d+)/(now|start)$');
  static final _aheadAdd = RegExp(r'^/admin/menu/prices-ahead/(\d+)/prices$');

  /// A name as the hub keeps one: on one line, and none (null) for nothing or only room.
  static String? _nameKept(Object? sent) {
    final name = sent is String ? sent.trim().replaceAll(RegExp(r'\s+'), ' ') : '';
    return name.isEmpty ? null : name;
  }

  /// The calls of new prices that start on a day ([pricesAhead]).
  Future<http.Response> _pricesAhead(http.Request request) async {
    final path = request.url.path;
    final auth = request.headers['authorization'];
    final listed = pricesAhead;
    if (listed == null) return json({'detail': 'Not Found'}, 404);
    if (path == '/admin/menu/prices-ahead' && request.method == 'GET') {
      if (pricesAheadDown) throw noWay;
      pricesAheadAsks++;
      pricesAheadAuths.add(auth);
      if (pricesAheadHeld != null) await pricesAheadHeld!.future;
      if (_noManager(auth) case final refused?) return refused;
      return json({'waiting': pricesAhead, ..._aheadSays});
    }
    if (path == '/admin/menu/prices-ahead' && request.method == 'POST') {
      pricesKeptAuths.add(auth);
      if (pricesKeptHeld != null) await pricesKeptHeld!.future;
      if (_noManager(auth) case final refused?) return refused;
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      if (refusePricesKept case (final status, final detail)?) return json({'detail': detail}, status);
      if (pricesStaleChecked && sent['revision'] != pricesRevision) {
        return json({
          'detail': {'error': 'stale', 'revision': pricesRevision},
        }, 409);
      }
      pricesKept.add(sent);
      final prices = (sent['prices'] as List).cast<Map<String, dynamic>>();
      final set = {
        'id': 100 + pricesKept.length,
        'day': sent['day'],
        // (a hub older than a last day keeps the prices without one, and its list names none)
        if (!pricesNoLast) ...{'last': sent['last'], 'back_from': null},
        // (and one older than names keeps them without a name)
        if (!pricesNoName) 'name': _nameKept(sent['name']),
        'saved_at': '2026-12-11T19:00:00',
        'by': 'Mike',
        'up': prices.length,
        'down': 0,
        'sizes': _keptSizes(prices),
        'options': _keptOptions(prices),
      };
      listed
        ..add(set)
        ..sort((a, b) => '${a['day']}'.compareTo('${b['day']}'));
      if (pricesKeptDeaf) throw http.ClientException('no answer came back', request.url);
      return json({'kept': set, 'waiting': listed}, 201);
    }
    if (path == '/admin/menu/prices-ahead/print' && request.method == 'POST') {
      if (pricePrintHeld != null) await pricePrintHeld!.future;
      if (_noManager(auth) case final refused?) return refused;
      final asked = jsonDecode(request.body) as Map<String, dynamic>;
      pricesAheadPrints.add(asked);
      if (pricePrinter == null) {
        return json({
          'detail': {'error': 'no_printer', 'message': 'No printer is set up for this location.'},
        }, 409);
      }
      if (!listed.any((set) => set['id'] == asked['id'])) {
        return json({
          'detail': {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'},
        }, 404);
      }
      return json({
        'job_id': 'ahead-${pricesAheadPrints.length}',
        'id': asked['id'],
        'printed_at': {'id': 'front', 'name': pricePrinter},
      }, 202);
    }
    final toName = _aheadName.firstMatch(path);
    if (toName != null && request.method == 'PUT') {
      if (pricesNameDown) throw noWay;
      pricesNamedAuths.add(auth);
      if (pricesNameHeld != null) await pricesNameHeld!.future;
      if (pricesNoName) return json({'detail': 'Not Found'}, 404);
      if (_noManager(auth) case final refused?) return refused;
      final id = int.parse(toName.group(1)!);
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      pricesNamed.add((id, sent));
      if (refusePricesName case (final status, final detail)?) return json({'detail': detail}, status);
      final asked = _nameKept(sent['name']);
      final name = asked == null ? null : pricesNameAs ?? asked;
      if (name != null && name.length > 40) {
        return json({
          'detail': {'error': 'bad_name', 'message': 'Use a name of 40 letters at the most.'},
        }, 422);
      }
      var found = false;
      for (final sets in [listed, ?pricesRan]) {
        final at = sets.indexWhere((set) => set['id'] == id);
        if (at < 0) continue;
        sets[at] = {...sets[at], 'name': name}; // (a copy: what a screen read before is not changed under it)
        found = true;
      }
      if (!found) {
        return json({
          'detail': {'error': 'no_such_set', 'message': 'Those prices are not kept here.'},
        }, 404);
      }
      return json({'named': id, 'name': name, 'waiting': listed, ..._aheadSays});
    }
    final toAdd = _aheadAdd.firstMatch(path);
    if (toAdd != null && request.method == 'POST') {
      pricesAddedAuths.add(auth);
      if (pricesAddHeld case final held?) await held.future;
      if (pricesNoAdd) return json({'detail': 'Not Found'}, 404);
      if (_noManager(auth) case final refused?) return refused;
      final id = int.parse(toAdd.group(1)!);
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      pricesAdded.add((id, sent));
      if (refusePricesAdd case (final status, final detail)?) return json({'detail': detail}, status);
      http.Response no(int status, String word, String words) => json({
        'detail': {'error': word, 'message': words},
      }, status);
      final at = listed.indexWhere((set) => set['id'] == id);
      if (at < 0) return no(404, 'no_such_set', 'Those prices do not wait any more.');
      final set = listed[at];
      if (pricesStarted.contains(id)) {
        listed.removeAt(at);
        return no(
          409,
          'started',
          'Those prices started already: they are on the menu now. To change one, type it in its box and press Save.',
        );
      }
      if (pricesStaleChecked && sent['revision'] != pricesRevision) {
        return json({
          'detail': {'error': 'stale', 'revision': pricesRevision},
        }, 409);
      }
      if (set['back_from'] != null) {
        return no(
          409,
          'comes_back',
          'Those prices come back after a stretch of days: no new price is added to them. Keep the new prices '
              'for a day of their own.',
        );
      }
      if (sent['day'] != set['day'] || sent['last'] != set['last']) {
        return no(
          409,
          'changed',
          'The days of those prices were changed since this list was read, here or at another terminal. '
              'Nothing was added: look at the list, then keep the new prices again.',
        );
      }
      final prices = (sent['prices'] as List).cast<Map<String, dynamic>>();
      Set<String> has(Map<String, dynamic> one) => {
        for (final size in (one['sizes'] as List).cast<Map<String, dynamic>>()) '${_kindOf(size)} ${size['id']}',
        for (final option in (one['options'] as List).cast<Map<String, dynamic>>()) 'option ${option['id']}',
      };
      for (final price in prices) {
        final what = '${price['kind']} ${price['id']}';
        if (has(set).contains(what)) {
          return no(
            409,
            'already_waits',
            '${price['id']} already has a new price among these prices. To change one, press it in the list.',
          );
        }
        if (listed.any((other) => other['id'] != id && has(other).contains(what))) {
          return no(
            409,
            'already_waits',
            '${price['id']} already has a new price that waits for another day. Take those prices back first, '
                'then keep these.',
          );
        }
      }
      // (a copy: what a screen read before is not changed under it)
      final after = {
        ...set,
        'up': (set['up'] as int? ?? 0) + prices.length,
        'changed_at': '2026-12-20T16:30:00',
        'changed_by': pricesChangedBy,
        'sizes': [...set['sizes'] as List, ..._keptSizes(prices)],
        'options': [...set['options'] as List, ..._keptOptions(prices)],
      };
      listed[at] = after;
      if (pricesAddDeaf) throw http.ClientException('no answer came back', request.url);
      return json({'added': after, 'waiting': listed});
    }
    final toEnd = _aheadNow.firstMatch(path);
    if (toEnd != null && request.method == 'POST') {
      final start = toEnd.group(2) == 'start'; // (prices that wait for their first day; else an end)
      (start ? pricesBegunAuths : pricesEndedAuths).add(auth);
      if ((start ? pricesStartHeld : pricesEndHeld) case final held?) await held.future;
      if (start ? pricesNoStart : pricesNoEnd) return json({'detail': 'Not Found'}, 404);
      if (_noManager(auth) case final refused?) return refused;
      final id = int.parse(toEnd.group(1)!);
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      (start ? pricesBegun : pricesEnded).add((id, sent));
      if ((start ? refusePricesStart : refusePricesEnd) case (final status, final detail)?) {
        return json({'detail': detail}, status);
      }
      final set = listed.where((set) => set['id'] == id).firstOrNull;
      if (set == null) {
        return json({
          'detail': {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'},
        }, 404);
      }
      if (pricesStarted.contains(id)) {
        listed.remove(set);
        return json({
          'detail': {
            'error': 'started',
            'message':
                'Those prices started already: they are on the menu now. To change one, type it in its box '
                'and press Save.',
          },
        }, 409);
      }
      if (start && set['back_from'] != null) {
        return json({
          'detail': {
            'error': 'comes_back',
            'message': 'Those prices come back after a stretch of days. To have them back now, end that stretch.',
          },
        }, 409);
      }
      if (!start && set['back_from'] == null) {
        return json({
          'detail': {
            'error': 'not_running',
            'message': 'Those prices have not started, so there is nothing to end. To drop them, take them back.',
          },
        }, 409);
      }
      // (what the screen showed against what the set lists: every line, at the price it would have)
      final shown = {
        for (final price in (sent['prices'] as List).cast<Map<String, dynamic>>())
          '${price['kind']} ${price['id']}': price['price'],
      };
      final lists = {
        for (final size in (set['sizes'] as List).cast<Map<String, dynamic>>())
          '${_kindOf(size)} ${size['id']}': size['now'],
        for (final option in (set['options'] as List).cast<Map<String, dynamic>>())
          'option ${option['id']}': option['now'],
      };
      final asShown = shown.length == lists.length && shown.entries.every((one) => lists[one.key] == one.value);
      if (sent['revision'] != pricesRevision || !asShown) {
        return json({
          'detail': {'error': 'stale', 'revision': pricesRevision},
        }, 409);
      }
      listed.remove(set);
      pricesRevision++;
      if (start) {
        // (kept among what waits, which the hub lists the soonest day first)
        if (pricesBegunBack case final back?) {
          listed
            ..add(back)
            ..sort((one, other) => '${one['day']}'.compareTo('${other['day']}'));
        }
      } else if (pricesEndRan case final ran?) {
        pricesRan = [ran, ...?pricesRan];
      }
      if (start ? pricesStartDeaf : pricesEndDeaf) throw http.ClientException('no answer came back', request.url);
      return json({
        start ? 'started' : 'ended': id,
        'waiting': listed,
        'ran': pricesRan ?? const <Object>[],
        'revision': pricesRevision,
        'kinds': ?pricesKinds,
      });
    }
    final one = _aheadSet.firstMatch(path);
    if (one != null && request.method == 'DELETE') {
      if (pricesBackHeld != null) await pricesBackHeld!.future;
      if (_noManager(auth) case final refused?) return refused;
      final id = int.parse(one.group(1)!);
      pricesTakenBack.add(id);
      if (pricesStarted.contains(id)) {
        listed.removeWhere((set) => set['id'] == id);
        return json({
          'detail': {
            'error': 'started',
            'message':
                'Those prices started already: they are on the menu now. To change one, type it in its box '
                'and press Save.',
          },
        }, 409);
      }
      if (!listed.any((set) => set['id'] == id)) {
        return json({
          'detail': {'error': 'no_such_set', 'message': 'Those prices are not kept here.'},
        }, 404);
      }
      listed.removeWhere((set) => set['id'] == id);
      return json({'taken_back': id, 'waiting': listed});
    }
    if (one != null && request.method == 'PUT') {
      pricesChangedAuths.add(auth);
      if (pricesChangeHeld != null) await pricesChangeHeld!.future;
      if (pricesChangeOld) return json({'detail': 'Method Not Allowed'}, 405);
      if (_noManager(auth) case final refused?) return refused;
      final id = int.parse(one.group(1)!);
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      pricesChanged.add((id, sent));
      if (refusePricesChange case (final status, final detail)?) return json({'detail': detail}, status);
      if (pricesStarted.contains(id)) {
        listed.removeWhere((set) => set['id'] == id);
        return json({
          'detail': {
            'error': 'started',
            'message':
                'Those prices started already: they are on the menu now. To change one, type it in its box '
                'and press Save.',
          },
        }, 409);
      }
      final at = listed.indexWhere((set) => set['id'] == id);
      if (at < 0) {
        return json({
          'detail': {'error': 'no_such_set', 'message': 'Those prices do not wait any more.'},
        }, 404);
      }
      // (a copy: what a screen read before is not changed under it)
      final set = {
        ...listed[at],
        'sizes': [...(listed[at]['sizes'] as List).cast<Map<String, dynamic>>()],
        'options': [...(listed[at]['options'] as List).cast<Map<String, dynamic>>()],
      };
      var another = false;
      if (sent['day'] case final String day when day != set['day']) {
        set['day'] = day;
        another = true;
      }
      // its last day: a day, or "none" for none; prices that come back have none of their own
      if (sent['last'] case final String last when !pricesNoLast) {
        if (set['back_from'] != null && last != 'none') {
          return json({
            'detail': {
              'error': 'bad_day',
              'message': 'These are prices that come back: they have no last day of their own.',
            },
          }, 422);
        }
        final ends = last == 'none' ? null : pricesLastAs ?? last;
        if (ends != set['last']) {
          set['last'] = ends;
          another = true;
        }
      }
      for (final price in ((sent['prices'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
        final option = price['kind'] == 'option';
        final lines = (set[option ? 'options' : 'sizes']! as List).cast<Map<String, dynamic>>();
        final n = lines.indexWhere((line) => line['id'] == price['id'] && (option || _kindOf(line) == price['kind']));
        if (n < 0) {
          return json({
            'detail': {
              'error': 'bad_price',
              'message': "These prices have none for ${price['kind']} '${price['id']}'. Read the list again.",
            },
          }, 422);
        }
        if (price['price'] == lines[n]['now']) continue;
        another = true;
        if (price['price'] == null || price['price'] == lines[n]['was']) {
          lines.removeAt(n);
        } else {
          lines[n] = {...lines[n], 'now': price['price']};
        }
      }
      final left = [...(set['sizes']! as List), ...(set['options']! as List)].cast<Map<String, dynamic>>();
      if (left.isEmpty) {
        return json({
          'detail': {
            'error': 'nothing_new',
            'message': 'That would leave no new price in this set. Take the set back instead.',
          },
        }, 422);
      }
      if (another) {
        bool up(Map<String, dynamic> line) => double.parse('${line['now']}') > double.parse('${line['was']}');
        set
          ..['up'] = left.where(up).length
          ..['down'] = left.length - left.where(up).length
          ..['changed_at'] = '2026-12-11T18:30:00'
          ..['changed_by'] = pricesChangedBy;
        listed
          ..[at] = set
          ..sort((a, b) => '${a['day']}'.compareTo('${b['day']}'));
      }
      if (pricesChangeDeaf) throw http.ClientException('no answer came back', request.url);
      return json({'changed': another ? set : listed[at], 'waiting': listed});
    }
    return json({'detail': 'Not Found'}, 404);
  }

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path;
    if (path == '/orders') {
      final listed = orders.map(answeredOrder).toList();
      if (leftOpen == null) return json({'orders': listed});
      return request.url.queryParameters['recent'] == 'true'
          ? json({'orders': listed, 'left_open': _leftCount})
          : json({
              'orders': [...listed, ...leftOpen!.values.expand((rows) => rows).map(_leftListed)],
            });
    }
    if (path == '/orders/left-open' && leftOpen != null) return json(_leftList());
    if (path == '/orders/left-open/close' && leftOpen != null) return _closeLeft(request);
    if (path.startsWith('/admin/menu/prices-ahead')) return _pricesAhead(request);
    if (_priceBack.firstMatch(path) case final back? when request.method == 'POST') {
      return _putPricesBack(request, int.parse(back.group(1)!));
    }
    if (path.startsWith('/texts')) {
      if ((request.url.queryParameters['q'] ?? '').isNotEmpty) await textsFoundHeld?.future;
      if ((request.url.queryParameters['as'] ?? '').isNotEmpty) await textMadeHeld?.future;
      return _texts(request);
    }
    if (path == '/customers/lookup') {
      final known = customers[phoneDigits(request.url.queryParameters['phone'])];
      if (known != null) return json(known);
    }
    if (path == '/customers/match') return _matchNumbers(request);
    if (path == '/customers/tags' && ringTags != null) {
      if (tagsDown) throw noWay;
      final digits = phoneDigits(request.url.queryParameters['phone']);
      tagAsks.add(digits);
      return json({'phone': digits, 'tags': ringTags![digits] ?? const <String>[]});
    }
    final spendOn = _spendOn.firstMatch(path);
    if (spendOn != null) {
      if (spendOffer == null) return json({'detail': 'Not Found'}, 404);
      spendAsks.add(spendOn.group(1)!);
      return json({'order_id': spendOn.group(1), ...spendOffer!});
    }
    final whoSits = _seatedOn.firstMatch(path);
    if (whoSits != null) {
      if (!seatedCall || (bookings == null && parties == null)) return json({'detail': 'Not Found'}, 404);
      if (tableTagsDown) throw noWay;
      final id = whoSits.group(1)!;
      seatedAsks.add(id);
      return json(_whoSits(id));
    }
    final whoPays = _payerOf.firstMatch(path);
    if (whoPays != null && request.method == 'POST') {
      if (!payerCall) return json({'detail': 'Not Found'}, 404);
      if (payerDown) throw noWay;
      final id = whoPays.group(1)!;
      final body = (jsonDecode(request.body) as Map).cast<String, dynamic>();
      final party = body['party'] as String? ?? '';
      final sits = (_whoSits(id)['parties'] as List).cast<Map<String, dynamic>>();
      final found = sits.where((row) => row['key'] == party).firstOrNull;
      if (found == null) {
        return json({
          'detail': {'error': 'unknown_party', 'message': 'This party does not sit on this check any more.'},
        }, 404);
      }
      if (found['listed'] != true) {
        return json({
          'detail': {'error': 'no_number', 'message': '${found['name']} left no phone number.'},
        }, 409);
      }
      payerSaid.add((id, party, body['pays'] != false, body['staff_id'] as String? ?? ''));
      if (body['pays'] != false) {
        payers[id] = party;
      } else if (payers[id] == party) {
        payers.remove(id);
      }
      return json(_whoSits(id));
    }
    final seatedOn = _tableTags.firstMatch(path);
    if (seatedOn != null) {
      if (ringTags == null) return json({'detail': 'Not Found'}, 404);
      if (tableTagsDown) throw noWay;
      final id = seatedOn.group(1)!;
      tableTagAsks.add(id);
      final tags = <String, String>{};
      for (final row in [...?bookings, ...?parties]) {
        if (row['seated_ms'] == null || row['order_id'] != id) continue;
        for (final tag in ringTags![phoneDigits(row['phone'] as String?)] ?? const <String>[]) {
          tags.putIfAbsent(tag.toLowerCase(), () => tag);
        }
      }
      return json({
        'order_id': id,
        'tags': tags.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())),
      });
    }
    if (path == '/notes' || path.startsWith('/notes/')) return _notes(request);
    if (path == '/hub/staff' || path.startsWith('/hub/staff/')) return _staff(request);
    if (path == '/screens' || path.startsWith('/screens/')) return _screens(request);
    if (path == '/hub/keys' ||
        path.startsWith('/hub/keys/') ||
        path.startsWith('/hub/online/accounts') ||
        path.startsWith('/hub/online/push/') ||
        path.startsWith('/hub/texts/way') ||
        path == '/hub/texts/try' ||
        path == '/hub/shipday/try') {
      return _keys(request);
    }
    if (path == '/shipday' || path.startsWith('/shipday/')) return _shipday(request);
    if (path == '/push/status' || path == '/push/test') return _push(request);
    if (path == '/online/fetch' && onlineFetchHeld != null && !onlineDown) await onlineFetchHeld!.future;
    if (path.startsWith('/online/')) return _online(request);
    if (path == '/hub/machine') {
      machineAsks.add(request.headers['authorization']);
      final now = machine;
      return now == null ? json({'detail': 'Not Found'}, 404) : json(now);
    }
    if (path == '/waitlist' || path.startsWith('/waitlist/')) {
      if (partyTextHeld != null && path.endsWith('/text')) await partyTextHeld!.future;
      return _waitlist(request);
    }
    if (path == '/reservations' || path.startsWith('/reservations/')) return _reservations(request);
    if (path == '/logbook' || path.startsWith('/logbook/')) return _logbook(request);
    if (path == '/waste' || path.startsWith('/waste/') || path == '/reports/waste') return _waste(request);
    if (path == '/contests' || path == '/settings/contests' || path.startsWith('/reports/contests/')) {
      return _contests(request);
    }
    if (path == '/signin' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map;
      final tagUid = body['tag_uid'] as String?;
      if (tagUid != null) {
        if (tagsLockedFor != null) {
          return json({
            'detail': {'error': 'locked', 'seconds': tagsLockedFor},
          }, 423);
        }
        final owner = tags[tagUid.toUpperCase()];
        if (owner == null) {
          return json({
            'detail': {'error': 'unknown_credential'},
          }, 401);
        }
        return json({...owner, 'method': 'tag'});
      }
      final pin = body['pin'];
      pins.add(pin as String? ?? '');
      if (guidePinsOff != null && const ['2222', '3333', '9999'].contains(pin)) {
        return json({
          'detail': {'error': 'demo_pin', 'message': guidePinsOff},
        }, 401);
      }
      if (pin != '1111') {
        return json({
          'detail': {'error': 'unknown_credential'},
        }, 401);
      }
      return json({'staff_id': 's1', 'name': 'Amy', 'role': 'server', 'method': 'pin'});
    }
    if (!faces &&
        (path.startsWith('/faces') ||
            path.startsWith('/admin/staff') ||
            path == '/settings/faces' ||
            path == '/settings/presence')) {
      return json({'detail': 'Not Found'}, 404);
    }
    if (path == '/signin/face' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      frames.add(body);
      final answer = faceAnswers.isEmpty
          ? {'face': false, 'reason': 'no_face', 'candidate': null, 'score': null, 'signed_in': null}
          : faceAnswers[frames.length - 1 < faceAnswers.length ? frames.length - 1 : faceAnswers.length - 1];
      return json(answer);
    }
    if (_samples.hasMatch(path) && request.method == 'POST') {
      faceAuth = request.headers['authorization'];
      final id = _samples.firstMatch(path)!.group(1)!;
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      enrolled.add((id, body['replace'] as bool? ?? false));
      final n = enrolled.where((e) => e.$1 == id).length;
      final answer = enrollAnswers.isEmpty
          ? {'accepted': true, 'reason': null, 'samples': n, 'wanted': 5, 'done': n >= 5, 'looks_like': null}
          : enrollAnswers[n - 1 < enrollAnswers.length ? n - 1 : enrollAnswers.length - 1];
      if (answer['accepted'] == true) {
        for (final s in staffList) {
          if (s['staff_id'] == id) s['face'] = {'samples': answer['samples'], 'updated_at': 1730000000.0, 'stale': 0};
        }
      }
      return json(answer);
    }
    if (_tag.hasMatch(path) && request.method == 'PUT') {
      faceAuth = request.headers['authorization'];
      final id = _tag.firstMatch(path)!.group(1)!;
      final uid = ((jsonDecode(request.body) as Map)['tag_uid'] as String).toUpperCase();
      if (tagTakenBy != null) {
        return json({
          'detail': {'error': 'tag_taken', 'name': tagTakenBy, 'message': "That tag is $tagTakenBy's"},
        }, 409);
      }
      tagged.add((id, uid));
      final clean = uid.replaceAll(RegExp(r'[\s:-]'), ''); // the hub keeps the id without separators
      final ends = clean.substring(clean.length - 4);
      for (final s in staffList) {
        if (s['staff_id'] == id) s['tag'] = {'enrolled': true, 'ends': ends, 'updated_at': 1730000000.0};
      }
      return json({
        'staff_id': id,
        'tag': {'enrolled': true, 'ends': ends, 'updated_at': 1730000000.0},
      });
    }
    if (_tag.hasMatch(path) && request.method == 'DELETE') {
      faceAuth = request.headers['authorization'];
      final id = _tag.firstMatch(path)!.group(1)!;
      tagsForgotten.add(id);
      for (final s in staffList) {
        if (s['staff_id'] == id) s['tag'] = {'enrolled': false, 'ends': null, 'updated_at': 0.0};
      }
      return json({'staff_id': id, 'removed': 1});
    }
    if (_face.hasMatch(path) && request.method == 'DELETE') {
      faceAuth = request.headers['authorization'];
      final id = _face.firstMatch(path)!.group(1)!;
      forgotten.add(id);
      for (final s in staffList) {
        if (s['staff_id'] == id) s['face'] = {'samples': 0, 'updated_at': 0.0, 'stale': 0};
      }
      return json({'staff_id': id, 'removed': 1});
    }
    if (_ops.hasMatch(path)) {
      final id = _ops.firstMatch(path)!.group(1)!;
      final ops = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
      readOperations(ops); // each against what its kind declares (test/operations.dart)
      sent.addAll(ops.map((op) => (id, op)));
      batches.add(ops);
      if (stepsHeld != null) await stepsHeld!.future;
      final taken = _tableTaken(ops);
      final again = [
        if (paidAlready != null)
          for (final op in ops)
            if (op['kind'] == 'pay') op,
      ];
      if (taken.isEmpty) {
        _apply(id, [...ops]..removeWhere(again.contains));
        if (refuseMarks == null) _made(id, ops);
        _moveOnFloor(id, ops);
      }
      final refused = [
        ...taken,
        ..._exempt(id, ops),
        ..._spend(id, ops),
        for (final op in again)
          {
            'op_id': op['op_id'],
            'error': 'invalid_payment',
            'problems': [
              {'code': 'paid_already', 'message': paidAlready},
            ],
          },
        if (refuseMarks != null)
          for (final op in ops)
            if (op['kind'] == 'done')
              {
                'op_id': op['op_id'],
                'error': 'invalid_operation',
                'problems': [
                  {'code': 'bad_request', 'message': refuseMarks},
                ],
              },
      ];
      final left = {for (final r in refused) r['op_id']};
      return json({
        'accepted': [
          for (final op in ops)
            if (!left.contains(op['op_id'])) op['op_id'],
        ],
        if (refused.isNotEmpty) 'refused': refused,
        'cursor': sent.length,
      }, 202);
    }
    if (_bill.hasMatch(path)) {
      if (bill == null) return json({'detail': 'Not Found'}, 404);
      if (refuseBill != null) {
        return json({
          'detail': {'error': 'no_printer', 'message': refuseBill},
        }, 409);
      }
      final body = jsonDecode(request.body) as Map;
      final asked = body['printer'] as String?;
      bills.add((_bill.firstMatch(path)!.group(1)!, asked));
      billChecks.add(body['check'] as int?);
      final checks = (check?['checks'] as List?)?.length ?? 0;
      return json({
        'job_id': 'bill-${bills.length}',
        'status': 'queued',
        'bills': body['check'] != null || checks == 0 ? 1 : checks,
        'printed_at': _billAt(asked),
      }, 202);
    }
    if (_check.hasMatch(path)) return json(check ?? _addedUp(_check.firstMatch(path)!.group(1)!));
    if (path.startsWith('/menu/items/')) {
      final code = path.split('/').last;
      return json(items[code] ?? fixture('item_${code.toLowerCase()}'));
    }
    if (_prefs.hasMatch(path) && request.method == 'PUT') {
      final id = _prefs.firstMatch(path)!.group(1)!;
      final saved = jsonDecode(request.body) as Map<String, dynamic>;
      prefsSaved.add((id, saved));
      return json({'staff_id': id, 'preferences': saved});
    }
    if (path == '/orders/ahead') {
      if (ahead == null) return json({'detail': 'no such order'}, 404);
      final counts = leftOpen != null && request.url.queryParameters['recent'] == 'true';
      return json({...ahead!, if (counts) 'left_open': _leftCount});
    }
    if (path == '/guest-display/showing') {
      if (!guestDisplays) return json({'detail': 'Not Found'}, 404);
      final said = jsonDecode(request.body) as Map<String, dynamic>;
      final screen = said['device'] as String, order = said['order_id'] as String?;
      showingSaid.add((screen, order));
      screenShows(screen, order);
      return json({'device': screen, 'order_id': order});
    }
    if (path == '/guest-display/displays') {
      final seen = guestDisplaysSeen;
      return !guestDisplays || seen == null ? json({'detail': 'Not Found'}, 404) : json({'displays': seen});
    }
    if (path == '/guest-display/tip') {
      if (!guestDisplays) return json({'detail': 'Not Found'}, 404);
      final tap = jsonDecode(request.body) as Map<String, dynamic>;
      guestTaps.add(tap);
      final status = onGuestTap?.call(tap) ?? 200;
      return status == 200
          ? json({'order': guestViews[tap['order_id']]})
          : json({
              'detail': {'error': 'not_offered'},
            }, status);
    }
    if (path == '/guest-display') {
      if (!guestDisplays) return json({'detail': 'Not Found'}, 404);
      final of = request.url.queryParameters['of'] ?? '';
      guestReadBy.add(request.url.queryParameters['by'] ?? '');
      final open = showing[of.toLowerCase()], left = guestLeft[of.toLowerCase()];
      return json({
        'of': of,
        'known': !screensOff.contains(of),
        'head': guestHead,
        'showing': open,
        'order': guestViews[open],
        'guest': guestHosts[open],
        'left': left == null
            ? null
            : {
                'order_id': left,
                'paid_in_full': guestViews[left]?['paid_in_full'] == true,
                'name': guestHosts[left]?['name'] ?? '',
              },
      });
    }
    if (path == '/kitchen/screen') {
      if (kitchen == null) return json({'detail': 'Not Found'}, 404);
      return json(_kitchenScreen((request.url.queryParameters['stations'] ?? '').split(',')));
    }
    if (path == '/kitchen/pass') {
      if (kitchen == null || !kitchenPassKnown) return json({'detail': 'Not Found'}, 404);
      final watched = (request.url.queryParameters['stations'] ?? '').split(',').where((code) => code.isNotEmpty);
      return json(_kitchenScreen(watched.toList(), pass: true));
    }
    if (path == '/deliveries/runs') {
      if (runs == null) return json({'detail': 'Not Found'}, 404);
      final day = request.url.queryParameters['day'] ?? runsToday;
      return json(
        runs![day] ??
            {'day': day, 'runs': 0, 'delivered': 0, 'back': 0, 'out': 0, 'no_driver': 0, 'drivers': <dynamic>[]},
      );
    }
    if (path == '/orders/ahead/prep') {
      if (prep == null) return json({'detail': 'Not Found'}, 404);
      final day = request.url.queryParameters['day'] ?? '';
      return json(
        prep![day] ??
            {
              'day': day,
              'orders': <dynamic>[],
              'count': 0,
              'guests': 0,
              'dishes': 0,
              'unsent': 0,
              'stations': <dynamic>[],
            },
      );
    }
    if (path == '/orders/ahead/prep/print') {
      if (prep == null) return json({'detail': 'Not Found'}, 404);
      if (refusePrep != null) {
        return json({
          'detail': {'error': 'no_printer', 'message': refusePrep},
        }, 409);
      }
      final body = jsonDecode(request.body) as Map;
      prepPrints.add((body['day'] as String? ?? '', body['printer'] as String?));
      return json({
        'job_id': 'prep-${prepPrints.length}',
        'day': body['day'],
        'printed_at': {'id': 'front', 'name': 'Takeout'},
      }, 202);
    }
    if (_pack.hasMatch(path)) {
      if (packSheets == null) return json({'detail': 'Not Found'}, 404);
      if (refusePack != null) {
        return json({
          'detail': {'error': 'no_printer', 'message': refusePack},
        }, 409);
      }
      packSheets!.add(_pack.firstMatch(path)!.group(1)!);
      return json({
        'job_id': 'pack-${packSheets!.length}',
        'printed_at': {'id': 'front', 'name': 'Takeout'},
      }, 202);
    }
    if (_labels.hasMatch(path)) {
      if (bagLabels == null) return json({'detail': 'Not Found'}, 404);
      if (refuseLabels != null) {
        return json({
          'detail': {'error': 'no_printer', 'message': refuseLabels},
        }, 409);
      }
      final bags = (jsonDecode(request.body) as Map)['bags'];
      bagLabels!.add((_labels.firstMatch(path)!.group(1)!, bags));
      return json({
        'job_id': 'labels-${bagLabels!.length}',
        'bags': bags,
        'printed_at': {'id': 'front', 'name': 'Takeout'},
      }, 202);
    }
    if (_order.hasMatch(path)) {
      final id = _order.firstMatch(path)!.group(1)!;
      final order = orders.where((o) => o['order_id'] == id).firstOrNull;
      return order == null ? json({'detail': 'not found'}, 404) : json(answeredOrder(order));
    }
    if (_calls.hasMatch(path)) {
      if (calls == null) return json({'detail': 'Not Found'}, 404);
      final id = _calls.firstMatch(path)!.group(1)!;
      callsAsks.add(id);
      final order = orders.where((o) => o['order_id'] == id).firstOrNull;
      if (order == null) {
        return json({
          'detail': {'error': 'unknown_id', 'message': 'There is no such check.'},
        }, 404);
      }
      return json({
        'order_id': id,
        'phone': phoneDigits(((order['fields'] as Map?)?['phone'])?.toString()),
        'linked': true,
        'problem': callsProblem,
        'calls': calls![id] ?? const <Map<String, dynamic>>[],
      });
    }
    if (_callAudio.hasMatch(path)) {
      if (calls == null) return json({'detail': 'Not Found'}, 404);
      final found = _callAudio.firstMatch(path)!;
      final (id, call) = (found.group(1)!, found.group(2)!);
      audioAsks.add(call);
      audioAuth = request.headers['authorization'];
      final token = (audioAuth ?? '').replaceFirst('Bearer ', '');
      final role = token == 'tok-admin'
          ? 'manager'
          : people.values.where((person) => 'tok-${person.$1}' == token).firstOrNull?.$3;
      if (role == null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, 401);
      }
      if (!heldBy(role).contains('calls')) {
        return json({
          'detail': {'error': 'not_allowed', 'role': role, 'power': 'calls'},
        }, 403);
      }
      final refuse = refuseAudio;
      if (refuse != null) {
        if (refuseAudioOnce) refuseAudio = null;
        return json({
          'detail': {'error': refuse.$2, 'message': 'no'},
        }, refuse.$1);
      }
      final sound = (calls![id] ?? const []).any((c) => c['id'] == call) ? callAudio[call] : null;
      if (sound == null) {
        return json({
          'detail': {'error': 'unknown_call', 'message': "That call is not one of this order's."},
        }, 404);
      }
      return http.Response.bytes(sound, 200, headers: const {'content-type': 'audio/mpeg'});
    }
    if (_history.hasMatch(path)) {
      if (histories == null) return json({'detail': 'Not Found'}, 404);
      historyAuth = request.headers['authorization'];
      if (refuseHistory != null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, refuseHistory!);
      }
      final id = _history.firstMatch(path)!.group(1)!;
      historyAsks.add(id);
      final history = histories![id];
      if (history != null) return json(history);
      return json({
        'detail': {'error': 'unknown_id', 'message': 'There is no such check.'},
      }, 404);
    }
    if (_photo.hasMatch(path) && request.method == 'GET') {
      photoAuth = request.headers['authorization'];
      // as the hub: a session of whoever holds `history`
      if (photoAuth == null || photoAuthOver) return json(_signIn, 401);
      final picture = eventPhotos[_photo.firstMatch(path)!.group(1)!];
      return picture == null ? json({'detail': 'no such photo'}, 404) : http.Response.bytes(picture, 200);
    }
    if (path == '/reports/day' || path == '/reports/day/print') {
      if (days == null) return json({'detail': 'Not Found'}, 404);
      dayAuth = request.headers['authorization'];
      if (refuseDay != null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, refuseDay!);
      }
      if (path == '/reports/day/print') {
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        dayPrints.add(asked);
        if (dayPrinter == null) {
          return json({
            'detail': {'error': 'no_printer', 'message': 'No printer is set up for this location.'},
          }, 409);
        }
        return json({
          'job_id': 'day-${dayPrints.length}',
          'day': asked['day'] ?? dayRunning,
          'printed_at': {'id': 'front', 'name': dayPrinter},
        }, 202);
      }
      final asked = request.url.queryParameters['day'] ?? '';
      dayAsks.add(asked);
      final day = asked.isEmpty ? dayRunning : asked;
      final none = {'day': day, 'today': day == dayRunning, 'now_ms': clockNow, 'sales': const {}, 'money': const {}};
      return json(_countsLeft(request, days![asked] ?? none));
    }
    if (path == '/reports/guests') {
      if (guests == null) return json({'detail': 'Not Found'}, 404);
      guestsAuth = request.headers['authorization'];
      if (refuseGuests != null) return turnedAway(refuseGuests!, salesRefusal);
      guestsAsks++;
      if (guestsHeld != null) await guestsHeld!.future;
      return json(paidChecks == null ? guests! : {...guests!, 'waiting': _waiting()});
    }
    if (paidChecks != null && (path == '/reports/guests/payers' || path.startsWith('/reports/guests/payers/'))) {
      return _paid(request, path);
    }
    if (path == '/reports/guests/tags' && request.method == 'GET' && tagBox && guests != null) {
      return _tagBox(request);
    }
    if (handChanges != null && guests != null) {
      if (path == '/reports/guests/points' && request.method == 'GET') return _handList(request);
      if (request.method == 'POST' && path.startsWith('/reports/guests/') && path.endsWith('/points')) {
        return _byHand(request, path.substring('/reports/guests/'.length, path.length - '/points'.length));
      }
    }
    if (path.startsWith('/reports/guests/')) {
      if (guests == null) return json({'detail': 'Not Found'}, 404);
      if (request.method == 'PUT') {
        // a hub that lists guests and keeps no tags yet has nothing to write them with
        if (guests!['tags'] is! List) return json({'detail': 'Method Not Allowed'}, 405);
        return _keepGuest(request, path.substring('/reports/guests/'.length));
      }
      guestsAuth = request.headers['authorization'];
      final phone = path.substring('/reports/guests/'.length);
      guestAsks.add(phone);
      if (guestHeld != null) await guestHeld!.future;
      if (refuseGuest != null) return turnedAway(refuseGuest!, salesRefusal);
      final detail = guestDetails[phone];
      if (detail == null) {
        return json({
          'detail': {'error': 'no_guest', 'message': 'No visit from this number in the last year.'},
        }, 404);
      }
      // a hub that keeps what is typed about a guest says how they are reached, and what of it was typed
      if (_types) return json({'email': '', 'address': '', 'typed': guestTyped[phone] ?? const {}, ...detail});
      return json(detail);
    }
    if (path == '/reports/dishes/weeks') {
      if (weeks == null) return json({'detail': 'Not Found'}, 404);
      weeksAsks += 1;
      weeksAuth = request.headers['authorization'];
      final dish = request.url.queryParameters['dish'];
      weeksDishes.add(dish);
      if (weeksHeld != null) await weeksHeld!.future;
      // (a test may take the weeks away while the answer is held: the asking then fails)
      if (weeks == null) return json({'detail': 'Not Found'}, 404);
      if (dish != null && dishWeeks != null) {
        final its = dishWeeks![dish];
        if (its == null) {
          return json({
            'detail': {'error': 'unknown_dish', 'message': 'The menu has no such dish now.'},
          }, 422);
        }
        return json({'weeks': its, 'dish': weeksDishSaid ?? dish, 'sizes': ?dishSizes[dish], 'now_ms': 0});
      }
      return json({'weeks': weeks, 'sizes': ?dishSizes[''], 'now_ms': 0});
    }
    if (path == '/reports/dishes') {
      if (dishes == null) return json({'detail': 'Not Found'}, 404);
      dishesAuth = request.headers['authorization'];
      if (refuseDishes != null) {
        return json({
          'detail': {'error': refuseDishes == 422 ? 'too_long' : 'sign_in', 'message': salesRefusal},
        }, refuseDishes!);
      }
      final from = request.url.queryParameters['from'], to = request.url.queryParameters['to'];
      final asked = from == null && to == null ? '' : '${from ?? to}..${to ?? from}';
      dishesAsks.add(asked);
      if (dishesHeld != null) await dishesHeld!.future;
      final first = DateTime.parse('${from ?? to ?? dayRunning}T00:00:00Z');
      final last = DateTime.parse('${to ?? from ?? dayRunning}T00:00:00Z');
      final back = Duration(days: 7 * ((last.difference(first).inDays + 7) ~/ 7));
      String name(DateTime day) => day.toIso8601String().substring(0, 10);
      return json(
        dishes![asked] ??
            {
              'span': {'first': name(first), 'last': name(last), 'running': name(last) == dayRunning},
              'before': {'first': name(first.subtract(back)), 'last': name(last.subtract(back))},
              'dishes': <Object>[],
              'categories': <Object>[],
              'max_days': 92,
              'now_ms': clockNow,
            },
      );
    }
    if (path == '/reports/suggestions') {
      if (suggestions == null) return json({'detail': 'Not Found'}, 404);
      suggestionsAuth = request.headers['authorization'];
      if (refuseSuggestions != null) {
        return json({
          'detail': {'error': refuseSuggestions == 422 ? 'too_long' : 'sign_in', 'message': salesRefusal},
        }, refuseSuggestions!);
      }
      final from = request.url.queryParameters['from'], to = request.url.queryParameters['to'];
      final asked = from == null && to == null ? '' : '${from ?? to}..${to ?? from}';
      suggestionsAsks.add(asked);
      if (suggestionsHeld != null) await suggestionsHeld!.future;
      final first = from ?? to ?? dayRunning, last = to ?? from ?? dayRunning;
      return json(
        suggestions![asked] ??
            {
              'from': first,
              'to': last,
              'days': DateTime.parse(last).difference(DateTime.parse(first)).inDays + 1,
              'running': last == dayRunning,
              'taken': 0,
              'amount': '0.00',
              'dishes': <Object>[],
              'staff': <Object>[],
              'max_days': 92,
              'now_ms': clockNow,
            },
      );
    }
    if (path == '/reports/kitchen') {
      if (kitchenTimes == null) return json({'detail': 'Not Found'}, 404);
      kitchenTimesAuth = request.headers['authorization'];
      if (refuseKitchenTimes != null) {
        return json({
          'detail': {'error': refuseKitchenTimes == 422 ? 'too_long' : 'sign_in', 'message': salesRefusal},
        }, refuseKitchenTimes!);
      }
      final from = request.url.queryParameters['from'], to = request.url.queryParameters['to'];
      final asked = from == null && to == null ? '' : '${from ?? to}..${to ?? from}';
      kitchenTimesAsks.add(asked);
      if (kitchenTimesHeld != null) await kitchenTimesHeld!.future;
      final first = DateTime.parse('${from ?? to ?? dayRunning}T00:00:00Z');
      final last = DateTime.parse('${to ?? from ?? dayRunning}T00:00:00Z');
      final back = Duration(days: 7 * ((last.difference(first).inDays + 7) ~/ 7));
      String name(DateTime day) => day.toIso8601String().substring(0, 10);
      return json(
        kitchenTimes![asked] ??
            {
              'span': {'first': name(first), 'last': name(last), 'running': name(last) == dayRunning},
              'before': {'first': name(first.subtract(back)), 'last': name(last.subtract(back))},
              'late_min': 0,
              'max_days': 92,
              'now_ms': clockNow,
            },
      );
    }
    if (path == '/reports/today') {
      if (today == null) return json({'detail': 'Not Found'}, 404);
      todayAsks += 1;
      todayAuth = request.headers['authorization'];
      if (refuseToday != null) {
        return json({
          'detail': refuseToday == 403
              ? {'error': 'not_allowed', 'role': 'host', 'power': 'reports'}
              : {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, refuseToday!);
      }
      final day = today!['day'];
      return json(day is Map<String, dynamic> ? {...today!, 'day': _countsLeft(request, day)} : today!);
    }
    if (path == '/reports/sales/sheet') {
      if (sheets == null) return json({'detail': 'Not Found'}, 404);
      sheetAuth = request.headers['authorization'];
      if (refuseSheet != null) {
        return json({
          'detail': {'error': 'sign_in', 'message': 'sign in with a manager PIN'},
        }, refuseSheet!);
      }
      final from = request.url.queryParameters['from'], to = request.url.queryParameters['to'];
      final asked = from == null && to == null ? '' : '${from ?? to}..${to ?? from}';
      sheetAsks.add(asked);
      if (sheetHeld != null) await sheetHeld!.future;
      final first = DateTime.parse('${from ?? to ?? dayRunning}T00:00:00Z');
      final last = DateTime.parse('${to ?? from ?? dayRunning}T00:00:00Z');
      String name(DateTime day) => day.toIso8601String().substring(0, 10);
      return json(
        sheets![asked] ??
            {
              'first': name(first),
              'last': name(last),
              'running': name(last) == dayRunning,
              'columns': ['Day', 'Checks', 'Total'],
              'rows': [
                for (var day = first; !day.isAfter(last); day = day.add(const Duration(days: 1)))
                  [name(day), '0', '0.00'],
              ],
              'total': ['Total', '0', '0.00'],
              'max_days': 92,
              'now_ms': clockNow,
            },
      );
    }
    if (path == '/reports/sales') {
      if (sales == null) return json({'detail': 'Not Found'}, 404);
      salesAuth = request.headers['authorization'];
      if (refuseSales != null) {
        return json({
          'detail': {'error': refuseSales == 422 ? 'too_long' : 'sign_in', 'message': salesRefusal},
        }, refuseSales!);
      }
      final from = request.url.queryParameters['from'], to = request.url.queryParameters['to'];
      final asked = from == null && to == null ? '' : '${from ?? to}..${to ?? from}';
      salesAsks.add(asked);
      if (salesHeld != null) await salesHeld!.future;
      final first = DateTime.parse('${from ?? to ?? dayRunning}T00:00:00Z');
      final last = DateTime.parse('${to ?? from ?? dayRunning}T00:00:00Z');
      final back = Duration(days: 7 * ((last.difference(first).inDays + 7) ~/ 7));
      String name(DateTime day) => day.toIso8601String().substring(0, 10);
      return json(
        sales![asked] ??
            {
              'span': {'first': name(first), 'last': name(last), 'running': name(last) == dayRunning},
              'before': {'first': name(first.subtract(back)), 'last': name(last.subtract(back))},
              'max_days': 92,
              'now_ms': clockNow,
            },
      );
    }
    if (path.startsWith('/timeclock/') || path == '/settings/time_clock') {
      if (timeClock == null) return json({'detail': 'Not Found'}, 404);
      if (path == '/settings/time_clock') {
        if (request.method == 'PUT') {
          timeClockAuth = request.headers['authorization'];
          timeClock = {...timeClock!, ...jsonDecode(request.body) as Map<String, dynamic>};
        }
        return json(timeClock!);
      }
      if (path == '/timeclock/punch') return _punch(jsonDecode(request.body) as Map<String, dynamic>);
      if (path == '/timeclock/report') {
        clockAuth = request.headers['authorization'];
        return _clockReport(request.url);
      }
      if (path == '/timeclock/shifts') return _changeShift(request, null);
      final shift = _shift.firstMatch(path);
      if (shift != null) return _changeShift(request, shift.group(1));
    }
    switch (path) {
      case '/settings/coursing':
        if (coursingHeld != null) await coursingHeld!.future;
        if (request.method == 'PUT') {
          coursingAuth = request.headers['authorization'];
          if (refuse != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuse},
            }, 422);
          }
          coursing = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return json({...coursing, 'by_dish': coursesDishes});
      case '/settings/seats':
        if (seats == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          seatsAuth = request.headers['authorization'];
          seats = (jsonDecode(request.body) as Map<String, dynamic>)['enabled'] as bool;
        }
        return json({'enabled': seats});
      case '/settings/pin_entry':
        if (pinAuto == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          pinAutoAuth = request.headers['authorization'];
          pinAuto = (jsonDecode(request.body) as Map<String, dynamic>)['auto_confirm'] as bool;
        }
        return json({'auto_confirm': pinAuto});
      case '/settings/text_previews':
        final previews = textPreviews;
        if (previews == null || textFilesOld) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          textPreviewsAuth = request.headers['authorization'];
          final sent = jsonDecode(request.body) as Map<String, dynamic>;
          textPreviews = {'links': sent['links'] as bool, 'maps': sent['maps'] as bool};
        }
        return json(textPreviews!);
      case '/settings/shipday':
        if (shipdayMoves == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          shipdayMovesAuth = request.headers['authorization'];
          final sent = jsonDecode(request.body) as Map<String, dynamic>;
          shipdaySaved.add(sent);
          // what the body does not name stays as it stands; a hub from before the second switch takes the
          // first alone, as it reads no other
          shipdayMoves = sent['moves_checks'] as bool? ?? shipdayMoves;
          if (shipdayTells != null) shipdayTells = sent['tells_ready'] as bool? ?? shipdayTells;
          if (shipdayPickup case final typed?) {
            shipdayPickup = {
              'name': (sent['pickup_name'] as String? ?? typed['name']!).trim(),
              'address': (sent['pickup_address'] as String? ?? typed['address']!).trim(),
            };
          }
          if (shipday case final picture?) {
            shipday = {
              ...picture,
              'moves_checks': shipdayMoves,
              'tells_ready': ?shipdayTells,
              if (picture.containsKey('pickup')) 'pickup': shipdayPickupTold,
            };
          }
        }
        return json({
          'moves_checks': shipdayMoves,
          'tells_ready': ?shipdayTells,
          if (shipdayPickup case final typed?) ...{
            'pickup_name': typed['name'],
            'pickup_address': typed['address'],
            'pickup': shipdayPickupTold,
            'pickup_default': shipdayPickupKnown,
          },
        });
      case '/settings/quotes':
        if (request.method == 'PUT') quotes = jsonDecode(request.body) as Map<String, dynamic>;
        return json(quotesOut);
      case '/settings/rush':
        if (!quotes.containsKey('rush')) return json({'detail': 'Not Found'}, 404);
        rushAuth = request.headers['authorization'];
        final minutes = (jsonDecode(request.body) as Map)['minutes'] as int;
        rushSet.add(minutes);
        final until = DateTime.now().add(const Duration(hours: 6)).millisecondsSinceEpoch;
        quotes = {
          ...quotes,
          'rush': minutes > 0 ? {'minutes': minutes, 'until': until, 'by': 'Mike'} : null,
        };
        return json(quotesOut);
      case '/settings/kitchen_screens':
        if (kitchen == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          kitchenMinutesAuth = request.headers['authorization'];
          if (refuseKitchenMinutes != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseKitchenMinutes},
            }, 422);
          }
          kitchenMinutes = {...kitchenMinutes, ...jsonDecode(request.body) as Map<String, dynamic>};
        }
        return json(kitchenMinutes);
      case '/settings/guest_display':
        if (guestDisplayRules == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          guestDisplayRulesAuth = request.headers['authorization'];
          if (refuseGuestDisplayRules != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseGuestDisplayRules},
            }, 422);
          }
          guestDisplayRules = {...guestDisplayRules!, ...jsonDecode(request.body) as Map<String, dynamic>};
        }
        return json(guestDisplayRules!);
      case '/settings/floor_plan':
        if (!floorEditor) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'GET') return json(floorPlanNow);
        floorPlanAuth = request.headers['authorization'];
        if (floorPlanAuth != 'Bearer tok-admin') {
          return json({
            'detail': {'error': 'not_allowed'},
          }, 403);
        }
        if (refuseFloorPlan case (final status, final error, final message)) {
          return json({
            'detail': {'error': error, 'message': message},
          }, status);
        }
        if (request.method == 'DELETE') {
          floorDrawn = null;
        } else {
          final sent = jsonDecode(request.body) as Map<String, dynamic>;
          floorPlansSent.add(sent);
          floorDrawn = _cleanFloor(sent);
        }
        return json(floorPlanNow);
      case '/settings/table_timers':
        if (tableTimers == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          tableTimersAuth = request.headers['authorization'];
          if (refuseTableTimers != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseTableTimers},
            }, 422);
          }
          tableTimers = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return json(tableTimers!);
      case '/settings/voids':
        if (voids == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          voidsAuth = request.headers['authorization'];
          if (refuseVoids != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseVoids},
            }, 422);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          voids = {
            ...body,
            // a reason new on the screen gets its id from its name, as the hub gives it
            'reasons': [
              for (final r in body['reasons'] as List)
                {
                  ...r as Map,
                  'id': r['id'] ?? (r['name'] as String).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
                },
            ],
          };
        }
        return json(voids!);
      case '/settings/bag':
        if (bag == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          bagAuth = request.headers['authorization'];
          if (refuseBag != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseBag},
            }, 422);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          bag = {
            ...body,
            if ((body['question'] as String? ?? '').isEmpty) 'question': 'What goes in the bag?',
            // a choice new on the screen gets its id from its name, as the hub gives it
            'choices': [
              for (final c in body['choices'] as List)
                {
                  ...c as Map,
                  'id': c['id'] ?? (c['name'] as String).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-'),
                },
            ],
          };
        }
        return json(bag!);
      case '/settings/delivery_fee':
        if (deliveryFees == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          deliveryFeesAuth = request.headers['authorization'];
          if (refuseDeliveryFees != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseDeliveryFees},
            }, 422);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final had = deliveryFees!;
          deliveryFees = {
            ...body,
            // kept in order of how far they reach, each as the hub writes it
            'bands': [
              for (final band in (body['bands'] as List).cast<Map>())
                {'up_to': _reach(band['up_to']), 'fee': double.parse('${band['fee']}').toStringAsFixed(2)},
            ]..sort((a, b) => double.parse(a['up_to']!).compareTo(double.parse(b['up_to']!))),
            // a hub that knows the lookup says whether it has a map service and whether it looks up
            if (had.containsKey('maps')) ...{
              'maps': had['maps'],
              'lookup': had['maps'] == true && '${body['origin'] ?? ''}'.isNotEmpty,
              if (had.containsKey('services')) 'services': had['services'],
            } else
              'origin': null,
          }..removeWhere((key, value) => key == 'origin' && value == null);
        }
        return json(deliveryFees!);
      case '/delivery/distance':
        return _distance(request);
      case '/settings/drive_lookups':
        return _driveLookups(request);
      case '/addresses/suggest':
        return _suggest(request);
      case '/addresses/whole':
        final wholes = addressWholes;
        if (wholes == null) return json({'detail': 'Not Found'}, 404);
        if (addressesDown) throw noWay;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        wholeAsks.add(body);
        await wholeWaits?.future;
        return json({'parts': wholes[body['ref']]});
      case '/settings/address_list':
        if (addressList == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          addressListAuth = request.headers['authorization'];
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final had = addressList!;
          final services = had['services'] as List?;
          if (services == null) {
            final google = body['google'] == true;
            addressList = {...had, 'google': google, 'asks': google && had['service'] == true};
          } else {
            // one that is not named stays as it is, and so do how far nearby reaches and the order
            addressSaved.add(body);
            final ordered = had['order'] is List;
            final asked = ordered && body['order'] is List ? (body['order'] as List).cast<String>() : const <String>[];
            final all = services.cast<Map<String, dynamic>>();
            addressList = addressListOf(
              [
                for (final one in [
                  for (final name in asked) ...all.where((one) => one['name'] == name),
                  ...all.where((one) => !asked.contains(one['name'])),
                ])
                  {
                    ...one,
                    'on': body[one['name']] is bool ? body[one['name']] : one['on'],
                    'asks': (body[one['name']] is bool ? body[one['name']] : one['on']) == true && one['key'] == true,
                  },
              ],
              near: had['near_miles'] == null ? null : ((body['near_miles'] ?? had['near_miles']) as num).toDouble(),
              origin: had['origin_set'] != false,
              ordered: ordered,
            );
          }
        }
        return json(addressList!);
      case '/settings/points':
        return _points(request);
      case '/settings/food_cost':
        if (foodCost == null) return json({'detail': 'Not Found'}, 404);
        foodCostAuth = request.headers['authorization'];
        if (request.method != 'PUT') {
          foodCostAsks++;
          return json(foodCost!);
        }
        if (foodCostDown) throw noWay;
        foodCostSaveAuths.add(foodCostAuth);
        if (foodCostHeld != null) await foodCostHeld!.future;
        if (_noManager(foodCostAuth) case final refused?) return refused;
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        foodCostSaves.add(sent);
        if (refuseFoodCost != null) {
          return json({
            'detail': {'error': 'bad_value', 'message': refuseFoodCost},
          }, 422);
        }
        // (a hub that keeps a food cost for a category keeps what it has where nothing is said of them, and
        // drops a category sent with none; one from before it reads the location's alone. The same of the
        // dishes that have their own, on a hub that keeps those.)
        foodCost = {
          'aim_percent': sent['aim_percent'],
          for (final own in const ['categories', 'dishes'])
            if (foodCost![own] case final Map kept)
              own: sent[own] is Map
                  ? {for (final MapEntry(:key, :value) in (sent[own] as Map).entries) key: ?value}
                  : kept,
        };
        onFoodCost?.call(sent);
        return json(foodCost!);
      case '/settings/food_cost/dish':
      case '/settings/food_cost/category':
        // (one dish's number or one category's: the same call but for whose it is)
        final ofDish = request.url.path.endsWith('/dish');
        final whose = ofDish ? 'dish' : 'category', all = ofDish ? 'dishes' : 'categories';
        final older = foodCost == null || (ofDish ? noDishFoodCost : noCategoryFoodCost);
        if (older || request.method != 'PUT') return json({'detail': 'Not Found'}, 404);
        if (dishFoodCostDown) throw noWay;
        final auth = request.headers['authorization'];
        (ofDish ? dishFoodCostAuths : categoryFoodCostAuths).add(auth);
        if (dishFoodCostHeld != null) await dishFoodCostHeld!.future;
        if (_noManager(auth) case final refused?) return refused;
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        (ofDish ? dishFoodCostSaves : categoryFoodCostSaves).add(sent);
        if (refuseDishFoodCost != null) {
          return json({
            'detail': {'error': 'bad_value', 'message': refuseDishFoodCost},
          }, 422);
        }
        // (the one dish or category is given its number or loses it; the location's and every other
        // category's and dish's are what they were)
        final own = <String, dynamic>{...?(foodCost![all] as Map?)?.cast<String, dynamic>()};
        if (sent['aim_percent'] == null) {
          own.remove(sent[whose]);
        } else {
          own[sent[whose] as String] = sent['aim_percent'];
        }
        foodCost = {...foodCost!, all: own};
        onDishFoodCost?.call(sent);
        return json(foodCost!);
      case '/admin/menu':
        if (adminMenuDown) throw noWay;
        adminMenuAsks++;
        adminMenuAuths.add(request.headers['authorization']);
        if (adminMenuHeld != null) await adminMenuHeld!.future;
        if (_noManager(request.headers['authorization']) case final refused?) return refused;
        if (adminMenu == null) return json({'detail': 'Internal Server Error'}, 500);
        return json(adminMenu!);
      case '/admin/menu/history':
        if (menuHistoryDown) throw noWay;
        final saves = menuHistory;
        if (saves == null) return json({'detail': 'Not Found'}, 404);
        if (menuHistoryHeld != null) await menuHistoryHeld!.future;
        if (_noManager(request.headers['authorization']) case final refused?) return refused;
        final before = request.url.queryParameters['before'];
        menuHistoryAsks.add(before);
        final left = saves.where((save) => before == null || (save['save'] as int) < int.parse(before)).toList();
        return json({'saves': left.take(menuHistoryPage).toList(), 'older': left.length > menuHistoryPage});
      case '/admin/menu/price-changes':
        if (priceChangesDown) throw noWay;
        if (priceChanges == null) return json({'detail': 'Not Found'}, 404);
        priceChangeAsks.add(request.url.queryParameters['saves'] ?? '');
        // (an answer that is held back says the list as it was when it was asked for, as a hub's does)
        final listed = json({'saves': priceChanges, 'revision': ?priceRevision});
        if (priceChangesHeld != null) await priceChangesHeld!.future;
        if (_noManager(request.headers['authorization']) case final refused?) return refused;
        return listed;
      case '/admin/menu/price-changes/print':
        if (priceChanges == null) return json({'detail': 'Not Found'}, 404);
        if (pricePrintHeld != null) await pricePrintHeld!.future;
        if (_noManager(request.headers['authorization']) case final refused?) return refused;
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        pricePrints.add(asked);
        if (pricePrinter == null) {
          return json({
            'detail': {'error': 'no_printer', 'message': 'No printer is set up for this location.'},
          }, 409);
        }
        if (!priceChanges!.any((save) => save['save'] == asked['save'])) {
          return json({
            'detail': {'error': 'no_such_save', 'message': 'That save is not in the list any more.'},
          }, 404);
        }
        return json({
          'job_id': 'prices-${pricePrints.length}',
          'save': asked['save'],
          'printed_at': {'id': 'front', 'name': pricePrinter},
        }, 202);
      case '/admin/menu/changes':
        if (menuSaveDown) throw noWay;
        final auth = request.headers['authorization'];
        menuSaveAuths.add(auth);
        if (menuSaveHeld != null) await menuSaveHeld!.future;
        if (_noManager(auth) case final refused?) return refused;
        final sent = jsonDecode(request.body) as Map<String, dynamic>;
        if (refuseMenuSave != null) {
          return json({
            'detail': {
              'error': 'menu_problems',
              'errors': [
                {'code': 'check', 'message': refuseMenuSave},
              ],
              'warnings': <Object>[],
            },
          }, 422);
        }
        // (somebody saved the menu since whoever sends this read it)
        if (sent['revision'] != null && sent['revision'] != adminMenu!['revision']) {
          return json({
            'detail': {'error': 'stale', 'revision': adminMenu!['revision']},
          }, 409);
        }
        menuSaves.add(sent);
        // each definition put stands in the place of the one with its key, and the menu is one revision on
        final catalog = (adminMenu!['catalog'] as Map).cast<String, dynamic>();
        for (final change in (sent['changes'] as List).cast<Map<String, dynamic>>()) {
          final kind = change['kind'] as String;
          final rows = [...(catalog[kind] as List? ?? const []).cast<Map<String, dynamic>>()];
          if (change['op'] == 'put') {
            final data = (change['data'] as Map).cast<String, dynamic>();
            final key = keyOf(kind, data);
            final at = rows.indexWhere((row) => row['key'] == key);
            final row = {'key': key, ...data};
            at < 0 ? rows.add(row) : rows[at] = row;
          } else {
            rows.removeWhere((row) => row['key'] == change['key']);
          }
          catalog[kind] = rows;
        }
        adminMenu = {...adminMenu!, 'catalog': catalog, 'revision': (adminMenu!['revision'] as int) + 1};
        onMenuSave?.call(sent);
        return json({
          'revision': adminMenu!['revision'],
          'updated': (sent['changes'] as List).length,
          'errors': <Object>[],
          'warnings': <Object>[],
        });
      case '/settings/address_list/try':
        if (addressList == null) return json({'detail': 'Not Found'}, 404);
        addressTries++;
        final asked = request.body.isEmpty ? null : (jsonDecode(request.body) as Map<String, dynamic>)['service'];
        addressTried.add(asked as String?);
        final services = addressList!['services'] as List?;
        final name = services == null ? 'google' : asked ?? 'google'; // an older hub tries Google whatever is named
        final key = services == null
            ? addressList!['service'] == true
            : services.cast<Map<String, dynamic>>().any((one) => one['name'] == name && one['key'] == true);
        if (!key) {
          return json({
            'detail': {
              'error': 'no_service',
              'message': name == 'google'
                  ? 'this hub has no Google Maps key'
                  : 'this hub has no key for ${addressTitles[name]}',
            },
          }, 409);
        }
        return json({...addressTry, 'service': name});
      case '/settings/live_drive':
        if (liveDrive == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          liveDriveAuth = request.headers['authorization'];
          if (refuseLiveDrive != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseLiveDrive},
            }, 422);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final had = liveDrive!;
          final live = body['enabled'] == true && had['traffic'] == true && had['origin'] == true;
          liveDrive = {...had, 'enabled': body['enabled'] == true, 'before': body['before'], 'live': live};
          // the fee's answer says it too, on a hub that knows of live traffic
          if (deliveryFees?.containsKey('live') ?? false) deliveryFees = {...deliveryFees!, 'live': live};
        }
        return json(liveDrive!);
      case '/settings/cent_rounding':
        if (centRule == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          centRuleAuth = request.headers['authorization'];
          if (refuseCentRule != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseCentRule},
            }, 422);
          }
          centRule = (jsonDecode(request.body) as Map<String, dynamic>)['rule'] as String;
        }
        return json({'rule': centRule, 'rules': centRules, 'standard': 'half_away_from_zero'});
      case '/settings/kitchen_notes':
        if (kitchenNotes == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          kitchenNotesAuth = request.headers['authorization'];
          if (refuseKitchenNotes != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseKitchenNotes},
            }, 422);
          }
          kitchenNotes = [...(jsonDecode(request.body) as Map<String, dynamic>)['notes'] as List].cast<String>();
        }
        return json({'notes': kitchenNotes});
      case '/settings/waste':
        if (waste == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          wasteReasonsAuth = request.headers['authorization'];
          if (refuseWasteReasons != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseWasteReasons},
            }, 422);
          }
          wasteReasons = [...(jsonDecode(request.body) as Map<String, dynamic>)['reasons'] as List].cast<String>();
        }
        return json({
          'reasons': wasteReasons,
          'limits': {'reasons': 12, 'reason': 24},
        });
      case '/reports/adjustments':
        if (report == null) return json({'detail': 'Not Found'}, 404);
        reportAuth = request.headers['authorization'];
        if (reportAuth == null) return json(_signIn, 401); // as the hub: a session of whoever holds `reports`
        return json({'discounts': <Object>[], 'charges': <Object>[], ...report!});
      case '/settings/desk_phones':
        if (request.method == 'PUT') {
          deskPhonesAuth = request.headers['authorization'];
          if (refuseDeskPhones != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseDeskPhones},
            }, 422);
          }
          deskPhones = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return json(deskPhones);
      case '/settings/tickets':
        if (ticketWords == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          ticketWordsAuth = request.headers['authorization'];
          if (refuseTicketWords != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseTicketWords},
            }, 422);
          }
          ticketWords = {...ticketWords!, ...jsonDecode(request.body) as Map<String, dynamic>};
        }
        return json(ticketWords!);
      case '/settings/ticket_skips':
        if (ticketSkips == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          ticketSkipsAuth = request.headers['authorization'];
          if (refuseTicketSkips != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseTicketSkips},
            }, 422);
          }
          final asked = jsonDecode(request.body) as Map<String, dynamic>;
          ticketSkips = {
            'screens': [
              for (final screen in (asked['screens'] as List).cast<Map<String, dynamic>>())
                if ((screen['stations'] as List).isNotEmpty) screen,
            ],
          };
        }
        return json(ticketSkips!);
      case '/settings/bill':
        if (bill == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          billAuth = request.headers['authorization'];
          if (refuseBill != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseBill},
            }, 422);
          }
          final asked = jsonDecode(request.body) as Map<String, dynamic>;
          bill = {...bill!, ...asked, 'prints_at': asked['printer'] ?? bill!['usual']};
        }
        return json(bill!);
      case '/settings/restaurant':
        if (restaurant == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          restaurantAuth = request.headers['authorization'];
          if (refuseRestaurant != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refuseRestaurant},
            }, 422);
          }
          final asked = jsonDecode(request.body) as Map<String, dynamic>;
          restaurantSaves.add(asked);
          restaurant = {...restaurant!, ...asked, 'saved': true};
        }
        return json(restaurant!);
      case '/print/bill-sample':
        billAuth = request.headers['authorization'];
        final tried = jsonDecode(request.body) as Map<String, dynamic>;
        billSamples.add(tried);
        final at = (bill!['printers'] as List).cast<Map<String, dynamic>>().firstWhere(
          (p) => p['id'] == (tried['printer'] ?? bill!['usual']),
        );
        return json({'job_id': 'sample-${billSamples.length}', 'status': 'queued', 'printed_at': at}, 202);
      case '/settings/print_layouts':
        if (printLayouts == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          printLayoutsAuth = request.headers['authorization'];
          if (refusePrintLayouts != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refusePrintLayouts},
            }, 422);
          }
          final asked = jsonDecode(request.body) as Map<String, dynamic>;
          printLayouts = {
            ...printLayouts!,
            'profiles': asked['profiles'] ?? printLayouts!['profiles'],
            'logos': asked['logos'] ?? printLayouts!['logos'],
          };
        }
        // (as the hub says a ticket in one line: what it is, how much, the first two dishes, and who has it)
        final autoTickets = [
          for (final o in orders)
            if ((o['lines'] as Map?)?.isNotEmpty == true)
              () {
                final f = (o['fields'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
                final ls = ((o['lines'] as Map).values).cast<Map<String, dynamic>>().toList();
                final tbl = (f['table'] ?? '').toString();
                final cust = (f['customer_name'] ?? '').toString();
                final no = f['order_no'];
                final dlv = f['handover'] == 'delivery' || f['order_type'] == 'delivery';
                final otype = dlv ? 'delivery' : (tbl.isNotEmpty ? 'dine_in' : 'takeout');
                final title = tbl.isNotEmpty
                    ? 'Table $tbl${f['guests'] != null ? ' (${f['guests']} guests)' : ''}'
                    : '${no != null ? '#$no ' : ''}$cust'.trim();
                final stations = <String>{
                  for (final l in ls)
                    if (l['station'] is String && (l['station'] as String).isNotEmpty) l['station'] as String,
                }.toList();
                final names = [for (final l in ls) '${(l['priced'] as Map?)?['name'] ?? l['item']}'];
                final many = ls.fold<int>(0, (sum, l) => sum + ((l['qty'] as int?) ?? 1));
                return {
                  'order_id': o['order_id'],
                  'title': title.isEmpty ? 'To-go order' : title,
                  'subtitle': [
                    dlv ? 'Delivery' : (tbl.isNotEmpty ? 'Dine-in' : 'To-go'),
                    '$many ${many == 1 ? 'dish' : 'dishes'}',
                    '${names.take(2).join(', ')}${names.length > 2 ? ' +${names.length - 2}' : ''}',
                    if (dlv && f['address'] != null)
                      '${f['address']}'
                    else if (f['server'] != null)
                      'Server ${f['server']}',
                  ].join(' · '),
                  'order_type': otype,
                  'status': o['status'] ?? 'open',
                  'stations': stations,
                };
              }(),
        ];
        return json({
          ...printLayouts!,
          if (textScale)
            'catalog': {
              ...(printLayouts!['catalog'] as Map? ?? const {}).cast<String, dynamic>(),
              'text_scale': [for (final step in textSteps) step.name],
              'text_stretches': ['tall', 'wide'],
            },
          'restaurant': ?sampledRestaurant,
          'existing_tickets': printLayouts!['existing_tickets'] ?? autoTickets,
        });
      case '/print/layouts/preview':
        printLayoutsAuth = request.headers['authorization'];
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        final profile = LayoutProfile.fromJson((asked['profile'] as Map).cast<String, dynamic>());
        final rawLogos = asked['logos'] as List? ?? (printLayouts?['logos'] as List? ?? const []);
        final logos = [
          for (final l in rawLogos)
            if (l is Map) LayoutLogo.fromJson(l.cast<String, dynamic>()),
        ];
        final orderId = asked['order_id'] as String?;
        if (orderId != null && orderId.isNotEmpty) {
          final order = orders.where((o) => o['order_id'] == orderId).firstOrNull;
          if (order == null) return json({'detail': 'no such order'}, 404);
          final f = (order['fields'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
          final stationFilter = asked['station'] as String?;
          final allLines = ((order['lines'] as Map?)?.values ?? const []).cast<Map<String, dynamic>>().toList();
          final chosenLines = stationFilter == null
              ? allLines
              : allLines.where((l) => l['station'] == stationFilter).toList();
          final tbl = (f['table'] ?? '').toString();
          final cust = (f['customer_name'] ?? '').toString();
          final srv = (f['server'] ?? '').toString();
          final addr = (f['address'] ?? '').toString();
          final encAddr = addr.isEmpty ? '' : Uri.encodeQueryComponent(addr);
          final ctx = <String, String>{
            'order_id': orderId,
            'short_id': orderId.length > 8 ? orderId.substring(orderId.length - 8) : orderId,
            'order_no': '${f['order_no'] ?? ''}',
            'ticket_no': '1',
            'table': tbl,
            'customer': cust,
            'server': srv,
            'station': stationFilter ?? 'Kitchen',
            'total': '42.00',
            'subtotal': '39.00',
            'due': '42.00',
            'address': addr,
            'address_url': encAddr,
            'maps_url': addr.isEmpty ? '' : 'https://maps.google.com/?q=$encAddr',
          };
          String interp(String s) => s.replaceAllMapped(RegExp(r'\{([a-z0-9_]+)\}'), (m) => ctx[m[1]] ?? m[0]!);
          final cols = profile.paperWidth == '58mm' ? 32 : 48;
          final steps = <Map<String, dynamic>>[
            if (cols != 48) {'k': 'paper', 'cols': cols},
          ];
          void emitMock(List<Map<String, dynamic>> target, LayoutElement el) {
            if (!el.enabled) return;
            if (el.isGrid) {
              final cellOut = <Map<String, dynamic>>[];
              for (final cell in el.cells) {
                final subSteps = <Map<String, dynamic>>[];
                for (final sub in cell.elements) {
                  emitMock(subSteps, sub);
                }
                if (subSteps.isEmpty && el.collapseEmpty) continue;
                cellOut.add({'flex': cell.flex, if (cell.invert) 'invert': true, 'steps': subSteps});
              }
              if (cellOut.any((c) => (c['steps'] as List).isNotEmpty)) {
                target.add({
                  'k': 'grid',
                  if (el.border != 'none') 'border': el.border,
                  if (el.valign != 'top') 'valign': el.valign,
                  'gap': el.gap,
                  'padding': el.padding,
                  'cells': cellOut,
                });
              }
            } else if (el.isBox) {
              final subSteps = <Map<String, dynamic>>[];
              for (final sub in el.elements) {
                emitMock(subSteps, sub);
              }
              if (subSteps.isNotEmpty || !el.collapseEmpty) {
                target.add({
                  'k': 'box',
                  if (el.style != 'solid') 'style': el.style,
                  'margin': el.margin,
                  'padding': el.padding,
                  if (el.invert) 'invert': true,
                  'steps': subSteps.isEmpty
                      ? [
                          {'k': 'line', 'text': ''},
                        ]
                      : subSteps,
                });
              }
            } else if (el.kind == 'custom_text') {
              final txt = interp(el.text).trim();
              if (txt.isNotEmpty) target.add({'k': 'line', 'text': txt, 'size': el.size, 'align': el.align});
            } else if (el.kind == 'barcode_2d') {
              if (el.usesDeliveryAddress && addr.isEmpty) return;
              final d = interp(el.data);
              target.add(_stepToJson(fallbackBarcodeStep(el, d)));
              final cap = interp(el.caption).trim();
              if (cap.isNotEmpty) target.add({'k': 'line', 'text': cap, 'size': 'small', 'align': el.align});
            } else if (el.isField) {
              final ph = (f['phone'] ?? '').toString();
              switch (el.field) {
                case 'station_header':
                  target.add({
                    'k': 'line',
                    'text': (stationFilter ?? 'KITCHEN').toUpperCase(),
                    'big': true,
                    'bold': true,
                    'center': true,
                  });
                case 'table_name' || 'table_order' || 'table_channel' || 'order_info':
                  if (tbl.isNotEmpty) target.add({'k': 'line', 'text': 'Table $tbl', 'bold': true});
                case 'order_number':
                  if (f['order_no'] != null) {
                    target.add({'k': 'line', 'text': '#${f['order_no']}', 'big': true, 'bold': true});
                  }
                case 'customer_name' || 'guests_customer' || 'order_banner' || 'order_customer' || 'customer_banner':
                  if (cust.isNotEmpty) target.add({'k': 'line', 'text': cust.toUpperCase(), 'big': true, 'bold': true});
                case 'delivery_address':
                  if (addr.isNotEmpty) target.add({'k': 'line', 'text': addr, 'bold': true});
                case 'customer_phone':
                  if (ph.isNotEmpty) target.add({'k': 'line', 'text': 'Phone $ph', 'bold': true});
                case 'server' || 'server_date':
                  if (srv.isNotEmpty) target.add({'k': 'line', 'text': 'Server $srv'});
                case 'dishes' || 'items':
                  for (final ln in (chosenLines.isEmpty ? allLines : chosenLines)) {
                    target.add({'k': 'line', 'text': '${ln['qty'] ?? 1} x ${ln['item']}', 'size': el.size});
                  }
              }
            }
          }

          for (final el in profile.elements) {
            emitMock(steps, el);
          }
          return json({
            'pages': [steps],
            'columns': cols,
          });
        }
        final pages = buildInstantPreview(
          profile,
          logos,
          scenario: asked['scenario'] as String?,
          restaurant: sampledRestaurant == null ? null : RestaurantDetails.fromJson(sampledRestaurant!),
        );
        return json({
          'pages': [
            for (final page in pages) [for (final step in page) _stepToJson(step)],
          ],
          'columns': profile.paperWidth == '58mm' ? 32 : 48,
        });
      case '/print/layouts/sample':
        printLayoutsAuth = request.headers['authorization'];
        final tried = jsonDecode(request.body) as Map<String, dynamic>;
        layoutSamples.add(tried);
        final list = ((printLayouts?['printers'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final at =
            list.where((p) => p['id'] == tried['printer']).firstOrNull ??
            (list.isNotEmpty ? list.first : const {'id': 'p1', 'name': 'Takeout'});
        return json({'job_id': 'layout-sample-${layoutSamples.length}', 'status': 'queued', 'printed_at': at}, 202);
      case '/print/layouts/logo':
        printLayoutsAuth = request.headers['authorization'];
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        final logo = LayoutLogo.emblem(
          (asked['name'] as String?) ?? 'Logo',
          id: 'logo-up-${(printLayouts?['logos'] as List? ?? const []).length + 1}',
        );
        return json(logo.toJson());
      case '/settings/printers':
        if (request.method == 'PUT') {
          printersAuth = request.headers['authorization'];
          if (refusePrinters != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refusePrinters},
            }, 422);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          var n = 0;
          printers = {
            ...body,
            'printers': [
              for (final p in body['printers'] as List) {...p as Map, 'id': (p['id'] as String?) ?? 'p${++n}'},
            ],
            'source': 'settings',
          };
        }
        return json(printers);
      case '/print/stations':
        return json(stations);
      case '/print/discover':
        printersAuth = request.headers['authorization'];
        scans.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json({'subnets': [], 'found': found});
      case '/print/identify':
        printersAuth = request.headers['authorization'];
        final address = (jsonDecode(request.body) as Map)['address'] as String;
        identified.add(address);
        return json({'address': address, ...identity});
      case '/print/log':
        if (printLog == null) return json({'detail': 'Not Found'}, 404);
        printLogAuth = request.headers['authorization'];
        final asked = request.url.queryParameters;
        printLogAsks.add(asked);
        final type = printLogTypes == null ? null : asked['type'];
        final q = printLogTypes == null ? '' : (asked['q'] ?? '').toLowerCase();
        var listed = [
          for (final p in printLog!)
            if ((asked['printer'] == null || p['printer'] == asked['printer']) &&
                (asked['only'] != 'trouble' ||
                    p['status'] != 'printed' ||
                    ((p['tries'] as int?) ?? 0) > 0 ||
                    ((p['printed_on'] ?? p['address']) != p['address'])) &&
                (type == null || _printTypes(p).contains(type)))
              if (q.isEmpty)
                p
              else if (_printFound(p, q) case final String where)
                {...p, if (where.isNotEmpty) 'found': where},
        ];
        final before = asked['before'];
        if (before != null) {
          final at = listed.indexWhere((p) => '${p['at_ms']}:${p['job_id']}' == before);
          listed = listed.sublist(at + 1);
        }
        final limit = int.parse(asked['limit'] ?? '50');
        final page = listed.take(limit).toList();
        return json({
          'prints': page,
          'next': listed.length > limit ? '${page.last['at_ms']}:${page.last['job_id']}' : null,
          'printers': logPrinters,
          'keeps_days': 14,
          'types': ?printLogTypes,
        });
      case '/print/log/paper':
        if (printLog == null) return json({'detail': 'Not Found'}, 404);
        printLogAuth = request.headers['authorization'];
        final job = request.url.queryParameters['job']!;
        paperAsks.add(job);
        if (++_papersOut > papersAtOnce) papersAtOnce = _papersOut;
        try {
          if (papersHeld != null) await papersHeld!.future;
          await Future<void>.value(); // a paper takes a moment: the next one is asked for meanwhile
        } finally {
          _papersOut--;
        }
        final entry = printLog!.where((p) => p['job_id'] == job).firstOrNull;
        if (entry == null || papers[job] == null) {
          return json({
            'detail': {'error': 'no_such_print', 'message': 'That print is no longer in the log.'},
          }, 404);
        }
        return json({...entry, 'pages': papers[job]});
      case '/print/log/reprint':
        if (printLog == null) return json({'detail': 'Not Found'}, 404);
        printLogAuth = request.headers['authorization'];
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        reprints.add(asked);
        final first = printLog!.where((p) => p['job_id'] == asked['job']).firstOrNull;
        if (first == null) {
          return json({
            'detail': {'error': 'no_such_print', 'message': 'That print is no longer in the log.'},
          }, 404);
        }
        if (refuseReprint != null) {
          return json({
            'detail': {'error': 'no_printer', 'message': refuseReprint, 'printers': logPrinters},
          }, 409);
        }
        final at = logPrinters.where((p) => p['id'] == (asked['printer'] ?? first['printer'])).firstOrNull;
        final made = {
          ...first,
          'job_id': 'reprint:${reprints.length}',
          'at_ms': (printLog!.first['at_ms'] as int) + 60000,
          'printer': at?['id'] ?? first['printer'],
          'name': at?['name'] ?? first['name'],
          'address': at?['address'] ?? first['address'],
          'status': 'waiting',
          'printed_ms': null,
          'printed_on': '',
          'tries': 0,
          'error': '',
          'reprint_of': first['reprint_of'] == '' || first['reprint_of'] == null
              ? first['job_id']
              : first['reprint_of'],
          'first_ms': first['printed_ms'] ?? first['at_ms'],
          'by': 'Mike',
          'reprints': 0,
          'events': <Map<String, dynamic>>[],
        };
        first['reprints'] = ((first['reprints'] as int?) ?? 0) + 1;
        printLog!.insert(0, made);
        papers[made['job_id'] as String] = [
          for (final page in papers[first['job_id']] ?? const <List<Map<String, dynamic>>>[])
            [
              {'k': 'line', 'text': '*** REPRINT ***', 'big': true, 'bold': true, 'center': true, 'invert': true},
              ...page,
            ],
        ];
        return json({
          'print': made,
          'printed_at': {'id': made['printer'], 'name': made['name']},
        }, 202);
      case '/print/test':
        final printer = (jsonDecode(request.body) as Map)['printer'] as String;
        final known = (printers['printers'] as List).any((p) => (p as Map)['id'] == printer);
        if (!known) {
          return json({
            'detail': {'error': 'no_such_printer'},
          }, 404);
        }
        testPrints.add(printer);
        // one demo ticket for each ticket the printer prints a send on, as the hub does
        final asked = (printers['printers'] as List).firstWhere((p) => (p as Map)['id'] == printer) as Map;
        final tickets = PrinterConfig.fromJson(asked.cast<String, dynamic>()).sets.length;
        return json({'job_id': 'test:$printer', 'status': 'queued', 'tickets': tickets}, 202);
      case '/phones/status':
        return json(pbxStatus);
      case '/faces/status':
        return json(faceStatus);
      case '/settings/faces':
        if (request.method == 'PUT') {
          faceAuth = request.headers['authorization'];
          facesSetting = jsonDecode(request.body) as Map<String, dynamic>;
          faceStatus = {...faceStatus, 'enabled': facesSetting['enabled']};
        }
        return json(facesSetting);
      case '/settings/presence':
        if (request.method == 'PUT') {
          faceAuth = request.headers['authorization'];
          handsFree = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return json(handsFree);
      case '/staff':
        if (roster == null) return json({'detail': 'Not Found'}, 404);
        return json({'staff': roster});
      case '/admin/staff':
        faceAuth = request.headers['authorization'];
        if (faceAuth == null) {
          return json({
            'detail': {'error': 'sign_in'},
          }, 401);
        }
        return json({'staff': staffList});
      case '/phones/extensions':
        return json({'extensions': extensions, 'connected': extensionsConnected});
      case '/devices':
        return json({
          'devices': [
            for (final device in devices) {'device': device, 'seen_ms': 1730000000000},
          ],
        });
      case '/settings/powers':
        if (powers == null) return json({'detail': 'Not Found'}, 404);
        if (request.method == 'PUT') {
          powersAuth = request.headers['authorization'];
          if (powersAuth != 'Bearer tok-admin') {
            return json({
              'detail': {'error': 'not_allowed', 'power': 'settings'},
            }, powersAuth == null ? 401 : 403);
          }
          if (refusePowers != null) {
            return json({
              'detail': {'error': 'bad_value', 'message': refusePowers},
            }, 422);
          }
          final named = (jsonDecode(request.body) as Map<String, dynamic>)['roles'] as Map<String, dynamic>;
          powers = {...powers!, for (final entry in named.entries) entry.key: List<String>.from(entry.value as List)};
        }
        return json({'roles': powers, 'handed': handed, 'always': alwaysRoles.toList()});
      case '/admin/session':
        final body = jsonDecode(request.body) as Map;
        final pin = body['pin'] as String;
        pins.add(pin);
        final power = body['power'] as String?;
        sessionsFor.add(power);
        // a PIN the pretend hub does not know is nobody's it lets in, as it always was
        final (id, name, role) = people[pin] ?? ('', '', 'nobody');
        final held = heldBy(role);
        final allowed = power == null ? held.any({...sessionPowers, settingsPower}.contains) : held.contains(power);
        if (powers == null ? pin != '9999' : !allowed) {
          return json({
            'detail': {'error': 'not_allowed', 'role': role, 'power': ?power},
          }, 403);
        }
        return json({
          'token': pin == '9999' ? 'tok-admin' : 'tok-$id',
          'staff_id': id,
          'name': name,
          'role': role,
          if (powers != null) 'powers': held,
        });
      case '/floor':
        // a hub with a reservation book says which tables are booked for today, and one that keeps a turn
        // for a table who is in it
        return json({
          ...floor ?? fixture('floor'),
          if (bookings != null) 'holds': tableHolds,
          if (turn != null) 'turn': turn,
          if (seatedOnFloor && (bookings != null || parties != null)) 'seated': floorSeated,
        });
      case '/floor/turn' when request.method == 'POST':
        final word = jsonDecode(request.body) as Map<String, dynamic>;
        if (refuseTurn != null) {
          return json({
            'detail': {'error': 'not_allowed', 'message': refuseTurn},
          }, 403);
        }
        turnSaid.add(word);
        final id = word['server_id'] as String;
        turn = [
          for (final other in turn ?? const <String>[])
            if (other != id) other,
          if (word['on'] == true) id,
        ];
        return json({'turn': turn});
      case '/menu':
        return json({...menu ?? fixture('menu'), if (revision != 0) 'revision': revision});
      case '/menu/revision':
        return json({'revision': revision});
      case '/menu/86':
        if (request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          boardChanges.add(body);
          if (body['status'] == 'available' && body['remaining'] == null) {
            board = [
              for (final row in board)
                if (row['target_id'] != body['target_id']) row,
            ];
          }
        }
        return json({'items': board});
      case '/menu/allergens':
        return allergens == null ? json({'detail': 'Not Found'}, 404) : json({'allergens': allergens});
      case '/menu/price':
        final asked = jsonDecode(request.body) as Map<String, dynamic>;
        priced.add(asked);
        if (refusePrice != null) return json({'detail': refusePrice}, 409);
        if (asked['price'] != null) {
          return json({'name': asked['name'] ?? 'Market fish', 'unit_price': asked['price'], 'problems': const []});
        }
        final picked = {for (final choice in asked['selections'] as List? ?? const []) (choice as Map)['group_id']};
        return json({
          'name': "General Tso's Chicken (Quart)",
          'unit_price': '26.95',
          'problems': [
            for (final MapEntry(key: group, value: words) in mustChoose.entries)
              if (!picked.contains(group)) {'code': 'min_select', 'message': words},
          ],
        });
      case '/pricing/rules':
        return json(rules ?? {'discounts': [], 'charges': []});
      case '/events/photos' when request.method == 'POST':
        // an audit photo: kept as it came (its event and the operation it belongs to), picture and all
        final photo = jsonDecode(request.body) as Map<String, dynamic>;
        photosPut.add(photo);
        return json({'photo_id': photo['photo_id'], 'bytes': 7}, 202);
      case '/approvals':
        // a PIN for a discount on one order: Mike (9999) approves, and whoever the table hands the purpose
        // to; anyone else is no manager
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        pins.add(body['pin'] as String);
        final purpose = body['purpose'] as String? ?? 'adjust';
        purposes.add(purpose);
        final (id, name, role) = people[body['pin']] ?? ('s1', 'Amy', 'server');
        if (!people.containsKey(body['pin']) || !heldBy(role).contains(purpose)) {
          return json({
            'detail': {'error': 'not_allowed', 'role': role, 'power': purpose},
          }, 403);
        }
        return json({'approval': 'tok-${body['order_id']}', 'staff_id': id, 'name': name, 'role': role, 'expires': 1});
    }
    return json({'revision': 0});
  }

  /// A check marked exempt from sales tax (docs/tax-exempt.md), on the [check] it serves, as the real hub
  /// does it: the mark needs the token a manager's PIN bought for this order, and is refused in the hub's
  /// words without one (or with [refuseExempt]); the check then charges no tax and says for whom, by whom
  /// and how much tax that was. Taking the mark off charges the tax again.
  List<Map<String, dynamic>> _exempt(String orderId, List<Map<String, dynamic>> ops) {
    String sum(Object? a, Object? b, int sign) =>
        (double.parse('${a ?? 0}') + sign * double.parse('${b ?? 0}')).toStringAsFixed(2);
    final refused = <Map<String, dynamic>>[];
    for (final op in ops.where((op) => op['kind'] == 'set_field')) {
      final data = (op['data'] as Map).cast<String, dynamic>();
      final now = check;
      if (!data.containsKey('tax_exempt') || now == null) continue;
      final mark = data['tax_exempt'] as Map?;
      final stood = now['tax_exempt'] as Map?;
      if (mark == null) {
        if (stood == null) continue;
        check = {
          ...now,
          'tax': stood['tax'],
          'total': sum(now['total'], stood['tax'], 1),
          if (now['due'] != null) 'due': sum(now['due'], stood['tax'], 1),
        }..remove('tax_exempt');
        continue;
      }
      final problem =
          refuseExempt ??
          (data['approval'] == 'tok-$orderId'
              ? null
              : ('needs_approval', "Marking a check tax exempt needs a manager's PIN."));
      if (problem != null) {
        refused.add({
          'op_id': op['op_id'],
          'error': 'invalid_exemption',
          'problems': [
            {'code': problem.$1, 'message': problem.$2},
          ],
        });
        continue;
      }
      check = {
        ...now,
        'tax_exempt': {
          'organisation': mark['organisation'],
          'certificate': mark['certificate'],
          'approved_by': 'Mike',
          'approved_by_id': 's3',
          'by': data['by'] ?? '',
          'at_ms': 1800000000000,
          'tax': now['tax'],
        },
        'tax': '0.00',
        'total': sum(now['total'], now['tax'], -1),
        if (now['due'] != null) 'due': sum(now['due'], now['tax'], -1),
      };
    }
    return refused;
  }

  /// What the hub says of a check a screen opened alone by a tap on a table its map showed free (`free`),
  /// when another screen opened one there meanwhile ([seatedSince]): it is not taken, and the answer names
  /// the check the table has (`table_taken`; `pos.orders.free_table`, docs/one-tap-one-check.md). Anything
  /// else is not this rule's.
  List<Map<String, dynamic>> _tableTaken(List<Map<String, dynamic>> ops) {
    if (ops.length != 1 || ops.single['kind'] != 'create') return const [];
    final data = (ops.single['data'] as Map).cast<String, dynamic>();
    final theirs = data['free'] == true ? seatedSince[data['table']] : null;
    if (theirs == null) return const [];
    return [
      {
        'op_id': ops.single['op_id'],
        'error': 'table_taken',
        'order_id': theirs,
        'problems': [
          {'code': 'table_taken', 'message': 'This table already has an open check.'},
        ],
      },
    ];
  }

  /// A floor a test set up follows its checks: one that moves sits at its new table, one emptied into
  /// another check is off the map, and one handed over is its new server's.
  void _moveOnFloor(String orderId, List<Map<String, dynamic>> ops) {
    final plan = floor;
    if (plan == null) return;
    final status = <String, List<Map<String, dynamic>>>{
      for (final MapEntry(:key, :value) in (plan['status'] as Map? ?? const {}).entries)
        key as String: [...(value as List).cast<Map<String, dynamic>>()],
    };
    for (final op in ops.where((op) => op['kind'] == 'set_field')) {
      final data = (op['data'] as Map).cast<String, dynamic>();
      final at = status.keys.where((t) => status[t]!.any((c) => c['order_id'] == orderId)).firstOrNull;
      if (at == null) {
        // a bar tab the hub lists is at no table until it is given one: then it is that table's check
        final tab = orders.where((o) => o['order_id'] == orderId && (o['fields'] as Map)['tab'] == true).firstOrNull;
        if (tab == null || data['table'] == null) return;
        status.putIfAbsent(data['table'] as String, () => []).add({
          'order_id': orderId,
          'guests': data['guests'],
          'server': data['server'] ?? (tab['fields'] as Map)['server'],
          'server_id': data['server_id'] ?? (tab['fields'] as Map)['server_id'],
          'opened_ms': 1800000000000,
          'items': (tab['lines'] as Map).length,
          'fired': <String>[],
          'held': <String>[],
          'total': '0.00',
        });
        continue;
      }
      final check = status[at]!.firstWhere((c) => c['order_id'] == orderId);
      if (data.containsKey('server')) {
        check['server'] = data['server'];
        check['server_id'] = data['server_id'];
      }
      if (data.containsKey('guests')) check['guests'] = data['guests'];
      if (data['table'] != null || data['merged_into'] != null) {
        status[at]!.remove(check);
        if (status[at]!.isEmpty) status.remove(at);
      }
      if (data['table'] != null) status.putIfAbsent(data['table'] as String, () => []).add(check);
    }
    floor = {...plan, 'status': status};
  }

  /// A floor a test set up counts the dishes ready at a check as the hub does: made and not gone out, with
  /// when the last of them was made.
  void _readyOnFloor(String orderId, Map<String, dynamic> lines) {
    final plan = floor;
    if (plan == null) return;
    final ready = [
      for (final line in lines.values.cast<Map>())
        if (line['status'] == 'active')
          if (line['kitchen'] case {'ready_ms': final int at} && final Map said when said['out_ms'] == null)
            (line['qty'] as int? ?? 1, at),
    ];
    for (final checks in (plan['status'] as Map? ?? const {}).values) {
      for (final check in (checks as List).cast<Map<String, dynamic>>()) {
        if (check['order_id'] != orderId) continue;
        check
          ..remove('ready')
          ..remove('ready_ms');
        if (ready.isEmpty) continue;
        check['ready'] = ready.fold(0, (n, dish) => n + dish.$1);
        check['ready_ms'] = ready.map((dish) => dish.$2).reduce(max);
      }
    }
  }

  /// The hub's replay, as far as these tests need it: an order read back shows what the terminal sent.
  static const _details = [
    'handover',
    'address',
    'event_note',
    'event_guests',
    'channel',
    'locale',
    'for_later',
    'promised_at',
    'quoted_minutes',
  ];

  void _apply(String orderId, List<Map<String, dynamic>> ops) {
    if (sellsNewAt != null && !orders.any((o) => o['order_id'] == orderId)) {
      for (final op in ops) {
        if (op case {'kind': 'create', 'data': final Map data}) {
          orders.add({
            'order_id': orderId,
            'status': 'open',
            'fields': <String, dynamic>{
              ...data.cast<String, dynamic>(),
              if (data['order_type'] == 'takeout') 'order_no': 62,
            },
            'lines': <String, dynamic>{},
            'fired': <String, dynamic>{},
          });
        }
      }
    }
    final order = orders.where((o) => o['order_id'] == orderId).firstOrNull;
    if (order == null) return;
    final lines = (order['lines'] as Map).cast<String, dynamic>();
    for (final op in ops) {
      final data = (op['data'] as Map).cast<String, dynamic>();
      // What a to-go order's details say (docs/order-details.md) is written as it is said, and the order
      // screen shows what the hub then answers: how it leaves and where to, when it is for, its channel.
      if (op['kind'] == 'set_field' && _details.any(data.containsKey)) {
        order['fields'] = <String, dynamic>{
          ...(order['fields'] as Map).cast<String, dynamic>(),
          for (final field in _details)
            if (data.containsKey(field)) field: data[field],
        };
      }
      switch (op['kind']) {
        case 'close' when order['status'] == 'open':
          order['status'] = 'closed';
        case 'reopen' when order['status'] == 'closed':
          order['status'] = 'open';
        case 'add_line':
          final ranks = [for (final l in lines.values) ((l as Map)['rank'] as num? ?? 0).toDouble()];
          // a dish that comes from another check is filled in from there: what it is, and whether it was sent
          final from = data['from'] as Map?;
          final source =
              (orders.where((o) => o['order_id'] == from?['order_id']).firstOrNull?['lines'] as Map?)?[from?['line_id']]
                  as Map?;
          lines[data['line_id'] as String] = {
            'item': source?['item'] ?? data['item'],
            'qty': source?['qty'] ?? data['qty'] ?? 1,
            'seat': data['seat'],
            'course': data['course'],
            'note': data['note'] ?? '',
            'request': data['request'],
            'replaces': data['replaces'], // an edit: the line this one took the place of
            'by': data['by'] ?? '',
            'by_id': data['by_id'],
            'status': 'active',
            'fired': source?['fired'] == true,
            'sent_ms': ?source?['sent_ms'], // it keeps the time it was sent at its old table
            'moved_from': ?from,
            if (sellsNewAt case final price? when source == null)
              'priced': {'name': data['item'], 'unit_price': price, 'modifiers': <Object>[]},
            'rank': data['rank'] ?? (ranks.isEmpty ? 1.0 : ranks.reduce(max) + 1),
          };
        case 'pay':
          // money taken is on the order from then on, the check it names with it
          order['payments'] = <String, dynamic>{
            ...?(order['payments'] as Map?)?.cast<String, dynamic>(),
            data['payment_id'] as String: {...data}..remove('payment_id'),
          };
        case 'move_line':
          // gone to another check: off this one with no void, sent or not
          final line = lines[data['line_id']] as Map?;
          if (line != null && line['status'] == 'active') {
            line['status'] = 'removed';
            line['moved_to'] = data['to'];
          }
        case 'set_line':
          final line = lines[data['line_id']] as Map?;
          for (final field in const ['qty', 'seat', 'course', 'note', 'rank', 'checks']) {
            if (line != null && data.containsKey(field)) line[field] = data[field];
          }
          // kept back from the next fire (docs/hold.md): only a dish the kitchen was not sent
          if (line != null && data.containsKey('on_hold')) {
            line['on_hold'] = data['on_hold'] == true && line['fired'] != true;
          }
        case 'set_field' when data.containsKey('split'):
          // how the table pays: the one field of an order these tests read back
          (order['fields'] as Map)['split'] = data['split'];
        case 'set_field' when data.containsKey('guests'):
          // the party's size: the seats of the order screen, or the party alone where a table has no seats; a
          // number that comes with no word of a guess was counted, and ends the guess
          final fields = (order['fields'] as Map)..['guests'] = data['guests'];
          final guessed = data['guests_guessed'];
          guessed == null ? fields.remove('guests_guessed') : fields['guests_guessed'] = guessed;
        case 'set_field' when data.containsKey('table') || data.containsKey('merged_into'):
          // the check moved to another table, or was emptied into another check
          for (final field in const ['table', 'merged_into']) {
            if (data.containsKey(field)) (order['fields'] as Map)[field] = data[field];
          }
        case 'set_field' when data.containsKey('phone'):
          // a guest's number typed on a table's check or a bar tab, with the name where one was typed;
          // taken off again, the field is gone
          for (final field in const ['phone', 'customer_name']) {
            if (!data.containsKey(field)) continue;
            final fields = order['fields'] as Map;
            data[field] == null ? fields.remove(field) : fields[field] = data[field];
          }
        case 'set_field' when data.containsKey('customer_name'):
          // the name on a bar tab, changed
          (order['fields'] as Map)['customer_name'] = data['customer_name'];
        case 'set_field' when data.containsKey('bag'):
          // what goes in the bag of a to-go order, answered
          (order['fields'] as Map)['bag'] = data['bag'];
        case 'set_field' when data.containsKey('bag_names'):
          // what the bags of a to-go order are called (docs/bags.md); none takes the field's names off
          order['fields'] = <String, dynamic>{
            ...(order['fields'] as Map).cast<String, dynamic>(),
            'bag_names': data['bag_names'],
          };
        case 'set_field' when data.containsKey('delivery_fee'):
          // what a delivery costs, picked: the hub fills in the band's price
          order['fields'] = <String, dynamic>{
            ...(order['fields'] as Map).cast<String, dynamic>(),
            'delivery_fee': _feeFor(data['delivery_fee']),
          };
        case 'set_field' when keepsStages && (data.containsKey('stage') || data.containsKey('driver')):
          // a to-go order's step, and who a delivery left with (docs/delivery.md)
          // a map of its own: the one a test wrote may hold no nulls, and coming back names nobody
          order['fields'] = <String, dynamic>{
            ...(order['fields'] as Map).cast<String, dynamic>(),
            for (final field in const ['stage', 'driver', 'driver_id', 'out_at'])
              if (data.containsKey(field)) field: data[field],
          };
        case 'close' when keepsStages:
          order['status'] = 'closed';
        case 'void_line':
          final line = lines[data['line_id']] as Map?;
          if (line != null) line['status'] = line['fired'] == true ? 'void' : 'removed';
        case 'done' when data['station'] == '*pass':
          // the pass, or the server who carried them, says dishes went out (or not after all): the kitchen's
          // word on each follows, and the floor counts what is still ready at the check
          final at = int.tryParse((op['hlc'] as String? ?? '').split('-').first);
          for (final id in data['line_ids'] as List) {
            final line = lines[id] as Map?;
            final said = (line?['kitchen'] as Map?)?.cast<String, dynamic>();
            if (line == null || said == null) continue;
            line['kitchen'] = data['done'] == false ? ({...said}..remove('out_ms')) : {...said, 'out_ms': at};
          }
          _readyOnFloor(orderId, lines);
        case 'fire':
          // what was waiting is sent now, by the stamp of the screen that sent it; a hub that [tellsSent]
          // says when; a dish on hold stays, and once a dish went every hold on the check is over
          final at = int.tryParse((op['hlc'] as String? ?? '').split('-').first);
          var went = false;
          for (final line in lines.values.cast<Map>()) {
            if (line['status'] == 'active' && (data['course'] == '*' || line['course'] == data['course'])) {
              if (line['on_hold'] == true && line['fired'] != true) continue;
              went = went || line['fired'] != true;
              if (line['fired'] != true && tellsSent) line['sent_ms'] = at;
              line['fired'] = true;
            }
          }
          if (went) {
            for (final line in lines.values.cast<Map>()) {
              line['on_hold'] = false;
            }
          }
        case 'allergy':
          final told = [...(order['allergies'] as List? ?? const []).cast<Map<String, dynamic>>()];
          told.removeWhere((a) => a['seat'] == data['seat']);
          if ((data['allergens'] as List).isNotEmpty || (data['note'] as String).isNotEmpty) {
            told.add({
              'seat': data['seat'],
              'allergens': data['allergens'],
              'note': data['note'],
              'by': data['by'] ?? '',
              'by_id': data['by_id'],
            });
          }
          order['allergies'] = told..sort((a, b) => (a['seat'] as int? ?? 0).compareTo(b['seat'] as int? ?? 0));
      }
    }
    // each dish against the table's allergy and its own seat's, by what the menu says it contains
    final told = (order['allergies'] as List? ?? const []).cast<Map<String, dynamic>>();
    for (final line in lines.values.cast<Map>()) {
      final contains = ((line['priced'] as Map?)?['contains'] as List?) ?? const [];
      line['allergy'] = <String>{
        for (final a in told)
          if (a['seat'] == null || a['seat'] == line['seat'])
            for (final code in a['allergens'] as List)
              if (contains.contains(code)) code as String,
      }.toList();
    }
  }

  List<Map<String, dynamic>> opsFor(String orderId) => [
    for (final (id, op) in sent)
      if (id == orderId) op,
  ];
}

class Terminal {
  Terminal(this.hub, this.api, this.outbox, this.photos, this.session, this.settings);
  final Hub hub;
  final PosApi api;
  final Outbox outbox;
  final PhotoQueue photos;
  final Session session;
  final Settings settings;
}

/// A screen tall enough for the whole of the device's Settings with nothing to scroll, and room for the
/// cards still to come: for the tests that tap Save at its foot. A height that just fits the screen as it
/// is today pushes Save out with the next card added above it.
const wholeSettings = Size(900, 4000);

/// A terminal and the pretend hub it talks to; with [keys], on a device that has a keychain for its secrets.
/// The hub answers at once; one that is only [near] takes the time its answers take.
Future<Terminal> terminal(WidgetTester tester, {String role = 'manager', DeviceKeys? keys, Near? near}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs, keys: keys);
  final hub = near?.hub ?? Hub();
  final answer = near?.answer ?? hub.handle;
  // over https (docs/tls.md) the same hub answers, from the same distance: what came that way is written down
  final api = PosApi(
    settings,
    client: MockClient(answer),
    encrypted: (_) => MockClient((request) {
      hub.overHttps.add(request.url.path);
      return answer(request);
    }),
  )..offThread = atOnce;
  final session = Session(api)..staff = Staff(staffId: 's3', name: 'Mike', role: role, method: 'pin');
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return Terminal(hub, api, outbox, photos, session, settings);
}

/// A hub on the restaurant's network: an answer takes [took], and what [lost] names gets none at all.
class Near {
  Near([Hub? hub]) : hub = hub ?? Hub();
  final Hub hub;
  Duration Function(String path) took = (_) => const Duration(milliseconds: 10);
  final lost = <String>{};

  /// What it says of a path in the place of the hub's own answer: a refusal ([turnedAway]).
  final says = <String, http.Response>{};

  /// How long a call that is [lost] is out before it fails: the usual wait, or less where the connection was cut.
  Duration lostAfter = const Duration(seconds: 2);

  /// What was asked, in its order, how many calls are on their way, and how many were at once at the most.
  final asked = <String>[];
  int out = 0, most = 0;

  Future<http.Response> answer(http.Request request) async {
    final path = request.url.path;
    asked.add(path);
    most = max(most, ++out);
    try {
      if (lost.contains(path)) {
        await Future<void>.delayed(lostAfter);
        throw http.ClientException('Connection closed before full header was received');
      }
      await Future<void>.delayed(took(path));
      return says[path] ?? await hub.handle(request);
    } finally {
      out--;
    }
  }
}

/// A big answer read where the test stands ([PosTransport.offThread]). A worker started in a widget test
/// never ends, since the clock there is the test's own, and the screen that waits for its answer spins
/// until the test gives up. That a worker is started for a big answer, and only for one, is held by
/// taps_do_not_wait_test.dart.
Future<R> atOnce<M, R>(FutureOr<R> Function(M message) read, M message, {String? debugLabel}) async => read(message);

/// The list of orders, with the hub listing [orders].
Future<Terminal> pumpOrders(WidgetTester tester, List<Map<String, dynamic>> orders, {String role = 'manager'}) async {
  final t = await terminal(tester, role: role);
  t.hub.orders.addAll(orders);
  await pumpOrdersOn(tester, t);
  return t;
}

/// The list of orders on a terminal whose hub a test has already set up; with [phone], its softphone.
Future<void> pumpOrdersOn(WidgetTester tester, Terminal t, {PhoneClient? phone, ThemeData? theme}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: OrdersScreen(
        api: t.api,
        outbox: t.outbox,
        settings: t.settings,
        session: t.session,
        camera: NoCamera(),
        photos: t.photos,
        phone: phone,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('List of checks'));
  await tester.pumpAndSettle();
}

Future<void> stop(WidgetTester tester) => tester.pumpWidget(const SizedBox()); // stops the refresh timers

/// Lets [seconds] go by, a second at a time: what a frame starts (a wait before something is asked for again) is over
/// by a later one. One long pump goes over all of it, since its frame comes at its end.
Future<void> goBy(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// The tab that shows the check on a phone, where the check and the menu are two: the first. (Not found by its words:
/// where it has little room it says the sum alone.)
final theCheckTab = find.byType(Tab).first;

/// A hub is back, or the one that was there has been updated: every place it had not filled asks again by itself
/// (`NotRead`). For a screen's own tests, which say what comes then; that each such place hears of it is
/// back_by_itself_test.dart's.
void hubIsBack(WidgetTester tester) {
  final places = tester.widgetList<NotRead>(find.byType(NotRead)).toList();
  expect(places, isNotEmpty);
  for (final place in places) {
    place.onAgain!();
  }
}

/// What the bar over the check calls the order: the longest of its forms that the bar has the room for.
String titleWords(WidgetTester tester) => tester
    .renderObject<RenderParagraph>(
      find.descendant(of: find.byKey(const ValueKey('order-title')), matching: find.byType(RichText)),
    )
    .text
    .toPlainText();

/// Taps one of the home screen's ways out by its id ("location", docs/home-screen.md): its button in the
/// bar where it stands there, its tile in the menu behind More otherwise. What it opens is the test's to
/// pump for, as after any tap.
Future<void> openHome(WidgetTester tester, String id) async {
  final inBar = find.byKey(ValueKey('home-quick:$id'));
  if (inBar.evaluate().isNotEmpty) return tester.tap(inBar);
  await openMore(tester);
  final tile = find.byKey(ValueKey('home-tile:$id'));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
}

/// Opens the menu behind More on the home screen.
Future<void> openMore(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('home-more')));
  await tester.pumpAndSettle();
}

/// A tile of the home screen's menu, by its id.
Finder homeTile(String id) => find.byKey(ValueKey('home-tile:$id'));

/// The ids of every way out of the home screen for whoever is signed in: the buttons of its row and the
/// tiles of its menu, without opening it.
Set<String> homeIds(WidgetTester tester) => {
  for (final entry in tester.widget<HomeBar>(find.byType(HomeBar)).entries) entry.id,
};

/// A pretend hub that also has the change feed (`GET /live`): the other calls go to [hub], and the test
/// says what the feed tells with [hello], [changed], [beat] and [drop]. With [beats], it writes its
/// heartbeat by itself for as long as the test pumps time.
class LiveHub {
  LiveHub(this.hub, {this.base = 'http://hub:8000'});

  final Hub hub;
  final String base;

  /// The streams terminals hold open now, and how many were ever opened and closed by the terminal.
  final open = <StreamController<List<int>>>[];
  int opened = 0;
  int hungUp = 0;

  /// What the feed call carried last, and what an older hub answers it with (404), or null for a hub that has it.
  http.BaseRequest? asked;
  int? refuse;

  /// Unreachable: every call fails, the feed's included. How many did is [missed], and their paths are [unheard].
  bool down = false;
  int missed = 0;
  final unheard = <String>[];

  /// The paths whose next call is cut on its way, with the hub and its feed there: one answer lost on the Wi-Fi. A
  /// screen knows of it at once, or [cutAfter] a while.
  final cut = <String>{};
  Duration cutAfter = Duration.zero;
  Timer? _beats;

  http.Client get client => MockClient.streaming(handle);

  Future<http.StreamedResponse> handle(http.BaseRequest request, http.ByteStream body) async {
    if (down) {
      missed += 1;
      unheard.add(request.url.path);
      throw noWay;
    }
    if (request.url.path == '/live') {
      asked = request;
      hub.requests.add('GET /live');
      if (refuse != null) return http.StreamedResponse(Stream.value(utf8.encode('{"detail":"Not Found"}')), refuse!);
      opened += 1;
      late final StreamController<List<int>> stream;
      stream = StreamController<List<int>>(
        onCancel: () {
          hungUp += 1;
          open.remove(stream);
        },
      );
      open.add(stream);
      return http.StreamedResponse(stream.stream, 200, headers: {'content-type': 'text/event-stream; charset=utf-8'});
    }
    if (cut.remove(request.url.path)) {
      if (cutAfter > Duration.zero) await Future<void>.delayed(cutAfter);
      throw http.ClientException('Connection reset by peer', request.url);
    }
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = await body.toBytes();
    final response = await hub.handle(copy);
    return http.StreamedResponse(Stream.value(response.bodyBytes), response.statusCode, headers: response.headers);
  }

  void _write(String text) {
    for (final stream in [...open]) {
      stream.add(utf8.encode(text));
    }
  }

  void say(String event, Map<String, dynamic> data) => _write('event: $event\ndata: ${jsonEncode(data)}\n\n');

  /// Writes [text] on the feed as it is: an event spelled out line by line.
  void raw(String text) => _write(text);

  void hello({double heartbeat = 1.0}) => say('hello', {'cursor': 0, 'menu': 1, 'heartbeat': heartbeat});

  void changed({List<String> orders = const [], List<String> topics = const [], bool everything = false}) =>
      say('changed', {'orders': orders, 'topics': topics, if (everything) 'everything': true});

  void beat() => _write(':\n\n');

  /// Writes the heartbeat every second from now on (a timer of the test's own clock).
  void beats() => _beats ??= Timer.periodic(const Duration(seconds: 1), (_) => beat());

  /// The hub ends every stream, as it does when it restarts.
  void drop() {
    for (final stream in [...open]) {
      open.remove(stream);
      unawaited(stream.close());
    }
  }

  void close() {
    _beats?.cancel();
    _beats = null;
    drop();
  }
}
