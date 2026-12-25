import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../prices_ahead.dart';

/// Adding to prices that wait (docs/prices-ahead.md, "Add to prices that wait"): where new prices are kept
/// for a day on which prices wait already, a box asks at the press of "Keep for that day" whether the new
/// ones join those, in place of waiting as prices of their own for the same day. Added, they start and end
/// with the others, under their name.
///
/// Nothing is added before somebody says so in that box, and nothing on the menu changes either way: the
/// prices wait. The hub adds to the prices as this screen showed them (their day and their last day go
/// with what is asked), or adds nothing. Nothing here reckons a price.

/// What the box is headed with, and its three buttons.
const pricesAddTitle = 'Add to the prices that wait?';
const pricesAddButton = 'Add';
const pricesAddApart = 'Keep apart';

/// What the box is headed with that asks which of several, where prices were kept for the day more than
/// once.
const pricesAddWhichTitle = 'Add to which prices?';

/// What a refusal of the hub is headed with.
const pricesAddRefused = 'Not added';

/// What the hub's refusal of a menu that was saved meanwhile is said as: it has no words of its own.
const pricesAddStale =
    'The menu was saved since you opened it, here or at another terminal. Nothing was added. Go back, reload '
    'the menu, and type the new prices again.';

/// What a hub from before prices could be added is said to need.
const pricesAddOldHub =
    'This hub cannot add to prices that wait yet. Update the hub, or keep the new prices apart: press Keep '
    'again, then "Keep apart".';

/// What is said when the hub took the prices and no answer came back.
const pricesAddUnsure =
    'The hub took too long to answer. The prices may have been added all the same: look at the list here '
    'before you add them a second time.';

/// Where new prices are to be kept: added to [to], prices that wait already, or with none apart, as prices
/// of their own.
class KeepWhere {
  const KeepWhere.apart() : to = null;
  const KeepWhere.added(PricesAheadSet this.to);

  final PricesAheadSet? to;
}

/// What new prices kept for [day] could join: everything of [list] that waits for that day as its first,
/// in the list's order. Prices that come back on it after a stretch of days are none of them: the hub
/// keeps those by itself, and adds nothing to them.
List<PricesAheadSet> waitingFor(PricesAhead? list, DateTime day) => [
  for (final set in list?.waiting ?? const <PricesAheadSet>[])
    if (!set.comesBack && set.day == day) set,
];

/// "New Year's Eve · 3 prices · last day Fri, Jan 1, 2027", and of prices nobody named "1 price · no last
/// day · kept Dec 11 by Mike": what the box that asks which of several says of each, beside [now].
String addToWords(PricesAheadSet set, DateTime now) {
  final last = set.last;
  final words = [
    '${set.count} ${set.count == 1 ? 'price' : 'prices'}',
    last == null ? 'no last day' : 'last day ${startDayShort(last, now)}',
    // (two that nobody named may say the same days: who kept each and when tells them apart)
    if (set.name.isEmpty) 'kept${keptWords(set.by, set.savedAt, now).substring(4)}',
  ].join(' · ');
  return namedWords(set.name, words);
}

/// What the box says where [sets] (one or more) wait already for the [day] that [count] new prices are to
/// be kept for, beside [now]: what waits, what adding does and what keeping apart does. Added prices take
/// the last day and the name of the ones they join, so a [last] day picked or a [name] typed for them that
/// would not be theirs is said to go unused.
String addAskWords(
  List<PricesAheadSet> sets, {
  required int count,
  required DateTime day,
  DateTime? last,
  String name = '',
  required DateTime now,
}) {
  final one = count == 1;
  final on = startDayWords(day, now);
  final fresh = one ? 'the 1 new price' : 'the $count new prices';
  final apart = 'Kept apart, ${one ? 'it waits on its' : 'they wait on their'} own for the same day.';
  if (sets.length != 1) {
    final unused = [if (last != null) 'last day picked here', if (name.isNotEmpty) 'name typed here'];
    final not = unused.isEmpty
        ? ''
        : ' The ${unused.join(' and the ')} ${unused.length == 1 ? 'is' : 'are'} not used for ${one ? 'it' : 'them'}.';
    return 'Prices already wait for $on: they were kept ${sets.length} times, and each stands by itself in '
        'the list. Added to one, $fresh ${one ? 'starts and ends' : 'start and end'} with it.$not $apart';
  }
  final set = sets.single, ends = set.last, n = set.count;
  final until = ends == null ? 'with no last day' : 'last day ${startDayWords(ends, now)}';
  final waits = set.name.isNotEmpty
      ? '${set.name} already waits for $on: $n ${n == 1 ? 'price' : 'prices'}, $until.'
      : '$n ${n == 1 ? 'price already waits' : 'prices already wait'} for $on, $until.';
  final others = n == 1 ? 'it' : 'them';
  final added = ends == null
      ? 'Added, $fresh ${one ? 'starts' : 'start'} with $others and ${one ? 'stays' : 'stay'} until you change '
            '${one ? 'it' : 'them'}.'
      : 'Added, $fresh ${one ? 'starts and ends' : 'start and end'} with $others: the '
            '${one ? 'price from before comes' : 'prices from before come'} back '
            '${startDayWords(dayAfter(ends), now)}.';
  final unused = [
    if (last != null && last != ends) 'last day picked here (${startDayWords(last, now)})',
    if (name.isNotEmpty && name != set.name) 'name typed here',
  ];
  final not = unused.isEmpty
      ? ''
      : ' The ${unused.join(' and the ')} ${unused.length == 1 ? 'is' : 'are'} not used for ${one ? 'it' : 'them'}.';
  return '$waits $added$not $apart';
}

/// "Added: 2 new prices wait with New Year's Eve for Thursday, December 31. Their last day is Friday,
/// January 1: after it the prices from before come back." What is said once the hub added [count] prices
/// to [set], which waits for [day]; of prices nobody named, "with the others", and of ones with no last
/// day, that until the day everything rings as it does.
String addedSaid(int count, PricesAheadSet set, DateTime day, DateTime now) {
  final one = count == 1, last = set.last;
  final with_ = set.name.isEmpty ? 'the others' : set.name;
  final then = last == null
      ? 'Until then everything rings as it does now.'
      : '${one ? 'Its' : 'Their'} last day is ${startDayWords(last, now)}: after it the '
            '${one ? 'price from before comes' : 'prices from before come'} back.';
  return 'Added: $count ${one ? 'new price waits' : 'new prices wait'} with $with_ for '
      '${startDayWords(day, now)}. $then';
}

/// What an add the hub did not take is said as, in the box headed [pricesAddRefused]: the hub's own words
/// where it has some (the days of those prices were changed, one of the new prices waits already, they
/// started meanwhile or somebody took them back, the hub is the standby); [pricesAddStale] for the 409
/// that has none; [hourOver] where the session is turned away; and of a hub that does not know the call,
/// that it is from before this.
String notAdded(ApiException err, {required String hourOver}) {
  final message = err.detail?['message'] as String?;
  return switch (err.status) {
    401 || 403 => hourOver,
    404 when err.word != Refusal.noSuchSet => pricesAddOldHub,
    405 => pricesAddOldHub,
    null when err.unsure => pricesAddUnsure,
    null => 'The hub is not answering: nothing was added.',
    409 when message == null => pricesAddStale,
    _ => message ?? 'The prices could not be added: ${err.message}',
  };
}

/// Whether the list is read again after an add the hub did not take: it says something else than this
/// screen did (409: the days were changed, a price waits already, the prices started, the menu was saved),
/// the prices are gone from it (404 with the hub's word), or nobody knows what the hub did. Not after a
/// 404 without the word: that hub is older, and its list is as it was. Nor after a price it could not read.
bool addReadsAgain(ApiException err) {
  final gone = err.status == 404 && err.word == Refusal.noSuchSet;
  return gone || err.unsure || err.status == 409;
}

/// Asks where [count] new prices for [day] are to be kept, with the [last] day picked and the [name] typed
/// for them. Where nothing of [list] waits for that day, nothing is asked: they are kept apart, as always.
/// Where something does, a box says what waits and what either answer does ([addAskWords]): "Add" adds
/// them to it, "Keep apart" keeps them as prices of their own, and a box that was closed keeps nothing
/// (none). Where prices were kept for the day more than once, "Add" asks which they join.
Future<KeepWhere?> askWhereToKeep(
  BuildContext context, {
  required PricesAhead? list,
  required DateTime day,
  DateTime? last,
  String name = '',
  required int count,
  required DateTime now,
}) async {
  final sets = waitingFor(list, day);
  if (sets.isEmpty) return const KeepWhere.apart();
  final add = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('prices-add-box'),
      title: const Text(pricesAddTitle),
      // (the words scroll between the heading and the buttons where a small screen has no room for all)
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Text(
            addAskWords(sets, count: count, day: day, last: last, name: name, now: now),
            key: const ValueKey('prices-add-says'),
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('prices-add-apart'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(pricesAddApart),
        ),
        TextButton(
          key: const ValueKey('prices-add-no'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('prices-add-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(pricesAddButton),
        ),
      ],
    ),
  );
  if (add == null) return null;
  if (!add) return const KeepWhere.apart();
  if (sets.length == 1) return KeepWhere.added(sets.single);
  if (!context.mounted) return null;
  final to = await showDialog<PricesAheadSet>(
    context: context,
    builder: (context) => SimpleDialog(
      key: const ValueKey('prices-add-which'),
      title: const Text(pricesAddWhichTitle),
      children: [
        for (final set in sets)
          SimpleDialogOption(
            key: ValueKey('prices-add-to:${set.id}'),
            onPressed: () => Navigator.of(context).pop(set),
            child: Text(addToWords(set, now)),
          ),
      ],
    ),
  );
  return to == null ? null : KeepWhere.added(to);
}
