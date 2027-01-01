import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../day_report.dart' show dollars;
import '../live.dart';
import '../money.dart' show cents, money, typedCents;
import '../price_changes.dart' show shortDayWords;
import '../prices_ahead.dart';
import 'compact.dart';
import 'expressive.dart';
import 'fold_away.dart';
import 'not_read.dart';
import 'prices_ahead_add.dart';
import 'prices_ahead_again.dart';
import 'prices_ahead_end.dart';
import 'prices_ahead_last.dart';
import 'prices_ahead_name.dart';
import 'reading_column.dart';
import 'say.dart';
import 'span_report.dart' show ReportLine;

/// New prices that start on a day (docs/prices-ahead.md): the prices that stand in the boxes of the page
/// of every price are kept for a day picked here, and the hub puts them on the menu by itself as that
/// day's service begins. Until then everything rings as it does. Under that, the sets that wait: each with
/// its day, who kept it and every price as the menu has it now and as it will be, to read, to print, to
/// change (one price, a price taken out, or the day) and to take back before the day.
///
/// Prices may be kept with a last day (`prices_ahead_last.dart`): the hub then keeps, as they start, the
/// prices the menu had before, to come back the day after it. Those wait in the list like every set, under
/// words that say what they are, and are changed and taken back the same way: taken back, the prices of
/// those days stay.
///
/// Under the sets that wait, the prices that were kept with a last day and whose days are over
/// (`prices_ahead_again.dart`): each to open to its prices, said against the menu of now, and to keep again
/// for new days. They come with the list, and a hub that lists none has no such part.
///
/// Prices may be kept under a name (`prices_ahead_name.dart`), "New Year's Eve": every heading then says it
/// beside the days. A set that is kept already, waiting or ended, is named, named anew or left with no
/// name from a button under it. A name is a label: no price and no day hangs on it.
///
/// The hub keeps the sets and decides everything in the list ([PricesAhead]); this screen shows it. Nothing
/// here changes the menu, and nothing is sent anywhere: the menu on the website and a printed menu are
/// changed by whoever keeps them.
///
/// Nothing on the screen moves by itself (docs/nothing-shifts.md): the words over the two buttons have the
/// room of what they say once the prices are kept, the button of the day is as wide whatever day it says,
/// the box of a name is there from the start, and a set kept, named or started at another terminal while
/// the list is up is a mark on the button that reads it again.
///
/// Opened from the menu editor's page of every price, with the manager's session the editor has.
class PricesAheadScreen extends StatefulWidget {
  const PricesAheadScreen({
    super.key,
    required this.api,
    required this.token,
    this.signIn,
    this.fresh = const [],
    this.revision = 0,
    this.onKept,
    this.onWaiting,
    this.unsaved,
    this.onEnded,
    this.now,
  });

  final PosApi api;

  /// The manager's session, read each time it is used: the editor signs in again when its hour is over.
  final String Function() token;

  /// Asks for the manager's PIN again where the hub says the hour is over while prices are being kept, so
  /// that what was typed is not lost; true once signed in. Without it the screen says the hour is over.
  final Future<bool> Function()? signIn;

  /// The new prices that stand in the boxes of the page of every price: what "Keep for that day" keeps.
  final List<PriceToKeep> fresh;

  /// The menu's revision as the editor read it: the prices were typed against that menu.
  final int revision;

  /// The prices were kept: the page puts its boxes back to the prices the menu has, so that Save does not
  /// save them for today as well.
  final VoidCallback? onKept;

  /// What waits, each time the hub says: the page says each price of it beside its box, and marks its
  /// button with how many sets there are.
  final ValueChanged<PricesAhead>? onWaiting;

  /// Whether the menu editor behind holds changes nobody saved, asked at each press of "End now" and of
  /// "Start now": either saves the menu at the hub, after which those could not be saved, so nothing is
  /// ended or started while it says so (prices_ahead_end.dart).
  final bool Function()? unsaved;

  /// Prices were ended or started at a press here, so the menu has others: the editor behind reads it again.
  final VoidCallback? onEnded;

  /// What time it is, for the first day that can be picked and for "today"; the device's clock when left out.
  final DateTime Function()? now;

  @override
  State<PricesAheadScreen> createState() => _PricesAheadScreenState();
}

/// What the page of every price hands over to open [PricesAheadScreen]: the hub, and the manager's session
/// of whoever opened the page.
class AheadDoor {
  const AheadDoor({required this.api, required this.token, this.signIn, this.now});

  final PosApi api;

  /// The manager's session, read each time it is used.
  final String Function() token;

  /// Asks for the manager's PIN again; true once signed in ([PricesAheadScreen.signIn]).
  final Future<bool> Function()? signIn;

  /// What time it is; the device's clock when left out.
  final DateTime Function()? now;
}

/// What the screen says when the hub turns the session away.
const pricesAheadHourOver = "The manager's hour here is over: go back and open the menu editor again.";

/// What a hub from before prices could be kept for a day is said to need.
const pricesAheadOldHub = 'This hub cannot keep prices for a day yet. Update the hub.';

/// What a hub from before a set that waits could be changed is said to need.
const pricesAheadOldHubChange = 'This hub cannot change prices that wait yet. Update the hub.';

/// What a hub from before it kept the prices menus have of their own for a day is said to need.
const pricesAheadOldHubMenus = "This hub cannot keep a menu's own prices for a day yet. Update the hub.";

/// What the line under the box of a price says of what is none, as a price box of the menu editor does.
const pricesAheadNoPrice = 'Not a price';

/// What the box of a price says where it is the only one its set has: such a set is taken back whole.
const pricesAheadOnlyPrice = 'It is the only price kept for that day: to drop it, take the prices back.';

/// The most a price may be, in cents, as the hub takes one for a day (`MOST_PRICE`): what the box of a price
/// takes on the page of every price.
const pricesAheadMostCents = 9999999;

/// What the note at the top says.
const pricesAheadNote =
    'New prices kept here start by themselves on the day you pick, as that day\'s service begins at 4 in '
    'the morning. Until then everything rings at the price it has now, and before the day you can change '
    'them or take them back. Kept with a last day, they end by themselves: the prices from before come '
    'back the day after it. The menu on your website and a printed menu are not changed from here, and '
    'nothing is sent anywhere.';

/// What stands where the count of new prices would, with none in the boxes, and how to get some there.
const pricesAheadNoneFresh = 'No box holds a new price';
const pricesAheadNoneFreshHow =
    'To start prices on a day: go back, type the new prices in their boxes or raise them by a percent, and '
    'come here before you press Save.';

/// What stands under the count of new prices.
const pricesAheadFreshHow =
    'Pick the day they start, then keep them for it. For a few days only, like a holiday, pick a last day '
    'too. The boxes go back to the prices of today, and nothing changes until the day they start.';

/// What the hub's refusal of a menu that was saved meanwhile is said as: it has no words of its own.
const pricesAheadStale =
    'The menu was saved since you opened it, here or at another terminal. Go back, reload the menu, and type '
    'the new prices again.';

/// What is said when the hub took the prices and no answer came back.
const pricesAheadUnsure =
    'The hub took too long to answer. The prices may have been kept all the same: look at the list here '
    'before you keep them a second time.';

/// What is said when the hub took a change to a set that waits and no answer came back.
const pricesAheadChangeUnsure =
    'The hub took too long to answer. The change may have been made all the same: look at the list here '
    'before you change it a second time.';

/// "Changed today by Holly", "Changed Dec 20 by Holly", "Changed Dec 20": who last changed a set while it
/// waited and when, beside [now].
String changedWords(String by, DateTime at, DateTime now) =>
    'Changed ${shortDayWords(at, now)}${by.isEmpty ? '' : ' by $by'}';

/// "Chicken Wings, 6 pieces: $12.50 from Friday, January 1." What is said once a price that waits was changed.
String priceChangedSaid(String what, String price, String day) => '$what: ${dollars(price)} from $day.';

/// "Brown rice is out of these prices and stays at $1.00." What is said once a price was taken out of a set.
String priceOutSaid(String what, String has) => '$what is out of these prices and stays at ${dollars(has)}.';

/// "These prices now start Monday, January 4." What is said once the day of a set was moved.
String dayChangedSaid(String day) => 'These prices now start $day.';

/// "3 new prices wait for Friday, January 1. Until then everything rings as it does now."
String keptSaid(int count, String day) =>
    '$count ${count == 1 ? 'new price waits' : 'new prices wait'} for $day. Until then everything rings as it '
    'does now.';

/// A line of the list under the note and the box of the new prices: the heading of a set, and under an
/// open one its buttons, the names its prices stand under and the prices.
sealed class _Line {
  const _Line(this.set);
  final PricesAheadSet set;
}

class _Head extends _Line {
  const _Head(super.set, {required this.first, required this.underPrices});
  final bool first;

  /// The set listed before it is open: this heading stands under that one's last price.
  final bool underPrices;
}

class _Acts extends _Line {
  const _Acts(super.set);
}

class _Title extends _Line {
  const _Title(super.set, this.n, this.words);
  final int n;
  final String words;
}

class _Price extends _Line {
  const _Price(super.set, this.n, this.what, this.prices, {required this.waits, required this.was, String? whole})
    : whole = whole ?? what;
  final int n;
  final String what;
  final String prices;

  /// What it is the price of where no heading says whose it is: a menu's own names the menu.
  final String whole;

  /// What the hub is asked for it by where its price is changed (what it is, and the hub's name for it), and
  /// the price that waits. A hub from before a set could be changed names none (the id is empty), and the
  /// line is read only.
  final PriceToKeep waits;

  /// What the menu has for it now, as the hub wrote the amount.
  final String was;
}

/// What the box of a price was closed with: the price that is to wait from now on, or none to take it out.
class _Asked {
  const _Asked.price(String this.price);
  const _Asked.out() : price = null;
  final String? price;
}

class _PricesAheadScreenState extends State<PricesAheadScreen> {
  PricesAhead? _list; // what the hub listed, once it answered
  String? _stopped; // why the list could not be read
  bool _old = false; // a hub from before prices were kept for a day
  bool _reading = false;
  int _asked = 0;
  bool _news = false; // the hub lists something else since: a mark on the button that reads it again
  final _open = <int>{}; // the sets opened to their prices, by the hub's number for each
  final _printing = <int>{}; // the sets a print is being asked for
  final _taking = <int>{}; // the sets being taken back
  final _changing = <int, String>{}; // the sets a change is being asked for, each with what: "day", or a price's name
  late List<PriceToKeep> _fresh = widget.fresh; // the new prices not kept yet
  DateTime? _day; // the day picked for them
  DateTime? _last; // their last day, where they are kept for a stretch of days
  final _name = TextEditingController(); // what they are to be called, where a name is typed
  bool _keeping = false;
  int? _againing; // the set that ran which is being kept again: `_keeping` is set with it
  late final _told = Paced(const Duration(seconds: 1), _hear);
  StreamSubscription<LiveChange>? _live;

  DateTime get _now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _live = widget.api.live.changes.listen((change) {
      if (change.menu || change.pricesAhead || change.everything) _told();
    });
    unawaited(_read());
  }

  @override
  void dispose() {
    unawaited(_live?.cancel());
    _told.cancel();
    _name.dispose();
    super.dispose();
  }

  /// Everything a list says, in one line: two lists that say the same are the same list.
  static String _mark(PricesAhead list) => [
    for (final set in list.waiting) ...[
      '${set.id}',
      '${set.day}',
      set.by,
      '${set.changedAt}',
      set.changedBy,
      '${set.last}',
      '${set.backFrom}',
      set.name,
      for (final size in set.sizes) '${size.category}/${size.whole}/${size.prices}',
      for (final option in set.options) '${option.group}/${option.option}/${option.prices}',
    ],
    // (and what ran, which reads otherwise once the menu is saved or another stretch is over)
    for (final PricesThatRan(:set, :of) in list.ran ?? const <PricesThatRan>[]) ...[
      'ran ${set.id}',
      '$of',
      set.name,
      for (final size in set.sizes) '${size.category}/${size.whole}/${size.prices}',
      for (final option in set.options) '${option.group}/${option.option}/${option.prices}',
    ],
  ].join('|');

  /// What the hub says wait is on the screen from now on, and the page behind is told.
  void _show(PricesAhead list, {Set<int> open = const {}}) {
    setState(() {
      // (a set that is gone leaves its number here: the hub gives a number once, so it opens nothing again)
      _open.addAll(open);
      _list = list;
      _old = false;
      _news = false;
      _reading = false;
      _stopped = null;
    });
    widget.onWaiting?.call(list);
  }

  /// Reads the list: as the screen opens, and when somebody asks for it again.
  Future<void> _read() async {
    final ask = ++_asked;
    setState(() {
      _stopped = null;
      _reading = true;
    });
    try {
      final list = await widget.api.pricesAhead(widget.token());
      if (!mounted || ask != _asked) return;
      // The soonest set is open as the list comes up the first time.
      final soonest = _list == null ? list.waiting.firstOrNull?.id : null;
      _show(list, open: {?soonest});
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() {
        _reading = false;
        _old = err.status == 404;
        _stopped = switch (err.status) {
          401 || 403 => pricesAheadHourOver,
          404 => pricesAheadOldHub,
          null => 'The hub is not answering.',
          _ => (err.detail?['message'] as String?) ?? err.message,
        };
      });
    }
  }

  /// The hub says that what waits changed (a set kept, changed or taken back, here or at another terminal)
  /// or that the menu was saved (a set started, or it may be the 86 board): the list is read behind
  /// the one that is up, and where it says something else the button that reads it again is marked. Nothing
  /// in the list moves for it. A read that fails says nothing: the button says what is wrong when pressed.
  Future<void> _hear() async {
    final shown = _list;
    if (shown == null || _reading || _keeping) return;
    final ask = _asked;
    try {
      final list = await widget.api.pricesAhead(widget.token());
      if (!mounted || ask != _asked) return;
      final news = _mark(list) != _mark(shown);
      if (news != _news) setState(() => _news = news);
    } on ApiException {
      return;
    }
  }

  void _say(String words) {
    ScaffoldMessenger.of(context).say(SnackBar(key: const ValueKey('prices-ahead-said'), content: Text(words)));
  }

  /// What could not be done, in a box to read and close: the hub's own words where it has some.
  Future<void> _refused(String title, String words) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('prices-ahead-refused'),
      title: Text(title),
      content: Text(words, key: const ValueKey('prices-ahead-refused-words')),
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
    ),
  );

  Future<void> _pickDay() async {
    final now = _now;
    final first = firstStartDay(now);
    // (with a last day picked, they start on it at the latest)
    final last = _startsBy(_last, now);
    final was = _day;
    final picked = await showDatePicker(
      context: context,
      initialDate: was == null || was.isBefore(first) || was.isAfter(last) ? first : was,
      firstDate: first,
      lastDate: last,
      currentDate: DateTime(now.year, now.month, now.day),
      helpText: 'New prices start on',
    );
    if (picked == null || !mounted) return;
    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
  }

  /// The latest day prices with the last day [ends] can start on: that day, and without one (or with one
  /// that is over) the latest a day can be.
  static DateTime _startsBy(DateTime? ends, DateTime now) {
    final latest = lastStartDay(now);
    return ends == null || ends.isBefore(firstStartDay(now)) || ends.isAfter(latest) ? latest : ends;
  }

  /// The last day of the new prices: picked where there is none; where one is picked, a box asks whether
  /// there is to be none or another.
  Future<void> _pickLast() async {
    final day = _day;
    if (day == null) return;
    final was = _last;
    if (was != null) {
      final asked = await askLastDay(context, last: was, now: _now);
      if (asked == null || !mounted) return;
      if (asked == LastDayAsked.none) {
        setState(() => _last = null);
        return;
      }
    }
    final picked = await pickLastDay(context, first: day, latest: lastStartDay(_now), now: _now, was: was);
    if (picked == null || !mounted) return;
    setState(() => _last = picked);
  }

  /// Asks the hub for something with the manager's session; where it says the manager's hour is over, the
  /// PIN is asked for once and the same is asked for with the new session, so what was typed is not lost.
  Future<PricesAhead> _signedIn(Future<PricesAhead> Function() ask) async {
    try {
      return await ask();
    } on ApiException catch (err) {
      final signIn = widget.signIn;
      if (err.status != 401 || signIn == null || !mounted || !await signIn()) rethrow;
      return ask();
    }
  }

  /// Asks the hub to keep the new prices for [day], and with [last] for the days up to that one, under
  /// [name] where one was typed.
  Future<PricesAhead> _send(DateTime day, DateTime? last, String name) => _signedIn(
    () => widget.api.keepPricesAhead(
      widget.token(),
      day: dayText(day),
      last: last == null ? null : dayText(last),
      name: name.isEmpty ? null : name,
      prices: _fresh,
      revision: widget.revision,
    ),
  );

  Future<void> _keep() async {
    final day = _day, last = _last;
    if (day == null || _fresh.isEmpty || _keeping) return;
    // (a hub from before it kept the prices menus have of their own is asked for nothing: all stay in their boxes)
    final own = _fresh.any((price) => price.kind == PriceToKeep.ofMenu);
    if (own && _list?.keepsMenus != true) return _refused('Not kept', pricesAheadOldHubMenus);
    final before = {for (final set in _list?.waiting ?? const <PricesAheadSet>[]) set.id};
    final name = nameTyped(_name.text), count = _fresh.length;
    // Where prices wait for that day already, a box asks whether these join them (prices_ahead_add.dart).
    final where = await askWhereToKeep(context, list: _list, day: day, last: last, name: name, count: count, now: _now);
    if (where == null || !mounted || _keeping) return;
    final to = where.to, ends = to?.last;
    setState(() => _keeping = true);
    try {
      // (an add goes with the days of those prices as the box said them: the hub adds to that, or nothing)
      final list = to == null
          ? await _send(day, last, name)
          : await _signedIn(
              () => widget.api.addPricesAhead(
                widget.token(),
                to.id,
                day: dayText(day),
                last: ends == null ? null : dayText(ends),
                prices: _fresh,
                revision: widget.revision,
              ),
            );
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      widget.onKept?.call();
      setState(() {
        _fresh = const [];
        _day = null;
        _last = null;
        _name.clear(); // (the name went with the prices, as the days did)
        _keeping = false;
      });
      if (to == null) {
        await _showKept(list, before, count, day, last, name);
      } else {
        _show(list.after(_list), open: {to.id});
        _say(addedSaid(count, to, day, _now));
      }
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _keeping = false);
      if (to != null) {
        // (their days were changed, they started or somebody took them back: the hub's list says it)
        if (addReadsAgain(err)) unawaited(_read());
        return _refused(pricesAddRefused, notAdded(err, hourOver: pricesAheadHourOver));
      }
      await _refused('Not kept', _notKept(err, stale: pricesAheadStale));
      // (what may have been kept all the same is looked for at once)
      if (mounted && err.unsure) unawaited(_read());
    }
  }

  /// The hub kept [count] prices for [day], with [last] asked for as their last day and [name] as their
  /// name (empty: none): its answer [list] is on the screen from now on, the set that was not in it
  /// [before] open, as it is what was just done, and what the hub kept is what is said. One from before a
  /// last day keeps the prices without one and says nothing of it: that they will not end by themselves is
  /// said in a box, to read and close. So is a name that a hub from before names did not keep.
  Future<void> _showKept(
    PricesAhead list,
    Set<int> before,
    int count,
    DateTime day,
    DateTime? last,
    String name,
  ) async {
    final kept = {for (final set in list.waiting) set.id}.difference(before);
    _show(list.after(_list), open: kept);
    final set = list.waiting.where((set) => kept.contains(set.id)).firstOrNull;
    final ends = set?.last;
    final unnamed = name.isNotEmpty && (set?.name ?? '').isEmpty;
    final starts = startDayWords(day, _now);
    if (ends == null && last != null) {
      final words = keptNoLastSaid(count, starts);
      await _refused(pricesAheadNoLastKept, unnamed ? '$words $pricesNameNotEither' : words);
    } else if (unnamed) {
      await _refused(pricesNoNameKept, keptNoNameSaid(count, starts));
    } else if (ends != null) {
      _say(keptUntilSaid(count, starts, startDayWords(ends, _now)));
    } else {
      _say(keptSaid(count, starts));
    }
  }

  /// Why the hub kept no prices, in its own words where it has some; [stale] is what its refusal of a menu
  /// that was saved meanwhile is said as, which has none.
  static String _notKept(ApiException err, {required String stale}) {
    final message = err.detail?['message'] as String?;
    return switch (err.status) {
      401 || 403 => pricesAheadHourOver,
      404 => pricesAheadOldHub,
      null when err.unsure => pricesAheadUnsure,
      null => 'The hub is not answering: nothing was kept.',
      409 when message == null => stale,
      _ => message ?? 'The prices could not be kept: ${err.message}',
    };
  }

  /// Keeps the prices of [ran], a set whose days are over, again: for the days asked for in a box, exactly
  /// the lines the list shows of it, with the revision of the menu the hub said them against. Where the
  /// menu was saved since, the hub keeps nothing: that is said, and the list is read again, so that what
  /// is kept is never another price than was shown.
  Future<void> _again(PricesThatRan ran) async {
    final shown = _list;
    final revision = shown?.revision;
    final prices = ran.prices;
    if (shown == null || revision == null || prices.isEmpty || _keeping) return;
    final days = await askDaysAgain(context, ran: ran, now: () => _now);
    if (days == null || !mounted || _keeping) return;
    final before = {for (final set in shown.waiting) set.id};
    setState(() {
      _keeping = true;
      _againing = ran.set.id;
    });
    try {
      final list = await _signedIn(
        () => widget.api.keepPricesAhead(
          widget.token(),
          day: dayText(days.day),
          last: days.last == null ? null : dayText(days.last!),
          name: days.name.isEmpty ? null : days.name,
          prices: prices,
          revision: revision,
        ),
      );
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      setState(() {
        _keeping = false;
        _againing = null;
      });
      await _showKept(list, before, prices.length, days.day, days.last, days.name);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _keeping = false;
        _againing = null;
      });
      // (a menu that was saved since: the list is read again at once, as its words say; and what may have
      // been kept all the same is looked for)
      final stale = err.status == 409 && err.detail?['message'] == null;
      if (stale || err.unsure) unawaited(_read());
      await _refused('Not kept', _notKept(err, stale: pricesRanStale));
    }
  }

  /// Names [set], one that waits or one whose days are over: what it is to be called is asked for in a box
  /// with the name it has, and the hub's answer is the list from then on. No price and no day is another
  /// for it. A hub from before names says so in a box; a set that was taken back meanwhile is read away.
  Future<void> _rename(PricesAheadSet set) async {
    final asked = await askPricesName(context, set: set);
    if (asked == null || !mounted) return;
    final id = set.id;
    setState(() => _changing[id] = 'name');
    try {
      final list = await _signedIn(() => widget.api.namePricesAhead(widget.token(), id, asked.isEmpty ? null : asked));
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      _changing.remove(id);
      _show(list.after(_list));
      // (what the hub kept is what is said: it puts a name on one line)
      final sets = [...list.waiting, for (final ran in list.ran ?? const <PricesThatRan>[]) ran.set];
      final now = sets.where((one) => one.id == id).firstOrNull?.name ?? asked;
      _say(now.isEmpty ? pricesNoNameSaid : pricesNamedSaid(now));
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _changing.remove(id));
      final gone = err.status == 404 && err.word == Refusal.noSuchSet;
      final message = err.detail?['message'] as String?;
      // (a set that somebody took back is no longer in the hub's list)
      if (gone) unawaited(_read());
      await _refused('Not named', switch (err.status) {
        401 || 403 => pricesAheadHourOver,
        404 when !gone => pricesNameOldHub,
        405 => pricesNameOldHub,
        null => 'The hub is not answering: the name was not changed.',
        _ => message ?? 'Could not name them: ${err.message}',
      });
    }
  }

  /// Starts [set] now and not on its day (prices_ahead_end.dart): of a set of prices that come back that
  /// ends its stretch, and prices that wait for their first day start early. Asked in a box that lists
  /// every price of it, and the hub is told the menu's revision and the prices as that box listed them, so
  /// it puts exactly those on the menu or nothing. Its answer is the list from then on. Nothing is asked of
  /// the hub while the editor behind holds changes nobody saved, nor of one that says no revision (it is
  /// from before this).
  Future<void> _endNow(PricesAheadSet set) async {
    final revision = _list?.revision, words = NowWords.of(set);
    if (widget.unsaved?.call() ?? false) return _refused(pricesEndUnsavedTitle, words.unsaved);
    if (revision == null) return _refused(words.refused, words.oldHub);
    if (!await askEndNow(context, set: set, now: _now) || !mounted) return;
    final id = set.id, ask = set.comesBack ? widget.api.endPricesNow : widget.api.startPricesNow;
    setState(() => _changing[id] = 'now');
    try {
      final list = await _signedIn(() => ask(widget.token(), id, revision: revision, prices: set.shown));
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      _changing.remove(id);
      _show(list.after(_list));
      _say(words.said(set.count));
      widget.onEnded?.call();
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _changing.remove(id));
      // (a menu saved meanwhile, a set that started or that somebody took back: the hub's list says it)
      if (endReadsAgain(err)) unawaited(_read());
      await _refused(words.refused, notEnded(err, hourOver: pricesAheadHourOver, words: words));
    }
  }

  Future<void> _takeBack(PricesAheadSet set) async {
    final day = set.day == null ? 'their day' : startDayWords(set.day!, _now);
    final back = set.comesBack; // the prices from before, to come back after a stretch of days
    final many = set.count == 1 ? 'The 1 price' : 'The ${set.count} prices';
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('prices-ahead-back-ask'),
        title: const Text('Take these prices back?'),
        content: Text(
          back
              ? '$many from before will not come back on $day. The menu keeps the prices it has now.'
              : '$many kept for $day will not start. The menu keeps the prices it has now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(back ? 'Let them come back' : 'Leave them'),
          ),
          FilledButton(
            key: const ValueKey('prices-ahead-back-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Take back'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _taking.add(set.id));
    try {
      final list = await widget.api.takePricesBack(widget.token(), set.id);
      if (!mounted) return;
      _asked++;
      _taking.remove(set.id);
      _show(list.after(_list));
      _say(
        back
            ? 'Taken back: nothing comes back on $day, and the menu keeps the prices it has now.'
            : 'Taken back: nothing starts on $day from those prices.',
      );
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _taking.remove(set.id));
      final message = err.detail?['message'] as String?;
      _say(switch (err.status) {
        401 || 403 => pricesAheadHourOver,
        null when err.unsure => tookTooLong(
          err,
          may: 'The prices may have been taken back',
          again: 'taking them back',
        )!,
        null => 'The hub is not answering: nothing was taken back',
        _ => message ?? 'Could not take the prices back: ${err.message}',
      });
      // (a set that started meanwhile, or that somebody else took back, is no longer in the hub's list)
      if (err.status == 409 || err.status == 404 || err.unsure) unawaited(_read());
    }
  }

  /// Asks the hub to change the set [id]: its [day], its last day ([last]: a day, or [noLastDay] for none), or
  /// the price [price] of it. [done] says what to say once the hub has, from its list as it stands then
  /// (nothing, where the one who asked says it another way). What the hub refuses is said in a box, in its
  /// own words where it has some, and the list is read again where the set may be another than the one
  /// shown.
  Future<void> _change(
    int id,
    String what, {
    String? day,
    String? last,
    WaitingPrice? price,
    required String? Function(PricesAheadSet? after) done,
  }) async {
    setState(() => _changing[id] = what);
    try {
      final list = await _signedIn(
        () => widget.api.changePricesAhead(widget.token(), id, day: day, last: last, prices: [?price]),
      );
      if (!mounted) return;
      _asked++; // (a read that was out says what was true before this)
      _changing.remove(id);
      _show(list.after(_list));
      if (done(list.waiting.where((set) => set.id == id).firstOrNull) case final words?) _say(words);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _changing.remove(id));
      final message = err.detail?['message'] as String?;
      // (a set that started meanwhile, or that somebody took back, is no longer in the hub's list; and what
      // may have been changed all the same is looked for at once)
      if (err.status == 409 || err.status == 404 || err.unsure) unawaited(_read());
      await _refused('Not changed', switch (err.status) {
        // (the hub has it and said nothing back, itself or the door in front of it: nobody here can tell)
        _ when err.unsure => pricesAheadChangeUnsure,
        401 || 403 => pricesAheadHourOver,
        405 => pricesAheadOldHubChange,
        null => 'The hub is not answering: nothing was changed.',
        _ => message ?? 'Could not change it: ${err.message}',
      });
    }
  }

  /// Another day for a set that waits, picked as the day of new prices is: up to its last day, where it has
  /// one.
  Future<void> _changeDay(PricesAheadSet set) async {
    final now = _now;
    final first = firstStartDay(now), last = _startsBy(set.last, now);
    final was = set.day;
    final picked = await showDatePicker(
      context: context,
      initialDate: was == null || was.isBefore(first) || was.isAfter(last) ? first : was,
      firstDate: first,
      lastDate: last,
      currentDate: DateTime(now.year, now.month, now.day),
      helpText: 'These prices start on',
    );
    if (picked == null || !mounted) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    if (day == was) return; // the day it has
    await _change(
      set.id,
      'day',
      day: dayText(day),
      done: (after) {
        final words = startDayWords(after?.day ?? day, _now);
        return set.comesBack ? comesBackDaySaid(words) : dayChangedSaid(words);
      },
    );
  }

  /// The last day of a set that waits: picked where it has none; where it has one, a box asks whether it is
  /// to have none or another.
  Future<void> _changeLast(PricesAheadSet set) async {
    final now = _now;
    final was = set.last;
    if (was != null) {
      final asked = await askLastDay(context, last: was, now: now);
      if (asked == null || !mounted) return;
      if (asked == LastDayAsked.none) {
        await _change(set.id, 'last', last: noLastDay, done: (_) => lastDayDroppedSaid);
        return;
      }
    }
    // (from the day the set starts; one whose day is over, and still waits, from the first day there is)
    final soonest = firstStartDay(now), day = set.day;
    final first = day == null || day.isBefore(soonest) ? soonest : day;
    final picked = await pickLastDay(context, first: first, latest: lastStartDay(now), now: now, was: was);
    if (picked == null || !mounted || picked == was) return; // (also the last day it has)
    var kept = true;
    await _change(
      set.id,
      'last',
      last: dayText(picked),
      // (a hub from before a last day changes nothing for one and says nothing of it: the set has none still)
      done: (after) {
        final ends = after?.last;
        kept = ends != null;
        return ends == null ? null : lastDaySetSaid(ends, _now);
      },
    );
    if (!kept && mounted) await _refused(pricesAheadNoLastKept, pricesAheadOldHubLast);
  }

  /// Another price for one size or option of a set that waits, typed in a box; or the price taken out of
  /// the set, so that it stays as the menu has it.
  Future<void> _changePrice(PricesAheadSet set, _Price line) async {
    final day = set.day == null ? 'their day' : startDayWords(set.day!, _now);
    final PriceToKeep(:kind, :id, price: waits) = line.waits;
    final asked = await showDialog<_Asked>(
      context: context,
      builder: (context) => _PriceBox(what: line.whole, has: line.was, waits: waits, day: day, only: set.count == 1),
    );
    if (asked == null || !mounted) return;
    await _change(
      set.id,
      '$kind/$id',
      price: WaitingPrice.of(line.waits, asked.price),
      done: (after) {
        // What the hub's list says of it now: a price the menu has already is out of the set, typed or not.
        final now = after?.shown.where((one) => one.kind == kind && one.id == id).firstOrNull;
        return now == null
            ? priceOutSaid(line.whole, line.was)
            : priceChangedSaid(line.whole, now.price, after?.day == null ? day : startDayWords(after!.day!, _now));
      },
    );
  }

  Future<void> _print(PricesAheadSet set) async {
    setState(() => _printing.add(set.id));
    String said;
    try {
      final own = widget.api.settings.billPrinter;
      final at = await widget.api.printPricesAhead(widget.token(), set.id, printer: own.isEmpty ? null : own);
      said = at.isEmpty ? 'The prices are printing' : 'The prices are printing at $at';
    } on ApiException catch (err) {
      said = switch (err.status) {
        401 || 403 => pricesAheadHourOver,
        null when err.unsure => tookTooLong(err, may: 'The prices may still have printed', again: 'printing')!,
        null => 'The hub is not answering: nothing was printed',
        _ => (err.detail?['message'] as String?) ?? 'Could not print: ${err.message}',
      };
    }
    if (!mounted) return;
    setState(() => _printing.remove(set.id));
    _say(said);
  }

  /// The lines of the list as it stands: every set's heading, and under an open one what it changes. The
  /// names the prices stand under are the paper's: a category, then the options by their group.
  List<_Line> _lines(PricesAhead list) {
    final lines = <_Line>[];
    for (final (index, set) in list.waiting.indexed) {
      final underPrices = index > 0 && _open.contains(list.waiting[index - 1].id);
      lines.add(_Head(set, first: index == 0, underPrices: underPrices));
      if (!_open.contains(set.id)) continue;
      lines.add(_Acts(set));
      var n = 0;
      for (final (category, sizes) in set.byCategory) {
        lines.add(_Title(set, n++, category ?? 'Dishes'));
        lines.addAll([
          for (final size in sizes)
            _Price(set, n++, size.what, size.prices, waits: size.at(size.now), was: size.was, whole: size.whole),
        ]);
      }
      for (final (group, options) in set.byGroup) {
        lines.add(_Title(set, n++, group == null ? 'Options' : 'Options: $group'));
        lines.addAll([
          for (final option in options)
            _Price(
              set,
              n++,
              option.option,
              option.prices,
              waits: PriceToKeep.option(option.id, option.now),
              was: option.was,
            ),
        ]);
      }
    }
    return lines;
  }

  /// How far the lines under a set stand in: under its words, clear of its arrow.
  static const _in = 44.0;

  /// How tall a price that can be pressed is at the least: room for a finger.
  static const _lineTall = 40.0;

  /// From how wide a box on, the button of the last day stands beside the button of the day and not under
  /// it. Keep stands under the two, as wide as the box: beside them, neither day would have the room of
  /// what it says.
  static const _besideAt = 460.0;

  /// The box of the new prices: how many stand in the boxes of the page, the day, and Keep. It has the
  /// room of what it says with none in the boxes too, which is what it says once they are kept.
  Widget _keepBox(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final none = _fresh.isEmpty;
    final title = theme.textTheme.titleMedium;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final day = _day, last = _last;
    // (once they are kept the words are the ones for none: room for either from the start)
    final had = widget.fresh.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Card(
        key: const ValueKey('prices-ahead-box'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RoomOf(
                also: [
                  if (had) ...[
                    Text(newPricesWords(widget.fresh), style: title),
                    Text(pricesAheadNoneFresh, style: title),
                  ],
                ],
                child: Text(
                  none ? pricesAheadNoneFresh : newPricesWords(_fresh),
                  key: const ValueKey('prices-ahead-fresh'),
                  style: title,
                ),
              ),
              const SizedBox(height: 2),
              _RoomOf(
                also: [
                  if (had) ...[Text(pricesAheadFreshHow, style: small), Text(pricesAheadNoneFreshHow, style: small)],
                ],
                child: Text(
                  none ? pricesAheadNoneFreshHow : pricesAheadFreshHow,
                  key: const ValueKey('prices-ahead-fresh-how'),
                  style: small,
                ),
              ),
              const SizedBox(height: 10),
              // The buttons of the two days share a row, and on a phone each takes a whole one, with Keep
              // under them: how wide one is never hangs on the day it says.
              LayoutBuilder(
                builder: (context, box) {
                  final dayButton = OutlinedButton.icon(
                    key: const ValueKey('prices-ahead-day'),
                    onPressed: none || _keeping ? null : _pickDay,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      day == null ? 'Pick the day' : startDayShort(day, _now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                  // (off until the day they start is picked: the last day is that day or one after it)
                  final lastButton = OutlinedButton.icon(
                    key: const ValueKey('prices-ahead-last'),
                    onPressed: none || day == null || _keeping ? null : _pickLast,
                    icon: const Icon(Icons.event_repeat_outlined, size: 18),
                    label: Text(
                      last == null ? pricesAheadNoLast : lastDayButtonWords(last, _now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                  final keepButton = FilledButton.icon(
                    key: const ValueKey('prices-ahead-keep'),
                    onPressed: none || day == null || _keeping ? null : _keep,
                    // (while it is asked for, the wheel turns where the sign was: the button is as wide)
                    icon: _keeping && _againing == null
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.schedule, size: 18),
                    label: const Text('Keep for that day'),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (box.maxWidth >= _besideAt)
                        Row(
                          children: [
                            Expanded(child: dayButton),
                            const SizedBox(width: 8),
                            Expanded(child: lastButton),
                          ],
                        )
                      else ...[
                        dayButton,
                        const SizedBox(height: 8),
                        lastButton,
                      ],
                      const SizedBox(height: 12),
                      // (there from the start, as tall whatever stands in it: Keep never moves for a name)
                      PricesNameField(
                        key: const ValueKey('prices-ahead-name'),
                        controller: _name,
                        enabled: !none && !_keeping,
                      ),
                      const SizedBox(height: 8),
                      keepButton,
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, _Line line) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final set = line.set;
    final id = set.id;
    switch (line) {
      case _Head(:final first, :final underPrices):
        final open = _open.contains(id);
        final day = set.day;
        return Column(
          key: ValueKey('prices-ahead-set:$id'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // (the last price of the set before it does not stand on the line between the two)
            if (underPrices) const SizedBox(height: 10),
            if (!first) const Divider(height: 1),
            InkWell(
              key: ValueKey('prices-ahead-set-row:$id'),
              onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      FoldArrow(
                        out: open,
                        size: 20,
                        color: scheme.primary,
                        semanticLabel: open ? 'Close' : 'Its prices',
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            NamedHeading(
                              name: set.name,
                              words: day == null
                                  ? 'Set $id'
                                  : set.comesBack
                                  ? 'Prices come back ${startDayWords(day, _now)}'
                                  : 'Starts ${startDayWords(day, _now)}',
                              wordsKey: ValueKey('prices-ahead-set-when:$id'),
                              nameKey: ValueKey('prices-ahead-set-called:$id'),
                              style: theme.textTheme.titleMedium,
                            ),
                            // prices for a stretch of days say their last day, and the prices that come
                            // back after such days say which they end: a line of its own, as the hub lists it
                            if (set.backFrom ?? set.last case final ends?)
                              Text(
                                set.comesBack ? endsWords(ends, _now) : lastDayWords(ends, _now),
                                key: ValueKey('prices-ahead-set-ends:$id'),
                                style: theme.textTheme.bodyMedium,
                              ),
                            Text(
                              [
                                keptWords(set.by, set.savedAt, _now),
                                if (set.changedAt case final at?) changedWords(set.changedBy, at, _now),
                                willWords(set.up, set.down),
                              ].join(' · '),
                              key: ValueKey('prices-ahead-set-says:$id'),
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      case _Acts():
        final sending = _printing.contains(id), taking = _taking.contains(id);
        final changing = _changing[id];
        return Padding(
          key: ValueKey('prices-ahead-acts:$id'),
          padding: const EdgeInsets.fromLTRB(_in, 0, 16, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              // (while one is asked for, the wheel turns where its sign was: the button is as wide)
              FilledButton.tonalIcon(
                key: ValueKey('prices-ahead-print:$id'),
                onPressed: sending ? null : () => _print(set),
                icon: sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.print_outlined, size: 18),
                label: const Text('Print'),
              ),
              OutlinedButton.icon(
                key: ValueKey('prices-ahead-move:$id'),
                onPressed: changing != null || taking ? null : () => _changeDay(set),
                icon: changing == 'day'
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.event_outlined, size: 18),
                label: const Text('Change the day'),
              ),
              // (prices that come back have no last day of their own: they end a stretch, on their day
              // or, at this press, now; one with no price that would be another ends nothing)
              if (set.comesBack)
                OutlinedButton.icon(
                  key: ValueKey('prices-ahead-now:$id'),
                  onPressed: changing != null || taking || set.shown.isEmpty ? null : () => _endNow(set),
                  icon: changing == 'now'
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text(pricesEndButton),
                )
              else ...[
                OutlinedButton.icon(
                  key: ValueKey('prices-ahead-last:$id'),
                  onPressed: changing != null || taking ? null : () => _changeLast(set),
                  icon: changing == 'last'
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.event_repeat_outlined, size: 18),
                  label: const Text('Last day'),
                ),
                // (prices that wait for their first day start on it or, at this press, now)
                OutlinedButton.icon(
                  key: ValueKey('prices-ahead-start:$id'),
                  onPressed: changing != null || taking || set.shown.isEmpty ? null : () => _endNow(set),
                  icon: changing == 'now'
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.play_circle_outline, size: 18),
                  label: const Text(pricesStartButton),
                ),
              ],
              OutlinedButton.icon(
                key: ValueKey('prices-ahead-name:$id'),
                onPressed: changing != null || taking ? null : () => _rename(set),
                icon: changing == 'name'
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.label_outline, size: 18),
                label: const Text(pricesNameButton),
              ),
              OutlinedButton.icon(
                key: ValueKey('prices-ahead-back:$id'),
                onPressed: taking || changing != null ? null : () => _takeBack(set),
                icon: taking
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.undo, size: 18),
                label: const Text('Take back'),
              ),
            ],
          ),
        );
      case _Title(:final n, :final words):
        return Padding(
          key: ValueKey('prices-ahead-line:$id:$n'),
          padding: const EdgeInsets.fromLTRB(_in, 10, 16, 2),
          child: Text(
            words.toUpperCase(),
            style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary, letterSpacing: 0.6),
          ),
        );
      case _Price(:final n, :final what, :final prices, :final waits):
        // (a hub from before a set could be changed names no price: its lines are read, as they were)
        if (waits.id.isEmpty) {
          return Padding(
            key: ValueKey('prices-ahead-line:$id:$n'),
            padding: const EdgeInsets.fromLTRB(_in, 0, 16, 0),
            child: ReportLine(what, prices),
          );
        }
        // A row to press, with the pencil the app's other rows that can be changed have. While the hub is
        // asked, the wheel turns where the pencil was: the row is as wide and as tall.
        final changing = _changing[id];
        final sign = changing == '${waits.kind}/${waits.id}'
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(Icons.edit_outlined, size: 16, color: scheme.onSurfaceVariant, semanticLabel: 'Change');
        return InkWell(
          key: ValueKey('prices-ahead-line:$id:$n'),
          onTap: changing != null || _taking.contains(id) ? null : () => _changePrice(set, line),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _lineTall),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(_in, 0, 16, 0),
              child: Row(
                children: [
                  Expanded(child: ReportLine(what, prices)),
                  const SizedBox(width: 10),
                  sign,
                ],
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = _list;
    final Widget body;
    if (_stopped case final words?) {
      body = NotRead(
        key: ValueKey(_old ? 'prices-ahead-old' : 'prices-ahead-stopped'),
        older: _old,
        words: words,
        onAgain: _read,
      );
    } else if (list == null) {
      body = const Center(child: ExpressiveLoadingIndicator());
    } else {
      final lines = _lines(list);
      // the note, the box of the new prices, what the list is of; then the sets, or that there are none;
      // and last, where the hub lists some, the prices that ran and are over, to keep again
      const over = 3;
      final sets = lines.isEmpty ? 1 : lines.length;
      final ran = list.ran ?? const <PricesThatRan>[];
      body = ListView.builder(
        key: const ValueKey('prices-ahead-list'),
        padding: const EdgeInsets.only(bottom: 32),
        itemCount: over + sets + (ran.isEmpty ? 0 : 1),
        itemBuilder: (context, n) => switch (n) {
          0 => Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              pricesAheadNote,
              key: const ValueKey('prices-ahead-note'),
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          1 => _keepBox(context),
          2 => Padding(
            key: const ValueKey('prices-ahead-waiting'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Waiting for their day', style: theme.textTheme.titleSmall),
          ),
          _ when n == over + sets => PricesRanSection(
            ran: ran,
            open: _open,
            onToggle: (id) => setState(() => _open.contains(id) ? _open.remove(id) : _open.add(id)),
            onAgain: _again,
            onName: _rename,
            now: _now,
            busy: _againing,
            naming: {
              for (final MapEntry(key: id, value: what) in _changing.entries)
                if (what == 'name') id,
            },
            off: _keeping,
          ),
          _ when lines.isEmpty => Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'No prices wait for a day.',
              key: const ValueKey('prices-ahead-none'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          _ => _line(context, lines[n - over]),
        },
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Start on a day'),
        actions: [
          IconButton(
            key: const ValueKey('prices-ahead-refresh'),
            tooltip: _news ? 'The list changed since: read again' : 'Read again',
            onPressed: _reading ? null : _read,
            // The news is a mark on the button: it lies over the button and takes no room, so a set kept or
            // started elsewhere moves nothing here. In the colour of a count, not of trouble.
            icon: Badge(
              key: const ValueKey('prices-ahead-news'),
              isLabelVisible: _news,
              backgroundColor: scheme.primary,
              child: const Icon(Icons.refresh),
            ),
          ),
        ],
      ),
      body: ReadingColumn(child: body),
    );
  }
}

/// [child] in the room of the largest of itself and [also], which are laid out and never drawn: what
/// stands under or beside it is where it will be whichever of them it comes to say.
class _RoomOf extends StatelessWidget {
  const _RoomOf({required this.child, this.also = const []});

  final Widget child;
  final List<Widget> also;

  @override
  Widget build(BuildContext context) => also.isEmpty
      ? child
      : Stack(
          children: [
            for (final other in also)
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: ExcludeSemantics(child: other),
              ),
            child,
          ],
        );
}

/// The box in which one price of a set that waits is changed: what it is the price of, what the menu has
/// for it now, and the price that waits, to type over. "Take out" drops it from the set, so that it stays
/// as the menu has it. Nothing in the box moves while a price is typed: the line under it is there from
/// the start, empty, and says "Not a price" of what is none (docs/nothing-shifts.md, "Under a box"), with
/// the frame in the colour of a mistake and Change off.
class _PriceBox extends StatefulWidget {
  const _PriceBox({required this.what, required this.has, required this.waits, required this.day, required this.only});

  final String what;

  /// What the menu has now, and what waits, as the hub wrote the amounts.
  final String has;
  final String waits;

  /// The day the set starts, as a sentence says it.
  final String day;

  /// It is the only price its set has: it cannot be taken out, the set is taken back.
  final bool only;

  @override
  State<_PriceBox> createState() => _PriceBoxState();
}

class _PriceBoxState extends State<_PriceBox> {
  // (picked whole from the start, to type over: a box that has the keyboard as it comes up is not told so)
  late final _box = TextEditingController(text: widget.waits)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.waits.length);

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  /// What is typed, in cents; none for what the hub would not take as a price.
  int? get _typed => typedCents(_box.text, most: pricesAheadMostCents);

  void _done() {
    final typed = _typed;
    if (typed == null || typed == cents(widget.waits)) return;
    Navigator.of(context).pop(_Asked.price(money(typed)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final typed = _typed;
    final bad = typed == null && _box.text.trim().isNotEmpty;
    return AlertDialog(
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      key: const ValueKey('prices-ahead-price'),
      title: Text(widget.what),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The menu has ${dollars(widget.has)} now. From ${widget.day}:',
                key: const ValueKey('prices-ahead-price-says'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('prices-ahead-price-box'),
                controller: _box,
                autofocus: true,
                selectAllOnFocus: true,
                decoration: InputDecoration(
                  prefixText: '\$',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  // (a line that is always there: what is wrong is said in it, and nothing under it moves)
                  helperText: ' ',
                  errorText: bad ? pricesAheadNoPrice : null,
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                  LengthLimitingTextInputFormatter(8),
                ],
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _done(),
              ),
              if (widget.only) ...[
                const SizedBox(height: 4),
                Text(
                  pricesAheadOnlyPrice,
                  key: const ValueKey('prices-ahead-price-only'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('prices-ahead-price-out'),
          onPressed: widget.only ? null : () => Navigator.of(context).pop(const _Asked.out()),
          child: const Text('Take out'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('prices-ahead-price-change'),
          onPressed: typed == null || typed == cents(widget.waits) ? null : _done,
          child: const Text('Change'),
        ),
      ],
    );
  }
}
