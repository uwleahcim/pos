part of '../menu_panel.dart';

/// What heads a size's button: "Size", with how many are left where someone is counting that size.
String sizeLabel(VariantOffer v) => v.available && v.left != null ? 'Size · ${v.left} left' : 'Size';

/// A choice as a button of the menu's grid: the tray under the tiles and the item sheet show a dish's sizes
/// and choices with it, so a choice looks and taps like a category or a dish.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.groupLabel,
    this.briefer,
    required this.name,
    this.priceLabel,
    required this.available,
    required this.selected,
    this.counts = false,
    bool? taps,
    this.dish = false,
    this.changed = false,
    required this.onTap,
    this.onLongPress,
    this.onRemove,
    this.focusNode,
  }) : taps = taps ?? available;

  /// Between the tile's edge and its words.
  static const _inside = 10.0;

  /// The button that takes one off, and the sign in its middle.
  static const _fewer = 44.0;
  static const _fewerSign = 22.0;

  /// How tall a choice is in a grid of choices alone ([ChoiceGrid]), in type of the usual size: what heads it with
  /// its price, and its name on up to two lines. As tall as a dish's tile it was half empty.
  static const _alone = 78.0;

  /// The menu's own tile grid for a width: how many tiles across, and how wide and how tall each is.
  static ({int columns, double width, double height}) grid(double width) {
    final columns = (width / (_maxCrossAxisExtent + _gridSpacing)).ceil().clamp(1, 99);
    final tileWidth = (width - _gridSpacing * (columns - 1)) / columns;
    return (columns: columns, width: tileWidth, height: tileWidth / _childAspectRatio);
  }

  final String groupLabel;

  /// What heads it where there is no room for all of [groupLabel]: the dish it is asked of, "Kappa Maki".
  final String? briefer;
  final String name;
  final String? priceLabel;
  final bool available;
  final bool selected;

  /// Another tap on it takes one more of it. One that does not is turned by each tap: picked and taken off, or, where
  /// the dish comes with it, "Medium" and "No Medium", which are both picked. A double tap turns it once ([Turns]).
  final bool counts;

  /// A tap does something: on every button that can be sold, and on one that is sold out where that is so (one
  /// picked before it was comes off, and "No" goes on one).
  final bool taps;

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
  Widget build(BuildContext context) => counts ? _tile(context) : Turns(child: _tile(context));

  Widget _tile(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // one that is picked is lit, and stays lit when it is sold out meanwhile: it is on the dish until it is taken off
    final bg = selected
        ? scheme.primaryContainer
        : (available ? scheme.surfaceContainerLowest : scheme.surfaceContainerHighest);
    final borderColor = selected
        ? scheme.primary
        : (available ? scheme.outlineVariant : scheme.outlineVariant.withValues(alpha: 0.5));
    final radius = BorderRadius.circular(selected ? 10 : 18);
    final heads = theme.textTheme.labelMedium!.copyWith(fontWeight: FontWeight.w700);
    return PressableScale(
      enabled: taps,
      child: AnimatedContainer(
        duration: PosMotion.fastDuration,
        curve: PosMotion.fastSpatial,
        decoration: BoxDecoration(color: bg, borderRadius: radius),
        // (drawn over the tile, so that its words stay where they are as it is picked)
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            selected: counts ? null : selected,
            child: InkWell(
              borderRadius: radius,
              focusNode: focusNode,
              onTap: taps ? onTap : null,
              onLongPress: onLongPress,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(_inside),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // (as tall without a price as with one in its pill: names side by side stand level)
                        ConstrainedBox(
                          constraints: BoxConstraints(minHeight: 3 + wordsSize(context, '0', heads).height),
                          child: Row(
                            children: [
                              Expanded(
                                child: OneLine(
                                  groupLabel,
                                  shorter: briefer,
                                  style: heads.copyWith(color: selected ? scheme.onPrimaryContainer : scheme.primary),
                                ),
                              ),
                              if (!available || priceLabel != null) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: available ? scheme.secondaryContainer : scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    available ? priceLabel! : '86',
                                    style: heads.copyWith(
                                      color: available ? scheme.onSecondaryContainer : scheme.onErrorContainer,
                                      fontFeatures: PosTheme.tabular,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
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
                                child: FewLines(
                                  name,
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
                              // the room of the sign that takes one off, which stands in the tile's corner: from
                              // the sign's left edge to the tile's, less what this row is padded by, and 4 between
                              if (onRemove != null) const SizedBox(width: (_fewer + _fewerSign) / 2 - _inside + 4),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // One fewer: as large as a finger needs and out to the tile's corner, so a finger that lands
                  // beside the sign does not add one more (docs/how-much-fits.md, "What a finger needs").
                  if (onRemove != null)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: IconButton(
                        tooltip: 'One fewer',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: _fewer, height: _fewer),
                        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        icon: Icon(Icons.remove_circle_outline, size: _fewerSign, color: scheme.onPrimaryContainer),
                        onPressed: onRemove,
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

/// Choices alone, in a box or a sheet: as many across as the menu has tiles at that width, and as tall as their
/// words (docs/how-much-fits.md, "A choice's tile is short in a box"). With larger type they are taller, and
/// fewer across where a tile would lose the room for its words. It sizes itself, so it sits in a scrolling sheet.
class ChoiceGrid extends StatelessWidget {
  const ChoiceGrid({super.key, required this.children});

  final List<Widget> children;

  /// How many stand side by side in [width], and how wide each is.
  static ({int columns, double width}) across(BuildContext context, double width) {
    final columns = ChoiceTile.grid(width / math.max(1, MediaQuery.textScalerOf(context).scale(1))).columns;
    return (columns: columns, width: (width - _gridSpacing * (columns - 1)) / columns);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GridView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: across(context, constraints.maxWidth).columns,
        mainAxisSpacing: _gridSpacing,
        crossAxisSpacing: _gridSpacing,
        mainAxisExtent: math.max(ChoiceTile._alone, MediaQuery.textScalerOf(context).scale(ChoiceTile._alone)),
      ),
      children: children,
    ),
  );
}
