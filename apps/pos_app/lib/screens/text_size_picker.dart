import 'package:material_ui/material_ui.dart';

import '../print_sizes.dart';

/// How big a line of a paper is printed: a slider over the steps of the scale, and Tall and Wide, which
/// stretch whichever step is picked. (The owner, 2026-12-04: "Allow more sizes on a slider along with tall
/// and wide modifier".)
///
/// The slider is the app's slider as the address list has it (Location, Address list: "Nearby first"), with
/// the step that is picked named at the right of its title and the stops numbered under it. Tall and Wide
/// are buttons as Bold and White on black are under them: highlighted when on. Nothing here changes its
/// size as it is used, so what is under it stays where it is.
class TextSizePicker extends StatelessWidget {
  const TextSizePicker({
    super.key,
    required this.id,
    required this.size,
    required this.places,
    required this.onChanged,
    this.what = 'size',
    this.title = 'Size',
    this.tall = true,
    this.wide = true,
  });

  /// Whose size it is: the end of every key in here (`size-slider:<id>`, `size-says:<id>`, `size-tall:<id>`,
  /// `size-wide:<id>`).
  final String id;

  /// The word of the size picked now (`large`, `size7-wide`). One that is no size is shown as normal.
  final String size;

  /// The places of [textSteps] the slider stops at, smallest first: the ones the hub prints.
  final List<int> places;

  /// The word of the size picked.
  final ValueChanged<String> onChanged;

  /// What the keys start with: `size`, or `mod-size` for the choices under a dish.
  final String what;
  final String title;

  /// Whether the hub makes a line tall, and wide.
  final bool tall;
  final bool wide;

  static const _trackSide = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final picked = TextSize.parse(size);
    final now = picked ?? const TextSize();
    // A step the hub does not list (or a word that is no size) stands at the nearest stop below it.
    var at = places.lastIndexWhere((place) => place <= now.place);
    if (at < 0) at = 0;
    final last = (places.length - 1).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One line whatever is picked: the title gives way before the row grows a second line, which would
        // move the slider under the finger that is on it.
        Row(
          children: [
            Expanded(
              child: Text(title, style: theme.textTheme.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text(
              picked == null ? size : textSteps[places[at]].label,
              key: ValueKey('$what-says:$id'),
              style: theme.textTheme.labelLarge,
              maxLines: 1,
              softWrap: false,
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context)
              .copyWith(overlayShape: const RoundSliderOverlayShape(overlayRadius: _trackSide)),
          child: Slider(
            key: ValueKey('$what-slider:$id'),
            value: at.toDouble(),
            max: last,
            divisions: places.length - 1,
            label: textSteps[places[at]].label,
            semanticFormatterCallback: (to) => textSteps[places[to.round()]].label,
            onChanged: (to) => onChanged(now.copyWith(place: places[to.round()]).word),
          ),
        ),
        _scale(context, last),
        if (tall || wide) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (tall)
                FilterChip(
                  key: ValueKey('$what-tall:$id'),
                  label: const Text('Tall'),
                  selected: now.tall,
                  onSelected: (on) => onChanged(now.copyWith(tall: on).word),
                ),
              if (wide)
                FilterChip(
                  key: ValueKey('$what-wide:$id'),
                  label: const Text('Wide'),
                  selected: now.wide,
                  onSelected: (on) => onChanged(now.copyWith(wide: on).word),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// The slider's scale: each stop's number under it, 1 the smallest.
  Widget _scale(BuildContext context, double last) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final high = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 11) * 1.4;
    const mark = 28.0;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final track = box.maxWidth - 2 * _trackSide;
          return SizedBox(
            height: high,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var stop = 0; stop < places.length; stop++)
                  Positioned(
                    left: _trackSide + track * stop / last - mark / 2,
                    width: mark,
                    top: 0,
                    child: Text(
                      '${places[stop] + 1}',
                      key: ValueKey('$what-mark:$id:${places[stop] + 1}'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      style: style,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
