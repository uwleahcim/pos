import 'api.dart';

/// When a screen reads again one thing the hub keeps for it (the waitlist, the quote times, the notes for
/// the shift): at once after somebody said it changed ([mark]), and now and then while nobody can say
/// ([every]), never oftener. It starts stale, since nothing was read yet.
///
/// The screen calls [mark] where the hub's change feed names the thing, and asks [due] where it would read:
/// on its timer, when it comes back to the front, when the feed spoke. A reading that failed counts as a
/// reading all the same, so a hub that does not answer is asked again in a while and not at once. (Where one answer
/// was lost on its way and the hub is there, the screen calls [mark] itself: the thing is as stale as it was.)
class Stale {
  Stale({this.every = const Duration(seconds: 30), this.clock = DateTime.now});

  /// How long a reading holds while nobody says the thing changed. Null for a thing that is read only when
  /// somebody says so (the screen then calls [mark] by its own timer, if it wants to).
  final Duration? every;

  /// The time it goes by; a test moves it.
  final DateTime Function() clock;
  bool _stale = true;
  DateTime _read = DateTime.fromMillisecondsSinceEpoch(0);

  /// The thing changed, or may have: it is stale, and the next [due] says to read.
  void mark() => _stale = true;

  /// Whether to read now. Saying yes is the reading: the next answer is no until [mark] is called or
  /// [every] has passed.
  bool due() {
    final every = this.every;
    final now = clock();
    if (!_stale && (every == null || now.difference(_read) < every)) return false;
    _stale = false;
    _read = now;
    return true;
  }
}

/// A [Stale] thing that a screen only holds the last answer of, with how it is asked for and kept.
///
/// [read] does nothing unless the thing is [due] (and, with [when], may be read at all right now). Then it
/// runs [first], asks, and hands the answer to [keep] when it is another than the one [held] and the screen
/// is still [alive]: a hub with nothing new hands back the very object it gave last time, so a reading that
/// changed nothing redraws nothing. When nothing answers (an [ApiException]) the screen keeps what it
/// showed; the status bar says the rest, and [lost] is told where the answer went astray on its way.
class StaleRead<T> extends Stale {
  StaleRead(
    this.ask, {
    required this.held,
    required this.keep,
    this.alive,
    this.when,
    this.first,
    this.lost,
    super.every,
    super.clock,
  });

  /// Asks the hub.
  final Future<T> Function() ask;

  /// The answer the screen holds now.
  final T Function() held;

  /// Takes an answer that is not the one [held]: the screen holds it from here on, and draws it.
  final void Function(T answer) keep;

  /// Whether the screen is still there when the answer comes. Without it, it always is.
  final bool Function()? alive;

  /// Whether the thing may be read at all right now (only a manager is told of the online orders). While
  /// it may not, it stays as stale as it was.
  final bool Function()? when;

  /// What else is started with each reading, before the hub is asked.
  final void Function()? first;

  /// Told of itself when an answer was lost on its way, which is no word of the hub's: whoever holds it knows whether
  /// a hub is there, and has it read again sooner than the rest.
  final void Function(Stale it)? lost;

  /// Reads the thing if it is due.
  Future<void> read() async {
    if (!(when?.call() ?? true) || !due()) return;
    first?.call();
    try {
      final answer = await ask();
      if (!(alive?.call() ?? true) || identical(answer, held())) return;
      keep(answer);
    } on ApiException catch (err) {
      // nothing answers: the screen keeps what it showed
      if (err.away) lost?.call(this);
    }
  }
}
