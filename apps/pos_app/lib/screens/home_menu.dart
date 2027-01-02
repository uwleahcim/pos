import 'package:material_ui/material_ui.dart';

import 'bar_note.dart';
import 'compact.dart';
import 'expressive.dart';
import 'home_bar.dart';
import 'sheet.dart';
import 'theme.dart';

/// The menu behind **More** on the home screen (docs/home-screen.md): who is signed in with **Sign out**
/// beside them, and under that every way out of the screen as a tile, in its group. On a phone it comes up
/// from the bottom, where the thumb is; on a tablet or a Mac it opens under the button, at the top right.
///
/// It answers what was tapped (an entry's own action, or [onSignOut]) once it is closed, for the screen
/// underneath to do; null when it was closed with nothing tapped.
Future<VoidCallback?> showHomeMenu(
  BuildContext context, {
  required String name,
  required String role,
  required String device,
  required List<HomeEntry> entries,
  required VoidCallback onSignOut,
}) {
  Widget menu(BuildContext context) =>
      HomeMenu(name: name, role: role, device: device, entries: entries, onSignOut: onSignOut);
  if (compact(context)) {
    return showSheet<VoidCallback>(
      context,
      builder: (context) =>
          SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), child: menu(context)),
    );
  }
  return showGeneralDialog<VoidCallback>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'More',
    barrierColor: Colors.black38,
    transitionDuration: PosMotion.fastDuration,
    pageBuilder: (context, _, _) {
      final scheme = Theme.of(context).colorScheme;
      return SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Material(
              key: const ValueKey('home-menu'),
              color: scheme.surfaceContainerLowest,
              elevation: 10,
              shadowColor: Colors.black54,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
                side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 590),
                child: SingleChildScrollView(padding: const EdgeInsets.all(18), child: menu(context)),
              ),
            ),
          ),
        ),
      );
    },
    // it grows out of the corner its button is in with M3E spatial spring motion
    transitionBuilder: (context, animation, _, child) {
      final fade = CurvedAnimation(parent: animation, curve: PosMotion.effects, reverseCurve: Curves.easeInCubic);
      final scale = CurvedAnimation(parent: animation, curve: PosMotion.fastSpatial, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: fade,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(scale),
          alignment: Alignment.topRight,
          child: child,
        ),
      );
    },
  );
}

/// What the menu shows: the person, and the tiles by group. A group with nothing in it for the person
/// signed in takes no room.
class HomeMenu extends StatelessWidget {
  const HomeMenu({
    super.key,
    required this.name,
    required this.role,
    required this.device,
    required this.entries,
    required this.onSignOut,
  });

  final String name;
  final String role;
  final String device;
  final List<HomeEntry> entries;
  final VoidCallback onSignOut;

  /// The least a tile is wide before the menu gives each row one tile fewer, at ordinary type: the longest name
  /// that has a line under it ("Closed checks") stands whole beside its icon. Two of them stand side by side on
  /// a phone 360 wide.
  static const _tileWidth = 159.0;
  static const _spacing = 8.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final first = entries.firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(22)),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: ShapeDecoration(
                  color: scheme.primaryContainer,
                  shape: const MorphPolygonBorder(ExpressiveShape.cookie8),
                ),
                alignment: Alignment.center,
                child: Text(
                  name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                  textScaler: TextScaler.noScaling,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      [if (role.isNotEmpty) role, if (device.isNotEmpty) device].join(' · '),
                      key: const ValueKey('home-menu-who'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('home-menu-sign-out'),
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                  onPressed: () => Navigator.of(context).pop(onSignOut),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Sign out', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
        ),
        for (final section in HomeSection.values)
          if (entries.any((entry) => entry.section == section)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
              child: Text(
                section.label,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.3),
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                // As many across as the width takes; larger type takes fewer, so the words keep their room.
                final across = ((constraints.maxWidth + _spacing) / (_tileWidth * scale + _spacing)).floor().clamp(
                  1,
                  4,
                );
                final width = (constraints.maxWidth - _spacing * (across - 1)) / across;
                return Wrap(
                  spacing: _spacing,
                  runSpacing: _spacing,
                  children: [
                    for (final entry in entries)
                      if (entry.section == section)
                        SizedBox(
                          width: width,
                          child: HomeTile(
                            key: ValueKey('home-tile:${entry.id}'),
                            entry: entry,
                            // the keyboard starts on the first tile: arrows, Enter, and Escape to close
                            autofocus: identical(entry, first),
                            onTap: () => Navigator.of(context).pop(entry.onTap),
                          ),
                        ),
                  ],
                );
              },
            ),
          ],
      ],
    );
  }
}

/// A tile of the menu: the entry's icon in an expressive morphing polygon badge with its count on the
/// corner, its name, and under the name what is going on behind it. A switch that is on morphs its tile
/// corners and fills in primary container ink.
class HomeTile extends StatefulWidget {
  const HomeTile({super.key, required this.entry, required this.onTap, this.autofocus = false});

  final HomeEntry entry;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<HomeTile> createState() => _HomeTileState();
}

class _HomeTileState extends State<HomeTile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pos = PosColors.of(context);
    final on = entry.on;
    final (tint, ink) = on
        ? (scheme.primary, scheme.onPrimary)
        : switch (entry.section) {
            HomeSection.service => (scheme.primaryContainer, scheme.onPrimaryContainer),
            HomeSection.shift => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
            HomeSection.manage => (pos.fired, pos.firedText),
            HomeSection.device => (scheme.secondaryContainer, scheme.onSecondaryContainer),
          };
    final note = entry.note;
    final (countFill, countInk) = levelColors(context, entry.level);
    final radius = BorderRadius.circular(_down || on ? 12 : 20);
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) {
        if (_down) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (_down) setState(() => _down = false);
      },
      child: PressableScale(
        pressedScale: 0.97,
        child: AnimatedContainer(
          duration: PosMotion.fastDuration,
          curve: PosMotion.fastSpatial,
          decoration: BoxDecoration(
            color: on ? scheme.primaryContainer : scheme.surfaceContainerLow,
            borderRadius: radius,
            border: Border.all(
              color: on ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.45),
              width: on ? 1.6 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              autofocus: widget.autofocus,
              onTap: widget.onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AnimatedContainer(
                            duration: PosMotion.fastDuration,
                            curve: PosMotion.fastSpatial,
                            width: 38,
                            height: 38,
                            decoration: ShapeDecoration(
                              color: tint,
                              shape: MorphPolygonBorder(on ? ExpressiveShape.cookie8 : ExpressiveShape.squircle),
                            ),
                            child: Icon(entry.icon, size: 21, color: ink),
                          ),
                          // A count is as wide as its figures, and ends where one figure does: a badge given its
                          // icon as a child grows the other way, and "10" lay on the first letter of the name.
                          if (entry.count > 0 || entry.attention)
                            PositionedDirectional(
                              top: entry.count > 0 ? -4 : 0,
                              end: entry.count > 0 ? -4 : 0,
                              child: Badge(
                                key: entry.count > 0 ? ValueKey('home-count:${entry.id}:${entry.level.name}') : null,
                                label: entry.count > 0 ? Text(entry.count > 99 ? '99+' : '${entry.count}') : null,
                                smallSize: 10,
                                backgroundColor: entry.count > 0 ? countFill : scheme.error,
                                textColor: countInk,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.label,
                              maxLines: note == null ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: on ? scheme.onPrimaryContainer : scheme.onSurface,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            if (note != null)
                              LayoutBuilder(
                                builder: (context, box) {
                                  final small = DefaultTextStyle.of(context).style.merge(
                                    theme.textTheme.bodySmall?.copyWith(
                                      color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                                      height: 1.25,
                                    ),
                                  );
                                  return Text(
                                    firstThatFits(context, [note, ...entry.briefer], small, box.maxWidth),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: small,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
