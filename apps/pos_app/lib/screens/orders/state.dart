part of '../orders_screen.dart';

/// What the home screen holds that more than one of its parts reads: the checks, whether the floor map or
/// the list is up, whether a check is being looked for, and what is being moved or seated on the map. What
/// one part keeps is in that part's file, though the screen draws it: what the hub last said of the quotes,
/// the waitlist, the book, the online orders and Shipday is with what reads it (`reads.dart`).
abstract class _OrdersCore extends State<OrdersScreen> {
  List<Order> _orders = const [];

  /// Whether [_orders] is what a hub said: its answer, or the one this terminal held as the screen opened.
  /// Until then the list is not empty, it is unread, and it says so (docs/one-look.md).
  bool _ordersRead = false;

  /// How many open checks are older than the list goes back (docs/left-open.md), as the hub last counted them:
  /// the list ends with them, and a manager has them in the menu. None from a hub older than that.
  int _leftOpen = 0;

  /// Why the last read of the checks came to nothing; null once one went well. With nothing read, the list says
  /// it in its middle.
  Unread? _ordersNotRead;

  // The floor map or the list of checks. It starts on what the device opens on (Settings.opensOn) with
  // each sign-in, and goes back to that when another person takes the screen over or the device's choice
  // changes. The button in the bar switches between the two.
  bool _floor = true;
  final _floorKey = GlobalKey<FloorViewState>();
  bool _inFront = true; // no check, screen or dialog is open over this one

  // Finding a check: the search box is open in the chips' row, the list holds closed checks too and is
  // narrowed to what is typed. A manager can list another day's checks ([_findDay]; null is now).
  bool _finding = false;
  DateTime? _findDay;

  /// The table whose checks are being moved: the next table tapped is where they go.
  TableSpot? _moving;

  /// The bar tab being seated: the next table tapped on the floor map is where the party sits down.
  SeatTab? _seating;

  /// The party being seated, off the waitlist or out of the reservation book: the next table tapped on the
  /// floor map is where it sits down.
  ArrivingParty? _seatingParty;

  /// The tap that is being seen to: a table, a check in the list or a button that opens a check was
  /// tapped, and its check is not on the screen yet (the hub is being asked whose table it is, whether
  /// tables have seats, the courses). Null while none is; [_oneTap] (`checks.dart`) keeps it.
  Object? _tap;

  /// The table that tap was on, for the map to outline until its check is up; null for a tap elsewhere.
  String? _openingAt;
}
