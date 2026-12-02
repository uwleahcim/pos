part of '../menu_editor.dart';

/// What the menu editor draws: the bar with History, Reload, Check and Save, the list and the editor side
/// by side (or the page of every cost in their place), and the button for a new dish or option group.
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
    final count = catalog?.changes().length ?? 0;
    final costs = _costs && (catalog?.keepsCosts ?? false);
    final small = compact(context);
    final width = MediaQuery.sizeOf(context).width;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: count == 0 && !costs,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (costs) {
          setState(() => _costs = false); // back from the page of every cost is back to the dishes
          return;
        }
        final navigator = Navigator.of(context);
        if (await _confirmLeave()) {
          _catalog = null;
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            catalog == null
                ? 'Menu editor'
                : costs
                ? 'All the costs · revision ${catalog.revision}'
                : 'Menu editor · revision ${catalog.revision}',
          ),
          actions: [
            IconButton(
              tooltip: 'History',
              icon: const Icon(Icons.history),
              onPressed: catalog == null ? null : _history,
            ),
            IconButton(tooltip: 'Reload', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _load),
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
                  style: IconButton.styleFrom(foregroundColor: scheme.onPrimary, backgroundColor: scheme.primary),
                  onPressed: count == 0 || _busy ? null : _save,
                  icon: Badge(
                    key: const ValueKey('menu-save-count'),
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    child: const Icon(Icons.save),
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
                  onPressed: count == 0 || _busy ? null : _save,
                  icon: const Icon(Icons.save),
                  label: Text(count == 0 ? 'Saved' : 'Save $count'),
                ),
              ),
            ],
          ],
        ),
        body: catalog == null
            ? Center(
                child: _error != null
                    ? Text(_error!)
                    : _token == null
                    ? const Text('Waiting for a manager PIN')
                    : const CircularProgressIndicator(),
              )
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
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // (on a screen narrower than the list, the list is the screen)
                              SizedBox(width: width < 341 ? width - 1 : 340, child: _list(catalog)),
                              const VerticalDivider(width: 1),
                              Expanded(child: _detail(catalog)),
                            ],
                          ),
                  ),
                ],
              ),
        floatingActionButton: catalog == null || costs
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
