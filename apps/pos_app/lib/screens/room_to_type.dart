import 'package:flutter/widgets.dart';

import 'compact.dart';

/// Whether something is typed on a screen, and what room the keyboard leaves it.
enum Typed {
  /// Nothing is typed on the screen itself. A box over it may well be typed in.
  nothing,

  /// A text box on the screen has the keyboard.
  here,

  /// The same, on a phone held sideways whose keyboard is up: an iPhone has 181 of its 390 left.
  tight,
}

/// Builds a screen by what is typed on it ([Typed]). Its Scaffold gives way to the keyboard
/// (`resizeToAvoidBottomInset`) only while that is something: under a box that is typed in the screen stays
/// as it stands (docs/nothing-shifts.md, "Under a box"). In `tight` room what is typed, and what it finds,
/// need all there is (docs/how-much-fits.md, "Typing on a phone held sideways").
///
/// The keyboard rises in a dozen frames, and the phone says how far at each of them: what is built here is
/// built again when [Typed] changes and not in between.
class RoomToType extends StatefulWidget {
  const RoomToType({super.key, required this.builder});

  final Widget Function(Typed typed) builder;

  @override
  State<RoomToType> createState() => _RoomToTypeState();
}

class _RoomToTypeState extends State<RoomToType> {
  bool _typing = false;
  (Typed, Widget)? _built;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_look);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_look);
    super.dispose();
  }

  @override
  void didUpdateWidget(RoomToType oldWidget) {
    super.didUpdateWidget(oldWidget);
    _built = null; // the screen around it was built again, and what it holds with it
  }

  /// Whether the text box that has the keyboard stands on this screen, and not in a box over it.
  void _look() {
    if (!mounted) return;
    final at = FocusManager.instance.primaryFocus?.context;
    var typing = false;
    if (at != null && at.mounted && at.findAncestorWidgetOfExactType<EditableText>() != null) {
      at.visitAncestorElements((above) => !(typing = above == context));
    }
    if (typing != _typing) setState(() => _typing = typing);
  }

  @override
  Widget build(BuildContext context) {
    final tight = _typing && onItsSide(context) && MediaQuery.viewInsetsOf(context).bottom > 0;
    final typed = !_typing ? Typed.nothing : (tight ? Typed.tight : Typed.here);
    final last = _built;
    if (last != null && last.$1 == typed) return last.$2;
    final now = widget.builder(typed);
    _built = (typed, now);
    return now;
  }
}
