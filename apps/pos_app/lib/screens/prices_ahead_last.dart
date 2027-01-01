import 'package:material_ui/material_ui.dart';

import '../prices_ahead.dart';

/// Prices kept for a stretch of days (docs/prices-ahead.md, "Prices that end by themselves"): what the
/// screen of what waits says of a last day and of the prices that come back after it, and the two boxes a
/// last day is picked and changed in. The hub keeps the last day and, as such prices start, the prices
/// that come back; nothing here reckons a price.

/// What the button of the last day says with none picked: the prices stay until somebody changes them.
const pricesAheadNoLast = 'No last day';

/// What the two boxes of a last day are headed with.
const pricesAheadLastTitle = 'Last day of these prices';

/// "Until Fri, Jan 1, 2027": what the button of the last day says with one picked.
String lastDayButtonWords(DateTime last, DateTime now) => 'Until ${startDayShort(last, now)}';

/// "Last day Friday, January 1: after it the prices from before come back": what a set kept with a last
/// day says under the day it starts.
String lastDayWords(DateTime last, DateTime now) =>
    'Last day ${startDayWords(last, now)}: after it the prices from before come back';

/// "They end the prices that started Thursday, December 31": what a set of prices that come back says under
/// the day they do.
String endsWords(DateTime began, DateTime now) => 'They end the prices that started ${startDayWords(began, now)}';

/// "Friday, January 1. The prices from before come back Saturday, January 2, as that day's service begins."
/// What the box of a last day that is set says of it.
String lastDayIsWords(DateTime last, DateTime now) =>
    '${startDayWords(last, now)}. The prices from before come back ${startDayWords(dayAfter(last), now)}, as '
    'that day\'s service begins.';

/// "3 new prices wait for Thursday, December 31. Their last day is Friday, January 1: after it the prices
/// from before come back." What is said once prices were kept with a last day.
String keptUntilSaid(int count, String day, String last) =>
    '$count ${count == 1 ? 'new price waits' : 'new prices wait'} for $day. '
    '${count == 1 ? 'Its' : 'Their'} last day is $last: after it the ${count == 1 ? 'price' : 'prices'} from '
    'before ${count == 1 ? 'comes' : 'come'} back.';

/// What the box is headed with that says a hub from before a last day kept none.
const pricesAheadNoLastKept = 'No last day was kept';

/// What a hub from before a last day is said to need, where a set that waits was to be given one.
const pricesAheadOldHubLast =
    'This hub cannot end prices by itself yet, so these have no last day: they stay until you change them. '
    'Update the hub, then give them a last day here.';

/// "3 new prices wait for Thursday, December 31, with no last day: ..." What is said once prices were kept
/// with a last day by a hub from before one, which kept them without.
String keptNoLastSaid(int count, String day) =>
    '$count ${count == 1 ? 'new price waits' : 'new prices wait'} for $day, with no last day: this hub cannot '
    'end prices by itself yet, so they stay until you change them. Update the hub, then give them a last day '
    'here.';

/// "The last day of these prices is now Friday, January 1: the prices from before come back Saturday,
/// January 2." What is said once a set that waits was given a last day, or another.
String lastDaySetSaid(DateTime last, DateTime now) =>
    'The last day of these prices is now ${startDayWords(last, now)}: the prices from before come back '
    '${startDayWords(dayAfter(last), now)}.';

/// What is said once the last day of a set was dropped.
const lastDayDroppedSaid = 'These prices have no last day now: they stay until you change them.';

/// "These prices now come back Monday, January 4." What is said once the day of prices that come back
/// was moved.
String comesBackDaySaid(String day) => 'These prices now come back $day.';

/// What the box of a last day that is set was closed with: none from now on, or another day.
enum LastDayAsked { none, another }

/// The box of a last day that is set: it says the day and when the prices from before come back, and asks
/// whether there is to be none ("No last day") or another ("Another day"). None for a box that was closed.
Future<LastDayAsked?> askLastDay(BuildContext context, {required DateTime last, required DateTime now}) =>
    showDialog<LastDayAsked>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('prices-ahead-last-ask'),
        title: const Text(pricesAheadLastTitle),
        scrollable: true,
        content: Text(lastDayIsWords(last, now), key: const ValueKey('prices-ahead-last-says')),
        actions: [
          TextButton(
            key: const ValueKey('prices-ahead-last-none'),
            onPressed: () => Navigator.of(context).pop(LastDayAsked.none),
            child: const Text(pricesAheadNoLast),
          ),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('prices-ahead-last-another'),
            onPressed: () => Navigator.of(context).pop(LastDayAsked.another),
            child: const Text('Another day'),
          ),
        ],
      ),
    );

/// Asks for the last day of prices that start on [first]: that day or one after it, up to [latest], as the
/// day they start is asked for. It opens on [was], the last day there is, where that is one of them. None
/// where no day was picked.
Future<DateTime?> pickLastDay(
  BuildContext context, {
  required DateTime first,
  required DateTime latest,
  required DateTime now,
  DateTime? was,
}) async {
  // (a day to start on that is past the last a day can be: there is one day to pick, and the hub says why not)
  final end = latest.isBefore(first) ? first : latest;
  final picked = await showDatePicker(
    context: context,
    initialDate: was == null || was.isBefore(first) || was.isAfter(end) ? first : was,
    firstDate: first,
    lastDate: end,
    currentDate: DateTime(now.year, now.month, now.day),
    helpText: pricesAheadLastTitle,
  );
  return picked == null ? null : DateTime(picked.year, picked.month, picked.day);
}
