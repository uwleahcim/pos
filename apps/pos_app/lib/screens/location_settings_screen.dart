import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../address_list.dart';
import '../api.dart';
import '../contests.dart';
import '../bag.dart';
import '../camera.dart';
import '../cent_rounding.dart';
import '../clock.dart' show onDayGone;
import '../coursing.dart';
import '../delivery_fee.dart';
import '../desk_phone.dart';
import '../drive_lookups.dart';
import '../enrolled_screens.dart';
import '../faces.dart';
import '../food_cost_aim.dart';
import '../guest_display.dart';
import '../kitchen_notes.dart';
import '../menu.dart';
import '../online_orders.dart';
import '../points.dart';
import '../hub_keys.dart';
import '../powers.dart';
import '../print_layouts.dart';
import '../printers.dart';
import '../restaurant.dart';
import '../setting_search.dart';
import '../shipday.dart';
import '../staff_list.dart';
import '../kitchen_screen.dart';
import '../table_timers.dart';
import '../tags.dart';
import '../takeout.dart';
import '../text_files.dart';
import '../timeclock.dart';
import '../voids.dart';
import '../waste.dart';
import '../words.dart' show endingIn, inParts;
import 'adjustments_screen.dart';
import 'address_list_dialog.dart';
import 'bag_question_dialog.dart';
import 'bill_dialog.dart';
import 'cent_rounding_dialog.dart';
import 'contests_screen.dart';
import 'day_report_screen.dart';
import 'delivery_fee_dialog.dart';
import 'dishes_screen.dart';
import 'eighty_six_board.dart';
import 'expressive.dart';
import 'face_enroll_dialog.dart';
import 'floor_editor.dart';
import 'food_cost_aim_dialog.dart';
import 'food_cost_categories_screen.dart';
import 'guest_display_dialog.dart';
import 'guests_screen.dart';
import 'kept_behind.dart';
import 'kitchen_minutes_dialog.dart';
import 'kitchen_notes_dialog.dart';
import 'kitchen_times_screen.dart';
import 'live_drive_dialog.dart';
import 'location_search.dart';
import 'logbook_screen.dart';
import 'not_read.dart';
import 'one_line.dart';
import 'online_orders_screen.dart';
import 'points_dialog.dart';
import 'hub_keys_screen.dart';
import 'powers_screen.dart';
import 'print_layouts_screen.dart';
import 'printers_screen.dart';
import 'quotes_dialog.dart';
import 'restaurant_details_screen.dart';
import 'sales_screen.dart';
import 'say.dart';
import 'screens_screen.dart';
import 'save_bar.dart';
import 'settings_pane.dart';
import 'shipday_pickup_dialog.dart';
import 'shift_notes_screen.dart';
import 'spotlight.dart';
import 'staff_screen.dart';
import 'suggestions_screen.dart';
import 'table_timers_dialog.dart';
import 'tag_enroll_dialog.dart';
import 'theme.dart';
import 'ticket_skips_dialog.dart';
import 'time_clock_screen.dart';
import 'today_screen.dart';
import 'unbroken_text.dart';
import 'void_rules_dialog.dart';
import 'waste_reasons_dialog.dart';
import 'waste_screen.dart';
import 'words_room.dart';

part 'location_settings/state.dart';
part 'location_settings/asking.dart';
part 'location_settings/search.dart';
part 'location_settings/waiting.dart';
part 'location_settings/courses.dart';
part 'location_settings/desk_phones.dart';
part 'location_settings/printers.dart';
part 'location_settings/faces.dart';
part 'location_settings/to_go.dart';
part 'location_settings/rules.dart';
part 'location_settings/reports.dart';
part 'location_settings/clock.dart';
part 'location_settings/staff.dart';
part 'location_settings/loading.dart';
part 'location_settings/saving.dart';
part 'location_settings/view.dart';

/// What a manager sets for the whole location, for every terminal: whether dishes are coursed, the courses
/// by name in kitchen order (as many as the kitchen serves) and where a new dish goes, the quote times,
/// the countdown on each table of the floor map, what voiding a sent dish takes (a manager's PIN or not, and
/// the reasons to pick from), the kitchen printers (on their own screen) and what their tickets say about
/// each other ("Ticket 2 of 3", "Also at: Wok 2"), which screen each desk phone is
/// linked to, face sign-in with each staff member's enrollment and tag, the hands-free switching between
/// people, and the time clock: whether the location uses it and how it counts the hours. The hub keeps them;
/// a terminal reads them when it opens an order. The report of voids and comps and the hours of the time
/// clock open from here too. Behind the manager PIN.
///
/// Every setting is saved the same way. What is set on this screen itself (the courses, the time clock,
/// what the tickets say, the desk phones, face sign-in, the hands-free switching) waits as it is changed:
/// a bar with Save comes up at the bottom of the screen ([SaveBarScaffold]), says which of them wait, and one
/// Save keeps them all. A row with an arrow opens a dialog or a screen that saves the same way, with its
/// own Save.
///
/// The magnifier at the top searches all of it (docs/location-settings.md, "Finding a setting"): the rows
/// of this screen and the settings inside the pages and dialogs they open, by name ([locationSettings]).
/// A result is tapped to go to the setting: the screen scrolls to a row of its own, a page or a dialog
/// opens at the setting, and either way the setting is lit for a moment ([Spotlight]).
class LocationSettingsScreen extends StatefulWidget {
  const LocationSettingsScreen({
    super.key,
    required this.api,
    required this.token,
    this.holds,
    this.staffId,
    this.by,
    this.device,
    this.camera,
    this.tags,
    this.initialSpot,
    this.onOpenTerminalSettings,
    this.onOpenDisplay,
  });

  final PosApi api;
  final String token;

  /// What the owner of the PIN that opened this screen may do (docs/roles.md), as the hub answered with the
  /// token: the screen shows the rows for those powers and no others. Null from a hub older than the table,
  /// where only a manager gets a token: everything.
  final Set<String>? holds;

  /// Who is signed in at this terminal: who an entry of the waste log written from here is by.
  final String? staffId;

  /// That person by name: who looked at the online orders that need looking at.
  final String? by;

  /// This terminal's device name: first in the list of screens a desk phone can be linked to.
  final String? device;

  /// This terminal's camera, which a face enrollment looks through; without one, enroll from another screen.
  final EventCamera? camera;

  /// This terminal's tag reader, which a tag enrollment listens to; without one, the tag's id is typed.
  final TagReader? tags;

  /// Optional spot to jump to and highlight once the location settings load (used by cross-settings search).
  final Spot? initialSpot;

  /// Opens this terminal's SettingsScreen when a terminal setting is picked in cross-settings search.
  final Future<void> Function(Spot? spot)? onOpenTerminalSettings;

  /// Opens the signed-in person's DisplayDialog when a personal display preference is picked in search.
  final Future<void> Function(Spot? spot)? onOpenDisplay;

  @override
  State<LocationSettingsScreen> createState() => _LocationSettingsScreenState();
}

/// The Location screen's start and end: the key of the search it listens for, the first read, and what it
/// lets go of. The rest of it is in `location_settings/`, a file for each card of the screen and for each
/// thing it does (the search, the read, what waits, the Save), each a mixin on [_LocationSettingsCore]
/// (`location_settings/state.dart`), which holds what more than one of them reads. A new row gets its line
/// in `build` (`location_settings/view.dart`) and in [locationSettings] (lib/setting_search.dart), and what
/// it opens goes into the file of its card; nothing but the start and the end is written here
/// (test/screens_shape_test.dart).
class _LocationSettingsScreenState extends _LocationSettingsCore
    with
        _LocationAsking,
        _LocationSearch,
        _LocationWaiting,
        _LocationCourses,
        _LocationDeskPhones,
        _LocationPrinters,
        _LocationFaces,
        _LocationToGo,
        _LocationRules,
        _LocationReports,
        _LocationClock,
        _LocationStaff,
        _LocationLoading,
        _LocationSaving,
        _LocationView {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_searchKey);
    _load();
  }

  @override
  void dispose() {
    _holding?.cancel();
    HardwareKeyboard.instance.removeHandler(_searchKey);
    _find.dispose();
    _findFocus.dispose();
    for (final row in _rows) {
      row.controller.dispose();
    }
    for (final phone in _phones) {
      phone.dispose();
    }
    super.dispose();
  }
}
