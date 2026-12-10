part of '../api.dart';

/// How long a call that carries a PIN waits for its hub: the hub tries the PIN against each person on the staff
/// in turn, and each try is slow on purpose (`PIN_HASH_ITERATIONS`), so a wrong PIN, or a hub with a long
/// list on a small computer, takes longer than the 2 seconds a read waits ([PosTransport.timeout]).
const _pinTimeout = Duration(seconds: 6);

/// What a PIN pad says when the hub locked it (423 `locked`): for how long, as the hub says it (`seconds`).
/// A device's own lock is a minute; the lock on everything from one address, or on every pad at once,
/// doubles each time, up to a quarter of an hour (docs/staff.md, "Wrong PINs").
String tooManyTries(ApiException err) {
  final seconds = err.detail?['seconds'];
  final minutes = seconds is num ? (seconds / 60).ceil() : 1;
  return minutes <= 1 ? 'Too many tries. Wait a minute.' : 'Too many tries. Wait $minutes minutes.';
}

/// What the hub said of a PIN from the guide, typed on a hub that takes none of those (401 `demo_pin`,
/// docs/staff.md, "The demo PINs"): its own words on what to do. Null for any other answer, and for a hub
/// that gave no words.
String? guidePinWords(ApiException err) {
  final words = err.detail?['message'];
  return err.status == 401 && err.word == Refusal.demoPin && words is String && words.isNotEmpty ? words : null;
}

/// What the hub said when it turned a sign-in away for want of this screen's own key (401 `not_enrolled`;
/// `screen_revoked` for a key a manager took back; `screen_expired` for one that ran out at a hub with no
/// list to make it again from; docs/screens.md): its words on what to do, or the app's when it gave none.
/// Null for any other answer.
String? enrollmentWords(ApiException err) {
  if (err.status != 401) return null;
  final error = err.word;
  if (!const {Refusal.notEnrolled, Refusal.screenRevoked, Refusal.screenExpired}.contains(error)) return null;
  final words = err.detail?['message'];
  if (words is String && words.isNotEmpty) return words;
  return switch (error) {
    Refusal.screenRevoked => "This screen's key was taken back. A manager enrolls it again: Settings, This screen.",
    Refusal.screenExpired => "This screen's key ran out. A manager enrolls it again: Settings, This screen.",
    _ => 'This hub takes calls from enrolled screens only. A manager enrolls this one: Settings, This screen.',
  };
}

/// The staff: signing in, the pictures of major events, the back office's session, the time clock, the
/// notes for the shift and the manager's log, the staff list, and the faces and tags people sign in by.
mixin _StaffApi on PosTransport {
  /// The staff by name and role: who a table can be given to and who may give one. The last answer read
  /// when nothing answers, so a host can still seat a party for a server (ADR 6).
  Future<Roster> staff() => _repeated('/staff', Roster.fromJson, remember: 'staff');

  /// The staff as last read ([staff]).
  Roster? get staffHeld => _held('/staff');

  /// Who this PIN belongs to; 401 for a wrong PIN, 423 while the device is locked out.
  Future<Map<String, dynamic>> signIn({required String device, String? pin, String? tagUid}) =>
      _post('/signin', {'device': device, 'pin': ?pin, 'tag_uid': ?tagUid}, timeout: _pinTimeout);

  /// Stores an event photo; sending the same photo twice is harmless.
  Future<Map<String, dynamic>> putPhoto(Map<String, dynamic> photo) => _post('/events/photos', photo);

  /// A manager's PIN for a discount or a charge on one order (`adjust`), or for the void of a dish the
  /// kitchen already has (`void`): the answer's `approval` goes on the operation. 401 is a wrong PIN, 403 not
  /// a manager, 423 locked after too many tries.
  Future<Map<String, dynamic>> approve({
    required String device,
    required String pin,
    required String orderId,
    String purpose = 'adjust',
  }) => _post('/approvals', {
    'device': device,
    'pin': pin,
    'order_id': orderId,
    'purpose': purpose,
  }, timeout: _pinTimeout);

  /// The picture taken with a step (a JPEG), as long as the hub keeps it; null once it is gone, or while no
  /// hub answers. Read with the session the history itself was read with ([token]).
  Future<Uint8List?> eventPhoto(String token, String photoId) async {
    try {
      final response = await _send(
        (base) => _client.get(Uri.parse('$base/events/photos/$photoId'), headers: _bearer(token)),
      );
      return response.statusCode == 200 && response.bodyBytes.isNotEmpty ? response.bodyBytes : null;
    } on ApiException {
      return null;
    }
  }

  /// A token for the back office; 403 when the PIN's owner may not open it. With [power], when they may not
  /// do that one thing (docs/roles.md): a manager and an owner always may, and so may a role the location
  /// handed the power to. The answer says which `powers` its owner holds (a hub older than the table says
  /// nothing: there only a manager gets a token).
  Future<Map<String, dynamic>> adminSession({required String device, required String pin, String? power}) =>
      _post('/admin/session', {'device': device, 'pin': pin, 'power': ?power}, timeout: _pinTimeout);

  // The time clock (docs/time-clock.md). --------------------------------------------------------------------

  /// Whether the location uses the time clock and how it counts the hours. The last answer read when
  /// nothing answers, so the pad keeps its Time clock button. Null from a hub older than the clock.
  Future<ClockSetting?> clockSetting() async {
    try {
      return await _repeated('/settings/time_clock', ClockSetting.fromJson, remember: 'time_clock');
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// A manager (token from [adminSession]) turns the clock on or off, or changes how it counts.
  Future<ClockSetting> saveClockSetting(String token, ClockSetting setting) async => ClockSetting.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/time_clock'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// A person at the clock, known by their own [pin] exactly as at sign-in. [action] is `state` (only look),
  /// `in`, `out`, `break_start` or `break_end`; the hub stamps the time. [punchId] names the punch, so one
  /// sent again after no answer counts once. 401 for a wrong PIN, 423 after too many, 409 when the punch
  /// does not fit where they stand (`already_in`, `not_in`, `on_break`, `not_on_break`) or the clock is `off`.
  Future<ClockStand> clockPunch({
    required String device,
    required String pin,
    String action = 'state',
    String? punchId,
  }) async => ClockStand.fromJson(
    await _post('/timeclock/punch', {
      'device': device,
      'pin': pin,
      'action': action,
      'punch_id': ?punchId,
    }, timeout: _pinTimeout),
  );

  /// The hours of the shifts that began from [sinceMs] up to [untilMs] (manager token): who is on the clock
  /// now, what each person worked, and each shift with its log.
  Future<ClockReport> clockReport(String token, {required int sinceMs, required int untilMs}) async =>
      ClockReport.fromJson(
        await _get('/timeclock/report', query: {'since': '$sinceMs', 'until': '$untilMs'}, headers: _bearer(token)),
      );

  /// A manager writes a shift in for somebody who never clocked in. With no [outMs] they are on the clock
  /// from [inMs]. The hub wants the [reason] and keeps it in the log.
  Future<ClockShift> addShift(
    String token, {
    required String staffId,
    required int inMs,
    int? outMs,
    List<ClockBreak> breaks = const [],
    required String reason,
    String? device,
  }) async => ClockShift.fromJson(
    await _post('/timeclock/shifts', {
      'staff_id': staffId,
      'in_ms': inMs,
      'out_ms': outMs,
      'breaks': [for (final b in breaks) b.toJson()],
      'reason': reason,
      'device': device ?? '',
    }, headers: _bearer(token)),
  );

  /// A manager's correction: the whole of the shift's times as they should be, and why. The log keeps what
  /// they were.
  Future<ClockShift> editShift(
    String token,
    String shiftId, {
    required int inMs,
    int? outMs,
    List<ClockBreak> breaks = const [],
    required String reason,
    String? device,
  }) async => ClockShift.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/timeclock/shifts/$shiftId'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({
          'in_ms': inMs,
          'out_ms': outMs,
          'breaks': [for (final b in breaks) b.toJson()],
          'reason': reason,
          'device': device ?? '',
        }),
      ),
    ),
  );

  /// A manager takes a shift off (a punch made by mistake): it stays in the report, marked, and counts for
  /// nothing.
  Future<ClockShift> removeShift(String token, String shiftId, {required String reason, String? device}) async =>
      ClockShift.fromJson(
        await _withFailover(
          (base) => _client.delete(
            Uri.parse('$base/timeclock/shifts/$shiftId')
                .replace(queryParameters: {'reason': reason, 'device': device ?? ''}),
            headers: _bearer(token),
          ),
        ),
      );

  // Notes for the shift and the manager's log (docs/shift-notes.md). -----------------------------------------

  /// The notes that are up, the newest first, each with whether [staffId] has seen it. Null from a hub
  /// older than the notes.
  Future<MyNotes?> shiftNotes(String staffId) async {
    try {
      return MyNotes.fromJson(await _get('/notes', query: {'staff_id': staffId}));
    } on ApiException catch (err) {
      if (err.status == 404) return null;
      rethrow;
    }
  }

  /// [staffId] has seen these notes: the hub does not show them to that person again. Answers their notes
  /// as they stand now.
  Future<MyNotes> notesSeen(String staffId, Iterable<String> noteIds) async => MyNotes.fromJson(
    await _post('/notes/seen', {
      'staff_id': staffId,
      'note_ids': [...noteIds],
    }),
  );

  /// A manager's list of the notes (token from [adminSession]): the ones that are up, each with who has
  /// seen it and who has not yet, and the ones that came down lately.
  Future<NotesBoard> notesBoard(String token) async =>
      NotesBoard.fromJson(await _get('/notes/board', headers: _bearer(token)));

  /// A manager puts a note up. [lasts] is `tonight` (it comes down when the night is over) or `stays`.
  /// 409 `too_many` when as many are up as the hub allows. [id] is what the screen calls the note
  /// (`MadeOnce`): sent twice, it is put up once.
  Future<ShiftNote> writeNote(String token, {required String text, required String lasts, String? id}) async =>
      ShiftNote.fromJson(await _post('/notes', {'text': text, 'lasts': lasts, 'id': ?id}, headers: _bearer(token)));

  /// A manager changes a note that is up. New words show it to everybody again. 409 `ended` for one that
  /// has come down meanwhile.
  Future<ShiftNote> changeNote(String token, String noteId, {required String text, required String lasts}) async =>
      ShiftNote.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/notes/$noteId'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'text': text, 'lasts': lasts}),
          ),
        ),
      );

  /// A manager takes a note down. The hub keeps it; nobody is shown it any more.
  Future<void> takeNoteDown(String token, String noteId) =>
      _withFailover((base) => _client.delete(Uri.parse('$base/notes/$noteId'), headers: _bearer(token)));

  /// The manager's log, the newest entry first (manager token): of one [subject] or of all, holding every
  /// word of [find], from before the entry named [before] (the last one of the page read before).
  Future<Logbook> logbook(String token, {String? subject, String find = '', String? before}) async => Logbook.fromJson(
    await _get(
      '/logbook',
      query: {'subject': ?subject, if (find.trim().isNotEmpty) 'q': find.trim(), 'before': ?before},
      headers: _bearer(token),
    ),
  );

  /// A manager writes an entry in the log, under one of the hub's subjects. [id] is what the screen calls the
  /// entry (`MadeOnce`): sent twice, it is written once.
  Future<LogEntry> writeLogEntry(
    String token, {
    required String subject,
    required String text,
    String? device,
    String? id,
  }) async => LogEntry.fromJson(
    await _post('/logbook', {
      'subject': subject,
      'text': text,
      'device': device ?? '',
      'id': ?id,
    }, headers: _bearer(token)),
  );

  /// A manager strikes an entry out. It stays in the log, readable, with who struck it and when.
  Future<LogEntry> strikeLogEntry(String token, String entryId) async =>
      LogEntry.fromJson(await _post('/logbook/$entryId/strike', const <String, dynamic>{}, headers: _bearer(token)));

  // The staff list (docs/staff.md). ---------------------------------------------------------------------------

  /// Everybody on the staff, as a manager (token from [adminSession]) may see them: name, role, where each
  /// PIN is from, and what this manager may do to each. Never a PIN. Null from a hub older than the staff
  /// kept in the app.
  Future<StaffList?> staffList(String token) async {
    try {
      return StaffList.fromJson(await _get('/hub/staff', headers: _bearer(token)));
    } on ApiException catch (err) {
      if (err.status == 404 || err.status == 405) return null;
      rethrow;
    }
  }

  /// Somebody new on the staff, who signs in with [pin] at once. Answers with the list after it
  /// ([StaffList.added] is the new person's id); an [ApiException] with the hub's words for a name, a role
  /// or a PIN it does not take.
  Future<StaffList> addStaff(String token, {required String name, required String role, required String pin}) async =>
      StaffList.fromJson(
        await _withFailover(
          (base) => _client.post(
            Uri.parse('$base/hub/staff'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'name': name, 'role': role, 'pin': pin}),
          ),
          timeout: const Duration(seconds: 15),
        ),
      );

  /// A person's name, role or PIN changed; what is left out stays as it is. In force at once.
  Future<StaffList> changeStaff(String token, String staffId, {String? name, String? role, String? pin}) async =>
      StaffList.fromJson(
        await _withFailover(
          (base) => _client.put(
            Uri.parse('$base/hub/staff/${Uri.encodeComponent(staffId)}'),
            headers: {'content-type': 'application/json', ..._bearer(token)},
            body: jsonEncode({'name': ?name, 'role': ?role, 'pin': ?pin}),
          ),
          timeout: const Duration(seconds: 15),
        ),
      );

  /// Somebody is taken off the staff: they sign in no more, and the hub forgets their tag and their face.
  Future<StaffList> removeStaff(String token, String staffId) async => StaffList.fromJson(
    await _withFailover(
      (base) => _client.delete(Uri.parse('$base/hub/staff/${Uri.encodeComponent(staffId)}'), headers: _bearer(token)),
      timeout: const Duration(seconds: 15),
    ),
  );

  // Face sign-in: frames off the camera go to the hub, which knows the faces. ---------------------------

  /// Whether this location signs staff in by face, whether the hub has its models and how many are enrolled.
  Future<FaceStatus> faceStatus() async => FaceStatus.fromJson(await _get('/faces/status'));

  /// One frame off this screen's camera: whether a face is in it and, once the hub is sure of the person, who
  /// it is, in the shape a PIN sign-in answers. With [current] (who is signed in here) the hub says `same`
  /// while that person is the one at the screen and names only someone else.
  Future<FaceFrame> faceFrame({required String device, required Uint8List jpeg, String? current}) async =>
      FaceFrame.fromJson(
        await _post('/signin/face', {'device': device, 'jpeg_b64': base64Encode(jpeg), 'current': ?current}),
      );

  /// The location's hands-free switching (faces and tags alike).
  Future<HandsFree> handsFree() async => HandsFree.fromJson(await _get('/settings/presence'));

  /// A manager (token from [adminSession]) sets the hands-free switching for every terminal.
  Future<HandsFree> saveHandsFree(String token, HandsFree setting) async => HandsFree.fromJson(
    await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/settings/presence'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode(setting.toJson()),
      ),
    ),
  );

  /// Makes a tag, as the reader typed it, a staff member's (manager token): the last characters of its id as
  /// the hub keeps it. 409 when it is someone else's, with their name in `detail.name`.
  Future<String> setTag(String token, String staffId, {required String tagUid, String? device}) async {
    final json = await _withFailover(
      (base) => _client.put(
        Uri.parse('$base/admin/staff/$staffId/tag'),
        headers: {'content-type': 'application/json', ..._bearer(token)},
        body: jsonEncode({'tag_uid': tagUid, 'device': ?device}),
      ),
    );
    return (json['tag'] as Map<String, dynamic>?)?['ends'] as String? ?? '';
  }

  /// Forgets a staff member's tag (manager token).
  Future<int> forgetTag(String token, String staffId) async =>
      ((await _withFailover(
                (base) => _client.delete(Uri.parse('$base/admin/staff/$staffId/tag'), headers: _bearer(token)),
              ))['removed']
              as num?)
          ?.toInt() ??
      0;

  /// Whether the location signs staff in by face (the manager's switch).
  Future<bool> faceSetting() async => (await _get('/settings/faces'))['enabled'] as bool? ?? false;

  /// A manager (token from [adminSession]) switches face sign-in on or off for every terminal.
  Future<bool> saveFaceSetting(String token, {required bool enabled}) async =>
      (await _withFailover(
            (base) => _client.put(
              Uri.parse('$base/settings/faces'),
              headers: {'content-type': 'application/json', ..._bearer(token)},
              body: jsonEncode({'enabled': enabled}),
            ),
          ))['enabled']
          as bool? ??
      false;

  /// The staff by name, each with their face enrollment (manager token).
  Future<List<StaffEntry>> adminStaff(String token) async => [
    for (final entry in (await _get('/admin/staff', headers: _bearer(token)))['staff'] as List? ?? const [])
      StaffEntry.fromJson(entry as Map<String, dynamic>),
  ];

  /// One view of a staff member for their enrollment (manager token); [replace] on the first view of a fresh
  /// enrollment drops the views kept before.
  Future<EnrollStep> enrollFace(
    String token,
    String staffId, {
    required String device,
    required Uint8List jpeg,
    bool replace = false,
  }) async => EnrollStep.fromJson(
    await _post(
      '/admin/staff/$staffId/face/samples',
      {'device': device, 'jpeg_b64': base64Encode(jpeg), 'replace': replace},
      headers: _bearer(token),
      timeout: const Duration(seconds: 10),
    ),
  );

  /// Forgets a staff member's face (manager token); they sign in by PIN until enrolled again.
  Future<int> forgetFace(String token, String staffId) async =>
      ((await _withFailover(
                (base) => _client.delete(Uri.parse('$base/admin/staff/$staffId/face'), headers: _bearer(token)),
              ))['removed']
              as num?)
          ?.toInt() ??
      0;

  /// Saves what a staff member set for themselves (text size, contrast, language), for every device.
  Future<Map<String, dynamic>> putPreferences(String staffId, Map<String, dynamic> prefs) =>
      _put('/staff/$staffId/preferences', prefs);
}
