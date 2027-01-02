part of '../api.dart';

/// Worker: the guest list out of the hub's answer as it came ([PosApi.guestsReport]).
GuestsReport readGuests(String body) => GuestsReport.fromJson(jsonDecode(body) as Map<String, dynamic>);

/// The guests: the guest display, who is calling and what is known of them, who pays, points, the guests'
/// report, and the checks that wait to be paid.
mixin _GuestsApi on PosTransport {
  /// What every guest display of the location shows besides the order (docs/guest-display.md): the tips
  /// it suggests. Null from a hub older than that.
  Future<GuestDisplayRules?> guestDisplayRules() async {
    try {
      return await _get('/settings/guest_display').read(GuestDisplayRules.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The guest displays the hub knows of, by name: the ones it heard from since it started and the ones
  /// with tip rules of their own. Empty from a hub older than that.
  Future<List<GuestDisplaySeen>> guestDisplays() async {
    try {
      return await _get('/guest-display/displays').read(
        (json) => [
          for (final row in json['displays'] as List? ?? const [])
            if (row is Map && '${row['device'] ?? ''}'.isNotEmpty)
              (device: '${row['device']}', of: '${row['of'] ?? ''}', own: row['own'] == true),
        ],
      );
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return const [];
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets them: the location's, and each display's own.
  Future<GuestDisplayRules> saveGuestDisplayRules(String token, GuestDisplayRules rules) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/guest_display'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(rules.toJson()),
    ),
  ).read(GuestDisplayRules.fromJson);

  /// What the hub knows of the customer at this number: the name on their orders, how many they placed,
  /// the note kept about them and their latest orders. Null when nothing answers, from a hub older than
  /// customers, and for a number too short to be a customer's: a screen then works as it did before.
  ///
  /// Two parts of one screen that ask about the same number at the same moment share one asking and its
  /// answer (the strip over a to-go order's check and the order's details both show the customer).
  Future<CustomerCard?> customer(String? phone) {
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) {
      customerLost = false;
      return Future.value();
    }
    return _customersAsked[digits] ??= _askCustomer(digits).whenComplete(() {
      _customersAsked.remove(digits);
    });
  }

  final _customersAsked = <String, Future<CustomerCard?>>{};

  /// Whether the last [customer] that was asked for got no answer at all: what came of it says nothing about the
  /// number, and whoever asked may ask again.
  bool customerLost = false;

  /// Until when the list of numbers is not asked for: a hub older than the list said it has none.
  DateTime? _noPhoneListUntil;

  /// The numbers the hub knows that what is typed in a phone box could become, each with the name the
  /// restaurant knows that guest by (docs/customers.md, "A list of numbers while typing"): at most a
  /// handful, the likeliest first. The hub answers it only to somebody signed in.
  ///
  /// A list is a help and no more: null when the hub gave none, whatever the reason, and for fewer digits
  /// than a list is made from; never a reason to turn away from a hub. A hub older than the list is left
  /// alone for ten minutes.
  Future<PhoneMatches?> matchNumbers(String typed) async {
    final until = _noPhoneListUntil;
    if (until != null && DateTime.now().isBefore(until)) return null;
    final digits = PhoneMatches.digitsOf(typed);
    if (digits.length < PhoneMatches.from) return null;
    final (status, answer) = await _aside('/customers/match', {'typed': digits});
    if (status == 404 || status == 405) _noPhoneListUntil = DateTime.now().add(const Duration(minutes: 10));
    return answer == null ? null : PhoneMatches.fromJson(answer);
  }

  Future<CustomerCard?> _askCustomer(String digits) async {
    try {
      final card = await _get(
        '/customers/lookup',
        query: {'phone': digits},
      ).read((json) => json['known'] is bool ? CustomerCard.fromJson(json) : null);
      customerLost = false;
      return card;
    } on ApiException catch (err) {
      customerLost = err.status == null;
      return null;
    }
  }

  /// The tags a manager put on this number in the guest list, and nothing else about it: what the banner
  /// of a call that still rings shows (docs/guest-list.md, "Where the tags show"). None when nothing
  /// answers, from a hub older than this, and for a number too short to be a customer's: the banner is
  /// then the number alone, as it was.
  Future<List<String>> customerTags(String? phone) async {
    final digits = phoneDigits(phone);
    if (digits.length < customerDigits) return const [];
    try {
      return await _get('/customers/tags', query: {'phone': digits}).read(_tags);
    } on ApiException {
      return const [];
    }
  }

  /// Says which guest of this check pays it ([pays] false takes the word back): the check's money counts
  /// for that guest in the guest list, and for no other (docs/guest-list.md, "Who pays"). [party] is the
  /// [SeatedParty.key] the hub gave. It says who the money counts for and takes none: nothing is written on
  /// the check, and no bill, ticket or sale changes. Hands back the check's guests as they stand now.
  Future<TableGuests> sayPayer(String staffId, String orderId, String party, {required bool pays}) =>
      _post('/orders/$orderId/payer', {'staff_id': staffId, 'party': party, 'pays': pays}).read(TableGuests.fromJson);

  /// Keeps the one line about the customer at this number (an empty one takes it off), with who wrote it.
  /// Hands back the note as the hub keeps it: on one line, cut to its length.
  Future<String> saveCustomerNote(String phone, String note, {String? by}) =>
      _put('/customers/${phoneDigits(phone)}', {'note': note, 'by': ?by}).read((json) => json['note'] as String? ?? '');

  /// Tells the hub which order this screen has open, or with null that it has none (`POST
  /// /guest-display/showing`). Whether the hub took it: false from a hub older than guest displays (or one
  /// that refused it), null when nothing answered. Neither is ever a reason to say the hub is away.
  Future<bool?> sayShowing(String? orderId) async {
    final (status, _) = await _aside('/guest-display/showing', {'device': settings.device, 'order_id': orderId});
    return status == null ? null : status == 200;
  }

  /// What the guest display linked to the screen [of] shows now (docs/guest-display.md): the order that
  /// screen has open, as a guest reads it. This device says its own name with it: a display may have tip
  /// rules of its own. Null from a hub older than guest displays.
  Future<GuestDisplay?> guestDisplay(String of) async {
    try {
      return await _repeated('/guest-display', GuestDisplay.fromJson, query: {'of': of, 'by': settings.device});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A guest tapped the tip suggestions of the display linked to [of], which shows [orderId] (`POST
  /// /guest-display/tip`): one of a suggested [percent], a suggested dollar [amount], a suggested round-up
  /// of the total by its step ([roundUp]: 1, 5 or 10), [none] for "No tip",
  /// or [change] to choose again. Whether the hub took it: false when nothing answered or the hub would not
  /// (the check was paid meanwhile, the suggestions changed), after which the display reads again.
  Future<bool> guestTip(
    String of,
    String orderId, {
    int? percent,
    String? amount,
    int? roundUp,
    bool none = false,
    bool change = false,
  }) async {
    final (status, _) = await _aside('/guest-display/tip', {
      'of': of,
      'by': settings.device,
      'order_id': orderId,
      'percent': ?percent,
      'amount': ?amount,
      'round_up': ?roundUp,
      if (none) 'none': true,
      if (change) 'change': true,
    });
    return status == 200;
  }

  /// The rules of the points as the location has them (docs/points.md): how many points a dollar earns,
  /// what earns and how long points last. Nobody earns until somebody sets a rate. Null from a hub older
  /// than points.
  Future<PointsRules?> pointsRules() async {
    try {
      return await _get('/settings/points').read(PointsRules.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the rules of the points. What earns counts from today: a
  /// check of an earlier day keeps what it earned. It writes the setting and nothing else. Throws
  /// [ApiException] 422 `bad_value` with the hub's words for a rate or a number of days it does not take.
  Future<PointsRules> savePoints(String token, PointsChange change) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/points'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(change.toJson()),
    ),
  ).read(PointsRules.fromJson);

  /// What the hub says can be spent of a guest's points on this check (docs/points.md, "Spending points";
  /// `GET /orders/{id}/points`): whether spending is on, the points of the guest whose number is on the
  /// check, the most that fits the check now, and why nothing can be spent where nothing can. Null from a
  /// hub older than spending, or one that does not know the check yet.
  ///
  /// With [soon], for a box that only says whether points can be spent here at all and whether that takes a
  /// manager's PIN: a hub that takes longer than a tap waits leaves it with the last offer of whatever check, since
  /// both are the location's and not the check's.
  Future<SpendOffer?> spendable(String orderId, {bool soon = false}) =>
      soon ? PosTransport.soonest(_spendable(orderId), () async => _offered) : _spendable(orderId);
  SpendOffer? _offered;

  Future<SpendOffer?> _spendable(String orderId) async {
    try {
      return _offered = await _get('/orders/$orderId/points').read(SpendOffer.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) {
        _offered ??= const SpendOffer(); // (nothing can be spent, as far as anybody said)
        return null;
      }
      rethrow;
    }
  }

  /// The guest list (manager token): every customer who ordered with a phone number in the last year, with
  /// how often they came, what they spent and what they order most (docs/guest-list.md). A year of orders
  /// is read, so it waits as long as [salesReport]. 404 from a hub older than the list.
  /// Read by a worker when it is big ([PosTransport.bigAnswer]): the whole list is some 19,000 guests.
  Future<GuestsReport> guestsReport(String token) async => _readBig(
    await _getText('/reports/guests', headers: _bearer(token), timeout: const Duration(seconds: 90)),
    readGuests,
  );

  /// One guest of the list read closely (manager token): more of their favourite dishes and their latest
  /// visits. 404 `no_guest` for a number with no visit in the year that carries no tag.
  Future<GuestDetail> guestDetail(String token, String phone) => _get(
    '/reports/guests/${phoneDigits(phone)}',
    headers: _bearer(token),
    timeout: const Duration(seconds: 30),
  ).read(GuestDetail.fromJson);

  /// A manager gives the guest at this number points ([points] more than nothing) or takes some away
  /// (less), by hand, with why (docs/points.md, "By hand"). [pin] is the manager's, typed for this one
  /// change at this [device]: no session stands in for it, and the hub keeps the change under their name.
  /// [id] is this screen's name for the change, so one the hub was sent twice is made once. The answer is
  /// the guest read closely, as the list has them now. 401 for a PIN nobody has, 403 for one that is no
  /// manager's, 423 after too many tries, and for what cannot be done the hub's own sentence.
  Future<GuestDetail> changePoints(
    String phone, {
    required int points,
    required String reason,
    required String pin,
    required String device,
    required String id,
  }) => _post('/reports/guests/${phoneDigits(phone)}/points', {
    'points': points,
    'reason': reason,
    'pin': pin,
    'device': device,
    'id': id,
  }, timeout: const Duration(seconds: 30)).read(GuestDetail.fromJson);

  /// Every change the managers made to a guest's points by hand in the year the guest list reads, the
  /// newest first (token of whoever may read the guest list). Null from a hub that takes none.
  Future<HandChanges?> pointsByHand(String token) async {
    try {
      return await _get(
        '/reports/guests/points',
        headers: _bearer(token),
        timeout: const Duration(seconds: 30),
      ).read(HandChanges.fromJson);
    } on ApiException catch (err) {
      // an older hub takes "points" for a guest's number, and has no such guest
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// The checks of the year that wait for who paid (token of whoever may read the guest list): several
  /// guests sat on them and nobody said which of them pays, so their money counts for no guest. The newest
  /// first, each with its guests (docs/guest-list.md, "Who paid, said afterwards").
  Future<List<PaidCheck>> waitingChecks(String token) =>
      _get('/reports/guests/payers', headers: _bearer(token), timeout: const Duration(seconds: 90)).read(
        (json) => [
          if (json['checks'] is List)
            for (final row in json['checks'] as List)
              if (row is Map) PaidCheck.fromJson(row.cast<String, dynamic>()),
        ],
      );

  /// One check with every guest of it and which of them its money counts for, whether it waits or not
  /// (same token). 404 `no_check` for a check that is no visit of the year or has no guest the hub noted.
  Future<PaidCheck> paidCheck(String token, String orderId) => _get(
    '/reports/guests/payers/$orderId',
    headers: _bearer(token),
    timeout: const Duration(seconds: 30),
  ).read(PaidCheck.fromJson);

  /// Says, afterwards, which guest paid this check ([pays] false takes the word back): its money counts
  /// for that guest in the guest list and for no other. [guest] is the [PaidGuest.key] the hub gave. It is
  /// the word a tap on the check says, said by whoever may read the guest list (the name behind the
  /// token is kept with it). It takes no money and nothing is written on the check. Hands back the check
  /// as it stands now.
  Future<PaidCheck> sayPaid(String token, String orderId, String guest, {required bool pays}) => _post(
    '/reports/guests/payers/$orderId',
    {'guest': guest, 'pays': pays},
    headers: _bearer(token),
  ).read(PaidCheck.fromJson);

  /// What the box that tags a guest needs where the guest list was not read, at a reservation or a party on
  /// the waitlist (token of whoever may read the guest list): the tags on offer, what they are held to, and
  /// the tags this number carries now. The number need not have ordered. Null from a hub older than this.
  Future<TagBox?> tagBox(String token, String phone) async {
    try {
      return await _get(
        '/reports/guests/tags',
        query: {'phone': phoneDigits(phone)},
        headers: _bearer(token),
      ).read(TagBox.fromJson);
    } on ApiException catch (err) {
      // an older hub takes "tags" for a guest's number and knows none (404)
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Whoever may read the guest list (token) keeps the [note] and the [tags] of the guest at this number:
  /// either or both; one left out stays as it is, an empty one is taken off. Hands back both as the hub
  /// keeps them now, each with who wrote it and when. 422 with a `message` for tags the hub will not keep;
  /// 404 or 405 from a hub older than tags. [name] is what the guest is called where they are tagged (their
  /// reservation, their party): the hub keeps it with the tags, so the guest list can call a number that
  /// never ordered something. A hub older than that takes no notice of it.
  ///
  /// [details] is what a manager typed about the guest themselves (docs/guest-list.md, "A guest's name,
  /// e-mail and address"): their "name", their "email" and their "address", each that was changed; one
  /// left out stays as it is, an empty one empties its box. What is typed stands over what the orders say.
  /// The answer then says how the guest is reached now and what the list says of them
  /// ([GuestKept.reached], [GuestKept.guest]): the hub reads the guest again for it, so it waits as long as
  /// [guestDetail]. 422 with a `message` for an e-mail address that is none, and for a text that looks like
  /// a payment card number. Only for a hub that says it keeps them ([GuestsReport.types]).
  Future<GuestKept> keepGuest(
    String token,
    String phone, {
    String? note,
    List<String>? tags,
    String? name,
    Map<String, String>? details,
  }) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/reports/guests/${phoneDigits(phone)}'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({'note': ?note, 'tags': ?tags, 'name': ?name, 'details': ?details}),
    ),
    timeout: details == null ? null : const Duration(seconds: 30),
  ).read(GuestKept.fromJson);
}

/// The tags an answer holds, those of them that are words.
List<String> _tags(Map<String, dynamic> json) => [
  if (json['tags'] case final List tags)
    for (final tag in tags)
      if (tag is String && tag.trim().isNotEmpty) tag,
];
