import 'package:material_ui/material_ui.dart';

import '../api.dart';

// Nothing drops into a screen by itself and pushes the rest of it down (the owner's rule, 2026-11-30: "Don't
// have elements in the UI that pop out of no where or disappear that causes whole parts of the UI to
// shift"). A line that came and went with the hub's answers did exactly that: it stood between the top bar
// and the screen, and every button under it moved by its height each time the hub dropped out or came back.
//
// What a screen has to say while the hub is not answering is said in its top bar instead, which is always
// there: the bar turns the colour of trouble, and one small line under its title says what it means for
// this screen. Nothing under the bar moves, and the title itself stays where it is.

/// What a list says under its title while the hub is not answering: what it shows is as it was last read.
const awayWords = 'The hub is not answering: this may be behind';

/// The same where the bar is too narrow for that (a phone, with buttons beside the title).
const awayBriefer = ['The hub is not answering'];

/// What the order screen says under its title while no backend answers and orders are only taken down
/// (ADR 6). The whole card is one tap away, on the red cloud in the same bar.
const captureWords = 'Nothing prints, cash only, prices are estimates';

/// The same in fewer words, for a phone's bar with its four buttons.
const captureBriefer = ['Nothing prints, cash only', 'Nothing prints'];

/// What a check says under its title while no backend answers and it is shown as this device last read it,
/// at [at] on its clock: the check may have moved on at another screen since. With [capturing], what the
/// outage means for taking orders goes along ([captureWords]).
String asReadWords(String at, {required bool capturing}) =>
    capturing ? 'As read at $at. $captureWords' : 'The hub is not answering: this check is as read at $at';

/// The same in fewer words, for a phone's bar: when it was read is the last to go.
List<String> asReadBriefer(String at, {required bool capturing}) => [
  if (capturing) 'As read at $at. Nothing prints',
  'As read at $at',
];

/// What a check says under its title while no backend answers, this device has no copy of it and something
/// was added to it here: what was added stands there alone, as if it were all the check had.
String notReadWords({required bool capturing}) =>
    capturing ? 'Only what you added shows. $captureWords' : 'This check could not be read: only what you added shows';

/// The same in fewer words, for a phone's bar: that it was not read is the last to go.
List<String> notReadBriefer({required bool capturing}) => [
  if (capturing) 'Only what you added shows. Nothing prints',
  'Only what you added shows',
  'Not read',
];

/// What the home screen says under the name of the person signed in.
const captureShort = 'Orders only';

/// The colour of a top bar while the hub is not answering; the theme's own (null) otherwise.
Color? awayBarColor(BuildContext context, {required bool away}) =>
    away ? Theme.of(context).colorScheme.errorContainer : null;

/// The colour of what a bar says of the hub while it is that colour.
Color awayInk(BuildContext context) => Theme.of(context).colorScheme.onErrorContainer;

/// A top bar's title with room under it for one small line, for as long as there is one to say.
///
/// The title stands in the middle of the bar's height whether the line is there or not, and the line goes in
/// the room the bar has under it: it is drawn a little smaller where that room is short (large type), said
/// in fewer words where the bar is narrow (a phone), and cut short with "…" where even those do not fit. So
/// a line that comes or goes moves nothing.
class BarTitle extends StatelessWidget {
  const BarTitle({super.key, required this.title, this.note, this.briefer = const [], this.noteKey, this.noteColor});

  final Widget title;

  /// The line under the title; null while there is nothing to say.
  final String? note;

  /// The same in fewer words, longest first: the first that fits is said where [note] does not.
  final List<String> briefer;

  /// The line's key, for the tests of the screen it is on.
  final Key? noteKey;

  /// The line's colour on a bar that is its usual colour; the one for a bar in the colour of trouble
  /// ([awayInk]) while null.
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return SizedBox(
      height: kToolbarHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          title,
          Expanded(
            child: note == null
                ? const SizedBox.shrink()
                : LayoutBuilder(
                    builder: (context, box) {
                      final style = DefaultTextStyle.of(context).style.merge(
                        Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: noteColor ?? awayInk(context), fontWeight: FontWeight.w700, height: 1.15),
                      );
                      final words = [note, ...briefer];
                      final said = words.firstWhere(
                        (words) => wordsWide(context, words, style) <= box.maxWidth,
                        orElse: () => words.last,
                      );
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: box.maxWidth),
                          child: Text(
                            said,
                            key: noteKey,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: style,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// The title of a list's top bar, with what its last read said when it failed and the list still shows what
/// was read before: [failed] is that (`reportError`'s words, or the hub's own), null while nothing failed.
/// The bar is the place for it ([awayBarColor] with it): a line of its own over the list, or at its foot,
/// came and went with the hub's answers and moved the list each time.
///
/// That no hub answers is said as every list says it ([awayWords]). What a hub refused is said in its own
/// words, and where the bar is narrow as far as their first colon or full stop: what comes after is what
/// to do about it.
BarTitle failedTitle(String title, String? failed, {Key? noteKey}) => BarTitle(
  title: Text(title),
  note: failed == null ? null : (failed == hubAway ? awayWords : failed),
  briefer: failed == null ? const [] : (failed == hubAway ? awayBriefer : [firstOf(failed)]),
  noteKey: noteKey,
);

/// The first thing [words] say: as far as their first colon or full stop.
String firstOf(String words) => words.split(RegExp(r'[:.](\s|$)')).first;

/// How wide [words] are on one line in [style], at the size of type the device is set to.
double wordsWide(BuildContext context, String words, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: words, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final wide = painter.width;
  painter.dispose();
  return wide;
}

/// How tall [lines] lines of words are in [style], at the size of type the device is set to: the room kept
/// for words that may come to take that many, so that nothing under them moves when they do.
double linesTall(BuildContext context, int lines, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: List.filled(lines, '').join('\n'), style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  )..layout();
  final tall = painter.height;
  painter.dispose();
  return tall;
}

/// A screen's top bar as it is while no backend answers and as it is otherwise, for the screens that take
/// orders through an outage: the home screen and a check's.
///
/// The bar alone is built again when that changes, and only then: the connection tells its listeners of
/// every call that got no answer, and none of those is a reason to build anything.
class WhileCapturing extends StatefulWidget implements PreferredSizeWidget {
  const WhileCapturing({super.key, required this.api, required this.bar});

  final PosApi api;

  /// The bar, for whether orders are only being taken down just now.
  final PreferredSizeWidget Function(BuildContext context, bool capturing) bar;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  State<WhileCapturing> createState() => _WhileCapturingState();
}

class _WhileCapturingState extends State<WhileCapturing> {
  late bool _capturing = widget.api.connection.value.capturing;

  @override
  void initState() {
    super.initState();
    widget.api.connection.addListener(_heard);
  }

  @override
  void didUpdateWidget(WhileCapturing old) {
    super.didUpdateWidget(old);
    if (identical(old.api, widget.api)) return;
    old.api.connection.removeListener(_heard);
    widget.api.connection.addListener(_heard);
    _capturing = widget.api.connection.value.capturing;
  }

  @override
  void dispose() {
    widget.api.connection.removeListener(_heard);
    super.dispose();
  }

  void _heard() {
    final capturing = widget.api.connection.value.capturing;
    if (capturing == _capturing || !mounted) return;
    setState(() => _capturing = capturing);
  }

  @override
  Widget build(BuildContext context) => widget.bar(context, _capturing);
}
