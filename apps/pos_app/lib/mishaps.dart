import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// One thing that went wrong that nobody wrote for: [what] it said, [where] it happened in plain words, when
/// it happened last ([at]) and how many [times] since the app started. [trace] is where in the program, from
/// the first time, for whoever looks after the system.
class Mishap {
  const Mishap({required this.at, required this.where, required this.what, this.trace, this.times = 1});

  final DateTime at;
  final String where;
  final String what;
  final String? trace;
  final int times;
}

/// The net under the app: what went wrong that no code caught, kept for Settings › What went wrong.
///
/// Before the audit of 2026-12-24 such an error went to the device's log and nowhere else, and a part of a
/// screen that threw while it was drawn stood as a bare grey box with no words. [install] keeps the last
/// [most] of them here and has such a part say [brokenPartWords]. Nothing here ever throws: a record of
/// trouble must not be more trouble.
class Mishaps extends ChangeNotifier {
  Mishaps({DateTime Function()? now}) : _now = now ?? DateTime.now {
    _since = _now(); // now, not when it is first asked for
  }

  /// The one the app keeps ([install]ed in `main`).
  static final shared = Mishaps();

  /// How many are kept: the newest, each kind once.
  static const most = 20;

  /// How long the words of one may be.
  static const longest = 600;

  final DateTime Function() _now;
  final List<Mishap> _kept = [];
  late DateTime _since;
  bool _telling = false;

  /// From when [kept] counts: the app's start, or the last [clear].
  DateTime get since => _since;

  /// Newest first.
  List<Mishap> get kept => List.unmodifiable(_kept);

  /// Keeps [error]. The same words from the same [where] again are one line that counts, so a part that
  /// fails at every frame fills nothing. Listeners are told after the frame this was called in, never
  /// inside it: this is called while a screen is being built, where nothing may ask for a redraw.
  void record(Object error, StackTrace? stack, {required String where}) {
    try {
      final what = _words(error);
      final again = _kept.indexWhere((mishap) => mishap.what == what && mishap.where == where);
      final before = again < 0 ? null : _kept.removeAt(again);
      _kept.insert(
        0,
        Mishap(
          at: _now(),
          where: where,
          what: what,
          trace: before == null ? _trace(stack) : before.trace,
          times: (before?.times ?? 0) + 1,
        ),
      );
      if (_kept.length > most) _kept.removeLast();
      _tell();
    } on Object {
      // not kept, then
    }
  }

  /// Forgets everything and counts from now: Start over.
  void clear() {
    _kept.clear();
    _since = _now();
    _tell();
  }

  void _tell() {
    if (_telling) return;
    _telling = true;
    scheduleMicrotask(() {
      _telling = false;
      notifyListeners();
    });
  }

  static String _words(Object error) {
    String words;
    try {
      words = '$error'.trim().replaceAll(_blanks, ' '); // of many lines, one: it is a line of a list
    } on Object {
      words = '${error.runtimeType}';
    }
    return words.length > longest ? words.substring(0, longest) : words;
  }

  static final _blanks = RegExp(r'\s+');

  static String? _trace(StackTrace? stack) {
    if (stack == null) return null;
    final lines = '$stack'.trimRight().split('\n');
    return lines.take(12).join('\n');
  }

  /// In plain words, the part of Flutter that reported [details].
  static String _where(FlutterErrorDetails details) => switch (details.library) {
    'widgets library' || 'rendering library' => 'drawing a screen',
    'gesture' || 'gesture library' => 'at a tap',
    'image resource service' => 'loading a picture',
    _ => 'inside the app',
  };

  /// Puts the net under the app: everything Flutter reports and everything thrown where no screen is (a
  /// timer, a callback) is kept, then goes where it went before (the device's log), and a part of a screen
  /// that cannot be drawn is [brokenPart]. Called once, first thing in `main`.
  void install() {
    final reported = FlutterError.onError;
    FlutterError.onError = (details) {
      record(details.exception, details.stack, where: _where(details));
      reported?.call(details);
    };
    final outside = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      record(error, stack, where: 'outside the screens');
      return outside?.call(error, stack) ?? false;
    };
    ErrorWidget.builder = brokenPart;
    // Its words start at the part's corner. Flutter's own start a hundred pixels into it, which a short part
    // (a row, a card) does not have.
    RenderErrorBox.padding = const EdgeInsets.all(16);
  }
}

/// What a part of a screen that could not be drawn says, in place of a bare grey box.
const brokenPartWords = 'This part of the screen could not be shown. Go back and open it again.';

/// The part of a screen that threw while it was drawn: [brokenPartWords], and under them, in a build for
/// whoever writes the app, the error. Needs no theme and nothing above it: whatever threw may be the theme.
Widget brokenPart(FlutterErrorDetails details) => ErrorWidget.withDetails(
  message: kDebugMode ? '$brokenPartWords\n\n${details.exceptionAsString()}' : brokenPartWords,
  error: switch (details.exception) {
    final FlutterError error => error,
    _ => null,
  },
);
