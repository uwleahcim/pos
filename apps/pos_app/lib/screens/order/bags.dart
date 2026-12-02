part of '../order_screen.dart';

/// The bags a to-go order leaves in (docs/bags.md): how many, which one the next dish goes in, one more or
/// one fewer, and what a bag is called.
mixin _OrderBags on _OrderCore, _OrderSending {
  int? _bag; // the bag the next dish of a to-go order goes in (docs/bags.md); null: the first, once it has bags
  int _bagsOpened = 0; // the bags opened on this screen: one with nothing in it yet is known here alone

  /// How many bags a to-go order has on this screen (docs/bags.md): the ones that hold a dish or were given
  /// a name, and the ones opened here that hold nothing yet. None for an order in no bags, and for a table.
  int _bags(Order? order) => order == null || !takesBags(order) ? 0 : math.max(bagsOn(order), _bagsOpened);

  /// The bag the next dish goes in: the one picked, the first until one is; null for an order in no bags.
  int? _bagNow(Order order) {
    final bags = _bags(order);
    return bags == 0 ? null : (_bag ?? 1).clamp(1, bags);
  }

  /// "Bags" on a to-go order's bar: the order leaves in more than one. It gets two bags to start; what was
  /// rung in so far is in the first, and the next dish goes in the second (the first, with nothing rung in).
  /// It stays one order: one number, one total, one payment.
  Future<void> _startBags(Order order) async {
    final loose = [
      for (final line in order.activeLines)
        if (bagOf(line) == null) line,
    ];
    setState(() {
      _bagsOpened = 2;
      _bag = loose.isEmpty ? 1 : 2;
    });
    if (loose.isEmpty) return;
    await _appendAll([
      for (final line in loose) ('set_line', {'line_id': line.lineId, 'seat': 1}),
    ]);
  }

  /// A bag's chip tapped: the next dish goes in it. Tapped again, it asks what the bag is called.
  void _pickBag(Order order, int bag) {
    if (_bagNow(order) == bag) {
      unawaited(_nameBag(order, bag));
    } else {
      setState(() => _bag = bag);
    }
  }

  /// + on the bags: one more, and the next dish goes in it.
  void _addBag(Order order) {
    final bags = _bags(order);
    if (bags >= bagsMost) {
      _say('An order leaves in $bagsMost bags at most.');
      return;
    }
    setState(() {
      _bagsOpened = bags + 1;
      _bag = bags + 1;
    });
  }

  /// − on the bags: the last bag goes, once nothing is in it, and its name with it. With two bags or fewer
  /// the order is in no bags again: its dishes stay on it, in none.
  Future<void> _removeBag(Order order) async {
    final bags = _bags(order);
    if (bags == 0) return;
    final names = bagNamesOf(order.fields);
    final left = bags == 1 ? 0 : dishesIn(order, bags);
    if (left > 0) {
      _say(
        '${bagLabel(bags, names)} still has ${left == 1 ? 'a dish' : '$left dishes'}. '
        'Move ${left == 1 ? 'it' : 'them'} to another bag first.',
      );
      return;
    }
    final none = bags <= 2; // one bag is no bags
    final kept = {
      for (final entry in names.entries)
        if (!none && entry.key < bags) entry.key: entry.value,
    };
    setState(() {
      _bagsOpened = none ? 0 : bags - 1;
      _bag = none ? null : math.min(_bag ?? 1, bags - 1);
    });
    final ops = <(String, Map<String, dynamic>)>[
      if (none)
        for (final line in order.activeLines)
          if (line.seat != null) ('set_line', {'line_id': line.lineId, 'seat': null}),
      if (kept.length != names.length) ('set_field', {bagNamesField: bagNamesToField(kept)}),
    ];
    if (ops.isNotEmpty) await _appendAll(ops);
  }

  /// What a bag is called ("Mom", "Office"): asked for when the pencil on its heading on the check is
  /// tapped, or its chip a second time. Optional: a bag without a name is its number. The tickets and the labels say it.
  Future<void> _nameBag(Order order, int bag) async {
    if (!order.isOpen) return;
    final said = await showDialog<String>(
      context: context,
      builder: (_) => _BagNameDialog(bag: bag, name: bagNamesOf(order.fields)[bag] ?? ''),
    );
    if (said == null || !mounted) return;
    final names = {...bagNamesOf((_order ?? order).fields)}; // as it stands now: another bag may have been named
    final name = said.trim().split(RegExp(r'\s+')).join(' ');
    if (name == (names[bag] ?? '')) return;
    if (name.isEmpty) {
      names.remove(bag);
    } else {
      names[bag] = name;
    }
    await _append('set_field', {bagNamesField: bagNamesToField(names)});
  }
}
