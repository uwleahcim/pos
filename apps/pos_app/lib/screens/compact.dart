import 'package:material_ui/material_ui.dart';

/// Material Design 3 canonical window size classes.
enum WindowSizeClass {
  /// Phones in portrait (`< 600dp`).
  compact,

  /// Portrait tablets, large foldables, and split-screen (`600dp – 839dp`).
  medium,

  /// Landscape tablets and compact desktops (`840dp – 1199dp`).
  expanded,

  /// Wide POS terminals and desktop monitors (`>= 1200dp`).
  large,
}

/// The Material Design 3 [WindowSizeClass] for the current viewport width.
WindowSizeClass windowClassOf(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 600) return WindowSizeClass.compact;
  if (width < 840) return WindowSizeClass.medium;
  if (width < 1200) return WindowSizeClass.expanded;
  return WindowSizeClass.large;
}

/// A phone-sized screen (`< 600dp`), where every line of it counts: app bars keep only icons, and rows that
/// stack on a tablet share one line.
bool compact(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

/// As low as a phone is on its side (`< 480dp`, Material's compact height): an iPhone is 375 to 440 high
/// there, and the lowest tablet 600.
bool onItsSide(BuildContext context) => MediaQuery.sizeOf(context).height < 480;

/// A phone held either way: [compact], or [onItsSide]. On its side it is wide enough for what a tablet stacks
/// over the menu, and has not the height for it.
bool phoneSized(BuildContext context) => compact(context) || onItsSide(context);

/// What a box keeps around its title: [usual], or next to nothing over it on a phone on its side
/// ([SlimBoxes]).
EdgeInsets boxTitle(BuildContext context, [EdgeInsets usual = const EdgeInsets.fromLTRB(24, 24, 24, 0)]) =>
    onItsSide(context) ? usual.copyWith(top: 8, bottom: 0) : usual;

/// What a box keeps around what it holds, between its title and its buttons: [usual], or next to nothing over
/// it and under it on a phone on its side ([SlimBoxes]).
EdgeInsets boxInside(BuildContext context, [EdgeInsets usual = const EdgeInsets.fromLTRB(24, 16, 24, 24)]) =>
    onItsSide(context) ? usual.copyWith(top: 6, bottom: 2) : usual;

/// Medium or wider viewport (`>= 600dp`): tablets and Macs.
bool mediumOrUp(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;

/// Expanded or wider viewport (`>= 840dp`): two-pane settings and multi-column layouts fit comfortably.
bool expandedOrUp(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

/// What a box keeps free at each side of its title and its words: 24, and less where the letters are large, down to 8
/// where they are twice as large, so that more of them have room (Flutter's own reckoning). A row that goes from edge
/// to edge of a box, to light up whole, keeps it by itself: with 24 it would begin further in than the title over it.
double boxSide(BuildContext context) {
  final type = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
  return 24 * (1 - (type - 1) * 2 / 3);
}

/// How wide what is in a box may be: as wide as the theme lets a box be, less the 24 at each side of its words. A
/// phone gives it the width the phone has.
const boxWidth = 512.0;

/// How wide what is in a box that holds a whole page of settings may be: on a tablet on its side and a Mac wider
/// than in any other box, so that its words take fewer lines and more of it is seen at once. The box itself is
/// then told that it may be ([roomyBox]).
double roomyWidth(BuildContext context) => expandedOrUp(context) ? 640 : boxWidth;

/// What a box as wide as [roomyWidth] says for itself.
const roomyBox = BoxConstraints(minWidth: 280, maxWidth: 640 + 48);

/// What the box of a picture, a page or a film says for itself: it may have the whole window.
const pictureBox = BoxConstraints(minWidth: 280);

/// The boxes over a screen take less for themselves on a phone held sideways: the edge around them, their
/// title and the room under their buttons. With the keyboard up an iPhone has 181 of its 390 there, a box
/// kept 180 for itself, and nothing was left of the line that is typed in. A box that is typed in says
/// [boxTitle] and [boxInside] too, which a theme cannot say for it, and has 80 for its line
/// (docs/how-much-fits.md, "Typing on a phone held sideways").
class SlimBoxes extends StatelessWidget {
  const SlimBoxes({super.key, required this.child});

  final Widget child;

  /// What a box keeps clear of the screen above it and under it there.
  static const edge = 6.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!onItsSide(context)) return Theme(data: theme, child: child);
    final boxes = theme.dialogTheme;
    return Theme(
      data: theme.copyWith(
        dialogTheme: boxes.copyWith(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: edge),
          constraints: roomyBox, // (wide and low: the reasons of a void stand side by side there)
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, edge),
          titleTextStyle: boxes.titleTextStyle?.copyWith(fontSize: 17, height: 1.2),
        ),
      ),
      child: child,
    );
  }
}
