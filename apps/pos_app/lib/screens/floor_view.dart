import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../floor.dart';
import '../floor_layout.dart';
import '../live.dart';
import '../local_order.dart';
import '../outbox.dart';
import '../roster.dart';
import '../seated.dart';
import 'booked_table_dialog.dart' show holdColors;
import 'expressive.dart';
import 'guest_tag_mark.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'ready_mark.dart';
import 'compact.dart';
import 'sheet.dart';
import 'theme.dart';
import 'unbroken_text.dart';
import 'wheel.dart';
import 'words_room.dart';

part 'floor/state.dart';
part 'floor/clock.dart';
part 'floor/reading.dart';
part 'floor/rooms.dart';
part 'floor/attention.dart';
part 'floor/map.dart';
part 'floor/view.dart';
part 'floor/rings.dart';
part 'floor/badges.dart';
part 'floor/table_tile.dart';
part 'floor/table_words.dart';
part 'floor/marks.dart';
part 'floor/mine.dart';

/// The restaurant's floor as drawn on its plan: tables coloured by what is happening at them, a room picker,
/// and a tap that opens the table's check (or seats a new party). With an [outbox], the checks this device
/// opened that no backend knows yet are on their tables too (ADR 6).
///
/// Each busy table's edge is a countdown: a ring that starts whole and unwinds counter-clockwise to twelve
/// o'clock as the table waits on its stage (seated with no order, dishes not sent, a course held, everything
/// sent), amber when it is running out, whole again and flashing red once time is up, with a badge that says
/// what and how long. The hub says what each table waits on and since when, and what each stage is given
/// (`/settings/table_timers`); the map only runs the clock. The rings move by themselves, a fraction of a
/// pixel at a time, and one out of time swells and fades (`floor/clock.dart`); a ring never grows back
/// because a clock was put right by a second or two. The clock costs the map nothing it can avoid: the rings
/// are one painted layer, repainted only when one of them would look different, and the few words that
/// follow the clock (minutes, badges, the count of tables that need a look) are rebuilt one by one as theirs
/// change. The tables are rebuilt when the hub has news, as before.
///
/// "Mine" (a chip at the start of the bar, for whoever a table can be theirs) picks out that person's tables:
/// the other servers' fade but stay where they are and still open on a tap, a free table stays as it is, and
/// the count of tables that need a look is of their own. On a screen with the room for it, their tables are
/// also listed beside the map.
class FloorView extends StatefulWidget {
  const FloorView({
    super.key,
    required this.api,
    required this.onTable,
    this.onTableHeld,
    this.outbox,
    this.now,
    this.me,
    this.mine = false,
    this.onMine,
    this.moving,
    this.opening,
  });

  final PosApi api;
  final void Function(FloorPlan plan, TableSpot table) onTable;

  /// A table was held down: where a host or manager hands a seated table to another server. Null on a map
  /// that offers none.
  final void Function(FloorPlan plan, TableSpot table)? onTableHeld;
  final Outbox? outbox;

  /// The time now in wall-clock ms: the hub's clock as [api] knows it, unless a test brings its own.
  final int Function()? now;

  /// Who is at this screen, when a table can be theirs: the map offers them "Mine". Null offers none.
  final StaffMember? me;

  /// "Mine" is on: the tables of [me] stand out and the other servers' fade.
  final bool mine;

  /// "Mine" was tapped: what it is to be now.
  final ValueChanged<bool>? onMine;

  /// The table being moved, by id: it stands out until the table it goes to is tapped. Null for none.
  final String? moving;

  /// The table that was tapped and whose check is on its way onto the screen, by id: it stands out the same
  /// way until the check is up, so whoever tapped sees the tap was taken while the hub is slow to answer
  /// (docs/one-tap-one-check.md). Null for none.
  final String? opening;

  @override
  State<FloorView> createState() => FloorViewState();
}

/// The floor map's start and end: the two timers and the hub's feed it listens to (it asks and ticks only
/// while nothing is open over it), and what it lets go of. The rest of it is in `floor/`, a file for each
/// thing the map does, each a mixin on [_FloorCore] (`floor/state.dart`), and the widgets a table is drawn
/// with in files of their own. Whoever holds the map's key reads the floor again with [refresh]
/// (`floor/reading.dart`); nothing but the start and the end is written here
/// (test/screens_shape_test.dart).
class FloorViewState extends _FloorCore
    with _FloorClock, _FloorReading, _FloorRooms, _FloorAttention, _FloorMap, _FloorBuild {
  Timer? _timer;
  Timer? _second;
  StreamSubscription<LiveChange>? _live;

  /// How long the tables take from the whole floor to a room and back.
  static const glideTime = Duration(milliseconds: 360);

  @override
  void initState() {
    super.initState();
    // Under an open check nobody sees the map: it stops asking, and reads again the moment it is back.
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_inFront && _poll.due()) unawaited(_reader.now(must: false));
    });
    _live = widget.api.live.changes.listen((change) {
      // a table booked, a reservation changed or ended, somebody put in tonight's turn or taken out: the
      // tables kept for today and the turn come with the floor. So does who sits at each table: a party
      // seated from the book or the waitlist, and a tag put on a guest (which tells both)
      if (_inFront && (change.anyOrder || change.reservations || change.waitlist || change.floor)) _reader();
    });
    _second = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_inFront) _tick();
    });
    _glide.addStatusListener((status) {
      // The tables have arrived: the ones that left the screen on the way are let go.
      if (status == AnimationStatus.completed && _from != null && mounted) setState(() => _from = null);
    });
    widget.outbox?.addListener(_onOutbox);
    // The map stands from the first frame as this terminal read it last (somebody signing in builds it anew):
    // a mark used to turn in its place until the hub answered. The hub is asked at once all the same.
    _plan = widget.api.floorHeld;
    refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inFront = ModalRoute.isCurrentOf(context) ?? true;
    if (inFront && !_inFront) {
      refresh();
      // After the frame: the clock's listeners rebuild, which they cannot be told to do during a build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inFront) _tick();
      });
    }
    _inFront = inFront;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _second?.cancel();
    unawaited(_live?.cancel());
    _reader.cancel();
    widget.outbox?.removeListener(_onOutbox);
    _endClock();
    _glide.dispose();
    _zoom.dispose();
    super.dispose();
  }

  /// What waits to be sent changed. Under an open check nobody sees the map, and every dish rung in there
  /// used to build it again; it is built when it comes back to the front ([didChangeDependencies]).
  void _onOutbox() {
    if (mounted && _inFront) setState(() {});
  }
}
