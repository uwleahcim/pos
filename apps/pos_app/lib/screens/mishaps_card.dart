import 'package:material_ui/material_ui.dart';

import '../clock.dart';
import '../mishaps.dart';
import 'expressive.dart';
import 'row_with_button.dart';
import 'unbroken_text.dart';

/// Settings › What went wrong: what the app could not do on this device since it started and nobody
/// wrote for ([Mishaps]), newest first. For whoever looks after the system: the staff are told on the screen
/// it happened on. Laid out as the Smoothness card beside it.
class MishapsCard extends StatelessWidget {
  const MishapsCard({super.key, required this.mishaps});

  final Mishaps mishaps;

  String _summary() {
    final since = timeWords(mishaps.since);
    final count = mishaps.kept.length;
    if (count == 0) return 'Nothing since $since';
    return '$count ${count == 1 ? 'thing' : 'things'} since $since';
  }

  static String _line(Mishap mishap) =>
      '${timeWords(mishap.at, seconds: true)}  '
      '${mishap.where}${mishap.times > 1 ? ', ${mishap.times} times' : ''}: ${mishap.what}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: mishaps,
    builder: (context, _) {
      final theme = Theme.of(context);
      final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      final kept = mishaps.kept;
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RowWithButton(
              leading: const Icon(Icons.report_gmailerrorred_outlined),
              title: const Text('What went wrong'),
              says: UnbrokenText(_summary(), key: const ValueKey('mishaps-line')),
              button: 'Start over',
              buttonKey: const ValueKey('mishaps-reset'),
              onPressed: mishaps.clear,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ExpressiveCardGroup.side),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'What the app could not do on this device and went on from. Each kind is listed once, '
                    'with when it last happened. Worth a picture for whoever looks after the system.',
                    style: small,
                  ),
                  for (final (index, mishap) in kept.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: UnbrokenText(
                        _line(mishap),
                        key: ValueKey('mishap:$index'),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: small?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
