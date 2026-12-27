import 'package:flutter/widgets.dart';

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

/// A phone held either way: [compact], or as low as a phone is on its side (`< 480dp`, Material's compact
/// height; an iPhone is 375 to 440 high there and the lowest tablet 600). It is wide enough for what a
/// tablet stacks over the menu, and has not the height for it.
bool phoneSized(BuildContext context) => compact(context) || MediaQuery.sizeOf(context).height < 480;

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
