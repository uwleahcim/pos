import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../customers.dart';
import '../phone_list.dart';
import '../words.dart';
import 'drop_list.dart';
import 'theme.dart';

/// A box a guest's phone number is typed in, with a list under it of the numbers the restaurant knows that
/// the digits typed so far could become, each with the guest's name (docs/customers.md, "A list of numbers
/// while typing"; Mike, 2026-12-05). The hub says what is listed ([source]): it finds the numbers, puts the
/// likeliest first and never lists more than a handful.
///
/// A tap on a line puts that number in the box, whole, and tells the form who it is ([onPicked]). Typing a
/// number to its end does the same without a tap where the form has no other way to learn who is at a
/// number ([onKnown]). What the form does with the name is the form's own: it fills its name box, and
/// leaves a name somebody typed there alone.
///
/// The list is asked for once the typing pauses, from [PhoneMatches.from] digits on, never for a number
/// the form itself filled in, and it goes when the box is left. A list that would say no more than the
/// number already in the box is not shown. With a keyboard, the arrow down goes into the list, Enter takes
/// the line and Escape closes the list.
///
/// It drops down over whatever stands under the box and moves nothing, exactly as the list of addresses
/// under a street's box does ([DropsList], which both share): the same card, the same lines.
class PhoneBox extends StatefulWidget {
  const PhoneBox({
    super.key,
    required this.controller,
    this.source,
    this.fieldKey,
    this.focusNode,
    this.decoration = const InputDecoration(),
    this.style,
    this.autofocus = false,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.onPicked,
    this.onKnown,
    this.wait = const Duration(milliseconds: 300),
  });

  final TextEditingController controller;

  /// How the hub is asked for the list; null where there is none to ask for, and the box is a box.
  final PhoneSource? source;

  /// The key of the text box itself.
  final Key? fieldKey;

  /// The focus of the text box, where the form keeps one of its own.
  final FocusNode? focusNode;
  final InputDecoration decoration;
  final TextStyle? style;
  final bool autofocus;
  final TextInputAction? textInputAction;

  /// Something was typed, or a line was tapped: the box as it reads now.
  final ValueChanged<String>? onChanged;

  /// Enter in the box.
  final ValueChanged<String>? onSubmitted;

  /// A line was tapped: its number is in the box already, and this is who the hub says it is.
  final ValueChanged<PhoneMatch>? onPicked;

  /// The number typed in the box is whole and the hub knows whose it is. A form with no lookup of its own
  /// fills its name box from this; it is told once for a number, also when the box was left before the
  /// list could come.
  final ValueChanged<PhoneMatch>? onKnown;

  /// How long the typing pauses before the hub is asked.
  final Duration wait;

  /// The list is at least this wide: a number and a name, under a box that may be narrower than both.
  static const listWidth = 260.0;

  @override
  State<PhoneBox> createState() => _PhoneBoxState();
}

class _PhoneBoxState extends State<PhoneBox> with WidgetsBindingObserver, DropsList<PhoneBox> {
  FocusNode? _own;
  Timer? _pause;
  int _turn = 0;
  List<PhoneMatch> _list = const [];

  /// The digits the form was last told about, or was found to have nothing to be told about: a number is
  /// asked about once.
  String? _settled;

  @override
  FocusNode get boxFocus => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'phone box'));

  @override
  TextEditingController get boxText => widget.controller;

  @override
  int get listLines => _list.length;

  @override
  double get listMinWidth => PhoneBox.listWidth;

  @override
  void closeList() => _close();

  @override
  void boxLeft() => unawaited(_askWhose());

  @override
  Widget buildList(BuildContext context) => _PhoneList(lines: _list, onPick: _pick, rolls: rolls, line: lineFocus);

  @override
  void dispose() {
    _pause?.cancel();
    _own?.dispose();
    super.dispose();
  }

  /// Puts [lines] under the box, or none.
  void _show(List<PhoneMatch> lines) {
    if (!mounted) return;
    setState(() => _list = lines);
    if (lines.isNotEmpty) {
      showList();
    } else {
      hideList();
    }
  }

  void _typed(String text) {
    widget.onChanged?.call(text);
    _pause?.cancel();
    _turn++; // an answer still on its way is for other digits
    if (widget.source == null) return;
    if (PhoneMatches.digitsOf(text).length < PhoneMatches.from) {
      if (_list.isNotEmpty) _show(const []);
      return;
    }
    _pause = Timer(widget.wait, _ask);
  }

  Future<void> _ask() async {
    final source = widget.source, typed = widget.controller.text;
    if (source == null || !mounted) return;
    final turn = ++_turn;
    PhoneMatches? answer;
    try {
      answer = await source(typed);
    } on Object {
      answer = null; // a list is a help: no list, and no word about it
    }
    if (!mounted || turn != _turn || widget.controller.text != typed) return;
    _show(answer?.under(typed) ?? const []);
    if (answer != null) _say(typed, answer);
    if (_list.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => bringUp());
  }

  /// Tells the form whose the number in the box is, where [answer] holds it whole: once for a number.
  void _say(String typed, PhoneMatches answer) {
    final digits = phoneDigits(typed);
    if (digits == _settled) return;
    _settled = digits;
    final whole = answer.whole(typed);
    if (whole != null) widget.onKnown?.call(whole);
  }

  /// The box was left with a number the form has not been told about yet (somebody typed it to its end and
  /// went straight on): the hub is asked whose it is, and no list is shown.
  Future<void> _askWhose() async {
    final source = widget.source, typed = widget.controller.text;
    if (source == null || widget.onKnown == null || !mounted) return;
    final digits = phoneDigits(typed);
    if (digits.length < customerDigits || digits == _settled) return;
    PhoneMatches? answer;
    try {
      answer = await source(typed);
    } on Object {
      answer = null;
    }
    if (!mounted || answer == null || widget.controller.text != typed) return;
    _say(typed, answer);
  }

  void _close() {
    _pause?.cancel();
    _turn++;
    if (_list.isNotEmpty) _show(const []);
  }

  void _pick(PhoneMatch picked) {
    boxFocus.requestFocus(); // before the line that was tapped is gone, so the box and its list are not left
    final number = picked.number;
    widget.controller.value = TextEditingValue(
      text: number,
      selection: TextSelection.collapsed(offset: number.length),
    );
    _settled = picked.phone; // the form is told here, and not a second time when the box is left
    _close();
    widget.onChanged?.call(number);
    widget.onPicked?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    return dropUnder(
      TextField(
        key: widget.fieldKey,
        focusNode: boxFocus,
        controller: widget.controller,
        autofocus: widget.autofocus,
        keyboardType: TextInputType.phone,
        textInputAction: widget.textInputAction,
        style: widget.style,
        decoration: widget.decoration,
        onChanged: _typed,
        onSubmitted: (text) {
          _close();
          widget.onSubmitted?.call(text);
        },
      ),
    );
  }
}

/// What a form does with the name of the guest at a number ([PhoneBox.onPicked], [PhoneBox.onKnown]): it
/// goes into the form's name box where that is empty, or still holds the name an earlier number put there.
/// A name somebody typed stays, whatever the hub calls the guest: they heard it from the guest just now.
class NameFromNumber {
  NameFromNumber(this.box, {this.most});

  /// The form's name box.
  final TextEditingController box;

  /// The longest name the form keeps; a longer one is cut to it.
  final int? most;

  /// The name this put in the box; empty until it put one there.
  String _put = '';

  /// The box takes [guest]'s name, where it may. Whether the box now reads differently.
  bool take(PhoneMatch guest) {
    var name = guest.name;
    final most = this.most;
    if (most != null && name.runes.length > most) name = cut(name, most).trimRight();
    final has = box.text.trim();
    if (name.isEmpty || has == name || (has.isNotEmpty && has != _put)) return false;
    box.text = name;
    _put = name;
    return true;
  }
}

/// The lines under the box, each a button: the number, and after it the name the restaurant knows the
/// guest by. It lies over the form like a card, as the list of addresses does, and where it has less room
/// than its lines need the lines scroll ([rolls]).
class _PhoneList extends StatelessWidget {
  const _PhoneList({required this.lines, required this.onPick, required this.rolls, required this.line});

  final List<PhoneMatch> lines;
  final ValueChanged<PhoneMatch> onPick;
  final ScrollController rolls;

  /// The keyboard's focus of each line, by its place in the list.
  final FocusNode Function(int index) line;

  /// A number as a line reads it: it stays on one line, and its name goes under it where both do not fit.
  static String _whole(String number) => number.replaceAll(' ', ' ');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final strong = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: PosTheme.tabular);
    return DropCard(
      mark: const ValueKey('phone-list'),
      child: SingleChildScrollView(
        controller: rolls,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, one) in lines.indexed)
              Semantics(
                button: true,
                label: one.name.isEmpty ? 'A number with no name' : null,
                child: InkWell(
                  key: ValueKey('phone-match:$index'),
                  focusNode: line(index),
                  onTap: () => onPick(one),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            one.name.isEmpty ? Icons.phone_outlined : Icons.person_outline,
                            size: 18,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: _whole(one.number), style: strong),
                                  if (one.name.isNotEmpty) TextSpan(text: '  ${one.name}', style: quiet),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
