import 'package:material_ui/material_ui.dart';

import 'report_cards.dart' show ReportPage;

/// A list to read and work in (the notes for the shift, the manager's log, the contests) on a wide screen:
/// never wider than a line of words reads well, in the middle of the screen, as a report's one column is
/// (docs/one-look.md, "A list to read keeps to a column"). On a phone it is the whole width, as it was.
///
/// The button under such a list ([ReadingColumn.foot]) keeps to the same column, so that it ends where the
/// cards over it end.
class ReadingColumn extends StatelessWidget {
  const ReadingColumn({super.key, required this.child, this.width = atMost});

  final Widget child;

  /// How wide the column is at the most.
  final double width;

  /// As wide as one column of a report ([ReportPage.columnAtMost]).
  static const atMost = ReportPage.columnAtMost;

  /// The one button under a list in a [ReadingColumn] [width] wide, in the screen's bottom bar: it ends 16
  /// in from the column's edges, as a button at the bottom of a phone ends 16 in from the screen's.
  static Widget foot({required Widget button, double width = atMost}) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width - 32),
          child: SizedBox(width: double.infinity, child: button),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: child,
    ),
  );
}
