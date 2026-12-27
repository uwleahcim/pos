part of '../api.dart';

/// The location's settings that belong to no single part (seats, PIN entry, quotes and rush, coursing,
/// voids, bags), who may do what, the devices seen, the hub's keys, and the screens' own keys.
mixin _SettingsApi on PosTransport {
  /// Whether a table's dishes are rung in on seats (`GET /settings/seats`, docs/location-settings.md); the
  /// last answer read when nothing answers, so a check taken with no hub looks the way the location set
  /// it (ADR 6). A hub older than the setting has seats, as every table had before a location could say.
  Future<bool> seats() async => await seatsSetting() ?? true;

  /// [seats] as last read ([_held]): what a check opens with at once, while the hub is asked again.
  bool? get seatsHeld => _held('/settings/seats');

  /// The same as the hub keeps it, for the screen that sets it: null from a hub older than the setting.
  Future<bool?> seatsSetting() async {
    try {
      return await _repeated('/settings/seats', (json) => json['enabled'] as bool? ?? true, remember: 'seats');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns the seats of a table's order on or off for every terminal.
  Future<bool> saveSeats(String token, {required bool enabled}) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/seats'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'enabled': enabled}),
      ),
    );
    return kept['enabled'] as bool? ?? enabled;
  }

  /// Whether a PIN is sent the moment its last digit is typed, with nothing more to press (auto-confirm,
  /// docs/location-settings.md), as this app last read it ([readPinAuto]). On until a hub says otherwise: the
  /// sign-in pad always did, and so does a hub older than the setting. The sign-in pad and every box that
  /// asks for a PIN follow it.
  final ValueNotifier<bool> pinAuto = ValueNotifier(true);

  /// Reads the location's word on auto-confirm into [pinAuto] (`GET /settings/pin_entry`, which any screen
  /// may read: nobody is signed in at the pad). With no backend answering it is the last answer read, so a
  /// location that turned it off stays off through an outage; with none ever read it stays as it stands.
  Future<bool> readPinAuto() async {
    try {
      pinAuto.value = await pinAutoSetting() ?? true;
    } on ApiException {
      // keeps what it has
    }
    return pinAuto.value;
  }

  /// The same as the hub keeps it, for the screen that sets it: null from a hub older than the setting.
  Future<bool?> pinAutoSetting() async {
    try {
      return await _repeated(
        '/settings/pin_entry',
        (json) => json['auto_confirm'] as bool? ?? true,
        remember: 'pin_entry',
      );
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns auto-confirm on or off for every terminal. [pinAuto]
  /// follows on this one at once.
  Future<bool> savePinAuto(String token, {required bool on}) async {
    final kept = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/pin_entry'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'auto_confirm': on}),
      ),
    );
    return pinAuto.value = kept['auto_confirm'] as bool? ?? on;
  }

  /// Minutes each channel promises a takeout order, which channels may pay at pickup, the rush a manager
  /// set for tonight and the minutes a big order adds; the last answer read when nothing answers, so an
  /// order taken with no hub is still quoted the location's way (ADR 6).
  Future<Quotes> quotes() => _repeated('/settings/quotes', Quotes.fromJson, remember: 'quotes');

  /// The quote times and the rush as last read ([quotes]).
  Quotes? get quotesHeld => _held('/settings/quotes');

  /// Whether dishes are coursed, the courses by name and where a new dish goes; the last answer read when
  /// nothing answers, so a check can still be coursed the usual way (ADR 6).
  Future<Coursing> coursing() => _repeated('/settings/coursing', Coursing.fromJson, remember: 'coursing');

  /// [coursing] as last read ([_held]): what a check opens with at once, while the hub is asked again.
  Coursing? get coursingHeld => _held('/settings/coursing');

  /// A manager (token from [adminSession]) sets the coursing for every terminal. A course without an id is
  /// new; the answer carries the id the hub gave it.
  Future<Coursing> saveCoursing(String token, Coursing coursing) async => Coursing.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/coursing'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(coursing.toJson()),
      ),
    ),
  );

  /// A manager (token from [adminSession]) sets the quote times for every terminal.
  Future<Quotes> saveQuotes(String token, Quotes quotes) async => Quotes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/quotes'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(quotes.toJson()),
      ),
    ),
  );

  /// A manager (token from [adminSession]) says the kitchen is behind: [minutes] more on every quote made
  /// from now on, on every terminal, until the night is over; 0 takes it off. Answers with the quotes as
  /// they stand now.
  Future<Quotes> saveRush(String token, int minutes) async => Quotes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/rush'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'minutes': minutes}),
      ),
    ),
  );

  /// The device names of the screens the hub has heard from, by name. A manager picks a desk phone's screen
  /// from them.
  Future<List<String>> devicesSeen() async {
    final json = await _get('/devices');
    return [
      for (final seen in json['devices'] as List? ?? const [])
        if ((seen as Map<String, dynamic>)['device'] case final String name when name.isNotEmpty) name,
    ];
  }

  /// What voiding a dish the kitchen already has takes at this location: a manager's PIN or not, and the
  /// reasons to pick from. The last answer read when nothing answers, so the reasons still show (ADR 6).
  /// Null from a hub older than the rule, which asks for nothing.
  Future<VoidRules?> voidRules() async {
    try {
      final rules = await _repeated('/settings/voids', VoidRules.fromJson, remember: 'voids');
      return rules.reasons.isEmpty ? null : rules;
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the void rules for every terminal. A reason without an id is
  /// new; the answer carries the id the hub gave it.
  Future<VoidRules> saveVoidRules(String token, VoidRules rules) async => VoidRules.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/voids'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(rules.toJson()),
      ),
    ),
  );

  /// The one question asked before a to-go order is sent (docs/to-go-question.md), as the location set it:
  /// whether it is asked, its words and what it offers. The last answer read when nothing answers, so an
  /// order taken in an outage is still asked about (ADR 6). Null from a hub older than the question, which
  /// keeps no answer: the screen then asks nothing.
  Future<BagQuestion?> bagQuestion() async {
    try {
      return await _repeated('/settings/bag', BagQuestion.fromJson, remember: 'bag');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the to-go question for every terminal. A choice without an
  /// id is new; the answer carries the id the hub gave it.
  Future<BagQuestion> saveBagQuestion(String token, BagQuestion question) async => BagQuestion.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/bag'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(question.toJson()),
      ),
    ),
  );

  /// Who may do what at this location, as this app last read it ([readPowers]); until then, and with a hub
  /// older than the table, the standard one: what the hub did before the table could be changed.
  final ValueNotifier<Powers> powers = ValueNotifier(Powers.standard);

  /// The location's table of who may do what, as the hub has it now; null from a hub older than the table.
  /// [powers] follows.
  Future<Powers?> powersTable() async {
    try {
      return powers.value = Powers.fromJson(await _get('/settings/powers'));
    } on ApiException catch (err) {
      if (err.status != 404) rethrow;
      powers.value = Powers.standard; // a hub older than the table does what the standard one says
      return null;
    }
  }

  /// Reads the location's table of who may do what into [powers]. With no backend answering it stays as it
  /// was last read: the hub weighs every step itself, so a table that is behind only shows an entry too
  /// many or too few.
  Future<Powers> readPowers() async {
    try {
      await powersTable();
    } on ApiException {
      // keeps what it has
    }
    return powers.value;
  }

  /// How the machine under the hub is (docs/hub-operations.md, "What a manager sees of it in the app"), as it
  /// was last read for the manager who is signed in here ([readHubMachine]): what the cloud is marked for and
  /// its card says. Null while no manager is ([Session] clears it at every change of person), before the first
  /// answer, and from a hub older than it.
  final ValueNotifier<HubMachine?> hubMachine = ValueNotifier(null);

  /// Reads [hubMachine] with the sign-in of the manager at this screen; for anybody else the hub has no
  /// answer, so nobody else is asked for. With nothing answering it stays as it was. An answer that comes
  /// when that manager is gone from the screen is dropped.
  Future<void> readHubMachine() async {
    final manager = signedInToken;
    if (manager == null) return;
    HubMachine? machine;
    try {
      machine = await _repeated('/hub/machine', HubMachine.fromJson);
    } on ApiException catch (err) {
      if (err.status != 403 && err.status != 404) return;
    }
    if (!_disposed && manager == signedInToken) hubMachine.value = machine;
  }

  /// A manager or an owner (token from [adminSession]) hands powers out, or takes them back.
  Future<Powers> savePowers(String token, Powers next) async {
    final saved = Powers.fromJson(
      await _withFailover(
        (base) => _client.put(
          Uri.parse('$base/settings/powers'),
          headers: {'content-type': 'application/json', ..._bearer(token)},
          body: jsonEncode(next.toJson()),
        ),
      ),
    );
    return powers.value = saved;
  }

  // The hub's keys (docs/hub-keys.md). ----------------------------------------------------------------------

  /// The hub's keys for the services outside the restaurant, as a manager (token from [adminSession]) may
  /// see them: which are in force, where each came from, its last characters. Never a key. Null from a hub
  /// older than keys typed in the app.
  Future<HubKeys?> hubKeys(String token) async {
    try {
      return HubKeys.fromJson(await _get('/hub/keys', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager typed the key [name]: `key`, and for Apple's the text of the .p8 file with `key_id`,
  /// `team_id` and `bundle_id`; for the Twilio account (`texts`) the Auth Token with `account`, `sender` and
  /// `key_sid`. The hub checks it, seals it and uses it at once. Answers how every key
  /// stands after it. 422 with words for the dialog in its detail when the hub does not take it for a key.
  Future<HubKeys> saveHubKey(String token, String name, Map<String, String> typed) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/keys/$name'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(typed),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// Another account of the restaurant's with GloriaFood (docs/online-orders.md, "Several accounts"): what
  /// the restaurant calls it, its key for asking, and whether it is the one it only tests with. Answers
  /// with how the keys stand; an [ApiException] with the hub's words for a name or a key it does not take.
  Future<HubKeys> addOnlineAccount(
    String token, {
    required String name,
    required String key,
    bool test = false,
  }) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/online/accounts'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'name': name, 'key': key, 'test': test}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// An account's name, or whether it is the one for testing; what is left out stays. Its key is not touched.
  Future<HubKeys> changeOnlineAccount(String token, String id, {String? name, bool? test}) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/online/accounts/$id'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'name': ?name, 'test': ?test}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The name on the internet GloriaFood sends its pushes to ("orders.example.com", with or without
  /// https:// and the path), remembered on the hub for trying the way in; empty forgets it. Answers with
  /// how the keys stand; an [ApiException] with the hub's words for what is no such name.
  Future<HubKeys> savePushAddress(String token, String address) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/hub/online/push/address'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'address': address}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The hub tries its own way in for GloriaFood's pushes: it knocks at its push door, and, where an
  /// address is known, from outside at that address ([HubKeys.tried]). No key is sent anywhere. The hub
  /// waits for the outside, so this waits longer than most calls. 409 from a hub with no key for pushes.
  Future<HubKeys> tryWayIn(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/online/push/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: '{}',
      ),
      timeout: const Duration(seconds: 45),
    ),
  );

  /// One text to [to] now, through the Twilio account the hub holds (docs/texts.md): a manager's try of it.
  /// Answers how the keys stand, with what the try came to in [HubKeys.textTried]. The hub waits a few
  /// seconds to hear from the phone company. 409 on a hub without a Twilio account, 404 from one older
  /// than texts that really go out. The number is used for that one text and kept nowhere.
  Future<HubKeys> tryTexts(String token, String to) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'to': to}),
      ),
      timeout: const Duration(seconds: 45),
      once: true,
    ),
  );

  /// Twilio's way in is turned on (docs/text-inbox.md, "Instant delivery and pictures"): the hub makes its
  /// address for Twilio's calls, unless it has one; with [again] a new one, after which the one Twilio has
  /// is dead. Answers how the keys stand, the address in [HubKeys.textsWay]. 409 `no_service` on a hub
  /// without a Twilio account, 404 from one older than this.
  Future<HubKeys> turnOnTextsWay(String token, {bool again = false}) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/way'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'again': again}),
      ),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// Twilio's way in is turned off: its address is forgotten and the hub's door lets no call of Twilio's in.
  Future<HubKeys> turnOffTextsWay(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/texts/way'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// The hub tries Twilio's way in: it calls its own address for Twilio at its push door, and, where it has
  /// a name on the internet, from outside ([HubKeys.textsWayTried]). Nothing is asked of Twilio. The hub
  /// waits for the outside, so this waits longer than most calls. 409 while it is not turned on.
  Future<HubKeys> tryTextsWay(String token) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.post(
        Uri.parse('$base/hub/texts/way/try'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: '{}',
      ),
      timeout: const Duration(seconds: 45),
    ),
  );

  /// An account is gone, and its key with it: the hub stops asking it. Not the first account.
  Future<HubKeys> removeOnlineAccount(String token, String id) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/online/accounts/$id'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  /// A manager removed the key [name]: none is in force from now on. Answers how every key stands after it.
  Future<HubKeys> removeHubKey(String token, String name) async => HubKeys.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/keys/$name'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  // The screens' own keys (docs/screens.md). ----------------------------------------------------------------

  /// What the hub makes of this screen's key, and whether it takes unenrolled screens (`GET /screens/me`).
  /// Answered to every screen, enrolled or not; a hub older than the keys says so ([ScreenStanding.older]).
  Future<ScreenStanding> screenStanding() async {
    try {
      final said = await _get('/screens/me');
      told(said['tls']); // the location's authority, where this screen holds none yet (docs/tls.md)
      return ScreenStanding.fromJson(said);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return const ScreenStanding.older();
      rethrow;
    }
  }

  /// A key for this screen, in return for a manager's session (the PIN was typed here): the hub's answer,
  /// with `token`, `screen_id`, `name`, `expires`, `enrolled_by` and `enrolled_ms`. The caller keeps the
  /// token on the device ([Settings.saveScreenKey]); it is sent with every call from then on.
  /// The answer's `tls`, the location's authority, is kept where this screen holds none yet (docs/tls.md).
  Future<Map<String, dynamic>> enrollScreen(String token, {required String device}) async {
    final made = await _post('/screens/enroll', {'device': device}, headers: _bearer(token));
    told(made['tls']);
    return made;
  }

  /// The list for a manager: every screen enrolled, the names heard from without a key, and the rule. Null
  /// from a hub older than the keys.
  Future<EnrolledScreens?> enrolledScreens(String token) async {
    try {
      return EnrolledScreens.fromJson(await _get('/screens', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager takes a screen's key back: it is turned away from its next call on. The line as it stands
  /// after; an [ApiException] for this screen's own (409 `this_screen`) or one on no line (404).
  Future<EnrolledScreen> revokeScreen(String token, String screenId) async =>
      EnrolledScreen.fromJson(await _post('/screens/$screenId/revoke', const {}, headers: _bearer(token)));

  /// A manager turns the rule on or off: whether a screen without a key is turned away. On only from an
  /// enrolled screen (409 `this_screen_first` otherwise). Answers the rule as the hub keeps it.
  Future<bool> saveScreensRule(String token, {required bool enrolledOnly}) async {
    final json = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/screens/rule'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'enrolled_only': enrolledOnly}),
      ),
    );
    return json['enrolled_only'] == true;
  }

  /// A manager turns the rule on plain http on or off (docs/tls.md): whether a screen's call in plain http is
  /// turned away. On only over https (409 `encrypted_first` otherwise), and only at a hub that serves it (409
  /// `no_tls`). Answers the rule as the hub keeps it.
  Future<bool> saveEncryptedRule(String token, {required bool encryptedOnly}) async {
    final json = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/screens/rule'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'encrypted_only': encryptedOnly}),
      ),
    );
    return json['encrypted_only'] == true;
  }
}
