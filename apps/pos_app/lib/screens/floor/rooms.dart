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
  /// [under] the buttons the screen floats over the map's corner: where one would, the map ends above them.
  FloorLayout _layoutFor(FloorGrowth growth, Size size, Rect? under) {
    final last = _layout;
    if (last != null && identical(last.growth, growth) && last.view == size && _layoutUnder == under) return last;
    // The whole floor keeps a line above each room for the room's name.
    final top = _room == null ? _RoomOutline.nameHigh + 10 : 16.0;
    var layout = FloorLayout.of(growth, size, top: top);
    if (under != null && layout.places.any((place) => place.bounds.overlaps(under))) {
      layout = FloorLayout.of(growth, size, top: top, bottom: under.height + 8);
    }
    _layoutUnder = under;
    return _layout = layout;
  }

  /// The corner of a map of [size] that the screen's floating buttons cover (Tab and To go on the orders
  /// screen, which stand higher on a phone, above the words under the map); null on a screen with none.
  Rect? _floated(BuildContext context, Size size) {
    if (!(Scaffold.maybeOf(context)?.hasFloatingActionButton ?? false)) return null;
    final high = compact(context) ? 82.0 : 38.0;
    if (size.height < high * 3) return null;
    return Rect.fromLTRB(math.max(0, size.width - 232), size.height - high, size.width, size.height);
  }
}

/// A room on the whole floor: a frame round its tables with its name in the corner. A tap on it, anywhere
/// that is not a table, shows the room by itself.
class _RoomOutline extends StatelessWidget {
  const _RoomOutline({required this.name, required this.onTap, this.fadeIn});

  final String name;
  final VoidCallback onTap;

  /// While the tables glide to their places on the whole floor, the frames come up with them.
  final Animation<double>? fadeIn;

  /// The room a frame keeps above its tables for the room's name.
  static const nameHigh = 22.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final posColors = PosColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: posColors.roomBorder, width: 1.4),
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
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 6, 11, 0),
              child: ExcludeSemantics(
                child: Text(
                  name.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.82),
                  ),
                ),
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
