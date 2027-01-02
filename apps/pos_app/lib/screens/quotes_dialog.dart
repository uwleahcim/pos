import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../takeout.dart';
import '../why_not.dart';
import 'close_box.dart';
import 'compact.dart';
import 'number_room.dart';

/// The quote times a manager sets by hand per channel until kitchen pacing quotes them (architecture
/// section 12, "Quote times"), which channels may pay at pickup, how many more minutes a big order is
/// promised, and the time buttons a to-go order offers between ASAP and Later (docs/order-details.md,
/// "When it is for"). Saved on the hub for every terminal. Tonight's rush is not set here: it is a button on the
/// orders screen, and saving this leaves it as it is.
class QuotesDialog extends StatefulWidget {
  const QuotesDialog({super.key, required this.api, required this.token, required this.quotes});

  final PosApi api;
  final String token;
  final Quotes quotes;

  @override
  State<QuotesDialog> createState() => _QuotesDialogState();
}

class _QuotesDialogState extends State<QuotesDialog> {
  static const _channels = ['counter', 'phone', 'online', 'delivery'];
  static const _switchWidth = 76.0; // the column of "pay at pickup" switches, under its heading
  static const _box = InputDecoration(isDense: true, contentPadding: numberInside);
  late final Map<String, TextEditingController> _minutes = {
    // catering has a row of its own: its minutes are how long before its time the kitchen gets the ticket
    for (final c in [..._channels, 'catering']) c: TextEditingController(text: '${widget.quotes.baseFor(c)}'),
  };
  late final Set<String> _payAtPickup = {...widget.quotes.payAtPickup};
  late final _bigDishes = TextEditingController(text: _shown(widget.quotes.bigDishes));
  late final _bigMinutes = TextEditingController(text: _shown(widget.quotes.bigMinutes));
  // the time buttons of a to-go order, a box each; an empty box is no button
  late final _presets = [
    for (var i = 0; i < Quotes.presetsMax; i++)
      TextEditingController(text: i < widget.quotes.presets.length ? '${widget.quotes.presets[i]}' : ''),
  ];

  static String _shown(int n) => n > 0 ? '$n' : '';
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _minutes.values) {
      c.dispose();
    }
    _bigDishes.dispose();
    _bigMinutes.dispose();
    for (final c in _presets) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final minutes = <String, int>{};
    for (final e in _minutes.entries) {
      final n = int.tryParse(e.value.text.trim());
      if (n == null || n < 0) {
        setState(() => _message = 'Minutes for ${channelLabel(e.key).toLowerCase()} must be a whole number');
        return;
      }
      minutes[e.key] = n;
    }
    // Both boxes filled make the rule; both empty (or 0) take it off. One alone would do nothing, so say so.
    final dishes = _bigDishes.text.trim().isEmpty ? 0 : int.tryParse(_bigDishes.text.trim());
    final more = _bigMinutes.text.trim().isEmpty ? 0 : int.tryParse(_bigMinutes.text.trim());
    if (dishes == null || more == null || dishes < 0 || more < 0 || (dishes > 0) != (more > 0)) {
      setState(() => _message = 'For big orders, fill in both the dishes and the minutes, or leave both empty');
      return;
    }
    // The time buttons: each once, the soonest first, whatever order they were typed in.
    final presets = <int>{};
    for (final box in _presets) {
      final typed = box.text.trim();
      if (typed.isEmpty) continue;
      final n = int.tryParse(typed);
      if (n == null || n < 1 || n > 24 * 60) {
        setState(() => _message = 'A time button is 1 to 1440 minutes from now, or empty for none');
        return;
      }
      presets.add(n);
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await widget.api.saveQuotes(
        widget.token,
        Quotes(
          minutes: minutes,
          payAtPickup: _payAtPickup.toList()..sort(),
          bigDishes: dishes,
          bigMinutes: more,
          takesBigOrders: widget.quotes.takesBigOrders,
          presets: presets.toList()..sort(),
          takesPresets: widget.quotes.takesPresets,
        ),
      );
      if (mounted) closeBox(context, saved);
    } on ApiException catch (err) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = notDone(err, 'nothing was saved');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Quote times'),
      titlePadding: boxTitle(context),
      contentPadding: boxInside(context),
      content: SizedBox(
        width: boxWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Minutes promised for a new order, per channel.', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              // One row per channel under one heading for the switch, so a phone fits name, minutes and switch.
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: _switchWidth,
                  child: Text(
                    'Pay at pickup',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ),
              for (final channel in _channels)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(channelLabel(channel), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      SizedBox(
                        width: numberWide(context, unit: 'min', least: 90),
                        child: TextField(
                          key: ValueKey('quote:$channel'),
                          controller: _minutes[channel],
                          keyboardType: TextInputType.number,
                          decoration: _box.copyWith(suffixText: 'min'),
                        ),
                      ),
                      SizedBox(
                        width: _switchWidth,
                        child: Center(
                          // on or off is a switch everywhere in the app: no tick box (docs/one-look.md)
                          child: Semantics(
                            label: '${channelLabel(channel)} may pay at pickup',
                            child: Switch(
                              key: ValueKey('pickup:$channel'),
                              value: _payAtPickup.contains(channel),
                              onChanged: (on) =>
                                  setState(() => on ? _payAtPickup.add(channel) : _payAtPickup.remove(channel)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 16),
              Text('Catering', style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'How long before its time the kitchen gets the ticket of a catering order. It may always '
                      'be sent with money still to collect.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: numberWide(context, unit: 'min', least: 90),
                    child: TextField(
                      key: const ValueKey('quote:catering'),
                      controller: _minutes['catering'],
                      keyboardType: TextInputType.number,
                      decoration: _box.copyWith(suffixText: 'min'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.quotes.takesBigOrders) ...[
                const Divider(height: 16),
                Text('Big orders', style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  'An order with this many dishes or more is promised later. The time moves when the order is '
                  'sent, and the order screen shows it before. Leave both empty for no extra time.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('big-dishes'),
                        controller: _bigDishes,
                        keyboardType: TextInputType.number,
                        decoration: _box.copyWith(labelText: 'From', suffixText: 'dishes'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('big-minutes'),
                        controller: _bigMinutes,
                        keyboardType: TextInputType.number,
                        decoration: _box.copyWith(labelText: 'Add', suffixText: 'min'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (widget.quotes.takesPresets) ...[
                const Divider(height: 16),
                Text('Time buttons', style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  'A to-go order offers these times from now, between ASAP and Later. Leave a box empty for '
                  'one button fewer.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, room) {
                    // side by side, or on two lines where they would hide a number: a small phone, large type
                    var across = _presets.length;
                    double wide() => (room.maxWidth - 8 * (across - 1)) / across;
                    if (wide() < numberWide(context)) across = (across / 2).ceil();
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (i, box) in _presets.indexed)
                          SizedBox(
                            width: wide(),
                            child: TextField(
                              key: ValueKey('preset:$i'),
                              controller: box,
                              keyboardType: TextInputType.number,
                              decoration: _box.copyWith(hintText: 'min'),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
              ],
              if (_message != null) Text(_message!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('quotes-save'), onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
