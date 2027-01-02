import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'compact.dart';
import 'expressive.dart';
import 'one_line.dart';

/// One domain section in a Material 3 Expressive settings or operations screen.
@immutable
class SettingsCategory {
  const SettingsCategory({required this.id, required this.label, required this.icon, required this.anchor});

  final String id;
  final String label;
  final IconData icon;
  final GlobalKey anchor;
}

/// Material 3 Expressive section header: pairs a tonal [ExpressiveIconBadge] with emphasized typography and
/// optional supporting text, anchoring [SettingsCategory] navigation in [SettingsTwoPane].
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
      padding: EdgeInsets.fromLTRB(2, first ? 0 : 20, 4, 10),
      child: Row(
        crossAxisAlignment: subtitle == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          ExpressiveIconBadge(
            icon: icon,
            size: 36,
            iconSize: 19,
            shape: ExpressiveShape.squircle,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The name of a setting that is more than a row (buttons to pick from under it, say), with its sign: where a row has
/// them, and written as a row's is.
class SettingName extends StatelessWidget {
  const SettingName({super.key, required this.icon, required this.name});

  final IconData icon;
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary),
        const SizedBox(width: 16),
        Expanded(child: Text(name, style: theme.textTheme.bodyLarge)),
      ],
    );
  }
}

/// Wraps one category's widgets so [SettingsTwoPane] can isolate the active category when picked, while
/// rendering every category in full overview mode (`selectedId == null`) and keeping hidden sections mounted
/// offstage so cross-section search (`_readRows`) sees every setting.
class SettingsCategorySection extends StatelessWidget {
  const SettingsCategorySection({super.key, required this.id, required this.selectedId, required this.children});

  final String id;
  final String? selectedId;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final hidden = selectedId != null && selectedId != id;
    final isolated = selectedId == id;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    return Offstage(
      offstage: hidden,
      child: ExcludeFocus(
        excluding: hidden,
        child: isolated
            ? TweenAnimationBuilder<double>(
                key: ValueKey('isolated:$id'),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: PosMotion.fastDuration,
                curve: PosMotion.defaultSpatial,
                builder: (context, t, child) => Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.translate(offset: Offset(0, (1.0 - t) * 10.0), child: child),
                ),
                child: column,
              )
            : column,
      ),
    );
  }
}

/// Adaptive Material 3 Expressive container for settings and operations screens.
///
/// - On `>= 840dp` (tablets in landscape & Macs): renders a `1140dp` two-pane layout with a docked tonal left
///   category rail whose pills morph from `28dp` capsules into `16dp` squircles when active.
/// - On `< 840dp` (phones & portrait tablets): renders a horizontal M3E category chip bar at the top (placed
///   after [child] inside a [Stack] so [child]'s primary [Scrollable] always stays first in widget traversal).
/// - When [onSelectCategory] is supplied, tapping a category isolates just that section (tapping it again or
///   tapping `All` returns to the full overview).
class SettingsTwoPane extends StatefulWidget {
  const SettingsTwoPane({
    super.key,
    required this.categories,
    required this.child,
    this.hideRail = false,
    this.selectedCategory,
    this.onSelectCategory,
  });

  final List<SettingsCategory> categories;
  final Widget child;
  final bool hideRail;
  final String? selectedCategory;
  final ValueChanged<String?>? onSelectCategory;

  @override
  State<SettingsTwoPane> createState() => _SettingsTwoPaneState();
}

class _SettingsTwoPaneState extends State<SettingsTwoPane> {
  String? _scrollActiveId;

  /// The page is the same one beside the rail and without it: it stays where it was scrolled to as a search takes
  /// the rail away, and as the window gets too narrow for both.
  final _page = GlobalKey();

  String? get _effectiveActive {
    final cats = widget.categories;
    if (cats.isEmpty) return null;
    if (widget.onSelectCategory != null) return widget.selectedCategory;
    if (_scrollActiveId != null && cats.any((c) => c.id == _scrollActiveId)) return _scrollActiveId;
    return cats.first.id;
  }

  void _syncActiveFromScroll() {
    if (!mounted || widget.onSelectCategory != null || widget.categories.length < 2) return;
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
    if (best != null && best != _scrollActiveId) {
      setState(() => _scrollActiveId = best);
    }
  }

  Future<void> _selectOrJump(SettingsCategory category) async {
    final onSelect = widget.onSelectCategory;
    if (onSelect != null) {
      final next = widget.selectedCategory == category.id ? null : category.id;
      onSelect(next);
      return;
    }
    setState(() => _scrollActiveId = category.id);
    final ctx = category.anchor.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: PosMotion.defaultDuration,
      curve: PosMotion.defaultSpatial,
      alignment: 0.02,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final page = KeyedSubtree(key: _page, child: widget.child);
    final hasCategories = !widget.hideRail && widget.categories.length >= 2;
    final twoPane = expandedOrUp(context) && hasCategories;

    if (!twoPane) {
      final showStrip = hasCategories && widget.onSelectCategory != null;
      // The page is as tall as the room it is given, whatever is on it: a list that ends before the screen
      // does starts at the top all the same, and the chips stand where they stood whichever one is picked
      // (docs/nothing-shifts.md). A list that takes only the height of its rows (a `SingleChildScrollView`)
      // would otherwise be set in the middle of the screen with the chips over it.
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: SizedBox.expand(
            child: !showStrip
                ? page
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      // Primary content Scrollable stays first in tree order for test scroll helpers.
                      Padding(padding: const EdgeInsets.only(top: 52), child: page),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 52,
                        child: ColoredBox(
                          color: scheme.surface,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                            child: Row(
                              children: [
                                _MobileCategoryChip(
                                  key: const ValueKey('settings-chip:all'),
                                  label: 'All',
                                  icon: Icons.apps_rounded,
                                  selected: widget.selectedCategory == null,
                                  onTap: () => widget.onSelectCategory?.call(null),
                                ),
                                for (final cat in widget.categories) ...[
                                  const SizedBox(width: 6),
                                  _MobileCategoryChip(
                                    key: ValueKey('settings-chip:${cat.id}'),
                                    label: cat.label,
                                    icon: cat.icon,
                                    selected: widget.selectedCategory == cat.id,
                                    onTap: () => unawaited(_selectOrJump(cat)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      );
    }

    final active = _effectiveActive;
    final filterable = widget.onSelectCategory != null;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1160),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 256,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 212,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (filterable) ...[
                              _CategoryRailPill(
                                key: const ValueKey('settings-nav:all'),
                                label: 'All sections',
                                icon: Icons.apps_rounded,
                                selected: active == null,
                                scheme: scheme,
                                theme: theme,
                                onTap: () => widget.onSelectCategory?.call(null),
                              ),
                              const SizedBox(height: 4),
                            ],
                            for (final category in widget.categories) ...[
                              _CategoryRailPill(
                                key: ValueKey('settings-nav:${category.id}'),
                                label: category.label,
                                icon: category.icon,
                                selected: category.id == active,
                                scheme: scheme,
                                theme: theme,
                                onTap: () => unawaited(_selectOrJump(category)),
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
            ),
            Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (_) {
                  _syncActiveFromScroll();
                  return false;
                },
                child: page,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRailPill extends StatefulWidget {
  const _CategoryRailPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.scheme,
    required this.theme,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final ColorScheme scheme;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  State<_CategoryRailPill> createState() => _CategoryRailPillState();
}

class _CategoryRailPillState extends State<_CategoryRailPill> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final scheme = widget.scheme;
    final bg = selected ? scheme.primaryContainer : (_down ? scheme.surfaceContainerHigh : Colors.transparent);
    final fg = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    // M3 Expressive shape morph: stadium pill (28dp) at rest -> crisp 16dp squircle when selected or pressed!
    final radius = BorderRadius.circular(_down ? 12 : (selected ? 16 : 28));
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) {
        if (_down) setState(() => _down = false);
      },
      onPointerCancel: (_) {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(color: bg, borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            selected: selected,
            child: InkWell(
              borderRadius: radius,
              onTap: widget.onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(widget.icon, size: 20, color: fg),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OneLine(
                          widget.label,
                          style: widget.theme.textTheme.labelLarge?.copyWith(
                            color: fg,
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                          ),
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

class _MobileCategoryChip extends StatelessWidget {
  const _MobileCategoryChip({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(selected ? 12 : 22);
    final bg = selected ? scheme.primary : scheme.surfaceContainerLow;
    final fg = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return AnimatedContainer(
      duration: PosMotion.fastDuration,
      curve: PosMotion.fastSpatial,
      decoration: BoxDecoration(color: bg, borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
