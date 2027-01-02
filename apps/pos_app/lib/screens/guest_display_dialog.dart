import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../guest_display.dart';
import '../money.dart';
import 'close_box.dart';
import 'comes_up_whole.dart';
import 'compact.dart';
import 'not_read.dart';
import 'under_a_box.dart';

/// The tip rules of the guest displays, as a manager sets them (docs/guest-display.md): whether a tip is
/// suggested under the total, up to six percentages and what they are percentages of, round-ups of the total
/// to the next $1, $5 or $10, the dollar amounts a small check suggests instead, and whether the guest taps one
/// (with a "No tip" button or without). Saved on the hub; every guest display follows at once.
///
/// "Every display" is the location's own set. Each display the hub knows of stands beside it: one may be
/// given a set of its own (the tablet at the counter taps, the screen over the bar only suggests), and
/// follows the location's until then.
class GuestDisplayDialog extends StatefulWidget {
  const GuestDisplayDialog({super.key, required this.api, required this.token, required this.rules});

  final PosApi api;
  final String token;
  final GuestDisplayRules rules;

  /// One line on the guest displays for the Location screen.
  static String summary(GuestDisplayRules rules) =>
      '${rules.summary}. A device becomes a guest display in its own Settings.';

  @override
  State<GuestDisplayDialog> createState() => _GuestDisplayDialogState();
}

/// One set of tip rules while it is typed: the location's, or one display's own.
class _Form {
  _Form(this.kept, {this.own = true})
    : tips = kept.tips,
      base = kept.base,
      tap = kept.tap,
      noTip = kept.noTip,
      roundUps = {...kept.roundUps},
      percents = [
        for (var i = 0; i < GuestDisplayRules.most; i++)
          TextEditingController(text: i < kept.percents.length ? '${kept.percents[i]}' : ''),
      ],
      under = TextEditingController(text: kept.small ? _short(kept.smallUnder) : ''),
      amounts = [
        for (var i = 0; i < GuestDisplayRules.most; i++)
          TextEditingController(text: i < kept.smallAmounts.length ? _short(kept.smallAmounts[i]) : ''),
      ];

  /// The rules as they were when the page was opened.
  final GuestDisplayRules kept;

  /// A display's set only: whether it has one of its own at all. Always true for the location's.
  bool own;
  bool tips;
  String base;
  bool tap;
  bool noTip;

  /// The round-ups picked: 1, 5 and 10, any of them.
  final Set<int> roundUps;
  final List<TextEditingController> percents;
  final TextEditingController under;
  final List<TextEditingController> amounts;

  /// "10.00" as it is typed: "10"; "2.50" stays.
  static String _short(String money) => money.endsWith('.00') ? money.substring(0, money.length - 3) : money;

  void dispose() {
    for (final box in [...percents, under, ...amounts]) {
      box.dispose();
    }
  }

  /// What a percentage box holds: a whole percentage from 1 to 100, null for an empty one, -1 for anything else.
  int? percentAt(int i) {
    final text = percents[i].text.trim();
    if (text.isEmpty) return null;
    final percent = int.tryParse(text);
    return percent != null && percent >= 1 && percent <= 100 ? percent : -1;
  }

  /// The percentages as typed, lowest first; null while a box is wrong, two are alike, or none is typed.
  List<int>? get percentList {
    final typed = [for (var i = 0; i < percents.length; i++) ?percentAt(i)];
    if (typed.contains(-1) || typed.toSet().length != typed.length) return null;
    // with every box empty and the tips off, the ones kept stay kept
    if (typed.isEmpty) return tips ? null : kept.percents;
    return typed..sort();
  }

  String? percentProblem(int i) {
    final percent = percentAt(i);
    if (percent == -1) return '1 to 100';
    if (percent != null && [for (var j = 0; j < i; j++) percentAt(j)].contains(percent)) return 'Twice';
    return null;
  }

  /// Dollars and cents as typed: null for an empty box, -1 for what is no amount up to 1,000.
  static double? _money(String typed) {
    final text = typed.trim();
    if (text.isEmpty) return null;
    if (!RegExp(r'^\d{1,4}(\.\d{1,2})?$').hasMatch(text)) return -1;
    final amount = double.parse(text);
    return amount <= 1000 ? amount : -1;
  }

  /// Under what a check is a small one: 0 for never (an empty box), null while the box is wrong.
  double? get smallUnder {
    final amount = _money(under.text);
    return amount == null ? 0 : (amount < 0 ? null : amount);
  }

  double? amountAt(int i) {
    final amount = _money(amounts[i].text);
    return amount == 0 ? -1 : amount;
  }

  /// The dollar amounts as typed, lowest first; null while a box is wrong, two are alike, or none is typed
  /// although small checks are told apart.
  List<String>? get amountList {
    final typed = [for (var i = 0; i < amounts.length; i++) ?amountAt(i)];
    if (typed.contains(-1) || typed.toSet().length != typed.length) return null;
    if (typed.isEmpty) return (smallUnder ?? 0) > 0 ? null : kept.smallAmounts;
    return [for (final amount in typed..sort()) amount.toStringAsFixed(2)];
  }

  String? amountProblem(int i) {
    final amount = amountAt(i);
    if (amount == -1) return 'An amount';
    if (amount != null && [for (var j = 0; j < i; j++) amountAt(j)].contains(amount)) return 'Twice';
    return null;
  }

  /// The round-ups picked, smallest first.
  List<int> get roundUpList => roundUps.toList()..sort();

  /// What is wrong with the round-ups: more suggestions than a display shows, with the percentages or with
  /// a small check's amounts. Null when nothing is.
  String? get roundUpProblem {
    final most = GuestDisplayRules.most;
    final (percents, amounts) = (percentList, amountList);
    if (roundUps.isEmpty) return null;
    if (percents != null && percents.length + roundUps.length > most) {
      return 'Up to $most suggestions: the percentages and the round-ups together. Leave one out.';
    }
    if ((smallUnder ?? 0) > 0 && amounts != null && amounts.length + roundUps.length > most) {
      return 'Up to $most suggestions on a small check: its amounts and the round-ups together. Leave one out.';
    }
    return null;
  }

  /// The set as typed, or null while something in it is wrong.
  GuestDisplayRules? get rules {
    final (percents, under, amounts) = (percentList, smallUnder, amountList);
    if (percents == null || under == null || amounts == null || roundUpProblem != null) return null;
    return GuestDisplayRules(
      tips: tips,
      percents: percents,
      roundUps: roundUpList,
      base: base,
      tap: tap,
      noTip: tap && noTip,
      smallUnder: under.toStringAsFixed(2),
      smallAmounts: amounts,
    );
  }
}

class _GuestDisplayDialogState extends State<GuestDisplayDialog> {
  /// The set being looked at: '' for the location's, a display's name in small letters for its own.
  String _scope = '';
  late final Map<String, _Form> _forms = {'': _Form(widget.rules)};

  /// The displays to choose from, by name in small letters, each as it spells its name and what it is linked to.
  late Map<String, ({String device, String of})> _displays = {
    for (final name in widget.rules.devices.keys) name: (device: name, of: ''),
  };
  bool _told = false; // a hub said which displays it knows of
  Unread? _untold; // or why it did not
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// The displays the hub knows of. Until it told of them there are the ones with a set of their own.
  Future<void> _load() async {
    try {
      final seen = await widget.api.guestDisplays();
      if (!mounted) return;
      setState(() {
        _told = true;
        _untold = null;
        _displays = {
          ..._displays,
          for (final display in seen) display.device.toLowerCase(): (device: display.device, of: display.of),
        };
      });
    } on ApiException catch (err) {
      if (mounted) setState(() => _untold = unread(err, 'The displays'));
    }
  }

  @override
  void dispose() {
    for (final form in _forms.values) {
      form.dispose();
    }
    super.dispose();
  }

  /// A display's form starts as its own set, or, for one that has none, as a copy of the location's as saved.
  _Form _form(String scope) => _forms.putIfAbsent(
    scope,
    () => _Form(widget.rules.devices[scope] ?? widget.rules, own: widget.rules.devices.containsKey(scope)),
  );

  /// Everything as typed, or null while a set is wrong. A display that was not looked at keeps what it had.
  GuestDisplayRules? get _typed {
    final location = _forms['']!.rules;
    if (location == null) return null;
    final devices = {...widget.rules.devices};
    for (final MapEntry(key: name, value: form) in _forms.entries) {
      if (name.isEmpty) continue;
      if (!form.own) {
        devices.remove(name);
        continue;
      }
      final own = form.rules;
      if (own == null) return null;
      devices[name] = own;
    }
    return location.withDevices(devices);
  }

  /// The name of a set that is wrong and is not the one on the screen, or null.
  String? get _wrongElsewhere {
    for (final MapEntry(key: name, value: form) in _forms.entries) {
      if (name != _scope && form.own && form.rules == null) return name.isEmpty ? 'Every display' : _called(name);
    }
    return null;
  }

  String _called(String name) => _displays[name]?.device ?? name;

  Future<void> _save() async {
    final typed = _typed;
    if (typed == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveGuestDisplayRules(widget.token, typed);
      if (mounted) closeBox(context, saved);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = notDone(err, 'nothing was saved');
      });
    }
  }

  void _changed(VoidCallback change) => setState(() {
    change();
    _message = null;
  });

  /// Six boxes as two rows of three: they keep a width a thumb can hit on a phone.
  Widget _boxes(
    List<TextEditingController> boxes,
    String key, {
    required bool dollars,
    String? Function(int)? problem,
  }) {
    Widget box(int i) => Expanded(
      child: TextField(
        key: ValueKey('$key:$i'),
        controller: boxes[i],
        keyboardType: dollars ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.number,
        inputFormatters: [
          dollars ? FilteringTextInputFormatter.allow(RegExp('[0-9.]')) : FilteringTextInputFormatter.digitsOnly,
        ],
        // What is wrong with a box ("Twice") is said on its own edge: a line under it would push everything
        // under the boxes down, and pull it up again with the next digit (docs/nothing-shifts.md, "Under a
        // box").
        decoration: InputDecoration(
          prefixText: dollars ? '\$' : null,
          suffixText: dollars ? null : '%',
          border: const OutlineInputBorder(),
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ).saying(problem?.call(i)),
        onChanged: (_) => _changed(() {}),
      ),
    );
    return Column(
      children: [
        for (var first = 0; first < boxes.length; first += 3) ...[
          if (first > 0) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = first; i < first + 3; i++) ...[if (i > first) const SizedBox(width: 8), box(i)],
            ],
          ),
        ],
      ],
    );
  }

  /// "$0.70 (to $42) and $3.70 (to $45)": what the round-ups come to on [total], as the hub works them out.
  static String _roundUpSample(double total, List<int> steps) {
    final words = [
      for (final (to, tip) in roundUps((total * 100).round(), steps))
        '\$${(tip / 100).toStringAsFixed(2)} (to \$${to ~/ 100})',
    ];
    if (words.length < 2) return words.join();
    return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  static String _dollars(List<String> amounts) {
    final words = [for (final amount in amounts) GuestTips.dollar(amount)];
    if (words.length < 2) return words.join();
    return '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';
  }

  /// The boxes and switches of one set.
  List<Widget> _fields(BuildContext context, _Form form) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final wrong = quiet?.copyWith(color: scheme.error);
    final heading = theme.textTheme.labelLarge;
    final percents = form.percentList;
    // $50.00 of food, so the figures mean something before they are saved
    final sample = percents == null
        ? null
        : GuestDisplayRules.listed(percents)
              .replaceAllMapped(RegExp(r'(\d+)%'), (m) => '\$${(50 * int.parse(m[1]!) / 100).toStringAsFixed(2)}');
    final under = form.smallUnder;
    final amounts = form.amountList;
    final String small;
    if (under == null) {
      small = 'An amount of money up to 1,000, or empty for never.';
    } else if (amounts == null) {
      small = [for (var i = 0; i < form.amounts.length; i++) form.amountAt(i)].every((amount) => amount == null)
          ? 'Type at least one amount to suggest, or empty the box above.'
          : 'Amounts of money, no two alike. A box left empty suggests one fewer.';
    } else if (under == 0) {
      small = 'Never: the smallest check suggests percentages too, which can come to cents.';
    } else {
      small =
          'A check under \$${under.toStringAsFixed(2)} suggests ${_dollars(amounts)} instead of '
          'percentages, which would come to cents.';
    }
    return [
      SwitchListTile(
        key: const ValueKey('guest-tips-on'),
        contentPadding: EdgeInsets.zero,
        value: form.tips,
        onChanged: (on) => _changed(() => form.tips = on),
        title: const Text('Suggest a tip'),
        subtitle: Text(
          form.tips
              ? 'Under the total, each percentage with what it comes to'
              : 'Off: the display says nothing about a tip',
        ),
      ),
      const SizedBox(height: 8),
      Text('Percentages', style: heading),
      const SizedBox(height: 10), // clear of the boxes' own labels, which stand on their upper edge
      _boxes(form.percents, 'guest-tip-percent', dollars: false, problem: form.percentProblem),
      const SizedBox(height: 6),
      Text(
        percents == null
            ? (form.tips && [for (var i = 0; i < form.percents.length; i++) form.percentAt(i)].every((p) => p == null)
                  ? 'Type at least one percentage, or turn the suggestion off.'
                  : 'Whole percentages from 1 to 100, no two alike. A box left empty suggests one fewer.')
            : 'On \$50.00 the display suggests $sample. A box left empty suggests one fewer.',
        key: const ValueKey('guest-tip-sample'),
        style: percents == null ? wrong : quiet,
      ),
      const SizedBox(height: 12),
      Text('Round the total up', style: heading),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final step in const [1, 5, 10])
            FilterChip(
              key: ValueKey('guest-tip-round:$step'),
              label: Text('To the next \$$step'),
              selected: form.roundUps.contains(step),
              onSelected: (on) => _changed(() => on ? form.roundUps.add(step) : form.roundUps.remove(step)),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        form.roundUpProblem ??
            (form.roundUps.isEmpty
                ? 'None: only the percentages. A round-up is the tip that brings the total up to a round figure.'
                : 'After the percentages, the tip that brings the total with tax up to the next '
                      '${_dollars([for (final step in form.roundUpList) '$step.00'])}: a total of \$41.30 '
                      'suggests ${_roundUpSample(41.30, form.roundUpList)}.'),
        key: const ValueKey('guest-tip-round-says'),
        style: form.roundUpProblem == null ? quiet : wrong,
      ),
      const SizedBox(height: 12),
      Text('A percentage of', style: heading),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            key: const ValueKey('guest-tip-base:before_tax'),
            label: const Text('The check before tax'),
            selected: form.base == 'before_tax',
            onSelected: (_) => _changed(() => form.base = 'before_tax'),
          ),
          ChoiceChip(
            key: const ValueKey('guest-tip-base:after_tax'),
            label: const Text('The total with tax'),
            selected: form.base == 'after_tax',
            onSelected: (_) => _changed(() => form.base = 'after_tax'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        form.base == 'after_tax'
            ? 'Of the total as the guest reads it: with tax, and with a charge such as a delivery fee.'
            : 'Of the food and drink, less comps and discounts: no tax and no charge in it.',
        key: const ValueKey('guest-tip-base-says'),
        style: quiet,
      ),
      const SizedBox(height: 14),
      Text('Small checks', style: heading),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('guest-small-under'),
        controller: form.under,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]'))],
        decoration: InputDecoration(
          labelText: 'Dollars on a check under',
          prefixText: '\$', // (empty it is this alone, as the boxes under it: what that means stands under them)
          floatingLabelBehavior: FloatingLabelBehavior.always,
          border: const OutlineInputBorder(),
          errorText: under == null ? 'An amount' : null,
          helperText: ' ', // the line is there from the start: the boxes under it stay where they are
        ),
        onChanged: (_) => _changed(() {}),
      ),
      const SizedBox(height: 10),
      _boxes(form.amounts, 'guest-small-amount', dollars: true, problem: form.amountProblem),
      const SizedBox(height: 6),
      Text(small, key: const ValueKey('guest-small-says'), style: under == null || amounts == null ? wrong : quiet),
      const SizedBox(height: 8),
      SwitchListTile(
        key: const ValueKey('guest-tip-tap'),
        contentPadding: EdgeInsets.zero,
        value: form.tap,
        onChanged: (on) => _changed(() => form.tap = on),
        title: const Text('Guests tap to add the tip'),
        subtitle: Text(form.tap ? 'The suggestions are buttons' : 'Off: the amounts are only read'),
      ),
      SwitchListTile(
        key: const ValueKey('guest-no-tip-on'),
        contentPadding: EdgeInsets.zero,
        value: form.tap && form.noTip,
        onChanged: form.tap ? (on) => _changed(() => form.noTip = on) : null,
        title: const Text('A "No tip" button'),
        subtitle: Text(
          !form.tap
              ? 'Goes with the suggestions where guests tap'
              : form.noTip
              ? 'Under the suggestions: a tap puts them away'
              : 'Off: a guest who tips nothing taps nothing',
        ),
      ),
      if (form.tap)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            'A tap puts that tip on the check as a line "Tip", paid with the rest of it. Staff can take it off on '
            'the register, and the guest can change it until the check is paid.',
            key: const ValueKey('guest-tip-tap-says'),
            style: quiet,
          ),
        ),
      const SizedBox(height: 4),
      Text(
        'No tip is suggested on a check that already carries a gratuity (a large party, an online '
        'order that was tipped), nor once the check is paid in full.',
        style: quiet,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final form = _form(_scope);
    final names = _displays.keys.toList()..sort();
    final elsewhere = _wrongElsewhere;
    final linked = _displays[_scope]?.of ?? '';

    final box = AlertDialog(
      constraints: roomyBox,
      title: const Text('Guest display'),
      content: SizedBox(
        width: roomyWidth(context),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What the screens turned to the guests show besides the order. A device becomes a guest '
                'display in its own Settings.',
                key: const ValueKey('guest-display-says'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 10),
              if (names.isEmpty && _told)
                Text(
                  'These go for every guest display. Once the hub has heard from one, it is listed here and '
                  'can be given suggestions of its own.',
                  key: const ValueKey('guest-scope-none'),
                  style: quiet,
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('guest-scope:'),
                      label: const Text('Every display'),
                      selected: _scope.isEmpty,
                      onSelected: (_) => _changed(() => _scope = ''),
                    ),
                    for (final name in names)
                      ChoiceChip(
                        key: ValueKey('guest-scope:$name'),
                        // a dot on the ones with a set of their own, as it stands now
                        avatar: (_forms[name]?.own ?? widget.rules.devices.containsKey(name))
                            ? Icon(Icons.tune, size: 16, color: scheme.primary)
                            : null,
                        label: Text(_called(name)),
                        selected: _scope == name,
                        onSelected: (_) => _changed(() => _scope = name),
                      ),
                  ],
                ),
              if (_untold case final why?)
                NotRead.line(why, wordsKey: const ValueKey('guest-scope-unread'), onAgain: _load),
              if (_scope.isNotEmpty)
                SwitchListTile(
                  key: const ValueKey('guest-own'),
                  contentPadding: EdgeInsets.zero,
                  value: form.own,
                  onChanged: (on) => _changed(() => form.own = on),
                  title: const Text('Its own tip suggestions'),
                  subtitle: Text(
                    form.own
                        ? 'Only ${_called(_scope)} follows what is set below${linked.isEmpty ? '' : ' (linked to $linked)'}'
                        : 'Off: ${_called(_scope)} follows Every display',
                  ),
                ),
              if (_scope.isNotEmpty && !form.own)
                Text(
                  '${(_forms['']!.rules ?? widget.rules.withDevices(const {})).summary}.',
                  key: const ValueKey('guest-follows'),
                  style: quiet,
                )
              else
                KeyedSubtree(
                  key: ValueKey('guest-form:$_scope'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _fields(context, form),
                  ),
                ),
              if (elsewhere != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Something typed under $elsewhere is not right yet: look there before saving.',
                    key: const ValueKey('guest-display-elsewhere'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _message!,
                    key: const ValueKey('guest-display-problem'),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('guest-display-save'),
          onPressed: _busy || _typed == null ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
    // (its form stands under the displays, so the box is seen once it has them)
    return ComesUpWhole(ready: _told || _untold != null, child: box);
  }
}
