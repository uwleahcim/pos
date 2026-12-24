import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../prices_ahead.dart';
import 'span_report.dart' show ReportLine;

/// Ending a stretch of days before its last day (docs/prices-ahead.md, "End holiday prices early"): the
/// prices that come back after it wait as a set, and "End now" under that set has the hub put them on the
/// menu at once, in place of on their day.
///
/// It is the one thing on the screen of what waits that changes the menu's prices, so it is somebody's
/// press and never the screen's doing: the box here lists every price that comes back, as the hub listed
/// them, before anything is asked of the hub, and the hub is told what was listed. It puts exactly that on
/// the menu, or nothing. Nothing here reckons a price.
///
/// Starting prices that wait for their first day before that day is the same press ("Start prices early"
/// in that guide): "Start now" under such a set, the same box with every price first, and the hub told
/// what was listed. Only the words differ ([NowWords]).

/// What the button under an open set of prices that come back says, and the button of the box.
const pricesEndButton = 'End now';

/// What the box is headed with.
const pricesEndTitle = 'End these prices now?';

/// What a refusal of the hub is headed with.
const pricesEndRefused = 'Not ended';

/// What the hub's refusal of a list that is no longer what it would put on the menu is said as: the menu
/// was saved since, or the set was changed.
const pricesEndStale =
    'The menu was saved or these prices were changed since this list was read, here or at another terminal. '
    'Nothing was ended. The list is read again: look at the prices, then end them again.';

/// What a hub from before a stretch could be ended early is said to need.
const pricesEndOldHub = 'This hub cannot end prices early yet. Update the hub.';

/// What is said when the hub took the press and no answer came back.
const pricesEndUnsure =
    'The hub took too long to answer. The prices may have been ended all the same: look at the list here '
    'before you end them a second time.';

/// What the box is headed with, and says, where the menu editor behind holds changes nobody saved: ending
/// saves the menu at the hub, and what was typed against the menu from before could not be saved after it.
const pricesEndUnsavedTitle = 'Save your changes first';
const pricesEndUnsaved =
    'The menu editor holds changes that are not saved. Ending these prices changes the menu at the hub, and '
    'your changes could not be saved after that. Go back and press Save, or keep the new prices for a day '
    'here. Then end these prices.';

/// What the button under an open set of prices that wait for their first day says, and the button of the
/// box.
const pricesStartButton = 'Start now';

/// What that box is headed with, and a refusal of the hub.
const pricesStartTitle = 'Start these prices now?';
const pricesStartRefused = 'Not started';

/// The same four of prices that are started: the list is no longer what the hub would put on the menu,
/// the hub is from before this, it took the press and did not answer, and the editor holds changes.
const pricesStartStale =
    'The menu was saved or these prices were changed since this list was read, here or at another terminal. '
    'Nothing was started. The list is read again: look at the prices, then start them again.';
const pricesStartOldHub = 'This hub cannot start prices early yet. Update the hub.';
const pricesStartUnsure =
    'The hub took too long to answer. The prices may have been started all the same: look at the list here '
    'before you start them a second time.';
const pricesStartUnsaved =
    'The menu editor holds changes that are not saved. Starting these prices changes the menu at the hub, and '
    'your changes could not be saved after that. Go back and press Save, or keep the new prices for a day '
    'here. Then start these prices.';

/// The words of the press that starts a set now, of each of the two kinds of set that have one: prices
/// that come back after a stretch of days ([end], which ends that stretch) and prices that wait for their
/// first day ([start]).
class NowWords {
  const NowWords._({
    required this.button,
    required this.title,
    required this.refused,
    required this.stale,
    required this.oldHub,
    required this.unsure,
    required this.unsaved,
    required this.down,
    required this.could,
    required this.says,
    required this.said,
  });

  /// The words of [set]'s press.
  factory NowWords.of(PricesAheadSet set) => set.comesBack ? end : start;

  static const end = NowWords._(
    button: pricesEndButton,
    title: pricesEndTitle,
    refused: pricesEndRefused,
    stale: pricesEndStale,
    oldHub: pricesEndOldHub,
    unsure: pricesEndUnsure,
    unsaved: pricesEndUnsaved,
    down: 'The hub is not answering: nothing was ended.',
    could: 'The prices could not be ended',
    says: endNowWords,
    said: endedSaid,
  );

  static const start = NowWords._(
    button: pricesStartButton,
    title: pricesStartTitle,
    refused: pricesStartRefused,
    stale: pricesStartStale,
    oldHub: pricesStartOldHub,
    unsure: pricesStartUnsure,
    unsaved: pricesStartUnsaved,
    down: 'The hub is not answering: nothing was started.',
    could: 'The prices could not be started',
    says: startNowWords,
    said: startedSaid,
  );

  /// The button under the set and of the box, the box's heading, and the heading of a refusal.
  final String button, title, refused;

  /// What is said of a list that is no longer what the hub would put on the menu, of a hub from before
  /// this, of a press the hub took and did not answer, and while the editor holds changes nobody saved.
  final String stale, oldHub, unsure, unsaved;

  /// What is said of a hub that was never reached, and what a refusal with no words of the hub's begins
  /// with.
  final String down, could;

  /// What the box says over the prices, and what is said once the hub put that many on the menu.
  final String Function(PricesAheadSet set, DateTime now) says;
  final String Function(int count) said;
}

/// "New Year's Eve ends now.", and of prices nobody named "The prices that started Thursday, December 31
/// end now."; then how many prices are back at once and on what day they would have been, and that what
/// is rung keeps its price. What the box says over the prices that come back.
String endNowWords(PricesAheadSet set, DateTime now) {
  final began = set.backFrom, day = set.day;
  final what = set.name.isNotEmpty
      ? '${set.name} ends now.'
      : began == null
      ? 'These prices end now.'
      : 'The prices that started ${startDayWords(began, now)} end now.';
  final many = set.count == 1 ? 'The 1 price below is' : 'The ${set.count} prices below are';
  final not = day == null ? '' : ', not on ${startDayWords(day, now)}';
  return '$what $many back on the menu at once$not. What is rung already keeps its price.';
}

/// "Ended: the 3 prices from before are back on the menu." What is said once the hub put them there.
String endedSaid(int count) =>
    'Ended: the ${count == 1 ? '1 price from before is' : '$count prices from before are'} back on the menu.';

/// "New Year's Eve starts now.", and of prices nobody named "These prices start now."; then how many
/// prices are on the menu at once and on what day they would have been, of a set with a last day that it
/// keeps it, and that what is rung keeps its price. What the box says over prices that wait for their
/// first day.
String startNowWords(PricesAheadSet set, DateTime now) {
  final day = set.day, last = set.last;
  final what = set.name.isNotEmpty ? '${set.name} starts now.' : 'These prices start now.';
  final many = set.count == 1 ? 'The 1 price below is' : 'The ${set.count} prices below are';
  final not = day == null ? '' : ', not on ${startDayWords(day, now)}';
  final until = last == null
      ? ''
      : ' Their last day stays ${startDayWords(last, now)}: the prices from before come back the day after.';
  return '$what $many on the menu at once$not.$until What is rung already keeps its price.';
}

/// "Started: the 3 prices are on the menu now." What is said once the hub put them there.
String startedSaid(int count) => 'Started: the ${count == 1 ? '1 price is' : '$count prices are'} on the menu now.';

/// What a press the hub did not take is said as, in the box headed [NowWords.refused]: the hub's own
/// words where it has some (the prices started meanwhile, the menu has them already, somebody took them
/// back, the hub is the standby); [NowWords.stale] for the 409 that has none; [hourOver] where the session
/// is turned away; and of a hub that does not know the call, that it is from before this. In the [words]
/// of the press: of an end where none are given.
String notEnded(ApiException err, {required String hourOver, NowWords words = NowWords.end}) {
  final message = err.detail?['message'] as String?;
  return switch (err.status) {
    401 || 403 => hourOver,
    404 when err.word != Refusal.noSuchSet => words.oldHub,
    405 => words.oldHub,
    null when err.unsure => words.unsure,
    null => words.down,
    409 when message == null => words.stale,
    _ => message ?? '${words.could}: ${err.message}',
  };
}

/// Whether the list is read again after a press the hub did not take: it says something else than this
/// screen did (409, 422), the set is gone from it (404 with the hub's word), or nobody knows what the hub
/// did. Not after a 404 without the word: that hub is older, and its list is as it was.
bool endReadsAgain(ApiException err) {
  final gone = err.status == 404 && err.word == Refusal.noSuchSet;
  return gone || err.unsure || err.status == 409 || err.status == 422;
}

/// Asks whether [set] is to start now, in a box that lists every price of it as the hub listed them: of
/// a set of prices that come back, which ends its stretch, the price of those days to the price that comes
/// back; of prices that wait for their first day, the price the menu has to the new one. True where the
/// button of the box ("End now", "Start now") was pressed; anything else starts nothing.
Future<bool> askEndNow(BuildContext context, {required PricesAheadSet set, required DateTime now}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => _EndBox(set: set, now: now),
    ) ==
    true;

/// The box of "End now" and of "Start now": what ends or starts and on what day it would have by itself,
/// every price of the set, under the names the list has them under, and the two buttons. The prices
/// scroll between the heading and the buttons, which stay where they are however many there are.
class _EndBox extends StatelessWidget {
  const _EndBox({required this.set, required this.now});

  final PricesAheadSet set;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), words = NowWords.of(set);
    final title = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, letterSpacing: 0.6);
    var n = 0;
    Widget under(String words) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(words.toUpperCase(), style: title),
    );
    Widget price(String what, String prices) => ReportLine(what, prices, key: ValueKey('prices-end-line:${n++}'));
    return AlertDialog(
      key: const ValueKey('prices-end-box'),
      title: Text(words.title),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          key: const ValueKey('prices-end-list'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(words.says(set, now), key: const ValueKey('prices-end-says'), style: theme.textTheme.bodyMedium),
              for (final (category, sizes) in set.byCategory) ...[
                under(category ?? 'Dishes'),
                for (final size in sizes) price(size.what, size.prices),
              ],
              for (final (group, options) in set.byGroup) ...[
                under(group == null ? 'Options' : 'Options: $group'),
                for (final option in options) price(option.option, option.prices),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('prices-end-no'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('prices-end-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(words.button),
        ),
      ],
    );
  }
}
