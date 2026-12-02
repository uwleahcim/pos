part of '../floor_view.dart';

/// Reading the floor from the hub: when the hub's feed says a table changed and now and then while it
/// cannot say (the State's start sets both up), never two reads at a time, and nothing redrawn when the
/// hub has nothing new.
mixin _FloorReading on _FloorCore, _FloorClock {
  // The hub tells the map when a table's check changed; the timer only asks while it cannot, and now and then.
  late final _poll = SafetyPoll(widget.api.live);
  late final _reader = Paced(const Duration(seconds: 1), _read);

  Future<void> refresh() => _reader.now();

  Future<void> _read() async {
    _poll.asked();
    try {
      final plan = await widget.api.floor();
      // A backend with nothing new hands back the plan it gave last time: nothing to redraw then.
      if (mounted && !identical(plan, _plan)) {
        _clock.value = _nowMs(); // a table that just changed counts from now, not from the last second
        setState(() => _plan = plan);
      }
    } on ApiException {
      // The status bar shows the outage; the map keeps its last picture.
    }
  }
}
