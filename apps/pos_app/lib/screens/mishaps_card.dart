import 'package:material_ui/material_ui.dart';

import '../mishaps.dart';

/// Settings › What went wrong: what the app could not do on this device since it started and nobody
/// wrote for ([Mishaps]), newest first. For whoever looks after the system: the staff are told on the screen
/// it happened on. Laid out as the Smoothness card beside it.
class MishapsCard extends StatelessWidget {
  const MishapsCard({super.key, required this.mishaps});

  final Mishaps mishaps;

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _clock(DateTime at, {bool seconds = false}) =>
      '${_two(at.hour)}:${_two(at.minute)}${seconds ? ':${_two(at.second)}' : ''}';

  String _summary() {
    final since = _clock(mishaps.since);
    final count = mishaps.kept.length;
    if (count == 0) return 'Nothing since $since';
    return '$count ${count == 1 ? 'thing' : 'things'} since $since';
  }

  static String _line(Mishap mishap) =>
      '${_clock(mishap.at, seconds: true)}  '
      '${mishap.where}${mishap.times > 1 ? ', ${mishap.times} times' : ''}: ${mishap.what}';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: mishaps,
    builder: (context, _) {
      final theme = Theme.of(context);
      final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      final kept = mishaps.kept;
      return Card(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: const Icon(Icons.report_gmailerrorred_outlined),
                title: const Text('What went wrong'),
                subtitle: Text(_summary(), key: const ValueKey('mishaps-line')),
                trailing: TextButton(
                  key: const ValueKey('mishaps-reset'),
                  onPressed: mishaps.clear,
                  child: const Text('Start over'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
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
                        child: Text(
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
        ),
      );
    },
  );
}
