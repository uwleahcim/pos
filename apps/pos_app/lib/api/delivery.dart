part of '../api.dart';

/// Delivery: the runs, the fee and the distance, addresses as they are typed, the map services, and
/// Shipday.
mixin _DeliveryApi on PosTransport {
  /// The runs of [day] (`2026-11-16`), of the day of service that is running without one
  /// (docs/delivery.md): every driver who took a delivery out, their runs and what became of each bag. No
  /// money is in it. Null from a hub older than the runs.
  Future<RunsReport?> runs({String? day}) async {
    try {
      return await _repeated('/deliveries/runs', RunsReport.fromJson, query: day == null ? null : {'day': day});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// What a delivery costs the customer here (docs/delivery.md, "The delivery fee"): whether a fee is
  /// charged, by miles or minutes, and the prices. The last list read when nothing answers, so a delivery
  /// taken in an outage is still asked what it costs (ADR 6). Null from a hub older than the fee, which
  /// charges none: the form then asks nothing.
  Future<DeliveryFees?> deliveryFees() async {
    try {
      return await _repeated('/settings/delivery_fee', DeliveryFees.fromJson, remember: 'delivery_fee');
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets what a delivery costs for every terminal. The answer is the
  /// list as the hub keeps it: in order of how far the bands reach.
  Future<DeliveryFees> saveDeliveryFees(String token, DeliveryFees fees) async => DeliveryFees.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/delivery_fee'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(fees.toJson()),
      ),
    ),
  );

  /// How far a delivery's address is from the restaurant, and the band of the fee it falls in (docs/
  /// delivery.md, "Looking the distance up"): the hub asks its map service, which is sent the two addresses
  /// and nothing else. It may take a few seconds. Throws [ApiException] when there is no distance: 409 where
  /// the hub looks nothing up, 424 with the words for the form in its detail when the service gave none.
  ///
  /// With the customer's [phone] the hub first looks at their own earlier deliveries: one to this address
  /// says how far it is, and nobody is asked ("Customers who order again"). The number goes no further than
  /// the hub. [fresh] asks the map service all the same.
  ///
  /// [now] says the delivery is for now. Where live traffic is turned on ("Live traffic") the hub then
  /// also asks how long the drive is at this minute, beside the distance, and the answer carries it
  /// ([FeeLookup.driveNow]).
  Future<FeeLookup> deliveryDistance(String address, {String phone = '', bool fresh = false, bool now = false}) async {
    final digits = phoneDigits(phone);
    final answer = await _post('/delivery/distance', {
      'address': address,
      if (digits.isNotEmpty) 'phone': digits,
      if (fresh) 'fresh': true,
      if (now) 'now': true,
    }, timeout: const Duration(seconds: 9));
    try {
      return FeeLookup.fromJson(answer);
    } on FormatException catch (err) {
      throw ApiException(err.message);
    }
  }

  /// Live traffic for deliveries as the location has it (docs/delivery.md, "Live traffic"): whether a
  /// delivery for now is promised by the roads as they are, the minutes the kitchen needs before the
  /// drive, and what the hub has for it. Null from a hub older than live traffic.
  Future<LiveDrive?> liveDrive() async {
    try {
      return LiveDrive.fromJson(await _get('/settings/live_drive'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns live traffic on or off and says how long the kitchen
  /// needs before the drive. Orders already taken keep the time they were promised.
  Future<LiveDrive> saveLiveDrive(String token, LiveDrive setting) async => LiveDrive.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/live_drive'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// Which map services are asked how far a delivery goes and how long the drive is right now, in the order
  /// they are asked, and how each stands today (docs/delivery.md, "Which service is asked first"). Null from
  /// a hub older than the order, which asks Geocodio and then Google as it always did.
  Future<DriveLookups?> driveLookups() async {
    try {
      return DriveLookups.fromJson(await _get('/settings/drive_lookups'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) puts the map services in the order they are asked and turns each
  /// on or off: for how far a delivery goes ([distance]), for the drive right now ([traffic]), or both. The
  /// one that is left out stays as it is.
  Future<DriveLookups> saveDriveLookups(String token, {DriveOrder? distance, DriveOrder? traffic}) async =>
      DriveLookups.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/drive_lookups'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'distance': ?distance?.toJson(), 'traffic': ?traffic?.toJson()}),
          ),
        ),
      );

  /// Until when the list of addresses is not asked for: a hub older than the list said it has none.
  DateTime? _noAddressListUntil;

  /// What the letters typed in an address box could become (docs/delivery.md, "A list of addresses while
  /// typing"): the restaurant's own earlier deliveries first, with the ones of the customer at [phone] at
  /// the head, and a map service's answers where a manager turned that on. The number goes no further than
  /// the hub. With [own] false (the restaurant's own address) no delivery is listed.
  ///
  /// A list is a help and no more: null when the hub gave none, whatever the reason, and never a reason
  /// to turn away from a hub. A hub older than the list is left alone for ten minutes.
  Future<AddressSuggestions?> suggestAddresses(String typed, {String phone = '', bool own = true}) async {
    final until = _noAddressListUntil;
    if (until != null && DateTime.now().isBefore(until)) return null;
    final digits = phoneDigits(phone);
    final (status, answer) = await _aside('/addresses/suggest', {
      'typed': typed,
      if (digits.isNotEmpty) 'phone': digits,
      if (!own) 'own': false,
    });
    if (status == 404 || status == 405) _noAddressListUntil = DateTime.now().add(const Duration(minutes: 10));
    return answer == null ? null : AddressSuggestions.fromJson(answer);
  }

  /// The parts of an address a map service listed without all of them (docs/delivery.md, "The address in
  /// its parts"): Google's list names the street, the town and the state and no ZIP, and the hub asks it
  /// once more about the one line somebody tapped ([AddressSuggestion.ref]). Null for a line with nothing
  /// more to ask, and when the hub gave none, whatever the reason: a help, like the list itself.
  Future<AddressParts?> wholeAddress(AddressSuggestion picked) async {
    final ref = picked.ref;
    if (ref == null || picked.own) return null;
    final (_, answer) = await _aside('/addresses/whole', {
      'service': picked.from,
      'ref': ref,
    }, timeout: const Duration(seconds: 3));
    return AddressParts.of(answer?['parts']);
  }

  /// Which map services the list of addresses asks as well as the restaurant's own deliveries, as the
  /// location has it, and how each stands. Null from a hub older than the list.
  Future<AddressListSetting?> addressList() async {
    try {
      return AddressListSetting.fromJson(await _get('/settings/address_list'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns map services on or off for the list of addresses.
  Future<AddressListSetting> saveAddressList(String token, AddressListSetting setting) async =>
      AddressListSetting.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/settings/address_list'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode(setting.toJson()),
          ),
        ),
      );

  /// Has the hub ask one map service once (`google`, `mapbox`, `azure`), about the restaurant's own address,
  /// and says how it went: how a manager finds out whether the hub's key for it lists addresses. Throws
  /// [ApiException] 409 on a hub with no key for it. A hub from before there were several asks Google.
  Future<AddressListTry> tryAddressList(String token, {String service = 'google'}) async => AddressListTry.fromJson(
    await _post('/settings/address_list/try', <String, dynamic>{'service': service}, headers: _bearer(token)),
  );

  /// Asks the one map service [via] (`geocodio`, `google`) how far [address] is from the restaurant, to try
  /// its key out: nothing remembered answers, and nothing is kept. Throws [ApiException] like
  /// [deliveryDistance].
  Future<Measured> tryMaps(String address, String via) async {
    final answer = await _post('/delivery/distance', {
      'address': address,
      'via': via,
    }, timeout: const Duration(seconds: 12));
    final measured = Measured.of(answer);
    if (measured == null) throw ApiException('no distance in the answer');
    return measured;
  }

  // Shipday (docs/shipday.md). -------------------------------------------------------------------------------

  /// Shipday's deliveries and drivers as the hub last heard of them, each delivery with the check it is on
  /// the POS. The very same object as last time while nothing changed. With [looking] the hub takes it
  /// that a screen shows the answer, and asks Shipday oftener for the next two minutes. Null from a hub
  /// older than reading Shipday.
  Future<ShipdayBoard?> shipday({bool looking = false}) async {
    try {
      return await _repeated('/shipday', ShipdayBoard.fromJson, query: looking ? const {'looking': 'true'} : null);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Shipday's picture as last read ([shipday]).
  ShipdayBoard? get shipdayHeld => _held('/shipday');

  /// Asks Shipday now, out of the hub's own turn: the screen's button. Answers what came of it and the
  /// picture after it. The hub waits for Shipday, so this waits longer than most calls. 409 from a hub
  /// with no key for Shipday.
  Future<ShipdayAsked> shipdayAsk() async => ShipdayAsked.fromJson(
    await _post('/shipday/ask', const <String, dynamic>{}, timeout: const Duration(seconds: 30)),
  );

  /// Gives a delivery nobody has to a driver, by Shipday's own ids of both ([staffId] asks). Shipday tells
  /// the driver. The hub reads Shipday's list first and sends nothing where the delivery no longer stands
  /// as the screen showed it, then reads it again: this waits for all three. 409 from a hub with no key,
  /// 404 or 405 from one that only reads Shipday.
  Future<ShipdayChanged> shipdayGive(int orderId, int driverId, {required String staffId}) async =>
      ShipdayChanged.fromJson(
        await _post('/shipday/orders/$orderId/driver', {
          'staff_id': staffId,
          'driver_id': driverId,
        }, timeout: const Duration(seconds: 60)),
      );

  /// Takes a delivery back from the driver this screen shows it with ([driverId]), so that nobody has it.
  /// Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayTakeBack(int orderId, int driverId, {required String staffId}) async =>
      ShipdayChanged.fromJson(
        await _post('/shipday/orders/$orderId/driver/back', {
          'staff_id': staffId,
          'driver_id': driverId,
        }, timeout: const Duration(seconds: 60)),
      );

  /// Marks a delivery as it goes: [status] is one of Shipday's own words, among the steps the hub lists for
  /// it, and [was] where this screen showed it standing. Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayMark(
    int orderId,
    String status, {
    required String was,
    required String staffId,
  }) async => ShipdayChanged.fromJson(
    await _post('/shipday/orders/$orderId/status', {
      'staff_id': staffId,
      'status': status,
      'was': was,
    }, timeout: const Duration(seconds: 60)),
  );

  /// Tells Shipday that a delivery is ready for pickup: the food is made and waits for its driver. Shipday's
  /// list never shows it, so the answer's `done` is Shipday's own word and its `shown` is always false.
  /// Like [shipdayGive] otherwise.
  Future<ShipdayChanged> shipdayReady(int orderId, {required String staffId}) async => ShipdayChanged.fromJson(
    await _post('/shipday/orders/$orderId/ready', {'staff_id': staffId}, timeout: const Duration(seconds: 60)),
  );

  /// Makes a delivery in Shipday of a check taken at the POS ([staffId] asks): a real one, which Shipday's
  /// drivers can be given. The hub reads Shipday's list first and sends nothing where Shipday has the check
  /// already, or where the check is not one to send. Answers what came of it and the picture after it. 409
  /// from a hub with no key for Shipday, 404 or 405 from one older than sending.
  Future<ShipdaySent> shipdaySend(String orderId, {required String staffId}) async => ShipdaySent.fromJson(
    await _post(
      '/shipday/send',
      {'staff_id': staffId, 'order_id': orderId},
      timeout: const Duration(seconds: 60),
      once: true,
    ),
  );

  /// Whether what Shipday says of a delivery moves its check on the POS (`GET /settings/shipday`,
  /// docs/shipday.md, "Shipday moves the check"), for the screen that sets it: null from a hub older than
  /// that, which follows nothing.
  /// And whether a delivery's check marked Ready on the POS tells Shipday it is ready for pickup
  /// ([ShipdaySetting.tellsReady], docs/shipday.md, "Saying it is ready for pickup"): null there from a hub
  /// older than that.
  Future<ShipdaySetting?> shipdaySetting() async {
    try {
      return await _repeated('/settings/shipday', ShipdaySetting.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says what the location wants of Shipday: whether it moves the
  /// checks, whether a check marked Ready tells it, and what Shipday is told of the restaurant with a
  /// delivery the POS sends it ([pickupName], [pickupAddress]; empty for what the hub knows anyway). Only
  /// what is named is sent, and the hub keeps the rest as it stands: a hub from before one of them is never
  /// sent it.
  Future<ShipdaySetting> saveShipdaySetting(
    String token, {
    bool? movesChecks,
    bool? tellsReady,
    String? pickupName,
    String? pickupAddress,
  }) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/shipday'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({
          'moves_checks': ?movesChecks,
          'tells_ready': ?tellsReady,
          'pickup_name': ?pickupName,
          'pickup_address': ?pickupAddress,
        }),
      ),
    );
    return ShipdaySetting.fromJson(kept);
  }

  /// A manager's try of the hub's key for Shipday: Shipday is asked once, for its deliveries and its
  /// drivers, and nothing is changed there. Answers how the keys stand, with what the try came to in
  /// [HubKeys.shipdayTried]. 409 on a hub without the key, 404 from one older than reading Shipday.
  Future<HubKeys> tryShipday(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(Uri.parse('$base/hub/shipday/try'), headers: _bearer(token)),
      timeout: const Duration(seconds: 45),
    ),
  );
}
