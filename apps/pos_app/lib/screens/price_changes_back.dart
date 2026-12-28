import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../day_report.dart' show dollars;
import '../price_changes.dart';
import '../prices_ahead.dart' show startDayWords;
import 'span_report.dart' show ReportLine;

/// Putting the old prices of a save back (docs/price-changes.md, "Put the old prices back"): "Put prices
/// back" under an open save of "Prices that changed" has the hub put what each price was back on the menu,
/// as one save by whoever pressed.
///
/// It changes the menu's prices, so it is somebody's press and never the screen's doing: the box here lists
/// every price that would go back, as the hub listed them, before anything is asked of the hub, and the hub
/// is told what was listed. It puts exactly that on the menu, or nothing. Nothing here reckons a price, and
/// nothing here decides which prices go back: a price goes back only where the menu still has what that
/// save left, and the hub says which those are ([PriceOfSize.back]). What stays as it is stands under them
/// with why.

/// What the button under an open save says.
const pricesBackButton = 'Put prices back';

/// What the box is headed with, and its button.
const pricesBackTitle = 'Put the old prices back?';
const pricesBackYes = 'Put back';

/// What a press that put nothing back is headed with.
const pricesBackRefused = 'Not put back';

/// What the hub's refusal of a list that is no longer what it would put on the menu is said as: the menu
/// was saved since.
const pricesBackStale =
    'The menu was saved since this list was read, here or at another terminal. Nothing was put back. The '
    'list is read again: look at the prices, then put them back again.';

/// What a hub from before old prices could be put back is said to need.
const pricesBackOldHub = 'This hub cannot put prices back yet. Update the hub.';

/// What is said when the hub took the press and no answer came back.
const pricesBackUnsure =
    'The hub took too long to answer. The prices may have been put back all the same: look at the list here '
    'before you put them back a second time.';

/// What the box is headed with, and says, where the menu editor behind holds changes nobody saved: putting
/// prices back saves the menu at the hub, and what was typed against the menu from before could not be
/// saved after it.
const pricesBackUnsavedTitle = 'Save your changes first';
const pricesBackUnsaved =
    'The menu editor holds changes that are not saved. Putting prices back changes the menu at the hub, and '
    'your changes could not be saved after that. Go back and press Save. Then put these prices back.';

/// What is said of a save none of whose prices would go back: the hub's own words for it.
const pricesBackNothing = 'There is nothing to put back: the menu has none of these prices as that change left them.';

/// What is said of the save that began a stretch of days whose end still waits ([PriceSave.ends]): the
/// hub's own words for it. Its prices end by themselves, and before their day they are ended where the
/// stretches are listed, which also writes down that the stretch is over.
String endsByItselfWords(DateTime ends, DateTime now) =>
    'These prices end by themselves: the prices from before come back on ${startDayWords(ends, now)}. '
    'To have them back now, press End now under "Prices come back" on "Start on a day".';

/// "Put back: the 3 old prices are on the menu again." What is said once the hub put them there.
String putBackSaid(int count) =>
    'Put back: the ${count == 1 ? '1 old price is' : '$count old prices are'} on the menu again.';

/// What the box says over the prices: how many go back and as whose save, that what is rung keeps its
/// price, and how many stay as they are.
String putBackWords({required int back, required int stay}) {
  final go = back == 1
      ? 'The 1 price below goes back to what it was before this change'
      : 'The $back prices below go back to what they were before this change';
  final rest = switch (stay) {
    0 => '',
    1 => ' 1 price stays as it is: it is the last line.',
    _ => ' $stay prices stay as they are: they are the last lines.',
  };
  return '$go, as one save of yours. What is rung already keeps its price.$rest';
}

/// A line of a save as the box says it: [what] it is the price of, the [amount] at the end of the line,
/// and of a price that stays as it is [why].
class BackLine {
  const BackLine(this.what, this.amount, {this.why = ''});

  /// A size or an option whose price goes back, from the price the menu has to the price it had, as
  /// every list of prices says a change: "$10.95 to $9.95".
  factory BackLine.goes(String what, {required String from, required String back}) =>
      BackLine(what, wasToNow(from, back));

  /// One whose price stays as it is, with why: the menu has it no longer, or prices it another way than
  /// that save did ([has] is none; of a price a menu had of its own, [own], it has none there now); it has
  /// the old price already; a later save priced it again; or what it was is no price the hub puts on a menu.
  factory BackLine.stays(
    String what, {
    required bool gone,
    bool own = false,
    String? has,
    required String was,
    required String now,
  }) => switch (has) {
    null => BackLine(
      what,
      '',
      why: gone
          ? 'No longer on the menu'
          : own
          ? 'Has no price of its own there now'
          : 'Priced another way now',
    ),
    _ when has == was => BackLine(what, dollars(has), why: 'Has its old price already'),
    _ when has != now => BackLine(what, dollars(has), why: 'Changed again since'),
    _ => BackLine(what, dollars(has), why: 'Its old price cannot be put back'),
  };

  final String what;
  final String amount;
  final String why;
}

/// What the box lists of [save], in the hub's order: the prices that go back under the names the list has
/// them under (a category, the options of a group), and after them the ones that stay as they are.
({List<(String, List<BackLine>)> goes, List<BackLine> stays}) backLines(PriceSave save) {
  final goes = <(String, List<BackLine>)>[];
  final stays = <BackLine>[];
  for (final (category, sizes) in save.byCategory) {
    final under = <BackLine>[];
    for (final size in sizes) {
      if (size.back case final back? when size.id.isNotEmpty) {
        under.add(BackLine.goes(size.what, from: size.has ?? size.now, back: back));
      } else {
        stays.add(
          BackLine.stays(
            size.whole, // (under no heading of its own it says which menu's own price it is)
            gone: size.dish == null,
            own: size.menu != null,
            has: size.has,
            was: size.was,
            now: size.now,
          ),
        );
      }
    }
    if (under.isNotEmpty) goes.add((category ?? 'Dishes', under));
  }
  for (final (group, options) in save.byGroup) {
    final under = <BackLine>[];
    for (final option in options) {
      if (option.back case final back? when option.id.isNotEmpty) {
        under.add(BackLine.goes(option.option, from: option.has ?? option.now, back: back));
      } else {
        // (two groups may each have a "Shrimp": under no heading of its own it says whose it is)
        final what = group == null ? option.option : '$group: ${option.option}';
        stays.add(BackLine.stays(what, gone: group == null, has: option.has, was: option.was, now: option.now));
      }
    }
    if (under.isNotEmpty) goes.add((group == null ? 'Options' : 'Options: $group', under));
  }
  return (goes: goes, stays: stays);
}

/// What a press the hub did not take is said as, in the box headed [pricesBackRefused]: the hub's own
/// words where it has some (the stretch ends by itself, nothing would go back, the save is not in the list
/// any more); [pricesBackStale] for the 409 that has none; [hourOver] where the session is turned away; and
/// of a hub that does not know the call, that it is from before this.
String notPutBack(ApiException err, {required String hourOver}) {
  final message = err.detail?['message'] as String?;
  return switch (err.status) {
    401 || 403 => hourOver,
    404 when err.word != Refusal.noSuchSave => pricesBackOldHub,
    405 => pricesBackOldHub,
    null when err.unsure => pricesBackUnsure,
    null => 'The hub is not answering: nothing was put back.',
    409 when message == null => pricesBackStale,
    _ => message ?? 'The prices could not be put back: ${err.message}',
  };
}

/// Whether the list is read again after a press the hub did not take: it says something else than this
/// screen did (409, 422), the save is gone from it (404 with the hub's word), or nobody knows what the hub
/// did. Not after a 404 without the word: that hub is older, and its list is as it was.
bool backReadsAgain(ApiException err) {
  final gone = err.status == 404 && err.word == Refusal.noSuchSave;
  return gone || err.unsure || err.status == 409 || err.status == 422;
}

/// Asks whether the old prices of [save] are to go back, in a box that lists every price that would, as
/// the hub listed them, and under them what stays as it is. True where "Put back" was pressed; anything
/// else puts nothing back.
Future<bool> askPutBack(BuildContext context, {required PriceSave save}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => _BackBox(save: save),
    ) ==
    true;

/// The box of "Put prices back": how many prices go back, every one of them from the price the menu has
/// to the price it had, then the ones that stay with why, and the two buttons. The prices scroll between
/// the heading and the buttons, which stay where they are however many there are; a raise of the whole
/// menu is hundreds of lines, so they are built as they come into view.
class _BackBox extends StatelessWidget {
  const _BackBox({required this.save});

  final PriceSave save;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary, letterSpacing: 0.6);
    final lines = backLines(save);
    final back = [for (final (_, under) in lines.goes) ...under].length;
    Widget under(String words) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(words.toUpperCase(), style: title),
    );
    var n = 0, m = 0;
    final rows = <Widget>[
      Text(
        putBackWords(back: back, stay: lines.stays.length),
        key: const ValueKey('prices-back-says'),
        style: theme.textTheme.bodyMedium,
      ),
      for (final (name, prices) in lines.goes) ...[
        under(name),
        for (final line in prices) ReportLine(line.what, line.amount, key: ValueKey('prices-back-line:${n++}')),
      ],
      if (lines.stays.isNotEmpty) under(lines.stays.length == 1 ? 'Stays as it is' : 'Stay as they are'),
      for (final line in lines.stays)
        ReportLine(line.what, line.amount, under: line.why, key: ValueKey('prices-back-stays:${m++}')),
    ];
    return AlertDialog(
      key: const ValueKey('prices-back-box'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      title: const Text(pricesBackTitle),
      content: SizedBox(
        width: 360,
        child: ListView.builder(
          key: const ValueKey('prices-back-list'),
          shrinkWrap: true,
          itemCount: rows.length,
          itemBuilder: (context, at) => rows[at],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('prices-back-no'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('prices-back-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(pricesBackYes),
        ),
      ],
    );
  }
}
