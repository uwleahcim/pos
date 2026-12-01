import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../settings.dart';

/// The stations a kitchen screen can stand at, as buttons to tap on and off (docs/kitchen-screens.md): the
/// one picker of them, in the device's Settings and in the window a kitchen screen opens under its own name.
///
/// No more than [most] are picked: with that many on, the others cannot be tapped until one comes off.
///
/// [large] is for the kitchen itself, read from where the food is and tapped with a wet finger: larger words,
/// and a box for the tick on every button from the start, so that ticking one moves none of the others.
class KitchenStationChips extends StatelessWidget {
  const KitchenStationChips({
    super.key,
    required this.offered,
    required this.picked,
    required this.most,
    required this.onChanged,
    this.keyOf = 'kitchen-station',
    this.large = false,
    this.autofocus = false,
  });

  /// The stations to pick from, by code and name, in the order they stand.
  final List<({String code, String name})> offered;

  /// The codes picked.
  final Iterable<String> picked;
  final int most;

  /// A station was tapped on or off.
  final void Function(String code, bool on) onChanged;

  /// What each button's key starts with: `<keyOf>:<code>`.
  final String keyOf;
  final bool large;

  /// The keyboard starts on the first button.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = picked.toSet();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, station) in offered.indexed)
          FilterChip(
            key: ValueKey('$keyOf:${station.code}'),
            autofocus: autofocus && index == 0,
            label: Text(station.name),
            labelStyle: large ? theme.textTheme.titleMedium : null,
            labelPadding: large ? const EdgeInsets.symmetric(horizontal: 6, vertical: 6) : null,
            // (the tick's own box, there whether ticked or not: a tick that makes its room pushes the
            // buttons after it along, under a finger on its way to one of them)
            showCheckmark: !large,
            avatar: large
                ? Icon(
                    on.contains(station.code) ? Icons.check_box : Icons.check_box_outline_blank,
                    color: on.contains(station.code) ? scheme.primary : scheme.onSurfaceVariant,
                  )
                : null,
            selected: on.contains(station.code),
            onSelected: !on.contains(station.code) && on.length >= most
                ? null
                : (picked) => onChanged(station.code, picked),
          ),
      ],
    );
  }
}

/// The window a kitchen screen opens under its name when the name is tapped (docs/kitchen-screens.md, "At
/// the screen itself"): the location's stations as buttons, the screen's own ticked, with Cancel and Save.
///
/// It is part of the screen it belongs to, not a dialog of the app: a kitchen screen also stands over a
/// locked screen, above everything a dialog could open in. So it draws itself, and closes itself: Cancel, a
/// tap beside it, Escape, and a minute with nobody touching it ([closeAfter]) all leave the screen as it was.
///
/// What it offers is what the screen knew when the name was tapped ([offered]): a list that grew while it
/// was open would push Save along under a finger.
class KitchenStationsWindow extends StatefulWidget {
  const KitchenStationsWindow({
    super.key,
    required this.offered,
    required this.picked,
    required this.pass,
    required this.known,
    required this.onSave,
    required this.onClose,
    this.closeAfter = const Duration(minutes: 1),
  });

  /// The stations to pick from, by code and name.
  final List<({String code, String name})> offered;

  /// The screen's stations as they are.
  final List<String> picked;

  /// The pass: the stations picked are the ones it watches, and none means all of them.
  final bool pass;

  /// The hub said the location's stations. Without, only the screen's own are offered, and the window says
  /// so.
  final bool known;

  /// Save was tapped: these stations, in the order they are offered.
  final Future<void> Function(List<String> stations) onSave;

  /// The window is to go, with nothing changed.
  final VoidCallback onClose;
  final Duration closeAfter;

  @override
  State<KitchenStationsWindow> createState() => _KitchenStationsWindowState();
}

class _KitchenStationsWindowState extends State<KitchenStationsWindow> {
  late final Set<String> _picked = {...widget.picked};
  final _scope = FocusScopeNode(debugLabel: 'kitchen stations');
  final _scroll = ScrollController();
  Timer? _idle;
  bool _saving = false;

  int get _most => widget.pass ? Settings.kitchenPassMax : Settings.kitchenStationsMax;

  /// The stations ticked, in the order they are offered.
  List<String> get _codes => [
    for (final station in widget.offered)
      if (_picked.contains(station.code)) station.code,
  ];

  bool get _differs => _picked.length != widget.picked.length || !_picked.containsAll(widget.picked);

  /// A station's screen stands at one station at least: with none it would be no kitchen screen at all.
  bool get _none => !widget.pass && _picked.isEmpty;

  @override
  void initState() {
    super.initState();
    _touched();
    // the keyboard is in the window from the start: arrows, Enter, and Escape to close
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scope.hasFocus) _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    _idle?.cancel();
    _scope.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Somebody is at the window: its minute starts over.
  void _touched() {
    _idle?.cancel();
    _idle = Timer(widget.closeAfter, () {
      if (mounted && !_saving) widget.onClose();
    });
  }

  Future<void> _save() async {
    if (_saving || _none || !_differs) return;
    setState(() => _saving = true);
    await widget.onSave(_codes);
  }

  /// What the window says under its buttons, each of the things it can come to say: the room for the
  /// longest of them is kept from the start.
  List<String> get _sayings => [widget.known ? _usual : _unknown, if (!widget.pass) _atLeast, _noMore];

  String get _unknown => 'The hub has not said the other stations. Close this and tap the name again once it answers.';
  String get _usual => widget.pass
      ? 'With none picked the pass watches every station.'
      : 'Tap the stations this screen stands at, then Save.';
  String get _atLeast => 'Pick at least one station.';
  String get _noMore => 'No more than $_most on one screen: tap one off first.';

  String get _saying {
    if (_none) return _atLeast;
    if (_picked.length >= _most) return _noMore;
    return widget.known ? _usual : _unknown;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _touched(),
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onClose},
        child: FocusScope(
          node: _scope,
          onKeyEvent: (_, _) {
            _touched();
            return KeyEventResult.ignored;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // a tap beside the window closes it, with nothing changed
              ExcludeSemantics(
                child: GestureDetector(
                  key: const ValueKey('kitchen-stations-beside'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onClose,
                  child: const ColoredBox(color: Colors.black38),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Semantics(
                      scopesRoute: true,
                      namesRoute: true,
                      explicitChildNodes: true,
                      label: widget.pass ? 'Stations the pass watches' : 'Stations on this screen',
                      child: Material(
                        key: const ValueKey('kitchen-stations'),
                        color: scheme.surfaceContainerLowest,
                        elevation: 10,
                        shadowColor: Colors.black54,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                widget.pass ? 'Stations the pass watches' : 'Stations on this screen',
                                key: const ValueKey('kitchen-stations-title'),
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 12),
                              // (a kitchen of a great many stations, or a small phone set to large type:
                              // the buttons and the line under them scroll, Cancel and Save stay)
                              Flexible(
                                // (its bar shows while there is more than fits: words cut at the edge
                                // are words to scroll to, and look it)
                                child: Scrollbar(
                                  controller: _scroll,
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    controller: _scroll,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        KitchenStationChips(
                                          offered: widget.offered,
                                          picked: _picked,
                                          most: _most,
                                          keyOf: 'kitchen-pick',
                                          large: true,
                                          autofocus: true,
                                          onChanged: (code, on) =>
                                              setState(() => on ? _picked.add(code) : _picked.remove(code)),
                                        ),
                                        const SizedBox(height: 10),
                                        // What it says changes with what is ticked; the room is that of the
                                        // longest it can come to say, so Cancel and Save stay where they are.
                                        LayoutBuilder(
                                          builder: (context, box) => ConstrainedBox(
                                            constraints: BoxConstraints(
                                              minHeight: [
                                                for (final words in _sayings) _tall(context, words, hint, box.maxWidth),
                                              ].reduce(math.max),
                                            ),
                                            child: Align(
                                              alignment: AlignmentDirectional.topStart,
                                              heightFactor: 1,
                                              child: Text(
                                                _saying,
                                                key: const ValueKey('kitchen-stations-line'),
                                                style: hint,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              // (side by side; one over the other where the type is too large for that)
                              OverflowBar(
                                alignment: MainAxisAlignment.end,
                                overflowAlignment: OverflowBarAlignment.end,
                                spacing: 8,
                                overflowSpacing: 4,
                                children: [
                                  TextButton(
                                    key: const ValueKey('kitchen-stations-cancel'),
                                    onPressed: widget.onClose,
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    key: const ValueKey('kitchen-stations-save'),
                                    onPressed: _saving || _none || !_differs ? null : () => unawaited(_save()),
                                    child: const Text('Save'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// How tall [words] stand in [style] when they have [width] to wrap in, at the device's size of type.
  static double _tall(BuildContext context, String words, TextStyle? style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final tall = painter.height;
    painter.dispose();
    return tall;
  }
}
