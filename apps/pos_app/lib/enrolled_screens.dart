/// Each screen's own key (docs/screens.md): which iPads and Macs the hub takes calls from. A manager enrolls
/// a screen once, on the screen itself, and the hub hands it a key it sends with every call after that. The
/// list of them is the hub's; this app keeps only its own key and shows the list to a manager.
library;

import 'package:flutter/foundation.dart';

import 'clock.dart';

/// What the hub makes of this screen's key (`GET /screens/me`), and whether it takes unenrolled screens at
/// all. [older] is a hub from before the keys, which answered nothing about them.
@immutable
class ScreenStanding {
  const ScreenStanding({
    required this.enrolled,
    required this.key,
    required this.enrolledOnly,
    this.screenId,
    this.name,
    this.listed = true,
    this.older = false,
    this.encrypted = false,
    this.encryptedOnly = false,
    this.servesTls = false,
  });

  const ScreenStanding.older() : this(enrolled: false, key: 'none', enrolledOnly: false, older: true);

  factory ScreenStanding.fromJson(Map<String, dynamic> json) {
    if (!json.containsKey('enrolled')) return const ScreenStanding.older();
    return ScreenStanding(
      enrolled: json['enrolled'] == true,
      key: json['key'] as String? ?? 'none',
      enrolledOnly: json['enrolled_only'] == true,
      screenId: json['screen_id'] as String?,
      name: json['name'] as String?,
      listed: json['listed'] as bool? ?? true,
      encrypted: json['encrypted'] == true,
      encryptedOnly: json['encrypted_only'] == true,
      servesTls: json['tls'] is Map,
    );
  }

  /// Whether this question reached the hub over https (docs/tls.md).
  final bool encrypted;

  /// The location's second rule: whether a screen's call in plain http is turned away.
  final bool encryptedOnly;

  /// Whether the hub serves https at all: a hub without a secret (a laptop), or older than this, does not.
  final bool servesTls;

  /// Whether the key this screen sent is a live enrolled screen's.
  final bool enrolled;

  /// What was sent, as the hub read it: `ok`, `none`, `unknown` (not this hub's key), `revoked` or `expired`
  /// (run out, at a hub with no list to make it again from).
  final String key;

  /// The location's rule: whether a screen without a key is turned away.
  final bool enrolledOnly;
  final String? screenId;
  final String? name;

  /// Whether the hub asked has this screen on its list: there a key is made again as the screen is used.
  /// False where the list is not (the cloud; a hub restored from before the screen was enrolled), where the
  /// key is good for its days alone. True from a hub older than the keys that say.
  final bool listed;
  final bool older;

  /// The rule in a few words, for the line under this screen's standing.
  String get ruleLine => older
      ? 'This hub is older than screen keys: update it (sudo hubctl update)'
      : enrolledOnly
      ? 'The hub takes calls from enrolled screens only'
      : 'The hub still takes calls from every screen; a manager turns the rule on under Location, Screens';
}

/// A screen's own key as the hub hands it out (`POST /screens/enroll`), for the screen to keep.
@immutable
class ScreenKey {
  const ScreenKey(this.key, {this.screenId = '', this.name, this.by = '', this.atMs});

  factory ScreenKey.fromJson(Map<String, dynamic> json) => ScreenKey(
    json['token'] as String,
    screenId: json['screen_id'] as String? ?? '',
    name: json['name'] as String?,
    by: json['enrolled_by'] as String? ?? '',
    atMs: (json['enrolled_ms'] as num?)?.toInt(),
  );

  final String key;
  final String screenId;
  final String? name;

  /// Who enrolled it, and when.
  final String by;
  final int? atMs;
}

/// One line of the hub's list: a screen that was enrolled, live or revoked.
@immutable
class EnrolledScreen {
  const EnrolledScreen({
    required this.screenId,
    required this.name,
    this.enrolledBy = '',
    this.enrolledMs = 0,
    this.revokedMs,
    this.revokedBy = '',
    this.seenMs,
    this.thisScreen = false,
  });

  factory EnrolledScreen.fromJson(Map<String, dynamic> json) => EnrolledScreen(
    screenId: json['screen_id'] as String,
    name: json['name'] as String? ?? '',
    enrolledBy: json['enrolled_by'] as String? ?? '',
    enrolledMs: (json['enrolled_ms'] as num?)?.toInt() ?? 0,
    revokedMs: (json['revoked_ms'] as num?)?.toInt(),
    revokedBy: json['revoked_by'] as String? ?? '',
    seenMs: (json['seen_ms'] as num?)?.toInt(),
    thisScreen: json['this'] == true,
  );

  final String screenId;
  final String name;
  final String enrolledBy;
  final int enrolledMs;
  final int? revokedMs;
  final String revokedBy;
  final int? seenMs;

  /// Whether this line is the screen the list is read on.
  final bool thisScreen;

  bool get live => revokedMs == null;

  /// The line under the name: who enrolled it and when, when it was last heard from, and for a revoked one
  /// who took its key back.
  String line(DateTime now) {
    String day(int ms) => onDayGone(DateTime.fromMillisecondsSinceEpoch(ms), now);
    final by = enrolledBy.isEmpty ? '' : ' by $enrolledBy';
    final enrolled = 'Enrolled$by ${day(enrolledMs)}';
    if (!live) {
      final who = revokedBy.isEmpty ? '' : ' by $revokedBy';
      return 'Key taken back$who ${day(revokedMs!)} · $enrolled';
    }
    final heard = seenMs == null
        ? 'not heard from yet'
        : 'heard ${agoWords(DateTime.fromMillisecondsSinceEpoch(seenMs!), now)}';
    return '$enrolled · $heard${thisScreen ? ' · this screen' : ''}';
  }
}

/// The hub's list as a manager reads it (`GET /screens`): every screen enrolled, the names the hub hears
/// from without a key, the rule, and whether the hub keeps its keys past a restart.
@immutable
class EnrolledScreens {
  const EnrolledScreens({
    required this.screens,
    this.unenrolled = const [],
    this.enrolledOnly = false,
    this.kept = true,
    this.encryptedOnly = false,
    this.servesTls = false,
  });

  factory EnrolledScreens.fromJson(Map<String, dynamic> json) => EnrolledScreens(
    screens: [for (final row in (json['screens'] as List).cast<Map<String, dynamic>>()) EnrolledScreen.fromJson(row)],
    unenrolled: [
      for (final seen in (json['unenrolled'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (seen['device'] case final String name when name.isNotEmpty) name,
    ],
    enrolledOnly: json['enrolled_only'] == true,
    kept: json['kept'] != false,
    encryptedOnly: json['encrypted_only'] == true,
    servesTls: json['tls'] == true,
  );

  /// The rule on plain http (docs/tls.md): whether a screen's call in plain http is turned away.
  final bool encryptedOnly;

  /// Whether the hub serves https at all (it has a secret to make its certificate from).
  final bool servesTls;

  final List<EnrolledScreen> screens;

  /// Device names the hub hears from that match no live enrolled screen.
  final List<String> unenrolled;
  final bool enrolledOnly;

  /// False on a hub without a secret (a laptop): its keys do not outlast a restart.
  final bool kept;

  List<EnrolledScreen> get live => [
    for (final s in screens)
      if (s.live) s,
  ];
  List<EnrolledScreen> get revoked => [
    for (final s in screens)
      if (!s.live) s,
  ];

  /// Whether the screen the list is read on is enrolled itself.
  bool get thisEnrolled => live.any((s) => s.thisScreen);

  /// One line for the row that opens the list.
  String get summary {
    final n = live.length;
    final screens = n == 1 ? '1 screen enrolled' : '$n screens enrolled';
    final waiting = unenrolled.isEmpty ? '' : ', ${unenrolled.length} heard from without a key';
    final rule = enrolledOnly ? 'enrolled screens only' : 'every screen still let in';
    return '$screens$waiting · $rule';
  }
}
