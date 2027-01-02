import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../staff_list.dart' show pinLength;
import '../tags.dart';
import 'compact.dart';
import 'pad_key.dart';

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
///
/// It has keys of its own, as tall as a finger needs, so on an iPad, a phone and an Android tablet the device's
/// own keyboard stays down: it would show the same digits once more, over half of the screen.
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
  final _line = GlobalKey(); // turned on its side, a phone has the pad beside the line: the line is the same one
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

  /// What the line asks the device for: no keyboard where one would rise from the foot of the screen. One on a
  /// cable or paired, and a badge reader, type into the line all the same.
  static TextInputType get _keyboard => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.android => TextInputType.none,
    _ => TextInputType.number,
  };

  /// How tall a key is: more than a finger needs where the screen has the room, and as much as it needs on a small
  /// phone and on a phone on its side, so that all twelve are in sight with the sentence and the line. On a Mac,
  /// where a pointer points, a little lower.
  double get _keyTall =>
      (MediaQuery.sizeOf(context).height >= 640 ? 52.0 : 44.0) + Theme.of(context).visualDensity.baseSizeAdjustment.dy;

  /// The box's pad, of the sign-in's keys (`pad_key.dart`), a little lower. They take no keyboard focus: the line
  /// keeps the keyboard while the pad is tapped, and Tab goes from the line to Cancel.
  Widget _pad({required bool auto}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, row) in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
        ['C', '0', '⌫'],
      ].indexed) ...[
        if (i > 0) const SizedBox(height: 4),
        Row(
          children: [
            for (final (i, label) in row.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: SizedBox(
                  height: _keyTall,
                  child: ExcludeFocus(
                    child: PadKey(
                      label: label,
                      onTap: _busy
                          ? null
                          : switch (label) {
                              'C' => _tapClear,
                              '⌫' => _tapBackspace,
                              _ => () => _tapDigit(label, auto: auto),
                            },
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.api.pinAuto,
    builder: (context, auto, _) {
      final about = widget.about;
      final line = Column(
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
            keyboardType: _keyboard,
            // sent on its last digit, a PIN is digits and no longer than one
            inputFormatters: [
              _watch,
              if (auto) ...[FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(pinLength)],
            ],
            // The line under the box is there from the start, empty: "Wrong PIN" is said in it and goes
            // from it at the next digit, and neither makes the box taller or moves its buttons.
            decoration: InputDecoration(isDense: true, labelText: widget.label, helperText: ' ', errorText: _message),
            onChanged: _typed,
            // (not onSubmitted, which would give the keyboard up: a refused PIN is typed again)
            onEditingComplete: _entered,
          ),
        ],
      );
      // On a phone held sideways the pad stands beside the line: under it, its last row was off the screen.
      final beside = onItsSide(context);
      // (one and the same box either way, or a turn of the phone would start its line anew)
      final held = KeyedSubtree(
        key: _line,
        child: SizedBox(width: beside ? 260 : null, child: line),
      );
      return AlertDialog(
        titlePadding: boxTitle(context, const EdgeInsets.fromLTRB(24, 16, 24, 0)),
        contentPadding: boxInside(context, const EdgeInsets.fromLTRB(24, 12, 24, 6)),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        title: Text(widget.title),
        content: SizedBox(
          width: beside ? 500 : 280,
          child: SingleChildScrollView(
            child: Flex(
              direction: beside ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // (on a small phone it gives way to the keys, which stay as wide as a finger needs)
                if (beside) Flexible(child: held) else held,
                beside ? const SizedBox(width: 20) : const SizedBox(height: 4),
                SizedBox(
                  width: beside ? 220 : null,
                  child: _pad(auto: auto),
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
