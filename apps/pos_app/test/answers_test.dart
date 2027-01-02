// The app can read what the hub says it answers (docs/answers.md).
//
// The hub declares the shape of its main answers (`backend/src/pos/api/answers/`), and its own tests hold it
// to them. `test/answers.json` is those declarations, written out by the hub's tests
// (`backend/tests/contract/test_answers.py`); it changes when a declared answer does, and then this test
// runs. For each answer the app reads, an answer is made up from its declaration and given to the model
// that reads it, twice:
//
// - whole: every key there, nothing null. The model reads it without failing, and asks for no key the
//   declaration does not name. A key the hub renamed or dropped is one the app still asks for: it fails
//   here, and not as a blank on a tablet.
// - bare: only the keys the hub always sends, and null wherever it may say null. The model reads that
//   without failing too.
//
// A key the app asks for on purpose where the declaration names none (an older hub sent it, or one model
// reads two answers) is listed in [unnamed], with why.

import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/address_list.dart';
import 'package:pos_app/address_parts.dart';
import 'package:pos_app/allergies.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/bag.dart';
import 'package:pos_app/calls.dart';
import 'package:pos_app/cent_rounding.dart';
import 'package:pos_app/check_history.dart';
import 'package:pos_app/contests.dart';
import 'package:pos_app/coursing.dart';
import 'package:pos_app/customers.dart';
import 'package:pos_app/day_report.dart';
import 'package:pos_app/delivery_fee.dart';
import 'package:pos_app/desk_phone.dart';
import 'package:pos_app/dishes_report.dart';
import 'package:pos_app/drive_lookups.dart';
import 'package:pos_app/enrolled_screens.dart';
import 'package:pos_app/faces.dart';
import 'package:pos_app/floor.dart';
import 'package:pos_app/food_cost_aim.dart';
import 'package:pos_app/guest_display.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/hub_keys.dart';
import 'package:pos_app/hub_machine.dart';
import 'package:pos_app/kitchen_notes.dart';
import 'package:pos_app/kitchen_screen.dart';
import 'package:pos_app/kitchen_times.dart';
import 'package:pos_app/left_open.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/menu_admin.dart';
import 'package:pos_app/menu_history.dart';
import 'package:pos_app/online_orders.dart';
import 'package:pos_app/orders_ahead.dart';
import 'package:pos_app/paid_checks.dart';
import 'package:pos_app/party_text.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/phone_list.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/powers.dart';
import 'package:pos_app/prep_list.dart';
import 'package:pos_app/price_changes.dart';
import 'package:pos_app/prices_ahead.dart';
import 'package:pos_app/pricing.dart';
import 'package:pos_app/print_layouts.dart';
import 'package:pos_app/print_log.dart';
import 'package:pos_app/printers.dart';
import 'package:pos_app/reservations.dart';
import 'package:pos_app/restaurant.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/runs.dart';
import 'package:pos_app/sales_report.dart';
import 'package:pos_app/seated.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/shift_notes.dart';
import 'package:pos_app/shipday.dart';
import 'package:pos_app/staff_list.dart';
import 'package:pos_app/suggestions_report.dart';
import 'package:pos_app/takeout.dart';
import 'package:pos_app/text_files.dart';
import 'package:pos_app/texts.dart';
import 'package:pos_app/timeclock.dart';
import 'package:pos_app/today.dart';
import 'package:pos_app/voids.dart';
import 'package:pos_app/waitlist.dart';
import 'package:pos_app/waste.dart';

final Map<String, dynamic> _file = jsonDecode(File('test/answers.json').readAsStringSync()) as Map<String, dynamic>;
final Map<String, dynamic> _schemas = _file['schemas'] as Map<String, dynamic>;
final Map<String, dynamic> _calls = _file['calls'] as Map<String, dynamic>;

/// The model that reads each declared answer, by the answer's name in the hub's declarations.
final Map<String, void Function(Map<String, dynamic>)> readers = {
  'AddressListKept': AddressListSetting.fromJson,
  'AddressListTried': AddressListTry.fromJson,
  'AddressParts': AddressParts.of,
  'AddressesSuggested': AddressSuggestions.fromJson,
  'Adjustments': AdjustmentsReport.fromJson,
  'AllergenNamed': Allergen.fromJson,
  'AnsweredCall': _answeredCall,
  'Appended': AppendResult.fromJson,
  'BackOfficeSession': BackOffice.fromJson,
  'BagKept': BagQuestion.fromJson,
  'BillKept': BillSettings.fromJson,
  'BookingChanged': Book.fromJson,
  'CallStanding': CallOnHub.fromJson,
  'CallerBooking': Booking.fromJson,
  'CentRoundingKept': CentRounding.fromJson,
  'Check': Check.fromJson,
  'ClockReport': ClockReport.fromJson,
  'ClockShift': ClockShift.fromJson,
  'ClockStanding': ClockStand.fromJson,
  'ContestBoard': Contest.fromJson,
  'ContestsKept': ContestList.fromJson,
  'CoursingKept': Coursing.fromJson,
  'CustomerCard': CustomerCard.fromJson,
  'CustomerText': TextMessage.fromJson,
  'DayBook': Book.fromJson,
  'DayReport': DayReport.fromJson,
  'DeliveryFeeKept': DeliveryFees.fromJson,
  'DeskPhonesKept': DeskPhoneLinks.fromJson,
  'Dish': ItemDetail.fromJson,
  'DishOnMenu': ItemDetail.fromJson,
  'DishesSold': DishesReport.fromJson,
  'DistanceFound': FeeLookup.fromJson,
  'DriveLookupsKept': DriveLookups.fromJson,
  'EightySixed': BoardRow.fromJson,
  'FaceSample': EnrollStep.fromJson,
  'FaceSeen': FaceFrame.fromJson,
  'FacesNow': FaceStatus.fromJson,
  'Floor': FloorPlan.fromJson,
  'FloorPlanKept': FloorPlanEdit.fromJson,
  'FoodCostKept': FoodCostAim.fromJson,
  'FoodCostWeeks': FoodCostWeeks.fromJson,
  'GuestClosely': GuestDetail.fromJson,
  'GuestDisplay': GuestDisplay.fromJson,
  'GuestDisplayKept': GuestDisplayRules.fromJson,
  'GuestKept': GuestKept.fromJson,
  'Guests': GuestsReport.fromJson,
  'GuestsCheck': PaidCheck.fromJson,
  'History': _historyInWords,
  'HubKeysNow': HubKeys.fromJson,
  'MachineNow': HubMachine.fromJson,
  'JobToCarry': PrintJob.fromJson,
  'KitchenNotesKept': KitchenNotes.fromJson,
  'KitchenPass': KitchenBoard.fromJson,
  'KitchenScreen': KitchenBoard.fromJson,
  'KitchenScreensKept': KitchenMinutes.fromJson,
  'KitchenTimes': KitchenTimes.fromJson,
  'LayoutLogoKept': LayoutLogo.fromJson,
  'LayoutPreviewed': _paperPages,
  'LeftOpen': LeftOpen.fromJson,
  'LeftOpenClosed': LeftOpenClosed.fromJson,
  'ListedOrder': Order.fromJson,
  'LiveDriveKept': LiveDrive.fromJson,
  'LogEntry': LogEntry.fromJson,
  'Logbook': Logbook.fromJson,
  'MenuHistory': MenuHistory.fromJson,
  'MenuRead': MenuCatalog.fromJson,
  'MyContests': MyContests.fromJson,
  'Note': ShiftNote.fromJson,
  'NotesBoard': NotesBoard.fromJson,
  'NotesUp': MyNotes.fromJson,
  'NumbersMatched': PhoneMatches.fromJson,
  'OnlineAccountAdded': HubKeys.fromJson,
  'OnlineAsked': OnlineAsked.fromJson,
  'OnlineStatus': OnlineStatus.fromJson,
  'OpenMenu': Menu.fromJson,
  'Order': Order.fromJson,
  'OrderCalls': OrderCalls.fromJson,
  'Orders': OrderList.fromJson,
  'OrdersAhead': OrdersAhead.fromJson,
  'PartyChanged': Waitlist.fromJson,
  'PartyTexted': PartyTexted.fromJson,
  'PbxExtension': PbxExtension.fromJson,
  'PbxLink': PbxLink.fromJson,
  'PointsByHand': HandChanges.fromJson,
  'PointsKept': PointsRules.fromJson,
  'PowersKept': Powers.fromJson,
  'PrepList': PrepList.fromJson,
  'PresenceKept': HandsFree.fromJson,
  'PriceChanges': PriceChanges.fromJson,
  'PricesAddedAhead': PricesAhead.fromJson,
  'PricesAhead': PricesAhead.fromJson,
  'PricesAheadChanged': PricesAhead.fromJson,
  'PricesAheadNamed': PricesAhead.fromJson,
  'PricesEndedNow': PricesAhead.fromJson,
  'PricesKeptAhead': PricesAhead.fromJson,
  'PricesPutBack': PutBack.fromJson,
  'PricesStartedNow': PricesAhead.fromJson,
  'PricesTakenBack': PricesAhead.fromJson,
  'Priced': Priced.fromJson,
  'PricingRulesNow': PricingRules.fromJson,
  'PrintLayoutsKept': PrintLayoutsSettings.fromJson,
  'PrintLogPage': PrintLogPage.fromJson,
  'PrintLogged': PrintEntry.fromJson,
  'PrintWithPaper': PrintPaper.fromJson,
  'PrinterIdentity': FoundPrinter.fromJson,
  'PrintersKept': PrinterSettings.fromJson,
  'QuotesKept': Quotes.fromJson,
  'RestaurantKept': RestaurantDetails.fromJson,
  'Roster': Roster.fromJson,
  'Runs': RunsReport.fromJson,
  'Sales': SalesReport.fromJson,
  'SalesSheet': SalesSheet.fromJson,
  'SameAgain': Again.fromJson,
  'ScreenEnrolled': ScreenKey.fromJson,
  'ScreenRow': EnrolledScreen.fromJson,
  'ScreenStanding': ScreenStanding.fromJson,
  'ScreensNow': EnrolledScreens.fromJson,
  'Seated': TableGuests.fromJson,
  'ShipdayAsked': ShipdayAsked.fromJson,
  'ShipdayDeliveries': ShipdayBoard.fromJson,
  'ShipdayDone': ShipdayChanged.fromJson,
  'ShipdayKept': ShipdaySetting.fromJson,
  'ShipdayReadied': ShipdayChanged.fromJson,
  'ShipdaySend': ShipdaySent.fromJson,
  'ShipdayTried': HubKeys.fromJson,
  'SignedIn': SignedIn.fromJson,
  'Spendable': SpendOffer.fromJson,
  'StaffAdded': StaffList.fromJson,
  'StaffEnrolled': StaffEntry.fromJson,
  'StaffListNow': StaffList.fromJson,
  'StationsPrinting': StationList.fromJson,
  'SuggestionsTaken': SuggestionsReport.fromJson,
  'TableTimers': TableTimers.fromJson,
  'TagsOffered': TagBox.fromJson,
  'TextCard': TextCard.fromJson,
  'TextLink': LinkPreview.fromJson,
  'TextPreviewsKept': TextPreviews.fromJson,
  'TextThreads': TextInbox.fromJson,
  'TextTried': HubKeys.fromJson,
  'TextsUnread': TextsUnread.fromJson,
  'TextsWayTried': HubKeys.fromJson,
  'TextsWith': TextPage.fromJson,
  'TicketSkipsKept': TicketSkips.fromJson,
  'TicketsKept': TicketWords.fromJson,
  'TimeClockKept': ClockSetting.fromJson,
  'Today': TodayReport.fromJson,
  'Tonight': Waitlist.fromJson,
  'VoidsKept': VoidRules.fromJson,
  'WaitSuggestions': WaitSuggestions.fromJson,
  'WasteDay': WasteDay.fromJson,
  'WasteEntry': WasteEntry.fromJson,
  'WasteReasonsKept': WasteReasons.fromJson,
  'WasteReport': WasteReport.fromJson,
  'WayInTried': HubKeys.fromJson,
};

/// A check's history is read in two steps: the model keeps each step as the hub said it, and the screen
/// reads what comes with each kind by name when it words the step. Both are done here, so every kind of
/// step the hub declares is read as the screen reads it.
void _historyInWords(Map<String, dynamic> json) {
  for (final step in CheckHistory.fromJson(json).steps) {
    wordsOf(step, time: (ms) => '$ms');
  }
}

/// A call picked up on a desk phone, read against this device's clock as the screen that pops it does.
void _answeredCall(Map<String, dynamic> json) => DeskPhoneCall.fromJson(json, now: DateTime(2026, 11, 16, 18));

/// A layout's preview is read where it is asked, step by step, as a print's paper is.
void _paperPages(Map<String, dynamic> json) {
  for (final page in json['pages'] as List) {
    for (final step in page as List) {
      PaperStep.fromJson((step as Map).cast<String, dynamic>());
    }
  }
}

/// What an answer is about: its lists (and tables by a key) without which the page it fills would say that there is
/// nothing, "no reservations" or "no tickets", where the truth is that nobody knows, and a page of settings would
/// send back nothing in place of what stands. The model that reads the answer throws where one of them is gone or is
/// something else, and the page says that it could not be read (docs/hub-reliability.md, "An answer this app does not
/// know"). A list that came to an answer later is not one of them: a hub from before it leaves it out.
const Map<String, List<String>> own = {
  'Adjustments': ['discounts'],
  'Appended': ['accepted'],
  'BagKept': ['choices'],
  'BillKept': ['header', 'footer'],
  'BookingChanged': ['booked'],
  'Check': ['lines'],
  'ClockReport': ['people', 'shifts'],
  'ClockStanding': ['staff'],
  'ContestsKept': ['contests'],
  'DayBook': ['booked'],
  'DayReport': ['sales', 'money'],
  'DeliveryFeeKept': ['bands'],
  'DeskPhonesKept': ['links'],
  'Dish': ['variants', 'groups'],
  'DishOnMenu': ['variants', 'groups'],
  'DishesSold': ['span', 'dishes'],
  'DriveLookupsKept': ['distance', 'traffic'],
  'Floor': ['rooms', 'tables', 'status'],
  'FloorPlanKept': ['rooms', 'tables'],
  'FoodCostWeeks': ['weeks'],
  'GuestClosely': ['guest', 'latest'],
  'Guests': ['totals', 'guests'],
  'History': ['order', 'steps'],
  'HubKeysNow': ['keys'],
  'KitchenNotesKept': ['notes'],
  'KitchenPass': ['tickets'],
  'KitchenScreen': ['tickets'],
  'KitchenTimes': ['span'],
  'LayoutPreviewed': ['pages'],
  'LeftOpen': ['days'],
  'ListedOrder': ['fields', 'lines', 'payments'],
  'Logbook': ['entries'],
  'MachineNow': ['trouble'],
  'MenuHistory': ['saves'],
  'MenuRead': ['catalog'],
  'MyContests': ['contests'],
  'NotesBoard': ['notes'],
  'NotesUp': ['notes'],
  'OnlineAccountAdded': ['keys'],
  'OnlineStatus': ['today', 'trouble'],
  'OpenMenu': ['sections'],
  'Order': ['fields', 'lines', 'payments'],
  'OrderCalls': ['calls'],
  'OrdersAhead': ['days'],
  'PartyChanged': ['waiting'],
  'PartyTexted': ['waiting'],
  'PointsByHand': ['changes'],
  'PowersKept': ['roles'],
  'PrepList': ['orders', 'stations'],
  'PriceChanges': ['saves'],
  'Priced': ['problems'],
  'PricesAddedAhead': ['waiting'],
  'PricesAhead': ['waiting'],
  'PricesAheadChanged': ['waiting'],
  'PricesAheadNamed': ['waiting'],
  'PricesEndedNow': ['waiting'],
  'PricesKeptAhead': ['waiting'],
  'PricesPutBack': ['saves'],
  'PricesStartedNow': ['waiting'],
  'PricesTakenBack': ['waiting'],
  'PricingRulesNow': ['discounts', 'charges'],
  'PrintLayoutsKept': ['profiles'],
  'PrintLogPage': ['prints'],
  'PrintWithPaper': ['pages'],
  'PrintersKept': ['printers'],
  'QuotesKept': ['minutes'],
  'RestaurantKept': ['address', 'hours'],
  'Roster': ['staff'],
  'Runs': ['drivers'],
  'Sales': ['span'],
  'SalesSheet': ['columns', 'rows', 'total'],
  'SameAgain': ['lines', 'missing'],
  'ScreensNow': ['screens'],
  'ShipdayDeliveries': ['orders'],
  'ShipdayTried': ['keys'],
  'StaffAdded': ['staff'],
  'StaffListNow': ['staff'],
  'StationsPrinting': ['stations'],
  'SuggestionsTaken': ['dishes', 'staff'],
  'TableTimers': ['stages'],
  'TagsOffered': ['tags'],
  'TextThreads': ['threads'],
  'TextTried': ['keys'],
  'TextsWayTried': ['keys'],
  'TextsWith': ['texts'],
  'TicketSkipsKept': ['screens'],
  'Today': ['day'],
  'Tonight': ['waiting'],
  'VoidsKept': ['reasons'],
  'WasteDay': ['total', 'entries', 'reasons'],
  'WasteReasonsKept': ['reasons'],
  'WasteReport': ['total', 'days', 'reasons', 'dishes'],
  'WayInTried': ['keys'],
};

/// The other answers that hold a list or a table the hub always sends, and why the app reads one without it.
const Map<String, String> readWithout = {
  'AddressListKept': 'a hub from before there were several map services names none, and stands for Google alone',
  'AddressesSuggested': _aHelp,
  'BackOfficeSession': 'a hub from before the table of who may do what says no powers',
  'CallStanding': 'a hub from before the desk phones says only how the call stands',
  'CallerBooking': _aRow,
  'CentRoundingKept': 'a hub that lists no rules takes every one that the app knows',
  'ClockShift': _aRow,
  'ContestBoard': 'somebody who only sees their own place is told no others',
  'CoursingKept': 'a hub from before the courses had names has the standard four',
  'CustomerCard': _aRow,
  'CustomerText': _aRow,
  'FoodCostKept': 'a hub from before a category and a dish could have an aim of their own says one for all',
  'GuestDisplay': 'the lines over the total: with none the guest still sees the check',
  'GuestDisplayKept': 'the model reads what one screen has of its own too, which says only what differs there',
  'GuestKept': _aRow,
  'GuestsCheck': _aRow,
  'JobToCarry': 'the other addresses of a printer: with none the paper goes to the first',
  'NumbersMatched': _aHelp,
  'OnlineAsked': 'how the online orders stand comes along with what the press did, and is read by itself too',
  'PointsKept': 'each kind of points came with a hub of its own, and a hub from before says nothing of it',
  'PrintLogged': _aRow,
  'PrinterIdentity': 'a hub from before a printer was listened to says nothing of what it heard',
  'Seated': 'a hub from before the names of a table\'s party says its tags alone',
  'ShipdayAsked': _theBoardComesAlong,
  'ShipdayDone': _theBoardComesAlong,
  'ShipdayKept': 'a hub from before the pickup details says nothing of them',
  'ShipdayReadied': _theBoardComesAlong,
  'ShipdaySend': _theBoardComesAlong,
  'SignedIn': 'a hub from before a person\'s own settings says none, and the usual ones stand',
  'Spendable': 'a hub from before the points for a dish says nothing of them',
  'StaffEnrolled': _aRow,
  'WaitSuggestions': 'a help to who seats: with none the time is typed',
};

const _aHelp = 'a list under a box while somebody types, and no more: with none it is typed to the end';

const _aRow =
    'one row of a list, or what is said of one person: the mark or the line that comes from this list is left out, and '
    'the row is there';

const _theBoardComesAlong =
    'the deliveries as they stand come along with what the press did, and are read by themselves too';

/// For each call that declares its answer: the answers of [readers] that hold what the app reads of it.
/// Where the call's own answer is a wrapper (`{orders: [...], cursor}`), the things inside it are named.
/// A call the app never makes has none, and says so; so does one whose answer the app reads with no model
/// of its own, a word or a list picked out where it is asked for.
const Map<String, List<String>> reads = {
  'POST /addresses/suggest': ['AddressesSuggested'],
  'POST /addresses/whole': ['AddressParts'], // the parts, where the service said them
  'GET /admin/menu': ['MenuRead'],
  'GET /admin/menu/audit': [], // for an app from before the one after it
  'GET /admin/menu/history': ['MenuHistory'],
  'GET /admin/menu/price-changes': ['PriceChanges'],
  'POST /admin/menu/price-changes/print': [], // read where it is asked: the printer that took it
  'POST /admin/menu/price-changes/{save}/back': ['PricesPutBack'], // the list from then on, and how many
  'GET /admin/menu/prices-ahead': ['PricesAhead'],
  'POST /admin/menu/prices-ahead': ['PricesKeptAhead'], // the sets that wait now, the one kept among them
  'DELETE /admin/menu/prices-ahead/{set_id}': ['PricesTakenBack'], // the sets that still wait
  'PUT /admin/menu/prices-ahead/{set_id}': ['PricesAheadChanged'], // the sets that wait, the changed one among them
  'PUT /admin/menu/prices-ahead/{set_id}/name': ['PricesAheadNamed'], // the sets, the named one among them
  'POST /admin/menu/prices-ahead/{set_id}/now': ['PricesEndedNow'], // the sets that still wait, and what ran
  'POST /admin/menu/prices-ahead/{set_id}/prices': [
    'PricesAddedAhead',
  ], // the sets that wait, the one added to among them
  'POST /admin/menu/prices-ahead/{set_id}/start': ['PricesStartedNow'], // the sets that wait now, and what ran
  'POST /admin/menu/prices-ahead/print': [], // read where it is asked: the printer that took it
  'POST /admin/menu/changes': [], // read where it is asked: what the checks warn of
  'POST /admin/menu/workbook': [], // the app never asks: a spreadsheet is sent from a browser
  'POST /admin/session': ['BackOfficeSession'],
  'GET /admin/staff': ['StaffEnrolled'], // each person of the list
  'DELETE /admin/staff/{staff_id}/face': [], // read where it is asked: how many were forgotten
  'POST /admin/staff/{staff_id}/face/samples': ['FaceSample'],
  'DELETE /admin/staff/{staff_id}/tag': [], // read where it is asked: how many were forgotten
  'PUT /admin/staff/{staff_id}/tag': [], // read where it is asked: the tag's last characters
  'POST /approvals': [], // read where it is asked: the approval
  'GET /contests': ['MyContests'],
  'GET /customers/lookup': ['CustomerCard'],
  'POST /customers/match': ['NumbersMatched'],
  'GET /customers/tags': [], // read where it is asked: the tags, and no more
  'PUT /customers/{phone}': [], // read where it is asked: the note as it was kept
  'GET /deliveries/runs': ['Runs'],
  'POST /delivery/distance': ['DistanceFound'],
  'GET /devices': [], // read where it is asked: each screen's name
  'GET /events/photos': [], // the app never asks: it asks for one picture, by the id a check's history names
  'POST /events/photos': [], // only whether the hub took it
  'GET /faces/status': ['FacesNow'],
  'GET /floor': ['Floor'],
  'POST /floor/turn': [], // read where it is asked: the turn
  'GET /guest-display': ['GuestDisplay'],
  'GET /guest-display/displays': [], // read where it is asked: each display's name, screen and rules
  'POST /guest-display/showing': [], // only whether the hub took it
  'POST /guest-display/tip': [], // only whether the hub took it: the display then reads again
  'GET /health': [], // only whether the hub answers
  'GET /hub/keys': ['HubKeysNow'],
  'GET /hub/machine': ['MachineNow'],
  'DELETE /hub/keys/{name}': ['HubKeysNow'],
  'PUT /hub/keys/{name}': ['HubKeysNow'],
  'POST /hub/online/accounts': ['OnlineAccountAdded'],
  'DELETE /hub/online/accounts/{account}': ['HubKeysNow'],
  'PUT /hub/online/accounts/{account}': ['HubKeysNow'],
  'PUT /hub/online/push/address': ['HubKeysNow'],
  'POST /hub/online/push/try': ['WayInTried'],
  'POST /hub/shipday/try': ['ShipdayTried'],
  'GET /hub/staff': ['StaffListNow'],
  'POST /hub/staff': ['StaffAdded'],
  'DELETE /hub/staff/{staff_id}': ['StaffListNow'],
  'PUT /hub/staff/{staff_id}': ['StaffListNow'],
  'POST /hub/texts/try': ['TextTried'],
  'DELETE /hub/texts/way': ['HubKeysNow'],
  'POST /hub/texts/way': ['HubKeysNow'],
  'POST /hub/texts/way/try': ['TextsWayTried'],
  'GET /kitchen/pass': ['KitchenPass'],
  'GET /kitchen/screen': ['KitchenScreen'],
  'GET /logbook': ['Logbook'],
  'POST /logbook': ['LogEntry'],
  'POST /logbook/{entry_id}/strike': ['LogEntry'],
  'GET /maps/status': [], // the app never asks: `hubctl maps status` reads it at the hub's own terminal
  'GET /menu': ['OpenMenu'],
  'GET /menu/86': ['EightySixed'], // each row of the board
  'POST /menu/86': [], // only whether the hub took it: the board is read again
  'GET /menu/allergens': ['AllergenNamed'], // each allergen of the list
  'GET /menu/items': ['DishOnMenu'], // each dish, kept for when no hub answers
  'GET /menu/items/{item_id}': ['Dish'],
  'POST /menu/price': ['Priced'],
  'GET /menu/revision': [], // read where it is asked: the revision
  'GET /menu/search': [], // the app never asks: it searches the menu it holds
  'GET /messages': [], // the app never asks: a manager reads them from the terminal
  'GET /notes': ['NotesUp'],
  'POST /notes': ['Note'],
  'GET /notes/board': ['NotesBoard'],
  'POST /notes/seen': ['NotesUp'],
  'DELETE /notes/{note_id}': [], // only whether the hub took it
  'PUT /notes/{note_id}': ['Note'],
  'POST /online/fetch': ['OnlineAsked'],
  'GET /online/orders/{ext_id}': [], // the app never asks: `hubctl online` shows it at the hub's own terminal
  'POST /online/push': [], // the app never asks: the website's service sends it
  'POST /online/seen': ['OnlineStatus'],
  'GET /online/status': ['OnlineStatus'],
  'GET /ops': [], // the app never asks: for a person looking into a fault
  'GET /orders': ['Orders', 'ListedOrder'], // the app asks for the brief list
  'GET /orders/ahead': ['OrdersAhead'],
  'GET /orders/ahead/prep': ['PrepList'],
  'POST /orders/ahead/prep/print': [], // read where it is asked: the printer that took it
  'GET /orders/last': ['Order'],
  'GET /orders/left-open': ['LeftOpen'],
  'POST /orders/left-open/close': ['LeftOpenClosed'],
  'GET /orders/{order_id}': ['Order'],
  'GET /orders/{order_id}/again': ['SameAgain'],
  'POST /orders/{order_id}/bag-labels': [], // read where it is asked: the printer that took them
  'POST /orders/{order_id}/bill': [], // read where it is asked: the printer that took it, and how many bills
  'GET /orders/{order_id}/calls': ['OrderCalls'],
  'GET /orders/{order_id}/check': ['Check'],
  'GET /orders/{order_id}/history': ['History'],
  'POST /orders/{order_id}/ops': ['Appended'],
  'POST /orders/{order_id}/pack-sheet': [], // read where it is asked: the printer that took it
  'POST /orders/{order_id}/payer': ['Seated'],
  'GET /orders/{order_id}/points': ['Spendable'],
  'GET /orders/{order_id}/seated': ['Seated'],
  'GET /orders/{order_id}/tags': [], // read where it is asked: the tags, and no more
  'GET /phones/answered': ['AnsweredCall'], // each call; the rest is read where it is asked
  'GET /phones/calls/{call_id}': ['CallStanding'],
  'GET /phones/extensions': ['PbxExtension'], // each extension of the list
  'GET /phones/recordings': [], // the app never asks: a person reads it at the hub's own terminal
  'GET /phones/status': ['PbxLink'],
  'GET /pricing/rules': ['PricingRulesNow'],
  'POST /print/bill-sample': [], // read where it is asked: the printer that took it
  'POST /print/discover': ['PrinterIdentity'], // each printer that was found
  'POST /print/identify': ['PrinterIdentity'],
  'GET /print/jobs': [], // the app never asks: for a person looking into a fault
  'POST /print/jobs/claim': ['JobToCarry'], // the job, where one waits
  'POST /print/jobs/{job_id}/done': [], // only whether the hub took it
  'POST /print/jobs/{job_id}/failed': [], // only whether the hub took it
  'POST /print/layouts/logo': ['LayoutLogoKept'],
  'POST /print/layouts/preview': ['LayoutPreviewed'],
  'POST /print/layouts/sample': [], // read where it is asked: the printer that took it
  'GET /print/log': ['PrintLogPage'],
  'GET /print/log/paper': ['PrintWithPaper'],
  'POST /print/log/reprint': ['PrintLogged'], // the new print
  'GET /print/printers': [], // read where it is asked: each printer's name and address
  'GET /print/stations': ['StationsPrinting'],
  'POST /print/test': [], // read where it is asked: how many demo tickets were queued
  'PUT /push/devices': [], // read where it is asked: whether the hub has a key to push with
  'DELETE /push/devices/{token}': [], // only whether the hub took it
  'GET /push/status': [], // read where it is asked: the screens that registered for notifications
  'POST /push/test': [], // read where it is asked: how many went, and why the first did not
  'GET /reports/adjustments': ['Adjustments'],
  'GET /reports/contests/{contest_id}': ['ContestBoard'],
  'GET /reports/day': ['DayReport'],
  'POST /reports/day/print': [], // read where it is asked: the printer that took it
  'GET /reports/dishes': ['DishesSold'],
  'GET /reports/dishes/weeks': ['FoodCostWeeks'],
  'GET /reports/guests': ['Guests'],
  'GET /reports/guests/payers': ['GuestsCheck'], // each check of the list
  'GET /reports/guests/payers/{order_id}': ['GuestsCheck'],
  'POST /reports/guests/payers/{order_id}': ['GuestsCheck'],
  'GET /reports/guests/points': ['PointsByHand'],
  'GET /reports/guests/tags': ['TagsOffered'],
  'GET /reports/guests/{phone}': ['GuestClosely'],
  'PUT /reports/guests/{phone}': ['GuestKept'],
  'POST /reports/guests/{phone}/points': ['GuestClosely'],
  'GET /reports/kitchen': ['KitchenTimes'],
  'GET /reports/sales': ['Sales'],
  'GET /reports/sales/sheet': ['SalesSheet'],
  'GET /reports/suggestions': ['SuggestionsTaken'],
  'GET /reports/today': ['Today'],
  'GET /reports/waste': ['WasteReport'],
  'GET /reservations': ['DayBook'],
  'POST /reservations': ['BookingChanged'],
  'GET /reservations/caller': ['CallerBooking'], // each table the number booked
  'PUT /reservations/{booking_id}': ['BookingChanged'],
  'POST /reservations/{booking_id}/arrived': ['BookingChanged'],
  'POST /reservations/{booking_id}/back': ['BookingChanged'],
  'POST /reservations/{booking_id}/cancel': ['BookingChanged'],
  'POST /reservations/{booking_id}/seat': ['BookingChanged'],
  'GET /screens': ['ScreensNow'],
  'POST /screens/enroll': ['ScreenEnrolled'], // and the hub's certificate, picked out where it is asked
  'GET /screens/me': ['ScreenStanding'],
  'GET /screens/rule': [], // the app never asks: the rules come with the list of screens
  'PUT /screens/rule': [], // read where it is asked: whether the rule is on
  'GET /screens/tls': [], // the app never asks: the certificate comes with how the screen stands
  'POST /screens/{screen_id}/revoke': ['ScreenRow'],
  'GET /settings/address_list': ['AddressListKept'],
  'PUT /settings/address_list': ['AddressListKept'],
  'POST /settings/address_list/try': ['AddressListTried'],
  'GET /settings/bag': ['BagKept'],
  'PUT /settings/bag': ['BagKept'],
  'GET /settings/bill': ['BillKept'],
  'PUT /settings/bill': ['BillKept'],
  'GET /settings/cent_rounding': ['CentRoundingKept'],
  'PUT /settings/cent_rounding': ['CentRoundingKept'],
  'GET /settings/contests': ['ContestsKept'],
  'PUT /settings/contests': ['ContestsKept'],
  'GET /settings/coursing': ['CoursingKept'],
  'PUT /settings/coursing': ['CoursingKept'],
  'GET /settings/delivery_fee': ['DeliveryFeeKept'],
  'PUT /settings/delivery_fee': ['DeliveryFeeKept'],
  'GET /settings/desk_phones': ['DeskPhonesKept'],
  'PUT /settings/desk_phones': ['DeskPhonesKept'],
  'GET /settings/drive_lookups': ['DriveLookupsKept'],
  'PUT /settings/drive_lookups': ['DriveLookupsKept'],
  'GET /settings/faces': [], // read where it is asked: whether it is on
  'PUT /settings/faces': [], // read where it is asked: whether it is on
  'DELETE /settings/floor_plan': ['FloorPlanKept'],
  'GET /settings/floor_plan': ['FloorPlanKept'],
  'PUT /settings/floor_plan': ['FloorPlanKept'],
  'GET /settings/food_cost': ['FoodCostKept'],
  'PUT /settings/food_cost': ['FoodCostKept'],
  'PUT /settings/food_cost/category': ['FoodCostKept'],
  'PUT /settings/food_cost/dish': ['FoodCostKept'],
  'GET /settings/guest_display': ['GuestDisplayKept'],
  'PUT /settings/guest_display': ['GuestDisplayKept'],
  'GET /settings/kitchen_notes': ['KitchenNotesKept'],
  'PUT /settings/kitchen_notes': ['KitchenNotesKept'],
  'GET /settings/kitchen_screens': ['KitchenScreensKept'],
  'PUT /settings/kitchen_screens': ['KitchenScreensKept'],
  'GET /settings/live_drive': ['LiveDriveKept'],
  'PUT /settings/live_drive': ['LiveDriveKept'],
  'GET /settings/pin_entry': [], // read where it is asked: whether it is on
  'PUT /settings/pin_entry': [], // read where it is asked: whether it is on
  'GET /settings/points': ['PointsKept'],
  'PUT /settings/points': ['PointsKept'],
  'GET /settings/powers': ['PowersKept'],
  'PUT /settings/powers': ['PowersKept'],
  'GET /settings/presence': ['PresenceKept'],
  'PUT /settings/presence': ['PresenceKept'],
  'GET /settings/print_layouts': ['PrintLayoutsKept'],
  'PUT /settings/print_layouts': ['PrintLayoutsKept'],
  'GET /settings/printers': ['PrintersKept'],
  'PUT /settings/printers': ['PrintersKept'],
  'GET /settings/quotes': ['QuotesKept'],
  'PUT /settings/quotes': ['QuotesKept'],
  'GET /settings/restaurant': ['RestaurantKept'],
  'PUT /settings/restaurant': ['RestaurantKept'],
  'PUT /settings/rush': ['QuotesKept'],
  'GET /settings/seats': [], // read where it is asked: whether it is on
  'PUT /settings/seats': [], // read where it is asked: whether it is on
  'GET /settings/shipday': ['ShipdayKept'],
  'PUT /settings/shipday': ['ShipdayKept'],
  'GET /settings/table_timers': ['TableTimers'],
  'PUT /settings/table_timers': ['TableTimers'],
  'GET /settings/text_previews': ['TextPreviewsKept'],
  'PUT /settings/text_previews': ['TextPreviewsKept'],
  'GET /settings/ticket_skips': ['TicketSkipsKept'],
  'PUT /settings/ticket_skips': ['TicketSkipsKept'],
  'GET /settings/tickets': ['TicketsKept'],
  'PUT /settings/tickets': ['TicketsKept'],
  'GET /settings/time_clock': ['TimeClockKept'],
  'PUT /settings/time_clock': ['TimeClockKept'],
  'GET /settings/voids': ['VoidsKept'],
  'PUT /settings/voids': ['VoidsKept'],
  'GET /settings/waste': ['WasteReasonsKept'],
  'PUT /settings/waste': ['WasteReasonsKept'],
  'GET /shipday': ['ShipdayDeliveries'],
  'POST /shipday/ask': ['ShipdayAsked'],
  'POST /shipday/orders/{order_id}/driver': ['ShipdayDone'],
  'POST /shipday/orders/{order_id}/driver/back': ['ShipdayDone'],
  'POST /shipday/orders/{order_id}/ready': ['ShipdayReadied'],
  'POST /shipday/orders/{order_id}/status': ['ShipdayDone'],
  'POST /shipday/send': ['ShipdaySend'],
  'POST /signin': ['SignedIn'],
  'POST /signin/face': ['FaceSeen'],
  'GET /staff': ['Roster'],
  'GET /staff/{staff_id}/preferences': [], // the app never asks: they come with a sign-in
  'PUT /staff/{staff_id}/preferences': [], // only whether the hub took it
  'GET /texts': ['TextThreads'],
  'GET /texts/card/{text_id}/{n}': ['TextCard'],
  'GET /texts/link/{text_id}/{n}': ['TextLink'],
  'GET /texts/unread': ['TextsUnread'],
  'GET /texts/with/{number}': ['TextsWith'],
  'POST /texts/with/{number}': ['CustomerText'],
  'POST /texts/with/{number}/read': [], // only whether the hub took it
  'POST /timeclock/punch': ['ClockStanding'],
  'GET /timeclock/report': ['ClockReport'],
  'POST /timeclock/shifts': ['ClockShift'],
  'DELETE /timeclock/shifts/{shift_id}': ['ClockShift'],
  'PUT /timeclock/shifts/{shift_id}': ['ClockShift'],
  'GET /waitlist': ['Tonight'],
  'POST /waitlist': ['PartyChanged'],
  'GET /waitlist/suggest': ['WaitSuggestions'],
  'PUT /waitlist/{party_id}': ['PartyChanged'],
  'POST /waitlist/{party_id}/back': ['PartyChanged'],
  'POST /waitlist/{party_id}/called': ['PartyChanged'],
  'POST /waitlist/{party_id}/left': ['PartyChanged'],
  'POST /waitlist/{party_id}/seat': ['PartyChanged'],
  'POST /waitlist/{party_id}/text': ['PartyTexted'],
  'GET /waste': ['WasteDay'],
  'POST /waste': ['WasteEntry'],
  'POST /waste/{entry_id}/strike': ['WasteEntry'],
};

/// Keys the app asks for where the hub's declaration names none, each with why it asks. A new line here is
/// a decision, not a way to get the test to pass; a line the app no longer asks for fails too.
final Map<String, String> unnamed = {
  for (final by in ['by_reason', 'by_staff', 'by_approver']) 'Adjustments.$by[].count': _alsoCounted,
  for (final key in ['clash', 'back_due', 'first_due']) 'CallerBooking.$key': _alsoInTheBook,
  'Check.tax_table.rates[].amount': _alsoTaxLine,
  // a shift wherever an answer holds one without its log
  for (final shift in ['ClockShift', 'ClockReport.on_now[]', 'ClockStanding.shift', 'ClockStanding.unended'])
    '$shift.log': _alsoWithItsLog,
  'ContestBoard.me': _alsoOwnScreen,
  'ContestBoard.takes_part': _alsoOwnScreen,
  for (final key in ['me', 'takes_part', 'of', 'front', 'standings', 'total', 'others'])
    'ContestsKept.contests[].$key': _alsoStanding,
  'DayBook.booking': _alsoTheChange,
  // the day's report, alone and as Today holds the day that is running
  for (final day in ['DayReport', 'Today.day']) ...{
    for (final split in _notOfEverySplit.entries)
      for (final key in split.value) '$day.${split.key}[].$key': _alsoEverySplit,
    for (final list in ['open', 'unpaid', 'paid_over', 'tax_exempt.checks']) '$day.$list[].day': _alsoEarlier,
    for (final list in ['open', 'earlier', 'paid_over', 'tax_exempt.checks']) '$day.$list[].closed_with': _alsoUnpaid,
    for (final list in ['open', 'unpaid', 'earlier', 'tax_exempt.checks']) '$day.$list[].over': _alsoPaidOver,
  },
  // a check that was left open is read as one of the day's report
  'LeftOpen.days[].orders[].day': _alsoEarlier,
  'LeftOpen.days[].orders[].closed_with': _alsoUnpaid,
  'LeftOpen.days[].orders[].over': _alsoPaidOver,
  for (final key in ['opened_ms', 'due', 'seated']) 'Orders.orders[].$key': _alsoBrief,
  'DayReport.clock.net_per_hour': _alsoTodaysClock,
  // a span of sales: the two the sales report holds, and the week-ago one of Today
  for (final span in ['Sales.span', 'Sales.before', 'Today.before']) ...{
    for (final split in _notOfEverySplit.entries)
      if (split.key != 'staff')
        for (final key in split.value) '$span.${split.key}[].$key': _alsoEverySplit,
    '$span.tax_exempt.checks': _alsoTheDaysExempt,
  },
  // a list of dishes sold: the report's own, and each week's of the food cost week after week
  for (final list in ['DishesSold', 'FoodCostWeeks.weeks[]'])
    for (final rows in _notOfEveryRow.entries)
      for (final key in rows.value) '$list.${rows.key}.$key': _alsoEveryRow,
  'FoodCostWeeks.weeks[].max_days': _alsoTheList,
  'FoodCostWeeks.weeks[].now_ms': _alsoTheList,
  for (final key in ['courses', 'timers', 'moves', 'holds', 'turn', 'seated']) 'FloorPlanKept.$key': _alsoTheFloor,
  'Floor.seated.*[].size': _alsoWholeParty,
  'Floor.seated.*[].note': _alsoWholeParty,
  'Floor.seated.*[].from': _alsoWholeParty,
  'Floor.seated.*[].key': _alsoWholeParty,
  'Floor.seated.*[].listed': _alsoWholeParty,
  'Floor.seated.*[].pays': _alsoWholeParty,
  'Floor.seated.*[].points': _alsoWholeParty,
  'Floor.seated.*[].back_due': _alsoWholeParty,
  'Floor.seated.*[].first_due': _alsoWholeParty,
  'GuestDisplayKept.devices.*.devices': _alsoTheLocation,
  for (final key in _onlyTheSetting) 'Guests.points.$key': _alsoTheSetting,
  // the page Keys and connections, as each of its calls answers it
  for (final page in _notOfEveryPage.entries)
    for (final key in page.value) '${page.key}.$key': _alsoEveryTry,
  'KitchenScreen.pass': _alsoPass,
  'KitchenScreen.tickets[].lines[].cooks': _alsoPass,
  'KitchenScreen.recent[].lines[].cooks': _alsoPass,
  // the kitchen's times: a row of every list of the span, and the days before with no list at all
  for (final rows in _notOfEveryTime.entries)
    for (final key in rows.value) 'KitchenTimes.span.${rows.key}[].$key': _alsoEveryTime,
  for (final list in ['stations', 'silent', 'hours', 'days', 'dishes', 'slowest'])
    'KitchenTimes.before.$list': _alsoTheSpan,
  'ListedOrder.lines.*.request': _alsoWhole,
  'ListedOrder.lines.*.priced': _alsoWhole,
  'ListedOrder.lines.*.kitchen': _alsoWhole,
  'MyContests.contests[].total': _alsoWholeBoard,
  'MyContests.contests[].others': _alsoWholeBoard,
  // a note: as it was written, as one person is shown it, and up on the manager's board or come down
  for (final note in _notOfEveryNote.entries)
    for (final key in note.value) '${note.key}.$key': _alsoEveryNote,
  'Order.opened_ms': _alsoBrief,
  'Order.due': _alsoBrief,
  'Order.seated': _alsoBrief,
  'PointsByHand.changes[].until': _alsoOwnChanges,
  for (final answer in ['PricesAddedAhead', 'PricesAheadChanged', 'PricesKeptAhead', 'PricesTakenBack'])
    for (final key in ['kinds', 'ran', 'revision']) '$answer.$key': _alsoWhatRan,
  // a price of a set that waits or that ran, in each answer that lists such sets
  for (final (sets, answers) in [
    (
      'waiting',
      [
        ...['PricesAddedAhead', 'PricesAhead', 'PricesAheadChanged', 'PricesAheadNamed'],
        ...['PricesEndedNow', 'PricesKeptAhead', 'PricesStartedNow', 'PricesTakenBack'],
      ],
    ),
    ('ran', ['PricesAhead', 'PricesAheadNamed', 'PricesEndedNow', 'PricesStartedNow']),
  ])
    for (final answer in answers)
      for (final lines in ['sizes', 'options'])
        for (final key in ['has', 'back']) '$answer.$sets[].$lines[].$key': _alsoWhatWasSaved,
  // a layout's elements, the kept ones and the ones the hub came with: what stands inside a row or a box
  for (final profiles in ['profiles', 'defaults']) ...{
    for (final key in _ofARow) 'PrintLayoutsKept.$profiles[].elements[].cells[].elements[].$key': _alsoAnywhere,
    for (final key in _ofABox) 'PrintLayoutsKept.$profiles[].elements[].elements[].$key': _alsoAnywhere,
    for (final inside in ['cells[].elements[].elements[]', 'elements[].cells[].elements[]'])
      for (final key in [..._ofARow, ..._ofABox, 'collapse_empty', 'padding'])
        'PrintLayoutsKept.$profiles[].elements[].$inside.$key': _alsoAnywhere,
  },
  // a paper's steps, a layout's preview and a print's own: what stands in a box or in a column of a grid
  for (final paper in ['LayoutPreviewed', 'PrintWithPaper']) ...{
    for (final key in ['cols', 'margin']) '$paper.pages[][].steps[].$key': _alsoAnyStep,
    for (final key in _ofAGridOrAPage) '$paper.pages[][].cells[].steps[].$key': _alsoAnyStep,
    for (final inside in ['cells[].steps[].steps[]', 'steps[].cells[].steps[]'])
      for (final key in [..._ofAGridOrAPage, 'margin', 'padding']) '$paper.pages[][].$inside.$key': _alsoAnyStep,
  },
  'PrintLogged.found': _alsoFound,
  'PrintWithPaper.found': _alsoFound,
  'PrintLayoutsKept.restaurant.saved': _alsoSavedOrSampled,
  'RestaurantKept.made_up': _alsoSavedOrSampled,
  'PointsByHand.changes[].gone': _alsoOwnChanges,
  'ScreenRow.this': _alsoThisScreen,
  // Shipday's picture: the board's own, and the one that comes back with every change asked for
  for (final board in [
    'ShipdayDeliveries',
    for (final a in ['Asked', 'Done', 'Readied', 'Send']) 'Shipday$a.shipday',
  ])
    '$board.orders[].ended_ms': _alsoEnded,
  'ShipdayDone.check': _alsoReadied,
  'Spendable.rewards.had[].short': _alsoToTrade,
  'StaffListNow.added': _alsoWhoWasAdded,
  'Tonight.party': _alsoTheChange,
  'WasteReport.days[].typed': _alsoWastedDish,
  'WasteReport.reasons[].typed': _alsoWastedDish,
};

const _alsoWhatWasSaved =
    'PriceOfSize.fromJson and PriceOfOption.fromJson read a price as a save lists it and as a set that waits '
    'for a day does; only a save\'s line says what the menu has for it and what it would go back to, for the '
    'press that puts old prices back. A set that waits says neither, and the model takes it without';

const _alsoWhatRan =
    'PricesAhead.fromJson reads the list of what waits itself too, which says with it the prices that ran for '
    'a stretch of days, the revision of the menu they were said against, and what the hub can keep a price of; '
    'the answer to keeping, changing, adding to or taking back a set names what waits alone, and the screen '
    'keeps what the list said of the rest (PricesAhead.after)';

const _alsoStanding =
    'Contest.fromJson reads a contest on a person\'s own screen and one with its board too, which say '
    'where it stands; the manager\'s list of contests says only what is kept of each, and the model takes '
    'it so';

const _alsoTheFloor =
    'FloorPlanEdit.fromJson hands the plan to FloorPlan.fromJson, which reads the floor too (`GET /floor`) '
    'with its checks, its timers and who sits where; the editor\'s plan says the rooms and the tables '
    'alone, and the model takes it so';

const _alsoTheLocation =
    'GuestDisplayRules.fromJson reads the location\'s rules and one display\'s own with them; only the '
    'location\'s name the displays that have their own';

/// What only a row of columns says of itself, and only a box. Both say `collapse_empty` and `padding`.
const _ofARow = ['border', 'valign', 'gap', 'cells'];
const _ofABox = ['margin', 'elements'];

const _alsoAnywhere =
    'LayoutElement.fromJson reads an element wherever it stands, and asks every one for what a row of '
    'columns and a box say. The hub keeps no row in a row and no box in a box, so in there an element is '
    'never one; the model takes it without';

/// What only a grid says of itself, and the `cols` only a page's own width says.
const _ofAGridOrAPage = ['border', 'cols', 'gap', 'valign'];

const _alsoAnyStep =
    'PaperStep.fromJson reads a step of a paper wherever it stands, and asks every one for what a page\'s '
    'width, a grid and a box say. The hub says the width only on the page itself and puts no grid in a '
    'grid and no box in a box, so in there a step is never one; the model takes it without';

const _alsoFound =
    'PrintEntry.fromJson reads a print as the log lists it, where a search says on which line of the paper '
    'it found the words, and as its paper and a reprint answer it, which searched for nothing; the model '
    'takes it without';

const _alsoSavedOrSampled =
    'RestaurantDetails.fromJson reads the restaurant\'s details as they are kept, which say whether a '
    'manager saved them, and as a layout\'s sample shows them, which says whether they are made up; '
    'neither says the other, and the model takes each';

/// What each answer of the page Keys and connections does not say, of what the others add to the page.
const Map<String, List<String>> _notOfEveryPage = {
  'HubKeysNow': ['added', 'tried', 'way_tried', 'shipday_tried'],
  'OnlineAccountAdded': ['tried', 'way_tried', 'shipday_tried'],
  'ShipdayTried': ['added', 'tried', 'way_tried'],
  'TextTried': ['added', 'tried.door', 'way_tried', 'shipday_tried'],
  'TextsWayTried': ['added', 'tried', 'shipday_tried'],
  'WayInTried': ['added', 'tried.state', 'way_tried', 'shipday_tried'],
};

const _alsoEveryTry =
    'HubKeys.fromJson reads the page Keys and connections as each of its calls answers it: adding an '
    'account says which was added, and each try says what came of it. Two tries answer under `tried`, the '
    'way in\'s with its door and the texts\' with a state, and the model tells them apart by that';

const _alsoThisScreen =
    'EnrolledScreen.fromJson reads a screen of the list, which says whether it is the one asking, and the '
    'screen whose key was just taken back, which does not';

const _alsoWhoWasAdded =
    'StaffList.fromJson reads the staff after every change; only adding somebody says who was added';

const _alsoInTheBook =
    'Booking.fromJson reads a reservation of a day\'s book, which says what it clashes with and the bonus '
    'that is due its number, and a table a caller booked, which says neither';

const _alsoWithItsLog =
    'ClockShift.fromJson reads a shift of the report, which comes with its log, and a shift wherever else '
    'the hub answers one, which comes without';

const _alsoTheChange =
    'Book.fromJson and Waitlist.fromJson read the book and the list as they are read and as a change '
    'answers them; only a change says which reservation or party it was made to';

const Map<String, List<String>> _notOfEveryNote = {
  'Note': ['seen', 'waiting', 'ended_ms', 'removed_by', 'seen_count'],
  'NotesUp.notes[]': ['waiting', 'ended_ms', 'removed_by', 'seen_count'],
  'NotesBoard.notes[]': ['ended_ms', 'removed_by', 'seen_count'],
  'NotesBoard.earlier[]': ['seen', 'waiting'],
};

const _alsoEveryNote =
    'ShiftNote.fromJson reads a note as it was written, as one person is shown it (whether they saw it), '
    'up on the manager\'s board (who saw it and who has not) and come down from it (when, by whom, and '
    'how many saw it)';

const _alsoOwnScreen =
    'Contest.fromJson reads a contest as a person\'s own screen has it too, which says where they stand '
    'and whether they take part; a contest read with its board says neither, and the model takes it so';

const _alsoWholeBoard =
    'Contest.fromJson reads a contest with its board too, which says what the whole board comes to and '
    'what those not shown do; a contest on a person\'s own screen says neither, and the model takes it so';

/// What `PointsRules` asks for that only the setting says: what a save is held to, the rewards, who set the
/// rules and since when, and the rules before them.
const List<String> _onlyTheSetting = [
  'back_days_least',
  'back_days_most',
  'back_most',
  'by',
  'date_name_most',
  'dates_ahead',
  'dates_most',
  'days_least',
  'days_most',
  'earlier',
  'first_visit_most',
  'from',
  'per_dollar_most',
  'reward_points_most',
  'rewards',
  'rewards_most',
  'since',
  'slow_most',
  'slow_name_most',
  'spend_by',
  'spend_since',
  'today',
  'worth_most',
  'yearly_bill_days',
  'yearly_most',
];

const _alsoTheSetting =
    'PointsRules.fromJson reads the setting too (`GET /settings/points`), which says more than the rules '
    'the guests\' report shows: what a save is held to, the rewards, who set the rules and since when, and '
    'the rules before them. The model takes the report\'s rules without';

const _alsoOwnChanges =
    'HandChange.fromJson reads a guest\'s own changes too, each with the last day its points count and '
    'whether that day is past; the list of every change says neither, and the model takes a change so';

const _alsoEnded =
    'ShipdayOrder.fromJson reads a delivery that ended today too, which says when; one still on its way '
    'has not ended, and the model takes it without';

const _alsoReadied =
    'ShipdayChanged.fromJson reads the answer to "ready" too, which says whether the check was marked '
    'Ready; a driver given or a step marked says nothing of the check, and the model takes it as not';

const _alsoToTrade =
    'RewardLine.of reads a dish that can be traded for points too, which says how many points the guest '
    'is short of it; a dish already had for points is short of none, and the model takes it without';

/// The lists of the kitchen's times, each with what `TookRow` asks its rows for and they do not say.
const Map<String, List<String>> _notOfEveryTime = {
  'stations': ['hour', 'day'],
  'silent': ['hour', 'day', 'tickets', 'count', 'avg_ms', 'median_ms', 'longest_ms', 'late'],
  'hours': ['code', 'name', 'day'],
  'days': ['code', 'name', 'hour'],
  'dishes': ['code', 'hour', 'day', 'tickets'],
};

const _alsoEveryTime =
    'TookRow.fromJson reads a row of every list of the kitchen\'s times, and each says only its own: a '
    'station has no hour and no day, an hour no name, a dish is counted and not in tickets, and a station '
    'that marked nothing says only how many it was sent. The model takes a row without them';

const _alsoTheSpan =
    'KitchenTimesSpan.fromJson reads the days before too, which say only what all their tickets come to; '
    'the model takes them with no list';

const _alsoCounted =
    'ReportTotal.fromJson reads a total of the voids, of the dishes taken off and of the typed ones too, '
    'which says how many rows it adds up; a total of the discounts says only what they take off, and the '
    'model takes it without a count';

const _alsoWastedDish =
    'WasteRow.fromJson reads a dish of the waste too, and only a dish says whether it was typed; the model '
    'takes a day or a reason without it';

/// The splits of a day's sales, each with what `DayRow` asks its rows for and they do not say. A span of
/// sales has them all but the one by who rang a dish in.
const Map<String, List<String>> _notOfEverySplit = {
  'menus': ['guests', 'hour'],
  'categories': ['guests', 'hour'],
  'kinds': ['menu', 'hour'],
  'staff': ['menu', 'guests', 'hour'],
  'hours': ['name', 'menu', 'guests'],
  'discounts': ['menu', 'guests', 'hour'],
  'money.taken': ['menu', 'guests', 'hour'],
};

/// The rows under a dish sold and the rest of a category, each with what `SoldRow` asks it for and it does
/// not say.
const Map<String, List<String>> _notOfEveryRow = {
  'dishes[].sizes[]': ['group'],
  'dishes[].typed[]': [
    'group',
    'before_count',
    'before_amount',
    'cost',
    'costed_count',
    'before_cost',
    'before_costed_count',
    'over_aim',
    'aim_each',
    'each',
    'variant',
  ],
  'dishes[].options[]': [
    'cost',
    'costed_count',
    'before_cost',
    'before_costed_count',
    'over_aim',
    'aim_each',
    'each',
    'variant',
  ],
  'categories[].rest': ['name', 'group', 'over_aim', 'aim_each', 'each', 'variant'],
};

const _alsoEveryRow =
    'SoldRow.fromJson reads a size of a dish, a name typed for one, a choice made on one and the rest of a '
    'category, and each says only its own: only a choice has a group, a typed name has no days before and '
    'no cost, a choice no cost, the rest of a category no name, and only a size says what one sold for, is '
    'held to a food cost or is told apart by its code. The model takes a row without them';

const _alsoTheList =
    'DishesReport.fromJson reads Dishes sold itself too, which says the most days it reads and its clock; a '
    'week of the food cost says neither (the answer the weeks come in says the clock once), and the model '
    'takes a week without them';

const _alsoEverySplit =
    'DayRow.fromJson reads a row of every split of a day\'s sales or a span\'s and of the money taken, and '
    'each says only its own: a menu has no hour and no guests, an hour no name. The model takes a row '
    'without them';

const _alsoTheDaysExempt =
    'TaxExempts.fromJson reads the checks charged no tax of the day\'s report too, which lists them; a span '
    'of sales only adds them up, and the model takes it with no list';

const _alsoEarlier =
    'DayCheck.fromJson reads a check left open from an earlier day too, and only that list says which day; '
    'the model takes a check without it';

const _alsoPaidOver =
    'DayCheck.fromJson reads a check of every list of the report; only the list of those paid over says by how '
    'much, and the model reads 0.00 for the others';

const _alsoUnpaid =
    'DayCheck.fromJson reads a check of every list of the report; only one that was closed with money still '
    'due says why and who approved it, and the model takes none for the others';

const _alsoTodaysClock =
    'DayClock.fromJson reads the time clock\'s part of Today too, which says the net sales for each hour '
    'worked; the day\'s report says none, and the model takes the clock without it';

const _alsoTaxLine =
    'TaxLine.fromJson reads a line of the check\'s tax too, which says what it came to; a rate of the table '
    'says none, and the model takes it without';

const _alsoWholeParty =
    'SeatedParty.fromJson reads who sits at one check too (GET /orders/{id}/seated), which says all of it; '
    'the map is told only the name and the tags, and the model takes a party with no more';

const _alsoPass =
    'KitchenBoard.fromJson reads the pass too, and only the pass says that it is one and where each dish '
    'is cooked; the model takes a screen that says neither for a station\'s';

const _alsoBrief =
    'Order.fromJson reads an order of the brief list too, and only that list says it; the model takes an '
    'order without it';

const _alsoWhole =
    'Order.fromJson reads a whole order too, whose dishes carry it; a brief list leaves it out, and the '
    'model takes a dish without it';

/// Words a made-up answer needs where any string will not do: the app reads the string as something.
const Map<String, String> words = {
  // WeekFoodCost.of reads nothing more of a week whose days are no dates
  'Today.food_cost.first': '2026-03-02',
  'Today.food_cost.last': '2026-03-08',
  // PrintJob reads the bytes of a paper, and an x is none
  'JobToCarry.data_b64': 'G0BB',
};

Map<String, dynamic> _named(Map<String, dynamic> schema) {
  var at = schema;
  while (at[r'$ref'] is String) {
    at = _schemas[(at[r'$ref'] as String).split('/').last] as Map<String, dynamic>;
  }
  return at;
}

String? _name(Map<String, dynamic> schema) =>
    schema[r'$ref'] is String ? (schema[r'$ref'] as String).split('/').last : null;

/// A map of an answer that notes each key it is asked for and the declaration does not name.
class _Told extends MapView<String, dynamic> {
  _Told(super.map, this.path, this.declared, this.strays);

  final String path;
  final Set<String>? declared; // null: a map by ids of the restaurant's own, where any key may be asked
  final Set<String> strays;

  void _asked(Object? key) {
    if (declared != null && key is String && !declared!.contains(key)) strays.add('$path.$key');
  }

  @override
  dynamic operator [](Object? key) {
    _asked(key);
    return super[key];
  }

  @override
  bool containsKey(Object? key) {
    _asked(key);
    return super.containsKey(key);
  }

  /// (A model that reads a thing inside through `cast` is still asking this map, not the plain one in it.)
  @override
  Map<RK, RV> cast<RK, RV>() => Map.castFrom<String, dynamic, RK, RV>(this);
}

/// The lists of an answer, and its tables by a key and things of several fields, that the hub always sends.
Set<String> _always(String name) {
  final schema = _named({r'$ref': '#/components/schemas/$name'});
  final fields = schema['properties'] as Map<String, dynamic>? ?? const {};
  return {
    for (final key in (schema['required'] as List? ?? const []).cast<String>())
      if (const ['array', 'object'].contains(_named(fields[key] as Map<String, dynamic>)['type'])) key,
  };
}

/// The shapes a thing is one of, where it is declared as one of several things with keys of their own (a
/// step of a check's history, by its `what`); null for anything else.
List<Map<String, dynamic>>? _shapes(Map<String, dynamic> schema) {
  final s = _named(schema);
  final kinds = ((s['oneOf'] ?? s['anyOf']) as List?)?.cast<Map<String, dynamic>>();
  if (kinds == null || kinds.length < 2) return null;
  return kinds.every((kind) => _named(kind)['properties'] is Map) ? kinds : null;
}

/// An answer made up from its declaration. [whole]: every key and nothing null; else only what is always
/// there, and null wherever null is allowed. A thing that holds its own kind (a section's sections) holds
/// one, which holds none. A list of things that are one of several shapes holds one of each; [among] is
/// then every key any of those shapes names, since one model reads them all and asks each for the others'.
dynamic _made(
  Map<String, dynamic> schema,
  String path,
  Set<String> strays, {
  required bool whole,
  List<String> inside = const [],
  Set<String>? among,
}) {
  final name = _name(schema);
  final within = name == null ? inside : [...inside, name];
  final s = _named(schema);
  final kinds = ((s['anyOf'] ?? s['oneOf']) as List?)?.cast<Map<String, dynamic>>();
  if (kinds != null) {
    if (!whole && kinds.any((kind) => kind['type'] == 'null')) return null;
    final first = kinds.firstWhere((kind) => kind['type'] != 'null');
    return _made(first, path, strays, whole: whole, inside: within);
  }
  if (s.containsKey('const')) return s['const'];
  if (s['enum'] is List) return (s['enum'] as List).first;
  switch (s['type']) {
    case 'object':
      final fields = s['properties'] as Map<String, dynamic>?;
      if (fields != null) {
        final always = Set<String>.from(s['required'] as List? ?? const []);
        return _Told(
          {
            for (final field in fields.entries)
              if (whole || always.contains(field.key))
                field.key: _made(
                  field.value as Map<String, dynamic>,
                  '$path.${field.key}',
                  strays,
                  whole: whole,
                  inside: within,
                ),
          },
          path,
          {...fields.keys, ...?among},
          strays,
        );
      }
      final each = s['additionalProperties'];
      return _Told(
        {if (whole && each is Map<String, dynamic>) 'k1': _made(each, '$path.*', strays, whole: whole, inside: within)},
        path,
        null,
        strays,
      );
    case 'array':
      final items = s['items'] as Map<String, dynamic>? ?? const {};
      final shapes = _shapes(items);
      if (shapes != null) {
        final named = {for (final shape in shapes) ...(_named(shape)['properties'] as Map<String, dynamic>).keys};
        return <dynamic>[
          if (whole)
            for (final shape in shapes) _made(shape, '$path[]', strays, whole: whole, inside: within, among: named),
        ];
      }
      final again = _name(items) != null && within.where((n) => n == _name(items)).length >= 2;
      return <dynamic>[if (whole && !again) _made(items, '$path[]', strays, whole: whole, inside: within)];
    case 'string':
      return words[path] ?? (s['pattern'] is String ? '1.00' : 'x');
    case 'integer':
      return 1;
    case 'number':
      return 1.5;
    case 'boolean':
      return true;
  }
  return null; // anything at all: the hub passes it on unread
}

void main() {
  test('every call that declares its answer says here what the app reads of it', () {
    expect(reads.keys.toSet(), _calls.keys.toSet(), reason: 'a call that declares its answer gets a line in `reads`');
    for (final read in reads.entries) {
      for (final name in read.value) {
        expect(readers, contains(name), reason: '${read.key}: no model in `readers` reads $name');
        expect(_schemas, contains(name), reason: '${read.key}: the hub declares no $name');
      }
    }
    expect(
      readers.keys.toSet(),
      reads.values.expand((names) => names).toSet(),
      reason: 'a model in `readers` reads an answer no call in `reads` names',
    );
  });

  final strays = <String>{};
  for (final reader in readers.entries) {
    final schema = {r'$ref': '#/components/schemas/${reader.key}'};

    test('${reader.key}: the app reads the whole answer and asks for nothing the hub does not declare', () {
      final asked = <String>{};
      reader.value(_made(schema, reader.key, asked, whole: true) as Map<String, dynamic>);
      strays.addAll(asked);
      expect(
        asked.difference(unnamed.keys.toSet()),
        isEmpty,
        reason:
            'the app asks for keys the hub does not declare for ${reader.key}. If the hub renamed or '
            'dropped one, follow it in the model; if the app asks for it on purpose, say why in `unnamed`.',
      );
    });

    test('${reader.key}: the app reads an answer with only what the hub always sends', () {
      reader.value(_made(schema, reader.key, <String>{}, whole: false) as Map<String, dynamic>);
    });
  }

  for (final MapEntry(key: name, value: lists) in own.entries) {
    final fields = _named({r'$ref': '#/components/schemas/$name'})['properties'] as Map<String, dynamic>;
    for (final list in lists) {
      test('$name: without its $list it could not be read, and is not empty', () {
        final whole =
            _made({r'$ref': '#/components/schemas/$name'}, name, <String>{}, whole: true) as Map<String, dynamic>;
        expect(_always(name), contains(list), reason: 'the hub does not always send it, or it is no list');
        final other = _named(fields[list] as Map<String, dynamic>)['type'] == 'array'
            ? <String, dynamic>{}
            : <dynamic>[];
        expect(() => readers[name]!({...whole}), returnsNormally);
        expect(() => readers[name]!({...whole}..remove(list)), throwsA(isA<TypeError>()), reason: 'gone');
        expect(() => readers[name]!({...whole, list: other}), throwsA(isA<TypeError>()), reason: 'something else');
      });
    }
  }

  test('an answer with a list says which list it is about, or why the app reads it without', () {
    final listing = {
      for (final name in readers.keys)
        if (_always(name).isNotEmpty) name,
    };
    expect(listing.difference({...own.keys, ...readWithout.keys}), isEmpty, reason: 'a line in `own` or `readWithout`');
    expect({...own.keys, ...readWithout.keys}.difference(listing), isEmpty, reason: 'these hold no such list');
    expect(own.keys.toSet().intersection(readWithout.keys.toSet()), isEmpty);
  });

  test('every key in `unnamed` is one the app still asks for', () {
    expect(unnamed.keys.toSet().difference(strays), isEmpty, reason: 'take these out of `unnamed`');
  });
}
