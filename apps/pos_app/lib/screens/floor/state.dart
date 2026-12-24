part of '../floor_view.dart';

/// What the floor map holds that more than one of its parts reads: the plan as the hub last gave it, and
/// the room shown. What one part keeps is in that part's file, though the map draws it: the clock and the
/// rings (`clock.dart`), where the tables stand and glide (`rooms.dart`).
abstract class _FloorCore extends State<FloorView> with TickerProviderStateMixin {
  FloorPlan? _plan;

  /// What the last read of the floor failed with, in words (`notRead`); null once one went well. With no
  /// plan to draw, the map says it in its middle.
  String? _notRead;
  String? _room; // null = the whole floor
  bool _inFront = true; // no check, screen or dialog is open over the map
}
