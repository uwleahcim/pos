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

/// What a press the hub did not take is said as, in the box headed [pricesEndRefused]: the hub's own
/// words where it has some (the prices started meanwhile, the menu has them already, somebody took them
/// back, the hub is the standby); [pricesEndStale] for the 409 that has none; [hourOver] where the session
/// is turned away; and of a hub that does not know the call, that it is from before this.
String notEnded(ApiException err, {required String hourOver}) {
  final message = err.detail?['message'] as String?;
  return switch (err.status) {
    401 || 403 => hourOver,
    404 when err.word != Refusal.noSuchSet => pricesEndOldHub,
    405 => pricesEndOldHub,
    null when err.unsure => pricesEndUnsure,
    null => 'The hub is not answering: nothing was ended.',
    409 when message == null => pricesEndStale,
    _ => message ?? 'The prices could not be ended: ${err.message}',
  };
}

/// Whether the list is read again after a press the hub did not take: it says something else than this
/// screen did (409, 422), the set is gone from it (404 with the hub's word), or nobody knows what the hub
/// did. Not after a 404 without the word: that hub is older, and its list is as it was.
bool endReadsAgain(ApiException err) {
  final gone = err.status == 404 && err.word == Refusal.noSuchSet;
  return gone || err.unsure || err.status == 409 || err.status == 422;
}

/// Asks whether the stretch that [set] ends, a set of prices that come back, is to end now, in a box that
/// lists every price of it as the hub listed them: the price of those days to the price that comes back.
/// True where "End now" was pressed; anything else ends nothing.
Future<bool> askEndNow(BuildContext context, {required PricesAheadSet set, required DateTime now}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => _EndBox(set: set, now: now),
    ) ==
    true;

/// The box of "End now": what ends and when the prices would have come back, every price that comes back,
/// under the names the list has them under, and the two buttons. The prices scroll between the heading
/// and the buttons, which stay where they are however many there are.
class _EndBox extends StatelessWidget {
  const _EndBox({required this.set, required this.now});

  final PricesAheadSet set;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, letterSpacing: 0.6);
    var n = 0;
    Widget under(String words) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(words.toUpperCase(), style: title),
    );
    Widget price(String what, String prices) => ReportLine(what, prices, key: ValueKey('prices-end-line:${n++}'));
    return AlertDialog(
      key: const ValueKey('prices-end-box'),
      title: const Text(pricesEndTitle),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          key: const ValueKey('prices-end-list'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(endNowWords(set, now), key: const ValueKey('prices-end-says'), style: theme.textTheme.bodyMedium),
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
          child: const Text(pricesEndButton),
        ),
      ],
    );
  }
}
