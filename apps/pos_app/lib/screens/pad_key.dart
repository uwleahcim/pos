import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'expressive.dart';
import 'theme.dart';

/// One key of a pad a PIN is tapped on. The sign-in's pad and the one in the box that asks for a PIN
/// (`pin_prompt.dart`) are both made of these, so a digit, C and the erase key look the same and answer a
/// finger the same wherever a PIN is tapped in: a digit is a filled pill, C and the erase key are outlined
/// ones (C in the red of taking everything back), and a key under a finger squares its corners and gives a
/// little.
///
/// A key is as big as the room its pad gives it, and what is written on it goes by how high that is: the
/// sign-in's keys are 62 high, the box's half that, because a keyboard has to fit over the box on a phone.
/// The pad says where its keys are; what a key looks like is said here alone.
class PadKey extends StatelessWidget {
  const PadKey({super.key, required this.label, required this.onTap});

  /// What the key is: a digit, 'C' for every digit back, '⌫' for one back (the names `pad_keys.dart` gives
  /// the keys of a keyboard too).
  final String label;

  /// Null while the pad takes no key: a PIN is being sent.
  final VoidCallback? onTap;

  /// The height of the lowest key a pad has, and of the highest: what is written on a key grows from the
  /// one to the other.
  static const low = 31.0, high = 62.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final digit = label != 'C' && label != '⌫';
    return PressableScale(
      enabled: onTap != null,
      pressedScale: 0.92,
      child: LayoutBuilder(
        builder: (context, room) {
          final height = room.hasBoundedHeight ? room.maxHeight : high;
          final t = ((height - low) / (high - low)).clamp(0.0, 1.0);
          // a pill at rest, squarer under a finger
          final shape = WidgetStateProperty.resolveWith<OutlinedBorder>(
            (states) => RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                states.contains(WidgetState.pressed) ? lerpDouble(8, 14, t)! : height / 2,
              ),
            ),
          );
          // the pad's room is the key's size: the button adds none of its own around what is written
          const noPadding = WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero);
          const anySize = WidgetStatePropertyAll(Size.zero);
          if (digit) {
            return FilledButton.tonal(
              style: ButtonStyle(
                padding: noPadding,
                minimumSize: anySize,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.pressed) ? scheme.primaryContainer : scheme.secondaryContainer,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.pressed) ? scheme.onPrimaryContainer : scheme.onSecondaryContainer,
                ),
                shape: shape,
                animationDuration: PosMotion.fastDuration,
              ),
              onPressed: onTap,
              child: Text(
                label,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: lerpDouble(14, 22, t),
                  fontWeight: FontWeight.w800,
                  color: scheme.onSecondaryContainer,
                  fontFeatures: PosTheme.tabular,
                ),
              ),
            );
          }
          final clears = label == 'C';
          return OutlinedButton(
            style: ButtonStyle(
              padding: noPadding,
              minimumSize: anySize,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: WidgetStatePropertyAll(
                clears ? scheme.errorContainer.withValues(alpha: 0.45) : scheme.surfaceContainerHigh,
              ),
              foregroundColor: WidgetStatePropertyAll(clears ? scheme.onErrorContainer : scheme.onSurfaceVariant),
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: clears ? scheme.error.withValues(alpha: 0.35) : scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              shape: shape,
              animationDuration: PosMotion.fastDuration,
            ),
            onPressed: onTap,
            // the erase key is drawn, as the app's other icons are: typed as a character it came from
            // whatever font the device had one in
            child: clears
                ? Text(
                    label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: lerpDouble(14, 16, t),
                      fontWeight: FontWeight.w700,
                      color: scheme.onErrorContainer,
                    ),
                  )
                : Icon(Icons.backspace_outlined, size: lerpDouble(18, 22, t), semanticLabel: 'Erase'),
          );
        },
      ),
    );
  }
}
