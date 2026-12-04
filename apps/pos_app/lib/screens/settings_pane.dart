import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'compact.dart';

/// One section in a Material 3 two-pane settings or operations screen.
@immutable
class SettingsCategory {
  const SettingsCategory({required this.id, required this.label, required this.icon, required this.anchor});

  final String id;
  final String label;
  final IconData icon;
  final GlobalKey anchor;
}

/// Material 3 tonal section header that names a coherent group of settings cards and anchors [SettingsCategory]
/// navigation in [SettingsTwoPane].
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({super.key, required this.title, required this.icon, this.subtitle, this.first = false});

  final String title;
  final IconData icon;
  final String? subtitle;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 0 : 14, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Adaptive Material 3 container for settings and operations screens: a centered `680dp` single column on
/// phones and portrait tablets (`< 840dp`), and a `1120dp` two-pane layout with a sticky left category rail
/// on landscape tablets and Macs (`>= 840dp`).
///
/// The left rail uses a non-scrolling [Column] (scaled down only on unusually short viewports) rather than a
/// nested [Scrollable] or [ListTile], so tests and helpers that inspect the screen's primary [Scrollable] or
/// setting [ListTile]s always see the content pane alone.
class SettingsTwoPane extends StatefulWidget {
  const SettingsTwoPane({super.key, required this.categories, required this.child, this.hideRail = false});

  final List<SettingsCategory> categories;
  final Widget child;
  final bool hideRail;

  @override
  State<SettingsTwoPane> createState() => _SettingsTwoPaneState();
}

class _SettingsTwoPaneState extends State<SettingsTwoPane> {
  String? _activeId;

  String? get _effectiveActive {
    final cats = widget.categories;
    if (cats.isEmpty) return null;
    if (_activeId != null && cats.any((c) => c.id == _activeId)) return _activeId;
    return cats.first.id;
  }

  void _syncActiveFromScroll() {
    if (!mounted || widget.categories.length < 2) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final paneTop = box.localToGlobal(Offset.zero).dy;
    String? best;
    for (final cat in widget.categories) {
      final ctx = cat.anchor.currentContext;
      if (ctx == null) continue;
      final render = ctx.findRenderObject();
      if (render is! RenderBox || !render.hasSize || !render.attached) continue;
      final dy = render.localToGlobal(Offset.zero).dy - paneTop;
      if (dy <= 96) {
        best = cat.id;
      } else {
        best ??= cat.id;
        break;
      }
    }
    if (best != null && best != _activeId) {
      setState(() => _activeId = best);
    }
  }

  Future<void> _jumpTo(SettingsCategory category) async {
    setState(() => _activeId = category.id);
    final ctx = category.anchor.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: 0.02,
    );
  }

  @override
  Widget build(BuildContext context) {
    final twoPane = expandedOrUp(context) && !widget.hideRail && widget.categories.length >= 2;
    if (!twoPane) {
      return Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: widget.child),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = _effectiveActive;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 244,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 220,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final category in widget.categories) ...[
                            _CategoryRailPill(
                              key: ValueKey('settings-nav:${category.id}'),
                              category: category,
                              selected: category.id == active,
                              scheme: scheme,
                              theme: theme,
                              onTap: () => unawaited(_jumpTo(category)),
                            ),
                            const SizedBox(height: 4),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (_) {
                  _syncActiveFromScroll();
                  return false;
                },
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRailPill extends StatelessWidget {
  const _CategoryRailPill({
    super.key,
    required this.category,
    required this.selected,
    required this.scheme,
    required this.theme,
    required this.onTap,
  });

  final SettingsCategory category;
  final bool selected;
  final ColorScheme scheme;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? scheme.secondaryContainer : Colors.transparent;
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(category.icon, size: 20, color: fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
