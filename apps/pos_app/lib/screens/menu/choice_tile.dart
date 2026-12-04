part of '../menu_panel.dart';

/// What heads a size's button: "Size", with how many are left where someone is counting that size.
String sizeLabel(VariantOffer v) => v.available && v.left != null ? 'Size · ${v.left} left' : 'Size';

/// A choice as a button of the menu's grid: the tray under the tiles and the item sheet show a dish's sizes
/// and choices with it, so a choice looks and taps like a category or a dish.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.groupLabel,
    required this.name,
    this.priceLabel,
    required this.available,
    required this.selected,
    this.dish = false,
    this.changed = false,
    required this.onTap,
    this.onLongPress,
    this.onRemove,
    this.focusNode,
  });

  /// The menu's own tile grid for a width: how many tiles across, and how wide and how tall each is.
  static ({int columns, double width, double height}) grid(double width) {
    final columns = (width / (_maxCrossAxisExtent + _gridSpacing)).ceil().clamp(1, 99);
    final tileWidth = (width - _gridSpacing * (columns - 1)) / columns;
    return (columns: columns, width: tileWidth, height: tileWidth / _childAspectRatio);
  }

  final String groupLabel;
  final String name;
  final String? priceLabel;
  final bool available;
  final bool selected;

  /// The choice is a dish of the menu: marked, since a hold opens it.
  final bool dish;

  /// That dish differs from how it comes (a choice on it changed, or it carries a note).
  final bool changed;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// One fewer of it, where the group takes several of the same choice: a minus in the corner.
  final VoidCallback? onRemove;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = !available
        ? scheme.surfaceContainerHighest
        : (selected ? scheme.primaryContainer : scheme.surfaceContainerLowest);
    final borderColor = !available
        ? scheme.outlineVariant.withValues(alpha: 0.5)
        : (selected ? scheme.primary : scheme.outlineVariant);
    final radius = BorderRadius.circular(selected ? 10 : 18);
    return PressableScale(
      enabled: available,
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: radius,
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            focusNode: focusNode,
            onTap: available ? onTap : null,
            onLongPress: available ? onLongPress : null,
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          groupLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: selected ? scheme.onPrimaryContainer : scheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!available || priceLabel != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: available ? scheme.secondaryContainer : scheme.errorContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            available ? priceLabel! : '86',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: available ? scheme.onSecondaryContainer : scheme.onErrorContainer,
                              fontWeight: FontWeight.w700,
                              fontFeatures: PosTheme.tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (dish)
                          Padding(
                            padding: const EdgeInsets.only(right: 4, top: 1),
                            child: Icon(
                              changed ? Icons.tune : Icons.restaurant_menu,
                              size: 14,
                              color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              decoration: available ? null : TextDecoration.lineThrough,
                              color: !available
                                  ? scheme.onSurfaceVariant
                                  : (selected ? scheme.onPrimaryContainer : scheme.onSurface),
                              fontWeight: selected ? FontWeight.w700 : null,
                              height: 1.15,
                            ),
                          ),
                        ),
                        if (onRemove != null)
                          Align(
                            alignment: Alignment.bottomRight,
                            child: IconButton(
                              tooltip: 'One fewer',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              icon: Icon(Icons.remove_circle_outline, size: 22, color: scheme.onPrimaryContainer),
                              onPressed: onRemove,
                            ),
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
    );
  }
}

/// Buttons laid out as the menu lays out its tiles: as many across as the width takes, each the tiles' shape.
/// It sizes itself, so it sits in a scrolling sheet.
class ChoiceGrid extends StatelessWidget {
  const ChoiceGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final grid = ChoiceTile.grid(constraints.maxWidth);
      return GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: grid.columns,
          mainAxisSpacing: _gridSpacing,
          crossAxisSpacing: _gridSpacing,
          mainAxisExtent: grid.height,
        ),
        children: children,
      );
    },
  );
}
