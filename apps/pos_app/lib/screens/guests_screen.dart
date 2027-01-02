import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../day_report.dart' show dollars, kindLabel;
import '../guests_report.dart';
import '../points.dart';
import '../sales_report.dart' show Change;
import 'check_history_screen.dart';
import 'expressive.dart' show OnceItLasts;
import 'fold_away.dart';
import 'guest_edit_dialog.dart';
import 'guest_tag_mark.dart';
import 'not_read.dart';
import 'points_by_hand_dialog.dart';
import 'read_bar.dart';
import 'report_cards.dart';
import 'say.dart';
import 'span_report.dart';
import 'theme.dart';
import 'unbroken_text.dart';
import 'who_paid.dart';

/// The guest list, for a manager (docs/guest-list.md): every customer who ordered with a phone number in
/// the last year, with how often they came, what they spent and when they were last here; the regulars, the
/// guests who stopped coming and the new ones each a list of their own; by what they spent, how often they
/// came or who was here last; and a name or a number to find one. A guest opens to their favourite dishes
/// and their latest visits, each of which opens its check's history. The hub does every sum; this only
/// picks the lists out and puts them in order. Two things are written from here, both about the guest and
/// neither about their orders: the tags a manager puts on them ("VIP"), each of which is a list of its own,
/// and the one line of the note. A guest who carries a tag and has no order in the year is in the list too,
/// after the others (tagged from their reservation or the waitlist before their first order): their row
/// says so in place of visits and money, and their tags and note are changed like anybody's. One more thing
/// is said from here: who paid a check that several guests sat on, where nobody tapped it on the check
/// (`who_paid.dart`). The list says how many such checks wait, and a visit at such a table opens its check's
/// guests. Where the owner set a rate (docs/points.md), the list says each guest's points too: beside the
/// guest, as an order to put the list in, and under an open guest with what each visit earned. Until a
/// rate is set there is no word about points anywhere on it. Where there are points, a manager gives an
/// open guest points or takes some away, with a reason and their PIN (`points_by_hand_dialog.dart`): the
/// changes stand under the guest, and the head of the list opens all of them. And where the owner set a
/// bonus for coming back, the list says the bonus that waits beside each guest who is away the days they
/// set, and those guests are a list of their own ("Bonus waits"), for whoever rings them up: the hub says
/// who they are, and nothing is sent to anybody. Where the list of the customers from before this POS was
/// loaded into the hub (docs/customer-list.md), they are guests of this list too, the same list: found,
/// put in order, opened, tagged and noted like anybody, with how often they ordered before where a guest
/// of the year has what they spent, and when last. They can be many thousands, so the list is put in order
/// once, a name typed only picks out of it, and it is laid out a few hundred rows at a time, more as it is
/// scrolled ([_GuestsScreenState._rows]). It stands by name too, A to Z, to be leafed through. And the guest
/// themselves is put right from here (docs/guest-list.md, "A guest's name, e-mail and address"): an open
/// guest says their e-mail address and their address, the box that changes their tags and note changes
/// their name and those two as well, and the button at the top adds a guest nobody ordered from yet, by
/// their number and a name. What is typed stands over what the orders say; none of it is an order, and
/// none of it moves a visit, a sale or a point.
class GuestsScreen extends StatefulWidget {
  const GuestsScreen({super.key, required this.api, required this.token, this.device = ''});

  final PosApi api;

  /// The manager's session (`POST /admin/session`): every call here carries it.
  final String token;

  /// This terminal, for the one call that takes a PIN and no session: points given or taken by hand.
  final String device;

  @override
  State<GuestsScreen> createState() => _GuestsScreenState();
}

class _GuestsScreenState extends State<GuestsScreen> {
  GuestsReport? _report;
  Unread? _error;
  int _asked = 0;

  /// How many times the list was put in another order or another list was picked: each time it is a new
  /// list, laid out from its top.
  int _laid = 0;
  GuestList _list = GuestList.all;

  /// The tag whose guests the list is narrowed to; null for every guest of [_list].
  String? _tag;
  GuestSort _sort = GuestSort.spent;
  final _find = TextEditingController();
  final _scroll = ScrollController();

  /// The guests of the list and the tag picked, in the order picked: worked out when one of those
  /// changes, not each time the screen is drawn or a letter is typed (the guests can be thousands).
  List<Guest> _ordered = const [];

  /// The guests the list shows now: of [_ordered], the ones the name or the number typed finds.
  List<Guest> _shown = const [];

  /// How many of [_shown] the list lays out: the first [_rowsAtOnce], and as many again each time it is
  /// scrolled to within [_rowsAhead] of the last of them. A list lays out every row down to where it is
  /// moved to, so a jump to the far end of many thousands (a drag of the bar at its side) would hold the
  /// screen for as long as all of them take; this way it never lays out more than were asked for. Nobody
  /// sees an end before the last guest: the rows are there well before the list is scrolled to them.
  int _rows = _rowsAtOnce;
  static const _rowsAtOnce = 300;
  static const _rowsAhead = 3000.0;

  /// The guests that are open (by number), what the hub said of each read closely, and what went wrong
  /// where it did not.
  final _open = <String>{};
  final _details = <String, GuestDetail>{};
  final _detailErrors = <String, Unread>{};

  /// The guests tapped whose visits are on their way: each opens with them, and after [OnceItLasts.unseen] without
  /// (docs/nothing-shifts.md, "What a tap opens").
  final _opening = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_further);
    _load();
  }

  /// More rows, once the list is scrolled near the last of the ones laid out.
  void _further() {
    if (_rows >= _shown.length || !_scroll.hasClients || _scroll.position.extentAfter >= _rowsAhead) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      // told while a frame is being laid out: once it is
      SchedulerBinding.instance.addPostFrameCallback((_) => mounted ? _further() : null);
      return;
    }
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent) {
      // Put past the last row laid out. How far the list goes is reckoned from the rows in sight, and with
      // the head among them (as tall as many rows) the far end is reckoned too far: the bar at the side,
      // dragged to its end, puts the list there. It stands at the last row instead of springing back, which
      // slid it far up the list while more rows were laid out under it. (This tells the listeners, so the
      // rows are added from there.)
      position.jumpTo(position.maxScrollExtent);
      return;
    }
    setState(() => _rows += _rowsAtOnce);
  }

  @override
  void dispose() {
    _find.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reshow() {
    final report = _report;
    // a tag nobody of the list carries any more is no list to stay on
    if (report != null && _tag != null && report.carried.every((tag) => tag.tag != _tag)) _tag = null;
    // nor is the list of who a bonus waits for, once no bonus for coming back is given
    if (report != null && _list == GuestList.backWaiting && !report.saysBackWaiting) _list = GuestList.all;
    // and points are an order to stand in only where the list says points
    if (report != null && _sort == GuestSort.points && !report.hasPoints) _sort = GuestSort.spent;
    _ordered = report == null ? const [] : sortedGuests(guestsTagged(guestsOf(report.everyone, _list), _tag), _sort);
    _refind();
  }

  /// The name or the number typed picks out of the guests as they stand in their order.
  void _refind() => _shown = guestsNamed(_ordered, _find.text);

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _error = null);
    try {
      final report = await widget.api.guestsReport(widget.token);
      if (!mounted || ask != _asked) return;
      setState(() {
        _report = report;
        // read again: what was read closely before may have moved too. A guest who is open stays as they were read
        // until the hub has said them again, or their row fell shut and opened once more under the finger.
        _details.removeWhere((phone, _) => !_open.contains(phone));
        _detailErrors.clear();
        _reshow();
      });
      for (final phone in _open) {
        unawaited(_loadDetail(phone)); // each guest's visits on their own: none waits for another
      }
    } on ApiException catch (err) {
      if (!mounted || ask != _asked) return;
      setState(() => _error = reportError(err, 'the guest list'));
    }
  }

  Future<void> _loadDetail(String phone) async {
    setState(() => _detailErrors.remove(phone));
    try {
      final detail = await widget.api.guestDetail(widget.token, phone);
      if (!mounted) return;
      setState(() => _details[phone] = detail);
    } on ApiException catch (err) {
      if (!mounted) return;
      // a guest whose last visit of the year has just left it: the hub says so in its own words
      final gone = err.status == 404 && err.word == Refusal.noGuest;
      setState(
        () => _detailErrors[phone] = gone
            ? Unread((err.detail?['message'] as String?) ?? 'No visit from this number in the last year.')
            : unread(err, 'The visits', hour: 'Location'),
      );
    }
  }

  void _toggle(Guest guest) {
    final phone = guest.phone;
    if (_opening.remove(phone) case final patience?) {
      patience.cancel(); // tapped again before it was open: it stays closed
    } else if (_open.contains(phone) || _details.containsKey(phone)) {
      setState(() => _open.remove(phone) || _open.add(phone));
    } else {
      _opening[phone] = Timer(OnceItLasts.unseen, () => _unfold(phone));
      unawaited(_loadDetail(phone).whenComplete(() => _unfold(phone)));
    }
  }

  /// Opens the guest who was tapped, unless they were tapped once more meanwhile, or are open already.
  void _unfold(String phone) {
    final patience = _opening.remove(phone)?..cancel();
    if (patience != null && mounted) setState(() => _open.add(phone));
  }

  /// The tags and the note of [guest], for a manager to change, and where the hub keeps them the guest's
  /// name, e-mail address and address. What the hub kept stands on the screen at once: beside the guest,
  /// under them where they are open, and in the count of each tag.
  Future<void> _edit(Guest guest) async {
    final report = _report;
    if (report == null) return;
    final kept = await showDialog<GuestKept>(
      context: context,
      builder: (_) => GuestEditDialog(
        api: widget.api,
        token: widget.token,
        guest: guest,
        offered: [for (final tag in report.tags) tag.tag],
        noteMax: report.noteMax,
        tagMax: report.tagMax,
        tagsMost: report.tagsMost,
        // the boxes of the guest themselves start with what the hub has of each: read with the guest
        reached: report.types ? _details[guest.phone]?.reached : null,
        nameMax: report.nameMax,
        emailMax: report.emailMax,
      ),
    );
    if (kept == null || !mounted) return;
    // A guest with no order is in the list for something: a tag, what a manager typed about them, or
    // being a customer from before this POS. With the last of those gone, they are out of it.
    final after = (_report ?? report).withKept(kept);
    final left = after.at(kept.phone) == null;
    setState(() {
      _report = after;
      final detail = _details[kept.phone];
      if (left) {
        _open.remove(kept.phone);
        _details.remove(kept.phone);
        _detailErrors.remove(kept.phone);
      } else if (detail != null) {
        _details[kept.phone] = detail.withKept(kept);
      }
      _reshow();
    });
    if (!left) return;
    ScaffoldMessenger.of(context).say(
      SnackBar(
        key: const ValueKey('guest-left'),
        content: Text(
          guest.typed
              ? 'Nothing typed about ${guest.called} stands now, they carry no tag and have '
                    '${_noOrder(guest, report)}, so the list no longer shows them.'
              : '${guest.called} carries no tag now and has ${_noOrder(guest, report)}, so the list no '
                    'longer shows them.',
        ),
      ),
    );
  }

  /// A guest nobody ordered from yet, typed in by a manager: their number and a name, and whatever else
  /// the box has. The list then shows them, found by their number and open.
  Future<void> _add() async {
    final report = _report;
    if (report == null) return;
    final kept = await showDialog<GuestKept>(
      context: context,
      builder: (_) => GuestEditDialog.add(
        api: widget.api,
        token: widget.token,
        offered: [for (final tag in report.tags) tag.tag],
        known: (digits) => _report?.at(digits),
        noteMax: report.noteMax,
        tagMax: report.tagMax,
        tagsMost: report.tagsMost,
        nameMax: report.nameMax,
        emailMax: report.emailMax,
      ),
    );
    if (kept == null || !mounted) return;
    final guest = kept.guest;
    if (guest == null || guest.ordered) {
      // the hub did not say the guest, or says they ordered since the list was read: read it again
      await _load();
      return;
    }
    _relay(() {
      _report = (_report ?? report).withKept(kept);
      // found by their number in every guest, and open: there is what was just typed
      _list = GuestList.all;
      _tag = null;
      _find.text = guest.number;
      _open.add(guest.phone);
    });
    unawaited(_loadDetail(guest.phone));
  }

  /// The checks that wait for who paid, each with its guests to tap. When something was said there, the
  /// list is read again: a check's money counts for a guest now.
  Future<void> _openWaiting() async {
    var said = false;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => WhoPaidScreen(api: widget.api, token: widget.token, onSaid: () => said = true),
      ),
    );
    if (said && mounted) unawaited(_load());
  }

  /// The guests of the check of one visit, to say (or say otherwise) who paid it.
  Future<void> _whoPaid(GuestVisit visit) async {
    final said = await showWhoPaid(context, api: widget.api, token: widget.token, orderId: visit.orderId);
    if (said && mounted) unawaited(_load());
  }

  /// A manager gives [guest] points or takes some away, with a reason and their PIN. The hub answers with
  /// the guest as they are now; the list is read again, since its sums moved with them.
  Future<void> _byHand(Guest guest, HandRules rules) async {
    final now = await showDialog<GuestDetail>(
      context: context,
      builder: (_) => PointsByHandDialog(api: widget.api, device: widget.device, guest: guest, rules: rules),
    );
    if (now == null || !mounted) return;
    final has = now.guest.points;
    ScaffoldMessenger.of(context).say(
      SnackBar(
        key: const ValueKey('guest-points-changed'),
        content: Text('${guest.called} has ${has > 0 ? pointsWords(has) : 'no points'} now.'),
      ),
    );
    await _load();
  }

  /// Every change by hand of the year, to read.
  Future<void> _openByHand() async {
    final report = _report;
    if (report == null) return;
    await Navigator.of(context).push(
      PosPageRoute<void>(
        builder: (_) => PointsByHandScreen(
          api: widget.api,
          token: widget.token,
          names: {
            for (final guest in report.everyone)
              if (guest.name.isNotEmpty) guest.phone: guest.name,
          },
          last: report.last,
        ),
      ),
    );
  }

  /// Another list or order: it starts again from its top.
  void _relay(VoidCallback change) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      change();
      _reshow();
      _laid++;
      _rows = _rowsAtOnce; // a new list, from its top
    });
  }

  static String _many(int n) {
    final digits = '$n';
    final grouped = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
      grouped.write(digits[i]);
    }
    return grouped.toString();
  }

  static String _count(int n, String one, String more) => '${_many(n)} ${n == 1 ? one : more}';

  /// A day as the list says it: "Nov 14", with its year when that is not this one.
  String _dayWords(DateTime day, {bool weekday = false}) {
    final local = MaterialLocalizations.of(context);
    final thisYear = day.year == (_report?.last.year ?? day.year);
    if (!thisYear) return local.formatShortDate(day);
    return weekday ? local.formatMediumDate(day) : local.formatShortMonthDay(day);
  }

  /// What the list says of a guest with no visit in the days it reads: one who never ordered, or one whose
  /// orders are no visit of those days (older than them, for a day still to come, or with no dish on them).
  static String _noOrder(Guest guest, GuestsReport report) => guest.ordersEver > 0
      ? 'no visit in the last ${report.days == 365 ? '12 months' : '${report.days} days'}'
      : 'no order yet';

  /// What the foot of the list says when it shows guests with no order.
  static const _taggedToo =
      ' A guest who carries a tag and has no order in that time is listed too, after the others: nothing of '
      'theirs is in the visits or in what the guests spent.';

  /// And when some of those were typed in by hand.
  static const _typedToo =
      ' A guest who carries a tag or was added by hand, and has no order in that time, is listed too, after '
      'the others: nothing of theirs is in the visits or in what the guests spent.';

  /// Whether a guest of the list is in it only for what a manager typed about them.
  static bool _byHandOnly(Guest guest) => guest.typed && guest.tags.isEmpty && !guest.before;

  /// And what it says when it shows the customers from before this POS.
  static const _beforeToo =
      ' The customers from before this POS are in the list too, with how often they ordered before and when '
      'last. Those orders are counted in a guest\'s orders in all, and in nothing else: a visit, what a guest '
      'spent, a regular and a guest who stopped coming are of the orders taken here.';

  /// Who else the list shows beside the guests who ordered: ", and the tagged guests who did not".
  static String _andWho(GuestsReport report) {
    final more = [
      if (report.tagged.any((guest) => !_byHandOnly(guest))) 'the tagged guests who did not',
      if (report.tagged.any(_byHandOnly)) 'the guests added by hand',
      if (report.before.isNotEmpty) 'the customers from before this POS',
    ];
    return switch (more) {
      [] => '',
      [final one] => ', and $one',
      _ => ', ${more.sublist(0, more.length - 1).join(', ')}, and ${more.last}',
    };
  }

  /// What the line under the name says of a customer from before this POS with no visit in the days the
  /// list reads: "last Oct 12, before this POS". How often they ordered stands beside the name, where a
  /// guest of the year has what they spent, so that the line fits a phone.
  String _beforeWords(Guest guest) {
    final last = guest.lastBefore;
    if (last != null) return 'last ${_dayWords(last)}, before this POS';
    return guest.ordersBefore > 0 ? 'before this POS' : 'from before this POS';
  }

  /// The room the number before each guest takes: as wide as the longest number of the whole list in the
  /// letters it is written in, and the same whatever is typed or picked, so that no name moves.
  static double _rankRoom(BuildContext context, TextStyle? style, int rows) {
    final painter = TextPainter(
      text: TextSpan(text: '8' * '$rows'.length, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final wide = painter.width;
    painter.dispose();
    return math.max(30, wide + 6);
  }

  /// The rules the points were earned by, for the line under their sum: "1 point a dollar · they last a
  /// year", or that nobody earns now.
  static String _pointsRule(PointsRules rules, [int spent = 0]) => [
    rules.on ? rateWords(rules.earning.perDollar) : 'nobody earns now',
    'they last ${lastWords(rules.days)}',
    // what they are worth when spent, once the owner set it, and what the guests spent of them
    if (rules.spend.on) worthWords(rules.spend.worth),
    if (spent > 0) '${pointsWords(spent)} spent',
  ].join(' · ');

  /// What the foot of the list says about points, where the list says points.
  static String _pointsNote(PointsRules rules) => [
    ' Points are earned by the guest who pays a check, once it is closed, at the rate of its day; a '
        'check\'s points count for ${lastWords(rules.days)} from its day.',
    if (rules.spend.on)
      'Points a guest spent are off their count; the money they took off is a discount on that check.',
  ].join(' ');

  /// What the foot of the list says of the bonus that waits, where the owner set one for coming back.
  static String _backNote(PointsRules rules) =>
      ' A bonus waits for a guest who was here before and is on no check for '
      '${daysAwayWords(rules.earning.backDays)}: the next check they pay earns '
      '${pointsWords(rules.earning.back)} more. Nothing is sent to them: it is for whoever rings them up to say.';

  /// What a list means, in the hub's own numbers.
  String _meaning(GuestsReport report) => switch (_list) {
    GuestList.all => '',
    GuestList.regulars => '${report.regularVisits} visits or more in the last ${report.regularDays} days',
    GuestList.lapsed => '${report.regularVisits} visits or more in the year, and none for ${report.lapsedDays} days',
    GuestList.fresh => 'their first order ever was in the last ${report.newDays} days',
    GuestList.backWaiting =>
      'on no check for ${daysAwayWords(report.points!.earning.backDays)} or more, so the next check they pay earns '
          '${pointsWords(report.points!.earning.back)} for coming back',
  };

  /// The lists, each with how many are in it: with the report, as nothing is known to choose from before it.
  Widget _chips(GuestsReport report) {
    final totals = report.totals;
    Widget chip(GuestList one, String key, int count) => ChoiceChip(
      key: ValueKey('guests:$key'),
      label: Text('${one.words} ${_many(count)}'),
      selected: _list == one,
      onSelected: (_) => _relay(() => _list = one),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            chip(GuestList.all, 'all', report.shown),
            chip(GuestList.regulars, 'regulars', totals.regulars),
            chip(GuestList.lapsed, 'lapsed', totals.lapsed),
            chip(GuestList.fresh, 'new', totals.fresh),
            // who a bonus for coming back waits for, once the owner set one: the ones to ring up
            if (totals.backWaiting case final waiting? when report.saysBackWaiting)
              chip(GuestList.backWaiting, 'back-waiting', waiting),
          ],
        ),
      ),
    );
  }

  /// The tags guests carry, each a list of its own: one line that runs on sideways, so that many tags take
  /// no more of a phone than one. It stands in the head of the list and scrolls away with it; picking a
  /// tag starts the list from its top, where the line is, with the tag picked first in it.
  Widget _tagLists(GuestsReport report) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SingleChildScrollView(
      key: const ValueKey('guests-tags'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final tag in [
            ...report.carried.where((tag) => tag.tag == _tag),
            ...report.carried.where((tag) => tag.tag != _tag),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                key: ValueKey('guests-tag:${tag.tag}'),
                avatar: _tag == tag.tag ? null : const Icon(Icons.sell_outlined, size: 16),
                label: Text('${tag.tag} ${_many(tag.guests)}'),
                selected: _tag == tag.tag,
                visualDensity: VisualDensity.compact,
                onSelected: (on) => _relay(() => _tag = on ? tag.tag : null),
              ),
            ),
        ],
      ),
    ),
  );

  /// What stands over the list: the year it reads, what all the guests came to, and how it is ordered.
  Widget _head(BuildContext context, GuestsReport report) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final local = MaterialLocalizations.of(context);
    final totals = report.totals;
    final meaning = [_meaning(report), if (_tag != null) 'tagged $_tag'].where((words) => words.isNotEmpty).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          report.days == 365 ? 'The last 12 months' : 'The last ${report.days} days',
          key: const ValueKey('guests-days'),
          style: theme.textTheme.titleMedium,
        ),
        UnbrokenText(
          // the days run over two years, so each says its own
          'Everyone who ordered with a phone number, ${local.formatShortDate(report.first)} to '
          '${local.formatShortDate(report.last)}${_andWho(report)}.',
          key: const ValueKey('guests-span'),
          style: small,
        ),
        const SizedBox(height: 10),
        // The figures the list is under, each on a tile (docs/reports-look.md): how many guests is the one
        // the report is about.
        FigureTiles(
          key: const ValueKey('guests-figures'),
          tiles: [
            FigureTile(
              key: const ValueKey('guests-total'),
              label: 'Guests',
              figure: _many(report.shown),
              before: [
                _count(totals.regulars, 'regular', 'regulars'),
                '${_many(totals.lapsed)} stopped coming',
                '${_many(totals.fresh)} new',
                if (report.tagged.isNotEmpty) '${_many(report.tagged.length)} with no order',
                if (report.before.isNotEmpty) '${_many(report.before.length)} from before this POS',
              ].join(' · '),
              headline: true,
            ),
            FigureTile(
              key: const ValueKey('guests-spent'),
              label: 'They spent',
              figure: dollars(totals.spent),
              before: [
                _count(totals.visits, 'visit', 'visits'),
                if (totals.perVisit != null) '${dollars(totals.perVisit!)} a visit',
              ].join(' · '),
            ),
            if (report.hasPoints)
              FigureTile(
                key: const ValueKey('guests-points'),
                label: 'Their points',
                figure: _many(totals.points),
                before: _pointsRule(report.points!, totals.pointsSpent),
              ),
          ],
        ),
        // what the managers gave and took by hand in the year: a tap reads every change
        if (report.handRules != null && (report.byHand?.changes ?? 0) > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('guests-by-hand'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.edit_note, size: 18),
              label: Text('By hand: ${report.byHand!.words}'),
              onPressed: _openByHand,
            ),
          ),
        if (report.saysPaid && report.waiting > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Material(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('guests-waiting'),
                onTap: _openWaiting,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_count(report.waiting, 'check waits', 'checks wait')} for who paid',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                            Text(
                              '${dollars(report.waitingNet)} that counts for no guest yet. Tap to say who paid.',
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: theme.colorScheme.onSecondaryContainer),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
        // The orders the list stands in, each with its whole word. Five of them (where the list says
        // points) stand closer, so that a small phone has room for all; and where they are wider than the
        // screen all the same (large type), the line runs on sideways, as the tags under it do. It keeps
        // where it was moved to when an order is picked (the list under it is laid out anew then), so the
        // one just tapped stays in sight.
        SingleChildScrollView(
          key: const PageStorageKey<String>('guests-orders'),
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<GuestSort>(
            showSelectedIcon: false,
            style: ButtonStyle(
              visualDensity: VisualDensity.compact,
              padding: report.hasPoints ? const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)) : null,
            ),
            segments: [
              for (final sort in GuestSort.values)
                if (sort != GuestSort.points || report.hasPoints)
                  ButtonSegment(
                    value: sort,
                    label: Text(sort.words, key: ValueKey('guests-by:${sort.name}'), maxLines: 1, softWrap: false),
                  ),
            ],
            selected: {_sort},
            onSelectionChanged: (picked) => _relay(() => _sort = picked.first),
          ),
        ),
        const SizedBox(height: 8),
        if (report.carried.isNotEmpty) _tagLists(report),
        TextField(
          key: const ValueKey('guests-find'),
          controller: _find,
          textInputAction: TextInputAction.search,
          style: theme.textTheme.bodyMedium,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Find a name or a number',
            prefixIcon: const Icon(Icons.search, size: 18),
            prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            border: const OutlineInputBorder(),
            suffixIcon: _find.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('guests-find-clear'),
                    tooltip: 'Every guest again',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => _relay(_find.clear),
                  ),
          ),
          // the list is not laid out anew: that would take the keyboard from the field
          onChanged: (_) => setState(_refind),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(
            _shown.isEmpty
                ? (_find.text.trim().isEmpty ? 'No guest here.' : 'No guest by that name or number.')
                : [_count(_shown.length, 'guest', 'guests'), if (meaning.isNotEmpty) meaning].join(': '),
            key: const ValueKey('guests-shown'),
            style: small,
          ),
        ),
      ],
    );
  }

  /// What stands under an open guest: the note, since when, their favourite dishes and their latest visits.
  Widget _more(BuildContext context, Guest listed, GuestsReport report, double room) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final local = MaterialLocalizations.of(context);
    final detail = _details[listed.phone];
    final failed = _detailErrors[listed.phone];
    final guest = detail?.guest ?? listed;
    // since when they are a guest and how many orders they placed, the ones before this POS said apart;
    // no "since" where nobody knows when a customer from before first ordered
    final since = [
      if (guest.sinceKnown && guest.sinceMs > 0)
        'A guest since ${local.formatShortDate(DateTime.fromMillisecondsSinceEpoch(guest.sinceMs))}',
      guest.ordersWords,
    ].join(' · ');
    final lastBefore = guest.lastBefore;
    final noteMs = detail?.noteMs;
    final noteBy = [
      if (detail != null && detail.noteBy.isNotEmpty) detail.noteBy,
      if (noteMs != null) _dayWords(DateTime.fromMillisecondsSinceEpoch(noteMs)),
    ].join(', ');
    final tagsMs = detail?.tagsMs;
    final tagsBy = [
      if (detail != null && detail.tagsBy.isNotEmpty && tagsMs != null) detail.tagsBy,
      if (tagsMs != null) _dayWords(DateTime.fromMillisecondsSinceEpoch(tagsMs)),
    ].join(', ');
    // How the guest is reached, and which of it a manager typed: it comes with the guest read closely, so
    // it stands under every button of the guest and moves none of them.
    final reached = detail?.reached;
    String typedBy(String what) {
      final typed = reached?.by(what);
      if (typed == null) return '';
      final by = [
        if (typed.by.isNotEmpty) typed.by,
        _dayWords(DateTime.fromMillisecondsSinceEpoch(typed.atMs)),
      ].join(', ');
      return ' (typed by $by)';
    }

    final reachedSaid = [
      if (reached?.by('name') != null)
        UnbrokenText('Name: ${guest.name}${typedBy('name')}', key: ValueKey('guest-name:${listed.phone}')),
      if (reached != null && reached.email.isNotEmpty)
        UnbrokenText('E-mail: ${reached.email}${typedBy('email')}', key: ValueKey('guest-email:${listed.phone}')),
      if (reached != null && reached.address.isNotEmpty)
        UnbrokenText(
          'Address: ${reached.address}${typedBy('address')}',
          key: ValueKey('guest-address:${listed.phone}'),
        ),
    ];

    Widget label(String words) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(words, style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary)),
    );
    final reachedLines = [if (reachedSaid.isNotEmpty) label('Name, e-mail and address'), ...reachedSaid];

    return Padding(
      key: ValueKey('guest-more:${listed.phone}'),
      padding: EdgeInsets.only(left: room, right: 28, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (guest.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: UnbrokenText(
                'Tags: ${guest.tags.join(', ')}${tagsBy.isEmpty ? '' : ' ($tagsBy)'}',
                key: ValueKey('guest-tags:${listed.phone}'),
              ),
            ),
          if (guest.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: UnbrokenText(
                'Note: ${guest.note}${noteBy.isEmpty ? '' : ' ($noteBy)'}',
                key: ValueKey('guest-note:${listed.phone}'),
              ),
            ),
          // what the restaurant keeps about them is written here; a hub older than tags only reads
          if (report.keeps)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('guest-edit:${listed.phone}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: Icon(report.types ? Icons.edit_outlined : Icons.sell_outlined, size: 18),
                label: Text(
                  report.types
                      ? 'Edit guest'
                      : guest.tags.isEmpty && guest.note.isEmpty
                      ? 'Add a tag or a note'
                      : 'Change tags and note',
                ),
                // the boxes start with what the hub has of the guest: once it has said (or could not)
                onPressed: report.types && detail == null && failed == null ? null : () => _edit(guest),
              ),
            ),
          if (!guest.ordered)
            // in the list for their tags, or as a customer from before this POS: there is no visit, dish
            // or money of the year to show
            UnbrokenText(
              guest.ordersEver > 0
                  ? [
                      since,
                      // every order they placed was before this POS: when the last of them was
                      if (guest.ordersBefore < guest.ordersEver)
                        _noOrder(guest, report)
                      else if (lastBefore != null)
                        'the last ${_dayWords(lastBefore)}',
                    ].join(' · ')
                  : guest.before
                  ? 'No order from this number yet. They are in the list as a customer from before this POS.'
                  : _byHandOnly(guest)
                  ? 'No order from this number yet. They were added to the list by hand.'
                  : 'No order from this number yet. They are in the list for the tags they carry.',
              key: ValueKey('guest-since:${listed.phone}'),
              style: small,
            ),
          // a guest with no visit has no points but the ones a manager gave them
          if (!guest.ordered && report.handRules != null && guest.points > 0)
            UnbrokenText(_pointsOf(guest, detail), key: ValueKey('guest-points:${listed.phone}'), style: small),
          // but a bonus waits for them too, where they were here before the year
          if (!guest.ordered) ?_backWaits(guest, report, small),
          if (!guest.ordered && report.handRules != null) ..._handed(context, listed, guest, detail, report),
          if (!guest.ordered) ...reachedLines,
          if (guest.ordered) ...[
            UnbrokenText(since, key: ValueKey('guest-since:${listed.phone}'), style: small),
            Text(
              [
                if (guest.perVisit != null) '${dollars(guest.perVisit!)} a visit',
                ?guest.paidWords, // some of their visits were tables another guest paid
                '${_count(guest.lately, 'visit', 'visits')} in the last ${report.regularDays} days',
              ].join(' · '),
              key: ValueKey('guest-rate:${listed.phone}'),
              style: small,
            ),
            if (report.hasPoints)
              UnbrokenText(_pointsOf(guest, detail), key: ValueKey('guest-points:${listed.phone}'), style: small),
            ?_backWaits(guest, report, small),
            ..._handed(context, listed, guest, detail, report),
            ...reachedLines,
            if (guest.favourites.isNotEmpty) ...[
              label('Favorite dishes'),
              for (final dish in guest.favourites)
                ReportLine(
                  key: ValueKey('guest-dish:${listed.phone}:${dish.name}'),
                  dish.name,
                  '${_many(dish.count)}×',
                ),
            ],
            label('Latest visits'),
          ],
          if (failed != null)
            NotRead.line(
              failed,
              wordsKey: ValueKey('guest-error:${listed.phone}'),
              onAgain: () => _loadDetail(listed.phone),
            )
          else if (detail == null && guest.ordered)
            Padding(
              key: ValueKey('guest-reading:${listed.phone}'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: const LinearProgressIndicator(),
            )
          else if (detail != null)
            for (final visit in detail.latest) ...[
              InkWell(
                key: ValueKey('guest-visit:${listed.phone}:${visit.orderId}'),
                onTap: () => Navigator.of(context).push(
                  PosPageRoute<void>(
                    builder: (_) => CheckHistoryScreen(api: widget.api, token: widget.token, orderId: visit.orderId),
                  ),
                ),
                child: ReportLine(
                  [
                    _dayWords(visit.day, weekday: true),
                    // the table by its name, where the hub says which
                    visit.table.isNotEmpty ? 'Table ${visit.table}' : kindLabel(visit.kind),
                  ].join(' · '),
                  // a visit at a table somebody else paid says so where its money would stand
                  visit.unpaidWords ?? dollars(visit.net),
                  // what the visit earned the guest, or why nothing, where the list says points
                  under: [
                    if (visit.dishWords.isNotEmpty) visit.dishWords,
                    if (report.hasPoints) ?visit.pointsSaid,
                    // the rate of a slow time, on a visit that earned at one
                    if (report.hasPoints && visit.points > 0) ?visit.timesSaid,
                    // the bonus of a first visit, on the one visit that carried it
                    if (report.hasPoints) ?visit.firstSaid,
                    // and the bonus for coming back, on a visit that carried one
                    if (report.hasPoints) ?visit.backSaid,
                    if (report.hasPoints) ?visit.spentSaid,
                  ].join(' · '),
                  underWide: true,
                ),
              ),
              // a table of several guests: who paid it can be said here, or said otherwise
              if (report.saysPaid && visit.shared)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('guest-visit-paid:${listed.phone}:${visit.orderId}'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                    label: Text(visit.waits ? 'Say who paid' : 'Who paid'),
                    onPressed: () => _whoPaid(visit),
                  ),
                ),
            ],
        ],
      ),
    );
  }

  /// Under an open guest's points: the bonus for coming back that waits for them, where one does. What
  /// whoever rings them up can say; null for a guest who is not away the days the owner set.
  Widget? _backWaits(Guest guest, GuestsReport report, TextStyle? small) {
    final words = report.saysBackWaiting ? guest.backWords : null;
    return words == null ? null : Text(words, key: ValueKey('guest-back:${guest.phone}'), style: small);
  }

  /// Under an open guest's points: the button a manager gives or takes points with, and what managers gave
  /// and took by hand in the year, the newest first. Nothing where the hub takes no change by hand.
  List<Widget> _handed(BuildContext context, Guest listed, Guest guest, GuestDetail? detail, GuestsReport report) {
    final rules = report.handRules;
    if (rules == null) return const [];
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('guest-by-hand:${listed.phone}'),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          icon: const Icon(Icons.exposure, size: 18),
          label: const Text('Give or take points'),
          onPressed: () => _byHand(guest, rules),
        ),
      ),
      for (final change in detail?.pointsChanges ?? const <HandChange>[])
        ReportLine(
          key: ValueKey('guest-hand:${listed.phone}:${change.id}'),
          change.reason,
          signedPoints(change.points),
          under: [
            '${change.given ? 'Given' : 'Taken'} by ${change.by.isEmpty ? 'a manager' : change.by}',
            _dayWords(DateTime.fromMillisecondsSinceEpoch(change.atMs)),
            if (change.gone)
              'they count no more'
            else if (change.until != null)
              'they count until ${_dayWords(change.until!)}',
          ].join(' · '),
          underWide: true,
        ),
    ];
  }

  /// What an open guest's line says of their points: how many, and of those the ones that stop counting
  /// first with their last day.
  String _pointsOf(Guest guest, GuestDetail? detail) {
    final spent = guest.pointsSpent > 0 ? ' · ${_many(guest.pointsSpent)} spent' : '';
    if (guest.points <= 0) return 'No points now$spent';
    final next = detail?.pointsNext;
    if (next == null) return '${pointsWords(guest.points)}$spent';
    final until = _dayWords(next.until); // with its year when that is not this one
    return next.points >= guest.points
        ? '${pointsWords(guest.points)} · they count until $until$spent'
        : '${pointsWords(guest.points)} · ${_many(next.points)} of them count until $until$spent';
  }

  Widget _guest(BuildContext context, Guest guest, int rank, GuestsReport report, double room) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final open = _open.contains(guest.phone);
    // "regular" in green and "stopped coming" in red, as up and down are in the other reports
    final Change? standing = guest.lapsed
        ? (words: 'stopped coming', up: false)
        : guest.regular
        ? (words: 'regular', up: true)
        : null;
    return Column(
      key: ValueKey('guest:${guest.phone}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey('guest-row:${guest.phone}'),
          onTap: () => _toggle(guest),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: room,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text('$rank', maxLines: 1, style: small?.copyWith(fontFeatures: PosTheme.tabular)),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ReportLine(
                        guest.called,
                        // A guest with no order has no money to say: the line under their name says so. Of
                        // a customer from before this POS, how often they ordered before stands there.
                        guest.ordered
                            ? dollars(guest.spent)
                            : guest.ordersBefore > 0
                            ? _count(guest.ordersBefore, 'order', 'orders')
                            : '',
                        count: guest.ordered ? _count(guest.visits, 'visit', 'visits') : '',
                        under: [
                          if (guest.name.isNotEmpty) guest.number,
                          // a customer from before this POS: how often they ordered before, and when last
                          guest.ordered
                              ? 'last ${_dayWords(guest.last)}'
                              : guest.before
                              ? _beforeWords(guest)
                              : _noOrder(guest, report),
                          if (guest.isNew) 'new',
                          if (report.hasPoints && guest.points > 0) pointsWords(guest.points),
                          // the bonus for coming back that waits for them, where they are away that long
                          if (report.saysBackWaiting) ?guest.backSaid,
                        ].join(' · '),
                        change: standing,
                        underWide: true,
                      ),
                      if (guest.tags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Wrap(
                            key: ValueKey('guest-marks:${guest.phone}'),
                            spacing: 6,
                            runSpacing: 4,
                            children: [for (final tag in guest.tags) GuestTagMark(tag)],
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3, left: 4),
                    child: FoldArrow(
                      out: open,
                      size: 22,
                      color: scheme.onSurfaceVariant,
                      semanticLabel: open ? 'Close' : 'Tags, note, favorite dishes and visits',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Unfold(open: open, builder: (context) => _more(context, guest, report, room)),
        const Divider(height: 9),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final Widget body;
    if (report == null && _error != null) {
      body = SpanError(prefix: 'guests', why: _error!, onRetry: _load);
    } else if (report == null) {
      body = const SpanReading(prefix: 'guests', many: true);
    } else {
      final small = Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
      final shown = _shown;
      // Rows are added as the list is scrolled. Where it stands by the last of them with no scrolling left
      // to say so (it was moved past them in one go), they are added once this frame is laid out.
      if (_rows < shown.length) SchedulerBinding.instance.addPostFrameCallback((_) => mounted ? _further() : null);
      final room = _rankRoom(context, small?.copyWith(fontFeatures: PosTheme.tabular), report.shown);
      body = KeyedSubtree(
        key: ValueKey(_laid),
        child: ListView.builder(
          key: const ValueKey('guests-list'),
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          // the rows laid out so far, under the head; the words at the foot come after the last guest
          itemCount: math.min(shown.length, _rows) + 2,
          itemBuilder: (context, index) {
            if (index == 0) return _head(context, report);
            if (index <= math.min(shown.length, _rows)) return _guest(context, shown[index - 1], index, report, room);
            // more guests follow: they are laid out before the list is scrolled this far
            if (_rows < shown.length) return const SizedBox(height: 24);
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'A guest is a phone number that ordered: a table with no number on its check is not in the '
                'list. A visit is an order with a dish on it; one voided whole is none. What a guest spent is '
                'what their checks came to before tax, charges and tips, less comps and discounts. A regular '
                'came ${report.regularVisits} times or more in the last ${report.regularDays} days. A guest '
                'stopped coming who came ${report.regularVisits} times or more in the year and not for '
                '${report.lapsedDays} days. A new guest placed their first order ever in the last '
                '${report.newDays} days.'
                '${!report.keeps
                    ? ''
                    : report.types
                    ? ' Open a guest to change their name, e-mail, address, tags or note; the button at the '
                          'top adds a guest by their number. What is typed there stands over what their '
                          'orders say.'
                    : ' Open a guest to put a tag on them or to write their note.'}'
                '${report.tagged.isEmpty
                    ? ''
                    : report.tagged.any(_byHandOnly)
                    ? _typedToo
                    : _taggedToo}'
                '${report.before.isEmpty ? '' : _beforeToo}'
                '${report.hasPoints ? _pointsNote(report.points!) : ''}'
                '${report.saysBackWaiting ? _backNote(report.points!) : ''}',
                key: const ValueKey('guests-note'),
                style: small,
              ),
            );
          },
        ),
      );
    }
    return Scaffold(
      appBar: readBar(
        context,
        'Guests',
        prefix: 'guests',
        failed: report == null ? null : _error,
        onRead: _load,
        first: [
          // a guest nobody ordered from yet, typed in: where the hub keeps one
          if (report != null && report.types)
            IconButton(
              key: const ValueKey('guests-add'),
              tooltip: 'Add a guest',
              icon: const Icon(Icons.person_add_alt_1_outlined),
              onPressed: _add,
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ReportPage.columnAtMost),
          child: Column(
            children: [
              if (report != null) _chips(report),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}
