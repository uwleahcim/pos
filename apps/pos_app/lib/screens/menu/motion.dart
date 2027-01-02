part of '../menu_panel.dart';

/// The trays' motion: where each stands and where it is going ([_startTransition]), the grids steered while
/// they move, and what happens once they rest (the grids are the operator's again, and the tile that took
/// the focus meanwhile is brought into view).
mixin _MenuMotion on _MenuPanelCore, _MenuMenus {
  final _categoriesScroll = _CategoryScrollController();
  final _searchScroll = _CategoryScrollController();
  final _itemsScrolls = <String, _CategoryScrollController>{};
  late final _transition = AnimationController(vsync: this, duration: MenuPanel.transition, value: 1.0)
    ..addListener(_onTransitionTick)
    ..addStatusListener(_onTransitionStatus);

  double _fromSearchFactor = 1.0;
  double _currentSearchFactor = 1.0;
  double _fromCategoriesHeight = 0.0;
  double _currentCategoriesHeight = 0.0;
  double _fromItemsHeight = 0.0;
  double _currentItemsHeight = 0.0;
  double _fromRequiredHeight = 0.0;
  double _currentRequiredHeight = 0.0;
  FocusNode? _toShow; // the tile that took the focus while the trays moved: brought into view once they rest

  _CategoryScrollController _itemsScrollFor(String sectionId) =>
      _itemsScrolls.putIfAbsent(sectionId, _CategoryScrollController.new);

  void _onTransitionTick() {
    if (!mounted) return;
    setState(() {});
  }

  /// The grids are steered to computed offsets only while the trays animate. Once the last frame has landed,
  /// they are the operator's again: a later rebuild, a mouse wheel or a resize must not snap them back.
  void _onTransitionStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _transition.isAnimating) return;
      for (final scroll in [_categoriesScroll, _searchScroll, ..._itemsScrolls.values]) {
        scroll.endSync();
      }
      _show();
    });
  }

  /// Scrolls the tile that took the focus into view, if its grid shows only part of it, or none: a grid keeps
  /// tiles ready a little beyond what it shows, so a tile can be given the focus while it is out of view.
  /// [asked] is a tile the focus was sent to this moment, which has it only once the frame is over.
  void _show({bool asked = false}) {
    final node = _toShow;
    _toShow = null;
    final context = node?.context;
    if (node == null || context == null || !context.mounted || !(asked || node.hasPrimaryFocus) || _touched) return;
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(context, alignmentPolicy: policy));
    }
  }

  void _startTransition({required bool resetScroll, String? resetItemsSectionId}) {
    _fromSearchFactor = _currentSearchFactor;
    _fromCategoriesHeight = _currentCategoriesHeight;
    _fromItemsHeight = _currentItemsHeight;
    _fromRequiredHeight = _currentRequiredHeight;
    _categoriesScroll.captureStart(resetScroll: resetScroll);
    _searchScroll.captureStart(resetScroll: false);
    final here = _open.lastOrNull;
    if (here != null) {
      _itemsScrollFor(here.sectionId).captureStart(resetScroll: false);
    }
    if (resetItemsSectionId != null) {
      _itemsScrollFor(resetItemsSectionId).captureStart(resetScroll: true);
    }
    _transition.forward(from: 0.0);
  }
}

class _CategoryScrollController extends ScrollController {
  double Function(double viewportHeight)? desiredScrollForViewport;
  bool syncActive = false;
  double fromScrollOffset = 0.0;
  double fromViewportHeight = 0.0;

  /// Where the grid stood as what a search found took its place, for when it is back.
  double _stood = 0.0;

  void keepPlace() {
    if (hasClients) _stood = offset;
  }

  void captureStart({required bool resetScroll}) {
    if (resetScroll) {
      _stood = 0.0;
      fromScrollOffset = 0.0;
      fromViewportHeight = 0.0;
    } else {
      fromScrollOffset = hasClients ? offset : _stood;
      fromViewportHeight = hasClients && position.haveDimensions ? position.viewportDimension : 0.0;
    }
    syncActive = true;
  }

  double syncViewport({
    required int totalTileCount,
    required int selectedTileIndex,
    required int crossAxisCount,
    required double tileHeight,
    required double gridPadding,
    required double gridSpacing,
    required double currentViewportHeight,
    required double targetViewportHeight,
    required double progress,
  }) {
    if (!syncActive) {
      desiredScrollForViewport = null;
      return 0.0;
    }
    final totalRows = (totalTileCount / crossAxisCount).ceil();
    final totalContentHeight = totalRows <= 0
        ? 0.0
        : gridPadding * 2 + totalRows * tileHeight + (totalRows - 1) * gridSpacing;
    final targetMaxScroll = math.max(0.0, totalContentHeight - targetViewportHeight);
    var targetScroll = fromScrollOffset.clamp(0.0, targetMaxScroll);
    double? rowTop;
    double? rowBottom;
    if (selectedTileIndex >= 0 && selectedTileIndex < totalTileCount) {
      final row = selectedTileIndex ~/ crossAxisCount;
      rowTop = row * (tileHeight + gridSpacing);
      rowBottom = rowTop + tileHeight + gridPadding * 2;
      if (rowBottom > targetScroll + targetViewportHeight) {
        targetScroll = rowBottom - targetViewportHeight;
      }
      if (rowTop < targetScroll) {
        targetScroll = rowTop;
      }
      targetScroll = targetScroll.clamp(0.0, targetMaxScroll);
    }
    final startBottomVisible =
        fromViewportHeight <= 0 || (rowBottom != null && rowBottom <= fromScrollOffset + fromViewportHeight + 1.0);
    final startTopVisible = rowTop != null && rowTop >= fromScrollOffset - 1.0;

    double desiredForViewport(double viewportHeight) {
      var desired = ui.lerpDouble(fromScrollOffset, targetScroll, progress)!;
      if (rowBottom != null && (startBottomVisible || progress >= 1.0) && rowBottom > desired + viewportHeight) {
        desired = rowBottom - viewportHeight;
      }
      if (rowTop != null && (startTopVisible || progress >= 1.0) && rowTop < desired) {
        desired = rowTop;
      }
      return math.max(0.0, desired);
    }

    desiredScrollForViewport = desiredForViewport;
    final currentDesired = desiredForViewport(currentViewportHeight);
    if (currentDesired > 0) {
      return math.max(0.0, currentViewportHeight + currentDesired - totalContentHeight);
    }
    return 0.0;
  }

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) {
    return _CategoryScrollPosition(
      controller: this,
      physics: physics,
      context: context,
      initialPixels: _stood,
      oldPosition: oldPosition,
    );
  }

  void syncToDesired() {
    if (!hasClients) return;
    final pos = position;
    if (pos is _CategoryScrollPosition) {
      pos.syncToDesired();
    }
  }

  /// Lands the final offset, then stops steering: later rebuilds and dimension changes leave the scroll alone.
  void endSync() {
    syncToDesired();
    syncActive = false;
    desiredScrollForViewport = null;
  }
}

class _CategoryScrollPosition extends ScrollPositionWithSingleContext {
  _CategoryScrollPosition({
    required this.controller,
    required super.physics,
    required super.context,
    super.initialPixels,
    super.oldPosition,
  });

  final _CategoryScrollController controller;

  @override
  void applyUserOffset(double delta) {
    controller.syncActive = false;
    controller.desiredScrollForViewport = null;
    super.applyUserOffset(delta);
  }

  @override
  bool correctForNewDimensions(ScrollMetrics oldPosition, ScrollMetrics newPosition) {
    final desiredForViewport = controller.desiredScrollForViewport;
    if (desiredForViewport != null) {
      final desired = desiredForViewport(newPosition.viewportDimension)
          .clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent);
      if ((desired - pixels).abs() > 0.01) {
        correctPixels(desired);
        return false;
      }
      return true;
    }
    return super.correctForNewDimensions(oldPosition, newPosition);
  }

  void syncToDesired() {
    if (!hasPixels || !haveDimensions) return;
    final desiredForViewport = controller.desiredScrollForViewport;
    if (desiredForViewport == null) return;
    final desired = desiredForViewport(viewportDimension).clamp(minScrollExtent, maxScrollExtent);
    if ((desired - pixels).abs() > 0.5) {
      jumpTo(desired);
    }
  }
}
