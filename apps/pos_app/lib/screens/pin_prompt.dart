import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../staff_list.dart' show pinLength;
import '../tags.dart';

/// The box that asks for a PIN, wherever one is asked for away from the sign-in pad: a manager's approval on
/// a check, a session for the back office, a person's own PIN at the time clock. One box for all of them, so
/// they take a PIN the same way.
///
/// With auto-confirm on (the location's choice, `PosApi.pinAuto`, on to start) the PIN is sent the moment
/// its fourth digit is typed, as an iPhone takes a passcode: the box takes digits only, and there is no
/// button to press. Off, it waits for the button or for Enter, as it did before the location could say.
///
/// Either way a PIN that is refused empties the box, says why under it, and leaves the keyboard in it: the
/// next try is typed at once.
class PinPrompt extends StatefulWidget {
  const PinPrompt({
    super.key,
    required this.api,
    required this.title,
    required this.action,
    required this.send,
    this.about,
    this.label = 'PIN',
    this.boxKey,
    this.actionKey,
  });

  final PosApi api;
  final String title;

  /// The button that sends the PIN where the location wants one pressed: "Approve".
  final String action;

  /// Sends the PIN that was typed. Null once it was taken, when whoever asked closes the box or shows what
  /// comes next; else why it was not, in the words for under the box.
  final Future<String?> Function(String pin) send;

  /// A sentence above the box: what the PIN is for.
  final String? about;
  final String label;
  final Key? boxKey;
  final Key? actionKey;

  /// The time, for telling a badge reader's typing from fingers. Tests set it.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  @override
  State<PinPrompt> createState() => _PinPromptState();
}

class _PinPromptState extends State<PinPrompt> {
  final _pin = TextEditingController();
  final _focus = FocusNode();
  String? _message;
  bool _busy = false;

  // A badge reader types a tag's id, then Enter, into whatever box has the keyboard, far faster than
  // fingers (tags.dart). What it types here is a tag on its way to the sign-in, not a PIN: none of it is
  // sent, with auto-confirm on or off, so a badge held to the reader never counts as a wrong PIN.
  final _pace = BurstDetector();
  late final _watch = _EveryKey(_readerTyped);

  @override
  void initState() {
    super.initState();
    // A manager may have turned auto-confirm on or off at another screen since this one last heard.
    unawaited(widget.api.readPinAuto());
  }

  @override
  void dispose() {
    _pin.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Every change to the box, before the box takes or refuses it (a tag's letters never reach a box that
  /// takes digits only, and they are half of what tells a reader from fingers). True when a reader is
  /// typing: none of it stays in the box.
  bool _readerTyped(String had, String text) {
    // One more character at the end is a key pressed; anything else (a paste, a digit taken back) is
    // somebody's doing and never a reader's.
    if (text.length == had.length + 1 && text.startsWith(had)) {
      _pace.feed(character: text[text.length - 1], at: PinPrompt.now());
    } else if (text != had) {
      _pace.reset();
    }
    return _pace.reading;
  }

  void _typed(String text) {
    if (_pace.reading) return; // a reader's typing, emptied as it came
    if (_message != null && text.isNotEmpty) setState(() => _message = null);
    if (widget.api.pinAuto.value && text.length == pinLength) unawaited(_submit());
  }

  void _entered() {
    // The Enter that ends a tag is the reader's, not somebody's.
    if (_pace.feed(enter: true, at: PinPrompt.now()) != null) return _pin.clear();
    // Sent on its last digit, a PIN that is not whole yet is not sent by Enter either: on a keyboard Enter
    // comes easily after two digits, and half a PIN would count as a wrong one.
    if (widget.api.pinAuto.value && _pin.text.length != pinLength) return;
    unawaited(_submit());
  }

  Future<void> _submit() async {
    final pin = _pin.text.trim();
    if (_busy || pin.isEmpty) return;
    setState(() => _busy = true);
    final refusal = await widget.send(pin);
    if (!mounted || refusal == null) return; // taken: whoever asked closes the box, or shows what is next
    setState(() {
      _busy = false;
      _pin.clear();
      _message = refusal;
    });
    _focus.requestFocus(); // the next try is typed at once, with no tap on the box first
  }

  void _tapDigit(String digit, {required bool auto}) {
    if (_busy) return;
    if (auto && _pin.text.length >= pinLength) return;
    _pace.reset();
    final next = '${_pin.text}$digit';
    _pin.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _typed(next);
  }

  void _tapBackspace() {
    if (_busy || _pin.text.isEmpty) return;
    _pace.reset();
    final next = _pin.text.substring(0, _pin.text.length - 1);
    _pin.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _tapClear() {
    if (_busy || _pin.text.isEmpty) return;
    _pace.reset();
    _pin.clear();
  }

  String? _pressedKey;

  Widget _padKey(BuildContext context, {required String label, required VoidCallback onTap, bool tonal = true}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final down = _pressedKey == label;
    final radius = BorderRadius.circular(down ? 8 : 16);
    final bg = tonal
        ? (down ? scheme.primaryContainer : scheme.secondaryContainer)
        : (label == 'C' ? scheme.errorContainer.withValues(alpha: 0.5) : scheme.surfaceContainerHigh);
    final fg = tonal
        ? (down ? scheme.onPrimaryContainer : scheme.onSecondaryContainer)
        : (label == 'C' ? scheme.onErrorContainer : scheme.onSurfaceVariant);
    return Expanded(
      child: Listener(
        onPointerDown: (_) => setState(() => _pressedKey = label),
        onPointerUp: (_) {
          if (_pressedKey == label) setState(() => _pressedKey = null);
        },
        onPointerCancel: (_) {
          if (_pressedKey == label) setState(() => _pressedKey = null);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          height: 31,
          decoration: BoxDecoration(color: bg, borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: radius,
              onTap: onTap,
              child: Center(
                child: Text(
                  label,
                  style: theme.textTheme.titleSmall?.copyWith(color: fg, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.api.pinAuto,
    builder: (context, auto, _) {
      final about = widget.about;
      return AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        titlePadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 6),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        title: Text(widget.title),
        content: SizedBox(
          width: 280,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (about != null) ...[Text(about), const SizedBox(height: 8)],
                TextField(
                  key: widget.boxKey,
                  controller: _pin,
                  focusNode: _focus,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  // sent on its last digit, a PIN is digits and no longer than one
                  inputFormatters: [
                    _watch,
                    if (auto) ...[FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(pinLength)],
                  ],
                  // The line under the box is there from the start, empty: "Wrong PIN" is said in it and goes
                  // from it at the next digit, and neither makes the box taller or moves its buttons.
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: widget.label,
                    helperText: ' ',
                    errorText: _message,
                    errorMaxLines: 3,
                  ),
                  onChanged: _typed,
                  // (not onSubmitted, which would give the keyboard up: a refused PIN is typed again)
                  onEditingComplete: _entered,
                ),
                const SizedBox(height: 4),
                for (final row in const [
                  ['1', '2', '3'],
                  ['4', '5', '6'],
                  ['7', '8', '9'],
                ]) ...[
                  Row(
                    children: [
                      for (final (i, d) in row.indexed) ...[
                        if (i > 0) const SizedBox(width: 6),
                        _padKey(
                          context,
                          label: d,
                          onTap: () => _tapDigit(d, auto: auto),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  children: [
                    _padKey(context, label: 'C', tonal: false, onTap: _tapClear),
                    const SizedBox(width: 6),
                    _padKey(
                      context,
                      label: '0',
                      onTap: () => _tapDigit('0', auto: auto),
                    ),
                    const SizedBox(width: 6),
                    _padKey(context, label: '⌫', tonal: false, onTap: _tapBackspace),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          if (!auto) FilledButton(key: widget.actionKey, onPressed: _busy ? null : _submit, child: Text(widget.action)),
        ],
      );
    },
  );
}

/// Shows [seen] every change to a box before the formatters after it take or refuse it, and empties the box
/// when [seen] says so.
class _EveryKey extends TextInputFormatter {
  _EveryKey(this.seen);

  /// The box's text before and after one change. True empties the box.
  final bool Function(String had, String text) seen;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      seen(oldValue.text, newValue.text) ? TextEditingValue.empty : newValue;
}
