/// A round of drinks had again (docs/round-again.md): which dishes are drinks, which of a check's went to the bar
/// together, and the lines that ring them in once more. Nothing here is drawn: the sheet that lists them is
/// `screens/round_sheet.dart`.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'api.dart';
import 'menu.dart';

/// The class an alcoholic drink is taxed as, in the menu's words.
const alcohol = 'alcohol';

Iterable<MenuEntry> _entriesOf(Iterable<Menu> menus) =>
    menus.expand((menu) => menu.sections).expand((section) => section.allEntries);

/// The drinks of [menus], by item code: every dish taxed as alcohol, and everything on a menu that is mostly such
/// dishes. A Coke is food to the tax and stands on the Drinks menu beside the beer: whoever has their round again
/// has the Coke again.
Set<String> drinksOf(Iterable<Menu> menus) {
  final drinks = <String>{};
  for (final menu in menus) {
    final all = _entriesOf([menu]).toList();
    final strong = all.where((entry) => entry.taxClass == alcohol).toList();
    final bar = strong.length * 2 > all.length;
    drinks.addAll((bar ? all : strong).map((entry) => entry.item));
  }
  return drinks;
}

/// The sizes and the choices of [menus] that are sold out, each by the id it is rung in with.
Set<String> soldOutOf(Menus menus) => {
  for (final MapEntry(key: id, value: onSale) in menus.onSale.entries)
    if (!onSale) id,
};

/// What there has to be of for [drink] to be had again, by the same ids: its size, and every choice on it that is
/// not left off ("no lime").
Iterable<String> needsOf(LineRequest drink) => [drink.variantId, ..._pickedOn(drink)];

Iterable<String> _pickedOn(Choices choices) => [
  for (final id in choices.selections.values.expand((picked) => picked))
    if (choices.prefixes[id] != 'no') ...[id, if (choices.nested[id] case final inside?) ..._pickedOn(inside)],
];

/// The course [menus] serve the dish [item] in, where one of them says it (docs/own-course.md).
String? courseOf(Iterable<Menu> menus, String? item) =>
    _entriesOf(menus).where((entry) => entry.item == item && entry.course != null).firstOrNull?.course;

/// A drink of a round: the lines of the check it went on, which is one line for most, and several where the same
/// drink was rung in more than once for the same seat. They stand once, counted together.
class RoundDrink {
  const RoundDrink(this.lines);

  final List<Line> lines;

  /// The first of its lines: what the drink is, who it is for and what was asked for it.
  Line get line => lines.first;

  /// What it goes by while the rounds are listed.
  String get id => line.lineId;

  int get qty => lines.fold(0, (n, line) => n + line.qty);

  /// [qty] of it had again, as it was rung in: each line with as many as it held, and what is over on the last. A
  /// tab on which four beers were rung one by one is split beer by beer, and so is the round had again.
  List<(Line, int)> again(int qty) {
    final parts = <(Line, int)>[];
    var left = qty;
    for (final line in lines) {
      final n = identical(line, lines.last) ? left : math.min(left, line.qty);
      if (n > 0) parts.add((line, n));
      left -= n;
    }
    return parts;
  }
}

/// The drinks that went to the bar together, by seat and then as they stand on the check.
class Round {
  const Round({required this.drinks, this.sentMs});

  final List<RoundDrink> drinks;

  /// When the first of them went; null from a hub that does not say.
  final int? sentMs;
}

/// How long after the first drinks of a round the last of them may go: somebody at the table made up their mind late.
const roundSpan = Duration(minutes: 5);

/// A tap that sends two courses stamps them a moment apart. That is one send.
const _oneTap = Duration(seconds: 10);

/// The rounds among [lines], the last one sent first: the drinks ([isDrink]) the bar has and that stand on the
/// check. Drinks that went with one tap are of one round, and so are the ones that went up to [roundSpan] before
/// the last of it. The same drink for the same seat twice is no longer one round but that round had again, however
/// soon: four shots and four more would be had again as eight.
List<Round> roundsOf(Iterable<Line> lines, {required bool Function(Line line) isDrink}) {
  final had = [
    for (final line in lines)
      if (line.isActive && line.fired && line.request != null && isDrink(line)) line,
  ]..sort((a, b) => _sent(b).compareTo(_sent(a)));

  final sends = <List<Line>>[];
  for (final line in had) {
    final last = sends.lastOrNull;
    if (last != null && _sent(last.last) - _sent(line) <= _oneTap.inMilliseconds) {
      last.add(line);
    } else {
      sends.add([line]);
    }
  }

  final rounds = <List<Line>>[];
  for (final send in sends) {
    final round = rounds.lastOrNull;
    if (round != null &&
        _sent(round.first) - _sent(send.first) <= roundSpan.inMilliseconds &&
        !_drinksIn(send).any(_drinksIn(round).contains)) {
      round.addAll(send);
    } else {
      rounds.add([...send]);
    }
  }
  return [for (final round in rounds) Round(drinks: _counted(round), sentMs: round.last.sentMs)];
}

/// What the lines of a hub that does not say when they went are sorted by: behind every other.
int _sent(Line line) => line.sentMs ?? 0;

Set<String> _drinksIn(List<Line> lines) => {for (final line in lines) _drinkOf(line)};

/// What makes two lines the same drink: the name, the size, the choices (in whatever order they were tapped), the
/// note and the seat. Not the menu it was found on, the course it was rung in under or the check of a split table it
/// is paid on: each line keeps its own when it is had again ([RoundDrink.again]).
String _drinkOf(Line line) {
  final request = line.request!;
  return jsonEncode([
    line.item,
    line.seat,
    line.note,
    request.variantId,
    request.price,
    request.name,
    request.notes,
    [for (final choice in request.selectionsJson()) jsonEncode(choice)]..sort(),
  ]);
}

List<RoundDrink> _counted(List<Line> lines) {
  final inOrder = [...lines]
    ..sort((a, b) {
      final bySeat = (a.seat ?? 0).compareTo(b.seat ?? 0);
      return bySeat != 0 ? bySeat : a.rank.compareTo(b.rank);
    });
  final drinks = <String, List<Line>>{};
  for (final line in inOrder) {
    drinks.putIfAbsent(_drinkOf(line), () => []).add(line);
  }
  return [for (final lines in drinks.values) RoundDrink(lines)];
}

/// A round in as few words as say it, whoever had what: "2 × Tsingtao, Mai Tai".
String roundWords(Round round, String Function(Line line) nameOf) {
  final counted = <String, int>{};
  for (final drink in round.drinks) {
    counted.update(nameOf(drink.line), (n) => n + drink.qty, ifAbsent: () => drink.qty);
  }
  return [for (final MapEntry(key: name, value: n) in counted.entries) n == 1 ? name : '$n × $name'].join(', ');
}
