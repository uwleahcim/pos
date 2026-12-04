import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../menu.dart';
import '../points.dart';
import 'compact.dart';
import 'dish_finder.dart';

/// The rules of the points, as a manager sets them for the location (docs/points.md): how many points a
/// dollar earns, what earns, and how long points last. Saved on the hub. Nobody earns until a rate is set
/// here, and a rate of 0 turns earning off again.
///
/// What earns counts from the day it is saved: a check of an earlier day keeps what it earned, so the
/// dialog says since when the rules it shows have counted.
///
/// Under them, for a hub that knows of spending: what points are worth when a guest spends them (the
/// dollars 100 points take off a check; empty or 0 is off, as it is until somebody sets it), whether they
/// take money off alcoholic drinks (off), and whether spending asks for a manager's PIN (on).
///
/// Then, for a hub that knows of dishes for points: the dishes a guest can trade points for, each with
/// what one of it costs (none until somebody lists one; a dish is picked from the menu, and its size
/// where it has several). The two switches of spending count for a trade too.
///
/// And last, for a hub that can say points on the bill: whether the guest's bill says them (off until
/// somebody turns it on).
///
/// Beside the rate, for a hub that knows of it: the points a number that is new earns with its first paid
/// check, once (empty or 0 is none, as it is until somebody sets one). It is part of what earns, so it
/// counts from the day it is saved like the rate.
///
/// Under that, for a hub that knows of them: the slow times, each the days of the week, all day or some
/// hours, and how many times the points a check opened then earns (none until somebody adds one, and every
/// day earns alike). They are part of what earns too, and count from the day they are saved.
///
/// With them, for a hub that knows of those: the dates that earn more, each one day of the calendar from
/// today to a year ahead, all day or some hours, and its rate (none until somebody adds one). A date counts
/// like a slow time on that day alone, and the hub drops it from the list once it is past.
///
/// With the switches of the bill, for a hub that can do it: whether a bill that says what its check earns
/// also names the slow times (off until somebody turns it on).
class PointsDialog extends StatefulWidget {
  const PointsDialog({super.key, required this.api, required this.token, required this.rules});

  final PosApi api;
  final String token;
  final PointsRules rules;

  /// One line on the points for the Location screen.
  static String summary(PointsRules? rules) =>
      rules == null ? 'The hub has not answered about points (an older hub: update it)' : rules.summary;

  @override
  State<PointsDialog> createState() => _PointsDialogState();
}

/// One dish of the list as the dialog holds it: the dish, and the box its cost is typed in.
class _RewardRow {
  _RewardRow(this.reward) : cost = TextEditingController(text: reward.points > 0 ? '${reward.points}' : '');

  final PointsReward reward;
  final TextEditingController cost;
}

/// What a slow time and a date that earns more have alike while they are set: a rate, hours where it is not
/// all day (minutes after midnight), and the name the bill says with it.
abstract class _MoreRow {
  _MoreRow({String? times, bool? allDay, int? from, int? until, String name = ''})
    : times = times ?? '2',
      allDay = allDay ?? true,
      from = from ?? 14 * 60,
      until = until ?? 17 * 60,
      name = TextEditingController(text: name),
      naming = name.isNotEmpty;

  String times;
  bool allDay;
  int from;
  int until;

  /// The name the bill says with it (docs/points.md, "A name for a date" and "A name for a slow time"), as
  /// it is typed, and whether its box shows: it does for one that has a name, and once somebody taps Name.
  final TextEditingController name;
  final FocusNode nameFocus = FocusNode();
  bool naming;

  /// Whether the box says an example of a name under it: it does from the tap that opened it empty until
  /// the name is taken off or the rules are closed, whatever is typed meanwhile. Words that went with the
  /// first letter pulled every row under this one up (docs/nothing-shifts.md, "Under a box"). A row that
  /// came with its name has none: it is no taller than it must be.
  bool example = false;

  /// The name as it would be saved: its spaces put right, and none while its box is closed.
  String get named => naming ? dateName(name.text) : '';

  void dispose() {
    name.dispose();
    nameFocus.dispose();
  }

  /// What keeps its hours from being saved as they stand; null where nothing does.
  String? get hoursProblem => !allDay && from >= until ? 'The hours end after they start, on the same day' : null;
}

/// One slow time as the dialog holds it while it is set: its days, its rate, its hours and its name.
class _SlowRow extends _MoreRow {
  _SlowRow([SlowTime? slow])
    : days = {...?slow?.days},
      super(times: slow?.times, allDay: slow?.allDay, from: slow?.from, until: slow?.until, name: slow?.name ?? '');

  final Set<int> days;

  /// What keeps it from being saved as it stands; null where nothing does.
  String? get problem => days.isEmpty ? 'Pick at least one day, or take this slow time off' : hoursProblem;

  SlowTime get slow => SlowTime(
    days: days.toList()..sort(),
    times: times,
    from: allDay ? null : from,
    until: allDay ? null : until,
    name: named,
  );
}

/// One date that earns more as the dialog holds it while it is set: its day, its rate, its hours, and
/// whether it comes back every year ([yearly]; its [date] is then the day it next falls on).
class _DateRow extends _MoreRow {
  _DateRow(this.date, [SlowDate? one, this.yearly = false, this.leapDay = false])
    : super(times: one?.times, allDay: one?.allDay, from: one?.from, until: one?.until, name: one?.name ?? '');

  DateTime date;
  bool yearly;

  /// The hub holds it as February 29, which falls on the 28th in a year that has none: [date] is then that
  /// 28th, and the 29th is what is saved for as long as nobody picks it another day.
  bool leapDay;

  /// What keeps it from being saved as it stands; null where nothing does.
  String? get problem => hoursProblem;

  SlowDate get slow =>
      SlowDate(date: date, times: times, from: allDay ? null : from, until: allDay ? null : until, name: named);

  /// As a date of every year: its month and its day, with its rate, its hours and its name.
  YearlyDate get every {
    final one = YearlyDate.from(slow);
    return leapDay && one.month == 2 && one.day == 28
        ? YearlyDate(month: 2, day: 29, times: one.times, from: one.from, until: one.until, name: one.name)
        : one;
  }

  /// "Every Dec 24": how its row names it while it comes back every year.
  String get everySaid {
    final one = every;
    return 'Every ${one.dayWords}${one.month == 2 && one.day == 29 ? ' (Feb 28 in a year with none)' : ''}';
  }
}

/// The rates a slow time or a date is offered at; one the hub holds beside them is shown with them.
const _slowTimes = ['1.5', '2', '3'];

class _PointsDialogState extends State<PointsDialog> {
  late final _rate = TextEditingController(text: widget.rules.on ? widget.rules.earning.perDollar : '');
  late final _days = TextEditingController(text: '${widget.rules.days}');
  late final _first = TextEditingController(
    text: widget.rules.earning.firstVisit > 0 ? '${widget.rules.earning.firstVisit}' : '',
  );
  late final _back = TextEditingController(text: widget.rules.earning.back > 0 ? '${widget.rules.earning.back}' : '');
  late final _backDays = TextEditingController(text: '${widget.rules.earning.backDays}');
  late bool _dineIn = widget.rules.earning.dineIn;
  late bool _takeout = widget.rules.earning.takeout;
  late bool _delivery = widget.rules.earning.delivery;
  late bool _catering = widget.rules.earning.catering;
  late bool _alcohol = widget.rules.earning.alcohol;
  late final _worth = TextEditingController(text: widget.rules.spend.on ? widget.rules.spend.worth : '');
  late bool _spendAlcohol = widget.rules.spend.alcohol;
  late bool _spendPin = widget.rules.spend.pin;
  late bool _onBill = widget.rules.onBill;
  late bool _askNumber = widget.rules.askNumber;
  late bool _rewardsOnBill = widget.rules.rewardsOnBill;
  late bool _slowOnBill = widget.rules.slowOnBill;
  late final List<_RewardRow> _rewards = [for (final reward in widget.rules.rewards) _RewardRow(reward)];
  late final List<_SlowRow> _slow = [for (final one in widget.rules.earning.slow) _SlowRow(one)];

  /// The dates of one year and the ones that come back every year, each of those as the day it next falls
  /// on, in one list by the calendar from today.
  late final List<_DateRow> _dates = [
    for (final one in widget.rules.earning.dates) _DateRow(one.date, one),
    for (final one in widget.rules.earning.yearly)
      _DateRow(one.next(_today), one.dated(_today), true, one.month == 2 && one.day == 29),
  ]..sort((a, b) => SlowDate.soonest(a.slow, b.slow));

  /// How many of the dates are of one year, and how many come back every year: each list has its most.
  int get _single => _dates.where((row) => !row.yearly).length;
  int get _yearly => _dates.where((row) => row.yearly).length;

  /// Whether this date's tick can be changed: not where the list it would go to is full.
  bool _canTick(_DateRow row) => row.yearly ? _single < widget.rules.datesMost : _yearly < widget.rules.yearlyMost;

  /// The hub's day, which a date that earns more is counted from; this device's where the hub said none.
  late final DateTime _today = () {
    final day = widget.rules.today ?? DateTime.now();
    return DateTime(day.year, day.month, day.day);
  }();
  String? _rewardMessage;
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _rate.dispose();
    _days.dispose();
    _first.dispose();
    _back.dispose();
    _backDays.dispose();
    _worth.dispose();
    for (final row in _rewards) {
      row.cost.dispose();
    }
    for (final row in <_MoreRow>[..._slow, ..._dates]) {
      row.dispose();
    }
    super.dispose();
  }

  /// What a dish costs as typed: a whole number of points from 1; null for what is none.
  int? _cost(_RewardRow row) {
    final points = int.tryParse(row.cost.text.trim());
    return points != null && points > 0 && points <= widget.rules.rewardPointsMost ? points : null;
  }

  bool get _rewardsBad => _rewards.any((row) => _cost(row) == null);

  /// The list as it would be saved, where it is not the list the hub has: null leaves the hub's alone.
  List<PointsReward>? get _rewardsChanged {
    if (!widget.rules.trades || _rewardsBad) return null;
    final now = [for (final row in _rewards) row.reward.costing(_cost(row)!)];
    String said(PointsReward one) => '${one.item}|${one.variant}|${one.points}';
    final same = now.map(said).join(',') == widget.rules.rewards.map(said).join(',');
    return same ? null : now;
  }

  /// A dish is picked from the menu, and its size where it has several: any size, or one of them.
  Future<void> _addReward() async {
    setState(() => _rewardMessage = null);
    final picked = await showDialog<MenuEntry>(
      context: context,
      builder: (_) => DishFinderDialog(api: widget.api, title: 'Which dish for points?'),
    );
    if (picked == null || !mounted) return;
    var variant = picked.variants.length == 1 ? picked.variants.first.variantId : '';
    var size = '';
    if (picked.variants.length > 1) {
      final chosen = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(picked.name),
          children: [
            SimpleDialogOption(
              key: const ValueKey('reward-size:any'),
              onPressed: () => Navigator.of(context).pop(''),
              child: const Text('Any size, for the same points'),
            ),
            for (final one in picked.variants)
              SimpleDialogOption(
                key: ValueKey('reward-size:${one.variantId}'),
                onPressed: () => Navigator.of(context).pop(one.variantId),
                child: Text('${one.name.isEmpty ? one.variantId : one.name} · \$${one.price}'),
              ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      variant = chosen;
      size = picked.variants.where((one) => one.variantId == chosen).firstOrNull?.name ?? '';
    }
    final there = _rewards.where((row) {
      final had = row.reward;
      return had.item == picked.item && (had.variant.isEmpty || variant.isEmpty || had.variant == variant);
    }).firstOrNull;
    if (there != null) {
      setState(() => _rewardMessage = '${there.reward.words} is on the list already.');
      return;
    }
    setState(() {
      _message = null;
      _rewards.add(
        _RewardRow(PointsReward(item: picked.item, points: 0, variant: variant, name: picked.name, size: size)),
      );
    });
  }

  void _removeReward(_RewardRow row) {
    setState(() {
      _message = null;
      _rewardMessage = null;
      _rewards.remove(row);
    });
    // after the frame that takes its box off the screen
    WidgetsBinding.instance.addPostFrameCallback((_) => row.cost.dispose());
  }

  /// The rate as typed: an empty box is 0, which is off.
  String? get _typedRate => _rate.text.trim().isEmpty ? '0' : rateTyped(_rate.text, most: widget.rules.perDollarMost);

  int? get _typedDays {
    final days = int.tryParse(_days.text.trim());
    return days != null && days >= widget.rules.daysLeast && days <= widget.rules.daysMost ? days : null;
  }

  String? get _rateProblem =>
      _typedRate == null ? 'A number from 0 to ${widget.rules.perDollarMost}, like 1 or 1.5' : null;

  String? get _daysProblem =>
      _typedDays == null ? 'From ${widget.rules.daysLeast} to ${widget.rules.daysMost} days' : null;

  /// The bonus for a first visit as typed: an empty box is 0, which is none.
  int? get _typedFirst {
    if (_first.text.trim().isEmpty) return 0;
    final points = int.tryParse(_first.text.trim());
    return points != null && points >= 0 && points <= widget.rules.firstVisitMost ? points : null;
  }

  String? get _firstProblem =>
      _typedFirst == null ? 'A whole number of points, from 0 to ${manyWords(widget.rules.firstVisitMost)}' : null;

  /// The bonus for coming back as typed: an empty box is 0, which is none.
  int? get _typedBack {
    if (_back.text.trim().isEmpty) return 0;
    final points = int.tryParse(_back.text.trim());
    return points != null && points >= 0 && points <= widget.rules.backMost ? points : null;
  }

  String? get _backProblem =>
      _typedBack == null ? 'A whole number of points, from 0 to ${manyWords(widget.rules.backMost)}' : null;

  /// The days away as typed. The box shows only beside a bonus: with none it stays what the hub holds.
  int? get _typedBackDays {
    final days = int.tryParse(_backDays.text.trim());
    return days != null && days >= widget.rules.backDaysLeast && days <= widget.rules.backDaysMost ? days : null;
  }

  String? get _backDaysProblem =>
      _typedBackDays == null ? 'From ${widget.rules.backDaysLeast} to ${widget.rules.backDaysMost} days' : null;

  /// A bonus for coming back with days nobody can read is no rule.
  bool get _backBad => _typedBack == null || ((_typedBack ?? 0) > 0 && _typedBackDays == null);

  bool get _slowBad =>
      _slow.any((row) => row.problem != null || _nameProblem(row) != null) ||
      _dates.any((row) => row.problem != null || _nameProblem(row) != null);

  /// How many characters the hub keeps of the name of a date, or of a slow time, at the most.
  int _nameMost(_MoreRow row) => row is _SlowRow ? widget.rules.slowNameMost : widget.rules.dateNameMost;

  /// What keeps a name from being saved as typed; null where nothing does. The box holds no more than the
  /// hub keeps, but the hub counts a face made of several signs as each of them.
  String? _nameProblem(_MoreRow row) =>
      row.named.runes.length > _nameMost(row) ? '${_nameMost(row)} characters at the most' : null;

  /// The box for the name of a date or a slow time opens, ready to be typed in.
  void _nameDate(_MoreRow row) {
    setState(() {
      _message = null;
      row.naming = true;
      row.example = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && row.naming) row.nameFocus.requestFocus();
    });
  }

  /// The name comes off, and its box closes.
  void _unnameDate(_MoreRow row) => setState(() {
    _message = null;
    row.name.clear();
    row.naming = false;
    row.example = false;
  });

  /// A date or a slow time comes off its list.
  void _removeDate(_MoreRow row) {
    setState(() {
      _message = null;
      row is _SlowRow ? _slow.remove(row) : _dates.remove(row);
    });
    // after the frame that takes its box off the screen
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  /// The button that opens the box for a name ([kind]: `slow` or `date`), on the row's own line of buttons.
  Widget _nameButton(String kind, int i, _MoreRow row) => ActionChip(
    key: ValueKey('points-$kind-name-add:$i'),
    avatar: const Icon(Icons.label_outline, size: 18),
    label: const Text('Name'),
    tooltip: kind == 'slow' ? 'A name the bill says with the days' : 'A name the bill says beside the day',
    visualDensity: VisualDensity.compact,
    onPressed: () => _nameDate(row),
  );

  /// The name, in a box on the row itself: no window opens over the list.
  Widget _nameBox(String kind, int i, _MoreRow row) => Padding(
    padding: const EdgeInsetsDirectional.only(top: 8, end: 8, bottom: 2),
    child: TextField(
      key: ValueKey('points-$kind-name:$i'),
      controller: row.name,
      focusNode: row.nameFocus,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [LengthLimitingTextInputFormatter(_nameMost(row))],
      decoration: InputDecoration(
        labelText: 'Name on the bill',
        isDense: true,
        border: const OutlineInputBorder(),
        errorText: _nameProblem(row),
        // the example stands under the box and not in it, where it could be taken for a name already typed.
        // It stays while the name is typed, so the rows under this one do not move at the first letter; a
        // row that came with its name has none, as space is dear
        helperText: !row.example
            ? null
            : kind == 'slow'
            ? 'Such as Early bird. The bill says it with the days'
            : 'Such as Our birthday. The bill says it beside the day',
        helperMaxLines: 3, // whole on a small phone with large type
        suffixIcon: IconButton(
          key: ValueKey('points-$kind-name-remove:$i'),
          tooltip: 'Take the name off',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => _unnameDate(row),
        ),
      ),
      onChanged: (_) => setState(() => _message = null),
    ),
  );

  /// An hour as this device writes one; the end of the day is midnight.
  String _hour(int minutes) => minutes >= 24 * 60
      ? 'midnight'
      : MaterialLocalizations.of(context).formatTimeOfDay(
          TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        );

  /// The hour a slow time or a date starts or ends at, picked on the device's clock. Midnight as an end is
  /// the end of the day.
  Future<void> _pickHour(_MoreRow row, {required bool start}) async {
    final was = start ? row.from : row.until;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (was ~/ 60) % 24, minute: was % 60),
      helpText: start ? 'More points from' : 'More points until',
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    setState(() {
      _message = null;
      if (start) {
        row.from = minutes;
      } else {
        row.until = minutes == 0 ? 24 * 60 : minutes;
      }
    });
  }

  /// A day picked on the device's calendar, from the hub's today to as far ahead as it takes one; null
  /// where nobody picked one.
  Future<DateTime?> _pickDay([DateTime? was]) async {
    final last = DateTime(_today.year, _today.month, _today.day + widget.rules.datesAhead);
    final picked = await showDatePicker(
      context: context,
      initialDate: was == null || was.isBefore(_today)
          ? _today
          : was.isAfter(last)
          ? last
          : was,
      firstDate: _today,
      lastDate: last,
      currentDate: _today,
      helpText: 'More points on',
    );
    return picked == null ? null : DateTime(picked.year, picked.month, picked.day);
  }

  /// A date is added once its day is picked, among the others by the calendar.
  Future<void> _addDate() async {
    final day = await _pickDay();
    if (day == null || !mounted) return;
    setState(() {
      _message = null;
      final after = _dates.indexWhere((one) => one.date.isAfter(day));
      _dates.insert(after < 0 ? _dates.length : after, _DateRow(day));
    });
  }

  Future<void> _changeDate(_DateRow row) async {
    final day = await _pickDay(row.date);
    if (day == null || !mounted) return;
    setState(() {
      _message = null;
      row.date = day;
      row.leapDay = false;
    });
  }

  /// A date as its row says it: "Thu, Dec 24", with its year where that is not this one.
  String _dateSaid(DateTime day) => '${dateWords(day)}${day.year == _today.year ? '' : ', ${day.year}'}';

  /// The day after the hub's today: the first day a bill of today can name.
  DateTime get _tomorrow => DateTime(_today.year, _today.month, _today.day + 1);

  /// Whether a bill of today names this date that comes back every year: the day it next falls on after
  /// today is within the days the hub names one in.
  bool _nearOnBill(_DateRow row) {
    final next = row.every.next(_tomorrow);
    final last = DateTime(_today.year, _today.month, _today.day + widget.rules.yearlyBillDays);
    return !next.isAfter(last);
  }

  /// The rates of a slow time or a date ([kind]: `slow` or `date`) as buttons.
  Widget _ratesOf(String kind, int i, _MoreRow row) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final times in [..._slowTimes, if (!_slowTimes.contains(row.times)) row.times])
          ChoiceChip(
            key: ValueKey('points-$kind-times:$i:$times'),
            label: Text(_timesLabel(times)),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selected: row.times == times,
            onSelected: (_) => setState(() {
              _message = null;
              row.times = times;
            }),
          ),
      ],
    ),
  );

  /// All day or some hours, and the two hours where it is some.
  Widget _hoursOf(String kind, int i, _MoreRow row) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          key: ValueKey('points-$kind-all-day:$i'),
          label: const Text('All day'),
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          selected: row.allDay,
          onSelected: (_) => setState(() {
            _message = null;
            row.allDay = true;
          }),
        ),
        ChoiceChip(
          key: ValueKey('points-$kind-hours:$i'),
          label: const Text('Some hours'),
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          selected: !row.allDay,
          onSelected: (_) => setState(() {
            _message = null;
            row.allDay = false;
          }),
        ),
        if (!row.allDay) ...[
          OutlinedButton(
            key: ValueKey('points-$kind-from:$i'),
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => _pickHour(row, start: true),
            child: Text('From ${_hour(row.from)}'),
          ),
          OutlinedButton(
            key: ValueKey('points-$kind-until:$i'),
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => _pickHour(row, start: false),
            child: Text('Until ${_hour(row.until)}'),
          ),
        ],
      ],
    ),
  );

  /// What 100 points take off, as typed: an empty box is 0, which is off.
  String? get _typedWorth => _worth.text.trim().isEmpty ? '0' : rateTyped(_worth.text, most: widget.rules.worthMost);

  String? get _worthProblem =>
      _typedWorth == null ? 'An amount from 0 to ${widget.rules.worthMost} dollars, like 5 or 2.50' : null;

  /// A rate with no kind of order to earn it is no rule: the hub says so too.
  bool get _nothingEarns => rateOf(_typedRate ?? '0') > 0 && !_dineIn && !_takeout && !_delivery;

  Future<void> _save() async {
    final rate = _typedRate, days = _typedDays, worth = _typedWorth, first = _typedFirst;
    if (rate == null || days == null || worth == null || first == null || _nothingEarns || _rewardsBad || _slowBad) {
      return;
    }
    if (_backBad) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.savePoints(
        widget.token,
        PointsChange(
          perDollar: rate,
          dineIn: _dineIn,
          takeout: _takeout,
          delivery: _delivery,
          catering: _catering,
          alcohol: _alcohol,
          days: days,
          // a hub older than spending is not told of it
          worth: widget.rules.spends ? worth : null,
          spendAlcohol: _spendAlcohol,
          spendPin: _spendPin,
          // nor is one older than points on the bill
          onBill: widget.rules.bills ? _onBill : null,
          // nor one older than asking for a number there
          askNumber: widget.rules.asks ? _askNumber : null,
          // the dishes for points go as one list, and only where it is not the list the hub has
          rewards: _rewardsChanged,
          // and a hub older than dishes on the bill is not told of those
          rewardsOnBill: widget.rules.namesDishes ? _rewardsOnBill : null,
          // nor one older than the bonus for a first visit of that
          firstVisit: widget.rules.welcomes ? first : null,
          // nor one older than slow times of those: the whole list, empty for none
          slow: widget.rules.slows ? [for (final row in _slow) row.slow] : null,
          // nor one older than dates that earn more of those: the whole list too
          dates: widget.rules.dated
              ? [
                  for (final row in _dates)
                    if (!row.yearly) row.slow,
                ]
              : null,
          // nor one older than dates that come back every year of those: a list of its own
          yearly: widget.rules.yearly
              ? [
                  for (final row in _dates)
                    if (row.yearly) row.every,
                ]
              : null,
          // one that keeps a name with a date is told these dates say theirs: a date sent with none has none
          names: widget.rules.named ? true : null,
          // and one that keeps a name with a slow time, that these slow times say theirs
          slowNames: widget.rules.slowNamed ? true : null,
          // nor one older than naming them on the bill of that
          slowOnBill: widget.rules.namesSlow ? _slowOnBill : null,
          // nor one older than the bonus for coming back of that; with no bonus the days stay as they are
          back: widget.rules.returns ? _typedBack : null,
          backDays: widget.rules.returns && (_typedBack ?? 0) > 0 ? _typedBackDays : null,
        ),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = err.status == null
            ? 'The hub is not answering: nothing was saved.'
            : err.detail?['message'] as String? ?? err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final local = MaterialLocalizations.of(context);
    final rules = widget.rules;
    final rate = _typedRate;
    final earns = rate != null && rateOf(rate) > 0;
    // $20.00 of food at this rate, so the figure means something before it is saved
    final sample = earns ? pointsEarned(20, rate) : 0;
    final worth = _typedWorth;
    final spends = worth != null && rateOf(worth) > 0;
    final first = _typedFirst;
    final back = _typedBack, away = _typedBackDays;

    Widget earnsOn(String key, String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) =>
        SwitchListTile(
          key: ValueKey('points-$key'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: value,
          onChanged: (on) => setState(() => onChanged(on)),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
        );

    return AlertDialog(
      title: const Text('Points'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24), // a phone keeps its width
      content: SizedBox(
        width: adaptiveDialogWidth(context, compactWidth: 380, mediumWidth: 560, expandedWidth: 680),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  'The guest who pays a check earns points on it, once the check is closed: so many a dollar of '
                      'what it came to before tax, charges and tips, less comps and discounts.',
                  rules.spends
                      ? 'Further down: what points are worth when a guest spends them.'
                      : 'Points are counted and shown; this hub cannot spend them yet (update it).',
                ].join(' '),
                key: const ValueKey('points-says'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16), // clear of the box's own label, which stands on its upper edge
              TextField(
                key: const ValueKey('points-rate'),
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                decoration: InputDecoration(
                  labelText: 'Points a dollar',
                  hintText: '0',
                  border: const OutlineInputBorder(),
                  errorText: _rateProblem,
                  helperText: earns
                      ? 'A \$20.00 check earns ${pointsWords(sample)}'
                      : 'Off: nobody earns. Set 1 for one point a dollar',
                  helperMaxLines: 2, // whole on a small phone with large type
                ),
                onChanged: (_) => setState(() => _message = null),
              ),
              const SizedBox(height: 10),
              Text('What earns', style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
              earnsOn('dine-in', 'Tables and bar tabs', _dineIn, (on) => _dineIn = on),
              earnsOn('takeout', 'To-go orders', _takeout, (on) => _takeout = on),
              earnsOn('delivery', 'Deliveries', _delivery, (on) => _delivery = on),
              earnsOn('catering', 'Catering orders', _catering, (on) => _catering = on),
              earnsOn(
                'alcohol',
                'Alcoholic drinks',
                _alcohol,
                (on) => _alcohol = on,
                subtitle: _alcohol
                    ? 'Drinks earn like food'
                    : 'Off: the drinks on a check earn nothing, the food on it does',
              ),
              if (_nothingEarns)
                Text(
                  'Pick at least one kind of order that earns, or set the points a dollar to 0.',
                  key: const ValueKey('points-nothing-earns'),
                  style: TextStyle(color: scheme.error),
                ),
              if (rules.welcomes) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('points-first-visit'),
                  controller: _first,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  decoration: InputDecoration(
                    labelText: 'Points for a first visit',
                    hintText: '0',
                    border: const OutlineInputBorder(),
                    errorText: _firstProblem,
                    helperText: first == null
                        ? null
                        : first == 0
                        ? 'Off: no bonus. Set 50 and a new number earns 50 points with its first paid check'
                        : !earns
                        ? 'Not given while the points a dollar are 0: a bonus goes with a check that can earn'
                        : 'A number that is new earns ${pointsWords(first)} with its first paid check, once'
                              '${spends ? ': worth ${pointsMoney(first, worth)}' : ''}',
                    helperMaxLines: 3, // whole on a small phone with large type
                  ),
                  onChanged: (_) => setState(() => _message = null),
                ),
              ],
              if (rules.returns) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('points-back'),
                  controller: _back,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  decoration: InputDecoration(
                    labelText: 'Points for coming back',
                    hintText: '0',
                    border: const OutlineInputBorder(),
                    errorText: _backProblem,
                    helperText: back == null
                        ? null
                        : back == 0
                        ? 'Off: no bonus. Set 50 and a guest who was away '
                              '${daysAwayWords(rules.earning.backDays)} earns 50 points the day they come back'
                        : !earns
                        ? 'Not given while the points a dollar are 0: a bonus goes with a check that can earn'
                        : 'A guest who was away ${away == null ? 'that long' : daysAwayWords(away)} earns '
                              '${pointsWords(back)} with the check they pay the day they come back'
                              '${spends ? ': worth ${pointsMoney(back, worth)}' : ''}',
                    helperMaxLines: 4, // whole on a small phone with large type
                  ),
                  onChanged: (_) => setState(() => _message = null),
                ),
                if (back != null && back > 0) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('points-back-days'),
                    controller: _backDays,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                    decoration: InputDecoration(
                      labelText: 'Days away',
                      border: const OutlineInputBorder(),
                      errorText: _backDaysProblem,
                      helperText: 'How many days on no check, typed or seated, before a visit is a coming back',
                      helperMaxLines: 3, // whole on a small phone with large type
                    ),
                    onChanged: (_) => setState(() => _message = null),
                  ),
                ],
              ],
              if (rules.slows) ...[
                const SizedBox(height: 12),
                Text(
                  'Slow days',
                  key: const ValueKey('points-slow'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  _slow.isEmpty && _dates.isEmpty
                      ? 'Every day earns alike. Add a slow time and a check opened then earns more points a '
                            'dollar, such as double on Mondays, so guests come when it is quiet.'
                            '${rules.dated ? ' Or add one date, such as a snow day.' : ''}'
                      : 'A check opened on these days, in these hours, earns more points a dollar.',
                  key: const ValueKey('points-slow-says'),
                  style: quiet,
                ),
                for (final (i, row) in _slow.indexed)
                  Container(
                    key: ValueKey('points-slow:$i'),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.fromLTRB(10, 2, 2, 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: row.problem == null ? scheme.outlineVariant : scheme.error),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.problem ?? _slowSays(row.slow, earns ? rate : null),
                                key: ValueKey('points-slow-words:$i'),
                                style: row.problem == null
                                    ? theme.textTheme.bodyMedium
                                    : theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                              ),
                            ),
                            IconButton(
                              key: ValueKey('points-slow-remove:$i'),
                              tooltip: 'Take this slow time off',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close),
                              onPressed: () => _removeDate(row),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (var day = 0; day < 7; day++)
                                FilterChip(
                                  key: ValueKey('points-slow-day:$i:$day'),
                                  label: Text(slowDayShort[day]),
                                  showCheckmark: false,
                                  visualDensity: VisualDensity.compact,
                                  selected: row.days.contains(day),
                                  onSelected: (on) => setState(() {
                                    _message = null;
                                    on ? row.days.add(day) : row.days.remove(day);
                                  }),
                                ),
                              // after the days, for a hub that keeps a name with a slow time: the button that
                              // opens the box for one
                              if (rules.slowNamed && !row.naming) _nameButton('slow', i, row),
                            ],
                          ),
                        ),
                        if (rules.slowNamed && row.naming) _nameBox('slow', i, row),
                        _ratesOf('slow', i, row),
                        _hoursOf('slow', i, row),
                      ],
                    ),
                  ),
                for (final (i, row) in _dates.indexed)
                  Container(
                    key: ValueKey('points-date:$i'),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.fromLTRB(10, 2, 2, 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: row.problem == null ? scheme.outlineVariant : scheme.error),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.problem ??
                                    _dateSays(
                                      row.slow,
                                      row.yearly ? row.everySaid : _dateSaid(row.date),
                                      earns ? rate : null,
                                    ),
                                key: ValueKey('points-date-words:$i'),
                                style: row.problem == null
                                    ? theme.textTheme.bodyMedium
                                    : theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
                              ),
                            ),
                            IconButton(
                              key: ValueKey('points-date-remove:$i'),
                              tooltip: 'Take this date off',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close),
                              onPressed: () => _removeDate(row),
                            ),
                          ],
                        ),
                        // its day, on a line of its own: the calendar opens behind it. Beside it, for a hub
                        // that knows of those, the tick that makes it come back every year, and for one that
                        // keeps a name with a date, the button that opens the box for one
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Wrap(
                            spacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                key: ValueKey('points-date-day:$i'),
                                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                onPressed: () => _changeDate(row),
                                icon: const Icon(Icons.event, size: 18),
                                label: Text(_dateSaid(row.date)),
                              ),
                              if (rules.yearly)
                                FilterChip(
                                  key: ValueKey('points-date-yearly:$i'),
                                  label: const Text('Every year'),
                                  visualDensity: VisualDensity.compact,
                                  // a tick of its own: on or off, where the buttons under it are a choice
                                  showCheckmark: true,
                                  selected: row.yearly,
                                  onSelected: _canTick(row)
                                      ? (on) => setState(() {
                                          _message = null;
                                          row.yearly = on;
                                        })
                                      : null,
                                ),
                              if (rules.named && !row.naming) _nameButton('date', i, row),
                            ],
                          ),
                        ),
                        if (rules.named && row.naming) _nameBox('date', i, row),
                        _ratesOf('date', i, row),
                        _hoursOf('date', i, row),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('points-slow-add'),
                      onPressed: _slow.length >= rules.slowMost
                          ? null
                          : () => setState(() {
                              _message = null;
                              _slow.add(_SlowRow());
                            }),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add a slow time'),
                    ),
                    // one day of the calendar, for a hub that knows of those: its day is picked first
                    if (rules.dated)
                      OutlinedButton.icon(
                        key: const ValueKey('points-date-add'),
                        onPressed: _single >= rules.datesMost ? null : _addDate,
                        icon: const Icon(Icons.event, size: 18),
                        label: const Text('Add a date'),
                      ),
                  ],
                ),
                if (_slow.isNotEmpty || _dates.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (_slow.length >= rules.slowMost) '${rules.slowMost} slow times at the most.',
                      if (rules.dated && _single >= rules.datesMost)
                        rules.yearly
                            ? '${rules.datesMost} dates of one year at the most.'
                            : '${rules.datesMost} dates at the most.',
                      if (rules.yearly && _yearly >= rules.yearlyMost)
                        '${rules.yearlyMost} dates that come back every year at the most.',
                      'The day is the day of service, and the hour is when the check was opened; an order for '
                          'a later day goes by the hour it is for. Where two slow times hold, the higher one '
                          'counts. Alcoholic drinks earn no more than on any other day. Catering orders, the '
                          '${rules.returns ? 'bonuses for a first visit and for coming back' : 'bonus for a first visit'} '
                          'and points given by hand stay as they are.',
                      if (_dates.isNotEmpty)
                        'A date counts like a slow time, on that day alone: one of today from the first check of '
                            'the day. It goes off this list by itself once it is past.',
                      if (_dates.isNotEmpty && rules.yearly)
                        _yearly > 0
                            ? 'One ticked Every year stays, and counts on that day of every year; it shows the day '
                                  'it next falls on.'
                            : 'Tick Every year on one and it stays, and counts on that day of every year.',
                    ].join(' '),
                    key: const ValueKey('points-slow-how'),
                    style: quiet,
                  ),
                ],
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('points-days'),
                controller: _days,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Points last (days)',
                  border: const OutlineInputBorder(),
                  errorText: _daysProblem,
                  helperText: 'From the day of the check. ${rules.daysMost} at most: the guest list reads a year',
                  helperMaxLines: 3, // whole on a small phone with large type
                ),
                onChanged: (_) => setState(() => _message = null),
              ),
              const SizedBox(height: 10),
              Text(
                [
                  if (rules.from != null)
                    'These rules have counted since ${local.formatShortDate(rules.from!)}'
                        '${rules.by.isEmpty ? '' : ' (${rules.by})'}.',
                  'What you change about earning counts from today: a check of an earlier day keeps what it '
                      'earned. How long points last is one figure for all of them.',
                  // who is new, once there is a bonus to give: the rules read no longer for who sets none
                  if (rules.welcomes && first != null && first > 0)
                    'A number is new when it was on no check of an earlier day, typed or seated: a guest who '
                        'was here before you set a bonus gets none. A check of alcoholic drinks alone carries no '
                        'bonus unless you said drinks earn.',
                  // and who was away, once there is a bonus for coming back
                  if (rules.returns && back != null && back > 0)
                    'A guest was away when their number was on no check for those days and on one before: a new '
                        'number is not back. The bonus goes with the first check they pay that day, each time '
                        'they stay away that long, and not with a check of alcoholic drinks alone unless you '
                        'said drinks earn.',
                  if (rules.ever) 'Setting the points a dollar to 0 stops earning; points earned before still count.',
                ].join(' '),
                key: const ValueKey('points-since'),
                style: quiet,
              ),
              for (final was in rules.earlier)
                Text(
                  '${local.formatShortDate(was.from)} to ${local.formatShortDate(was.until)}: '
                  '${[was.earning.earns ? rateWords(was.earning.perDollar) : 'off', ?was.earning.firstVisitWords, ?was.earning.backWords, ?was.earning.slowWords].join(', ')}',
                  key: ValueKey('points-earlier:${was.from.toIso8601String().substring(0, 10)}'),
                  style: quiet,
                ),
              if (rules.spends) ...[
                const SizedBox(height: 14),
                Text(
                  'Spending points',
                  key: const ValueKey('points-spending'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  "The points of the guest whose number is on a check take money off it, as a discount called "
                  'Points: it is on the bill, in the check\'s history and in every report, and no sale is hidden. '
                  'Nobody spends until you set what points are worth.',
                  key: const ValueKey('points-spend-says'),
                  style: quiet,
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('points-worth'),
                  controller: _worth,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
                  decoration: InputDecoration(
                    labelText: 'What 100 points take off',
                    prefixText: '\$ ',
                    hintText: '0',
                    border: const OutlineInputBorder(),
                    errorText: _worthProblem,
                    helperText: !spends
                        ? 'Off: points cannot be spent. Set 5 and 100 points take \$5.00 off'
                        : earns
                        ? 'A guest who spends \$100.00 earns ${pointsWords(pointsEarned(100, rate))}, '
                              'worth ${pointsMoney(pointsEarned(100, rate), worth)}: '
                              '${backPercent(rate, worth)}% back'
                        : worthWords(worth),
                    helperMaxLines: 3,
                  ),
                  onChanged: (_) => setState(() => _message = null),
                ),
                earnsOn(
                  'spend-alcohol',
                  'Points pay for alcoholic drinks',
                  _spendAlcohol,
                  (on) => _spendAlcohol = on,
                  subtitle: _spendAlcohol
                      ? 'Points take money off drinks like food'
                      : 'Off: points take nothing off the drinks on a check',
                ),
                earnsOn(
                  'spend-pin',
                  "A manager's PIN to spend points",
                  _spendPin,
                  (on) => _spendPin = on,
                  subtitle: _spendPin
                      ? 'Whoever may approve a discount puts in their PIN each time'
                      : "Off: anybody with the check open can spend a guest's points",
                ),
                Text(
                  [
                    'What points are worth counts for the points spent from now: a check that already spends '
                        'points keeps what they took off.',
                    if (rules.spendSince != null)
                      'Last set ${local.formatShortDate(rules.spendSince!)}'
                          '${rules.spendBy.isEmpty ? '' : ' (${rules.spendBy})'}.',
                  ].join(' '),
                  key: const ValueKey('points-spend-since'),
                  style: quiet,
                ),
              ],
              if (rules.trades) ...[
                const SizedBox(height: 14),
                Text(
                  'A free dish for points',
                  key: const ValueKey('points-rewards'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  'A guest trades points for one of a dish you list here, such as 150 points for spring rolls. '
                  'It goes on the check as a discount called Points on that dish: on the bill, in the check\'s '
                  'history and in every report, and no sale is hidden. Nobody trades until you list a dish.',
                  key: const ValueKey('points-rewards-says'),
                  style: quiet,
                ),
                if (_rewards.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'No dish is listed: nobody trades points for one.',
                      key: const ValueKey('points-rewards-none'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                for (final row in _rewards)
                  Padding(
                    key: ValueKey('points-reward:${row.reward.id}'),
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(row.reward.words, style: theme.textTheme.bodyMedium),
                              if (row.reward.gone)
                                Text('Not on the menu any more: nobody can trade for it', style: quiet)
                              else if (row.reward.barred && !_spendAlcohol)
                                Text('An alcoholic drink: not while points pay for none', style: quiet),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 92,
                          child: TextField(
                            key: ValueKey('points-reward-cost:${row.reward.id}'),
                            controller: row.cost,
                            // a dish just picked is waiting for its cost
                            autofocus: row.cost.text.isEmpty,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                            textAlign: TextAlign.end,
                            decoration: InputDecoration(
                              labelText: 'Points',
                              isDense: true,
                              border: const OutlineInputBorder(),
                              enabledBorder: _cost(row) == null
                                  ? OutlineInputBorder(borderSide: BorderSide(color: scheme.error))
                                  : null,
                            ),
                            onChanged: (_) => setState(() => _message = null),
                          ),
                        ),
                        IconButton(
                          key: ValueKey('points-reward-remove:${row.reward.id}'),
                          tooltip: 'Take ${row.reward.words} off the list',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close),
                          onPressed: () => _removeReward(row),
                        ),
                      ],
                    ),
                  ),
                if (_rewardsBad)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Say what each dish costs: a whole number of points, from 1 to '
                      '${manyWords(rules.rewardPointsMost)}.',
                      key: const ValueKey('points-reward-bad'),
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                if (_rewardMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _rewardMessage!,
                      key: const ValueKey('points-reward-problem'),
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const ValueKey('points-reward-add'),
                    onPressed: _rewards.length >= rules.rewardsMost ? null : _addReward,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add a dish'),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (_rewards.length >= rules.rewardsMost) 'A list has ${rules.rewardsMost} dishes at the most.',
                    'One trade is one of the dish, with the choices it was rung with. The two switches above '
                        'count here too: no alcoholic drink unless points pay for those, and a manager\'s PIN '
                        'where spending asks for one. What a dish costs counts for the trades made from now.',
                  ].join(' '),
                  key: const ValueKey('points-rewards-how'),
                  style: quiet,
                ),
              ],
              if (rules.bills) ...[
                const SizedBox(height: 14),
                Text(
                  'On the bill',
                  key: const ValueKey('points-bill'),
                  style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                ),
                earnsOn(
                  'on-bill',
                  'Points on the bill',
                  _onBill,
                  (on) => _onBill = on,
                  subtitle: _onBill
                      ? 'The bill says how many points the guest who pays has, what they are worth and what '
                            'the check earns. A count, and no phone number'
                      : "Off: the bill says nothing of a guest's points",
                ),
                if (rules.namesDishes)
                  earnsOn(
                    'rewards-on-bill',
                    'Free dishes on the bill',
                    _rewardsOnBill,
                    (on) => _rewardsOnBill = on,
                    subtitle: !_rewardsOnBill
                        ? 'Off: the bill names no dish to be had for points'
                        : _rewards.isEmpty
                        ? 'No dish is listed above: the bill names none until one is'
                        : "The bill names the dishes of your list the guest's points already get, three at "
                              'most, or how many more points the nearest one takes. Never an alcoholic drink',
                  ),
                if (rules.asks)
                  earnsOn(
                    'ask-number',
                    'Ask for a number on the bill',
                    _askNumber,
                    (on) => _askNumber = on,
                    subtitle: _askNumber
                        ? 'The bill of a check with no guest on it says what the check would earn and asks for a '
                              'phone number. Nothing is earned until a number is on the check'
                        : 'Off: a bill with no guest on it says nothing of points',
                  ),
                if (rules.namesSlow)
                  earnsOn(
                    'slow-on-bill',
                    'Slow days on the bill',
                    _slowOnBill,
                    (on) => _slowOnBill = on,
                    subtitle: slowOnBillWords(
                      on: _slowOnBill,
                      // the slow times as they stand above, the ones that can be saved
                      slow: [
                        for (final row in _slow)
                          if (row.problem == null) row.slow,
                      ],
                      // and the dates after today, the soonest first: today's own is named on no bill. One
                      // that comes back every year is named as the day it next falls on after today, once
                      // that day is near
                      dates: [
                        for (final row in _dates)
                          if (row.problem == null && !row.yearly && row.date.isAfter(_today)) row.slow,
                        for (final row in _dates)
                          if (row.problem == null && row.yearly && _nearOnBill(row)) row.every.dated(_tomorrow),
                      ]..sort(SlowDate.soonest),
                      dated: rules.dated,
                      yearlyFar: _dates.where((row) => row.problem == null && row.yearly && !_nearOnBill(row)).length,
                      yearlyBillDays: rules.yearlyBillDays,
                      earnsSaid: _onBill || (rules.asks && _askNumber),
                    ),
                  ),
              ],
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('points-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              if (_message == null &&
                  (_typedRate == null ||
                      _typedDays == null ||
                      _typedWorth == null ||
                      _typedFirst == null ||
                      _nothingEarns ||
                      _rewardsBad ||
                      _slowBad ||
                      _backBad))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'Check the highlighted field above before saving.',
                    key: const ValueKey('points-invalid-summary'),
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('points-save'),
          onPressed:
              _busy ||
                  _typedRate == null ||
                  _typedDays == null ||
                  _typedWorth == null ||
                  _typedFirst == null ||
                  _nothingEarns ||
                  _rewardsBad ||
                  _slowBad ||
                  _backBad
              ? null
              : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// What a rate is called on its button: "Double", "Triple", "1.5 times".
String _timesLabel(String times) => switch (rateOf(times)) {
  2 => 'Double',
  3 => 'Triple',
  _ => '$times times',
};

/// One date in a line ([day], as its row says the day), with what a check of $20.00 earns on it at the rate
/// typed ([rate]; null where nobody earns): "Thu, Dec 24: a $20.00 check earns 40 points"; its name first
/// where it carries one, "Our birthday · Every Nov 20: a $20.00 check earns 40 points".
String _dateSays(SlowDate one, String day, String? rate) {
  final said =
      '${one.name.isEmpty ? '' : '${one.name} · '}'
      '$day${one.allDay ? '' : ', ${clockWords(one.from!)} to ${clockWords(one.until!)}'}';
  return rate == null
      ? '$said: ${timesWords(one.times)} points, once a dollar earns points'
      : '$said: a \$20.00 check earns ${pointsWords(pointsEarned(20, rate, one.times))}';
}

/// One slow time in a line, with what a check of $20.00 earns in it at the rate typed ([rate]; null where
/// nobody earns): "Mondays: a $20.00 check earns 40 points"; its name first where it carries one, "Early
/// bird · Mondays to Thursdays, 4 PM to 6 PM: a $20.00 check earns 40 points".
String _slowSays(SlowTime slow, String? rate) {
  final when = slow.when;
  final said = '${slow.name.isEmpty ? '' : '${slow.name} · '}${when[0].toUpperCase()}${when.substring(1)}';
  return rate == null
      ? '$said: ${timesWords(slow.times)} points, once a dollar earns points'
      : '$said: a \$20.00 check earns ${pointsWords(pointsEarned(20, rate, slow.times))}';
}
