part of '../api.dart';

/// Printing: the printers and what their tickets say, the guest's bill, the print jobs a device takes for
/// the hub, and the print log.
mixin _PrintingApi on PosTransport {
  /// The kitchen printers as the hub keeps them, with where they came from (the setting, or the hub's
  /// POS_PRINTERS until a manager saves).
  Future<PrinterSettings> printerSettings() => _get('/settings/printers').read(PrinterSettings.fromJson);

  /// A manager (token from [adminSession]) sets the printers for the whole location. A printer without an id
  /// is new and gets one from the hub; the rest keep theirs, since fallbacks name them.
  Future<PrinterSettings> savePrinterSettings(String token, PrinterSettings printers) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/printers'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(printers.toJson()),
    ),
  ).read(PrinterSettings.fromJson);

  /// What the kitchen tickets of one send say about each other at this location ("Ticket 2 of 3", "Also at"),
  /// and whether a to-go order's takeout ticket says PAID or NOT PAID.
  Future<TicketWords> ticketWords() => _get('/settings/tickets').read(TicketWords.fromJson);

  /// A manager (token from [adminSession]) turns any of the lines on or off; the next ticket prints by it.
  Future<TicketWords> saveTicketWords(String token, TicketWords words) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/tickets'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(words.toJson()),
    ),
  ).read(TicketWords.fromJson);

  /// The stations each screen prints no ticket at, as the hub keeps them. Null from a hub older than that,
  /// where every screen prints everywhere.
  Future<TicketSkips?> ticketSkips() async {
    try {
      return await _get('/settings/ticket_skips').read(TicketSkips.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) says which stations each screen prints no ticket at, the whole
  /// list at once. The next send prints by it.
  Future<TicketSkips> saveTicketSkips(String token, TicketSkips skips) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/ticket_skips'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(skips.toJson()),
    ),
  ).read(TicketSkips.fromJson);

  /// The guest's bill at this location: where it prints, what stands at its top and foot, and the printers
  /// by name. Null from a hub older than the bill, which prints none. [soon] for a box that a tap opens
  /// ([_repeated]).
  Future<BillSettings?> billSettings({bool soon = false}) async {
    try {
      return await _repeated('/settings/bill', BillSettings.fromJson, soon: soon);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets where the location's bills print ([printer], a printer's id;
  /// null for the usual one) and the lines at their foot. The next bill prints by it. [header] is the lines
  /// at their top for a hub older than the restaurant's details ([restaurantDetails]), which is where the
  /// top of the bill is typed now; left out, those lines stay as they are.
  Future<BillSettings> saveBillSettings(
    String token, {
    required String? printer,
    List<String>? header,
    required List<String> footer,
  }) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/bill'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({'printer': printer, 'header': ?header, 'footer': footer}),
    ),
  ).read(BillSettings.fromJson);

  /// What the restaurant says of itself on its papers: its name, address, phone and fax numbers, email
  /// address, website and hours. Null from a hub older than them, which heads a bill with the lines typed
  /// under The bill.
  Future<RestaurantDetails?> restaurantDetails() async {
    try {
      return await _get('/settings/restaurant').read(RestaurantDetails.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) sets the restaurant's details. The next paper prints by them.
  Future<RestaurantDetails> saveRestaurantDetails(String token, RestaurantDetails details) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/restaurant'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(details.toJson()),
    ),
  ).read(RestaurantDetails.fromJson);

  /// Prints the guest's bill for [orderId] as the hub reckons its check at this moment: at [printer] (the one
  /// this screen keeps for its bills, by id) or, without one, where the location's bills print. Returns the
  /// name of the printer it was sent to and how many bills went: a table that pays on several checks gets
  /// one for each, or the one of [check] alone. 409 with a `message` when the check is empty, the table has
  /// no such check or the location has no printer.
  Future<({String at, int bills})> printBill(String orderId, {String? printer, int? check}) => _post(
    '/orders/$orderId/bill',
    {'printer': ?printer, 'check': ?check},
    timeout: const Duration(seconds: 6),
    once: true,
  ).read((json) => (at: _printedAt(json), bills: (json['bills'] as num?)?.toInt() ?? 1));

  /// A made-up bill under the lines being tried, at the printer being tried (null for the usual one), before
  /// any of it is saved (manager token). Returns the name of the printer it was sent to. [header] as for
  /// [saveBillSettings].
  Future<String> printBillSample(
    String token, {
    required String? printer,
    List<String>? header,
    required List<String> footer,
  }) => _post(
    '/print/bill-sample',
    {'printer': printer, 'header': ?header, 'footer': footer},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);

  /// The stations the menu prints at, with the printer serving each and the ones that have none yet.
  Future<StationList> printStations() => _get('/print/stations').read(StationList.fromJson);

  /// The hub looks for printers (port 9100) on the subnets of [addresses] (this terminal's own and the hub's),
  /// of its printers and of itself, and says which language each one speaks. A few seconds (manager token).
  Future<List<FoundPrinter>> discoverPrinters(String token, {List<String> addresses = const []}) =>
      _post(
        '/print/discover',
        {'addresses': addresses},
        headers: _bearer(token),
        timeout: const Duration(seconds: 40),
      ).read(
        (json) => [
          for (final f in json['found'] as List? ?? const []) FoundPrinter.fromJson((f as Map).cast<String, dynamic>()),
        ],
      );

  /// Whether the printer at [address] answers and which language it speaks, without printing (manager token).
  Future<FoundPrinter> identifyPrinter(String token, String address) => _post(
    '/print/identify',
    {'address': address},
    headers: _bearer(token),
    timeout: const Duration(seconds: 15),
  ).read(FoundPrinter.fromJson);

  /// The printers the backend knows, each by its name and the address it prints at.
  Future<List<({String name, String address})>> printers() => _get('/print/printers').read(
    (json) => [
      for (final row in json['printers'] as List)
        (name: (row as Map)['name'] as String, address: row['address'] as String),
    ],
  );

  /// One queued print job for a printer in `printers`, with its bytes, or null when there is none.
  Future<PrintJob?> claimPrintJob({required String relay, required List<String> printers}) =>
      _post('/print/jobs/claim', {'relay': relay, 'printers': printers}).read(
        (json) => switch (json['job']) {
          null => null,
          final job => PrintJob.fromJson(job as Map<String, dynamic>),
        },
      );

  Future<void> printJobDone(String jobId, {required String by}) => _post('/print/jobs/$jobId/done', {'by': by});

  Future<void> printJobFailed(String jobId, {required String by, required String error}) =>
      _post('/print/jobs/$jobId/failed', {'by': by, 'error': error});

  /// The demo ticket at a printer, to see it print. How many tickets it makes there: a printer that prints one for
  /// each station prints it once for each.
  Future<int> testPrint(String printer) =>
      _post('/print/test', {'printer': printer}, once: true).read((json) => (json['tickets'] as num?)?.toInt() ?? 1);

  /// A page of the print log, newest first (manager token): every paper the hub made, where it went and
  /// how that ended. [printer] keeps the prints made for one printer (its id), [trouble] the ones to look
  /// at (not printed, a try failed, printed at another printer), [type] the ones of one type (one of the
  /// page's [PrintLogPage.types]) and [q] the ones that have these words, in their line of the log or on
  /// their paper; [before] is the page before's [PrintLogPage.next]. Null from a hub older than the log; a
  /// hub older than the types answers with no [PrintLogPage.types] and reads neither [type] nor [q].
  Future<PrintLogPage?> printLog(
    String token, {
    String? printer,
    bool trouble = false,
    String? type,
    String? q,
    String? before,
    int limit = 50,
  }) async {
    try {
      return await _get(
        '/print/log',
        query: {
          'printer': ?printer,
          if (trouble) 'only': 'trouble',
          'type': ?type,
          if (q != null && q.isNotEmpty) 'q': q,
          'before': ?before,
          'limit': '$limit',
        },
        headers: _bearer(token),
        timeout: const Duration(seconds: 6),
      ).read(PrintLogPage.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// One print of the log with its paper as it came out, for the screen to draw (manager token). 404 for a
  /// print the log no longer has.
  Future<PrintPaper> printPaper(String token, String job) => _get(
    '/print/log/paper',
    query: {'job': job},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
  ).read(PrintPaper.fromJson);

  /// Prints a paper of the log again, headed REPRINT, at the printer it was made for or at [printer] (an
  /// id); the hub writes down who asked (manager token). Returns the new print. 404 for a print the log no
  /// longer has; 409 `no_printer` when there is no printer to print it at, with the hub's words for it.
  Future<PrintEntry> reprint(String token, String job, {String? printer}) => _post(
    '/print/log/reprint',
    {'job': job, 'printer': ?printer},
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read((json) => PrintEntry.fromJson(((json['print'] as Map?) ?? const <String, dynamic>{}).cast<String, dynamic>()));

  /// The location's ticket, bill, receipt, pack sheet and bag label profiles and logos; null from a hub
  /// older than customizable paper layouts.
  Future<PrintLayoutsSettings?> printLayouts() async {
    try {
      return await _get('/settings/print_layouts').read(PrintLayoutsSettings.fromJson);
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager saves the customizable paper profiles and monochrome logos for the location.
  Future<PrintLayoutsSettings> savePrintLayouts(
    String token, {
    required List<LayoutProfile> profiles,
    required List<LayoutLogo> logos,
  }) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/print_layouts'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode({
        'profiles': [for (final p in profiles) p.toJson()],
        'logos': [for (final l in logos) l.toJson()],
      }),
    ),
  ).read(PrintLayoutsSettings.fromJson);

  /// Converts an uploaded PNG/JPEG/WebP image into a 1-bit monochrome thermal bitmap on the hub.
  Future<LayoutLogo> encodeLayoutLogo(
    String token, {
    required String name,
    required String imageB64,
    bool dither = true,
    int threshold = 160,
  }) => _post(
    '/print/layouts/logo',
    {'name': name, 'image_b64': imageB64, 'dither': dither, 'threshold': threshold},
    headers: _bearer(token),
    timeout: const Duration(seconds: 12),
  ).read(LayoutLogo.fromJson);

  /// Renders a sample paper or an existing ticket ([orderId]) under a draft [profile] on the hub.
  Future<List<List<PaperStep>>> previewPrintLayout(
    String token, {
    required LayoutProfile profile,
    List<LayoutLogo>? logos,
    String? scenario,
    String? orderId,
    String? station,
  }) =>
      _post(
        '/print/layouts/preview',
        {
          'profile': profile.toJson(),
          if (logos != null) 'logos': [for (final l in logos) l.toJson()],
          'scenario': ?scenario,
          'order_id': ?orderId,
          'station': ?station,
        },
        headers: _bearer(token),
        timeout: const Duration(seconds: 6),
      ).read(
        (json) => [
          for (final page in json['pages'] as List? ?? const [])
            if (page is List)
              [
                for (final step in page)
                  if (step is Map) PaperStep.fromJson(step.cast<String, dynamic>()),
              ],
        ],
      );

  /// Prints a sample (or existing ticket [orderId]) under a draft [profile] before anything is saved.
  Future<String> printLayoutSample(
    String token, {
    required LayoutProfile profile,
    List<LayoutLogo>? logos,
    String? scenario,
    String? orderId,
    String? station,
    String? printer,
  }) => _post(
    '/print/layouts/sample',
    {
      'profile': profile.toJson(),
      if (logos != null) 'logos': [for (final l in logos) l.toJson()],
      'scenario': ?scenario,
      'order_id': ?orderId,
      'station': ?station,
      'printer': ?printer,
    },
    headers: _bearer(token),
    timeout: const Duration(seconds: 6),
    once: true,
  ).read(_printedAt);
}

/// The printer the hub says a print went to, by its name.
String _printedAt(Map<String, dynamic> answer) {
  final at = answer['printed_at'];
  return at is Map ? (at['name'] ?? at['id'] ?? '').toString() : '';
}
