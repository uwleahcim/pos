import 'package:material_ui/material_ui.dart';

import '../clock.dart';
import '../frames.dart';
import 'expressive.dart';
import 'row_with_button.dart';
import 'unbroken_text.dart';

/// Settings › Smoothness: how many frames this device drew late since the app started, and the latest of
/// them with where their time went ([FrameWatch]). The way to see what a tablet or a phone struggles with:
/// start over, do what feels slow, come back here.
class SmoothnessCard extends StatelessWidget {
  const SmoothnessCard({super.key, required this.frames});

  final FrameWatch frames;

  static String _count(int n) {
    final digits = n.toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  String _summary() {
    final since = timeWords(frames.since);
    if (frames.frames == 0) return 'No frames counted since $since';
    final drawn = '${_count(frames.frames)} ${frames.frames == 1 ? 'frame' : 'frames'} since $since';
    if (frames.late == 0) return '$drawn, none late. The slowest took ${millis(frames.worst)}.';
    final share = (frames.frames / frames.late).round();
    return '$drawn, ${_count(frames.late)} late${share > 1 ? ' (1 in ${_count(share)})' : ''}. '
        'The slowest took ${millis(frames.worst)}.';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: frames,
    builder: (context, _) {
      final theme = Theme.of(context);
      final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RowWithButton(
              leading: const Icon(Icons.speed_outlined),
              title: const Text('Smoothness'),
              says: UnbrokenText(_summary(), key: const ValueKey('smoothness-line')),
              button: 'Start over',
              buttonKey: const ValueKey('smoothness-reset'),
              onPressed: frames.reset,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ExpressiveCardGroup.side),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'At 60 frames a second a frame has ${millis(FrameWatch.budget)}. One that takes longer is late, '
                    'and the screen stutters. To see what is slow on this device: Start over, do it, and look here.',
                    style: small,
                  ),
                  for (final frame in frames.latest)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: UnbrokenText(
                        '${timeWords(frame.at, seconds: true)}  '
                        '${millis(frame.build)} building the screen, ${millis(frame.paint)} painting',
                        key: ValueKey('late-frame:${frames.latest.indexOf(frame)}'),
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
