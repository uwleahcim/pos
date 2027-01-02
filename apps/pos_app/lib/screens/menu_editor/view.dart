part of '../menu_editor.dart';

/// What the menu editor draws: the bar with History, Reload, Check and Save, the list and the editor side
/// by side (or the page of every cost or of every price in their place), and the button for a new dish or
/// option group.
mixin _MenuEditorView
    on
        _MenuEditorCore,
        _MenuEditorLoading,
        _MenuEditorSaving,
        _MenuEditorHistory,
        _MenuEditorAdding,
        _MenuEditorList,
        _MenuEditorDetail {
  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final changes = catalog?.changes() ?? const <Map<String, dynamic>>[];
    final count = catalog?.countOf(changes) ?? 0;
    final costs = _costs && (catalog?.keepsCosts ?? false);
    final prices = _prices && !costs;
    final page = costs || prices; // a page of every size stands in the place of the lists and the editors
    final small = compact(context);
    final width = MediaQuery.sizeOf(context).width;
    final split = width >= 720;
    final hasDetail =
        catalog != null &&
        _selected != null &&
        (_selected!.isPage || catalog.get(_selected!.kind, _selected!.key) != null);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Saved a moment ago and nothing changed since: the button says so with the mark of what was just done.
    final saved = _justSaved && count == 0;
    final colors = PosColors.of(context);
    // (beside the four buttons of its bar the smallest phone has room for one word)
    final (name, shorter) = costs
        ? ('All the costs', 'Costs')
        : prices
        ? ('All the prices', 'Prices')
        : ('Menu editor', 'Menu');
    // The menu as it was read stays up where a Reload came to nothing, and the bar says why.
    final failed = catalog == null ? null : _error;
    return PopScope(
      canPop: count == 0 && !page && !(!split && hasDetail),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (page) {
          // back from the page of every cost, or of every price, is back to the dishes
          setState(() => _costs = _prices = false);
          return;
        }
        if (!split && hasDetail) {
          setState(() => _selected = null);
          return;
        }
        final navigator = Navigator.of(context);
        if (await _confirmLoss('Leave without saving?')) {
          _catalog = null;
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: awayBarColor(context, away: failed != null),
          title: AsksAgain(
            // A hub is there again: the menu is read by itself, unless something was typed here that would go
            // with it. Then the bar has nothing left to say, and Save finds out whether the menu moved.
            onAgain: failed == null ? null : (count == 0 ? _load : () => setState(() => _error = null)),
            lost: failed?.lost ?? false,
            // The revision goes under the name, in the room the bar has there: the name stands where it stood before
            // the menu was read.
            child: failed != null
                ? failedTitle(name, failed.why, noteKey: const ValueKey('menu-revision'), shorter: shorter)
                : BarTitle(
                    title: OneLine(name, shorter: shorter),
                    note: catalog == null ? null : 'revision ${catalog.revision}',
                    briefer: catalog == null ? const [] : ['rev. ${catalog.revision}'],
                    noteKey: const ValueKey('menu-revision'),
                    noteColor: scheme.onSurfaceVariant,
                  ),
          ),
          actions: [
            IconButton(
              tooltip: 'History',
              icon: const Icon(Icons.history),
              onPressed: catalog == null ? null : _history,
            ),
            IconButton(tooltip: 'Reload', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _reload),
            // On a phone the bar keeps only icons, and how many changes wait is a mark on Save.
            if (small) ...[
              IconButton(
                tooltip: 'Check',
                icon: const Icon(Icons.fact_check_outlined),
                onPressed: catalog == null || _busy ? null : () => _save(dryRun: true),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 8),
                child: IconButton.filled(
                  key: const ValueKey('menu-save'),
                  tooltip: count == 0 ? 'Saved' : 'Save $count',
                  // (said here: the bar colours its buttons' icons its own way, which is not this button's)
                  style: IconButton.styleFrom(
                    foregroundColor: scheme.onPrimary,
                    backgroundColor: scheme.primary,
                    // just saved: on the green of what is done, until the next change
                    disabledBackgroundColor: saved ? colors.fired : null,
                  ),
                  onPressed: count == 0 || _busy ? null : _save,
                  icon: Badge(
                    key: const ValueKey('menu-save-count'),
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    child: saved ? const _SavedMark() : const Icon(Icons.save),
                  ),
                ),
              ),
            ] else ...[
              TextButton.icon(
                onPressed: catalog == null || _busy ? null : () => _save(dryRun: true),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Check'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FilledButton.icon(
                  key: const ValueKey('menu-save-words'),
                  // just saved: on the green of what is done, until the next change
                  style: saved
                      ? FilledButton.styleFrom(
                          disabledBackgroundColor: colors.fired,
                          disabledForegroundColor: colors.firedText,
                        )
                      : null,
                  onPressed: count == 0 || _busy ? null : _save,
                  icon: saved ? const _SavedMark(room: 18) : const Icon(Icons.save),
                  label: _SaveWords(count),
                ),
              ),
            ],
          ],
        ),
        body: catalog == null
            ? (_error != null
                  ? NotRead.because(_error!, wordsKey: const ValueKey('menu-editor-error'), onAgain: _load)
                  : Center(
                      child: _token == null
                          ? const Text('Waiting for a manager PIN')
                          : const ExpressiveLoadingIndicator(),
                    ))
            : Column(
                children: [
                  // (its two pixels are there whether it runs or not: the menu under it does not move)
                  SizedBox(height: 2, child: _busy ? const LinearProgressIndicator(minHeight: 2) : null),
                  if (catalog.warnings.isNotEmpty)
                    MaterialBanner(
                      content: Text('${catalog.warnings.length} warnings: ${catalog.warnings.first.message}'),
                      actions: [
                        TextButton(
                          onPressed: () => _showProblems('Warnings', const [], catalog.warnings),
                          child: const Text('Show'),
                        ),
                      ],
                    ),
                  Expanded(
                    child: costs
                        ? CostsPage(
                            catalog: catalog,
                            aim: _aim,
                            onChanged: _changed,
                            onClose: () => setState(() => _costs = false),
                          )
                        : prices
                        ? PricesPage(
                            catalog: catalog,
                            aim: _aim,
                            onChanged: _changed,
                            onClose: () => setState(() => _prices = false),
                            // (the prices that saves changed, with the session this editor has; old
                            // prices put back there put other prices on the menu: nothing is put back
                            // while something typed here is not saved, and the menu is read again after)
                            onList: () => Navigator.of(context).push(
                              PosPageRoute<void>(
                                builder: (_) => PriceChangesScreen(
                                  api: widget.api,
                                  token: _token!,
                                  unsaved: () => mounted && (_catalog?.dirty ?? false),
                                  onPutBack: () {
                                    if (mounted && !(_catalog?.dirty ?? false)) _load();
                                  },
                                ),
                              ),
                            ),
                            // (prices that start on a day, with the same session: read each time it is
                            // used, as the PIN asked for again where the hour is over gives another)
                            ahead: AheadDoor(api: widget.api, token: () => _token!, signIn: _signIn),
                            // (what waited when the menu was read, and what "Start on a day" listed since)
                            waiting: _ahead,
                            onWaiting: (list) => setState(() => _ahead = list),
                            // (a stretch ended there put other prices on the menu: it is read again,
                            // which it is only where nothing typed here would be lost to it)
                            onEnded: () {
                              if (!(_catalog?.dirty ?? false)) _load();
                            },
                          )
                        : split
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(width: _listPane, child: _list(catalog, changes)),
                              VerticalDivider(width: 1, color: scheme.outlineVariant),
                              Expanded(child: _detail(catalog)),
                            ],
                          )
                        // On a phone what is picked comes up over the list as a screen does over the one
                        // before it, and goes back down to it: the list is kept under it, scrolled where it was.
                        : ComesOver(
                            over: hasDetail,
                            under: KeyedSubtree(key: const ValueKey('editor-under'), child: _list(catalog, changes)),
                            child: !hasDetail
                                ? null
                                : Column(
                                    key: const ValueKey('editor-over'),
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                                          child: TextButton.icon(
                                            key: const ValueKey('menu-editor-back'),
                                            onPressed: () => setState(() => _selected = null),
                                            icon: const Icon(Icons.arrow_back),
                                            label: Text(_pane == _Pane.dishes ? 'All dishes' : 'Option groups'),
                                          ),
                                        ),
                                      ),
                                      Expanded(child: _detail(catalog)),
                                    ],
                                  ),
                          ),
                  ),
                ],
              ),
        // beside an editor the button stands at the foot of the list it adds to, never over the editor
        floatingActionButtonLocation: split ? const _InListPane(_listPane) : null,
        floatingActionButton: catalog == null || page || (!split && hasDetail)
            ? null
            : FloatingActionButton.extended(
                onPressed: _pane == _Pane.dishes ? _newDish : _newGroup,
                icon: const Icon(Icons.add),
                label: Text(_pane == _Pane.dishes ? 'New dish' : 'New option group'),
              ),
      ),
    );
  }
}

/// How wide the list is where an editor stands beside it.
const _listPane = 340.0;

/// What the Save button says, in the room of the longest it says with up to 99 changes waiting: the
/// buttons before it in the bar are where they were as the first change is typed, and once a save has
/// taken the count away (docs/nothing-shifts.md).
class _SaveWords extends StatelessWidget {
  const _SaveWords(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      const Visibility(
        visible: false,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: Text('Save 00'),
      ),
      Text(count == 0 ? 'Saved' : 'Save $count'),
    ],
  );
}

/// The mark of a menu just saved, where the Save button's sign was: the app's mark for what was just done
/// (docs/one-look.md, "A moment for what was done"), springing in once.
class _SavedMark extends StatelessWidget {
  const _SavedMark({this.room});

  /// The room of the sign it stands in for, where that is less than the mark: the button with words is
  /// no wider for it.
  final double? room;

  static const _size = 22.0;

  @override
  Widget build(BuildContext context) {
    final colors = PosColors.of(context);
    // (on the button's green: the shape in the ink of the words beside it, the tick in the green)
    final mark = ShapeBadge(
      key: const ValueKey('menu-saved'),
      shape: ExpressiveShape.cookie8,
      size: _size,
      color: colors.firedText,
      arrives: true,
      child: Icon(Icons.check_rounded, size: 15, color: colors.fired),
    );
    return room == null
        ? mark
        : SizedBox.square(
            dimension: room,
            child: OverflowBox(maxWidth: _size, maxHeight: _size, child: mark),
          );
  }
}
