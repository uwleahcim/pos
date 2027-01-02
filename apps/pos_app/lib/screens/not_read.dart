import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../why_not.dart';
import 'expressive.dart';
import 'middle_words.dart';

export '../why_not.dart';

/// The app's way to its hubs, handed down to what stands on a screen: a place that could not be read hears by
/// it that a hub answers again ([NotRead]). It stands over every screen and box (`lib/main.dart`), the same one for
/// as long as the app runs, so it is looked up once and nobody is told of another.
class HubLink extends InheritedWidget {
  const HubLink({super.key, required this.api, required super.child});

  final PosTransport api;

  /// Null on a screen that stands in no app, as in a test of that screen alone.
  static PosTransport? of(BuildContext context) => context.getInheritedWidgetOfExactType<HubLink>()?.api;

  @override
  bool updateShouldNotify(HubLink old) => false;
}

/// A place the hub could not fill, drawn the one way (docs/one-look.md, "A place the hub could not fill"):
/// the sign of a hub that is away, the [words] in the middle, and Try again outlined under them, which asks
/// again ([onAgain]). Every screen, pane and dialog that could not be read is drawn with this.
///
/// It asks again by itself too ([AsksAgain]).
///
/// A hub that answers but is too old to have the thing ([older]) gets the sign of an update and no button: it
/// would say the same. When a hub comes back it may be the one that was just updated, so the place asks then.
class NotRead extends StatelessWidget {
  /// A place a hub did not fill, with why ([unread]).
  const NotRead.because(this.why, {super.key, this.wordsKey, this.onAgain, this.snug = false}) : _line = false;

  /// What a row that was opened did not get, as a guest's visits or the paper of a print: there is no middle to
  /// say it in, so it is a line of small words with Try again beside it.
  const NotRead.line(this.why, {super.key, this.wordsKey, required VoidCallback this.onAgain})
    : snug = true,
      _line = true;

  final Unread why;

  /// What could not be read, and why where a hub said why ([notRead]).
  String get words => why.words;

  /// The hub answered, and is older than what was asked for.
  bool get older => why.older;

  /// The key of the words themselves, where something reads them by it.
  final Key? wordsKey;

  /// Asks again: Try again, and the place by itself ([NotRead]). So it reads, and never opens a box. Null where
  /// asking cannot help.
  final VoidCallback? onAgain;

  /// As tall as what it says, and no taller: in a dialog, which takes its height from what is in it.
  final bool snug;

  /// Said in a row that was opened ([NotRead.line]).
  final bool _line;

  @override
  Widget build(BuildContext context) =>
      AsksAgain(onAgain: onAgain, lost: why.lost, child: _line ? _inALine(context) : _inTheMiddle());

  Widget _inALine(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            words,
            key: wordsKey,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        TextButton(onPressed: onAgain, child: const Text('Try again')),
      ],
    );
  }

  Widget _inTheMiddle() => MiddleWords(
    icon: older ? Icons.system_update_alt : Icons.cloud_off_outlined,
    words: words,
    wordsKey: wordsKey,
    snug: snug,
    under: onAgain == null || older ? null : OutlinedButton(onPressed: onAgain, child: const Text('Try again')),
  );
}

/// What a hub did not give is asked for again by itself, so that nobody has to go round the screens after an
/// outage: when a hub answers again, or another one does, and two seconds after it was [lost] on its way with the
/// hub there. What a hub refused, or failed on, is asked of that hub again by hand alone: it would say the same.
///
/// It stands round what says that it was not given: a place that could not be filled ([NotRead]), and the title of
/// a page that stays up while it cannot be read again (`readBar`).
class AsksAgain extends StatefulWidget {
  const AsksAgain({super.key, required this.onAgain, required this.lost, required this.child});

  /// Asks. So it reads, and never opens a box. Null where nothing is missing, or asking cannot help.
  final VoidCallback? onAgain;

  /// Whether what is missing was lost on its way. Who knows why it is missing says so ([Unread.lost],
  /// [ApiException.away]): the answers that came since tell nothing of the one that did not.
  final bool lost;
  final Widget child;

  /// How long after a call that was lost on its way it is asked for again.
  static const soon = Duration(seconds: 2);

  @override
  State<AsksAgain> createState() => _AsksAgainState();
}

class _AsksAgainState extends State<AsksAgain> {
  late final PosTransport? _api = HubLink.of(context);
  Timer? _again;

  @override
  void initState() {
    super.initState();
    _api?.connection.addListener(_heard);
    _askSoon();
  }

  /// Drawn again: the read it asked for may have been lost as well.
  @override
  void didUpdateWidget(AsksAgain old) {
    super.didUpdateWidget(old);
    _askSoon();
  }

  @override
  void dispose() {
    _api?.connection.removeListener(_heard);
    _again?.cancel();
    super.dispose();
  }

  /// The terminal lost its hub, or found one: this one again, or another.
  void _heard() {
    _again?.cancel();
    if (_api!.connection.value.isOnline) widget.onAgain?.call();
  }

  void _askSoon() {
    final api = _api;
    if (widget.onAgain == null || !widget.lost || api == null || !api.connection.value.isOnline) return;
    if (_again?.isActive ?? false) return;
    _again = Timer(AsksAgain.soon, () => widget.onAgain?.call());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// What stands in a box that reads something first, until it is there: the reading mark while the hub is asked,
/// and [NotRead] where the hub did not give it.
///
/// Asked again, the box stays as tall as it was with the words: the mark stands in their room, and nothing moves
/// under the finger that pressed.
class BoxNotRead extends StatefulWidget {
  const BoxNotRead({super.key, required this.why, required this.onAgain, this.saidKey});

  /// What could not be read, and why ([unread]); null while the hub is asked.
  final Unread? why;

  /// Asks again ([NotRead.onAgain]).
  final VoidCallback onAgain;

  /// The key of what is said, for the tests.
  final Key? saidKey;

  @override
  State<BoxNotRead> createState() => _BoxNotReadState();
}

class _BoxNotReadState extends State<BoxNotRead> {
  /// What was said last, while the hub is asked again.
  Unread? _before;

  @override
  void didUpdateWidget(BoxNotRead old) {
    super.didUpdateWidget(old);
    _before = old.why ?? _before;
  }

  @override
  Widget build(BuildContext context) {
    const reading = ExpressiveLoadingIndicator();
    if (widget.why case final why?) {
      return NotRead.because(why, key: widget.saidKey, snug: true, onAgain: widget.onAgain);
    }
    final before = _before;
    if (before == null) return const Center(heightFactor: 2, child: reading);
    return Stack(
      alignment: Alignment.center,
      children: [
        // The words keep their room and nothing else: not seen, not read out, not pressed, and the hub, which is
        // being asked, is not asked by them a second time.
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: NotRead.because(before, snug: true, onAgain: () {}),
        ),
        reading,
      ],
    );
  }
}
