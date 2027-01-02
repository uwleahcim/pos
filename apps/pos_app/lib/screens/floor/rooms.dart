part of '../floor_view.dart';

/// Which room the map shows, and where its tables stand: how far the tables shown can grow, where that
/// puts them on a map of the size it has, and the glide from where they were when the room changes.
mixin _FloorRooms on _FloorCore {
  // Where the tables stand: how far the ones shown can grow (worked out once for them) and where that puts
  // them on a map of the size it has now. Both are kept until the tables or the size change.
  List<TableSpot>? _grownOf;
  String? _grownRoom;
  FloorGrowth? _growth;
  FloorLayout? _layout;
  Rect? _layoutUnder;
  // Going from the whole floor to a room and back, the tables glide from where they were to where they now
  // stand: [_from] is where they were, until they have arrived.
  late final _glide = AnimationController(vsync: this, duration: FloorViewState.glideTime, value: 1);
  late final Animation<double> _glided = CurvedAnimation(parent: _glide, curve: Curves.easeInOutCubic);
  FloorLayout? _from;
  final _zoom = TransformationController();
  final _roomChips = <String?, GlobalKey>{};

  /// Shows [room], or the whole floor for null: the tables glide to their new places, and the map is back
  /// at its own size if it was pinched larger.
  void _show(String? room) {
    if (room == _room) return;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() {
      _from = still ? null : _layout;
      _room = room;
    });
    _zoom.value = Matrix4.identity();
    if (!still && _from != null) unawaited(_glide.forward(from: 0));
    // The room's own button comes into sight, for a room opened by a tap on the map.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _roomChips[room]?.currentContext;
      if (mounted && chip != null) {
        unawaited(
          Scrollable.ensureVisible(
            chip,
            alignment: 0.5,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  /// How far the tables of [room] (of the whole floor for null) can grow: worked out when the plan's
  /// tables or the room shown change, and kept in between.
  FloorGrowth _growthFor(List<TableSpot> tables, String? room) {
    if (_growth == null || !identical(tables, _grownOf) || room != _grownRoom) {
      _growth = FloorGrowth.of(
        room == null
            ? tables
            : [
                for (final table in tables)
                  if (table.room == room) table,
              ],
      );
      _grownOf = tables;
      _grownRoom = room;
    }
    return _growth!;
  }

  /// Where [growth]'s tables stand on a map of [size]: worked out when either changes. No table stands
  /// [under] the buttons the screen floats over the map's corner: where one would, the map ends above them, or
  /// beside them where that leaves the tables larger (on a phone held on its side).
  FloorLayout _layoutFor(FloorGrowth growth, Size size, Rect? under) {
    final last = _layout;
    if (last != null && identical(last.growth, growth) && last.view == size && _layoutUnder == under) return last;
    // The whole floor keeps a line above each room for the room's name.
    final top = _room == null ? _RoomOutline.nameHigh + 10 : 16.0;
    var layout = FloorLayout.of(growth, size, top: top);
    if (under != null && layout.places.any((place) => place.bounds.overlaps(under))) {
      final above = FloorLayout.of(growth, size, top: top, bottom: under.height + 8);
      final beside = FloorLayout.of(growth, size, top: top, right: under.width + 8);
      layout = beside.scale > above.scale ? beside : above;
    }
    _layoutUnder = under;
    return _layout = layout;
  }

  /// The corner of a map of [size] that the screen's floating buttons cover (Tab and To go on the orders screen:
  /// 56 high, and 16 off the edges); null on a screen with none. On a phone they stand higher, above the words under
  /// the map, and held on its side, where the map has no words under it, they are over the map whole.
  Rect? _floated(BuildContext context, Size size) {
    if (!(Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false)) return null;
    final high = onItsSide(context)
        ? 75.0
        : compact(context)
        ? 82.0
        : 38.0;
    return Rect.fromLTRB(math.max(0, size.width - 240), math.max(0, size.height - high), size.width, size.height);
  }
}

/// A room on the whole floor: a frame round its tables with its name in a corner. A tap on it, anywhere
/// that is not a table, shows the room by itself.
class _RoomOutline extends StatelessWidget {
  const _RoomOutline({required this.name, required this.size, required this.tables, required this.onTap, this.fadeIn});

  final String name;
  final VoidCallback onTap;

  /// How large the frame is, and what stands on it: the frames of the tables, measured from its corner.
  final Size size;
  final List<Rect> tables;

  /// While the tables glide to their places on the whole floor, the frames come up with them.
  final Animation<double>? fadeIn;

  /// The room a frame keeps above its tables for the room's name.
  static const nameHigh = 22.0;

  /// How far the name stands from the frame's sides ([_near] where it has no room to be whole), and from its upper or
  /// lower edge; how tall its letters are; and how far it stays from a table beside it.
  static const _side = 11.0, _near = 6.0, _edge = 6.0, _tall = 13.0, _beside = 3.0;

  /// The corner where a name [wide] across stands whole with no table on it, how far from the sides, and how much room
  /// it has there: the upper left one before the others. On a low screen the tables of the room above stand where the
  /// name would. Where there is no such corner (a narrow frame), the upper left one, nearer to the side.
  (Alignment, double, double) _corner(double wide) {
    for (final corner in const [Alignment.topLeft, Alignment.bottomLeft, Alignment.topRight, Alignment.bottomRight]) {
      final top = corner == Alignment.topLeft || corner == Alignment.topRight ? _edge : size.height - _edge - _tall;
      final line = Rect.fromLTWH(_side, top, size.width - _side * 2, _tall);
      final fromLeft = corner == Alignment.topLeft || corner == Alignment.bottomLeft;
      var room = line.width;
      for (final table in tables) {
        if (!table.overlaps(line)) continue;
        room = math.min(room, (fromLeft ? table.left - line.left : line.right - table.right) - _beside);
      }
      if (room >= wide * OneLine.least) return (corner, _side, room);
    }
    return (Alignment.topLeft, _near, size.width - _near * 2);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final posColors = PosColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: posColors.roomBorder, width: 1.4),
    );
    final words = name.toUpperCase();
    final style = TextStyle(
      fontSize: 10.5,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.9,
      color: scheme.onSurfaceVariant.withValues(alpha: 0.82),
    );
    final frame = Semantics(
      button: true,
      label: 'Show $name by itself',
      child: Material(
        color: posColors.roomFill,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: MediaQuery.withNoTextScaling(
              child: Builder(
                builder: (context) {
                  final (corner, side, room) = _corner(
                    wordsWide(context, words, DefaultTextStyle.of(context).style.merge(style)),
                  );
                  return Align(
                    alignment: corner,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: side, vertical: _edge),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: room),
                        child: OneLine(words, style: style),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final fadeIn = this.fadeIn;
    return fadeIn == null ? frame : FadeTransition(opacity: fadeIn, child: frame);
  }
}
