import 'package:material_ui/material_ui.dart' show Widget;

/// The parts of a screen that say the same again, each kept as it was last made (docs/menu-editor-look.md, "As a
/// letter is typed").
///
/// A screen is built again for each letter typed on it, and builds every part of it again, with everything
/// inside, unless it hands Flutter the very widget it handed it before: a widget that looks the same is not
/// enough. So a long list keeps its rows, and a letter builds the row it was typed for and no other.
class SameAgain {
  final _had = <Object, (Object, Widget)>{};

  /// The part called [key]: the one made last time while it still [says] the same (a record of all that it
  /// shows, its light and its marks with it), and what [make] makes otherwise.
  ///
  /// What a part does when it is tapped is not compared, and the part that is kept does what it did: what
  /// [make] hands it asks the screen as it is tapped, and holds nothing that this one build worked out.
  Widget of(Object key, Object says, Widget Function() make) {
    final had = _had[key];
    if (had != null && had.$1 == says) return had.$2;
    final made = make();
    _had[key] = (says, made);
    return made;
  }
}
