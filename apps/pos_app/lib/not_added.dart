/// What a hub refused by one of its rules, in words: for the status card, which lists it by check until
/// somebody dismisses it, and for the one line said as it happens (docs/outbox.md, "What a hub did not
/// add"). And, said the same way, the two things that keep a step on this device: a check a hub fails on
/// ("A check the hub fails on") and what could not be read back from the disk ("What could not be read
/// back").
///
/// An entry is a step as it was rung in ([Outbox.notAdded]) with `refused` beside it (when, and the hub's
/// reason) and `check`: what this device knew of the check then (its table, its number, whose it is). All
/// of it comes off a file, so nothing here trusts a shape: what cannot be read is said in fewer words.
library;

import 'dart:convert';

/// What was not added to one check: a row of the status card.
class NotAddedTo {
  const NotAddedTo({required this.orderId, required this.where, required this.ids, required this.lines});

  final String orderId;

  /// The check as [whereWords] names it; empty where this device knew nothing of it.
  final String where;

  /// The steps of the row, by id: what a Dismiss takes off the list.
  final List<Object?> ids;

  /// What was not added and why, a line for each reason the hub gave: "Hot tea, 2 × Egg roll. This check
  /// was voided: nothing more goes on it."
  final List<String> lines;

  String get title => where.isEmpty ? 'Not added' : 'Not added to $where';
}

/// How many steps a line names before it says "and 4 more".
const _named = 6;

Map<String, dynamic> _map(Object? value) => value is Map ? value.cast<String, dynamic>() : const {};

String _text(Object? value) => value is String ? value.trim() : '';

/// The check an entry was rung in on, as a sentence can name it after "to": "Table A1", "#12 Linda",
/// "Linda's order", "a to-go order", "Kim's tab", "a tab". Empty where [check] says nothing.
String whereWords(Object? check) {
  final fields = _map(check);
  if (fields.isEmpty) return '';
  final table = fields['table']?.toString().trim() ?? '';
  if (table.isNotEmpty) return 'Table $table';
  final name = _text(fields['customer_name']);
  if (fields['tab'] == true && (fields['order_type'] ?? 'dine_in') == 'dine_in') {
    return name.isEmpty ? 'a tab' : '$name\'s tab';
  }
  final number = fields['order_no'];
  if (number is int) return name.isEmpty ? '#$number' : '#$number $name';
  return name.isEmpty ? 'a to-go order' : '$name\'s order';
}

/// One step in words, as part of a sentence: a dish by its name, the rest by what it was.
String stepWords(Map<String, dynamic> op) {
  final data = _map(op['data']);
  switch (op['kind']) {
    case 'add_line':
      final dish = _text(data['item']);
      final qty = data['qty'];
      if (dish.isEmpty) return 'a dish';
      return qty is int && qty > 1 ? '$qty × $dish' : dish;
    case 'pay':
      final amount = _text(data['amount']);
      if (amount.isEmpty) return 'a payment';
      return data['method'] == 'cash' ? 'a payment of $amount in cash' : 'a payment of $amount';
  }
  return switch (op['kind']) {
    'set_line' => 'a change to a dish',
    'void_line' => 'a dish taken off',
    'move_line' => 'a dish moved',
    'fire' => 'the send to the kitchen',
    'discount' => 'a discount',
    'remove_discount' => 'a discount taken off',
    'charge' => 'a charge',
    'remove_charge' => 'a charge taken off',
    'close' => 'closing the check',
    'reopen' => 'opening the check again',
    'void_order' => 'voiding the check',
    'create' => 'opening the check',
    'set_field' => 'a change to the check',
    'done' => 'a dish marked done',
    'allergy' => 'an allergy note',
    _ => 'a change',
  };
}

String _reason(Map<String, dynamic> entry) => _text(_map(entry['refused'])['reason']);

/// Why a hub did not write down the payment [paymentId], in its words, from what was not added ([entries]),
/// and the step's id there, for whoever read it to dismiss; null while the hub said nothing of the kind.
({Object? step, String why})? paymentNotAdded(List<Map<String, dynamic>> entries, Object? paymentId) {
  for (final entry in entries) {
    if (entry['kind'] == 'pay' && _map(entry['data'])['payment_id'] == paymentId) {
      return (step: entry['op_id'], why: _reason(entry));
    }
  }
  return null;
}

/// The steps of one reason as one list: the same dish rung twice is counted ("3 × Egg roll"), the same
/// kind of step too ("a change to a dish (2)"), and past [_named] of them the rest are a number.
String _steps(List<Map<String, dynamic>> entries) {
  final dishes = <String, int>{};
  final others = <String, int>{};
  final order = <(bool, String)>[];
  for (final entry in entries) {
    final data = _map(entry['data']);
    final dish = entry['kind'] == 'add_line' ? _text(data['item']) : '';
    if (dish.isNotEmpty) {
      final qty = data['qty'];
      if (!dishes.containsKey(dish)) order.add((true, dish));
      dishes[dish] = (dishes[dish] ?? 0) + (qty is int && qty > 1 ? qty : 1);
    } else {
      final words = stepWords(entry);
      if (!others.containsKey(words)) order.add((false, words));
      others[words] = (others[words] ?? 0) + 1;
    }
  }
  final said = [
    for (final (isDish, words) in order)
      if (isDish)
        dishes[words] == 1 ? words : '${dishes[words]} × $words'
      else
        others[words] == 1 ? words : '$words (${others[words]})',
  ];
  final shown = said.take(_named).join(', ');
  final rest = said.length - _named;
  return _capital(rest > 0 ? '$shown and $rest more' : shown);
}

/// [entries] as the rows of the status card: one a check, in the order each was first refused, and in each
/// a line for every reason the hub gave, in the order it first gave it.
List<NotAddedTo> notAddedByCheck(List<Map<String, dynamic>> entries) {
  final byCheck = <String, List<Map<String, dynamic>>>{};
  for (final entry in entries) {
    byCheck.putIfAbsent(entry['order_id']?.toString() ?? '', () => []).add(entry);
  }
  return [
    for (final MapEntry(key: orderId, value: steps) in byCheck.entries)
      NotAddedTo(
        orderId: orderId,
        where: whereWords(steps.first['check']),
        ids: [for (final step in steps) step['op_id']],
        lines: [
          for (final reason in {for (final step in steps) _reason(step)})
            _line(steps.where((step) => _reason(step) == reason).toList(), reason),
        ],
      ),
  ];
}

/// What was refused for one [reason]: the steps as a sentence, and the hub's words after it.
String _line(List<Map<String, dynamic>> steps, String reason) =>
    reason.isEmpty ? '${_steps(steps)}.' : '${_steps(steps)}. $reason';

/// The title of the status card's row for a check whose steps are held back ([Outbox.held]): "Not sent
/// yet: Table A1", after the row of what was not added.
String notSentTitle(Object? check) {
  final where = whereWords(check);
  return where.isEmpty ? 'Not sent yet' : 'Not sent yet: $where';
}

/// What the row says under it: the steps that wait, and why. [behind] is the check they wait for where
/// the hub did not fail on this one itself (what this device knows of it; empty where it knows nothing).
String notSentWords(List<Map<String, dynamic>> steps, {bool waits = false, Object? behind}) {
  final they = steps.length == 1 ? 'it' : 'them';
  if (!waits) return '${_steps(steps)}. The hub could not take $they. It is asked again every half minute.';
  final other = whereWords(behind);
  final wait = steps.length == 1 ? 'It waits' : 'They wait';
  return '${_steps(steps)}. $wait for ${other.isEmpty ? 'another check' : other}: a dish goes between the two.';
}

/// What the row for what could not be read back says under its title ([Outbox.unreadable]): the steps
/// that can still be made out, each with its check where [checkOf] knows it, and what to do.
String unreadWords(List<Map<String, dynamic>> entries, {Map<String, dynamic> Function(String orderId)? checkOf}) {
  final named = <String>[];
  for (final entry in entries) {
    final step = _decoded(entry['damaged']);
    if (step == null || step['kind'] is! String) continue;
    final orderId = step['order_id'];
    final where = orderId is String ? whereWords(checkOf?.call(orderId)) : '';
    named.add(where.isEmpty ? stepWords(step) : '${stepWords(step)} on $where');
  }
  final shown = named.take(_named).join(', ');
  final rest = entries.length - named.take(_named).length;
  final what = shown.isEmpty
      ? ''
      : rest > 0
      ? ': $shown and $rest more'
      : ': $shown';
  return 'This screen\'s disk damaged what it had written down, so it was not sent$what. '
      'Ring it in again where a check is short.';
}

Map<String, dynamic>? _decoded(Object? text) {
  if (text is! String) return null;
  try {
    final value = jsonDecode(text);
    return value is Map ? value.cast<String, dynamic>() : null;
  } on FormatException {
    return null;
  }
}

/// The one line said as it happens, of what was refused since the last line: a single step with its check
/// and the reason, more than one as a number (the status card lists them). A check that was set aside, what
/// could not be read back and a closed check something landed on ([landedOn]) are said in the same line, after
/// it.
String newsWords(List<Map<String, dynamic>> news) {
  List<Map<String, dynamic>> of(String what) => [
    for (final entry in news)
      if (entry[what] != null) entry,
  ];
  final (held, unread, again, shut) = (of('held'), of('damaged'), of('reopened'), of('stays_closed'));
  if (held.isEmpty && unread.isEmpty && again.isEmpty && shut.isEmpty) return _refusedWords(news);
  final steps = [
    for (final entry in news)
      if (entry['held'] == null && entry['damaged'] == null && !landedOn(entry)) entry,
  ];
  final where = held.length == 1 ? whereWords(held.single['check']) : '';
  return [
    if (steps.isNotEmpty) _refusedWords(steps),
    if (held.length == 1)
      '${where.isEmpty ? 'A check' : _capital(where)} is not sent yet: the hub could not take it'
    else if (held.isNotEmpty)
      '${held.length} checks are not sent yet: the hub could not take them',
    if (unread.isNotEmpty) '${unread.length} could not be read back from this screen',
    if (again.isNotEmpty) _landedWords(again, 'reopened', 'were closed and are open again, with what is owed'),
    if (shut.isNotEmpty)
      _landedWords(
        shut,
        'stays_closed',
        'were closed on an earlier day and stay closed',
        '. What was added is on them, and nothing went to the kitchen',
      ),
  ].reduce((said, next) => said.endsWith('.') ? '$said $next' : '$said. $next');
}

String _capital(String words) => words.isEmpty ? words : '${words[0].toUpperCase()}${words.substring(1)}';

/// Whether this news is of a closed check that something landed on: it opened again (`reopened`), or it was
/// closed on an earlier day and stays closed (`stays_closed`). Nothing was refused, and no card lists it.
bool landedOn(Map<String, dynamic> entry) => entry['reopened'] != null || entry['stays_closed'] != null;

/// The closed [checks] something landed on, of one kind ([what]): one by its name with the hub's words,
/// several by what [became] of them, their names and [more].
String _landedWords(List<Map<String, dynamic>> checks, String what, String became, [String more = '']) {
  final names = [
    for (final entry in checks)
      if (whereWords(entry['check']) case final where when where.isNotEmpty) where,
  ];
  if (checks.length == 1) {
    final words = _text(_map(checks.single[what])['message']);
    if (names.isEmpty || words.isEmpty) return words;
    return '${_capital(names.single)}: ${words[0].toLowerCase()}${words.substring(1)}';
  }
  final shown = names.take(_named).join(', ');
  final rest = checks.length - names.take(_named).length;
  final which = shown.isEmpty
      ? ''
      : rest > 0
      ? ': $shown and $rest more'
      : ': $shown';
  return '${checks.length} checks $became$which$more';
}

String _refusedWords(List<Map<String, dynamic>> news) {
  final checks = notAddedByCheck(news);
  if (checks.length > 1) return '${news.length} not added, on ${checks.length} checks';
  final where = checks.isEmpty ? '' : checks.single.where;
  final to = where.isEmpty ? 'Not added' : 'Not added to $where';
  if (news.length != 1) return '${news.length} ${to.replaceFirst('Not', 'not')}';
  return '$to: ${_reason(news.single)}';
}
