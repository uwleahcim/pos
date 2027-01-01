part of '../order_screen.dart';

/// What the guests cannot have: the allergens of the location, the note of an allergy for the table or a
/// seat, and the word said aloud when a dish contains one.
mixin _OrderAllergies on _OrderCore, _OrderSending {
  List<Allergen>? _allergens; // what the menu names; null until read, and on a hub older than allergies
  Map<String, String> get _allergenNames => allergenNames(_allergens ?? const []);
  bool _allergensAsked = false;
  final _warned = <String>{}; // the dishes whose allergy mark this screen has already said

  /// The allergens of the menu, once: with none there is no Allergy button. Nothing answers and nothing was saved:
  /// false, and they are asked for again with the check.
  Future<bool> _readAllergens() async {
    if (_allergensAsked) return true;
    _allergensAsked = true;
    try {
      final allergens = await widget.api.allergens();
      if (mounted && allergens != null && !identical(allergens, _allergens)) setState(() => _allergens = allergens);
      return _fromHub('allergens');
    } on ApiException catch (err) {
      _allergensAsked = false;
      return !err.away;
    }
  }

  /// A dish the hub marks as containing what its seat cannot have is said aloud once, when the mark first
  /// shows: on a phone the check is behind the menu, and the mark on it would go unseen. What a check
  /// already carried when it was opened is not said again ([quiet]): the strip and the marks show it.
  void _sayAllergic(Order order, {required bool quiet}) {
    final marked = {
      for (final line in order.activeLines)
        if (line.allergy.isNotEmpty) line.lineId: line,
    };
    _warned.retainAll(marked.keys); // taken off and told again, it is said again
    final fresh = [
      for (final line in marked.values)
        if (_warned.add(line.lineId)) line,
    ];
    if (quiet || fresh.isEmpty) return;
    final scheme = Theme.of(context).colorScheme;
    final words = fresh.length == 1
        ? 'ALLERGY: ${fresh.single.item} ${containsWords(fresh.single.allergy, _allergenNames)}.'
        : 'ALLERGY: ${fresh.length} dishes on this check contain what the guest cannot have. They are marked.';
    ScaffoldMessenger.of(context).say(
      SnackBar(
        key: const ValueKey('allergy-warning'),
        backgroundColor: scheme.error,
        duration: const Duration(seconds: 8),
        content: Text(
          words,
          style: TextStyle(color: scheme.onError, fontWeight: FontWeight.w700),
        ),
      ),
      // Read to its end: what is said meanwhile waits for it (say.dart).
      warning: true,
    );
  }

  /// The Allergy chip, or the strip that lists what was told: note what a guest cannot have, for the table
  /// or for a seat, change it or take it off. Each seat changed is its own operation, so two screens noting
  /// two seats both count. With dishes already at the kitchen, the hub prints the stations a notice.
  Future<void> _noteAllergy(Order order) async {
    final changed = await showDialog<List<Allergy>>(
      context: context,
      builder: (_) => AllergyDialog(
        allergens: _allergens ?? const [],
        told: order.allergies,
        seated: order.hasTable,
        // with no seats here it is the table's; a seat that has one noted all the same can still be changed
        seats: _bySeat ? _seats(order) : order.allergies.fold(0, (top, told) => math.max(top, told.seat ?? 0)),
        seat: _seat,
        bySeat: _bySeat,
      ),
    );
    if (changed == null || changed.isEmpty) return;
    await _appendAll([for (final told in changed) allergyOp(told, by: _staffName, byId: _staffId)]);
    if (mounted && order.activeLines.any((l) => l.fired)) {
      _say('The kitchen gets a ticket about it for the dishes it already has.');
    }
  }
}
