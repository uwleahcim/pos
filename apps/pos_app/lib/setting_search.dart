import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'hub_keys.dart';
import 'powers.dart';

/// The search of Location settings (docs/location-settings.md, "Finding a setting"): every row of the
/// screen and every setting inside the pages and dialogs its rows open, by the name the screen gives it,
/// with the words people say for it that the screen does not. What is typed is looked for in all of them
/// and the best matches come first.
///
/// The list is written out here, by hand: a new row of Location, or a new setting in one of its pages,
/// gets its line in [locationSettings] (a test goes through the screen and fails for a row without one,
/// and opens every line to see that it leads where it says).

/// Where a setting stands on the page that holds it: the widget with a key, or the words that head it.
@immutable
class Spot {
  /// The widget whose key is `ValueKey(key)`.
  const Spot.key(String this.key) : words = null;

  /// The first text that reads exactly [words]: a heading, a label.
  const Spot.words(String this.words) : key = null;

  final String? key;
  final String? words;

  @override
  bool operator ==(Object other) => other is Spot && other.key == key && other.words == words;

  @override
  int get hashCode => Object.hash(key, words);

  @override
  String toString() => key != null ? 'Spot.key($key)' : 'Spot.words($words)';
}

/// One thing the search can find.
@immutable
class SettingEntry {
  const SettingEntry(
    this.row,
    this.title, {
    this.spot,
    this.under,
    this.about = '',
    this.also = '',
    this.standsIn = false,
  });

  /// The key of the row of Location settings it is: the row the search takes the manager to. With a
  /// [spot], the row that opens the page the setting is on.
  final String row;

  /// Its name, as the screen says it.
  final String title;

  /// Where it stands on the page its row opens; null for the row itself.
  final Spot? spot;

  /// For a setting that stands on Location itself under another (a break under the time clock): the key
  /// of that row. It names where the setting is, and is where the search goes while the setting itself is
  /// not on the screen (the time clock is off).
  final String? under;

  /// One line on what it is for, under its name in the results.
  final String about;

  /// The words people say for it that its name does not have ("86", "permissions", "receipt").
  final String also;

  /// Whether it is the row that stands on Location in the place of a setting's switches while the hub has not given
  /// them, and says why (docs/location-settings.md, "How the page opens"). It is found while it stands there.
  final bool standsIn;

  /// Whether it is a row of Location itself, not something inside or under one.
  bool get isRow => spot == null && under == null;
}

/// Everything the search of Location settings finds, in the order the screen has it.
final List<SettingEntry> locationSettings = List.unmodifiable([
  const SettingEntry(
    'board',
    'Sold out and running low',
    about: 'What is sold out, and what has a number left',
    also: '86 eighty-six out of stock count unavailable gone',
  ),
  const SettingEntry(
    'online-orders',
    'Online orders',
    about: 'How the orders from the website arrive, and the ones to look at',
    also: 'gloriafood website web internet',
  ),
  const SettingEntry(
    'today',
    'Today',
    about: 'The night as it stands, beside the same day last week',
    also: 'report sales now tonight live',
  ),
  const SettingEntry(
    'day-report',
    'The day',
    about: 'Sales, the money taken, what came off and what is still open',
    also: 'report end of day close out cash totals tips payments',
  ),
  const SettingEntry(
    'sales-report',
    'Sales',
    about: 'Any days, beside the same days the weeks before',
    also: 'report revenue compare week month',
  ),
  const SettingEntry(
    'dishes-report',
    'Dishes sold',
    about: 'Best to worst, with their sizes and options',
    also: 'report items product mix best sellers',
  ),
  const SettingEntry(
    'suggestions-report',
    'Suggestions taken',
    about: 'What was added from "Goes with", by person and by dish',
    also: 'report upsell goes with',
  ),
  const SettingEntry(
    'kitchen-times-report',
    'Kitchen times',
    about: 'How long tickets take, by station, hour and dish',
    also: 'report speed cook ticket time slow',
  ),
  const SettingEntry(
    'guests-report',
    'Guests',
    about: 'Phone customers: visits, what they spent, favorites; a manager gives or takes points by hand',
    also: 'report customers regulars guest list tags give take points by hand adjust complaint',
  ),
  const SettingEntry(
    'waste-report',
    'Waste',
    about: 'What was made and not sold, by reason, by dish and by day',
    also: 'report waste log spoiled dropped thrown away',
  ),
  const SettingEntry(
    'adjustments-report',
    'Voids and comps report',
    about: 'What came off the checks: by reason, by person and by manager',
    also: 'discounts removed taken off',
  ),
  const SettingEntry(
    'contests',
    'Contests',
    about: 'A board of who rings in the most sales, or the most of a dish',
    also: 'competition leaderboard staff prize',
  ),
  const SettingEntry(
    'shift-notes',
    'Notes for the shift',
    about: 'What everybody sees once after signing in: the specials, what is out',
    also: 'specials announcement message briefing',
  ),
  const SettingEntry(
    'logbook',
    "Manager's log",
    about: 'What happened in a shift, by subject, for the next manager',
    also: 'logbook diary journal',
  ),
  const SettingEntry(
    'time-clock-hours',
    'Hours',
    about: 'Who is on the clock, what each person worked, and corrections',
    also: 'timesheet payroll punches shifts time clock',
  ),

  // the staff, who may do what and the hub's keys
  const SettingEntry(
    'staff-list',
    'Staff and PINs',
    about: 'Everybody who signs in here: names, roles and PINs',
    also: 'employees people person password code owner manager server bartender host forgot',
  ),
  const SettingEntry('staff-list', 'Add a person', spot: Spot.key('staff-add'), also: 'new employee hire staff'),
  const SettingEntry(
    'screens',
    'Screens',
    about: 'Which iPads and Macs the hub takes calls from: each enrolled with a key of its own, taken back here',
    also: 'device key enroll enrolled revoke trust lost stolen ipad tablet terminal mac security',
  ),
  const SettingEntry(
    'screens',
    'Enrolled screens only',
    spot: Spot.key('screens-rule'),
    also: 'require enrolled screens rule lock down unenrolled turn away',
  ),
  const SettingEntry(
    'pin-auto',
    'Auto-confirm PINs',
    about: 'Whether a PIN is taken on its fourth digit, or waits for OK',
    also: 'pin pad passcode code enter ok confirm unlock sign in automatic last digit',
  ),
  const SettingEntry(
    'powers',
    'Who may do what',
    about: 'What each role may do, besides the managers and the owners',
    also: 'permissions roles rights access powers allow',
  ),
  for (final group in powerGroups)
    for (final power in group.powers)
      SettingEntry('powers', power.name, spot: Spot.key('power:${power.id}'), also: '${group.name} ${power.about}'),
  const SettingEntry(
    'hub-keys',
    'Keys and connections',
    about: "The hub's keys for the services outside the restaurant",
    also: 'api key token account service secret',
  ),
  for (final MapEntry(key: name, value: info) in hubKeyInfo.entries)
    SettingEntry('hub-keys', info.title, spot: Spot.key('key-$name'), also: '${info.short} ${info.about}'),
  // on the card of the texts' key, once the hub texts through Twilio (docs/text-inbox.md)
  const SettingEntry(
    'hub-keys',
    'Instant delivery and pictures',
    spot: Spot.words('Instant delivery and pictures'),
    also: 'twilio texts sms mms photo webhook address cloudflare tunnel customer',
  ),
  const SettingEntry(
    'texts',
    'Links and maps in texts',
    about: 'Whether a link or a place in a customer\'s text shows what it is',
    also: 'preview link previews map sms messages',
    standsIn: true,
  ),
  const SettingEntry(
    'text-links',
    'Preview links in texts',
    about: 'Whether a link a customer texts shows what it leads to: a video, a place, a page',
    also: 'link preview thumbnail youtube url website web page texts sms messages privacy fetch',
  ),
  const SettingEntry(
    'text-maps',
    'Maps in texts',
    about: 'Whether a place a customer shares shows on a small map',
    also: 'map location place pin address openstreetmap google apple maps texts sms messages',
  ),

  // how a table's order is taken
  const SettingEntry(
    'coursing-enabled',
    'Course the dishes',
    about: 'Whether dishes are held and fired by course, and the courses by name',
    also: 'courses coursing appetizers entrees dessert fire hold',
  ),
  const SettingEntry('course-add', 'Add course', under: 'coursing-enabled', also: 'new course'),
  const SettingEntry(
    'seats-enabled',
    'Guests and seats',
    about: 'Whether opening a table asks how many guests, and a dish is rung in for a seat',
    also: 'seat numbers number of guests guest count party size position covers',
  ),

  // to-go orders and deliveries
  const SettingEntry(
    'quote-times',
    'Quote times',
    about: 'The minutes promised for a new order: counter, phone, online, delivery',
    also: 'promise ready wait estimate pickup time how long',
  ),
  const SettingEntry('quote-times', 'Pay at pickup', spot: Spot.words('Pay at pickup'), also: 'unpaid pay later'),
  const SettingEntry(
    'quote-times',
    'Catering',
    spot: Spot.key('quote:catering'),
    also: 'minutes before ticket kitchen lead time',
  ),
  const SettingEntry(
    'quote-times',
    'Big orders',
    spot: Spot.words('Big orders'),
    also: 'large many dishes extra minutes later',
  ),
  const SettingEntry(
    'quote-times',
    'Time buttons',
    spot: Spot.words('Time buttons'),
    also: 'asap later presets 15 30 minutes 1 hour ready time pickup time for later when',
  ),
  const SettingEntry(
    'to-go-question',
    'To-go question',
    about: 'What a to-go order is asked before it is sent',
    also: 'bag utensils chopsticks napkins takeout pickup sauce',
  ),
  const SettingEntry(
    'to-go-question',
    'Ask before a to-go order is sent',
    spot: Spot.key('bag-enabled'),
    also: 'question on off',
  ),
  const SettingEntry('to-go-question', 'The question', spot: Spot.key('bag-words'), also: 'wording asks'),
  const SettingEntry(
    'to-go-question',
    'What it offers',
    spot: Spot.words('What it offers'),
    also: 'choices answers add choice',
  ),
  const SettingEntry(
    'delivery-fee',
    'Delivery fee',
    about: 'What a delivery costs, by the miles or by the minutes of the drive',
    also: 'charge price distance zone driver',
  ),
  const SettingEntry('delivery-fee', 'Charge for delivery', spot: Spot.key('fee-enabled'), also: 'fee on off free'),
  const SettingEntry(
    'delivery-fee',
    'The fee goes by',
    spot: Spot.key('fee-by'),
    also: 'miles minutes of the drive distance',
  ),
  const SettingEntry(
    'delivery-fee',
    'The prices',
    spot: Spot.words('The prices'),
    also: 'bands tiers zones up to add a price',
  ),
  const SettingEntry(
    'delivery-fee',
    'Custom fee past the last distance',
    spot: Spot.key('fee-custom'),
    also: 'far further out typed',
  ),
  const SettingEntry('delivery-fee', 'Charge sales tax on the fee', spot: Spot.key('fee-taxed'), also: 'taxed taxable'),
  const SettingEntry(
    'delivery-fee',
    'Looking the distance up',
    spot: Spot.words('Looking the distance up'),
    also: 'map service google geocodio lookup automatic how far',
  ),
  const SettingEntry(
    'delivery-fee',
    'Restaurant address',
    spot: Spot.key('fee-origin'),
    also: 'our address where we are origin street',
  ),
  const SettingEntry(
    'live-traffic',
    'Live traffic',
    about: 'A delivery is promised by the roads as they are right now',
    also: 'google maps drive time roads eta',
  ),
  const SettingEntry(
    'live-traffic',
    'Promise a delivery by the roads right now',
    spot: Spot.key('live-enabled'),
    also: 'traffic on off',
  ),
  const SettingEntry(
    'live-traffic',
    'Before the drive',
    spot: Spot.key('live-before'),
    also: 'minutes cooking getting it out of the door prep',
  ),
  const SettingEntry(
    'live-traffic',
    'Who is asked about the roads',
    spot: Spot.words('Who is asked about the roads'),
    also: 'map services order google mapbox azure',
  ),
  const SettingEntry(
    'address-list',
    'Address list',
    about: 'The list of addresses that comes up while one is typed',
    also: 'autocomplete suggestions street google mapbox azure map service',
  ),
  const SettingEntry(
    'address-list',
    'Nearby first',
    spot: Spot.words('Nearby first'),
    also: 'miles close to the restaurant radius',
  ),
  const SettingEntry(
    'shipday',
    'Shipday',
    about: 'What Shipday does to a check, what it is told, and where its drivers pick up',
    also: 'moves the check ready tells pickup delivery driver',
    standsIn: true,
  ),
  const SettingEntry(
    'shipday-moves',
    'Shipday moves the check',
    about: 'Picked up or delivered in Shipday takes a check Out or closes it by itself',
    also: 'delivery driver status sync follow automatic out delivered',
  ),
  const SettingEntry(
    'shipday-ready',
    'Ready tells Shipday',
    about: 'A delivery marked Ready on the POS tells Shipday it is ready for pickup by itself',
    also: 'delivery driver pickup bag made automatic',
  ),
  const SettingEntry(
    'shipday-pickup',
    'Shipday pickup',
    about: "The restaurant's name and address Shipday's drivers pick up at, for a delivery sent from the POS",
    also: 'delivery send phone order counter store location where',
  ),
  const SettingEntry(
    'shipday-pickup',
    "Restaurant's name",
    spot: Spot.key('shipday-pickup-name'),
    also: 'shipday store business called',
  ),
  const SettingEntry(
    'shipday-pickup',
    'Pickup address',
    spot: Spot.key('shipday-pickup-address'),
    also: 'shipday restaurant street where drivers collect',
  ),
  const SettingEntry(
    'kitchen-notes',
    'Kitchen notes',
    about: 'The notes to the kitchen that take one tap on a dish',
    also: 'quick note message cook special request',
  ),
  const SettingEntry('kitchen-notes', 'Add note', spot: Spot.key('kitchen-note-add'), also: 'new kitchen note'),
  const SettingEntry(
    'waste-reasons',
    'Waste reasons',
    about: 'Why food is written into the waste log',
    also: 'spoiled dropped wrong order',
  ),
  const SettingEntry('waste-reasons', 'Add reason', spot: Spot.key('waste-reason-add'), also: 'new waste reason'),

  const SettingEntry(
    'points',
    'Points',
    about:
        'What the guest who pays a check earns on it, what points take off a check, the dishes to be had for '
        'points, and what the bill says',
    also: 'loyalty rewards earn spend redeem program',
  ),
  const SettingEntry('points', 'Points a dollar', spot: Spot.key('points-rate'), also: 'rate earn how many'),
  const SettingEntry('points', 'Tables and bar tabs', spot: Spot.key('points-dine-in'), also: 'what earns dine in'),
  const SettingEntry('points', 'To-go orders', spot: Spot.key('points-takeout'), also: 'what earns takeout pickup'),
  const SettingEntry('points', 'Deliveries', spot: Spot.key('points-delivery'), also: 'what earns delivery'),
  const SettingEntry('points', 'Catering orders', spot: Spot.key('points-catering'), also: 'what earns'),
  const SettingEntry(
    'points',
    'Alcoholic drinks',
    spot: Spot.key('points-alcohol'),
    also: 'what earns alcohol liquor beer wine bar',
  ),
  const SettingEntry(
    'points',
    'Points last (days)',
    spot: Spot.key('points-days'),
    also: 'expire expiry how long run out',
  ),
  const SettingEntry(
    'points',
    'What 100 points take off',
    spot: Spot.key('points-worth'),
    also: 'spend redeem worth value dollars discount reward',
  ),
  const SettingEntry(
    'points',
    'Points pay for alcoholic drinks',
    spot: Spot.key('points-spend-alcohol'),
    also: 'spend redeem alcohol liquor beer wine bar',
  ),
  const SettingEntry(
    'points',
    'A manager\'s PIN to spend points',
    spot: Spot.key('points-spend-pin'),
    also: 'spend redeem approve approval who may',
  ),
  const SettingEntry(
    'points',
    'A free dish for points',
    spot: Spot.key('points-rewards'),
    also: 'reward redeem trade free item dish spring rolls gift list',
  ),
  const SettingEntry('points', 'Add a dish', spot: Spot.key('points-reward-add'), also: 'reward free dish for points'),
  const SettingEntry(
    'points',
    'Points on the bill',
    spot: Spot.key('points-on-bill'),
    also: 'print receipt balance how many guest has earns worth',
  ),
  const SettingEntry(
    'points',
    'Points for a first visit',
    spot: Spot.key('points-first-visit'),
    also: 'bonus welcome new guest customer first time number sign up join once gift',
  ),
  const SettingEntry(
    'points',
    'Points for coming back',
    spot: Spot.key('points-back'),
    also: 'bonus return returning win back lapsed stopped coming away days absent miss you again reward',
  ),
  const SettingEntry(
    'points',
    'Slow days',
    spot: Spot.key('points-slow'),
    also:
        'double triple points slow quiet day days hours happy hour monday tuesday weekday afternoon more times promotion '
        'early bird name named call it title label',
  ),
  const SettingEntry(
    'points',
    'More points on one date',
    spot: Spot.key('points-date-add'),
    also:
        'double triple points date dates day one single calendar holiday snow christmas eve special event promotion '
        'every year yearly annual anniversary comes back repeat opened name named call it title label birthday',
  ),
  const SettingEntry(
    'points',
    'Slow days on the bill',
    spot: Spot.key('points-slow-on-bill'),
    also: 'print receipt double triple points slow quiet day days monday tell guests advertise which days earn more',
  ),
  const SettingEntry(
    'points',
    'Free dishes on the bill',
    spot: Spot.key('points-rewards-on-bill'),
    also: 'print receipt reward free dish for points how many more guest can have redeem',
  ),
  const SettingEntry(
    'points',
    'Ask for a number on the bill',
    spot: Spot.key('points-ask-number'),
    also: 'print receipt phone number no guest would earn join sign up invite',
  ),

  const SettingEntry(
    'food-cost-aim',
    'Food cost to aim for',
    about:
        'The percent of its price a dish may cost you to make; the costs page and Dishes sold mark each dish '
        'over it and say the price that would meet it',
    also: 'target goal margin percentage percent markup what to charge too expensive',
  ),
  const SettingEntry(
    'food-cost-categories',
    'Food cost for each category',
    about:
        'A percent of its own for a category that is not like the rest (the bar, the sushi), or for one dish; '
        'its dishes are held to that, and the others to the restaurant\'s',
    also:
        'target goal margin percentage percent bar sushi kitchen drinks beer wine each category own one dish '
        'single dish cheap on purpose loss leader',
  ),

  // the floor
  const SettingEntry(
    'floor-plan',
    'Floor plan',
    about: 'Move, size and turn the tables, add and take off tables and rooms',
    also: 'map layout room table editor shape',
  ),
  const SettingEntry(
    'table-timers',
    'Table timers',
    about: 'The countdown ring on each table of the floor map',
    also: 'amber red minutes late waiting clock',
  ),
  const SettingEntry(
    'table-timers',
    'Countdown ring on each table',
    spot: Spot.key('timers-enabled'),
    also: 'timer on off',
  ),
  const SettingEntry(
    'table-timers',
    'Seated, nothing ordered',
    spot: Spot.key('timer-warn:sat'),
    also: 'minutes amber red',
  ),
  const SettingEntry('table-timers', 'Dishes not sent', spot: Spot.key('timer-warn:unsent'), also: 'minutes amber red'),
  const SettingEntry('table-timers', 'Course held', spot: Spot.key('timer-warn:held'), also: 'minutes amber red'),
  const SettingEntry('table-timers', 'Everything sent', spot: Spot.key('timer-warn:fired'), also: 'minutes amber red'),

  // the kitchen
  const SettingEntry(
    'kitchen-screens',
    'Kitchen screens',
    about: "When a ticket on a station's screen turns amber, and red",
    also: 'display monitor kds station minutes',
  ),
  const SettingEntry('kitchen-screens', 'Minutes until amber', spot: Spot.key('kitchen-warn'), also: 'warning'),
  const SettingEntry('kitchen-screens', 'Minutes until red', spot: Spot.key('kitchen-late'), also: 'late'),
  const SettingEntry(
    'kitchen-screens',
    'The kitchen marks to-go orders Ready',
    spot: Spot.key('kitchen-marks-ready'),
    about: 'The last dish marked at the takeout station, or sent out at the pass, marks the order Ready',
    also: 'ready by itself automatic text customer pickup expo pass takeout station done bag',
  ),
  const SettingEntry(
    'guest-display',
    'Guest display',
    about: 'What the screens turned to the guests show besides the order: a suggested tip, for all or per display',
    also: 'customer display facing screen second monitor tips gratuity per device each own',
  ),
  const SettingEntry(
    'guest-display',
    'Suggest a tip',
    spot: Spot.key('guest-tips-on'),
    also: 'tips gratuity suggestion suggested customer display',
  ),
  const SettingEntry(
    'guest-display',
    'Tip percentages',
    spot: Spot.key('guest-tip-percent:0'),
    also: 'tips gratuity percent 18 20 25',
  ),
  const SettingEntry(
    'guest-display',
    'Round the total up as a tip',
    spot: Spot.key('guest-tip-round:1'),
    also: 'tips gratuity round up nearest next dollar 1 5 10 even whole round figure',
  ),
  const SettingEntry(
    'guest-display',
    'A tip is a percentage of',
    spot: Spot.key('guest-tip-base:before_tax'),
    also: 'tips before tax after tax pre-tax post-tax total',
  ),
  const SettingEntry(
    'guest-display',
    'Dollar tips on small checks',
    spot: Spot.key('guest-small-under'),
    also: 'tips gratuity small check dollar amounts instead of percent cents under',
  ),
  const SettingEntry(
    'guest-display',
    'Guests tap to add the tip',
    spot: Spot.key('guest-tip-tap'),
    also: 'tips gratuity tap touch button customer display add to check',
  ),
  const SettingEntry(
    'guest-display',
    'A "No tip" button',
    spot: Spot.key('guest-no-tip-on'),
    also: 'tips gratuity no tip none skip decline button customer display',
  ),
  const SettingEntry(
    'voids',
    'Voids',
    about: "What voiding a sent dish takes: a manager's PIN or not, and the reasons to pick from",
    also: 'void cancel remove sent dish',
  ),
  const SettingEntry(
    'voids',
    'A manager approves each void',
    spot: Spot.key('voids-manager'),
    also: 'pin approval needs',
  ),
  const SettingEntry('voids', 'Reasons', spot: Spot.words('Reasons'), also: 'void reason why add reason'),
  const SettingEntry(
    'voids',
    'Closing a check nobody paid',
    spot: Spot.words('Closing a check nobody paid'),
    also: 'unpaid owed money left without paying walked out pays later close reason manager pin',
  ),
  const SettingEntry(
    'cent-rounding',
    'Rounding to the cent',
    about: 'Which cent a tax, a percentage off or a suggested tip becomes when it falls between two',
    also: 'round rounding half up down even bankers ceiling floor penny cents tax decimal',
  ),
  const SettingEntry(
    'cent-rounding',
    'Try an amount of your own',
    spot: Spot.key('cent-try'),
    also: 'rounding example test calculator what does it come to',
  ),

  // the time clock
  const SettingEntry(
    'time-clock-enabled',
    'Time clock',
    about: 'Whether staff clock in and out, and how the hours are counted',
    also: 'punch in out shifts payroll',
  ),
  const SettingEntry(
    'time-clock',
    'Time clock',
    about: 'Whether staff clock in and out, and how the hours are counted',
    also: 'punch in out shifts payroll breaks count as time worked the pay week starts on',
    standsIn: true,
  ),
  const SettingEntry(
    'time-clock-breaks-paid',
    'Breaks count as time worked',
    under: 'time-clock-enabled',
    also: 'paid unpaid break',
  ),
  const SettingEntry(
    'time-clock-week-row',
    'The pay week starts on',
    under: 'time-clock-enabled',
    also: 'monday sunday payroll week',
  ),

  // printing
  const SettingEntry(
    'printers',
    'Printers',
    about: 'Where each station prints, and what stands in when a printer is down',
    also: 'printer epson star receipt ticket ip address network station',
  ),
  const SettingEntry(
    'printers',
    'Print log',
    spot: Spot.key('printers-log'),
    also: 'reprint history what was printed paper',
  ),
  const SettingEntry('printers', 'Add printer', spot: Spot.key('printer-add'), also: 'new printer'),
  const SettingEntry(
    'printers',
    'Find printers on the network',
    spot: Spot.key('printer-scan'),
    also: 'scan search detect look for',
  ),
  const SettingEntry(
    'printers',
    'To-go orders print whole at',
    spot: Spot.key('takeout-station'),
    also: 'takeout station bag pack expo',
  ),
  const SettingEntry(
    'printers',
    'A ticket for each bag',
    spot: Spot.key('bag-stations'),
    also: 'bags to-go sushi tray platter groups items packs station separate tickets',
  ),
  const SettingEntry(
    'printers',
    'Language',
    spot: Spot.words('Language'),
    also: 'printer language auto esc pos star epson garbled',
  ),
  const SettingEntry(
    'printers',
    'When it is down, print its tickets at',
    spot: Spot.words('When it is down, print its tickets at'),
    also: 'fallback backup broken offline out of paper',
  ),
  const SettingEntry('printers', 'Test print', spot: Spot.words('Test print'), also: 'try sample'),
  const SettingEntry('printers', 'Prints for', spot: Spot.words('Prints for'), also: 'stations which station'),
  const SettingEntry('printers', 'Tickets', spot: Spot.words('Tickets'), also: 'one for all one per station separate'),
  const SettingEntry(
    'restaurant-details',
    'Restaurant details',
    about: "The restaurant's name, address, phone, fax, email, website and hours, as its papers print them",
    also: 'top of the bill header heading business info contact letterhead location store',
  ),
  const SettingEntry('restaurant-details', 'Name', spot: Spot.key('restaurant-name'), also: 'restaurant name title'),
  const SettingEntry(
    'restaurant-details',
    'Address',
    spot: Spot.key('restaurant-address'),
    also: 'restaurant address street town city zip where',
  ),
  const SettingEntry(
    'restaurant-details',
    'Phone',
    spot: Spot.key('restaurant-phone'),
    also: 'restaurant phone number telephone call',
  ),
  const SettingEntry('restaurant-details', 'Fax', spot: Spot.key('restaurant-fax'), also: 'restaurant fax number'),
  const SettingEntry(
    'restaurant-details',
    'Email',
    spot: Spot.key('restaurant-email'),
    also: 'restaurant e-mail mail address',
  ),
  const SettingEntry(
    'restaurant-details',
    'Website',
    spot: Spot.key('restaurant-website'),
    also: 'restaurant web site url link online',
  ),
  const SettingEntry(
    'restaurant-details',
    'Hours',
    spot: Spot.key('restaurant-hours'),
    also: 'restaurant opening hours open closed times days',
  ),
  const SettingEntry(
    'print-layouts',
    'Ticket and bill layouts',
    about: 'Enable, rearrange and resize fields, add 2D barcodes and logos, and set profiles per ticket or receipt',
    also:
        'printer editor customize receipt layout template profile fields font size barcode qr code pdf417 datamatrix '
        'logo image emblem rearrange order',
  ),
  const SettingEntry(
    'print-layouts',
    'New paper profile',
    spot: Spot.key('layout-profile-add'),
    also: 'create profile receipt ticket template',
  ),
  const SettingEntry(
    'print-layouts',
    'Paper width',
    spot: Spot.key('layout-paper-width'),
    also: '80mm 58mm roll narrow wide size',
  ),
  const SettingEntry(
    'print-layouts',
    'Add element to paper',
    spot: Spot.key('layout-element-add'),
    also: '2d barcode qr code pdf417 data matrix logo image custom text suggested tip divider spacer bounding box margin grid',
  ),
  const SettingEntry(
    'print-layouts',
    'Print layout sample',
    spot: Spot.key('layout-sample'),
    also: 'test layout print preview',
  ),
  const SettingEntry(
    'bill',
    'The bill',
    about: "Where the guest's bill prints, and what stands at its foot",
    also: 'receipt check footer',
  ),
  const SettingEntry('bill', 'Bills print at', spot: Spot.key('bill-printer'), also: 'printer receipt'),
  const SettingEntry('bill', 'Foot of the bill', spot: Spot.key('bill-footer'), also: 'footer thank you message'),
  const SettingEntry('bill', 'Print a sample', spot: Spot.key('bill-sample'), also: 'test bill try'),
  const SettingEntry(
    'ticket-skips',
    'Screens that skip a station',
    about: 'Screens whose dishes print no ticket at a station, like the bar at its own',
    also: 'no ticket bar skip device',
  ),
  const SettingEntry('ticket-skips', 'Add a screen', spot: Spot.words('Add a screen'), also: 'device'),
  const SettingEntry(
    'tickets',
    'What tickets say',
    about: 'Their numbers, the other stations, PAID or NOT PAID, a table that moved, the pack sheet',
    also:
        'number the tickets of one send name on each ticket print to-go orders tell the kitchen when a table moves '
        'with a catering order',
    standsIn: true,
  ),
  const SettingEntry(
    'tickets-numbered',
    'Number the tickets of one send',
    about: '"Ticket 2 of 3", when more than one station is cooking',
    also: 'kitchen ticket count',
  ),
  const SettingEntry(
    'tickets-also-at',
    'Name the other stations on each ticket',
    about: '"Also at: Wok 2, Sushi Bar", so a cook can time a dish against them',
    also: 'kitchen ticket',
  ),
  const SettingEntry(
    'tickets-paid',
    'Print PAID or NOT PAID on to-go orders',
    about: "On the takeout station's ticket, with what is still to collect",
    also: 'kitchen ticket unpaid',
  ),
  const SettingEntry(
    'tickets-moved',
    'Tell the kitchen when a table moves',
    about: 'A MOVED slip at each station still cooking for it, with the new table',
    also: 'kitchen ticket transfer',
  ),
  const SettingEntry(
    'tickets-pack',
    'Print a pack sheet with a catering order',
    about: 'With its first tickets, where to-go orders are packed: every dish with a box to tick',
    also: 'kitchen ticket packing list checklist',
  ),

  // phones and sign-in
  const SettingEntry(
    'desk-phones',
    'Desk phones',
    about: 'Which screen each desk phone is linked to',
    also: 'pbx extension phone call caller',
  ),
  const SettingEntry('desk-add', 'Add phone', under: 'desk-phones', also: 'new desk phone extension'),
  const SettingEntry(
    'faces-enabled',
    'Sign in by face',
    about: 'Face sign-in, and each person\'s enrollment and tag',
    also: 'face recognition camera enroll tag nfc badge fob card',
  ),
  const SettingEntry(
    'hands-free-switch',
    'Switch to whoever steps up',
    about: 'A face the camera knows, or a tag at the reader, makes the screen that person\'s',
    also: 'hands-free handsfree automatic switch user',
  ),
  const SettingEntry(
    'hands-free-away-row',
    'Sign out when the camera has not seen the person for',
    under: 'hands-free-switch',
    also: 'auto sign out lock away timeout seconds minutes hands-free',
  ),
]);

/// The rows of [locationSettings] by their key: what a setting inside or under a row is said to be in.
final Map<String, SettingEntry> locationRows = {
  for (final entry in locationSettings)
    if (entry.isRow) entry.row: entry,
};

/// Settings kept on this terminal itself (`SettingsScreen`), searchable from Settings and across Location
/// settings when opened from the home screen.
final List<SettingEntry> terminalSettings = List.unmodifiable(const [
  SettingEntry(
    'terminal:device',
    'Device name',
    about: 'This terminal · unique identifier on the hub and PBX (e.g. bar1, ipad3)',
    also: 'terminal device name id hostname register screen',
  ),
  SettingEntry(
    'terminal:endpoints',
    'Hub addresses',
    about: 'This terminal · hub, standby hub and cloud URLs in failover order',
    also: 'backend server url ip address hub failover network endpoint http https find found discover look automatic',
  ),
  SettingEntry(
    'terminal:print-relay',
    'Print relay',
    about: 'This terminal · prints queued tickets when the hub cannot reach the printers',
    also: 'relay queue backup local print spooler test print',
  ),
  SettingEntry(
    'terminal:bill-printer',
    'Bill printer on this terminal',
    about: "This terminal · which receipt printer this screen's guest bills come out of",
    also: 'local bill receipt printer register bar host override',
  ),
  SettingEntry(
    'terminal:opens-on',
    'This screen opens on',
    about: 'This terminal · start on the floor map or the list of checks after signing in',
    also: 'default start screen floor map list of checks home view',
  ),
  SettingEntry(
    'terminal:pickup-board',
    'Pickup board',
    about: 'This terminal · customer-facing shelf board while nobody is signed in',
    also: 'standby shelf ready being made order board monitor',
  ),
  SettingEntry(
    'terminal:guest-display',
    'Guest display link',
    about: 'This terminal · face the guest of a linked register while nobody is signed in',
    also: 'customer facing second screen register link',
  ),
  SettingEntry(
    'terminal:kitchen-screen',
    'Kitchen screen & pass',
    about: 'This terminal · show a kitchen station or the pass while nobody is signed in',
    also: 'kds station pass expo sound chime bell',
  ),
  SettingEntry(
    'terminal:idle-lock',
    'Lock this screen when idle',
    about: 'This terminal · minutes untouched before asking who is there (PIN, face or tag)',
    also: 'idle lock timeout auto lock security minutes',
  ),
  SettingEntry(
    'terminal:sign-out-after-send',
    'Back to sign-in after sending',
    about: 'This terminal · leaving a check after sending dishes signs out on a shared screen',
    also: 'shared screen auto sign out logout send check',
  ),
  SettingEntry(
    'terminal:keep-screen-on',
    'Keep the screen on',
    about: 'This terminal · never dim or turn off the screen by itself while the app is open',
    also: 'awake stay on sleep display timeout auto lock dim screen saver wake',
  ),
  SettingEntry(
    'terminal:room-light',
    'Brightness follows the room',
    about: "This terminal · the device's own automatic brightness, by its light sensor",
    also: 'auto brightness adaptive ambient light sensor dim dark bright night display',
  ),
  SettingEntry(
    'terminal:this-screen',
    "This screen's key",
    about: 'This terminal · enroll this screen with the hub, which then knows it by a key of its own',
    also: 'enroll enrolled device key trust security hub revoke not enrolled',
  ),
  SettingEntry(
    'terminal:face-status',
    'Face sign-in camera status',
    about: "This terminal · how the hub and this device's camera stand for face sign-in",
    also: 'camera face recognition status diagnostics',
  ),
  SettingEntry(
    'terminal:phone',
    'Phone & PBX extension',
    about: 'This terminal · take restaurant calls in the app (FreePBX server, extension, secret)',
    also: 'sip voip pbx freepbx extension secret call ring push notifications allow',
  ),
  SettingEntry(
    'terminal:smoothness',
    'Smoothness',
    about: 'This terminal · frame timing and rendering diagnostics',
    also: 'fps jank lag frames performance diagnostics',
  ),
  SettingEntry(
    'terminal:mishaps',
    'What went wrong',
    about: 'This terminal · what the app could not do since it started, for whoever looks after the system',
    also: 'error errors crash crashed bug broken problem trouble fault log diagnostics',
  ),
]);

/// Personal per-staff preferences (`DisplayDialog`), searchable across Settings.
final List<SettingEntry> displaySettings = List.unmodifiable(const [
  SettingEntry(
    'display:theme',
    'Color theme',
    about: 'Display · Material 3 Expressive color palette (Indigo, Terracotta, Emerald, Ocean, Berry)',
    also: 'palette color theme seed indigo terracotta emerald ocean berry appearance display',
  ),
  SettingEntry(
    'display:text-size',
    'Text size',
    about: 'Personal display · your font scale across every terminal you sign in on',
    also: 'font size zoom small normal large larger accessibility display',
  ),
  SettingEntry(
    'display:high-contrast',
    'High contrast',
    about: 'Personal display · stronger borders and black-on-white contrast for you',
    also: 'contrast accessibility visibility lines display',
  ),
  SettingEntry(
    'display:dish-names',
    'Dish names (English / 中文)',
    about: 'Personal display · read dish names in English or Chinese on the menu and check',
    also: 'language chinese english locale translation menu display',
  ),
  SettingEntry(
    'display:my-tables',
    'Highlight my tables on the floor map',
    about: 'Personal display · keep your own tables bright and fade other servers on the map',
    also: 'mine my tables floor map fade servers display',
  ),
]);

/// Every setting row across Location, Terminal, and Personal Display by key.
final Map<String, SettingEntry> allSettingRows = {
  ...locationRows,
  for (final entry in terminalSettings)
    if (entry.isRow) entry.row: entry,
  for (final entry in displaySettings)
    if (entry.isRow) entry.row: entry,
};

/// The words of [text] as the search compares them: lower case, letters and digits, an apostrophe gone
/// ("Manager's" is "managers").
List<String> searchWords(String text) => [
  for (final word in text.toLowerCase().replaceAll(RegExp("['’]"), '').split(RegExp('[^a-z0-9]+')))
    if (word.isNotEmpty) word,
];

/// Words that say nothing about a setting: left out of what was typed when it has other words.
const _small = {'a', 'an', 'the', 'of', 'to', 'for', 'in', 'on', 'at', 'and', 'or', 'is', 'my', 'how', 'do', 'i'};

/// How well a typed word [typed] is a word [word] of a setting: 3 the word itself, 2 its start (or the
/// word with the ending of more than one, "taxes" for "tax"), 1 inside it, 0 not at all.
int _grade(String typed, String word) {
  if (typed == word) return 3;
  if (word.startsWith(typed)) return 2;
  if (word.length >= 3 && !_small.contains(word) && (typed == '${word}s' || typed == '${word}es')) return 2;
  if (typed.length >= 3 && word.contains(typed)) return 1;
  return 0;
}

/// Whether [typed] is [word] with one letter wrong, missing, added or two swapped ("recipt", "delviery"):
/// what a typing mistake leaves. Short words are not guessed at.
bool _nearly(String typed, String word) {
  if (typed.length < 4 || word.length < 4) return false;
  // a word that goes on after what was typed counts by its start
  final against = word.length > typed.length + 1 ? word.substring(0, typed.length) : word;
  return _mistakes(typed, against) <= 1;
}

/// The typing mistakes between two words (an edit distance in which two swapped letters are one mistake).
int _mistakes(String a, String b) {
  if ((a.length - b.length).abs() > 1) return 2;
  var before = List<int>.filled(b.length + 1, 0);
  var row = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final next = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final same = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
      var least = math.min(math.min(row[j] + 1, next[j - 1] + 1), row[j - 1] + (same ? 0 : 1));
      if (i > 1 && j > 1 && a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) && a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
        least = math.min(least, before[j - 2] + 1);
      }
      next[j] = least;
    }
    before = row;
    row = next;
  }
  return row[b.length];
}

/// One setting as the search reads it.
class _Read {
  _Read(this.entry, SettingEntry? holder)
    : title = searchWords(entry.title),
      also = searchWords(entry.also),
      about = searchWords(entry.about),
      holder = holder == null ? const [] : searchWords(holder.title);

  final SettingEntry entry;
  final List<String> title;
  final List<String> also;
  final List<String> about;

  /// The name of the row it is in or under.
  final List<String> holder;

  late final String squashed = title.join();
}

/// How well [typed] finds [read], 0 for not at all. Every word typed must be found somewhere: in the
/// name (worth the most), in the other words for it, in the name of the row it is in, or in what it is for.
/// [runs] is what was typed run together, with its small words and without them: a name that is one of
/// them, starts with one or has one in it counts for more. With [guessing], a word with a typing mistake
/// in it is found too.
int _score(List<String> typed, Set<String> runs, _Read read, {required bool guessing}) {
  var score = 0;
  var allInTitle = true;
  for (final word in typed) {
    var best = 0;
    var inTitle = false;
    void look(List<String> words, int worth) {
      for (final candidate in words) {
        var grade = _grade(word, candidate);
        if (grade == 0 && guessing && _nearly(word, candidate)) grade = 1;
        if (grade * worth > best) {
          best = grade * worth;
          inTitle = identical(words, read.title);
        }
      }
    }

    look(read.title, 10);
    look(read.also, 4);
    look(read.holder, 3);
    look(read.about, 2);
    if (best == 0) return 0;
    if (!inTitle) allInTitle = false;
    score += best;
  }
  if (allInTitle) score += 15;
  // the name itself, its start, or a run of it
  if (runs.contains(read.squashed)) {
    score += 60;
  } else if (runs.any(read.squashed.startsWith)) {
    score += 40;
  } else if (runs.any(read.squashed.contains)) {
    score += 20;
  }
  if (read.entry.isRow) score += 12; // of two as good, the row before what is inside one
  // and the shorter name before the longer one that only has it in it ("Voids", "Voids and comps report")
  score -= math.min(math.max(read.title.length - typed.length, 0), 5) * 2;
  return math.max(score, 1);
}

/// The settings among [among] that [typed] finds, the best match first; of two as good, the one that comes
/// first on the screen. Every word typed must be found. A word run together or split differently than the
/// screen has it is found too ("togo", "sign in"), and when nothing is found as typed, a word with a typing
/// mistake in it is. At most [most] are returned.
List<SettingEntry> findSettings(String typed, Iterable<SettingEntry> among, {int most = 40}) {
  var words = searchWords(typed);
  if (words.isEmpty) return const [];
  final asTyped = words.join();
  final telling = [
    for (final word in words)
      if (!_small.contains(word)) word,
  ];
  if (telling.isNotEmpty) words = telling;
  final whole = words.join();
  final runs = {asTyped, whole};
  final reads = [
    for (final entry in among) _Read(entry, entry.isRow ? null : allSettingRows[entry.under ?? entry.row]),
  ];
  List<SettingEntry> ranked({required bool guessing}) {
    final found = <(int, int, SettingEntry)>[];
    for (final (index, read) in reads.indexed) {
      var score = _score(words, runs, read, guessing: guessing);
      // run together or split differently than the name has it
      if (score == 0 && runs.any((run) => run.length >= 4 && read.squashed.contains(run))) score = 20;
      if (score > 0) found.add((score, index, read.entry));
    }
    found.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    return [for (final (_, _, entry) in found.take(most)) entry];
  }

  final found = ranked(guessing: false);
  return found.isNotEmpty ? found : ranked(guessing: true);
}

/// The parts of [title] that [typed] found, as (start, end) in the title, in order and not overlapping:
/// what the results show in bold.
List<(int, int)> foundIn(String typed, String title) {
  final lower = title.toLowerCase();
  final marks = <(int, int)>[];
  final words = searchWords(typed);
  for (final word in words) {
    if (_small.contains(word) && words.length > 1) continue;
    // at the start of a word first, then anywhere
    var at = -1;
    for (final match in RegExp('(^|[^a-z0-9])(${RegExp.escape(word)})').allMatches(lower)) {
      at = match.end - word.length;
      break;
    }
    if (at < 0 && word.length >= 3) at = lower.indexOf(word);
    if (at >= 0) marks.add((at, at + word.length));
  }
  marks.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final mark in marks) {
    if (merged.isNotEmpty && mark.$1 <= merged.last.$2) {
      merged[merged.length - 1] = (merged.last.$1, math.max(merged.last.$2, mark.$2));
    } else {
      merged.add(mark);
    }
  }
  return merged;
}
