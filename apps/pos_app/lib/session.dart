import 'package:flutter/foundation.dart';

import 'api.dart';
import 'why_not.dart';

/// Who is signed in on this terminal. The backend decides; the app only remembers the answer.
class Session extends ChangeNotifier {
  Session(this.api) {
    api.onSignedOut = _signedOut;
  }

  final PosApi api;
  Staff? staff;

  /// What the signed-in person set for themselves: text size, contrast, language, and whether the floor map
  /// picks out their own tables. The backend keeps it, so it comes with the sign-in and follows them to the
  /// next device.
  DisplayPrefs prefs = const DisplayPrefs();

  bool get signedIn => staff != null;

  /// Who was signed in when the screen locked itself for standing idle ([lock]); null while it is not
  /// locked. While it is, nobody is signed in, and what that person had open waits under the sign-in pad.
  Staff? lockedFrom;

  bool get locked => lockedFrom != null;

  /// The screen stood idle too long: nobody is signed in until somebody signs in again, by PIN, face or
  /// tag, as on the sign-in screen. Unlike a sign-out it closes nothing: the same person finds the screen
  /// as they left it, and another carries on with the order that was open (docs/idle-lock.md).
  void lock() {
    final was = staff;
    if (was == null) return;
    lockedFrom = was;
    staff = null;
    api.signedInToken = null;
    api.hubMachine.value = null; // a manager's to see, not the next person's
    notifyListeners();
  }

  /// The hub no longer takes the sign-in a call went out with ([PosApi.onSignedOut]): its token ran out
  /// after a long shift, the hub restarted with another key, the person was taken off the staff, or they
  /// signed in while the hub was older than the token and have none (`token` and [PosApi.signedInToken]
  /// are both null then). The screen locks, as when it stood idle, and whoever signs in next carries on,
  /// with a token. Not for an answer about an earlier sign-in that arrives after somebody else signed in,
  /// and with nobody signed in there is nothing to lock ([lock] does nothing).
  void _signedOut(String? token) {
    if (token == api.signedInToken) lock();
  }

  /// What the hub said the last time a PIN was typed, if that was a PIN from the guide on a hub that takes
  /// none of those ([guidePinWords]): the sign-in screen shows it whole, since it says what to do. Null
  /// after any other answer.
  String? guidePin;

  /// What the hub said when it turned the sign-in away for want of this screen's own key (401 `not_enrolled`
  /// or `screen_revoked`, docs/screens.md): the sign-in screen shows it whole, since the PIN pad's line has
  /// no room to say what to do. Null after any other answer.
  String? enrollWords;

  /// Returns null on success, or the message to show on the PIN pad.
  Future<String?> signInWithPin(String device, String pin) async {
    guidePin = null;
    enrollWords = null;
    try {
      applySignIn(await api.signIn(device: device, pin: pin));
      return null;
    } on ApiException catch (err) {
      guidePin = guidePinWords(err);
      if (guidePin != null) return 'That PIN is from the guide';
      enrollWords = enrollmentWords(err);
      if (enrollWords != null) return 'Screen not enrolled';
      if (err.status == 401) return 'Wrong PIN';
      if (err.status == 423) return tooManyTries(err);
      return whyNot(err);
    }
  }

  /// The sign-in as the backend answered it, by PIN, by face or by tag: who, and their own display settings.
  void applySignIn(SignedIn signedIn) {
    staff = signedIn.staff;
    api.signedInToken = signedIn.token;
    api.hubMachine.value = null;
    prefs = signedIn.prefs;
    lockedFrom = null;
    notifyListeners();
  }

  /// Applies the new settings on this screen at once and sends them to the backend for every other
  /// device. Returns null when saved, or why the backend did not keep them (they stay applied here).
  Future<String?> savePrefs(DisplayPrefs next) async {
    prefs = next;
    notifyListeners();
    final id = staff?.staffId;
    if (id == null) return null;
    try {
      await api.putPreferences(id, next.toJson());
      return null;
    } on ApiException catch (err) {
      return whyNot(err);
    }
  }

  void signOut() {
    staff = null;
    api.signedInToken = null;
    api.hubMachine.value = null;
    lockedFrom = null;
    prefs = const DisplayPrefs();
    notifyListeners();
  }
}

/// A sign-in as the hub answers it: to a PIN, a tag, a face, or a PIN at the time clock.
@immutable
class SignedIn {
  const SignedIn(this.staff, {this.prefs = const DisplayPrefs(), this.token});

  factory SignedIn.fromJson(Map<String, dynamic> json) => SignedIn(
    Staff.fromJson(json),
    prefs: DisplayPrefs.fromJson(json['preferences'] as Map<String, dynamic>?),
    token: json['token'] as String?,
  );

  final Staff staff;

  /// What they set for themselves.
  final DisplayPrefs prefs;

  /// What every call says who is acting by, from then on ([PosTransport.signedInToken]). Null from a hub older than
  /// the token.
  final String? token;
}

class Staff {
  const Staff({required this.staffId, required this.name, required this.role, required this.method});

  factory Staff.fromJson(Map<String, dynamic> json) => Staff(
    staffId: json['staff_id'] as String,
    name: json['name'] as String? ?? '',
    role: json['role'] as String? ?? '',
    method: json['method'] as String? ?? 'pin',
  );

  final String staffId;
  final String name;
  final String role;
  final String method;
}

/// A staff member's own display settings, as the backend stores them.
@immutable
class DisplayPrefs {
  const DisplayPrefs({this.textScale = 1.0, this.highContrast = false, this.locale = 'en', this.myTables = false});

  factory DisplayPrefs.fromJson(Map<String, dynamic>? json) => DisplayPrefs(
    textScale: (json?['text_scale'] as num?)?.toDouble() ?? 1.0,
    highContrast: json?['high_contrast'] as bool? ?? false,
    locale: json?['locale'] as String? ?? 'en',
    myTables: json?['my_tables'] as bool? ?? false,
  );

  /// The text sizes offered, as a factor on every font size with its name: the backend accepts 0.8 to 1.6.
  static const textScales = [(0.9, 'Small'), (1.0, 'Normal'), (1.15, 'Large'), (1.3, 'Larger')];

  final double textScale;
  final bool highContrast;
  final String locale;

  /// "Mine" on the floor map: this person's own tables stand out and the other servers' fade.
  final bool myTables;

  DisplayPrefs copyWith({double? textScale, bool? highContrast, String? locale, bool? myTables}) => DisplayPrefs(
    textScale: textScale ?? this.textScale,
    highContrast: highContrast ?? this.highContrast,
    locale: locale ?? this.locale,
    myTables: myTables ?? this.myTables,
  );

  Map<String, dynamic> toJson() => {
    'text_scale': textScale,
    'high_contrast': highContrast,
    'locale': locale,
    'my_tables': myTables,
  };

  @override
  bool operator ==(Object other) =>
      other is DisplayPrefs &&
      other.textScale == textScale &&
      other.highContrast == highContrast &&
      other.locale == locale &&
      other.myTables == myTables;

  @override
  int get hashCode => Object.hash(textScale, highContrast, locale, myTables);
}
