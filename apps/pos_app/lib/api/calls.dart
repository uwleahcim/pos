part of '../api.dart';

/// The phones: the desk phones, the calls and the PBX's status, the push relay, and an order's recorded
/// calls.
mixin _CallsApi on PosTransport {
  /// Which screen each desk phone is linked to, as the hub keeps it.
  Future<DeskPhoneLinks> deskPhones() => _get('/settings/desk_phones').read(DeskPhoneLinks.fromJson);

  /// A manager (token from [adminSession]) links the desk phones to screens for the whole location.
  Future<DeskPhoneLinks> saveDeskPhones(String token, DeskPhoneLinks links) => _withFailover(
    (base) => _client.put(
      Uri.parse('$base/settings/desk_phones'),
      headers: {'content-type': 'application/json', ..._bearer(token)},
      body: jsonEncode(links.toJson()),
    ),
  ).read(DeskPhoneLinks.fromJson);

  /// The calls answered in the last two minutes on the desk phones linked to [device], each with when it was
  /// picked up on [clock], whether any phone is linked to the device at all, and the hub's cursor. With
  /// [hold], the hub keeps the request until a call newer than [after] (the last cursor) is there, or that
  /// long: a pick-up comes back the moment it happens.
  Future<AnsweredCalls> answeredCalls({
    required String device,
    int after = 0,
    Duration hold = Duration.zero,
    DateTime Function() clock = DateTime.now,
  }) async {
    final answer = await _get(
      '/phones/answered',
      query: {'device': device, 'after': '$after', if (hold > Duration.zero) 'wait': '${hold.inSeconds}'},
      timeout: hold > Duration.zero ? hold + const Duration(seconds: 5) : null,
    );
    final now = clock();
    return answer.read(
      (json) => AnsweredCalls(
        linked: json['linked'] as bool? ?? false,
        calls: [
          for (final call in json['calls'] as List? ?? const [])
            DeskPhoneCall.fromJson(call as Map<String, dynamic>, now: now),
        ],
        cursor: (json['cursor'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  /// How the hub stands with the PBX: whether a PBX is configured and reached, and what it has seen.
  Future<PbxLink> pbxStatus() => _get('/phones/status').read(PbxLink.fromJson);

  /// Where a call stands on the hub, by the id a push carried: ringing, answered (and where), ended, unknown.
  Future<CallOnHub> callState(String callId) => _get('/phones/calls/$callId').read(CallOnHub.fromJson);

  /// Registers one of this screen's push tokens with the hub: `voip` (iOS, for calls, with the extension the
  /// phone registers as) or `alert` (for a desk-phone pick-up). Whether the hub has a key to push with, where it
  /// says so.
  Future<bool?> registerPush({
    required String device,
    required String platform,
    required String kind,
    required String token,
    String extension = '',
  }) => _put('/push/devices', {
    'device': device,
    'platform': platform,
    'kind': kind,
    'token': token,
    'extension': extension,
  }).read((json) => json['configured'] as bool?);

  /// No more pushes to this token (the phone was switched off here).
  Future<void> unregisterPush(String token) => _delete('/push/devices/$token');

  /// The screens that registered with the hub for notifications, by name: the ones [testPush] can be asked for.
  Future<List<String>> pushScreens() => _get('/push/status').read(
    (json) => {
      for (final row in json['list'] as List? ?? const [])
        if (row is Map && row['kind'] == 'alert' && row['device'] is String) row['device'] as String,
    }.toList()..sort(),
  );

  /// A notification to this screen by hand, to see that the hub reaches it: how many went out, and where none did,
  /// the reason Apple gave for the first ('' for none given).
  Future<({int sent, String why})> testPush(String device) => _post('/push/test', {'device': device}).read((json) {
    final results = json['results'] as List? ?? const [];
    return (
      sent: (json['sent'] as num?)?.toInt() ?? 0,
      why: results.isNotEmpty && results.first is Map ? '${(results.first as Map)['reason'] ?? ''}' : '',
    );
  });

  /// The PBX's extensions as the hub sees them, lowest first, each with whether a phone is on it; empty while
  /// the hub is not watching a PBX. A manager picks a desk phone from them.
  Future<List<PbxExtension>> extensions() => _get('/phones/extensions').read(
    (json) => [
      for (final ext in json['extensions'] as List? ?? const [])
        if (PbxExtension.fromJson(ext as Map<String, dynamic>) case final found when found.extension.isNotEmpty) found,
    ],
  );

  // An order's recorded calls (docs/call-recordings.md). -----------------------------------------------------

  /// Whether the hub reads a phone server's recordings, as it last said with an order's calls; false until
  /// it has said. An order's screen keeps a place for its calls from its first frame by it, so that the
  /// first recording moves nothing when it comes (docs/nothing-shifts.md).
  bool get recordsCalls => _recordsCalls ?? _keptOffer('calls') == true;
  set recordsCalls(bool does) => _recordsCalls = does;
  bool? _recordsCalls;

  /// The recorded calls that go with an order, oldest first. None from a hub older than call recordings.
  /// Null where the hub has not heard of the order yet (it was only just rung in): whoever asks may ask again.
  Future<OrderCalls?> orderCalls(String orderId) async {
    try {
      final calls = await _get('/orders/$orderId/calls').read(OrderCalls.fromJson);
      recordsCalls = calls.linked;
      await _keepOffer('calls', calls.linked);
      return calls;
    } on ApiException catch (err) {
      if (err.status != 404) rethrow;
      return err.word == Refusal.unknownId ? null : OrderCalls.none;
    }
  }

  /// One of the order's calls as an MP3, with the session of somebody who may listen ([token]). 401 for a
  /// session whose hour is over, 403 for one that may not listen, 404 `gone` for a recording the phone
  /// server no longer has, 424 while the phone server does not answer the hub.
  Future<Uint8List> callAudio(String token, String orderId, String callId) async {
    final response = await _send(
      (base) => _client.get(Uri.parse('$base/orders/$orderId/calls/$callId/audio'), headers: _bearer(token)),
      timeout: const Duration(seconds: 60), // a long call is fetched from the phone server first
      reading: true,
    );
    if (response.statusCode >= 400) throw _refused(response);
    return response.bodyBytes;
  }
}
