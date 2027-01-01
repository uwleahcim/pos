import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, Platform, SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'address_list.dart';
import 'address_parts.dart';
import 'allergies.dart';
import 'bag.dart';
import 'cache.dart';
import 'calls.dart';
import 'cent_rounding.dart';
import 'check_history.dart';
import 'contests.dart';
import 'coursing.dart';
import 'customers.dart';
import 'day_report.dart';
import 'delivery_fee.dart';
import 'drive_lookups.dart';
import 'dishes_report.dart';
import 'desk_phone.dart';
import 'dish_names.dart';
import 'enrolled_screens.dart';
import 'faces.dart';
import 'floor.dart';
import 'food_cost_aim.dart';
import 'guest_display.dart';
import 'guests_report.dart';
import 'hub_keys.dart';
import 'hub_machine.dart';
import 'hub_tls.dart';
import 'items_seen.dart';
import 'kitchen_notes.dart';
import 'kitchen_screen.dart';
import 'kitchen_times.dart';
import 'kitchen_word.dart';
import 'live.dart';
import 'local_network.dart';
import 'menu.dart';
import 'menu_admin.dart' show MenuCatalog, Problem, problemsFrom;
import 'menu_history.dart';
import 'money.dart';
import 'online_orders.dart';
import 'orders_ahead.dart';
import 'paid_checks.dart';
import 'prep_list.dart';
import 'print_layouts.dart';
import 'print_log.dart';
import 'phone.dart';
import 'phone_list.dart';
import 'points.dart';
import 'powers.dart';
import 'price_changes.dart';
import 'prices_ahead.dart';
import 'pricing.dart';
import 'printers.dart';
import 'restaurant.dart';
import 'roster.dart';
import 'runs.dart';
import 'sales_report.dart';
import 'seated.dart';
import 'session.dart' show SignedIn;
import 'settings.dart';
import 'shift_notes.dart';
import 'shipday.dart';
import 'staff_list.dart';
import 'suggestions_report.dart';
import 'takeout.dart';
import 'text_files.dart';
import 'texts.dart';
import 'timeclock.dart';
import 'today.dart';
import 'voids.dart';
import 'reservations.dart';
import 'waitlist.dart';
import 'waste.dart';
import 'words.dart';

part 'api/calls.dart';
part 'api/delivery.dart';
part 'api/floor.dart';
part 'api/guests.dart';
part 'api/kitchen.dart';
part 'api/menu.dart';
part 'api/online.dart';
part 'api/order.dart';
part 'api/orders.dart';
part 'api/printing.dart';
part 'api/refusals.dart';
part 'api/reports.dart';
part 'api/settings.dart';
part 'api/staff.dart';
part 'api/texts.dart';
part 'api/transport.dart';

/// Everything the app asks of its backends, as the one object the screens hold.
///
/// The calls are written in `lib/api/`, in a file for each part of the restaurant: `orders.dart`, `menu.dart`,
/// `floor.dart`, `kitchen.dart`, `printing.dart`, `staff.dart`, `guests.dart`, `delivery.dart`, `calls.dart`,
/// `texts.dart`, `online.dart`, `settings.dart` and `reports.dart`, each a mixin on [PosTransport]. A new call
/// goes into the file of its part, not here. `order.dart` holds what they hand back most: [Order], [Line],
/// [Payment].
///
/// How a call goes out is [PosTransport] (`transport.dart`): failover between addresses, which address the
/// terminal is on ([connection]), the read with nothing new, what is sent once, who is signed in, and no
/// plain http off the restaurant's own network.
///
/// What is left here needs the whole of it: the change feed and the guest display, which are handed this
/// object, and closing everything.
class PosApi extends PosTransport
    with
        _OrdersApi,
        _MenuApi,
        _FloorApi,
        _KitchenApi,
        _PrintingApi,
        _StaffApi,
        _GuestsApi,
        _DeliveryApi,
        _CallsApi,
        _TextsApi,
        _OnlineApi,
        _SettingsApi,
        _ReportsApi {
  /// [clock] is the time the asking of the backends ahead is paced by ([probeEvery]); a test moves it.
  /// [random] spreads the change feed's waits ([LiveFeed]); a test fixes it.
  PosApi(
    super.settings, {
    super.client,
    super.timeout,
    super.cache,
    super.clock,
    super.random,
    super.encrypted,
    super.learnAuthority,
  });

  /// [PosTransport.probeEvery], under the name it always had: what is static is handed to nothing that
  /// extends a class, and the app and its tests name these three through `PosApi`.
  static const probeEvery = PosTransport.probeEvery;

  /// [PosTransport.failbackAfter].
  static const failbackAfter = PosTransport.failbackAfter;

  /// [PosTransport.neverReached].
  @visibleForTesting
  static bool neverReached(Object err, {bool? apple}) => PosTransport.neverReached(err, apple: apple);

  /// The hub's change feed: what tells the screens that an order, the menu or a setting changed, so they
  /// need not ask every two seconds. Not live until `start`ed (the app does, a test need not), and a screen
  /// under a feed that is not live polls as it always did.
  LiveFeed get live => _live ??= LiveFeed(this, random: random);
  LiveFeed? _live;

  /// What this screen has open, told to the hub for a guest display linked to it (docs/guest-display.md).
  /// Nothing is said until it is started: the app does, a test need not.
  Showing get showing => _showing ??= Showing(this);
  Showing? _showing;

  /// A dish's sizes and choices ([_MenuApi.item]), from what this screen read since the menu last changed when it
  /// has the dish ([ItemsSeen]): a dish tapped before opens with nothing asked of the hub. Any other is asked for,
  /// and comes as this device saved it with the menu ([_itemSaved]) where the hub takes longer than a tap waits
  /// ([tapPatience]): what the hub says then is what the next tap has (docs/taps-do-not-wait.md).
  @override
  Future<ItemDetail> item(String itemId, {String? entryId, String locale = 'en'}) {
    final seen = _itemsSeen ??= ItemsSeen(live);
    final had = seen.of(itemId, entryId: entryId, locale: locale);
    if (had != null) return Future.value(had);
    final asked = super.item(itemId, entryId: entryId, locale: locale).then((detail) {
      // What a lost call hands over is this device's own copy: the next tap asks again.
      if (identical(detail, _itemHeld(itemId, entryId, locale))) {
        seen.keep(itemId, detail, entryId: entryId, locale: locale);
      }
      return detail;
    });
    return PosTransport.soonest(asked, () => _itemSaved(itemId, entryId, locale));
  }

  ItemsSeen? _itemsSeen;

  /// The most bags one asking prints labels for: the hub's own most (`BAGS_MOST`).
  static const bagsMost = 24;

  void dispose() {
    _disposed = true;
    _warming?.cancel();
    _itemsSeen?.dispose();
    _showing?.dispose();
    _live?.dispose();
    _client.close(); // closes the client the app was given
    connection.dispose();
    powers.dispose();
    hubMachine.dispose();
  }
}
