part of '../api.dart';

/// The kitchen: its screens and their minutes, the prep list, the kitchen's notes and the waste log.
mixin _KitchenApi on PosTransport {
  /// The screen of these stations, by their codes (docs/kitchen-screens.md): the tickets they still have to
  /// make and the last ones they finished. With [pass], the pass instead: the dishes of these stations (of
  /// every station when none is named) whole on one ticket, with what each station has made. Null from a hub
  /// older than the screens, or than the pass.
  Future<KitchenBoard?> kitchenScreen(List<String> stations, {bool pass = false}) async {
    try {
      return await _repeated(
        pass ? '/kitchen/pass' : '/kitchen/screen',
        KitchenBoard.fromJson,
        query: stations.isEmpty ? null : {'stations': stations.join(',')},
      );
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// After how many minutes in the kitchen a ticket on a station's screen turns amber and red. Null from a
  /// hub older than the screens.
  Future<KitchenMinutes?> kitchenMinutes() async {
    try {
      return KitchenMinutes.fromJson(await _get('/settings/kitchen_screens'));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets those minutes for every station's screen.
  Future<KitchenMinutes> saveKitchenMinutes(String token, KitchenMinutes minutes) async => KitchenMinutes.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/kitchen_screens'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(minutes.toJson()),
      ),
    ),
  );

  /// The prep list of [day] (a day of service, `2026-11-21`; docs/catering.md): what its orders ahead need
  /// made, added up for each station. Null from a hub older than the list.
  Future<PrepList?> prepList(String day) async {
    try {
      return await _repeated('/orders/ahead/prep', PrepList.fromJson, query: {'day': day});
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Prints the prep list of [day] at [printer] (the one this screen keeps for its bills, by id) or, without
  /// one, where the location's bills print. Returns the name of the printer it was sent to. 409 with a
  /// `message` when the day has no dish or the location has no printer.
  Future<String> printPrep(String day, {String? printer}) async => _printedAt(
    await _post(
      '/orders/ahead/prep/print',
      {'day': day, 'printer': ?printer},
      timeout: const Duration(seconds: 6),
      once: true,
    ),
  );

  /// The one-tap notes as this terminal last read them, for a dish's sheet opened before the hub answers
  /// again: the buttons are there at once.
  List<String> kitchenNotesKnown = const [];

  /// The location's one-tap notes to the kitchen (docs/kitchen-notes.md), in the order the buttons show. The
  /// last list read when nothing answers, so the buttons are there in an outage (ADR 6). Null from a hub
  /// older than the notes: the note is typed then, as before.
  Future<KitchenNotes?> kitchenNotes() async {
    try {
      final read = await _repeated('/settings/kitchen_notes', KitchenNotes.fromJson, remember: 'kitchen_notes');
      kitchenNotesKnown = read.notes;
      return read;
    } on ApiException catch (err) {
      if (err.status != 404) rethrow;
      kitchenNotesKnown = const [];
      return null;
    }
  }

  /// A manager (token from [adminSession]) lists the one-tap notes for every terminal.
  Future<KitchenNotes> saveKitchenNotes(String token, KitchenNotes notes) async {
    final saved = KitchenNotes.fromJson(
      await _withFailover(
        (base) => _client.put(
          Uri.parse('$base/settings/kitchen_notes'),
          headers: {'content-type': 'application/json', ..._bearer(token)},
          body: jsonEncode(notes.toJson()),
        ),
      ),
    );
    kitchenNotesKnown = saved.notes;
    return saved;
  }

  // The waste log (docs/waste-log.md). -----------------------------------------------------------------------

  /// One day of the waste log, the newest entry first, with the location's reasons: the day that is running,
  /// or [day] ("2026-11-16"). 404 from a hub older than the log.
  Future<WasteDay> wasteDay({String? day}) async => WasteDay.fromJson(await _get('/waste', query: {'day': ?day}));

  /// Somebody writes down food that was wasted: a dish of the menu ([variantId], which the hub names and
  /// prices itself) or something typed ([name]), how many, and a reason of the location's list. [id] is
  /// what the screen calls the entry (`MadeOnce`; [entryId] is the dish's place on the menu): sent twice,
  /// it is written once.
  Future<WasteEntry> logWaste({
    required String staffId,
    String? variantId,
    String? entryId,
    String name = '',
    required int qty,
    required String reason,
    String note = '',
    String? device,
    String? id,
  }) async => WasteEntry.fromJson(
    await _post('/waste', {
      'staff_id': staffId,
      'variant_id': ?variantId,
      'entry_id': ?entryId,
      'name': name,
      'qty': qty,
      'reason': reason,
      'note': note,
      'device': device ?? '',
      'id': ?id,
    }),
  );

  /// Strikes an entry out: the person who wrote it, the day they wrote it ([staffId]), or a manager any day
  /// ([token]). It stays in the log, readable, and counts in no total.
  Future<WasteEntry> strikeWaste(String entryId, {String staffId = '', String? token}) async => WasteEntry.fromJson(
    await _post('/waste/$entryId/strike', {'staff_id': staffId}, headers: token == null ? null : _bearer(token)),
  );

  /// The waste of a span of days added up by day, by reason and by dish (manager token). The days are asked
  /// as [salesReport] asks them. 404 from a hub older than the log.
  Future<WasteReport> wasteReport(String token, {String? from, String? to}) async =>
      WasteReport.fromJson(await _get('/reports/waste', query: {'from': ?from, 'to': ?to}, headers: _bearer(token)));

  /// The location's reasons for the waste log, in the order the buttons show. Null from a hub older than
  /// the log.
  Future<WasteReasons?> wasteReasons() async {
    try {
      return WasteReasons.fromJson(await _get('/settings/waste'));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) lists the reasons for every terminal.
  Future<WasteReasons> saveWasteReasons(String token, List<String> reasons) async => WasteReasons.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/waste'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'reasons': reasons}),
      ),
    ),
  );
}
