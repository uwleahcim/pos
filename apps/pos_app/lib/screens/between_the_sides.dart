import 'package:material_ui/material_ui.dart';

/// A phone held sideways has its camera at one side and round corners at both, and says how much of each side
/// that takes: 59 of an iPhone 16's 852. What is drawn there is cut into. Every screen stands between the two
/// strips and is laid out for the width it has there (docs/window-size.md, "A phone's camera").
///
/// `PosPageRoute` puts it around every screen the app pushes, and `main.dart` around the first one. The strips
/// are the ground of the screen itself, so what lies over a screen (a box, a sheet) dims them with it.
/// Everywhere else (a phone held upright, a tablet, a Mac) nothing is taken and nothing changes.
class BetweenTheSides extends StatelessWidget {
  const BetweenTheSides({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final taken = EdgeInsets.only(left: media.padding.left, right: media.padding.right);
    // (the same widgets with and without strips: a phone that is turned keeps what is open on its screen)
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: taken,
        child: MediaQuery(
          data: media
              .removePadding(removeLeft: true, removeRight: true)
              .copyWith(size: Size(media.size.width - taken.horizontal, media.size.height)),
          child: child,
        ),
      ),
    );
  }
}
