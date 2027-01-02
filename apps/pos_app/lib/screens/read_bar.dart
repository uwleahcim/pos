import 'package:material_ui/material_ui.dart';

import 'bar_note.dart';
import 'not_read.dart';

/// The bar of a page that is read as it opens and when somebody asks for it: its [title], the buttons it has of
/// its own ([first]), and **Read again** ([onRead]).
///
/// [failed] is why the last read came to nothing while the page still shows what was read before. Nobody loses the
/// page they were reading to a press on a bad stretch of Wi-Fi: it stays up, the bar turns the colour of trouble
/// and says why (docs/one-look.md, "What is on the screen stays when it cannot be read again"), and the page is
/// read by itself once a hub gives it, as a place that was never filled is ([AsksAgain]).
///
/// The keys of the button and of what the bar says are `<prefix>-refresh` and `<prefix>-behind`. [news]: something
/// was changed since elsewhere, which is a mark on the button, and what its [tip] says then. The mark lies over the
/// button and takes no room, so nothing moves for it; it has the colour of a count, not of trouble.
AppBar readBar(
  BuildContext context,
  String title, {
  required String prefix,
  required Unread? failed,
  required VoidCallback? onRead,
  List<Widget> first = const [],
  bool? news,
  String tip = 'Read again',
}) {
  const sign = Icon(Icons.refresh);
  return AppBar(
    backgroundColor: awayBarColor(context, away: failed != null),
    title: AsksAgain(
      onAgain: failed == null ? null : onRead,
      lost: failed?.lost ?? false,
      child: failedTitle(title, failed?.why, noteKey: ValueKey('$prefix-behind')),
    ),
    actions: [
      ...first,
      IconButton(
        key: ValueKey('$prefix-refresh'),
        tooltip: tip,
        onPressed: onRead,
        icon: news == null
            ? sign
            : Badge(
                key: ValueKey('$prefix-news'),
                isLabelVisible: news,
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: sign,
              ),
      ),
    ],
  );
}
