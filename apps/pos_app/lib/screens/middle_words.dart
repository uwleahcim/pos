import 'package:material_ui/material_ui.dart';

/// A few words in the middle of an empty place, under a sign of what would be there: a list with nothing
/// in it, a pane beside a list while nothing is picked in the list (docs/one-look.md, "An empty place says
/// so in its middle").
class MiddleWords extends StatelessWidget {
  const MiddleWords({super.key, required this.icon, required this.words});

  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              words,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
