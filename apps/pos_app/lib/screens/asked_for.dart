import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart' show ApiException;
import 'not_read.dart';

/// How it stands with something that is asked of the hub ([AskedFor]) while it is not there.
enum Asking {
  /// It was asked for, and nobody knows yet.
  reading,

  /// Its answer was lost on the way: it is asked for again by itself.
  lost,

  /// The hub does not give it. Only a tap asks again.
  refused,

  /// It did not come, and is asked for once more.
  again,
}

/// A small thing among others that is asked of the hub by itself: a picture in a text, what a file is, a page of a PDF.
/// It is asked for as it comes up, and kept for as long as it stands there, however often what is around it is drawn.
///
/// What did not come is asked for again like everything else ([AsksAgain], docs/one-look.md, "A place the hub could not
/// fill"): by itself when a hub answers again, and two seconds after its answer was lost on the way; and by a tap.
/// Until something else can be said, what was said of it stays, so nothing moves.
class AskedFor<T extends Object> extends StatefulWidget {
  const AskedFor({super.key, required this.ask, required this.given, required this.until});

  /// Asks for it: null where the hub has none to give. An [ApiException] where it was lost, or the hub failed on it.
  final Future<T?> Function() ask;

  /// Draws what came. [again] asks for it once more, where what came is not all there is.
  final Widget Function(BuildContext context, T it, VoidCallback again) given;

  /// Draws its place while it is not there. [again] is null while it is asked for.
  final Widget Function(BuildContext context, Asking how, VoidCallback? again) until;

  @override
  State<AskedFor<T>> createState() => _AskedForState<T>();
}

class _AskedForState<T extends Object> extends State<AskedFor<T>> {
  T? _it;
  Asking _how = Asking.reading;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    T? it;
    var how = Asking.refused;
    try {
      it = await widget.ask();
    } on ApiException catch (err) {
      if (err.away) how = Asking.lost;
    }
    if (!mounted) return;
    setState(() {
      _it = it;
      _how = how;
    });
  }

  void _again() {
    setState(() {
      _it = null;
      _how = Asking.again;
    });
    unawaited(_read());
  }

  @override
  Widget build(BuildContext context) {
    final it = _it;
    final missing = it == null && (_how == Asking.lost || _how == Asking.refused);
    return AsksAgain(
      onAgain: missing ? _again : null,
      lost: _how == Asking.lost,
      child: it == null ? widget.until(context, _how, missing ? _again : null) : widget.given(context, it, _again),
    );
  }
}
