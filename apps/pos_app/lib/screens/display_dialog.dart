import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../dish_names.dart';
import '../session.dart';
import '../setting_search.dart';
import '../settings.dart';
import 'compact.dart';
import 'expressive.dart';
import 'spotlight.dart';
import 'theme.dart';

/// A staff member's own text size, contrast, floor-map focus, and which name of a dish they read (English or
/// Chinese: docs/dish-names.md), paired with this terminal's Material 3 Expressive color palette.
class DisplayDialog extends StatelessWidget {
  const DisplayDialog({super.key, required this.session, this.settings, this.spot});

  final Session session;
  final Settings? settings;
  final Spot? spot;

  /// The offered size nearest to what is stored (another app may have saved a size in between).
  static double closest(double scale) {
    var best = DisplayPrefs.textScales.first.$1;
    for (final (offered, _) in DisplayPrefs.textScales) {
      if ((offered - scale).abs() < (best - scale).abs()) best = offered;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[session, ?settings];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final prefs = session.prefs;
        Future<void> save(DisplayPrefs next) async {
          final problem = await session.savePrefs(next);
          if (problem != null && context.mounted) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text('Applied on this screen, but not saved for your other devices: $problem')),
            );
          }
        }

        final content = SizedBox(
          width: adaptiveDialogWidth(context, compactWidth: 380, mediumWidth: 480, expandedWidth: 520),
          // a small phone with large text scrolls to the last of them
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (settings != null) ...[
                  Container(
                    key: const ValueKey('display:theme'),
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(24)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.palette_outlined, size: 18, color: scheme.primary),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Color theme', style: theme.textTheme.titleSmall)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            for (final MapEntry(key: id, value: name) in Settings.paletteChoices.entries)
                              _PaletteSwatch(
                                key: ValueKey('theme-palette:$id'),
                                label: name,
                                color: PosTheme.swatchOf(id),
                                selected: settings!.themePalette == id,
                                onTap: () => unawaited(settings!.saveThemePalette(id)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Container(
                  key: const ValueKey('display:text-size'),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(24)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Text size', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final (scale, name) in DisplayPrefs.textScales)
                            ChoiceChip(
                              key: ValueKey('text-scale:$scale'),
                              label: Text(name),
                              selected: closest(prefs.textScale) == scale,
                              onSelected: (_) => save(prefs.copyWith(textScale: scale)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ExpressiveCardGroup(
                  color: scheme.surfaceContainer,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('high-contrast'),
                      title: const Text('High contrast'),
                      subtitle: const Text('Black on white and stronger lines'),
                      value: prefs.highContrast,
                      onChanged: (on) => save(prefs.copyWith(highContrast: on)),
                    ),
                    SwitchListTile(
                      key: const ValueKey('my-tables'),
                      title: const Text('Highlight my tables on the floor map'),
                      subtitle: const Text('Keep your own tables bright and fade other servers'),
                      value: prefs.myTables,
                      onChanged: (on) => save(prefs.copyWith(myTables: on)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('display:dish-names'),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(24)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Dish names', style: theme.textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final (code, name) in const [(englishNames, 'English'), (chineseNames, '中文')])
                            ChoiceChip(
                              key: ValueKey('dish-names:$code'),
                              label: Text(name),
                              selected: readsChinese(prefs.locale) == (code == chineseNames),
                              onSelected: (_) => save(prefs.copyWith(locale: code)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'On the menu and on the check. Bills and kitchen tickets do not change.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Your text size, contrast, floor highlight, and dish language follow you to any screen you sign in on.',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        );

        return AlertDialog(
          title: const Text('Display & theme'),
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          content: spot == null ? content : Spotlight(spot: spot, child: content),
          actions: [FilledButton.tonal(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
        );
      },
    );
  }
}

/// Morphing M3 Expressive palette swatch: rests as a soft circle and morphs into an 8-lobed `cookie8` polygon
/// with a checkmark when selected.
class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shape = MorphPolygonBorder(
      selected ? ExpressiveShape.cookie8 : ExpressiveShape.circle,
      side: BorderSide(color: selected ? scheme.onSurface : Colors.transparent, width: selected ? 2.0 : 0.0),
    );
    return PressableScale(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: PosMotion.fastDuration,
                curve: PosMotion.fastSpatial,
                width: 44,
                height: 44,
                decoration: ShapeDecoration(color: color, shape: shape),
                alignment: Alignment.center,
                child: selected ? const Icon(Icons.check_rounded, color: Colors.white, size: 22) : null,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
