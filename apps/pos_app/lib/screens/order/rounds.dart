part of '../order_screen.dart';

/// The same round again (docs/round-again.md): the drinks of the check as they went to the bar, and the ones picked
/// of them rung in once more, to wait with what is on the check or to go at once.
mixin _OrderRounds on _OrderCore, _OrderSending, _OrderKitchen, _OrderLines {
  /// The menus as this screen read them itself: what there is to go by where no hub has given them since the app
  /// started, which is a device that was started again during an outage.
  List<Menu>? _menusRead;

  /// The menus as they were read last: which dishes are drinks, and which are sold out.
  List<Menu> get _menusNow => widget.api.menusHeld()?.$2 ?? _menusRead ?? const [];

  /// Reads the menus again, behind whatever is being done: as the Fire menu opens, since a phone on its Check tab
  /// has no menu up that would, and a beer may have run out (or come in) meanwhile. Nothing waits for it.
  Future<void> _readMenus() async {
    try {
      _menusRead = (await widget.api.menus()).$2;
    } on ApiException {
      // never read on this device, and nothing answers: a drink is still known by the class it is taxed as
    }
  }

  /// The rounds of drinks [order] has had, the last one first.
  List<Round> _roundsOn(Order order) {
    final drinks = drinksOf(_menusNow);
    return roundsOf(
      order.activeLines,
      isDrink: (line) {
        final known = _localFor(line);
        return known.taxClass == alcohol || drinks.contains(known.itemId);
      },
    );
  }

  String _drinkName(Line line) => (DishLanguage.chineseOf(context) ? _localFor(line).zhName : null) ?? line.item;

  /// The last round in words, for the menu of the Fire button; null while no drink went out to this check.
  String? _lastRound() {
    final order = _order;
    final last = order == null ? null : _roundsOn(order).firstOrNull;
    return last == null ? null : roundWords(last, _drinkName);
  }

  /// The course a drink had again goes to: the one it went in. One that has none (it was rung in on a bar tab, and the
  /// tab has sat down since) goes where the menu serves it, and never to the course picked for the next dish.
  String? _courseAgain(Line line) =>
      _coursing.goesTo(own: line.course ?? courseOf(_menusNow, line.itemId ?? _local[line.lineId]?.itemId));

  /// The courses the drinks [picked] go in when they are had again, as a fire names them.
  Set<String> _coursesAgain(List<(RoundDrink, int)> picked) => {
    for (final (drink, qty) in picked)
      for (final (line, _) in drink.again(qty)) _courseAgain(line) ?? '*',
  };

  /// The dishes that wait on [order] and are of the course a fire names: what it sends, but for the ones on hold.
  Iterable<Line> _waitingIn(Order order, String course) =>
      order.activeLines.where((line) => !line.fired && (course == '*' || line.course == course));

  /// How many of the dishes that wait on the check a fire of the drinks [picked] sends along.
  int _goingAlong(List<(RoundDrink, int)> picked) {
    final order = _order;
    if (order == null) return 0;
    return [
      for (final course in _coursesAgain(picked))
        for (final line in _waitingIn(order, course))
          if (!line.onHold) line.qty,
    ].fold(0, (n, qty) => n + qty);
  }

  /// The fires that send drinks in [courses]: one for each, and one tap. The first ends every hold on the check
  /// (docs/hold.md), so what is on hold in the course of the next is put on hold again before it. It stays back from
  /// all of them, as it does from any one fire and as the button said.
  List<Op> _firesOf(Order order, Set<String> courses) => [
    for (final (n, course) in courses.indexed) ...[
      if (n > 0)
        for (final line in _waitingIn(order, course))
          if (line.onHold) _holdOp(line, true),
      fireOp(course),
    ],
  ];

  /// A line of a round rung in once more, [qty] of it: the same drink with the same choices and note, for the same
  /// seat, and on the same check of a split table. It is a new dish like any other: the hub prices it as the menu has
  /// it now, and no comp, discount or hold of the first one comes along.
  Op _againOp(Line line, int qty) {
    final id = widget.outbox.newId();
    _local[id] = _localFor(line);
    _lastAdded = id;
    _landing = Arrival();
    return addLineOp(
      lineId: id,
      item: line.item,
      qty: qty,
      seat: line.seat,
      course: _courseAgain(line),
      by: _staffName,
      byId: _staffId,
      note: line.note,
      request: line.request!.toJson(),
      checks: line.checks,
    );
  }

  /// "Same round again" on the Fire button's menu: asks which of the drinks, and how many of each, and puts them on
  /// the check in one change, with the fire that sends them where that was asked.
  Future<void> _sameRound() async {
    final asked = _order;
    if (asked == null) return;
    final again = await showModalBottomSheet<RoundAgain>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // as tall as its rounds, with its buttons in sight
      useSafeArea: true,
      builder: (_) => RoundSheet(
        rounds: _roundsOn(asked),
        soldOut: soldOutOf(_menusNow),
        nameOf: _drinkName,
        wordsOf: (line) => [
          if (line.seat case final seat?) 'seat $seat' else if (_bySeat) 'table',
          for (final choice in _localFor(line).modifiers) choice.label,
          if (line.note.isNotEmpty) line.note,
        ],
        alongside: _goingAlong,
        nowMs: (widget.now ?? widget.api.nowMs)(),
      ),
    );
    final order = _order; // as it stands now: another screen may have closed it meanwhile
    if (again == null || !mounted || order == null || !order.isOpen) return;
    if (again.fire) _sentHere = true;
    await _appendAll([
      for (final (drink, qty) in again.drinks)
        for (final (line, n) in drink.again(qty)) _againOp(line, n),
      if (again.fire) ..._firesOf(order, _coursesAgain(again.drinks)),
    ]);
    if (!mounted) return;
    final count = again.drinks.fold(0, (n, one) => n + one.$2);
    _say('Same round again: ${dishes(count)} ${again.fire ? 'fired' : 'added'}.');
  }
}
