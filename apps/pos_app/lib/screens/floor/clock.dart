part of '../floor_view.dart';

/// The map's clock: the time as of the last second, which the words that show it listen to ([_Ticking]),
/// and the look of the countdown rings, which repaints them only when one of them changed.
mixin _FloorClock on _FloorCore {
  // The countdowns: the time as of the last second, for the parts that show it, and a number that moves only
  // when the rings would be painted differently, which is all that repaints them.
  late final _clock = ValueNotifier<int>(_nowMs());
  final _ringsLook = ValueNotifier<int>(0);
  _Rings? _rings;

  int _nowMs() => (widget.now ?? widget.api.nowMs)();

  /// The clock moved on: the words that show it hear of it, and the rings are repainted if they changed.
  void _tick() {
    _clock.value = _nowMs();
    _ringsLook.value = _rings?.look(_clock.value) ?? 0;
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
