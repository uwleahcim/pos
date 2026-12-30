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

/// How far a box stands from the edges of the screen, for one that would lose too much of a phone's width to
/// the 40 at each side that Material gives it. On a phone on its side it keeps next to nothing above it and
/// under it ([SlimBoxes]).
EdgeInsets boxInset(BuildContext context, {double vertical = 24}) =>
    EdgeInsets.symmetric(horizontal: 16, vertical: onItsSide(context) ? SlimBoxes.edge : vertical);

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

/// Adaptive inner content width for rich Material 3 configuration dialogs: fills a phone's width cleanly
/// without cramping tablets and Macs into a 340–380dp keyhole.
double adaptiveDialogWidth(
  BuildContext context, {
  double compactWidth = 380,
  double mediumWidth = 520,
  double expandedWidth = 680,
}) => switch (windowClassOf(context)) {
  WindowSizeClass.compact => compactWidth,
  WindowSizeClass.medium => mediumWidth,
  WindowSizeClass.expanded || WindowSizeClass.large => expandedWidth,
};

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
          insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: edge),
          actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, edge),
          titleTextStyle: boxes.titleTextStyle?.copyWith(fontSize: 17, height: 1.2),
        ),
      ),
      child: child,
    );
  }
}
