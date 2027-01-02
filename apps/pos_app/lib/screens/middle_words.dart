import 'package:material_ui/material_ui.dart';

/// A few words in the middle of an empty place, under a sign of what would be there: a list with nothing
/// in it, a pane beside a list while nothing is picked in the list, a screen the hub could not fill
/// (docs/one-look.md, "An empty place says so in its middle"). Where there is a way out of it (the hub is
/// asked again, the search is let go) its button stands [under] the words.
class MiddleWords extends StatelessWidget {
  const MiddleWords({super.key, required this.icon, required this.words, this.wordsKey, this.under, this.snug = false});

  final IconData icon;
  final String words;

  /// The key of the words themselves, where something reads them by it.
  final Key? wordsKey;

  /// The way out of the empty place: one button.
  final Widget? under;

  /// As tall as what it says, and no taller: in a dialog, which takes its height from what is in it. A
  /// screen or a pane has its height already, and the words stand in the middle of it.
  final bool snug;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      heightFactor: snug ? 1 : null,
      // (it stands still in the middle, and scrolls where the place is lower than the words: a small phone with
      // large type, a keyboard that is up)
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              words,
              key: wordsKey,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (under case final button?) ...[const SizedBox(height: 12), button],
          ],
        ),
      ),
    );
  }
}
