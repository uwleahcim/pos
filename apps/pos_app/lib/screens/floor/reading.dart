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
        // A table that just changed counts from now, not from the last second.
        _ringsClock.value = _clock.value = _nowMs();
        setState(() {
          _plan = plan;
          _notRead = null;
        });
        // Its ring starts to move once it is on the map, not at the next second.
        WidgetsBinding.instance.addPostFrameCallback((_) => _drawRings());
      }
    } on ApiException catch (err) {
      _poll.missed();
      // The status bar shows the outage; the map keeps its last picture. One with no picture yet says in
      // its middle that it could not be read: the reading mark used to keep turning there.
      final why = unread(err, 'The floor');
      if (mounted && _plan == null && _notRead != why) setState(() => _notRead = why);
    }
  }
}
