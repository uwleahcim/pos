part of '../print_layouts_screen.dart';

/// Something that changes the shape of a row: one more column, the row out of its box, the box off.
typedef _Reshape = ({String key, String says, String inSettings, IconData icon, VoidCallback onPressed});

/// Whether there is room for such buttons beside a row's name. On a phone four of them left the name none, and a tap
/// in the middle of the row was one on a button: there they stand in what unfolds under it ([_ReshapeInSettings]).
bool _besideTheName(BuildContext context) => MediaQuery.sizeOf(context).width >= 440;

/// The button of [it] beside the row's name.
class _ReshapeButton extends StatelessWidget {
  const _ReshapeButton(this.it);

  final _Reshape it;

  @override
  Widget build(BuildContext context) => IconButton(
    key: ValueKey(it.key),
    tooltip: it.says,
    iconSize: 19,
    visualDensity: VisualDensity.compact,
    onPressed: it.onPressed,
    icon: Icon(it.icon),
  );
}

/// The buttons of [all] over a row's other settings.
class _ReshapeInSettings extends StatelessWidget {
  const _ReshapeInSettings(this.all);

  final List<_Reshape> all;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final it in all)
          ActionChip(
            key: ValueKey(it.key),
            avatar: Icon(it.icon, size: 16),
            label: Text(it.inSettings),
            onPressed: it.onPressed,
          ),
      ],
    ),
  );
}

/// What a row of columns or a box is called, and how it is set: in the longest words its head has room for. All of it
/// stands in the row's settings too.
class _RowName extends StatelessWidget {
  const _RowName({required this.names, required this.set, required this.enabled});

  /// The longest first, as the words of [set] are.
  final List<String> names;
  final List<String> set;

  final bool enabled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final theme = Theme.of(context);
      final name = theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: enabled ? null : theme.colorScheme.outline,
      );
      final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      Widget line(List<String> forms, TextStyle? style) => Text(
        firstThatFits(context, forms, style, box.maxWidth),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(names, name),
          line(enabled ? set : const ['Hidden'], small),
        ],
      );
    },
  );
}
