part of '../floor_view.dart';

/// The map's clock: the time as of the last second, which the words that show it listen to ([_Ticking]),
/// and the countdown rings, which move by themselves: each is redrawn whenever it would look different, a
/// fraction of a pixel on, so that it draws back evenly instead of a step at a time.
mixin _FloorClock on _FloorCore {
  // The countdowns: the time as of the last second, for the words that show it; the moment the rings are
  // drawn as of; and a number that moves only when the rings would be painted differently, which is all
  // that repaints them.
  late final _clock = ValueNotifier<int>(_nowMs());
  late final _ringsClock = ValueNotifier<int>(_clock.value);
  final _ringsLook = ValueNotifier<int>(0);
  _Rings? _rings;
  int? _levels;

  // What redraws the rings: every frame while one of them is flashing or moves that fast, and otherwise a
  // timer set for the soonest ring's next step, so a floor of calm tables is drawn a few times a second.
  late final Ticker _frames = createTicker((_) => _drawRings());
  Timer? _nextRings;

  /// The time the map shows. It does not go back by a little: the hub's clock is known from its answers to
  /// within a second or so, and when that is put right backwards the map waits for the time to catch up
  /// instead, so no ring grows and no minute is counted twice. A clock put back by more than [heldBack] was
  /// wrong, and the map goes with it.
  int _nowMs() {
    final read = (widget.now ?? widget.api.nowMs)(), shown = _shown;
    return _shown = shown != null && read < shown && shown - read < heldBack ? shown : read;
  }

  int? _shown;
  static const heldBack = 10000;

  /// A second went by: the words that show the clock hear of it, and the rings are looked at again.
  void _tick() {
    _clock.value = _nowMs();
    _drawRings();
  }

  /// Redraws the rings if they would look different now, and sees to it that they are looked at again when
  /// the next of them will.
  void _drawRings() {
    _nextRings?.cancel();
    _nextRings = null;
    final rings = _rings;
    if (!mounted || !_inFront || rings == null) return _frames.stop();
    final now = _nowMs(), moved = now != _ringsClock.value;
    final at = rings.read(now);
    _ringsClock.value = now;
    _ringsLook.value = at.look;
    // A ring changed level: its badge and the count of tables to look at say so in the same frame.
    if (_levels != null && _levels != at.levels) _clock.value = now;
    _levels = at.levels;
    final next = at.next;
    if (next == null) return _frames.stop(); // none moves by itself; the next second looks again
    // Frame by frame while a ring is flashing or moves that fast. (Not while the clock stands still, as it
    // does for the length of a millisecond: there is nothing new to draw, and it is looked at again shortly.)
    if (next <= 34 && moved) {
      if (!_frames.isActive) unawaited(_frames.start());
    } else {
      _frames.stop();
      _nextRings = Timer(Duration(milliseconds: next.clamp(moved ? 1 : 50, 1000)), _drawRings);
    }
  }

  void _endClock() {
    _nextRings?.cancel();
    _frames.dispose();
    _clock.dispose();
    _ringsClock.dispose();
    _ringsLook.dispose();
  }
}

/// A part of the map that shows the clock. It hears every second and is rebuilt only when what it reads off
/// the clock ([read]) is something else than last time: a minute, a badge, a count.
class _Ticking<T> extends StatefulWidget {
  const _Ticking({super.key, required this.clock, required this.read, required this.builder});

  final ValueListenable<int> clock;
  final T Function(int nowMs) read;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<_Ticking<T>> createState() => _TickingState<T>();
}

class _TickingState<T> extends State<_Ticking<T>> {
  late T _value = widget.read(widget.clock.value);

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(_tick);
  }

  @override
  void didUpdateWidget(_Ticking<T> old) {
    super.didUpdateWidget(old);
    if (old.clock != widget.clock) {
      old.clock.removeListener(_tick);
      widget.clock.addListener(_tick);
    }
    _value = widget.read(widget.clock.value); // the table it reads for may have changed
  }

  @override
  void dispose() {
    widget.clock.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    final next = widget.read(widget.clock.value);
    if (next != _value) setState(() => _value = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
