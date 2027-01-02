import 'package:material_ui/material_ui.dart';

/// How wide a sheet is on a tablet and a Mac: as wide as the column every list has there.
const sheetWidth = 640.0;

/// What is seen of the screen over the tallest sheet, besides the clock's row of a phone.
const overSheet = 24.0;

/// A sheet that comes up from the foot of the screen over what was tapped: a short list to pick from, or what there
/// is to know of one thing (docs/one-look.md, "A sheet from the foot of the screen").
///
/// It is as wide as a phone, and on a tablet and a Mac [width], however short its words are, and what is in it
/// begins at its left edge. It is as tall as what is in it, but leaves a strip of the screen over it, where a tap
/// closes it: what [builder] gives scrolls by itself, for a phone held sideways and for large letters.
Future<T?> showSheet<T>(BuildContext context, {required WidgetBuilder builder, double width = sheetWidth}) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true, // as tall as what is in it, and not half the window at the most
      useSafeArea: true,
      constraints: BoxConstraints(minWidth: width, maxWidth: width), // (a phone has less, and gives it all)
      builder: (_) => LayoutBuilder(
        builder: (context, room) => ConstrainedBox(
          constraints: BoxConstraints(minWidth: double.infinity, maxHeight: room.maxHeight - overSheet),
          child: builder(context),
        ),
      ),
    );
