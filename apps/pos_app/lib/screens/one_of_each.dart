import 'package:flutter/widgets.dart';

/// How an [AnimatedSwitcher] lays what it shows over what it fades out: one of each (docs/motion.md, "What
/// makes way for something else").
///
/// A button that changes what a screen shows, tapped twice quickly, brings back what is still fading out. The
/// switcher's own layout then has two children with one key, which is more than a stack takes ("Duplicate
/// keys found"), and the map of the tables twice, of which there can be one. Here what comes back takes the
/// place of what was going.
AnimatedSwitcherLayoutBuilder oneOfEach({AlignmentGeometry alignment = Alignment.center}) => (current, previous) {
  final shown = <Key?>{current?.key};
  return Stack(
    alignment: alignment,
    children: [...previous.reversed.where((going) => shown.add(going.key)).toList().reversed, ?current],
  );
};
